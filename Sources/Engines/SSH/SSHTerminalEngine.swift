import CryptoKit
import Foundation
import NIOCore
import NIOFoundationCompat
import NIOPosix
import NIOSSH

/// Encrypted SSH-2 terminal engine powered by `apple/swift-nio-ssh`.
/// Supports password and unencrypted Ed25519 private key authentication, SHA-256 host key TOFU via Keychain,
/// and interactive `xterm-256color` PTY shell sessions with live `WindowChangeRequest` resizing.
public final class SSHTerminalEngine: TerminalSessionEngine, @unchecked Sendable {
    public let protocolKind: RemoteProtocolKind = .ssh
    public let capabilities: EngineCapabilities = [.dynamicResize, .clipboardSync]

    private let continuation: AsyncStream<TerminalSessionEvent>.Continuation
    public let events: AsyncStream<TerminalSessionEvent>

    private let eventLoopGroup = MultiThreadedEventLoopGroup(numberOfThreads: 1)
    private let stateLock = NSLock()
    private var currentGeneration: UInt64 = 0
    private var rootChannel: (any Channel)?
    private var sessionChannel: (any Channel)?
    private var terminalColumns: Int = 80
    private var terminalRows: Int = 24
    private var didEmitDisconnect: Bool = false
    private var inputEncoder = VT100InputEncoder()

    public init() {
        var cont: AsyncStream<TerminalSessionEvent>.Continuation!
        self.events = AsyncStream(bufferingPolicy: .bufferingNewest(64)) { c in
            cont = c
        }
        self.continuation = cont
    }

    deinit {
        closeCurrentChannels(incrementGeneration: true)
        continuation.finish()
        eventLoopGroup.shutdownGracefully { _ in }
    }

    public func connect(_ request: ConnectRequest) {
        let gen: UInt64 = stateLock.withLock {
            currentGeneration &+= 1
            didEmitDisconnect = false
            inputEncoder = VT100InputEncoder()
            return currentGeneration
        }
        closeCurrentChannels(incrementGeneration: false)

        let host = request.endpoint.host.trimmingCharacters(in: .whitespacesAndNewlines)
        let port = Int(request.endpoint.port)
        let username = request.credentials.username.trimmingCharacters(in: .whitespacesAndNewlines)

        guard !host.isEmpty, (1...65535).contains(port) else {
            emitDisconnectIfCurrent(generation: gen, error: .protocolError(code: -1, message: "无效 SSH 地址或端口"))
            return
        }
        guard !username.isEmpty else {
            emitDisconnectIfCurrent(generation: gen, error: .authenticationFailed("请填写 SSH 登录用户名"))
            return
        }

        let authOffer: SSHUserAuthDelegate.OfferKind
        switch request.sshAuthMethod {
        case .password:
            authOffer = .password(request.credentials.password)
        case .privateKey:
            do {
                let seed = try OpenSSHEd25519KeyParser.parseSeed(from: request.credentials.sshPrivateKeyPEM ?? "")
                let signingKey = try Curve25519.Signing.PrivateKey(rawRepresentation: seed)
                authOffer = .privateKey(NIOSSHPrivateKey(ed25519Key: signingKey))
            } catch let keyError as OpenSSHKeyError {
                emitDisconnectIfCurrent(generation: gen, error: .authenticationFailed(keyError.localizedSummary))
                return
            } catch {
                emitDisconnectIfCurrent(
                    generation: gen,
                    error: .authenticationFailed("Ed25519 私钥初始化失败: \(error.localizedDescription)")
                )
                return
            }
        }

        let endpointKey = "ssh:\(host):\(request.endpoint.port)"
        let authDelegate = SSHUserAuthDelegate(username: username, offer: authOffer)
        let negotiatedAlgorithmBox = LockedStringBox("ssh")

        let hostKeyDelegate = SSHHostKeyTOFUDelegate(endpointKey: endpointKey) { [weak self] level, message, alg in
            negotiatedAlgorithmBox.set(alg)
            self?.emitIfCurrent(generation: gen, event: .log(level: level, message: message))
        }

        let lastPipelineError = LockedErrorBox()
        let onPipelineError: @Sendable (any Error) -> Void = { error in
            lastPipelineError.recordIfFirst(error)
        }
        let onOutput: @Sendable (Data) -> Void = { [weak self] data in
            self?.emitIfCurrent(generation: gen, event: .output(data))
        }
        let onExitLog: @Sendable (Int) -> Void = { [weak self] code in
            self?.emitIfCurrent(generation: gen, event: .log(level: .info, message: "远端进程退出 (code=\(code))"))
        }

        emitIfCurrent(generation: gen, event: .log(level: .info, message: "[SSH] 连接 \(host):\(port) (user=\(username))..."))

        let bootstrap = ClientBootstrap(group: eventLoopGroup)
            .channelOption(ChannelOptions.socket(SocketOptionLevel(SOL_SOCKET), SO_REUSEADDR), value: 1)
            .channelOption(ChannelOptions.socket(SocketOptionLevel(IPPROTO_TCP), TCP_NODELAY), value: 1)
            .connectTimeout(.seconds(12))
            .channelInitializer { channel in
                channel.eventLoop.makeCompletedFuture {
                    let sshHandler = NIOSSHHandler(
                        role: .client(
                            .init(
                                userAuthDelegate: authDelegate,
                                serverAuthDelegate: hostKeyDelegate
                            )
                        ),
                        allocator: channel.allocator,
                        inboundChildChannelInitializer: nil
                    )
                    try channel.pipeline.syncOperations.addHandler(sshHandler)
                    try channel.pipeline.syncOperations.addHandler(SSHRootErrorHandler(onError: onPipelineError))
                }
            }

        bootstrap.connect(host: host, port: port).whenComplete { [weak self] result in
            guard let self else { return }
            switch result {
            case let .failure(error):
                self.emitDisconnectIfCurrent(
                    generation: gen,
                    error: Self.classifyError(error, authDelegate: authDelegate)
                )

            case let .success(channel):
                let stillCurrent: Bool = self.stateLock.withLock {
                    guard self.currentGeneration == gen else { return false }
                    self.rootChannel = channel
                    return true
                }
                guard stillCurrent else {
                    channel.close(promise: nil)
                    return
                }

                channel.closeFuture.whenComplete { [weak self] _ in
                    guard let self else { return }
                    let err = Self.classifyDisconnect(
                        recordedError: lastPipelineError.take(),
                        authDelegate: authDelegate
                    )
                    self.emitDisconnectIfCurrent(generation: gen, error: err)
                }

                self.openInteractiveShellChannel(
                    on: channel,
                    generation: gen,
                    authDelegate: authDelegate,
                    negotiatedAlgorithmBox: negotiatedAlgorithmBox,
                    lastPipelineError: lastPipelineError,
                    onOutput: onOutput,
                    onExitLog: onExitLog,
                    onPipelineError: onPipelineError
                )
            }
        }
    }

