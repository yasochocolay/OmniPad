#if DEBUG
import AVFoundation

/// Stands in for a capture card in the interface preview: green 1080p60 frames with a moving bar,
/// in the same pixel format as a real card, sent through the same display path.
final class TestPattern {
    private var timer: DispatchSourceTimer?
    private var count = 0

    func start(on queue: DispatchQueue, send: @escaping (CMSampleBuffer) -> Void) {
        let timer = DispatchSource.makeTimerSource(flags: .strict, queue: queue)
        timer.schedule(deadline: .now(), repeating: 1.0 / 60, leeway: .nanoseconds(0))
        timer.setEventHandler { [weak self] in
            guard let self = self else { return }
            self.count += 1
            if let frame = Self.makeFrame(barAt: self.count * 12 % 1800) { send(frame) }
        }
        timer.resume()
        self.timer = timer
    }

    private static func makeFrame(barAt x: Int) -> CMSampleBuffer? {
        var buffer: CVPixelBuffer?
        let options = [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary
        CVPixelBufferCreate(nil, 1920, 1080, kCVPixelFormatType_422YpCbCr8, options, &buffer)
        guard let image = buffer else { return nil }

        CVPixelBufferLockBaseAddress(image, [])
        if let base = CVPixelBufferGetBaseAddress(image) {
            let stride = CVPixelBufferGetBytesPerRow(image)
            var green: [UInt8] = [70, 140, 70, 140]  // Cb Y Cr Y
            var white: [UInt8] = [128, 235, 128, 235]
            for row in 0..<1080 {
                memset_pattern4(base + row * stride, &green, 1920 * 2)
                memset_pattern4(base + row * stride + (x & ~1) * 2, &white, 120 * 2)
            }
        }
        CVPixelBufferUnlockBaseAddress(image, [])

        var format: CMVideoFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(allocator: nil, imageBuffer: image, formatDescriptionOut: &format)
        guard let description = format else { return nil }
        var timing = CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 60),
                                        presentationTimeStamp: CMClockGetTime(CMClockGetHostTimeClock()),
                                        decodeTimeStamp: .invalid)
        var frame: CMSampleBuffer?
        CMSampleBufferCreateReadyWithImageBuffer(allocator: nil, imageBuffer: image, formatDescription: description,
                                                 sampleTiming: &timing, sampleBufferOut: &frame)
        return frame
    }
}
#endif
