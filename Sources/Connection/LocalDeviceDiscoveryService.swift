import Darwin
import Foundation
import Network
import Observation

/// A remote host discovered on the local Wi-Fi network without installing any companion software on the computer.
public struct DiscoveredHost: Identifiable, Hashable, Sendable {
    public var id: String { ipAddress }
    public let ipAddress: String
    public var displayName: String
    public var protocols: [RemoteProtocolKind]

    public init(ipAddress: String, displayName: String, protocols: [RemoteProtocolKind]) {
        self.ipAddress = ipAddress
        self.displayName = displayName
        self.protocols = protocols
    }
}

/// Zero-host-install local network discovery combining:
/// 1. Bonjour / mDNS (`NWBrowser`) for instant macOS / Linux service discovery (`_rfb._tcp`, `_ssh._tcp`, `_smb._tcp`, `_workstation._tcp`).
/// 2. Bounded on-demand `/24` LAN TCP port probe (`3389` RDP, `5900` VNC, `22` SSH) + RFC 1002 NetBIOS Name Query (UDP 137) for Windows hostnames.
@MainActor
@Observable
public final class LocalDeviceDiscoveryService {
    public private(set) var hosts: [DiscoveredHost] = []
    public private(set) var isScanning: Bool = false
    public private(set) var permissionDenied: Bool = false

    private var browsers: [NWBrowser] = []
    private var scanTask: Task<Void, Never>?
    private var hostsByIP: [String: DiscoveredHost] = [:]
    private let browserQueue = DispatchQueue(label: "com.remotectrl.discovery.bonjour", qos: .utility)

    public init() {}

    public func startScan() {
        stop()
        hostsByIP.removeAll()
        hosts = []
        permissionDenied = false
        isScanning = true

        startBonjourBrowsers()

        let candidateIPs = Self.activeWiFiSubnetIPs()

        scanTask = Task { [weak self] in
            guard let self else { return }
            if !candidateIPs.isEmpty {
                await self.runSubnetPortProbe(targets: candidateIPs)
            }
            // Keep Bonjour listening briefly after TCP sweep finishes, then mark scan idle
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            self.isScanning = false
        }
    }

    public func stop() {
        scanTask?.cancel()
        scanTask = nil
        for browser in browsers {
            browser.cancel()
        }
        browsers.removeAll()
        isScanning = false
    }

    // MARK: - Layer 1: Bonjour / mDNS Discovery

    private func startBonjourBrowsers() {
        let services: [(type: String, proto: RemoteProtocolKind?)] = [
            ("_rfb._tcp", .appleARD),
            ("_ssh._tcp", .ssh),
            ("_smb._tcp", nil),
            ("_workstation._tcp", nil)
        ]

        for entry in services {
            let params = NWParameters()
            params.includePeerToPeer = true
            let browser = NWBrowser(for: .bonjour(type: entry.type, domain: "local."), using: params)
            let serviceProto = entry.proto

            browser.stateUpdateHandler = { [weak self] state in
                if case let .failed(err) = state {
                    if case let .dns(dnsCode) = err, dnsCode == -65570 {
                        Task { @MainActor [weak self] in
                            self?.permissionDenied = true
                        }
                    }
                }
            }

            browser.browseResultsChangedHandler = { [weak self] results, _ in
                for result in results {
                    if case let .service(name, _, _, _) = result.endpoint {
                        let endpoint = result.endpoint
                        Task { [weak self] in
                            if let ip = await Self.resolveServiceIPv4(endpoint: endpoint) {
                                await MainActor.run { [weak self] in
                                    self?.mergeDiscovered(
                                        ip: ip,
                                        name: Self.cleanHostname(name),
                                        protocolKind: serviceProto
                                    )
                                }
                            }
                        }
                    }
                }
            }

            browser.start(queue: browserQueue)
            browsers.append(browser)
        }
    }

    // MARK: - Layer 2: Bounded /24 TCP Port Probe + NetBIOS Name Resolution

    private func runSubnetPortProbe(targets: [String]) async {
        let ports: [(port: UInt16, proto: RemoteProtocolKind)] = [
            (3389, .rdp),
            (5900, .vnc),
            (22, .ssh)
        ]
        var jobs: [(ip: String, port: UInt16, proto: RemoteProtocolKind)] = []
        jobs.reserveCapacity(targets.count * ports.count)
        for p in ports {
            for ip in targets {
                jobs.append((ip, p.port, p.proto))
            }
        }

        let maxConcurrency = 40
        await withTaskGroup(of: (String, RemoteProtocolKind, Bool)?.self) { group in
            var inFlight = 0

            for job in jobs {
                if Task.isCancelled { break }
                if inFlight >= maxConcurrency, let outcome = await group.next() {
                    inFlight -= 1
                    handleProbeOutcome(outcome)
                }
                let ip = job.ip
                let port = job.port
                let proto = job.proto
                inFlight += 1
                group.addTask {
                    let result = await Self.probeTCPPort(ip: ip, port: port, timeoutMs: 420)
                    switch result {
                    case .open:
                        return (ip, proto, false)
                    case .permissionDenied:
                        return (ip, proto, true)
                    case .closed:
                        return nil
                    }
                }
            }

            while let outcome = await group.next() {
                handleProbeOutcome(outcome)
            }
        }
    }

