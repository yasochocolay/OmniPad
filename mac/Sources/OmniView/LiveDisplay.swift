import AVFoundation

/// Shows each frame at the next screen refresh, without waiting for its timestamp or for the sound.
/// `show` is called on the capture queue; the layer accepts frames from any thread.
final class LiveDisplay {
    let layer = AVSampleBufferDisplayLayer()
    /// Called once, on the capture queue, if this card's frames cannot be drawn this way.
    var onUnsupported: () -> Void = {}

    private var failures = 0
    private var isUnsupported = false

    init() {
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = CGColor(gray: 0, alpha: 1)
    }

    func show(_ frame: CMSampleBuffer) {
        guard !isUnsupported else { return }
        // The GPU can only draw a frame that lives in shared memory.
        guard let image = CMSampleBufferGetImageBuffer(frame), CVPixelBufferGetIOSurface(image) != nil else {
            return reportFailure()
        }
        if layer.status == .failed {
            layer.flush()
            reportFailure()
        } else {
            failures = 0
        }
        // Late already: forget what is waiting and keep only the newest frame.
        if !layer.isReadyForMoreMediaData { layer.flush() }
        Self.markForImmediateDisplay(frame)
        layer.enqueue(frame)
    }

    func clear() {
        failures = 0
        layer.flushAndRemoveImage()
    }

    private func reportFailure() {
        failures += 1
        if failures == 30 {
            isUnsupported = true
            onUnsupported()
        }
    }

    private static func markForImmediateDisplay(_ frame: CMSampleBuffer) {
        guard let all = CMSampleBufferGetSampleAttachmentsArray(frame, createIfNecessary: true),
              CFArrayGetCount(all) > 0 else { return }
        let first = unsafeBitCast(CFArrayGetValueAtIndex(all, 0), to: CFMutableDictionary.self)
        CFDictionarySetValue(first,
                             Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                             Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
}
