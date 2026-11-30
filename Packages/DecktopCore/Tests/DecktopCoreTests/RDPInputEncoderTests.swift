import Testing
import DecktopCore

@Suite("RDPInputEncoder")
struct RDPInputEncoderTests {
    @Test(arguments: [
        (key: LogicalKey.a, code: UInt16(0x1E), extended: false),
        (key: .z, code: 0x2C, extended: false),
        (key: .digit1, code: 0x02, extended: false),
        (key: .digit0, code: 0x0B, extended: false),
        (key: .grave, code: 0x29, extended: false),
        (key: .space, code: 0x39, extended: false),
        (key: .escape, code: 0x01, extended: false),
        (key: .enter, code: 0x1C, extended: false),
        (key: .backspace, code: 0x0E, extended: false),
        (key: .delete, code: 0x53, extended: true),
        (key: .insert, code: 0x52, extended: true),
        (key: .up, code: 0x48, extended: true),
        (key: .left, code: 0x4B, extended: true),
        (key: .home, code: 0x47, extended: true),
        (key: .pageDown, code: 0x51, extended: true),
        (key: .f1, code: 0x3B, extended: false),
        (key: .f11, code: 0x57, extended: false),
        (key: .f12, code: 0x58, extended: false),
        (key: .leftShift, code: 0x2A, extended: false),
        (key: .rightShift, code: 0x36, extended: false),
        (key: .leftControl, code: 0x1D, extended: false),
        (key: .rightControl, code: 0x1D, extended: true),
        (key: .leftAlt, code: 0x38, extended: false),
        (key: .rightAlt, code: 0x38, extended: true),
        (key: .leftSuper, code: 0x5B, extended: true),
        (key: .leftCommand, code: 0x5B, extended: true),
        (key: .rightCommand, code: 0x5C, extended: true)
    ])
    func scancodeTable(_ sample: (key: LogicalKey, code: UInt16, extended: Bool)) {
        #expect(RDPInputEncoder.encode(.key(sample.key, down: true)) == [.scancode(sample.code, extended: sample.extended, down: true)])
        #expect(RDPInputEncoder.encode(.key(sample.key, down: false)) == [.scancode(sample.code, extended: sample.extended, down: false)])
    }

    @Test func everyKeyHasNonZeroScancode() {
        for key in LogicalKey.allCases {
            #expect(RDPInputEncoder.scancode(for: key).code != 0, "missing scancode for \(key)")
        }
    }

    @Test func pointerMove() {
        #expect(RDPInputEncoder.encode(.pointerMove(x: 10, y: 20)) == [.mouse(flags: 0x0800, x: 10, y: 20)])
    }

    @Test(arguments: [
        (button: PointerButton.left, down: true, flags: UInt16(0x9000)),
        (button: .left, down: false, flags: 0x1000),
        (button: .right, down: true, flags: 0xA000),
        (button: .right, down: false, flags: 0x2000),
        (button: .middle, down: true, flags: 0xC000),
        (button: .middle, down: false, flags: 0x4000)
    ])
    func pointerButtons(_ sample: (button: PointerButton, down: Bool, flags: UInt16)) {
        #expect(RDPInputEncoder.encode(.pointerButton(sample.button, down: sample.down, x: 1, y: 2)) == [.mouse(flags: sample.flags, x: 1, y: 2)])
    }

    @Test(arguments: [
        (delta: Int16(120), horizontal: false, flags: UInt16(0x0278)),
        (delta: -120, horizontal: false, flags: 0x0388),
        (delta: 300, horizontal: false, flags: 0x02FF),
        (delta: -300, horizontal: false, flags: 0x0301),
        (delta: 120, horizontal: true, flags: 0x0478),
        (delta: -12, horizontal: true, flags: 0x05F4)
    ])
    func wheelEncoding(_ sample: (delta: Int16, horizontal: Bool, flags: UInt16)) {
        #expect(RDPInputEncoder.encode(.scroll(delta: sample.delta, horizontal: sample.horizontal, x: 5, y: 6)) == [.mouse(flags: sample.flags, x: 5, y: 6)])
    }

    @Test func zeroScrollEmitsNothing() {
        #expect(RDPInputEncoder.encode(.scroll(delta: 0, horizontal: false, x: 0, y: 0)).isEmpty)
    }

    @Test func textBecomesUTF16UnicodeEventPairs() {
        #expect(RDPInputEncoder.encode(.text("a中")) == [
            .unicode(0x0061, down: true), .unicode(0x0061, down: false),
            .unicode(0x4E2D, down: true), .unicode(0x4E2D, down: false)
        ])
    }

    @Test func astralCharacterUsesSurrogatePair() {
        #expect(RDPInputEncoder.encode(.text("😀")) == [
            .unicode(0xD83D, down: true), .unicode(0xD83D, down: false),
            .unicode(0xDE00, down: true), .unicode(0xDE00, down: false)
        ])
    }
}
