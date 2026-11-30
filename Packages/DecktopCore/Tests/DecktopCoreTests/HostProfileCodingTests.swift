import Foundation
import Testing
import DecktopCore

@Suite("HostProfile coding")
struct HostProfileCodingTests {
    private func decode(_ json: String) throws -> HostProfile {
        try JSONDecoder().decode(HostProfile.self, from: Data(json.utf8))
    }

    @Test func legacyLanAndWanEndpointsMigrateToAddressAndFallback() throws {
        let profile = try decode("""
        {
          "protocolKind": "rdp",
          "lanEndpoint": { "host": "192.168.1.10", "port": 3389 },
          "wanEndpoint": { "host": "home.example.com", "port": 53389 }
        }
        """)
        #expect(profile.address == "192.168.1.10")
        #expect(profile.fallbackAddress == "home.example.com:53389")
        #expect(profile.portOverride == nil)
    }

    @Test func legacyWanOnlyBecomesPrimaryAddress() throws {
        let profile = try decode("""
        {
          "protocolKind": "ssh",
          "wanEndpoint": { "host": "vps.example.com", "port": 22 }
        }
        """)
        #expect(profile.address == "vps.example.com")
        #expect(profile.fallbackAddress == "")
    }

    @Test func missingFieldsFallBackToDefaults() throws {
        let profile = try decode("{}")
        #expect(profile.name == "")
        #expect(profile.protocolKind == .rdp)
        #expect(profile.sshAuthMethod == .password)
        #expect(profile.codecPreference == .avc444)
        #expect(profile.transportPreference == .autoUDP)
        #expect(profile.enableClipboard)
        #expect(profile.desktopWidth == 1920)
        #expect(profile.desktopHeight == 1200)
        #expect(profile.keyboardOSOverride == nil)
    }

    @Test func initializerDefaultsMatchDecodingDefaults() throws {
        let decoded = try decode("{}")
        let fresh = HostProfile()
        #expect(fresh.transportPreference == decoded.transportPreference)
        #expect(fresh.codecPreference == decoded.codecPreference)
        #expect(fresh.sshAuthMethod == decoded.sshAuthMethod)
        #expect(fresh.enableClipboard == decoded.enableClipboard)
        #expect(fresh.desktopWidth == decoded.desktopWidth)
        #expect(fresh.desktopHeight == decoded.desktopHeight)
    }

    @Test func encodeDecodeRoundTripPreservesEveryField() throws {
        let original = HostProfile(
            name: "Office",
            protocolKind: .vnc,
            address: "10.0.0.8",
            portOverride: 5901,
            fallbackAddress: "office.example.com:15900",
            keyboardOSOverride: .linux,
            username: "alice",
            domain: "CORP",
            sshAuthMethod: .privateKey,
            codecPreference: .remoteFX,
            transportPreference: .tcpOnly,
            enableClipboard: false,
            desktopWidth: 2560,
            desktopHeight: 1440
        )
        let data = try JSONEncoder().encode(original)
        let restored = try JSONDecoder().decode(HostProfile.self, from: data)
        #expect(restored == original)
    }

    @Test func primaryEndpointUsesProtocolDefaultPort() {
        let profile = HostProfile(protocolKind: .ssh, address: "1.2.3.4")
        #expect(profile.primaryEndpoint == EndpointTarget(host: "1.2.3.4", port: 22))
    }

    @Test func fallbackIdenticalToPrimaryIsDeduplicated() {
        let profile = HostProfile(protocolKind: .rdp, address: "10.0.0.2", fallbackAddress: "10.0.0.2:3389")
        #expect(profile.candidateEndpoints == [EndpointTarget(host: "10.0.0.2", port: 3389)])
    }

    @Test func distinctFallbackFollowsPrimary() {
        let profile = HostProfile(protocolKind: .rdp, address: "10.0.0.2", fallbackAddress: "home.example.com:53389")
        #expect(profile.candidateEndpoints == [
            EndpointTarget(host: "10.0.0.2", port: 3389),
            EndpointTarget(host: "home.example.com", port: 53389)
        ])
    }

    @Test func effectiveKeyboardOSFollowsOverrideThenProtocol() {
        #expect(HostProfile(protocolKind: .appleARD).effectiveKeyboardOS == .macOS)
        #expect(HostProfile(protocolKind: .appleARD, keyboardOSOverride: .windows).effectiveKeyboardOS == .windows)
    }
}
