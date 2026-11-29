import Foundation
import Network

public struct NetworkPathStatus: Equatable, Sendable {
    public let isSatisfied: Bool
    public let usesWiFi: Bool
    public let usesCellular: Bool
    public let isExpensive: Bool

    public var summary: String {
        guard isSatisfied else { return "离线" }
        if usesWiFi { return "Wi-Fi" }
        if usesCellular { return "蜂窝网络" }
        return "已联网"
    }
}

public final class NetworkPathWatcher: @unchecked Sendable {
    private let monitor = NWPathMonitor()
    private let queue = DispatchQueue(label: "com.remotectrl.netpath", qos: .utility)

    public init() {}

    public func statusStream() -> AsyncStream<NetworkPathStatus> {
        AsyncStream { continuation in
            monitor.pathUpdateHandler = { path in
                let status = NetworkPathStatus(
                    isSatisfied: path.status == .satisfied,
                    usesWiFi: path.usesInterfaceType(.wifi),
                    usesCellular: path.usesInterfaceType(.cellular),
                    isExpensive: path.isExpensive
                )
                continuation.yield(status)
            }
            continuation.onTermination = { [monitor] _ in
                monitor.cancel()
            }
            monitor.start(queue: queue)
        }
    }

    public func stop() {
        monitor.cancel()
    }
}
