import Foundation

extension VideoCodecPreference {
    public var displayTitle: String {
        switch self {
        case .avc444: "AVC 4:4:4（文字最锐利）"
        case .avc420: "AVC 4:2:0（弱网省流量）"
        case .remoteFX: "RemoteFX（兼容模式）"
        }
    }
}

extension TransportPreference {
    public var displayTitle: String {
        switch self {
        case .autoUDP: "自动（UDP 优先）"
        case .tcpOnly: "仅 TCP"
        }
    }
}

extension SSHAuthMethod {
    public var displayTitle: String {
        switch self {
        case .password: "密码认证"
        case .privateKey: "Ed25519 私钥"
        }
    }
}

extension NetworkScope {
    public var displayLabel: String {
        switch self {
        case .local: "局域网"
        case .remote: "公网"
        }
    }
}

extension HostProfile {
    public var effectiveDisplayName: String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        return primaryEndpoint?.trimmedHost ?? "未命名主机"
    }

    public var subtitleSummary: String {
        guard let primary = primaryEndpoint else { return "未配置地址" }
        let base = primary.port == protocolKind.defaultPort ? primary.trimmedHost : primary.displayAddress
        return "\(primary.inferredScope.displayLabel) · \(base)"
    }
}
