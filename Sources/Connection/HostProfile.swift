import Foundation

public enum VideoCodecPreference: String, Codable, CaseIterable, Sendable, Identifiable {
    case avc444 = "AVC444"
    case avc420 = "AVC420"
    case remoteFX = "RemoteFX"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .avc444: "AVC 4:4:4（文字最锐利）"
        case .avc420: "AVC 4:2:0（弱网省流量）"
        case .remoteFX: "RemoteFX（兼容模式）"
        }
    }
}

public enum TransportPreference: String, Codable, CaseIterable, Sendable, Identifiable {
    case autoUDP = "autoUDP"
    case tcpOnly = "tcpOnly"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .autoUDP: "自动（UDP 优先）"
        case .tcpOnly: "仅 TCP"
        }
    }
}

public enum SSHAuthMethod: String, Codable, CaseIterable, Sendable, Identifiable {
    case password = "password"
    case privateKey = "privateKey"

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .password: "密码认证"
        case .privateKey: "SSH 私钥 (PEM)"
        }
    }
}

public enum NetworkScope: String, Sendable {
    case local = "局域网"
    case remote = "公网"
}

public struct EndpointTarget: Codable, Hashable, Sendable {
    public var host: String
    public var port: UInt16

    public init(host: String = "", port: UInt16 = 3389) {
        self.host = host
        self.port = port
    }

    public var trimmedHost: String {
        host.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    public var isConfigured: Bool {
        !trimmedHost.isEmpty && port > 0
    }

    public var displayAddress: String {
        "\(trimmedHost):\(port)"
    }

    public var inferredScope: NetworkScope {
        AddressParser.classifyScope(host: trimmedHost)
    }
}

/// Parses free-form address strings (`192.168.0.2`, `home.example.com:3390`, `[::1]:3389`)
/// and infers whether the target is a local-network address without asking the user.
public enum AddressParser {
    public static func parse(_ raw: String, defaultPort: UInt16, portOverride: UInt16? = nil) -> EndpointTarget? {
        let cleaned = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleaned.isEmpty else { return nil }

        // Strip accidental scheme prefix like rdp:// or ssh://
        let withoutScheme: String
        if let range = cleaned.range(of: "://") {
            withoutScheme = String(cleaned[range.upperBound...])
        } else {
            withoutScheme = cleaned
        }

        // Handle bracketed IPv6: [::1]:3389
        if withoutScheme.hasPrefix("["), let closeIdx = withoutScheme.firstIndex(of: "]") {
            let host = String(withoutScheme[withoutScheme.index(after: withoutScheme.startIndex)..<closeIdx])
            let afterBracket = withoutScheme[withoutScheme.index(after: closeIdx)...]
            if afterBracket.hasPrefix(":"), let parsedPort = UInt16(afterBracket.dropFirst()) {
                return EndpointTarget(host: host, port: parsedPort)
            }
            return EndpointTarget(host: host, port: portOverride ?? defaultPort)
        }

        // Handle host:port (only when single colon so bare IPv6 stays intact)
        let colonCount = withoutScheme.filter { $0 == ":" }.count
        if colonCount == 1, let sep = withoutScheme.lastIndex(of: ":") {
            let host = String(withoutScheme[..<sep]).trimmingCharacters(in: .whitespaces)
            let portPart = String(withoutScheme[withoutScheme.index(after: sep)...]).trimmingCharacters(in: .whitespaces)
            if !host.isEmpty, let parsedPort = UInt16(portPart), parsedPort > 0 {
                return EndpointTarget(host: host, port: parsedPort)
            }
        }

        return EndpointTarget(host: withoutScheme, port: portOverride ?? defaultPort)
    }

