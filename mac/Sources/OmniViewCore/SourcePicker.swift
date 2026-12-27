import Foundation

public struct VideoSource: Equatable {
    public let id: String
    public let name: String
    public let modes: [VideoMode]

    public init(id: String, name: String, modes: [VideoMode]) {
        self.id = id
        self.name = name
        self.modes = modes
    }
}

public enum SourcePicker {
    private static let captureWords = [
        "capture", "hdmi", "cam link", "elgato", "avermedia", "live gamer", "game", "magewell",
        "mirabox", "ezcap", "razer ripsaw", "usb video", "usb3 video", "usb3. 0", "usb 3.0",
    ]
    private static let webcamWords = [
        "webcam", "facetime", "iphone", "ipad", "logitech", "brio", "c920", "c922", "streamcam", "insta360",
        "facecam", "kiyo", "opal", "obs virtual",
    ]

    public static func looksLikeWebcam(_ name: String) -> Bool { contains(name, webcamWords) }

    /// Picks the capture card to open on its own. Never opens a plain webcam: the user has to choose it.
    public static func automatic(from sources: [VideoSource]) -> VideoSource? {
        func score(_ s: VideoSource) -> Int {
            if looksLikeWebcam(s.name) { return 0 }
            return (contains(s.name, captureWords) ? 2 : 0) + (s.modes.contains { $0.isTarget } ? 1 : 0)
        }
        var best: (source: VideoSource, score: Int)?
        for s in sources {
            let value = score(s)
            if value > (best?.score ?? 0) { best = (s, value) }
        }
        return best?.source
    }

    private static func contains(_ name: String, _ words: [String]) -> Bool {
        let lower = name.lowercased()
        return words.contains { lower.contains($0) }
    }
}

public struct AudioSource: Equatable {
    public let id: String
    public let name: String
    /// macOS itself says this input belongs to the capture card.
    public let isLinked: Bool

    public init(id: String, name: String, isLinked: Bool = false) {
        self.id = id
        self.name = name
        self.isLinked = isLinked
    }
}

/// Finds the sound input that belongs to a capture card: over USB, picture and sound are two devices.
public enum AudioMatcher {
    public static func match(videoID: String, videoName: String, candidates: [AudioSource]) -> AudioSource? {
        if let linked = candidates.first(where: { $0.isLinked }) { return linked }

        // USB video IDs are "0x" + port location + vendor (4) + product (4); audio IDs contain the same location.
        if let location = usbLocation(videoID),
           let samePort = candidates.first(where: { audioLocations($0.id).contains(location) }) {
            return samePort
        }

        let video = normalized(videoName)
        if let sameName = candidates.first(where: { normalized($0.name) == video }) { return sameName }

        let words = tokens(videoName)
        let scored = candidates.map { ($0, tokens($0.name).intersection(words).count) }.filter { $0.1 > 0 }
        if let best = scored.max(by: { $0.1 < $1.1 }) { return best.0 }

        // Generic adapters: "USB Video" for the picture, "USB Digital Audio" for the sound.
        let generic = candidates.filter {
            let n = $0.name.lowercased()
            return n.contains("hdmi") || n.contains("capture") || n.contains("digital audio")
        }
        return generic.count == 1 ? generic[0] : nil
    }

    static func usbLocation(_ id: String) -> String? {
        let lower = id.lowercased()
        guard lower.hasPrefix("0x") else { return nil }
        let hex = lower.dropFirst(2)
        guard hex.count > 8, hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        return trimmed(String(hex.dropLast(8)))
    }

    private static func audioLocations(_ id: String) -> [String] {
        id.lowercased().split(separator: ":")
            .filter { $0.count >= 6 && $0.count <= 8 && $0.allSatisfy { $0.isHexDigit } }
            .compactMap { trimmed(String($0)) }
    }

    private static func trimmed(_ hex: String) -> String? {
        let value = String(hex.drop { $0 == "0" })
        return value.isEmpty ? nil : value
    }

    private static func normalized(_ name: String) -> String {
        String(name.lowercased().filter { $0.isLetter || $0.isNumber })
    }

    private static func tokens(_ name: String) -> Set<String> {
        let generic: Set<String> = ["usb", "video", "audio", "digital", "device", "input", "uvc", "camera", "3", "0", "2"]
        let parts = name.lowercased().split { !($0.isLetter || $0.isNumber) }.map(String.init)
        return Set(parts).subtracting(generic)
    }
}
