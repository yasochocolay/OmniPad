import Foundation

/// One picture mode offered by a capture card: a pixel format, a size and a frame rate.
public struct VideoMode: Equatable {
    /// Position of the mode in the device's own list, so the app can find it again.
    public let formatIndex: Int
    public let rangeIndex: Int
    public let width: Int
    public let height: Int
    /// Frame rate the app will ask for (already capped to 60 on variable-rate cards).
    public let fps: Double
    /// FourCC, e.g. "2vuy", "420v", "dmb1".
    public let pixelFormat: String

    public init(formatIndex: Int, rangeIndex: Int, width: Int, height: Int, fps: Double, pixelFormat: String) {
        self.formatIndex = formatIndex
        self.rangeIndex = rangeIndex
        self.width = width
        self.height = height
        self.fps = fps
        self.pixelFormat = pixelFormat
    }

    /// Cards report 59.94 as well as 60: both are "60 fps".
    public var isSixtyFPS: Bool { fps >= 59 && fps <= 61 }
    public var isFullHD: Bool { width == 1920 && height == 1080 }
    public var isTarget: Bool { isFullHD && isSixtyFPS }

    /// Identifies a mode for the user, whatever the pixel format. Stable across launches.
    public var key: String { "\(width)x\(height)@\(Int(fps.rounded()))" }

    public var label: String {
        let size = width * 9 == height * 16 ? "\(height)p" : "\(width) × \(height)"
        return "\(size) · \(Int(fps.rounded())) fps"
    }

    /// Lower is better. 4:2:2 first: on macOS "420v" is often MJPEG already decoded by the USB driver.
    var pixelFormatRank: Int {
        switch pixelFormat {
        case "2vuy", "yuvs": return 0
        case "420v", "420f": return 1
        case "dmb1", "jpeg", "mjpg": return 3
        default: return 2
        }
    }
}

public enum ModePicker {
    /// Frame rate to request inside a range the card supports: 60 when possible, else its maximum.
    public static func preferredFPS(min: Double, max: Double) -> Double {
        min <= 60 && max >= 60 ? 60 : max
    }

    /// 1080p60 if the card has it. Otherwise fluidity first (60 fps, at least 720p), then definition.
    public static func best(in modes: [VideoMode]) -> VideoMode? {
        modes.min { isBetter($0, than: $1) }
    }

    /// One entry per size and frame rate, best first, for the quality menu.
    public static func menu(for modes: [VideoMode]) -> [VideoMode] {
        var seen = Set<String>()
        return modes
            .sorted { isBetter($0, than: $1) }
            .filter { $0.height >= 480 && $0.fps >= 24 && seen.insert($0.key).inserted }
    }

    /// The saved choice when the card still offers it, else the automatic one.
    public static func resolve(key: String?, in modes: [VideoMode]) -> VideoMode? {
        if let key = key, let match = best(in: modes.filter { $0.key == key }) { return match }
        return best(in: modes)
    }

    private static func tier(_ m: VideoMode) -> Int {
        if m.isTarget { return 0 }
        if m.isSixtyFPS && m.height >= 720 { return 1 }
        if m.isFullHD { return 2 }
        return 3
    }

    static func isBetter(_ a: VideoMode, than b: VideoMode) -> Bool {
        let ta = tier(a), tb = tier(b)
        if ta != tb { return ta < tb }
        // Closest to 1080 lines, then the fastest, then the cleanest pixel format.
        let da = abs(a.height - 1080), db = abs(b.height - 1080)
        if da != db { return da < db }
        if a.width != b.width { return abs(a.width - 1920) < abs(b.width - 1920) }
        if abs(a.fps - b.fps) > 0.5 { return a.fps > b.fps }
        if a.pixelFormatRank != b.pixelFormatRank { return a.pixelFormatRank < b.pixelFormatRank }
        return (a.formatIndex, a.rangeIndex) < (b.formatIndex, b.rangeIndex)
    }
}
