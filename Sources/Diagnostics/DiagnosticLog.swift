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

actor PersistentLogWriter {
    private let fileURL: URL?

    init() {
        if let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first {
            let url = caches.appendingPathComponent("duordp-session.log")
            self.fileURL = url
            // Keep file bounded below 256 KB across launches
            if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
               let size = attrs[.size] as? NSNumber, size.intValue > 256_000,
               let text = try? String(contentsOf: url, encoding: .utf8) {
                let tail = String(text.suffix(96_000))
                try? tail.write(to: url, atomically: true, encoding: .utf8)
            }
        } else {
            self.fileURL = nil
        }
    }

    func append(_ line: String) {
        guard let url = fileURL, let data = (line + "\n").data(using: .utf8) else { return }
        if FileManager.default.fileExists(atPath: url.path) {
            if let handle = try? FileHandle(forWritingTo: url) {
                defer { try? handle.close() }
                _ = try? handle.seekToEnd()
                try? handle.write(contentsOf: data)
            }
        } else {
            try? data.write(to: url, options: .atomic)
        }
    }

    func readAll() -> String {
        guard let url = fileURL, let text = try? String(contentsOf: url, encoding: .utf8) else {
            return ""
        }
        return text
    }

    func clear() {
        guard let url = fileURL else { return }
        try? "".write(to: url, atomically: true, encoding: .utf8)
    }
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
    public private(set) var persistedLogText: String = ""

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
    private let writer = PersistentLogWriter()
    private static let hostKey = "duordp.diag.lanLogHost"
    private static let portKey = "duordp.diag.lanLogPort"

    private init() {
        self.lanLogHost = UserDefaults.standard.string(forKey: Self.hostKey) ?? ""
        let savedPort = UserDefaults.standard.integer(forKey: Self.portKey)
        self.lanLogPort = savedPort > 0 ? UInt16(clamping: savedPort) : 19876
        syncForwarder()

        Task {
            let previous = await writer.readAll()
            self.persistedLogText = previous
            await writer.append("----- App Launch \(ISO8601DateFormatter().string(from: Date())) -----")
        }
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
            await writer.append(line)
            await forwarder.send(line)
        }
    }

    public func refreshPersistedLog() async {
        persistedLogText = await writer.readAll()
    }

    public func clear() {
        entries.removeAll()
        persistedLogText = ""
        Task { await writer.clear() }
    }

    public var exportText: String {
        let current = entries.map(\.formattedLine).joined(separator: "\n")
        return current.isEmpty ? persistedLogText : current
    }
}
