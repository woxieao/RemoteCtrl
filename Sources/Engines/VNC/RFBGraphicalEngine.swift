import CommonCrypto
import CoreGraphics
import Foundation
import Network

/// Pure Swift 6 RFB 3.8 client powering both standard VNC (.vnc) and Apple Remote Desktop / macOS Screen Sharing (.appleARD).
/// Supports None (Type 1) & VNC-DES (Type 2) auth, Raw & CopyRect encodings, pointer/wheel, X11 KeySym keyboard, and clipboard sync.
/// Extension hook reserved for Apple DH (Security Type 30 / 35) macOS account login.
public final class RFBGraphicalEngine: GraphicalDesktopEngine, @unchecked Sendable {
    public let protocolKind: RemoteProtocolKind
    public let capabilities: EngineCapabilities = [.clipboardSync]

    private let continuation: AsyncStream<GraphicalSessionEvent>.Continuation
    public let events: AsyncStream<GraphicalSessionEvent>

    private let ioQueue = DispatchQueue(label: "com.remotectrl.rfb.io", qos: .userInteractive)
    private let stateLock = NSLock()
    private var connection: NWConnection?
    private var isStopped = false

    // Framebuffer state (owned by ioQueue)
    private var fbWidth: Int = 0
    private var fbHeight: Int = 0
    private var framebuffer = Data()
    private var buttonMask: UInt8 = 0
    private var readBuffer = Data()

    public init(protocolKind: RemoteProtocolKind) {
        self.protocolKind = protocolKind
        var cont: AsyncStream<GraphicalSessionEvent>.Continuation!
        self.events = AsyncStream(bufferingPolicy: .bufferingNewest(8)) { c in
            cont = c
        }
        self.continuation = cont
    }

    deinit {
        disconnect()
        continuation.finish()
    }