    private func handleProbeOutcome(_ outcome: (String, RemoteProtocolKind, Bool)?) {
        guard let (ip, proto, denied) = outcome else { return }
        if denied {
            permissionDenied = true
            return
        }
        mergeDiscovered(ip: ip, name: nil, protocolKind: proto)
        if hostsByIP[ip]?.displayName == ip {
            Task { [weak self] in
                if let nbName = await Self.queryNetBIOSName(ip: ip) {
                    await MainActor.run { [weak self] in
                        self?.mergeDiscovered(ip: ip, name: nbName, protocolKind: nil)
                    }
                }
            }
        }
    }

    private func mergeDiscovered(ip: String, name: String?, protocolKind: RemoteProtocolKind?) {
        var existing = hostsByIP[ip] ?? DiscoveredHost(ipAddress: ip, displayName: ip, protocols: [])
        if let name, !name.isEmpty, existing.displayName == ip {
            existing.displayName = name
        }
        if let proto = protocolKind, !existing.protocols.contains(proto) {
            existing.protocols.append(proto)
            existing.protocols.sort { Self.protocolRank($0) < Self.protocolRank($1) }
        }
        hostsByIP[ip] = existing
        // Only surface devices with at least one connectable remote protocol (RDP/VNC/ARD/SSH)
        hosts = hostsByIP.values
            .filter { !$0.protocols.isEmpty }
            .sorted { lhs, rhs in
                if lhs.displayName != rhs.displayName {
                    return lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName) == .orderedAscending
                }
                return lhs.ipAddress < rhs.ipAddress
            }
    }

    private static func protocolRank(_ kind: RemoteProtocolKind) -> Int {
        switch kind {
        case .rdp: 0
        case .appleARD: 1
        case .vnc: 2
        case .ssh: 3
        }
    }

    private static func cleanHostname(_ raw: String) -> String {
        raw.replacingOccurrences(of: ".local.", with: "")
            .replacingOccurrences(of: ".local", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    // MARK: - Low-Level Network Probes (Swift 6 Region-Safe)

    private enum ProbeResult: Sendable {
        case open
        case closed
        case permissionDenied
    }

    private final class OnceFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var fired = false
        func tryFire() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if fired { return false }
            fired = true
            return true
        }
    }

    private nonisolated static func probeTCPPort(ip: String, port: UInt16, timeoutMs: Int) async -> ProbeResult {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else { return .closed }
        let conn = NWConnection(host: NWEndpoint.Host(ip), port: nwPort, using: .tcp)
        let queue = DispatchQueue(label: "com.remotectrl.probe.\(ip).\(port)")

        return await withCheckedContinuation { continuation in
            let once = OnceFlag()
            let finish: @Sendable (ProbeResult) -> Void = { result in
                guard once.tryFire() else { return }
                conn.stateUpdateHandler = nil
                conn.cancel()
                continuation.resume(returning: result)
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    finish(.open)
                case let .failed(err):
                    if case let .posix(code) = err, code == .EPERM {
                        finish(.permissionDenied)
                    } else {
                        finish(.closed)
                    }
                case let .waiting(err):
                    if case let .posix(code) = err, code == .EPERM {
                        finish(.permissionDenied)
                    }
                case .cancelled:
                    finish(.closed)
                default:
                    break
                }
            }

            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + .milliseconds(timeoutMs)) {
                finish(.closed)
            }
        }
    }

    private nonisolated static func resolveServiceIPv4(endpoint: NWEndpoint) async -> String? {
        let params = NWParameters.tcp
        if let ipOpts = params.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options {
            ipOpts.version = .v4
        }
        let conn = NWConnection(to: endpoint, using: params)
        let queue = DispatchQueue(label: "com.remotectrl.resolve.bonjour")

        return await withCheckedContinuation { continuation in
            let once = OnceFlag()
            let finish: @Sendable (String?) -> Void = { ip in
                guard once.tryFire() else { return }
                conn.stateUpdateHandler = nil
                conn.cancel()
                continuation.resume(returning: ip)
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    if let remote = conn.currentPath?.remoteEndpoint,
                       case let .hostPort(host, _) = remote
                    {
                        finish(extractIPv4String(from: host))
                    } else {
                        finish(nil)
                    }
                case .failed, .cancelled:
                    finish(nil)
                default:
                    break
                }
            }

            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + .milliseconds(900)) {
                finish(nil)
            }
        }
    }

    private nonisolated static func extractIPv4String(from host: NWEndpoint.Host) -> String? {
        switch host {
        case let .ipv4(addr):
            let bytes = [UInt8](addr.rawValue)
            guard bytes.count == 4 else { return nil }
            return "\(bytes[0]).\(bytes[1]).\(bytes[2]).\(bytes[3])"
        default:
            return nil
        }
    }

    /// Queries a Windows host's NetBIOS computer name via standard RFC 1002 UDP 137 Node Status Request.
    private nonisolated static func queryNetBIOSName(ip: String) async -> String? {
        guard let port = NWEndpoint.Port(rawValue: 137) else { return nil }
        let conn = NWConnection(host: NWEndpoint.Host(ip), port: port, using: .udp)
        let queue = DispatchQueue(label: "com.remotectrl.nbns.\(ip)")

        var query = Data([
            0xAB, 0xCD, // Transaction ID
            0x00, 0x00, // Flags
            0x00, 0x01, // QDCOUNT = 1
            0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
            0x20, 0x43, 0x4B // Length 32 + "*" encoded as CK followed by 30 'A's
        ])
        query.append(contentsOf: repeatElement(UInt8(0x41), count: 30))
        query.append(contentsOf: [0x00, 0x00, 0x21, 0x00, 0x01]) // NBSTAT / IN

        let packet = query

        return await withCheckedContinuation { continuation in
            let once = OnceFlag()
            let finish: @Sendable (String?) -> Void = { name in
                guard once.tryFire() else { return }
                conn.stateUpdateHandler = nil
                conn.cancel()
                continuation.resume(returning: name)
            }

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    conn.send(content: packet, completion: .contentProcessed { sendErr in
                        if sendErr != nil {
                            finish(nil)
                            return
                        }
                        conn.receiveMessage { data, _, _, _ in
                            finish(data.flatMap(parseNetBIOSNodeStatusName))
                        }
                    })
                case .failed, .cancelled:
                    finish(nil)
                default:
                    break
                }
            }

            conn.start(queue: queue)
            queue.asyncAfter(deadline: .now() + .milliseconds(450)) {
                finish(nil)
            }
        }
    }

    private nonisolated static func parseNetBIOSNodeStatusName(_ data: Data) -> String? {
        // Response header (12B) + encoded name (34B) + type/class/TTL/rdlen (10B) + numNames (1B) = 57B
        guard data.count >= 57 + 18 else { return nil }
        let numNames = Int(data[56])
        guard numNames > 0 else { return nil }
        var offset = 57
        for _ in 0 ..< numNames {
            guard offset + 18 <= data.count else { break }
            let suffix = data[offset + 15]
            let flags = UInt16(data[offset + 16]) << 8 | UInt16(data[offset + 17])
            let isGroup = (flags & 0x8000) != 0
            // Suffix 0x00 or 0x20 with group bit clear represents the unique workstation/server computer name
            if !isGroup && (suffix == 0x00 || suffix == 0x20) {
                let slice = data[offset ..< (offset + 15)]
                if let raw = String(bytes: slice, encoding: .ascii) {
                    let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines.union(.controlCharacters))
                    if !trimmed.isEmpty { return trimmed }
                }
            }
            offset += 18
        }
        return nil
    }

    // MARK: - Active Wi-Fi IPv4 Subnet Enumeration (POSIX getifaddrs)

    private nonisolated static func activeWiFiSubnetIPs() -> [String] {
        var ifaddrPointer: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPointer) == 0, let first = ifaddrPointer else { return [] }
        defer { freeifaddrs(ifaddrPointer) }

        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let ptr = cursor {
            defer { cursor = ptr.pointee.ifa_next }
            let flags = Int32(ptr.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0, (flags & IFF_LOOPBACK) == 0 else { continue }
            guard let addr = ptr.pointee.ifa_addr, addr.pointee.sa_family == UInt8(AF_INET) else { continue }
            let name = String(cString: ptr.pointee.ifa_name)
            guard name == "en0" || name == "en1" else { continue }

            let sin = addr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
            let ipHostOrder = UInt32(bigEndian: sin.sin_addr.s_addr)
            let maskHostOrder: UInt32
            if let maskAddr = ptr.pointee.ifa_netmask {
                let mSin = maskAddr.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
                maskHostOrder = UInt32(bigEndian: mSin.sin_addr.s_addr)
            } else {
                maskHostOrder = 0xFFFFFF00
            }

            // Cap scan range to /24 (max 254 addresses) to stay fast and respectful on large enterprise subnets
            let effectiveMask = max(maskHostOrder, 0xFFFFFF00)
            let network = ipHostOrder & effectiveMask
            let broadcast = network | ~effectiveMask
            guard broadcast > network + 1 else { continue }

            var ips: [String] = []
            ips.reserveCapacity(Int(broadcast - network - 1))
            for hostInt in (network + 1) ..< broadcast {
                if hostInt == ipHostOrder { continue }
                ips.append(formatIPv4(hostInt))
            }
            return ips
        }
        return []
    }

    private nonisolated static func formatIPv4(_ hostOrder: UInt32) -> String {
        let a = (hostOrder >> 24) & 0xFF
        let b = (hostOrder >> 16) & 0xFF
        let c = (hostOrder >> 8) & 0xFF
        let d = hostOrder & 0xFF
        return "\(a).\(b).\(c).\(d)"
    }
}
