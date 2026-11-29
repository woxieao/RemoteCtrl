import CoreGraphics
import Foundation

public final class FreeRDPGraphicalEngine: NSObject, GraphicalDesktopEngine, @unchecked Sendable {
    public let protocolKind: RemoteProtocolKind = .rdp
    public let capabilities: EngineCapabilities = [
        .dynamicResize,
        .nativeMultiTouch,
        .clipboardSync,
        .udpTransport,
        .hardwareCursor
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

    public func connect(profile: HostProfile, endpoint: EndpointTarget, credentials: ConnectionCredentials) {
        let opts = DuoRDPConnectionOptions()
        opts.hostname = endpoint.host.trimmingCharacters(in: .whitespacesAndNewlines)
        opts.port = endpoint.port
        opts.username = credentials.username
        opts.password = credentials.password
        opts.domain = credentials.domain
        opts.desktopWidth = profile.desktopWidth
        opts.desktopHeight = profile.desktopHeight
        opts.desktopScaleFactor = 150
        opts.enableClipboard = profile.enableClipboard
        opts.enableMultiTouch = profile.enableMultiTouch

        switch profile.codecPreference {
        case .avc444: opts.codecMode = .AVC444
        case .avc420: opts.codecMode = .AVC420
        case .remoteFX: opts.codecMode = .remoteFX
        }

        switch profile.transportPreference {
        case .autoUDP: opts.transportMode = .autoUDP
        case .tcpOnly: opts.transportMode = .tcpOnly
        }

        bridge.connect(with: opts)
    }

    public func disconnect() {
        bridge.disconnect()
    }

    public func sendMouse(flags: UInt16, x: UInt16, y: UInt16) {
        bridge.sendMouseFlags(flags, x: x, y: y)
    }

    public func sendScroll(delta: Int16, horizontal: Bool, x: UInt16, y: UInt16) {
        guard delta != 0 else { return }
        let magnitude = UInt16(min(abs(Int(delta)), 0xFF))
        var flags: UInt16 = horizontal ? RemotePointerFlags.hWheel.rawValue : RemotePointerFlags.wheel.rawValue
        if delta < 0 {
            flags |= RemotePointerFlags.wheelNegative.rawValue
            flags |= ((0x0100 - magnitude) & 0x00FF)
        } else {
            flags |= (magnitude & 0x00FF)
        }
        bridge.sendMouseFlags(flags, x: x, y: y)
    }

    public func sendKey(_ key: RemoteKeyDescriptor, isDown: Bool) {
        bridge.sendScancode(key.rdpScancode, isDown: isDown, isExtended: key.rdpExtended)
    }

    public func sendCombo(modifier: RemoteKeyDescriptor, asciiChar: Character) {
        bridge.sendScancode(modifier.rdpScancode, isDown: true, isExtended: modifier.rdpExtended)
        if let sc = RemoteKeyboardPresets.rdpScancode(forASCII: asciiChar) {
            bridge.sendScancode(sc, isDown: true, isExtended: false)
            bridge.sendScancode(sc, isDown: false, isExtended: false)
        }
        bridge.sendScancode(modifier.rdpScancode, isDown: false, isExtended: modifier.rdpExtended)
    }

    public func sendText(_ text: String) {
        for scalar in text.utf16 {
            bridge.sendUnicodeCodeUnit(scalar, isDown: true)
            bridge.sendUnicodeCodeUnit(scalar, isDown: false)
        }
    }

    public func sendClipboardText(_ text: String) {
        bridge.sendClipboardText(text)
    }

    public func requestResize(width: UInt32, height: UInt32, scaleFactor: UInt32) {
        bridge.requestDesktopResizeWidth(width, height: height, scaleFactor: scaleFactor)
    }

    public func sendTouchBegin(id: Int32, x: Int32, y: Int32) {
        bridge.sendTouchBegin(withID: id, x: x, y: y)
    }

    public func sendTouchUpdate(id: Int32, x: Int32, y: Int32) {
        bridge.sendTouchUpdate(withID: id, x: x, y: y)
    }

    public func sendTouchEnd(id: Int32, x: Int32, y: Int32) {
        bridge.sendTouchEnd(withID: id, x: x, y: y)
    }
}

extension FreeRDPGraphicalEngine: FreeRDPClientBridgeDelegate {
    public func bridgeDidConnect(withWidth width: Int32, height: Int32, transportSummary: String) {
        continuation.yield(.connected(width: Int(width), height: Int(height), transportSummary: "RDP · \(transportSummary)"))
    }

    public func bridgeDidReadyDynamicDisplay() {
        continuation.yield(.dynamicDisplayReady)
    }

    public func bridgeDidDisconnectWithError(_ errorMessage: String?) {
        continuation.yield(.disconnected(error: errorMessage))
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
        if let saved = KeychainStore.trustedFingerprint(for: endpointKey) {
            if saved == fingerprint.lowercased() && !isMismatch {
                return true
            }
            continuation.yield(.log(level: .warn, message: "证书指纹变化(\(endpointKey))，更新 TOFU 信任: \(fingerprint.prefix(16))..."))
        } else {
            continuation.yield(.log(level: .info, message: "首次信任证书(TOFU) \(endpointKey) CN=\(commonName)"))
        }
        KeychainStore.trustFingerprint(fingerprint, for: endpointKey)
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