    public func connect(profile: HostProfile, endpoint: EndpointTarget, credentials: ConnectionCredentials) {
        disconnect()
        stateLock.withLock { isStopped = false }

        let host = endpoint.host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let nwPort = NWEndpoint.Port(rawValue: endpoint.port) else {
            continuation.yield(.disconnected(error: "无效端口号: \(endpoint.port)"))
            return
        }

        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        stateLock.withLock { connection = conn }

        continuation.yield(.log(level: .info, message: "[\(protocolKind.shortTag)] 连接 \(host):\(endpoint.port)..."))

        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                self.startHandshake(conn: conn, credentials: credentials)
            case let .failed(err):
                self.continuation.yield(.disconnected(error: "RFB 连接失败: \(err.localizedDescription)"))
            case .cancelled:
                break
            default:
                break
            }
        }
        conn.start(queue: ioQueue)
    }

    public func disconnect() {
        let conn: NWConnection? = stateLock.withLock {
            isStopped = true
            let c = connection
            connection = nil
            return c
        }
        conn?.cancel()
    }

    // MARK: - GraphicalDesktopEngine Input

    public func sendMouse(flags: UInt16, x: UInt16, y: UInt16) {
        let pFlags = RemotePointerFlags(rawValue: flags)
        ioQueue.async { [weak self] in
            guard let self else { return }
            if pFlags.contains(.button1) {
                if pFlags.contains(.down) { self.buttonMask |= 0x01 } else { self.buttonMask &= ~0x01 }
            }
            if pFlags.contains(.button3) {
                if pFlags.contains(.down) { self.buttonMask |= 0x02 } else { self.buttonMask &= ~0x02 }
            }
            if pFlags.contains(.button2) {
                if pFlags.contains(.down) { self.buttonMask |= 0x04 } else { self.buttonMask &= ~0x04 }
            }
            self.sendPointerPacket(mask: self.buttonMask, x: x, y: y)
        }
    }

    public func sendScroll(delta: Int16, horizontal: Bool, x: UInt16, y: UInt16) {
        guard delta != 0 else { return }
        ioQueue.async { [weak self] in
            guard let self else { return }
            let bit: UInt8
            if horizontal {
                bit = delta > 0 ? 0x20 : 0x40
            } else {
                bit = delta > 0 ? 0x08 : 0x10
            }
            self.sendPointerPacket(mask: self.buttonMask | bit, x: x, y: y)
            self.sendPointerPacket(mask: self.buttonMask, x: x, y: y)
        }
    }

    public func sendKey(_ key: RemoteKeyDescriptor, isDown: Bool) {
        ioQueue.async { [weak self] in
            self?.sendKeyEventPacket(keySym: key.x11KeySym, isDown: isDown)
        }
    }

    public func sendCombo(modifier: RemoteKeyDescriptor, asciiChar: Character) {
        guard let scalar = asciiChar.unicodeScalars.first else { return }
        let sym = UInt32(scalar.value)
        ioQueue.async { [weak self] in
            guard let self else { return }
            self.sendKeyEventPacket(keySym: modifier.x11KeySym, isDown: true)
            self.sendKeyEventPacket(keySym: sym, isDown: true)
            self.sendKeyEventPacket(keySym: sym, isDown: false)
            self.sendKeyEventPacket(keySym: modifier.x11KeySym, isDown: false)
        }
    }

    public func sendText(_ text: String) {
        ioQueue.async { [weak self] in
            guard let self else { return }
            for scalar in text.unicodeScalars {
                // Standard X11 Unicode KeySym mapping: 0x01000000 | codepoint for non-Latin1
                let keySym: UInt32 = scalar.value <= 0x00FF ? scalar.value : (0x0100_0000 | scalar.value)
                self.sendKeyEventPacket(keySym: keySym, isDown: true)
                self.sendKeyEventPacket(keySym: keySym, isDown: false)
            }
        }
    }

    public func sendClipboardText(_ text: String) {
        ioQueue.async { [weak self] in
            guard let self, let conn = self.connection else { return }
            let encoded = text.data(using: .isoLatin1) ?? Data(text.utf8)
            var pkt = Data([6, 0, 0, 0]) // RFC 6143 ClientCutText
            var lenBE = UInt32(encoded.count).bigEndian
            withUnsafeBytes(of: &lenBE) { pkt.append(contentsOf: $0) }
            pkt.append(encoded)
            self.send(conn: conn, data: pkt)
        }
    }

    public func requestResize(width: UInt32, height: UInt32, scaleFactor: UInt32) {
        // ExtendedDesktopSize pseudo-encoding can be added here when negotiated.
        _ = (width, height, scaleFactor)
    }

    public func sendTouchBegin(id: Int32, x: Int32, y: Int32) {
        sendMouse(flags: (RemotePointerFlags.button1.union(.down)).rawValue, x: UInt16(clamping: x), y: UInt16(clamping: y))
    }

    public func sendTouchUpdate(id: Int32, x: Int32, y: Int32) {
        sendMouse(flags: RemotePointerFlags.move.rawValue, x: UInt16(clamping: x), y: UInt16(clamping: y))
    }

    public func sendTouchEnd(id: Int32, x: Int32, y: Int32) {
        sendMouse(flags: RemotePointerFlags.button1.rawValue, x: UInt16(clamping: x), y: UInt16(clamping: y))
    }

    // MARK: - RFB 3.8 Handshake & Framebuffer Loop

    private func startHandshake(conn: NWConnection, credentials: ConnectionCredentials) {
        readBuffer.removeAll(keepingCapacity: true)
        readExact(conn: conn, length: 12) { [weak self] versionData in
            guard let self else { return }
            let serverVer = String(data: versionData, encoding: .ascii)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "unknown"
            self.continuation.yield(.log(level: .info, message: "RFB 服务端版本: \(serverVer)"))

            let clientVer = Data("RFB 003.008\n".utf8)
            self.send(conn: conn, data: clientVer)

            // Read number of security types
            self.readExact(conn: conn, length: 1) { countData in
                let count = Int(countData[0])
                guard count > 0 else {
                    self.continuation.yield(.disconnected(error: "RFB 服务端拒绝握手（无可用安全类型）"))
                    return
                }
                self.readExact(conn: conn, length: count) { typesData in
                    let types = Array(typesData)
                    self.continuation.yield(.log(level: .info, message: "RFB 支持安全类型: \(types)"))

                    if types.contains(1) && credentials.password.isEmpty {
                        self.send(conn: conn, data: Data([1]))
                        self.readSecurityResult(conn: conn)
                    } else if types.contains(2) {
                        // Standard VNC DES Challenge-Response (also supported by macOS Screen Sharing VNC password)
                        self.send(conn: conn, data: Data([2]))
                        self.readExact(conn: conn, length: 16) { challenge in
                            let response = Self.encryptVNCChallenge(challenge, password: credentials.password)
                            self.send(conn: conn, data: response)
                            self.readSecurityResult(conn: conn)
                        }
                    } else if types.contains(30) {
                        self.continuation.yield(.disconnected(
                            error: "检测到 macOS ARD 专属认证 (Security Type 30)。请在 macOS「系统设置 → 通用 → 共享 → 屏幕共享」中开启 VNC 密码选项，或等待后续版本合入 Apple DH Type 30 加密。"
                        ))
                    } else {
                        self.continuation.yield(.disconnected(error: "暂不支持的 VNC 安全认证类型: \(types)"))
                    }
                }
            }
        }
    }

    private func readSecurityResult(conn: NWConnection) {
        readExact(conn: conn, length: 4) { [weak self] res in
            guard let self else { return }
            let code = res.readUInt32BE(at: 0)
            guard code == 0 else {
                self.continuation.yield(.disconnected(error: "VNC/ARD 密码验证失败 (code=\(code))"))
                return
            }
            // ClientInit: shared-flag = 1
            self.send(conn: conn, data: Data([1]))
            self.readServerInit(conn: conn)
        }
    }

    private func readServerInit(conn: NWConnection) {
        readExact(conn: conn, length: 24) { [weak self] header in
            guard let self else { return }
            let w = Int(header.readUInt16BE(at: 0))
            let h = Int(header.readUInt16BE(at: 2))
            let nameLen = Int(header.readUInt32BE(at: 20))

            self.readExact(conn: conn, length: nameLen) { nameData in
                let desktopName = String(data: nameData, encoding: .utf8) ?? "Remote"
                self.fbWidth = max(1, w)
                self.fbHeight = max(1, h)
                self.framebuffer = Data(count: self.fbWidth * self.fbHeight * 4)

                self.configurePixelFormatBGRA32(conn: conn)
                self.configureEncodings(conn: conn)

                self.continuation.yield(.connected(
                    width: self.fbWidth,
                    height: self.fbHeight,
                    transportSummary: "\(self.protocolKind.shortTag) · RFB 3.8 (\(desktopName))"
                ))

                self.requestFramebufferUpdate(conn: conn, incremental: false)
                self.readNextServerMessage(conn: conn)
            }
        }
    }

    private func configurePixelFormatBGRA32(conn: NWConnection) {
        // SetPixelFormat (msg type 0): 32bpp, depth 24, little-endian, true-color, BGRA8888 (B=0, G=8, R=16)
        var msg = Data(count: 20)
        msg[0] = 0
        msg[4] = 32  // bits-per-pixel
        msg[5] = 24  // depth
        msg[6] = 0   // big-endian-flag = 0 (little endian)
        msg[7] = 1   // true-colour-flag = 1
        msg.writeUInt16BE(255, at: 8)   // red-max
        msg.writeUInt16BE(255, at: 10)  // green-max
        msg.writeUInt16BE(255, at: 12)  // blue-max
        msg[14] = 16 // red-shift
        msg[15] = 8  // green-shift
        msg[16] = 0  // blue-shift
        send(conn: conn, data: msg)
    }

    private func configureEncodings(conn: NWConnection) {
        // SetEncodings (msg type 2): CopyRect (1), Raw (0)
        let encodings: [Int32] = [1, 0]
        var msg = Data(count: 4 + encodings.count * 4)
        msg[0] = 2
        msg.writeUInt16BE(UInt16(encodings.count), at: 2)
        for (idx, enc) in encodings.enumerated() {
            msg.writeUInt32BE(UInt32(bitPattern: enc), at: 4 + idx * 4)
        }
        send(conn: conn, data: msg)
    }

    private func requestFramebufferUpdate(conn: NWConnection, incremental: Bool) {
        var msg = Data(count: 10)
        msg[0] = 3
        msg[1] = incremental ? 1 : 0
        msg.writeUInt16BE(0, at: 2)
        msg.writeUInt16BE(0, at: 4)
        msg.writeUInt16BE(UInt16(clamping: fbWidth), at: 6)
        msg.writeUInt16BE(UInt16(clamping: fbHeight), at: 8)
        send(conn: conn, data: msg)
    }

    private func readNextServerMessage(conn: NWConnection) {
        let stopped = stateLock.withLock { isStopped }
        guard !stopped else { return }

        readExact(conn: conn, length: 1) { [weak self] typeData in
            guard let self else { return }
            let msgType = typeData[0]
            switch msgType {
            case 0: // FramebufferUpdate
                self.readExact(conn: conn, length: 3) { hdr in
                    let rectCount = Int(hdr.readUInt16BE(at: 1))
                    self.readRectangles(conn: conn, remaining: rectCount, dirtyUnion: .null)
                }
            case 1: // SetColourMapEntries
                self.readExact(conn: conn, length: 5) { hdr in
                    let count = Int(hdr.readUInt16BE(at: 3))
                    self.readExact(conn: conn, length: count * 6) { _ in
                        self.readNextServerMessage(conn: conn)
                    }
                }
            case 2: // Bell
                self.readNextServerMessage(conn: conn)
            case 3: // ServerCutText
                self.readExact(conn: conn, length: 7) { hdr in
                    let len = Int(hdr.readUInt32BE(at: 3))
                    self.readExact(conn: conn, length: len) { textData in
                        if let str = String(data: textData, encoding: .utf8) ?? String(data: textData, encoding: .isoLatin1) {
                            self.continuation.yield(.clipboardReceived(str))
                        }
                        self.readNextServerMessage(conn: conn)
                    }
                }
            default:
                self.continuation.yield(.disconnected(error: "未知 RFB 服务端消息类型: \(msgType)"))
            }
        }
    }

    private func readRectangles(conn: NWConnection, remaining: Int, dirtyUnion: CGRect) {
        guard remaining > 0 else {
            let finalDirty = dirtyUnion.isNull ? CGRect(x: 0, y: 0, width: fbWidth, height: fbHeight) : dirtyUnion
            let packet = GraphicalFramePacket(
                bgraData: framebuffer,
                width: fbWidth,
                height: fbHeight,
                stride: fbWidth * 4,
                dirtyRect: finalDirty,
                timestamp: CFAbsoluteTimeGetCurrent()
            )
            continuation.yield(.frame(packet))
            requestFramebufferUpdate(conn: conn, incremental: true)
            readNextServerMessage(conn: conn)
            return
        }

        readExact(conn: conn, length: 12) { [weak self] rectHdr in
            guard let self else { return }
            let x = Int(rectHdr.readUInt16BE(at: 0))
            let y = Int(rectHdr.readUInt16BE(at: 2))
            let w = Int(rectHdr.readUInt16BE(at: 4))
            let h = Int(rectHdr.readUInt16BE(at: 6))
            let encoding = Int32(bitPattern: rectHdr.readUInt32BE(at: 8))
            let rect = CGRect(x: x, y: y, width: w, height: h)
            let nextDirty = dirtyUnion.isNull ? rect : dirtyUnion.union(rect)

            switch encoding {
            case 0: // Raw BGRA32
                let byteLen = w * h * 4
                self.readExact(conn: conn, length: byteLen) { pixels in
                    self.blitRaw(pixels: pixels, x: x, y: y, w: w, h: h)
                    self.readRectangles(conn: conn, remaining: remaining - 1, dirtyUnion: nextDirty)
                }
            case 1: // CopyRect
                self.readExact(conn: conn, length: 4) { srcData in
                    let srcX = Int(srcData.readUInt16BE(at: 0))
                    let srcY = Int(srcData.readUInt16BE(at: 2))
                    self.copyRect(srcX: srcX, srcY: srcY, dstX: x, dstY: y, w: w, h: h)
                    self.readRectangles(conn: conn, remaining: remaining - 1, dirtyUnion: nextDirty)
                }
            default:
                self.continuation.yield(.disconnected(error: "收到未协商的 RFB 编码类型: \(encoding)"))
            }
        }
    }

    private func blitRaw(pixels: Data, x: Int, y: Int, w: Int, h: Int) {
        guard w > 0, h > 0, x >= 0, y >= 0, x + w <= fbWidth, y + h <= fbHeight else { return }
        let fbStride = fbWidth * 4
        let rowBytes = w * 4
        framebuffer.withUnsafeMutableBytes { dstRaw in
            pixels.withUnsafeBytes { srcRaw in
                guard let dstBase = dstRaw.baseAddress, let srcBase = srcRaw.baseAddress else { return }
                for row in 0..<h {
                    let dstOffset = (y + row) * fbStride + x * 4
                    let srcOffset = row * rowBytes
                    memcpy(dstBase.advanced(by: dstOffset), srcBase.advanced(by: srcOffset), rowBytes)
                }
            }
        }
    }

    private func copyRect(srcX: Int, srcY: Int, dstX: Int, dstY: Int, w: Int, h: Int) {
        guard w > 0, h > 0,
              srcX >= 0, srcY >= 0, srcX + w <= fbWidth, srcY + h <= fbHeight,
              dstX >= 0, dstY >= 0, dstX + w <= fbWidth, dstY + h <= fbHeight else { return }
        let fbStride = fbWidth * 4
        let rowBytes = w * 4
        var temp = Data(count: rowBytes * h)
        framebuffer.withUnsafeBytes { srcRaw in
            temp.withUnsafeMutableBytes { tmpRaw in
                guard let s = srcRaw.baseAddress, let t = tmpRaw.baseAddress else { return }
                for row in 0..<h {
                    memcpy(t.advanced(by: row * rowBytes), s.advanced(by: (srcY + row) * fbStride + srcX * 4), rowBytes)
                }
            }
        }
        blitRaw(pixels: temp, x: dstX, y: dstY, w: w, h: h)
    }

    private func sendPointerPacket(mask: UInt8, x: UInt16, y: UInt16) {
        guard let conn = stateLock.withLock({ connection }) else { return }
        var msg = Data(count: 6)
        msg[0] = 5
        msg[1] = mask
        msg.writeUInt16BE(x, at: 2)
        msg.writeUInt16BE(y, at: 4)
        send(conn: conn, data: msg)
    }

    private func sendKeyEventPacket(keySym: UInt32, isDown: Bool) {
        guard let conn = stateLock.withLock({ connection }) else { return }
        var msg = Data(count: 8)
        msg[0] = 4
        msg[1] = isDown ? 1 : 0
        msg.writeUInt32BE(keySym, at: 4)
        send(conn: conn, data: msg)
    }

    private func send(conn: NWConnection, data: Data) {
        conn.send(content: data, completion: .idempotent)
    }

    private func readExact(conn: NWConnection, length: Int, completion: @escaping @Sendable (Data) -> Void) {
        if readBuffer.count >= length {
            let chunk = readBuffer.prefix(length)
            readBuffer.removeFirst(length)
            completion(Data(chunk))
            return
        }
        let needed = max(1, length - readBuffer.count)
        conn.receive(minimumIncompleteLength: needed, maximumLength: max(needed, 65536)) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let error {
                self.continuation.yield(.disconnected(error: "RFB 读取错误: \(error.localizedDescription)"))
                return
            }
            if let data, !data.isEmpty {
                self.readBuffer.append(data)
            } else if isComplete {
                self.continuation.yield(.disconnected(error: "远端关闭了 VNC/ARD 连接"))
                return
            }
            self.readExact(conn: conn, length: length, completion: completion)
        }
    }

    /// Standard RFB DES challenge encryption (per RFC 6143: each password byte has its bit order reversed).
    private static func encryptVNCChallenge(_ challenge: Data, password: String) -> Data {
        var keyBytes = [UInt8](repeating: 0, count: 8)
        let pwdBytes = Array(password.utf8.prefix(8))
        for i in 0..<pwdBytes.count {
            keyBytes[i] = reverseBits(pwdBytes[i])
        }

        var output = [UInt8](repeating: 0, count: 16)
        var outLen: size_t = 0
        challenge.withUnsafeBytes { inRaw in
            _ = CCCrypt(
                CCOperation(kCCEncrypt),
                CCAlgorithm(kCCAlgorithmDES),
                CCOptions(kCCOptionECBMode),
                keyBytes,
                kCCKeySizeDES,
                nil,
                inRaw.baseAddress,
                16,
                &output,
                output.count,
                &outLen
            )
        }
        return Data(output)
    }

    private static func reverseBits(_ byte: UInt8) -> UInt8 {
        var b = byte
        b = ((b & 0xF0) >> 4) | ((b & 0x0F) << 4)
        b = ((b & 0xCC) >> 2) | ((b & 0x33) << 2)
        b = ((b & 0xAA) >> 1) | ((b & 0x55) << 1)
        return b
    }
}

private extension Data {
    func readUInt16BE(at offset: Int) -> UInt16 {
        (UInt16(self[offset]) << 8) | UInt16(self[offset + 1])
    }

    func readUInt32BE(at offset: Int) -> UInt32 {
        (UInt32(self[offset]) << 24)
            | (UInt32(self[offset + 1]) << 16)
            | (UInt32(self[offset + 2]) << 8)
            | UInt32(self[offset + 3])
    }

    mutating func writeUInt16BE(_ value: UInt16, at offset: Int) {
        self[offset] = UInt8((value >> 8) & 0xFF)
        self[offset + 1] = UInt8(value & 0xFF)
    }

    mutating func writeUInt32BE(_ value: UInt32, at offset: Int) {
        self[offset] = UInt8((value >> 24) & 0xFF)
        self[offset + 1] = UInt8((value >> 16) & 0xFF)
        self[offset + 2] = UInt8((value >> 8) & 0xFF)
        self[offset + 3] = UInt8(value & 0xFF)
    }
}
