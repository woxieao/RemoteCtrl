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
        case .autoUDP: "UDP 优先（自动回退 TCP）"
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

public struct EndpointTarget: Codable, Hashable, Sendable {
    public var host: String
    public var port: UInt16

    public init(host: String = "", port: UInt16 = 3389) {
        self.host = host
        self.port = port
    }

    public var isConfigured: Bool {
        !host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && port > 0
    }

    public var displayAddress: String {
        "\(host.trimmingCharacters(in: .whitespacesAndNewlines)):\(port)"
    }
}

public struct HostProfile: Identifiable, Codable, Hashable, Sendable {
    public var id: UUID
    public var name: String
    public var protocolKind: RemoteProtocolKind
    public var lanEndpoint: EndpointTarget
    public var wanEndpoint: EndpointTarget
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
        name: String = "我的远程主机",
        protocolKind: RemoteProtocolKind = .rdp,
        lanEndpoint: EndpointTarget? = nil,
        wanEndpoint: EndpointTarget? = nil,
        username: String = "",
        domain: String = "",
        sshAuthMethod: SSHAuthMethod = .password,
        codecPreference: VideoCodecPreference = .avc444,
        transportPreference: TransportPreference = .autoUDP,
        enableClipboard: Bool = true,
        enableAudio: Bool = false,
        enableMultiTouch: Bool = true,
        desktopWidth: UInt32 = 1920,
        desktopHeight: UInt32 = 1200
    ) {
        self.id = id
        self.name = name
        self.protocolKind = protocolKind
        self.lanEndpoint = lanEndpoint ?? EndpointTarget(host: "", port: protocolKind.defaultPort)
        self.wanEndpoint = wanEndpoint ?? EndpointTarget(host: "", port: protocolKind.defaultPort)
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

    public var candidateEndpoints: [EndpointTarget] {
        var list: [EndpointTarget] = []
        if lanEndpoint.isConfigured { list.append(lanEndpoint) }
        if wanEndpoint.isConfigured { list.append(wanEndpoint) }
        return list
    }

    public var subtitleSummary: String {
        var parts: [String] = []
        if lanEndpoint.isConfigured { parts.append("LAN \(lanEndpoint.displayAddress)") }
        if wanEndpoint.isConfigured { parts.append("WAN \(wanEndpoint.displayAddress)") }
        return parts.isEmpty ? "未配置地址" : parts.joined(separator: " · ")
    }
}
