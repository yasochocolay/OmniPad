import AppKit
import AVFoundation
import OmniViewCore

/// Finds the capture card, opens it in the best mode and reports what is really received.
/// Everything published is touched on the main thread; the session lives on `queue`.
final class CaptureEngine: NSObject, ObservableObject {
    enum Phase: Equatable {
        case askingPermission
        case permissionDenied
        case noSource
        case starting
        case live
        case noSignal
        case failed(String)
    }

    enum AudioChoice: Equatable, Hashable {
        case automatic
        case off
        case device(String)
    }

    @Published private(set) var phase: Phase = .askingPermission
    @Published private(set) var sources: [VideoSource] = []
    @Published private(set) var audioSources: [AudioSource] = []
    @Published private(set) var activeSource: VideoSource?
    @Published private(set) var activeMode: VideoMode?
    @Published private(set) var activeAudio: AudioSource?
    @Published private(set) var measuredFPS = 0

    @Published var sourceID: String? { didSet { save(sourceID, "sourceID"); refresh() } }
    /// nil = automatic (1080p60 when the card has it).
    @Published var modeKey: String? { didSet { save(modeKey, "modeKey"); refresh() } }
    @Published var audioChoice: AudioChoice { didSet { save(audioChoice.stored, "audio"); refresh() } }
    @Published var volume: Double { didSet { save(volume, "volume"); applyVolume() } }
    @Published var isMuted = false { didSet { applyVolume() } }

    let session = AVCaptureSession()

    private struct Configuration: Equatable {
        let sourceID: String
        let mode: VideoMode
        let audioID: String?
    }

    private struct CaptureError: LocalizedError {
        let errorDescription: String?
    }

    private let queue = DispatchQueue(label: "omniview.session", qos: .userInteractive)
    private let frameQueue = DispatchQueue(label: "omniview.frames", qos: .userInteractive)
    private let meter = FrameRateMeter()
    private var audioPreview: AVCaptureAudioPreviewOutput?  // only used on `queue`
    private var current: Configuration?
    private var startedAt: TimeInterval?
    private var pendingRefresh: DispatchWorkItem?
    private var ticker: Timer?
    private var isAuthorized = false
    private var awake: NSObjectProtocol?

    override init() {
        let defaults = UserDefaults.standard
        sourceID = defaults.string(forKey: "sourceID")
        modeKey = defaults.string(forKey: "modeKey")
        audioChoice = AudioChoice(stored: defaults.string(forKey: "audio"))
        volume = defaults.object(forKey: "volume") as? Double ?? 1
        super.init()
    }

    // MARK: - Life cycle

