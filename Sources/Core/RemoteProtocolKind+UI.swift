import SwiftUI

/// Protocol-specific presentation metadata so views need no scattered `switch protocolKind`.
public struct ProtocolDescriptor: Sendable {
    public let displayName: String
    public let systemImage: String
    public let supportsUsername: Bool
    public let supportsDomain: Bool
    public let supportsVideoTuning: Bool
    public let supportsSSHKey: Bool
    public let usernamePlaceholder: String
    public let passwordPlaceholder: String
    public let setupHint: String?
}

extension RemoteProtocolKind {
    public var descriptor: ProtocolDescriptor {
        switch self {
        case .rdp:
            ProtocolDescriptor(
                displayName: "Windows RDP",
                systemImage: "pc",
                supportsUsername: true,
                supportsDomain: true,
                supportsVideoTuning: true,
                supportsSSHKey: false,
                usernamePlaceholder: "Windows 用户名 / 微软账号",
                passwordPlaceholder: "Windows 登录密码",
                setupHint: nil
            )
        case .vnc:
            ProtocolDescriptor(
                displayName: "VNC 远程桌面",
                systemImage: "display",
                supportsUsername: false,
                supportsDomain: false,
                supportsVideoTuning: false,
                supportsSSHKey: false,
                usernamePlaceholder: "用户名",
                passwordPlaceholder: "VNC 访问密码",
                setupHint: nil
            )
        case .appleARD:
            ProtocolDescriptor(
                displayName: "苹果远程桌面 (ARD)",
                systemImage: "desktopcomputer",
                supportsUsername: true,
                supportsDomain: false,
                supportsVideoTuning: false,
                supportsSSHKey: false,
                usernamePlaceholder: "macOS 用户名（VNC 密码模式可留空）",
                passwordPlaceholder: "屏幕共享 VNC 密码",
                setupHint: "在 Mac「系统设置 → 通用 → 共享 → 屏幕共享」中启用 VNC 密码即可直连。"
            )
        case .ssh:
            ProtocolDescriptor(
                displayName: "SSH 终端",
                systemImage: "terminal",
                supportsUsername: true,
                supportsDomain: false,
                supportsVideoTuning: false,
                supportsSSHKey: true,
                usernamePlaceholder: "SSH 用户名（如 root / ubuntu）",
                passwordPlaceholder: "SSH 登录密码",
                setupHint: nil
            )
        }
    }

    public var accentColor: Color {
        switch self {
        case .rdp: .blue
        case .vnc: .orange
        case .appleARD: .purple
        case .ssh: .green
        }
    }

    public var displayName: String { descriptor.displayName }
    public var systemImage: String { descriptor.systemImage }
}

extension RemoteKeyboardOS {
    public var displayTitle: String {
        switch self {
        case .windows: "Windows"
        case .macOS: "macOS"
        case .linux: "Linux"
        case .terminal: "终端"
        }
    }
}
