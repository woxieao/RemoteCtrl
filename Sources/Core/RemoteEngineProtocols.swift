import CoreGraphics
import Foundation

// MARK: - Unified Graphical Frame & Pointer Packets (Shared by RDP / VNC / Apple ARD)

public struct GraphicalFramePacket: Sendable {
    public let bgraData: Data
    public let width: Int
    public let height: Int
    public let stride: Int
    public let dirtyRect: CGRect
    public let timestamp: CFTimeInterval

    public init(
        bgraData: Data,
        width: Int,
        height: Int,
        stride: Int,
        dirtyRect: CGRect,
        timestamp: CFTimeInterval
    ) {
        self.bgraData = bgraData
        self.width = width
        self.height = height
        self.stride = stride
        self.dirtyRect = dirtyRect
        self.timestamp = timestamp
    }
}

public struct GraphicalPointerPacket: Sendable {
    public let rgbaData: Data?
    public let width: Int
    public let height: Int
    public let hotspot: CGPoint
    public let isNull: Bool
    public let isDefault: Bool

    public init(
        rgbaData: Data?,
        width: Int,
        height: Int,
        hotspot: CGPoint,
        isNull: Bool,
        isDefault: Bool
    ) {
        self.rgbaData = rgbaData
        self.width = width
        self.height = height
        self.hotspot = hotspot
        self.isNull = isNull
        self.isDefault = isDefault
    }
}

public struct RemotePointerFlags: OptionSet, Sendable {
    public let rawValue: UInt16
    public init(rawValue: UInt16) { self.rawValue = rawValue }

    public static let move = RemotePointerFlags(rawValue: 0x0800)
    public static let down = RemotePointerFlags(rawValue: 0x8000)
    public static let button1 = RemotePointerFlags(rawValue: 0x1000) // Left
    public static let button2 = RemotePointerFlags(rawValue: 0x2000) // Right
    public static let button3 = RemotePointerFlags(rawValue: 0x4000) // Middle
    public static let wheel = RemotePointerFlags(rawValue: 0x0200)
    public static let hWheel = RemotePointerFlags(rawValue: 0x0400)
    public static let wheelNegative = RemotePointerFlags(rawValue: 0x0100)
}

/// Protocol-agnostic key representation; each engine translates to its wire format
/// (RDP Scancode, X11 KeySym for VNC/ARD, or VT100/ANSI escape sequence for SSH).
public struct RemoteKeyDescriptor: Identifiable, Hashable, Sendable {
    public let id: String
    public let label: String
    public let rdpScancode: UInt16
    public let rdpExtended: Bool
    public let x11KeySym: UInt32
    public let ansiSequence: String?
    public let isModifier: Bool
    public let isFocusJumpKey: Bool

    public init(
        id: String? = nil,
        label: String,
        rdpScancode: UInt16,
        rdpExtended: Bool = false,
        x11KeySym: UInt32,
        ansiSequence: String? = nil,
        isModifier: Bool = false,
        isFocusJumpKey: Bool = false
    ) {
        self.id = id ?? label
        self.label = label
        self.rdpScancode = rdpScancode
        self.rdpExtended = rdpExtended
        self.x11KeySym = x11KeySym
        self.ansiSequence = ansiSequence
        self.isModifier = isModifier
        self.isFocusJumpKey = isFocusJumpKey
    }
}

// MARK: - Protocol Capabilities & Base Engine

public struct EngineCapabilities: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let dynamicResize = EngineCapabilities(rawValue: 1 << 0)
    public static let nativeMultiTouch = EngineCapabilities(rawValue: 1 << 1)
    public static let clipboardSync = EngineCapabilities(rawValue: 1 << 2)
    public static let remoteAudio = EngineCapabilities(rawValue: 1 << 3)
    public static let udpTransport = EngineCapabilities(rawValue: 1 << 4)
    public static let hardwareCursor = EngineCapabilities(rawValue: 1 << 5)
}

public struct ConnectionCredentials: Sendable {
    public let username: String
    public let password: String
    public let domain: String
    public let sshPrivateKeyPEM: String?

    public init(
        username: String,
        password: String,
        domain: String = "",
        sshPrivateKeyPEM: String? = nil
    ) {
        self.username = username
        self.password = password
        self.domain = domain
        self.sshPrivateKeyPEM = sshPrivateKeyPEM
    }
}

public protocol RemoteSessionEngine: AnyObject, Sendable {
    var protocolKind: RemoteProtocolKind { get }
    var capabilities: EngineCapabilities { get }
    func connect(profile: HostProfile, endpoint: EndpointTarget, credentials: ConnectionCredentials)
    func disconnect()
}

// MARK: - Graphical Desktop Engine (RDP, VNC, Apple ARD)

public enum GraphicalSessionEvent: Sendable {
    case connected(width: Int, height: Int, transportSummary: String)
    case dynamicDisplayReady
    case disconnected(error: String?)
    case frame(GraphicalFramePacket)
    case pointerShape(GraphicalPointerPacket)
    case pointerMoved(x: Int, y: Int)
    case clipboardReceived(String)
    case log(level: LogLevel, message: String)
}

public protocol GraphicalDesktopEngine: RemoteSessionEngine {
    var events: AsyncStream<GraphicalSessionEvent> { get }
    func sendMouse(flags: UInt16, x: UInt16, y: UInt16)
    func sendScroll(delta: Int16, horizontal: Bool, x: UInt16, y: UInt16)
    func sendKey(_ key: RemoteKeyDescriptor, isDown: Bool)
    func sendCombo(modifier: RemoteKeyDescriptor, asciiChar: Character)
    func sendText(_ text: String)
    func requestResize(width: UInt32, height: UInt32, scaleFactor: UInt32)
    func sendTouchBegin(id: Int32, x: Int32, y: Int32)
    func sendTouchUpdate(id: Int32, x: Int32, y: Int32)
    func sendTouchEnd(id: Int32, x: Int32, y: Int32)
}

// MARK: - Terminal Shell Engine (SSH)

public enum TerminalSessionEvent: Sendable {
    case connected(banner: String)
    case disconnected(error: String?)
    case output(Data)
    case titleChanged(String)
    case log(level: LogLevel, message: String)
}

public protocol TerminalSessionEngine: RemoteSessionEngine {
    var events: AsyncStream<TerminalSessionEvent> { get }
    func sendRawData(_ data: Data)
    func sendKey(_ key: RemoteKeyDescriptor, modifiers: Set<RemoteKeyDescriptor>)
    func sendText(_ text: String)
    func resizeTerminal(columns: Int, rows: Int)
}

// MARK: - Unified Engine Factory

public enum ActiveSessionEngine: Sendable {
    case graphical(any GraphicalDesktopEngine)
    case terminal(any TerminalSessionEngine)

    public var base: any RemoteSessionEngine {
        switch self {
        case let .graphical(eng): eng
        case let .terminal(eng): eng
        }
    }
}

public enum RemoteEngineFactory {
    public static func makeEngine(for kind: RemoteProtocolKind) -> ActiveSessionEngine {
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
