import Foundation

/// Protocol-agnostic physical key identity (US layout). Each encoder maps it to its own wire format.
public enum LogicalKey: CaseIterable, Hashable, Sendable {
    case a, b, c, d, e, f, g, h, i, j, k, l, m
    case n, o, p, q, r, s, t, u, v, w, x, y, z
    case digit0, digit1, digit2, digit3, digit4, digit5, digit6, digit7, digit8, digit9
    case minus, equal, leftBracket, rightBracket, backslash
    case semicolon, quote, grave, comma, period, slash, space
    case escape, tab, capsLock, enter, backspace, delete, insert
    case up, down, left, right, home, end, pageUp, pageDown
    case f1, f2, f3, f4, f5, f6, f7, f8, f9, f10, f11, f12
    case leftShift, rightShift, leftControl, rightControl, leftAlt, rightAlt
    /// Windows key / Linux Super.
    case leftSuper
    /// macOS Command keys.
    case leftCommand, rightCommand

    private static let letters: [LogicalKey] = [
        .a, .b, .c, .d, .e, .f, .g, .h, .i, .j, .k, .l, .m,
        .n, .o, .p, .q, .r, .s, .t, .u, .v, .w, .x, .y, .z
    ]

    private static let digits: [LogicalKey] = [
        .digit0, .digit1, .digit2, .digit3, .digit4, .digit5, .digit6, .digit7, .digit8, .digit9
    ]

    /// Maps an unshifted US-layout character (letters in either case) to its key.
    public init?(character: Character) {
        guard let scalar = character.lowercased().unicodeScalars.first,
              character.lowercased().unicodeScalars.count == 1 else { return nil }
        switch scalar {
        case "a"..."z":
            self = Self.letters[Int(scalar.value - 0x61)]
        case "0"..."9":
            self = Self.digits[Int(scalar.value - 0x30)]
        default:
            guard let key = Self.allCases.first(where: { $0.character == Character(scalar) }) else { return nil }
            self = key
        }
    }

    /// Unshifted US-layout character produced by this key, if any.
    public var character: Character? {
        if let index = Self.letters.firstIndex(of: self) {
            return Character(UnicodeScalar(UInt8(0x61 + index)))
        }
        if let index = Self.digits.firstIndex(of: self) {
            return Character(UnicodeScalar(UInt8(0x30 + index)))
        }
        switch self {
        case .minus: return "-"
        case .equal: return "="
        case .leftBracket: return "["
        case .rightBracket: return "]"
        case .backslash: return "\\"
        case .semicolon: return ";"
        case .quote: return "'"
        case .grave: return "`"
        case .comma: return ","
        case .period: return "."
        case .slash: return "/"
        case .space: return " "
        default: return nil
        }
    }

    /// Shift-modified US-layout character produced by this key, if any.
    public var shiftedCharacter: Character? {
        if isLetter, let base = character {
            return Character(base.uppercased())
        }
        switch self {
        case .digit1: return "!"
        case .digit2: return "@"
        case .digit3: return "#"
        case .digit4: return "$"
        case .digit5: return "%"
        case .digit6: return "^"
        case .digit7: return "&"
        case .digit8: return "*"
        case .digit9: return "("
        case .digit0: return ")"
        case .minus: return "_"
        case .equal: return "+"
        case .leftBracket: return "{"
        case .rightBracket: return "}"
        case .backslash: return "|"
        case .semicolon: return ":"
        case .quote: return "\""
        case .grave: return "~"
        case .comma: return "<"
        case .period: return ">"
        case .slash: return "?"
        case .space: return " "
        default: return nil
        }
    }

    public var isLetter: Bool {
        Self.letters.contains(self)
    }

    public var isModifier: Bool {
        switch self {
        case .leftShift, .rightShift, .leftControl, .rightControl, .leftAlt, .rightAlt,
             .leftSuper, .leftCommand, .rightCommand:
            true
        default:
            false
        }
    }
}
