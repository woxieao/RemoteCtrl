import Foundation

/// Monotonic clock abstraction used by state machines and schedulers so unit tests can advance time deterministically.
public protocol DecktopClock: Sendable {
    var now: TimeInterval { get }
}

/// Production monotonic clock backed by system uptime (matching `UITouch.timestamp`).
public struct SystemClock: DecktopClock {
    public init() {}

    public var now: TimeInterval {
        ProcessInfo.processInfo.systemUptime
    }
}
