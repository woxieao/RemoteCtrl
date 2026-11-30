import Testing
import DecktopCore

@Suite("AddressParser")
struct AddressParserTests {
    @Test func bareIPv4UsesDefaultPort() {
        #expect(AddressParser.parse("192.168.0.2", defaultPort: 3389) == EndpointTarget(host: "192.168.0.2", port: 3389))
    }

    @Test func domainWithExplicitPort() {
        #expect(AddressParser.parse("home.example.com:3390", defaultPort: 3389) == EndpointTarget(host: "home.example.com", port: 3390))
    }

    @Test func explicitPortWinsOverPortOverride() {
        #expect(AddressParser.parse("a.example.com:1234", defaultPort: 22, portOverride: 99) == EndpointTarget(host: "a.example.com", port: 1234))
    }

    @Test func portOverrideAppliesWhenAddressHasNoPort() {
        #expect(AddressParser.parse("a.example.com", defaultPort: 22, portOverride: 2222) == EndpointTarget(host: "a.example.com", port: 2222))
    }

    @Test func bracketedIPv6WithPort() {
        #expect(AddressParser.parse("[::1]:3389", defaultPort: 22) == EndpointTarget(host: "::1", port: 3389))
    }

    @Test func bracketedIPv6WithoutPort() {
        #expect(AddressParser.parse("[fe80::1]", defaultPort: 22, portOverride: 2222) == EndpointTarget(host: "fe80::1", port: 2222))
    }

    @Test func bareIPv6StaysIntact() {
        #expect(AddressParser.parse("fe80::1", defaultPort: 22) == EndpointTarget(host: "fe80::1", port: 22))
    }

    @Test func schemePrefixIsStripped() {
        #expect(AddressParser.parse("rdp://10.0.0.5:3390", defaultPort: 3389) == EndpointTarget(host: "10.0.0.5", port: 3390))
    }

    @Test func surroundingWhitespaceIsTrimmed() {
        #expect(AddressParser.parse("  10.0.0.5  ", defaultPort: 5900) == EndpointTarget(host: "10.0.0.5", port: 5900))
    }

    @Test func blankInputYieldsNil() {
        #expect(AddressParser.parse("   ", defaultPort: 3389) == nil)
    }

    @Test(arguments: [
        (host: "10.1.2.3", expected: NetworkScope.local),
        (host: "127.0.0.1", expected: .local),
        (host: "172.16.0.1", expected: .local),
        (host: "172.31.255.1", expected: .local),
        (host: "172.32.0.1", expected: .remote),
        (host: "192.168.1.1", expected: .local),
        (host: "100.64.0.1", expected: .local),
        (host: "100.127.255.1", expected: .local),
        (host: "100.128.0.1", expected: .remote),
        (host: "localhost", expected: .local),
        (host: "::1", expected: .local),
        (host: "nas.local", expected: .local),
        (host: "router.lan", expected: .local),
        (host: "8.8.8.8", expected: .remote),
        (host: "example.com", expected: .remote)
    ])
    func classifyScope(_ sample: (host: String, expected: NetworkScope)) {
        #expect(AddressParser.classifyScope(host: sample.host) == sample.expected)
    }
}
