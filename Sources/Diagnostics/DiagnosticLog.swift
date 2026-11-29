import Foundation
import Network
import Observation

public enum LogLevel: String, Sendable {
    case debug = "DEBUG"
    case info = "INFO"
    case focus = "FOCUS"
    case warn = "WARN"
    case error = "ERROR"
}

public struct DiagnosticEntry: Identifiable, Sendable {
    public let id = UUID()
    public let timestamp: Date
    public let level: LogLevel
    public let category: String
    public let message: String

    public var formattedLine: String {
        let df = Self.timeFormatter
        return "[\(df.string(from: timestamp))] [\(level.rawValue)] [\(category)] \(message)"
    }

    private static let timeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()
}

actor UDPLogForwarder {
    private var connection: NWConnection?
    private var currentEndpointKey: String = ""

    func configure(host: String, port: UInt16) {
        let trimmed = host.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, port > 0, let nwPort = NWEndpoint.Port(rawValue: port) else {
            connection?.cancel()
            connection = nil
            currentEndpointKey = ""
            return
        }

        let key = "\(trimmed):\(port)"
        if key == currentEndpointKey, connection != nil {
            return
        }

        connection?.cancel()
        let conn = NWConnection(host: NWEndpoint.Host(trimmed), port: nwPort, using: .udp)
        conn.start(queue: DispatchQueue(label: "com.remotectrl.udplog", qos: .utility))
        connection = conn
        currentEndpointKey = key
    }

    func send(_ line: String) {
        guard let conn = connection, let data = (line + "\n").data(using: .utf8) else { return }
        conn.send(content: data, completion: .idempotent)
    }
}

@MainActor
@Observable
public final class DiagnosticLog {
    public static let shared = DiagnosticLog()

    public private(set) var entries: [DiagnosticEntry] = []
    public var lanLogHost: String {
        didSet {
            UserDefaults.standard.set(lanLogHost, forKey: Self.hostKey)
            syncForwarder()
        }
    }
    public var lanLogPort: UInt16 {
        didSet {
            UserDefaults.standard.set(Int(lanLogPort), forKey: Self.portKey)
            syncForwarder()
        }
    }

    private let maxEntries = 300
    private let forwarder = UDPLogForwarder()
    private static let hostKey = "duordp.diag.lanLogHost"
    private static let portKey = "duordp.diag.lanLogPort"

    private init() {
        self.lanLogHost = UserDefaults.standard.string(forKey: Self.hostKey) ?? ""
        let savedPort = UserDefaults.standard.integer(forKey: Self.portKey)
        self.lanLogPort = savedPort > 0 ? UInt16(clamping: savedPort) : 19876
        syncForwarder()
    }

    private func syncForwarder() {
        let host = lanLogHost
        let port = lanLogPort
        Task {
            await forwarder.configure(host: host, port: port)
        }
    }

    public func log(_ level: LogLevel, category: String, _ message: String) {
        let entry = DiagnosticEntry(timestamp: Date(), level: level, category: category, message: message)
        entries.append(entry)
        if entries.count > maxEntries {
            entries.removeFirst(entries.count - maxEntries)
        }
        let line = entry.formattedLine
        Task {
            await forwarder.send(line)
        }
    }

    public func clear() {
        entries.removeAll()
    }

    public var exportText: String {
        entries.map(\.formattedLine).joined(separator: "\n")
    }
}
