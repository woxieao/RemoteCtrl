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

// MARK: - Protocol Capabilities & Base Engine

public struct EngineCapabilities: OptionSet, Sendable {
    public let rawValue: UInt32
    public init(rawValue: UInt32) { self.rawValue = rawValue }

    public static let dynamicResize = EngineCapabilities(rawValue: 1 << 0)
    public static let clipboardSync = EngineCapabilities(rawValue: 1 << 2)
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

/// Everything an engine needs to open one connection attempt.
public struct ConnectRequest: Sendable {
    public let endpoint: EndpointTarget
    public let credentials: ConnectionCredentials
    public let sshAuthMethod: SSHAuthMethod
    public let desktopWidth: UInt32
    public let desktopHeight: UInt32
    public let enableClipboard: Bool
    public let codec: VideoCodecPreference
    public let transport: TransportPreference

    public init(
        endpoint: EndpointTarget,
        credentials: ConnectionCredentials,
        sshAuthMethod: SSHAuthMethod = .password,
        desktopWidth: UInt32,
        desktopHeight: UInt32,
        enableClipboard: Bool,
        codec: VideoCodecPreference,
        transport: TransportPreference
    ) {
        self.endpoint = endpoint
        self.credentials = credentials
        self.sshAuthMethod = sshAuthMethod
        self.desktopWidth = desktopWidth
        self.desktopHeight = desktopHeight
        self.enableClipboard = enableClipboard
        self.codec = codec
        self.transport = transport
    }
}

public protocol RemoteSessionEngine: AnyObject, Sendable {
    var protocolKind: RemoteProtocolKind { get }
    var capabilities: EngineCapabilities { get }
    func connect(_ request: ConnectRequest)
    func disconnect()
    /// Sends a batch of inputs in order; each engine encodes them into its own wire format.
    func send(_ inputs: [RemoteInput])
}

// MARK: - Graphical Desktop Engine (RDP, VNC, Apple ARD)

public enum GraphicalSessionEvent: Sendable {
    case connected(width: Int, height: Int, transportSummary: String)
    case dynamicDisplayReady
    case disconnected(SessionError?)
    case frame(GraphicalFramePacket)
    case pointerShape(GraphicalPointerPacket)
    case pointerMoved(x: Int, y: Int)
    case clipboardReceived(String)
    case log(level: LogLevel, message: String)
}

public protocol GraphicalDesktopEngine: RemoteSessionEngine {
    var events: AsyncStream<GraphicalSessionEvent> { get }
    func sendClipboardText(_ text: String)
    func requestResize(width: UInt32, height: UInt32, scaleFactor: UInt32)
}

// MARK: - Terminal Shell Engine (SSH)

public enum TerminalSessionEvent: Sendable {
    case connected(banner: String)
    case disconnected(SessionError?)
    case output(Data)
    case log(level: LogLevel, message: String)
}

public protocol TerminalSessionEngine: RemoteSessionEngine {
    var events: AsyncStream<TerminalSessionEvent> { get }
    func resizeTerminal(columns: Int, rows: Int)
    /// Sends pre-encoded terminal response bytes (DSR/DA1 replies, TUI mouse tracking) straight to the PTY.
    func sendRaw(_ data: Data)
}