    public func disconnect() {
        closeCurrentChannels(incrementGeneration: true)
    }

    public func send(_ inputs: [RemoteInput]) {
        let (channel, bytes): ((any Channel)?, [UInt8]) = stateLock.withLock {
            var encoded: [UInt8] = []
            for input in inputs {
                encoded += self.inputEncoder.encode(input)
            }
            return (self.sessionChannel, encoded)
        }
        guard let channel, !bytes.isEmpty else { return }

        var buffer = channel.allocator.buffer(capacity: bytes.count)
        buffer.writeBytes(bytes)
        let payload = SSHChannelData(type: .channel, data: .byteBuffer(buffer))
        channel.writeAndFlush(payload, promise: nil)
    }

    public func sendRaw(_ data: Data) {
        guard !data.isEmpty else { return }
        let channel: (any Channel)? = stateLock.withLock { self.sessionChannel }
        guard let channel else { return }

        var buffer = channel.allocator.buffer(capacity: data.count)
        buffer.writeBytes(data)
        let payload = SSHChannelData(type: .channel, data: .byteBuffer(buffer))
        channel.writeAndFlush(payload, promise: nil)
    }

    public func resizeTerminal(columns: Int, rows: Int) {
        let cols = max(20, columns)
        let rws = max(5, rows)
        let channel: (any Channel)? = stateLock.withLock {
            self.terminalColumns = cols
            self.terminalRows = rws
            return self.sessionChannel
        }
        guard let channel else { return }
        let event = SSHChannelRequestEvent.WindowChangeRequest(
            terminalCharacterWidth: cols,
            terminalRowHeight: rws,
            terminalPixelWidth: 0,
            terminalPixelHeight: 0
        )
        channel.triggerUserOutboundEvent(event, promise: nil)
    }

