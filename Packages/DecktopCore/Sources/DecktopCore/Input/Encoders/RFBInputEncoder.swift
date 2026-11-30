import Foundation

/// Wire-level RFB client messages ([RFC 6143] PointerEvent / KeyEvent).
public enum RFBMessage: Hashable, Sendable {
    case pointer(buttonMask: UInt8, x: UInt16, y: UInt16)
    case key(keysym: UInt32, down: Bool)
}

/// Translates `RemoteInput` into RFB messages. Stateful because RFB pointer events carry the full button mask.
public struct RFBInputEncoder: Sendable {
    public private(set) var buttonMask: UInt8 = 0

    public init() {}

    public mutating func encode(_ input: RemoteInput) -> [RFBMessage] {
        switch input {
        case let .pointerMove(x, y):
            return [.pointer(buttonMask: buttonMask, x: x, y: y)]

        case let .pointerButton(button, down, x, y):
            let bit = Self.buttonBit(button)
            if down {
                buttonMask |= bit
            } else {
                buttonMask &= ~bit
            }
            return [.pointer(buttonMask: buttonMask, x: x, y: y)]

        case let .scroll(delta, horizontal, x, y):
            guard delta != 0 else { return [] }
            let bit: UInt8 = horizontal
                ? (delta > 0 ? 0x20 : 0x40)
                : (delta > 0 ? 0x08 : 0x10)
            return [
                .pointer(buttonMask: buttonMask | bit, x: x, y: y),
                .pointer(buttonMask: buttonMask, x: x, y: y)
            ]

        case let .key(key, down):
            return [.key(keysym: Self.keysym(for: key), down: down)]

        case let .text(text):
            return text.unicodeScalars.flatMap { scalar -> [RFBMessage] in
                let keysym: UInt32 = scalar.value <= 0x00FF ? scalar.value : (0x0100_0000 | scalar.value)
                return [.key(keysym: keysym, down: true), .key(keysym: keysym, down: false)]
            }
        }
    }

    private static func buttonBit(_ button: PointerButton) -> UInt8 {
        switch button {
        case .left: 0x01
        case .middle: 0x02
        case .right: 0x04
        }
    }

    public static func keysym(for key: LogicalKey) -> UInt32 {
        if let character = key.character, let scalar = character.unicodeScalars.first {
            return scalar.value
        }
        switch key {
        case .escape: return 0xFF1B
        case .tab: return 0xFF09
        case .capsLock: return 0xFFE5
        case .enter: return 0xFF0D
        case .backspace: return 0xFF08
        case .delete: return 0xFFFF
        case .insert: return 0xFF63
        case .home: return 0xFF50
        case .left: return 0xFF51
        case .up: return 0xFF52
        case .right: return 0xFF53
        case .down: return 0xFF54
        case .pageUp: return 0xFF55
        case .pageDown: return 0xFF56
        case .end: return 0xFF57
        case .f1: return 0xFFBE
        case .f2: return 0xFFBF
        case .f3: return 0xFFC0
        case .f4: return 0xFFC1
        case .f5: return 0xFFC2
        case .f6: return 0xFFC3
        case .f7: return 0xFFC4
        case .f8: return 0xFFC5
        case .f9: return 0xFFC6
        case .f10: return 0xFFC7
        case .f11: return 0xFFC8
        case .f12: return 0xFFC9
        case .leftShift: return 0xFFE1
        case .rightShift: return 0xFFE2
        case .leftControl: return 0xFFE3
        case .rightControl: return 0xFFE4
        case .leftCommand: return 0xFFE7
        case .rightCommand: return 0xFFE8
        case .leftAlt: return 0xFFE9
        case .rightAlt: return 0xFFEA
        case .leftSuper: return 0xFFEB
        default: return 0
        }
    }
}
