import Foundation

/// Counts the frames that really arrive. Written by the capture queue, read by the interface.
public final class FrameRateMeter {
    private let lock = NSLock()
    private let window: TimeInterval
    private var arrivals: [TimeInterval] = []
    private var last: TimeInterval?

    public init(window: TimeInterval = 1) {
        self.window = window
    }

    public func reset() {
        lock.lock(); defer { lock.unlock() }
        arrivals.removeAll(keepingCapacity: true)
        last = nil
    }

    public func frameArrived(at time: TimeInterval) {
        lock.lock(); defer { lock.unlock() }
        arrivals.append(time)
        last = time
        prune(now: time)
    }

    /// Frames received during the last `window` seconds, per second.
    public func fps(now: TimeInterval) -> Double {
        lock.lock(); defer { lock.unlock() }
        prune(now: now)
        return Double(arrivals.count) / window
    }

    /// Seconds since the last frame, or nil when none has arrived since the last reset.
    public func silence(now: TimeInterval) -> TimeInterval? {
        lock.lock(); defer { lock.unlock() }
        return last.map { now - $0 }
    }

    private func prune(now: TimeInterval) {
        let limit = now - window
        if let firstKept = arrivals.firstIndex(where: { $0 > limit }) {
            arrivals.removeFirst(firstKept)
        } else {
            arrivals.removeAll(keepingCapacity: true)
        }
    }
}