    // MARK: - Private Session Channel & PTY Setup

    private func openInteractiveShellChannel(
        on rootChannel: any Channel,
        generation: UInt64,
        authDelegate: SSHUserAuthDelegate,
        negotiatedAlgorithmBox: LockedStringBox,
        lastPipelineError: LockedErrorBox,
        onOutput: @escaping @Sendable (Data) -> Void,
        onExitLog: @escaping @Sendable (Int) -> Void,
        onPipelineError: @escaping @Sendable (any Error) -> Void
    ) {
        let childFuture: EventLoopFuture<any Channel> = rootChannel.eventLoop.flatSubmit {
            let promise = rootChannel.eventLoop.makePromise(of: (any Channel).self)
            do {
                let sshHandler = try rootChannel.pipeline.syncOperations.handler(type: NIOSSHHandler.self)
                sshHandler.createChannel(promise, channelType: .session) { childChannel, channelType in
                    guard channelType == .session else {
                        return childChannel.eventLoop.makeFailedFuture(SSHSessionChannelError.invalidChannelType)
                    }
                    return childChannel.setOption(ChannelOptions.allowRemoteHalfClosure, value: true).flatMap {
                        childChannel.eventLoop.makeCompletedFuture {
                            let handler = SSHSessionChannelHandler(
                                onOutput: onOutput,
                                onExitStatus: onExitLog,
                                onError: onPipelineError
                            )
                            try childChannel.pipeline.syncOperations.addHandler(handler)
                        }
                    }
                }
            } catch {
                promise.fail(error)
            }
            return promise.futureResult
        }

        childFuture.whenComplete { [weak self] result in
            guard let self else { return }
            switch result {
            case let .failure(error):
                let classified = Self.classifyError(error, authDelegate: authDelegate)
                self.emitDisconnectIfCurrent(generation: generation, error: classified)
                rootChannel.close(promise: nil)

            case let .success(child):
                let sizeAndValid: (cols: Int, rows: Int, valid: Bool) = self.stateLock.withLock {
                    guard self.currentGeneration == generation else {
                        return (80, 24, false)
                    }
                    self.sessionChannel = child
                    return (self.terminalColumns, self.terminalRows, true)
                }
                guard sizeAndValid.valid else {
                    child.close(promise: nil)
                    rootChannel.close(promise: nil)
                    return
                }

                child.closeFuture.whenComplete { [weak self] _ in
                    guard let self else { return }
                    let err = Self.classifyDisconnect(
                        recordedError: lastPipelineError.take(),
                        authDelegate: authDelegate
                    )
                    self.emitDisconnectIfCurrent(generation: generation, error: err)
                    rootChannel.close(promise: nil)
                }

                let ptyReq = SSHChannelRequestEvent.PseudoTerminalRequest(
                    wantReply: true,
                    term: "xterm-256color",
                    terminalCharacterWidth: sizeAndValid.cols,
                    terminalRowHeight: sizeAndValid.rows,
                    terminalPixelWidth: 0,
                    terminalPixelHeight: 0,
                    terminalModes: SSHTerminalModes([:])
                )
                let shellReq = SSHChannelRequestEvent.ShellRequest(wantReply: true)

                child.triggerUserOutboundEvent(ptyReq).flatMap {
                    child.triggerUserOutboundEvent(shellReq)
                }.whenComplete { [weak self] shellResult in
                    guard let self else { return }
                    switch shellResult {
                    case .success:
                        let alg = negotiatedAlgorithmBox.get()
                        self.emitIfCurrent(
                            generation: generation,
                            event: .connected(banner: "\(alg) · xterm-256color")
                        )
                    case let .failure(error):
                        self.emitDisconnectIfCurrent(
                            generation: generation,
                            error: Self.classifyError(error, authDelegate: authDelegate)
                        )
                        rootChannel.close(promise: nil)
                    }
                }
            }
        }
    }

    private func closeCurrentChannels(incrementGeneration: Bool) {
        let (session, root): ((any Channel)?, (any Channel)?) = stateLock.withLock {
            if incrementGeneration {
                currentGeneration &+= 1
            }
            let s = sessionChannel
            let r = rootChannel
            sessionChannel = nil
            rootChannel = nil
            return (s, r)
        }
        session?.close(promise: nil)
        root?.close(promise: nil)
    }

