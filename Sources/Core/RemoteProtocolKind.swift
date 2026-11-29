import Foundation
import SwiftUI

public enum RemoteSessionCategory: String, Codable, Sendable {
    case graphicalDesktop
    case terminalShell
}

public enum RemoteKeyboardOS: String, Codable, CaseIterable, Identifiable, Sendable {
    case windows
    case macOS
    case linux
    case terminal

    public var id: String { rawValue }

    public var displayTitle: String {
        switch self {
        case .windows: "Windows"
        case .macOS: "macOS"
        case .linux: "Linux"
        case .terminal: "终端"
        }
    }
}

/// Converges protocol-specific UI metadata & capabilities so views need no scattered `switch protocolKind`.
public struct ProtocolDescriptor: Sendable {
    public let displayName: String
    public let shortTag: String
    public let systemImage: String
    public let defaultPort: UInt16
    public let category: RemoteSessionCategory
    public let defaultKeyboardOS: RemoteKeyboardOS
    public let supportsUsername: Bool
    public let supportsDomain: Bool
    public let supportsAudio: Bool
    public let supportsVideoTuning: Bool
    public let supportsSSHKey: Bool
    public let usernamePlaceholder: String
    public let passwordPlaceholder: String
    public let setupHint: String?
}

public enum RemoteProtocolKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case rdp = "rdp"
    case vnc = "vnc"
    case appleARD = "apple_ard"
    case ssh = "ssh"

    public var id: String { rawValue }

    public var descriptor: ProtocolDescriptor {
        switch self {
        case .rdp:
            ProtocolDescriptor(
                displayName: "Windows RDP",
                shortTag: "RDP",
                systemImage: "pc",
                defaultPort: 3389,
                category: .graphicalDesktop,
                defaultKeyboardOS: .windows,
                supportsUsername: true,
                supportsDomain: true,
                supportsAudio: true,
                supportsVideoTuning: true,
                supportsSSHKey: false,
                usernamePlaceholder: "Windows 用户名 / 微软账号",
                passwordPlaceholder: "Windows 登录密码",
                setupHint: nil
            )
        case .vnc:
            ProtocolDescriptor(
                displayName: "VNC 远程桌面",
                shortTag: "VNC",
                systemImage: "display",
                defaultPort: 5900,
                category: .graphicalDesktop,
                defaultKeyboardOS: .linux,
                supportsUsername: false,
                supportsDomain: false,
                supportsAudio: false,
                supportsVideoTuning: false,
                supportsSSHKey: false,
                usernamePlaceholder: "用户名",
                passwordPlaceholder: "VNC 访问密码",
                setupHint: nil
            )
        case .appleARD:
            ProtocolDescriptor(
                displayName: "苹果远程桌面 (ARD)",
                shortTag: "ARD",
                systemImage: "desktopcomputer",
                defaultPort: 5900,
                category: .graphicalDesktop,
                defaultKeyboardOS: .macOS,
                supportsUsername: true,
                supportsDomain: false,
                supportsAudio: false,
                supportsVideoTuning: false,
                supportsSSHKey: false,
                usernamePlaceholder: "macOS 用户名（VNC 密码模式可留空）",
                passwordPlaceholder: "屏幕共享 VNC 密码",
                setupHint: "在 Mac「系统设置 → 通用 → 共享 → 屏幕共享」中启用 VNC 密码即可直连。"
            )
        case .ssh:
            ProtocolDescriptor(
                displayName: "SSH 终端",
                shortTag: "SSH",
                systemImage: "terminal",
                defaultPort: 22,
                category: .terminalShell,
                defaultKeyboardOS: .terminal,
                supportsUsername: true,
                supportsDomain: false,
                supportsAudio: false,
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

    // Convenience forwarding properties for readability
    public var displayName: String { descriptor.displayName }
    public var shortTag: String { descriptor.shortTag }
    public var systemImage: String { descriptor.systemImage }
    public var defaultPort: UInt16 { descriptor.defaultPort }
    public var category: RemoteSessionCategory { descriptor.category }
    public var defaultKeyboardOS: RemoteKeyboardOS { descriptor.defaultKeyboardOS }
}
