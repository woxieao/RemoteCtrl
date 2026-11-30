import DecktopCore
import Foundation

final class ManualClock: DecktopClock, @unchecked Sendable {
    private let lock = NSLock()
    private var current: TimeInterval

    init(now: TimeInterval = 0) {
        self.current = now
    }

    var now: TimeInterval {
        lock.lock()
        defer { lock.unlock() }
        return current
    }

    func advance(by delta: TimeInterval) {
        lock.lock()
        current += delta
        lock.unlock()
    }

    func set(_ time: TimeInterval) {
        lock.lock()
        current = time
        lock.unlock()
    }
}
