import Foundation
import Observation
import SwiftUI

public struct TerminalStyledSpan: Identifiable, Sendable {
    public let id = UUID()
    public let text: String
    public let foreground: TerminalColor
    public let isBold: Bool
}

public enum TerminalColor: Sendable {
    case defaultText
    case black, red, green, yellow, blue, magenta, cyan, white
    case brightRed, brightGreen, brightYellow, brightBlue, brightMagenta, brightCyan

    public var swiftUIColor: Color {
        switch self {
        case .defaultText: Color(red: 0.92, green: 0.94, blue: 0.97)
        case .black: .black
        case .red: Color(red: 0.92, green: 0.32, blue: 0.35)
        case .green: Color(red: 0.35, green: 0.85, blue: 0.48)
        case .yellow: Color(red: 0.96, green: 0.78, blue: 0.32)
        case .blue: Color(red: 0.38, green: 0.66, blue: 0.98)
        case .magenta: Color(red: 0.82, green: 0.48, blue: 0.95)
        case .cyan: Color(red: 0.32, green: 0.86, blue: 0.90)
        case .white: .white
        case .brightRed: .red
        case .brightGreen: .green
        case .brightYellow: .yellow
        case .brightBlue: .blue
        case .brightMagenta: .purple
        case .brightCyan: .cyan
        }
    }
}

public struct TerminalLine: Identifiable, Sendable {
    public let id = UUID()
    public var spans: [TerminalStyledSpan]
}

/// Lightweight ANSI/VT100 terminal buffer supporting SGR colors, line editing, and bounded scrollback.
@MainActor
@Observable
public final class TerminalBuffer {
    public private(set) var lines: [TerminalLine] = [TerminalLine(spans: [])]
    public private(set) var title: String = "SSH"

    private var currentFG: TerminalColor = .defaultText
    private var currentBold: Bool = false
    private let maxLines = 1500
    private var escapeAccum = ""
    private var inEscape = false

    public init() {}

    public func append(data: Data) {
        guard let str = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return
        }
        append(text: str)
    }

    public func append(text: String) {
        var plainChunk = ""

        func flushChunk() {
            guard !plainChunk.isEmpty else { return }
            let span = TerminalStyledSpan(text: plainChunk, foreground: currentFG, isBold: currentBold)
            if lines.isEmpty {
                lines.append(TerminalLine(spans: [span]))
            } else {
                lines[lines.count - 1].spans.append(span)
            }
            plainChunk.removeAll(keepingCapacity: true)
        }

        for ch in text {
            if inEscape {
                escapeAccum.append(ch)
                if ch.isLetter || ch == "~" {
                    handleEscapeSequence(escapeAccum)
                    escapeAccum.removeAll(keepingCapacity: true)
                    inEscape = false
                } else if escapeAccum.count > 32 {
                    escapeAccum.removeAll(keepingCapacity: true)
                    inEscape = false
                }
                continue
            }

            switch ch {
            case "\u{1B}":
                flushChunk()
                inEscape = true
                escapeAccum = ""
            case "\r":
                flushChunk()
                if !lines.isEmpty {
                    lines[lines.count - 1].spans.removeAll()
                }
            case "\n":
                flushChunk()
                lines.append(TerminalLine(spans: []))
                if lines.count > maxLines {
                    lines.removeFirst(lines.count - maxLines)
                }
            case "\u{08}", "\u{7F}":
                flushChunk()
                deleteLastCharacter()
            default:
                plainChunk.append(ch)
            }
        }
        flushChunk()
    }

    public func clear() {
        lines = [TerminalLine(spans: [])]
    }

    private func deleteLastCharacter() {
        guard !lines.isEmpty, var lastSpan = lines[lines.count - 1].spans.popLast() else { return }
        if !lastSpan.text.isEmpty {
            let trimmed = String(lastSpan.text.dropLast())
            if !trimmed.isEmpty {
                lastSpan = TerminalStyledSpan(text: trimmed, foreground: lastSpan.foreground, isBold: lastSpan.isBold)
                lines[lines.count - 1].spans.append(lastSpan)
            }
        }
    }

    private func handleEscapeSequence(_ seq: String) {
        guard seq.hasPrefix("[") else { return }
        let body = String(seq.dropFirst())
        if body == "2J" || body == "3J" || body == "H" {
            if body.contains("J") { clear() }
            return
        }
        guard body.hasSuffix("m") else { return }
        let params = body.dropLast().split(separator: ";").compactMap { Int($0) }
        if params.isEmpty {
            currentFG = .defaultText
            currentBold = false
            return
        }
        for code in params {
            switch code {
            case 0:
                currentFG = .defaultText
                currentBold = false
            case 1:
                currentBold = true
            case 30: currentFG = .black
            case 31: currentFG = .red
            case 32: currentFG = .green
            case 33: currentFG = .yellow
            case 34: currentFG = .blue
            case 35: currentFG = .magenta
            case 36: currentFG = .cyan
            case 37: currentFG = .white
            case 39: currentFG = .defaultText
            case 91: currentFG = .brightRed
            case 92: currentFG = .brightGreen
            case 93: currentFG = .brightYellow
            case 94: currentFG = .brightBlue
            case 95: currentFG = .brightMagenta
            case 96: currentFG = .brightCyan
            default: break
            }
        }
    }
}