    private func emitIfCurrent(generation: UInt64, event: TerminalSessionEvent) {
        let isCurrent = stateLock.withLock { currentGeneration == generation }
        guard isCurrent else { return }
        continuation.yield(event)
    }

    private func emitDisconnectIfCurrent(generation: UInt64, error: SessionError?) {
        let shouldEmit: Bool = stateLock.withLock {
            guard currentGeneration == generation, !didEmitDisconnect else { return false }
            didEmitDisconnect = true
            sessionChannel = nil
            rootChannel = nil
            return true
        }
        guard shouldEmit else { return }
        continuation.yield(.disconnected(error))
    }

    private static func classifyDisconnect(
        recordedError: (any Error)?,
        authDelegate: SSHUserAuthDelegate
    ) -> SessionError {
        if authDelegate.wasRejected {
            return .authenticationFailed(authDelegate.authFailureMessage ?? "SSH 认证失败，请检查用户名与密码/私钥")
        }
        if let recordedError {
            return classifyError(recordedError, authDelegate: authDelegate)
        }
        return .remoteClosed("SSH 会话已结束")
    }

    private static func classifyError(
        _ error: any Error,
        authDelegate: SSHUserAuthDelegate
    ) -> SessionError {
        if authDelegate.wasRejected {
            return .authenticationFailed(authDelegate.authFailureMessage ?? "SSH 认证失败，请检查用户名与密码/私钥")
        }
        if let sshError = error as? NIOSSHError {
            if sshError.type == .invalidUserAuthSignature {
                return .authenticationFailed("SSH 私钥签名校验失败")
            }
            if sshError.type == .tcpShutdown {
                return .remoteClosed("远端关闭了 SSH 连接")
            }
            return .protocolError(code: -1, message: "SSH 协议错误: \(sshError.type)")
        }
        if let chanErr = error as? SSHSessionChannelError {
            return .protocolError(code: -1, message: chanErr.message)
        }
        return .network("SSH 连接失败: \(error.localizedDescription)")
    }
}

// MARK: - Supporting NIOSSH Delegates & Handlers

private enum SSHSessionChannelError: Error, Sendable {
    case invalidChannelType
    case shellOrPtyRejected

    var message: String {
        switch self {
        case .invalidChannelType:
            "SSH 子通道类型异常"
        case .shellOrPtyRejected:
            "SSH 服务端拒绝分配 PTY 或交互式 Shell"
        }
    }
}

private final class SSHUserAuthDelegate: NIOSSHClientUserAuthenticationDelegate, @unchecked Sendable {
    enum OfferKind: Sendable {
        case password(String)
        case privateKey(NIOSSHPrivateKey)
    }

    private let username: String
    private let offer: OfferKind
    private let lock = NSLock()
    private var attempted = false
    private var rejected = false
    private var failureReason: String?

    init(username: String, offer: OfferKind) {
        self.username = username
        self.offer = offer
    }

    var wasRejected: Bool {
        lock.withLock { rejected }
    }

    var authFailureMessage: String? {
        lock.withLock { failureReason }
    }

    func nextAuthenticationType(
        availableMethods: NIOSSHAvailableUserAuthenticationMethods,
        nextChallengePromise: EventLoopPromise<NIOSSHUserAuthenticationOffer?>
    ) {
        enum Decision {
            case succeed(NIOSSHUserAuthenticationOffer?)
        }

        let decision: Decision = lock.withLock {
            if attempted {
                rejected = true
                if failureReason == nil {
                    failureReason = "SSH 身份验证被服务端拒绝，请检查用户名与密码/私钥"
                }
                return .succeed(nil)
            }
            attempted = true

            switch offer {
            case let .password(password):
                guard availableMethods.contains(.password) else {
                    rejected = true
                    failureReason = "SSH 服务端未开启密码登录，请改用 Ed25519 私钥"
                    return .succeed(nil)
                }
                return .succeed(NIOSSHUserAuthenticationOffer(
                    username: username,
                    serviceName: "",
                    offer: .password(.init(password: password))
                ))

            case let .privateKey(privateKey):
                guard availableMethods.contains(.publicKey) else {
                    rejected = true
                    failureReason = "SSH 服务端未开启公钥认证"
                    return .succeed(nil)
                }
                return .succeed(NIOSSHUserAuthenticationOffer(
                    username: username,
                    serviceName: "",
                    offer: .privateKey(.init(privateKey: privateKey))
                ))
            }
        }

        switch decision {
        case let .succeed(offerValue):
            nextChallengePromise.succeed(offerValue)
        }
    }
}