    func start() {
        let center = NotificationCenter.default
        for name in [Notification.Name.AVCaptureDeviceWasConnected, .AVCaptureDeviceWasDisconnected] {
            center.addObserver(self, selector: #selector(devicesChanged(_:)), name: name, object: nil)
        }
        center.addObserver(self, selector: #selector(sessionFailed(_:)), name: .AVCaptureSessionRuntimeError, object: session)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(macWokeUp), name: NSWorkspace.didWakeNotification, object: nil)

        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.tick() }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer

        if AVCaptureDevice.authorizationStatus(for: .video) == .authorized { phase = .starting }
        // Picture first, then sound: a refusal for the sound must not block the picture.
        AVCaptureDevice.requestAccess(for: .video) { videoGranted in
            AVCaptureDevice.requestAccess(for: .audio) { _ in
                DispatchQueue.main.async {
                    self.isAuthorized = videoGranted
                    if videoGranted { self.refresh() } else { self.phase = .permissionDenied }
                }
            }
        }
    }

    /// Closes and reopens the card, for the rare cases where it stays stuck.
    func restart() {
        current = nil
        refresh()
    }

    // MARK: - Choosing what to open

    /// Compares what should be open with what is, and only touches the session when it differs.
    private func refresh() {
        guard isAuthorized else { return }
        pendingRefresh?.cancel()

        let videoDevices = Self.videoDevices()
        sources = videoDevices.map { VideoSource(id: $0.uniqueID, name: $0.localizedName, modes: Self.modes(of: $0)) }

        guard let source = sources.first(where: { $0.id == sourceID }) ?? SourcePicker.automatic(from: sources),
              let device = videoDevices.first(where: { $0.uniqueID == source.id }) else {
            audioSources = []
            close()
            phase = .noSource
            return
        }

        let audioDevices = Self.audioDevices()
        let linked = Set(device.linkedDevices.map(\.uniqueID))
        audioSources = audioDevices.map {
            AudioSource(id: $0.uniqueID, name: $0.localizedName, isLinked: linked.contains($0.uniqueID))
        }

        guard let mode = ModePicker.resolve(key: modeKey, in: source.modes) else {
            close()
            phase = .failed("« \(source.name) » ne propose aucun format vidéo.")
            return
        }

        let audio = pickAudio(for: source)
        let wanted = Configuration(sourceID: source.id, mode: mode, audioID: audio?.id)
        guard wanted != current else { return }

        current = wanted
        activeSource = source
        activeMode = mode
        activeAudio = audio
        measuredFPS = 0
        startedAt = nil
        if case .failed = phase {} else { phase = .starting }
        open(wanted, video: device, audio: audioDevices.first { $0.uniqueID == audio?.id })
    }

    private func pickAudio(for source: VideoSource) -> AudioSource? {
        switch audioChoice {
        case .off:
            return nil
        case .device(let id):
            if let chosen = audioSources.first(where: { $0.id == id }) { return chosen }
            fallthrough
        case .automatic:
            return AudioMatcher.match(videoID: source.id, videoName: source.name, candidates: audioSources)
        }
    }

    // MARK: - Session

    private func open(_ configuration: Configuration, video: AVCaptureDevice, audio: AVCaptureDevice?) {
        let level = effectiveVolume
        queue.async { [self] in
            let failure: String?
            do {
                try configure(configuration.mode, video: video, audio: audio, volume: level)
                failure = nil
            } catch {
                failure = error.localizedDescription
            }
            DispatchQueue.main.async { [self] in
                guard current == configuration else { return }  // replaced in the meantime
                if let failure = failure {
                    retryLater(failure)
                } else {
                    startedAt = ProcessInfo.processInfo.systemUptime
                }
            }
        }
    }

    private func configure(_ mode: VideoMode, video: AVCaptureDevice, audio: AVCaptureDevice?, volume: Float) throws {
        if session.isRunning { session.stopRunning() }
        meter.reset()

        session.beginConfiguration()
        do {
            defer { session.commitConfiguration() }
            session.inputs.forEach(session.removeInput)
            session.outputs.forEach(session.removeOutput)
            audioPreview = nil

            let input = try AVCaptureDeviceInput(device: video)
            guard session.canAddInput(input) else {
                throw CaptureError(errorDescription: "Impossible d'ouvrir « \(video.localizedName) ».")
            }
            session.addInput(input)

            // Only counts frames, in the card's own format, so it costs no conversion.
            let counter = AVCaptureVideoDataOutput()
            counter.videoSettings = [:]
            counter.alwaysDiscardsLateVideoFrames = true
            counter.setSampleBufferDelegate(self, queue: frameQueue)
            if session.canAddOutput(counter) { session.addOutput(counter) }

            // Sound is optional: the picture still opens if the sound input is refused or busy.
            if let audio = audio, let audioInput = try? AVCaptureDeviceInput(device: audio), session.canAddInput(audioInput) {
                session.addInput(audioInput)
                let preview = AVCaptureAudioPreviewOutput()
                preview.volume = volume
                if session.canAddOutput(preview) {
                    session.addOutput(preview)
                    audioPreview = preview
                }
            }
        }

        // On macOS the session picks its own format when it starts, unless the device stays locked meanwhile.
        try video.lockForConfiguration()
        defer { video.unlockForConfiguration() }
        try Self.select(mode, on: video)
        session.startRunning()
        guard session.isRunning else {
            throw CaptureError(errorDescription: "« \(video.localizedName) » ne démarre pas. Une autre app l'utilise peut-être.")
        }
        if video.activeFormat != video.formats[mode.formatIndex] { try Self.select(mode, on: video) }
    }

    private static func select(_ mode: VideoMode, on device: AVCaptureDevice) throws {
        guard device.formats.indices.contains(mode.formatIndex),
              device.formats[mode.formatIndex].videoSupportedFrameRateRanges.indices.contains(mode.rangeIndex) else {
            throw CaptureError(errorDescription: "Les formats de la carte ont changé.")
        }
        let format = device.formats[mode.formatIndex]
        let range = format.videoSupportedFrameRateRanges[mode.rangeIndex]
        device.activeFormat = format
        // An unsupported duration raises an exception: reuse the card's exact value whenever it is the one wanted.
        let isMaximum = abs(range.maxFrameRate - mode.fps) < 0.01
        device.activeVideoMinFrameDuration = isMaximum ? range.minFrameDuration : CMTime(value: 1, timescale: CMTimeScale(mode.fps))
    }

    private func close() {
        current = nil
        activeSource = nil
        activeMode = nil
        activeAudio = nil
        measuredFPS = 0
        startedAt = nil
        keepAwake(false)
        queue.async { [self] in
            if session.isRunning { session.stopRunning() }
            session.beginConfiguration()
            session.inputs.forEach(session.removeInput)
            session.outputs.forEach(session.removeOutput)
            session.commitConfiguration()
            audioPreview = nil
            meter.reset()
        }
    }

    private func retryLater(_ message: String) {
        close()
        phase = .failed(message)
        scheduleRefresh(after: 3)
    }

    private func scheduleRefresh(after delay: TimeInterval) {
        pendingRefresh?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refresh() }
        pendingRefresh = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: work)
    }

    // MARK: - Events

    /// A card announces its picture and its sound separately: wait for both before reacting.
    @objc private func devicesChanged(_ note: Notification) {
        let device = note.object as? AVCaptureDevice
        let isGone = note.name == .AVCaptureDeviceWasDisconnected
        DispatchQueue.main.async {
            // Unplugged and plugged back within the delay: same card, but it has to be reopened.
            if isGone, let id = device?.uniqueID, id == self.current?.sourceID || id == self.current?.audioID {
                self.current = nil
            }
            self.scheduleRefresh(after: 0.6)
        }
    }

    @objc private func macWokeUp() {
        DispatchQueue.main.async {
            self.current = nil
            self.scheduleRefresh(after: 1.5)
        }
    }

    @objc private func sessionFailed(_ note: Notification) {
        let error = note.userInfo?[AVCaptureSessionErrorKey] as? Error
        DispatchQueue.main.async {
            guard self.current != nil else { return }
            self.retryLater(error?.localizedDescription ?? "La capture s'est interrompue.")
        }
    }

    private func tick() {
        guard let startedAt = startedAt else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let silence = meter.silence(now: now)
        let isReceiving = (silence ?? .infinity) < 1.5

        if isReceiving {
            if phase != .live { phase = .live }
        } else if silence != nil || now - startedAt > 3 {
            if phase != .noSignal { phase = .noSignal }
        }
        keepAwake(phase == .live)

        // Counting over one second wavers by one frame: show the nominal rate when it is reached.
        let counted = meter.fps(now: now)
        let nominal = activeMode?.fps ?? 0
        let shown = Int((abs(counted - nominal) <= 1.5 ? nominal : counted).rounded())
        if shown != measuredFPS { measuredFPS = shown }
    }

    /// No screen saver, display sleep or App Nap while a picture is on screen.
    private func keepAwake(_ on: Bool) {
        if on, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(
                options: [.userInitiated, .idleDisplaySleepDisabled, .latencyCritical], reason: "Affichage de la console")
        } else if !on, let token = awake {
            ProcessInfo.processInfo.endActivity(token)
            awake = nil
        }
    }

    // MARK: - Sound level

    private var effectiveVolume: Float { isMuted ? 0 : Float(volume) }

    private func applyVolume() {
        let level = effectiveVolume
        queue.async { self.audioPreview?.volume = level }
    }

    private func save(_ value: Any?, _ key: String) {
        #if DEBUG
        if isPreview { return }
        #endif
        UserDefaults.standard.set(value, forKey: key)
    }

    // MARK: - Interface preview (debug builds only)

    #if DEBUG
    private(set) var isPreview = false

    /// Shows the interface as if a card were connected, to check its look without one.
    func startPreview(_ phase: Phase) {
        isPreview = true
        let modes = [(1080, 60.0), (720, 60.0), (1080, 30.0)].enumerated().map { index, mode in
            VideoMode(formatIndex: index, rangeIndex: 0, width: mode.0 * 16 / 9, height: mode.0, fps: mode.1, pixelFormat: "2vuy")
        }
        let source = VideoSource(id: "preview", name: "Carte de capture HDMI", modes: modes)
        let audio = AudioSource(id: "preview-audio", name: "Carte de capture HDMI")
        sources = [source]
        audioSources = [audio]
        activeSource = source
        activeMode = modes[0]
        activeAudio = audio
        measuredFPS = 60
        self.phase = phase
    }
    #endif
}

