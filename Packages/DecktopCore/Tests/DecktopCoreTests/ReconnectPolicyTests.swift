import Testing
@testable import DecktopCore

@Suite("ReconnectPolicy & SessionError")
struct ReconnectPolicyTests {
    private let lan = EndpointTarget(host: "192.168.1.20", port: 3389)
    private let wan = EndpointTarget(host: "rdp.example.com", port: 13389)

    @Test("Falls back from primary endpoint to fallback before starting backoff")
    func primaryToFallbackThenBackoffSequence() {
        var policy = ReconnectPolicy(endpoints: [lan, wan])
        let initial = policy.beginConnect()
        #expect(initial == .connectEndpoint(index: 0, endpoint: lan))

        let expectedDelays = [1, 2, 4, 8, 12, 15]
        for (idx, expectedDelay) in expectedDelays.enumerated() {
            // Primary fails -> immediately tries fallback
            let fallbackStep = policy.handleDisconnect(error: .network("LAN unreachable"))
            #expect(fallbackStep == .connectEndpoint(index: 1, endpoint: wan))

            // Fallback also fails -> enters backoff attempt (idx + 1)
            let waitStep = policy.handleDisconnect(error: .network("WAN timeout"))
            #expect(waitStep == .waitAndRetry(delaySeconds: expectedDelay, attempt: idx + 1, maxAttempts: 6))
        }

        // After 6 exhausted attempts, primary + fallback failure stops reconnecting
        let lastFallback = policy.handleDisconnect(error: .network("LAN unreachable"))
        #expect(lastFallback == .connectEndpoint(index: 1, endpoint: wan))
        let exhausted = policy.handleDisconnect(error: .network("WAN timeout"))
        #expect(exhausted == .stop(reason: .exhaustedAttempts))
    }

    @Test("Authentication failure stops reconnecting immediately without trying fallback")
    func authenticationFailureStopsImmediately() {
        var policy = ReconnectPolicy(endpoints: [lan, wan])
        _ = policy.beginConnect()

        let step = policy.handleDisconnect(error: .authenticationFailed("Wrong password"))
        #expect(step == .stop(reason: .authenticationFailed))
    }

    @Test("Successful connection resets attempt counter")
    func markConnectedResetsAttempts() {
        var policy = ReconnectPolicy(endpoints: [lan])
        _ = policy.beginConnect()
        _ = policy.handleDisconnect(error: .remoteClosed("Peer closed"))
        #expect(policy.reconnectAttempt == 1)

        policy.markConnected()
        #expect(policy.reconnectAttempt == 0)
    }

    @Test("FreeRDP error codes map into typed SessionError cases")
    func freeRDPErrorMapping() {
        #expect(SessionError.fromFreeRDP(code: 0, message: nil) == nil)
        #expect(SessionError.fromFreeRDP(code: 0x0002_0009, message: "Auth failed") == .authenticationFailed("Auth failed"))
        #expect(SessionError.fromFreeRDP(code: 0x0002_0014, message: "Logon failed") == .authenticationFailed("Logon failed"))
        #expect(SessionError.fromFreeRDP(code: 0x0002_0006, message: "Connect failed") == .network("Connect failed"))
        #expect(SessionError.fromFreeRDP(code: 0x0001_000C, message: "Logoff") == .remoteClosed("Logoff"))
        #expect(SessionError.fromFreeRDP(code: 0x0001_10CA, message: "Bad PDU") == .protocolError(code: 0x0001_10CA, message: "Bad PDU"))
    }
}