private struct SSHHostKeyTOFUDelegate: NIOSSHClientServerAuthenticationDelegate, Sendable {
    let endpointKey: String
    let onEvaluated: @Sendable (LogLevel, String, String) -> Void

    func validateHostKey(hostKey: NIOSSHPublicKey, validationCompletePromise: EventLoopPromise<Void>) {
        let openSSHString = String(openSSHPublicKey: hostKey)
        let parts = openSSHString.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: true)
        let algorithm = parts.first.map(String.init) ?? "ssh"
        let rawBlob: Data
        if parts.count >= 2, let decoded = Data(base64Encoded: String(parts[1])) {
            rawBlob = decoded
        } else {
            rawBlob = Data(openSSHString.utf8)
        }
        let hexDigest = SHA256.hash(data: rawBlob).map { String(format: "%02x", $0) }.joined()

        let disposition = FingerprintTrust.evaluate(
            saved: KeychainStore.trustedFingerprint(for: endpointKey),
            presented: hexDigest
        )
        switch disposition {
        case let .firstSeen(normalized):
            KeychainStore.trustFingerprint(normalized, for: endpointKey)
            onEvaluated(.info, "首次信任 SSH 主机公钥(TOFU) \(endpointKey) [\(algorithm)]: \(normalized.prefix(16))...", algorithm)
        case .unchanged:
            onEvaluated(.info, "已核验 SSH 主机公钥 \(endpointKey) [\(algorithm)]", algorithm)
        case let .changed(_, normalized):
            KeychainStore.trustFingerprint(normalized, for: endpointKey)
            onEvaluated(.warn, "SSH 主机公钥变化(\(endpointKey))，更新 TOFU 信任: \(normalized.prefix(16))...", algorithm)
        }

        validationCompletePromise.succeed(())
    }
}

private final class SSHRootErrorHandler: ChannelInboundHandler {
    typealias InboundIn = Any
    private let onError: @Sendable (any Error) -> Void

    init(onError: @escaping @Sendable (any Error) -> Void) {
        self.onError = onError
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        onError(error)
        context.close(promise: nil)
    }
}

private final class SSHSessionChannelHandler: ChannelInboundHandler {
    typealias InboundIn = SSHChannelData

    private let onOutput: @Sendable (Data) -> Void
    private let onExitStatus: @Sendable (Int) -> Void
    private let onError: @Sendable (any Error) -> Void

    init(
        onOutput: @escaping @Sendable (Data) -> Void,
        onExitStatus: @escaping @Sendable (Int) -> Void,
        onError: @escaping @Sendable (any Error) -> Void
    ) {
        self.onOutput = onOutput
        self.onExitStatus = onExitStatus
        self.onError = onError
    }

    func channelRead(context: ChannelHandlerContext, data: NIOAny) {
        let packet = unwrapInboundIn(data)
        guard case let .byteBuffer(buffer) = packet.data, buffer.readableBytes > 0 else { return }
        switch packet.type {
        case .channel, .stdErr:
            onOutput(Data(buffer.readableBytesView))
        default:
            break
        }
    }

    func userInboundEventTriggered(context: ChannelHandlerContext, event: Any) {
        switch event {
        case let exit as SSHChannelRequestEvent.ExitStatus:
            onExitStatus(exit.exitStatus)
        case is ChannelFailureEvent:
            onError(SSHSessionChannelError.shellOrPtyRejected)
            context.close(promise: nil)
        default:
            context.fireUserInboundEventTriggered(event)
        }
    }

    func errorCaught(context: ChannelHandlerContext, error: any Error) {
        onError(error)
        context.close(promise: nil)
    }
}

private final class LockedStringBox: @unchecked Sendable {
    private let lock = NSLock()
    private var value: String

    init(_ initial: String) {
        self.value = initial
    }

    func set(_ next: String) {
        lock.withLock { value = next }
    }

    func get() -> String {
        lock.withLock { value }
    }
}

private final class LockedErrorBox: @unchecked Sendable {
    private let lock = NSLock()
    private var error: (any Error)?

    func recordIfFirst(_ err: any Error) {
        lock.withLock {
            if error == nil {
                error = err
            }
        }
    }

    func take() -> (any Error)? {
        lock.withLock {
            let current = error
            error = nil
            return current
        }
    }
}
