import Foundation

/// Wire-level events understood by the FreeRDP bridge.
public enum RDPInputEvent: Hashable, Sendable {
    case mouse(flags: UInt16, x: UInt16, y: UInt16)
    case scancode(UInt16, extended: Bool, down: Bool)
    case unicode(UInt16, down: Bool)
}

/// Translates `RemoteInput` into RDP fast-path input ([MS-RDPBCGR] PTR_FLAGS, scancodes, Unicode events).
public enum RDPInputEncoder {
    static let flagMove: UInt16 = 0x0800
    static let flagDown: UInt16 = 0x8000
    static let flagButton1: UInt16 = 0x1000
    static let flagButton2: UInt16 = 0x2000
    static let flagButton3: UInt16 = 0x4000
    static let flagWheel: UInt16 = 0x0200
    static let flagHWheel: UInt16 = 0x0400
    static let flagWheelNegative: UInt16 = 0x0100

    public static func encode(_ input: RemoteInput) -> [RDPInputEvent] {
        switch input {
        case let .pointerMove(x, y):
            return [.mouse(flags: flagMove, x: x, y: y)]

        case let .pointerButton(button, down, x, y):
            var flags = buttonFlag(button)
            if down { flags |= flagDown }
            return [.mouse(flags: flags, x: x, y: y)]

        case let .scroll(delta, horizontal, x, y):
            guard delta != 0 else { return [] }
            let magnitude = UInt16(min(abs(Int(delta)), 0xFF))
            var flags = horizontal ? flagHWheel : flagWheel
            if delta < 0 {
                flags |= flagWheelNegative
                flags |= (0x0100 - magnitude) & 0x00FF
            } else {
                flags |= magnitude & 0x00FF
            }
            return [.mouse(flags: flags, x: x, y: y)]

        case let .key(key, down):
            let code = scancode(for: key)
            return [.scancode(code.code, extended: code.extended, down: down)]

        case let .text(text):
            return text.utf16.flatMap { unit in
                [RDPInputEvent.unicode(unit, down: true), .unicode(unit, down: false)]
            }
        }
    }

    private static func buttonFlag(_ button: PointerButton) -> UInt16 {
        switch button {
        case .left: flagButton1
        case .right: flagButton2
        case .middle: flagButton3
        }
    }

    public static func scancode(for key: LogicalKey) -> (code: UInt16, extended: Bool) {
        switch key {
        case .a: (0x1E, false)
        case .b: (0x30, false)
        case .c: (0x2E, false)
        case .d: (0x20, false)
        case .e: (0x12, false)
        case .f: (0x21, false)
        case .g: (0x22, false)
        case .h: (0x23, false)
        case .i: (0x17, false)
        case .j: (0x24, false)
        case .k: (0x25, false)
        case .l: (0x26, false)
        case .m: (0x32, false)
        case .n: (0x31, false)
        case .o: (0x18, false)
        case .p: (0x19, false)
        case .q: (0x10, false)
        case .r: (0x13, false)
        case .s: (0x1F, false)
        case .t: (0x14, false)
        case .u: (0x16, false)
        case .v: (0x2F, false)
        case .w: (0x11, false)
        case .x: (0x2D, false)
        case .y: (0x15, false)
        case .z: (0x2C, false)
        case .digit1: (0x02, false)
        case .digit2: (0x03, false)
        case .digit3: (0x04, false)
        case .digit4: (0x05, false)
        case .digit5: (0x06, false)
        case .digit6: (0x07, false)
        case .digit7: (0x08, false)
        case .digit8: (0x09, false)
        case .digit9: (0x0A, false)
        case .digit0: (0x0B, false)
        case .minus: (0x0C, false)
        case .equal: (0x0D, false)
        case .leftBracket: (0x1A, false)
        case .rightBracket: (0x1B, false)
        case .semicolon: (0x27, false)
        case .quote: (0x28, false)
        case .grave: (0x29, false)
        case .backslash: (0x2B, false)
        case .comma: (0x33, false)
        case .period: (0x34, false)
        case .slash: (0x35, false)
        case .space: (0x39, false)
        case .escape: (0x01, false)
        case .tab: (0x0F, false)
        case .capsLock: (0x3A, false)
        case .enter: (0x1C, false)
        case .backspace: (0x0E, false)
        case .delete: (0x53, true)
        case .insert: (0x52, true)
        case .up: (0x48, true)
        case .down: (0x50, true)
        case .left: (0x4B, true)
        case .right: (0x4D, true)
        case .home: (0x47, true)
        case .end: (0x4F, true)
        case .pageUp: (0x49, true)
        case .pageDown: (0x51, true)
        case .f1: (0x3B, false)
        case .f2: (0x3C, false)
        case .f3: (0x3D, false)
        case .f4: (0x3E, false)
        case .f5: (0x3F, false)
        case .f6: (0x40, false)
        case .f7: (0x41, false)
        case .f8: (0x42, false)
        case .f9: (0x43, false)
        case .f10: (0x44, false)
        case .f11: (0x57, false)
        case .f12: (0x58, false)
        case .leftShift: (0x2A, false)
        case .rightShift: (0x36, false)
        case .leftControl: (0x1D, false)
        case .rightControl: (0x1D, true)
        case .leftAlt: (0x38, false)
        case .rightAlt: (0x38, true)
        case .leftSuper, .leftCommand: (0x5B, true)
        case .rightCommand: (0x5C, true)
        }
    }
}
