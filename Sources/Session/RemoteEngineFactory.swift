import Foundation

enum ActiveSessionEngine: Sendable {
    case graphical(any GraphicalDesktopEngine)
    case terminal(any TerminalSessionEngine)

    var base: any RemoteSessionEngine {
        switch self {
        case let .graphical(eng): eng
        case let .terminal(eng): eng
        }
    }
}

enum RemoteEngineFactory {
    static func makeEngine(for kind: RemoteProtocolKind) -> ActiveSessionEngine {
        switch kind {
        case .rdp:
            return .graphical(FreeRDPGraphicalEngine())
        case .vnc:
            return .graphical(RFBGraphicalEngine(protocolKind: .vnc))
        case .appleARD:
            return .graphical(RFBGraphicalEngine(protocolKind: .appleARD))
        case .ssh:
            return .terminal(SSHTerminalEngine())
        }
    }
}