    public static func classifyScope(host: String) -> NetworkScope {
        let lower = host.lowercased()
        if lower == "localhost" || lower == "::1" || lower.hasSuffix(".local") || lower.hasSuffix(".lan") {
            return .local
        }
        let octets = lower.split(separator: ".").compactMap { Int($0) }
        if octets.count == 4 {
            let a = octets[0], b = octets[1]
            if a == 10 || a == 127 { return .local }
            if a == 192 && b == 168 { return .local }
            if a == 172 && (16...31).contains(b) { return .local }
            if a == 100 && (64...127).contains(b) { return .local } // Tailscale / CGNAT
        }
        return .remote
    }
}

public struct HostProfile: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var protocolKind: RemoteProtocolKind

    /// Single primary address (`192.168.0.2` or `home.example.com:3390`).
    public var address: String
    /// Optional explicit port override (used only when `address` does not include `:port`).
    public var portOverride: UInt16?
    /// Optional fallback address tucked into Advanced Options (e.g. WAN address when away from home).
    public var fallbackAddress: String
    /// Optional manual keyboard OS override (nil = auto from protocol).
    public var keyboardOSOverride: RemoteKeyboardOS?

    public var username: String
    public var domain: String
    public var sshAuthMethod: SSHAuthMethod
    public var codecPreference: VideoCodecPreference
    public var transportPreference: TransportPreference
    public var enableClipboard: Bool
    public var enableAudio: Bool
    public var enableMultiTouch: Bool
    public var desktopWidth: UInt32
    public var desktopHeight: UInt32

    public init(
        id: UUID = UUID(),
        name: String = "",
        protocolKind: RemoteProtocolKind = .rdp,
        address: String = "",
        portOverride: UInt16? = nil,
        fallbackAddress: String = "",
        keyboardOSOverride: RemoteKeyboardOS? = nil,
        username: String = "",
        domain: String = "",
        sshAuthMethod: SSHAuthMethod = .password,
        codecPreference: VideoCodecPreference = .avc444,
        transportPreference: TransportPreference = .autoUDP,
        enableClipboard: Bool = true,
        enableAudio: Bool = false,
        enableMultiTouch: Bool = false,
        desktopWidth: UInt32 = 1920,
        desktopHeight: UInt32 = 1200
    ) {
        self.id = id
        self.name = name
        self.protocolKind = protocolKind
        self.address = address
        self.portOverride = portOverride
        self.fallbackAddress = fallbackAddress
        self.keyboardOSOverride = keyboardOSOverride
        self.username = username
        self.domain = domain
        self.sshAuthMethod = sshAuthMethod
        self.codecPreference = codecPreference
        self.transportPreference = transportPreference
        self.enableClipboard = enableClipboard
        self.enableAudio = enableAudio
        self.enableMultiTouch = enableMultiTouch
        self.desktopWidth = desktopWidth
        self.desktopHeight = desktopHeight
    }

    public var effectiveKeyboardOS: RemoteKeyboardOS {
        keyboardOSOverride ?? protocolKind.defaultKeyboardOS
    }

