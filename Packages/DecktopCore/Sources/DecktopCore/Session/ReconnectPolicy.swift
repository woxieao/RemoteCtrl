import Foundation

public enum ReconnectStopReason: Hashable, Sendable {
    case authenticationFailed
    case exhaustedAttempts
    case noEndpoints
}

public enum ReconnectAction: Hashable, Sendable {
    case connectEndpoint(index: Int, endpoint: EndpointTarget)
    case waitAndRetry(delaySeconds: Int, attempt: Int, maxAttempts: Int)
    case stop(reason: ReconnectStopReason)
}

/// Pure endpoint fallback and stepped backoff reconnect policy backed by `InteractionTuning.Reconnect`.
public struct ReconnectPolicy: Sendable {
    public let endpoints: [EndpointTarget]
    public let backoffSeconds: [Int]
    public let maxAttempts: Int

    public private(set) var activeEndpointIndex: Int = 0
    public private(set) var reconnectAttempt: Int = 0

    public init(
        endpoints: [EndpointTarget],
        backoffSeconds: [Int] = InteractionTuning.Reconnect.backoffSeconds,
        maxAttempts: Int = InteractionTuning.Reconnect.maxAttempts
    ) {
        self.endpoints = endpoints
        self.backoffSeconds = backoffSeconds.isEmpty ? [1] : backoffSeconds
        self.maxAttempts = max(0, maxAttempts)
    }

    public mutating func beginConnect() -> ReconnectAction {
        guard !endpoints.isEmpty else { return .stop(reason: .noEndpoints) }
        activeEndpointIndex = 0
        return .connectEndpoint(index: 0, endpoint: endpoints[0])
    }

    public mutating func markConnected() {
        reconnectAttempt = 0
    }

    public mutating func handleDisconnect(error: SessionError?) -> ReconnectAction {
        guard !endpoints.isEmpty else {
            return .stop(reason: .noEndpoints)
        }
        if error?.isAuthenticationFailure == true {
            return .stop(reason: .authenticationFailed)
        }

        let nextIndex = activeEndpointIndex + 1
        if nextIndex < endpoints.count {
            activeEndpointIndex = nextIndex
            return .connectEndpoint(index: nextIndex, endpoint: endpoints[nextIndex])
        }

        guard reconnectAttempt < maxAttempts else {
            return .stop(reason: .exhaustedAttempts)
        }

        let delay = backoffSeconds[min(reconnectAttempt, backoffSeconds.count - 1)]
        reconnectAttempt += 1
        activeEndpointIndex = 0
        return .waitAndRetry(delaySeconds: delay, attempt: reconnectAttempt, maxAttempts: maxAttempts)
    }
}
