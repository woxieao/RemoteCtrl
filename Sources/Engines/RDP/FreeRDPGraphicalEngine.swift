import CoreGraphics
import Foundation

public final class FreeRDPGraphicalEngine: NSObject, GraphicalDesktopEngine, @unchecked Sendable {
    public let protocolKind: RemoteProtocolKind = .rdp
    public let capabilities: EngineCapabilities = [
        .dynamicResize,
        .clipboardSync
    ]

    private let bridge = FreeRDPClientBridge()
    private let continuation: AsyncStream<GraphicalSessionEvent>.Continuation
    public let events: AsyncStream<GraphicalSessionEvent>

    public override init() {
        var cont: AsyncStream<GraphicalSessionEvent>.Continuation!
        self.events = AsyncStream(bufferingPolicy: .bufferingNewest(8)) { c in
            cont = c
        }
        self.continuation = cont
        super.init()
        self.bridge.delegate = self
    }

    deinit {
        bridge.disconnect()
        continuation.finish()
    }

    public func connect(_ request: ConnectRequest) {
        let opts = DuoRDPConnectionOptions()
        opts.hostname = request.endpoint.host.trimmingCharacters(in: .whitespacesAndNewlines)
        opts.port = request.endpoint.port
        opts.username = request.credentials.username
        opts.password = request.credentials.password
        opts.domain = request.credentials.domain
        opts.desktopWidth = request.desktopWidth
        opts.desktopHeight = request.desktopHeight
        opts.desktopScaleFactor = 150
        opts.enableClipboard = request.enableClipboard

        switch request.codec {
        case .avc444: opts.codecMode = .AVC444
        case .avc420: opts.codecMode = .AVC420
        case .remoteFX: opts.codecMode = .remoteFX
        }

        switch request.transport {
        case .autoUDP: opts.transportMode = .autoUDP
        case .tcpOnly: opts.transportMode = .tcpOnly
        }

        bridge.connect(with: opts)
    }

    public func disconnect() {
        bridge.disconnect()
    }

    public func send(_ inputs: [RemoteInput]) {
        for input in inputs {
            for event in RDPInputEncoder.encode(input) {
                switch event {
                case let .mouse(flags, x, y):
                    bridge.sendMouseFlags(flags, x: x, y: y)
                case let .scancode(code, extended, down):
                    bridge.sendScancode(code, isDown: down, isExtended: extended)
                case let .unicode(unit, down):
                    bridge.sendUnicodeCodeUnit(unit, isDown: down)
                }
            }
        }
    }

    public func sendClipboardText(_ text: String) {
        bridge.sendClipboardText(text)
    }

    public func requestResize(width: UInt32, height: UInt32, scaleFactor: UInt32) {
        bridge.requestDesktopResizeWidth(width, height: height, scaleFactor: scaleFactor)
    }
}

extension FreeRDPGraphicalEngine: FreeRDPClientBridgeDelegate {
    public func bridgeDidConnect(withWidth width: Int32, height: Int32, transportSummary: String) {
        continuation.yield(.connected(width: Int(width), height: Int(height), transportSummary: "RDP · \(transportSummary)"))
    }

    public func bridgeDidReadyDynamicDisplay() {
        continuation.yield(.dynamicDisplayReady)
    }

    public func bridgeDidDisconnectWithErrorCode(_ errorCode: UInt32, message errorMessage: String?) {
        continuation.yield(.disconnected(SessionError.fromFreeRDP(code: errorCode, message: errorMessage)))
    }

    public func bridgeDidReceiveFrameBGRA(_ bgraData: Data, width: Int32, height: Int32, stride: Int32, dirtyRect: CGRect) {
        let packet = GraphicalFramePacket(
            bgraData: bgraData,
            width: Int(width),
            height: Int(height),
            stride: Int(stride),
            dirtyRect: dirtyRect,
            timestamp: CFAbsoluteTimeGetCurrent()
        )
        continuation.yield(.frame(packet))
    }

    public func bridgeDidUpdatePointerRGBA(_ rgbaData: Data?, width: Int32, height: Int32, hotspot: CGPoint, isNull: Bool, isDefault: Bool) {
        let packet = GraphicalPointerPacket(
            rgbaData: rgbaData,
            width: Int(width),
            height: Int(height),
            hotspot: hotspot,
            isNull: isNull,
            isDefault: isDefault
        )
        continuation.yield(.pointerShape(packet))
    }

    public func bridgeDidMovePointerTo(x: Int32, y: Int32) {
        continuation.yield(.pointerMoved(x: Int(x), y: Int(y)))
    }

    public func bridgeDidReceiveClipboardText(_ text: String) {
        continuation.yield(.clipboardReceived(text))
    }

    public func bridgeShouldTrustCertificateHost(_ host: String, port: UInt16, commonName: String, fingerprint: String, isMismatch: Bool) -> Bool {
        let endpointKey = "rdp:\(host):\(port)"
        let disposition = FingerprintTrust.evaluate(
            saved: KeychainStore.trustedFingerprint(for: endpointKey),
            presented: fingerprint,
            reportedMismatch: isMismatch
        )
        switch disposition {
        case let .firstSeen(normalized):
            KeychainStore.trustFingerprint(normalized, for: endpointKey)
            continuation.yield(.log(level: .info, message: "首次信任证书(TOFU) \(endpointKey) CN=\(commonName)"))
        case .unchanged:
            break
        case let .changed(_, normalized):
            KeychainStore.trustFingerprint(normalized, for: endpointKey)
            continuation.yield(.log(level: .warn, message: "证书指纹变化(\(endpointKey))，更新 TOFU 信任: \(normalized.prefix(16))..."))
        }
        return true
    }

    public func bridgeDidLogLevel(_ level: String, message: String) {
        let mapped: LogLevel = switch level.uppercased() {
        case "ERROR": .error
        case "WARN": .warn
        case "FOCUS": .focus
        case "DEBUG": .debug
        default: .info
        }
        continuation.yield(.log(level: mapped, message: message))
    }
}
