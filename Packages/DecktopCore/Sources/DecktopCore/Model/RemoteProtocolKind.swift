import Foundation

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
}

public enum RemoteProtocolKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case rdp = "rdp"
    case vnc = "vnc"
    case appleARD = "apple_ard"
    case ssh = "ssh"

    public var id: String { rawValue }

    /// Short protocol tag used in logs, badges and Live Activity labels.
    public var shortTag: String {
        switch self {
        case .rdp: "RDP"
        case .vnc: "VNC"
        case .appleARD: "ARD"
        case .ssh: "SSH"
        }
    }

    public var defaultPort: UInt16 {
        switch self {
        case .rdp: 3389
        case .vnc, .appleARD: 5900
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
        case .vnc: .linux
        case .appleARD: .macOS
        case .ssh: .terminal
        }
    }
}
