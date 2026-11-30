import Foundation

/// Translates `RemoteInput` into bytes for an xterm-compatible PTY.
/// Stateful: tracks held modifiers and Caps Lock so key events map to the characters a real keyboard would type.
public struct VT100InputEncoder: Sendable {
    public private(set) var capsLockOn: Bool = false
    private var heldModifiers: Set<LogicalKey> = []

    public init() {}

    public mutating func encode(_ input: RemoteInput) -> [UInt8] {
        switch input {
        case .pointerMove, .pointerButton, .scroll:
            return []

        case let .text(text):
            return Array(text.utf8)

        case let .key(key, down):
            if key.isModifier {
                if down {
                    heldModifiers.insert(key)
                } else {
                    heldModifiers.remove(key)
                }
                return []
            }
            guard down else { return [] }
            if key == .capsLock {
                capsLockOn.toggle()
                return []
            }
            if key.character != nil {
                return characterBytes(for: key)
            }
            return Array((Self.sequence(for: key) ?? "").utf8)
        }
    }

    private var isShiftHeld: Bool {
        heldModifiers.contains(.leftShift) || heldModifiers.contains(.rightShift)
    }

    private var isControlHeld: Bool {
        heldModifiers.contains(.leftControl) || heldModifiers.contains(.rightControl)
    }

    private var isAltHeld: Bool {
        heldModifiers.contains(.leftAlt) || heldModifiers.contains(.rightAlt)
    }

    private func characterBytes(for key: LogicalKey) -> [UInt8] {
        guard let base = key.character else { return [] }
        if isControlHeld, key.isLetter, let ascii = base.asciiValue {
            return [ascii - 0x60]
        }
        let output: Character
        if key.isLetter {
            output = (isShiftHeld != capsLockOn) ? (key.shiftedCharacter ?? base) : base
        } else {
            output = isShiftHeld ? (key.shiftedCharacter ?? base) : base
        }
        let bytes = Array(String(output).utf8)
        return isAltHeld ? [0x1B] + bytes : bytes
    }

    private static func sequence(for key: LogicalKey) -> String? {
        switch key {
        case .escape: "\u{1B}"
        case .tab: "\t"
        case .enter: "\r"
        case .backspace: "\u{7F}"
        case .delete: "\u{1B}[3~"
        case .insert: "\u{1B}[2~"
        case .up: "\u{1B}[A"
        case .down: "\u{1B}[B"
        case .right: "\u{1B}[C"
        case .left: "\u{1B}[D"
        case .home: "\u{1B}[H"
        case .end: "\u{1B}[F"
        case .pageUp: "\u{1B}[5~"
        case .pageDown: "\u{1B}[6~"
        case .f1: "\u{1B}OP"
        case .f2: "\u{1B}OQ"
        case .f3: "\u{1B}OR"
        case .f4: "\u{1B}OS"
        case .f5: "\u{1B}[15~"
        case .f6: "\u{1B}[17~"
        case .f7: "\u{1B}[18~"
        case .f8: "\u{1B}[19~"
        case .f9: "\u{1B}[20~"
        case .f10: "\u{1B}[21~"
        case .f11: "\u{1B}[23~"
        case .f12: "\u{1B}[24~"
        default: nil
        }
    }
}
