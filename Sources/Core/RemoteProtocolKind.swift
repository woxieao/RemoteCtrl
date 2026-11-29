import Foundation

public enum RemoteSessionCategory: String, Codable, Sendable {
    case graphicalDesktop
    case terminalShell
}

public enum RemoteKeyboardOS: String, Codable, Sendable {
    case windows
    case macOS
    case linux
    case terminal
}

public enum RemoteProtocolKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case rdp = "rdp"
    case vnc = "vnc"
    case appleARD = "apple_ard"
    case ssh = "ssh"

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .rdp: "Windows RDP"
        case .vnc: "VNC 远程桌面"
        case .appleARD: "苹果远程桌面 (ARD)"
        case .ssh: "SSH 终端"
        }
    }

    public var shortTag: String {
        switch self {
        case .rdp: "RDP"
        case .vnc: "VNC"
        case .appleARD: "ARD"
        case .ssh: "SSH"
        }
    }

    public var systemImage: String {
        switch self {
        case .rdp: "pc"
        case .vnc: "display"
        case .appleARD: "desktopcomputer"
        case .ssh: "terminal"
        }
    }

    public var defaultPort: UInt16 {
        switch self {
        case .rdp: 3389
        case .vnc: 5900
        case .appleARD: 5900
        case .ssh: 22
        }
    }

    public var category: RemoteSessionCategory {
        switch self {
        case .rdp, .vnc, .appleARD: .graphicalDesktop
        case .ssh: .terminalShell
        }
    }

    public var defaultKeyboardOS: RemoteKeyboardOS {
        switch self {
        case .rdp: .windows
        case .appleARD: .macOS
        case .vnc: .linux
        case .ssh: .terminal
        }
    }
}
