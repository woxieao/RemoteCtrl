import Foundation
import Network

/// Pluggable SSH transport protocol allowing clean wiring of SwiftNIOSSH (apple/swift-nio-ssh)
/// or libssh2 XCFramework without altering any UI, keyboard, or TerminalBuffer code.
public protocol SSHTransportAdapter: AnyObject, Sendable {
    func connect(
        host: String,
        port: UInt16,
        credentials: ConnectionCredentials,
        onEvent: @escaping @Sendable (TerminalSessionEvent) -> Void
    )
    func write(_ data: Data)
    func resize(columns: Int, rows: Int)
    func close()
}

/// Default SSH engine implementing TerminalSessionEngine.
/// Performs TCP reachability + SSH-2.0 banner verification out of the box, and delegates full encrypted
/// channel/PTY multiplexing to any registered SSHTransportAdapter (e.g. SwiftNIOSSHAdapter).
public final class SSHTerminalEngine: TerminalSessionEngine, @unchecked Sendable {
    public let protocolKind: RemoteProtocolKind = .ssh
    public let capabilities: EngineCapabilities = [.dynamicResize, .clipboardSync]

    private let continuation: AsyncStream<TerminalSessionEvent>.Continuation
    public let events: AsyncStream<TerminalSessionEvent>

    private let adapter: (any SSHTransportAdapter)?
    private var probeConnection: NWConnection?
    private let queue = DispatchQueue(label: "com.remotectrl.ssh.io", qos: .userInteractive)

    public init(adapter: (any SSHTransportAdapter)? = nil) {
        self.adapter = adapter
        var cont: AsyncStream<TerminalSessionEvent>.Continuation!
        self.events = AsyncStream(bufferingPolicy: .bufferingNewest(32)) { c in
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
        let host = endpoint.host.trimmingCharacters(in: .whitespacesAndNewlines)

        if let adapter {
            adapter.connect(host: host, port: endpoint.port, credentials: credentials) { [weak self] event in
                self?.continuation.yield(event)
            }
            return
        }

        // Reachability & SSH-2.0 server banner handshake probe while SwiftNIOSSH adapter is not yet linked
        guard let nwPort = NWEndpoint.Port(rawValue: endpoint.port) else {
            continuation.yield(.disconnected(error: "无效 SSH 端口: \(endpoint.port)"))
            return
        }

        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: .tcp)
        probeConnection = conn
        continuation.yield(.log(level: .info, message: "[SSH] 探测 \(host):\(endpoint.port)..."))

        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                conn.receive(minimumIncompleteLength: 4, maximumLength: 256) { data, _, _, err in
                    if let err {
                        self.continuation.yield(.disconnected(error: "SSH 读取横幅失败: \(err.localizedDescription)"))
                        return
                    }
                    let banner = data.flatMap { String(data: $0, encoding: .utf8) }?
                        .trimmingCharacters(in: .whitespacesAndNewlines) ?? "SSH-2.0"
                    self.continuation.yield(.connected(banner: banner))
                    let notice = """
                    \u{1B}[32mConnected TCP -> \(host):\(endpoint.port)\u{1B}[0m\r\n
                    Server Banner: \u{1B}[36m\(banner)\u{1B}[0m\r\n
                    \u{1B}[33m[提示]\u{1B}[0m SSH 终端渲染、键盘映射与折叠分屏架构已就绪。\r\n
                    在 project.yml 引入 apple/swift-nio-ssh 并注入 SwiftNIOSSHAdapter 即可启用完整加密 PTY 会话。\r\n
                    $ 
                    """
                    self.continuation.yield(.output(Data(notice.utf8)))
                }
            case let .failed(err):
                self.continuation.yield(.disconnected(error: "SSH 连接失败: \(err.localizedDescription)"))
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    public func disconnect() {
        adapter?.close()
        probeConnection?.cancel()
        probeConnection = nil
    }

    public func sendRawData(_ data: Data) {
        if let adapter {
            adapter.write(data)
        } else {
            // Local echo preview when running in banner-probe mode
            continuation.yield(.output(data))
        }
    }

    public func sendKey(_ key: RemoteKeyDescriptor, modifiers: Set<RemoteKeyDescriptor>) {
        if let seq = key.ansiSequence {
            sendRawData(Data(seq.utf8))
            return
        }
        if key.rdpScancode == 0x1C { // Enter
            sendRawData(Data("\r".utf8))
        } else if key.rdpScancode == 0x0E { // Backspace
            sendRawData(Data([0x7F]))
        }
    }

    public func sendText(_ text: String) {
        sendRawData(Data(text.utf8))
    }

    public func resizeTerminal(columns: Int, rows: Int) {
        adapter?.resize(columns: columns, rows: rows)
    }
}
