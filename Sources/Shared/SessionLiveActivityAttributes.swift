import ActivityKit
import Foundation

/// Shared Live Activity model compiled into both the main DuoRDP app and the DuoRDPWidget extension.
public struct SessionLiveActivityAttributes: ActivityAttributes, Sendable {
    public struct ContentState: Codable, Hashable, Sendable {
        public var isConnected: Bool
        public var statusText: String
        public var transportLabel: String

        public init(isConnected: Bool, statusText: String, transportLabel: String) {
            self.isConnected = isConnected
            self.statusText = statusText
            self.transportLabel = transportLabel
        }
    }

    public var hostName: String
    public var address: String
    public var protocolTag: String

    public init(hostName: String, address: String, protocolTag: String) {
        self.hostName = hostName
        self.address = address
        self.protocolTag = protocolTag
    }
}