    public var effectiveDisplayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return primaryEndpoint?.trimmedHost ?? "未命名主机"
    }

    public var primaryEndpoint: EndpointTarget? {
        AddressParser.parse(address, defaultPort: protocolKind.defaultPort, portOverride: portOverride)
    }

    public var fallbackEndpoint: EndpointTarget? {
        AddressParser.parse(fallbackAddress, defaultPort: protocolKind.defaultPort, portOverride: nil)
    }

    public var candidateEndpoints: [EndpointTarget] {
        var list: [EndpointTarget] = []
        if let primary = primaryEndpoint { list.append(primary) }
        if let fallback = fallbackEndpoint, fallback != primaryEndpoint {
            list.append(fallback)
        }
        return list
    }

    public var isValid: Bool {
        primaryEndpoint != nil
    }

    public var subtitleSummary: String {
        guard let primary = primaryEndpoint else { return "未配置地址" }
        let base = primary.port == protocolKind.defaultPort ? primary.trimmedHost : primary.displayAddress
        return "\(primary.inferredScope.rawValue) · \(base)"
    }

    // MARK: - Backward-Compatible Codable (migrates legacy lanEndpoint / wanEndpoint seamlessly)

    private enum CodingKeys: String, CodingKey {
        case id, name, protocolKind
        case address, portOverride, fallbackAddress, keyboardOSOverride
        case lanEndpoint, wanEndpoint // legacy keys
        case username, domain, sshAuthMethod, codecPreference, transportPreference
        case enableClipboard, enableAudio, enableMultiTouch, desktopWidth, desktopHeight
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decodeIfPresent(String.self, forKey: .name) ?? ""
        protocolKind = try c.decodeIfPresent(RemoteProtocolKind.self, forKey: .protocolKind) ?? .rdp
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        domain = try c.decodeIfPresent(String.self, forKey: .domain) ?? ""
        sshAuthMethod = try c.decodeIfPresent(SSHAuthMethod.self, forKey: .sshAuthMethod) ?? .password
        codecPreference = try c.decodeIfPresent(VideoCodecPreference.self, forKey: .codecPreference) ?? .avc444
        transportPreference = try c.decodeIfPresent(TransportPreference.self, forKey: .transportPreference) ?? .autoUDP
        enableClipboard = try c.decodeIfPresent(Bool.self, forKey: .enableClipboard) ?? true
        enableAudio = try c.decodeIfPresent(Bool.self, forKey: .enableAudio) ?? false
        enableMultiTouch = try c.decodeIfPresent(Bool.self, forKey: .enableMultiTouch) ?? false
        desktopWidth = try c.decodeIfPresent(UInt32.self, forKey: .desktopWidth) ?? 1920
        desktopHeight = try c.decodeIfPresent(UInt32.self, forKey: .desktopHeight) ?? 1200
        keyboardOSOverride = try c.decodeIfPresent(RemoteKeyboardOS.self, forKey: .keyboardOSOverride)

        if let savedAddress = try c.decodeIfPresent(String.self, forKey: .address) {
            address = savedAddress
            portOverride = try c.decodeIfPresent(UInt16.self, forKey: .portOverride)
            fallbackAddress = try c.decodeIfPresent(String.self, forKey: .fallbackAddress) ?? ""
        } else {
            // Migrate legacy v1 records
            let legacyLan = try c.decodeIfPresent(EndpointTarget.self, forKey: .lanEndpoint)
            let legacyWan = try c.decodeIfPresent(EndpointTarget.self, forKey: .wanEndpoint)
            let defPort = protocolKind.defaultPort
            let formatLegacy: (EndpointTarget?) -> String = { ep in
                guard let ep, ep.isConfigured else { return "" }
                return ep.port == defPort ? ep.trimmedHost : ep.displayAddress
            }
            if let lan = legacyLan, lan.isConfigured {
                address = formatLegacy(lan)
                fallbackAddress = formatLegacy(legacyWan)
            } else {
                address = formatLegacy(legacyWan)
                fallbackAddress = ""
            }
            portOverride = nil
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(protocolKind, forKey: .protocolKind)
        try c.encode(address, forKey: .address)
        try c.encodeIfPresent(portOverride, forKey: .portOverride)
        try c.encode(fallbackAddress, forKey: .fallbackAddress)
        try c.encodeIfPresent(keyboardOSOverride, forKey: .keyboardOSOverride)
        try c.encode(username, forKey: .username)
        try c.encode(domain, forKey: .domain)
        try c.encode(sshAuthMethod, forKey: .sshAuthMethod)
        try c.encode(codecPreference, forKey: .codecPreference)
        try c.encode(transportPreference, forKey: .transportPreference)
        try c.encode(enableClipboard, forKey: .enableClipboard)
        try c.encode(enableAudio, forKey: .enableAudio)
        try c.encode(enableMultiTouch, forKey: .enableMultiTouch)
        try c.encode(desktopWidth, forKey: .desktopWidth)
        try c.encode(desktopHeight, forKey: .desktopHeight)
    }
}