extension CaptureEngine: AVCaptureVideoDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        meter.frameArrived(at: ProcessInfo.processInfo.systemUptime)
    }
}

// MARK: - Devices

private extension CaptureEngine {
    static func videoDevices() -> [AVCaptureDevice] {
        var type = AVCaptureDevice.DeviceType.externalUnknown
        #if compiler(>=5.9)
        if #available(macOS 14.0, *) { type = .external }
        #endif
        return AVCaptureDevice.DiscoverySession(deviceTypes: [type], mediaType: .video, position: .unspecified)
            .devices.filter { !isContinuityCamera($0) }
    }

    static func isContinuityCamera(_ device: AVCaptureDevice) -> Bool {
        #if compiler(>=5.7.1)
        if #available(macOS 13.0, *) { return device.isContinuityCamera }
        #endif
        return false
    }

    /// Sound inputs that can belong to a card. The Mac's and headsets' microphones are left out: they would cause feedback.
    static func audioDevices() -> [AVCaptureDevice] {
        var types: [AVCaptureDevice.DeviceType] = [.externalUnknown, .builtInMicrophone]
        #if compiler(>=5.9)
        if #available(macOS 14.0, *) { types = [.external, .microphone] }
        #endif
        let microphones: Set<String> = ["bltn", "blue", "blea", "ccwd", "ccwl"]
        return AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .audio, position: .unspecified)
            .devices.filter { !microphones.contains(fourCC(UInt32(bitPattern: $0.transportType))) }
    }

    static func modes(of device: AVCaptureDevice) -> [VideoMode] {
        device.formats.enumerated().flatMap { formatIndex, format -> [VideoMode] in
            let size = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            let pixels = fourCC(CMFormatDescriptionGetMediaSubType(format.formatDescription))
            return format.videoSupportedFrameRateRanges.enumerated().map { rangeIndex, range in
                VideoMode(formatIndex: formatIndex, rangeIndex: rangeIndex,
                          width: Int(size.width), height: Int(size.height),
                          fps: ModePicker.preferredFPS(min: range.minFrameRate, max: range.maxFrameRate),
                          pixelFormat: pixels)
            }
        }
    }

    static func fourCC(_ code: UInt32) -> String {
        let bytes = [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> UInt32($0)) }
        return String(bytes: bytes, encoding: .ascii) ?? "?"
    }
}

private extension CaptureEngine.AudioChoice {
    init(stored: String?) {
        switch stored {
        case nil: self = .automatic
        case "off": self = .off
        case let id?: self = .device(id)
        }
    }

    var stored: String? {
        switch self {
        case .automatic: return nil
        case .off: return "off"
        case .device(let id): return id
        }
    }
}
