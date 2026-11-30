import Testing
import DecktopCore

@Suite("RFBInputEncoder")
struct RFBInputEncoderTests {
    @Test(arguments: [
        (key: LogicalKey.a, keysym: UInt32(0x61)),
        (key: .z, keysym: 0x7A),
        (key: .digit5, keysym: 0x35),
        (key: .slash, keysym: 0x2F),
        (key: .space, keysym: 0x20),
        (key: .escape, keysym: 0xFF1B),
        (key: .tab, keysym: 0xFF09),
        (key: .capsLock, keysym: 0xFFE5),
        (key: .enter, keysym: 0xFF0D),
        (key: .backspace, keysym: 0xFF08),
        (key: .delete, keysym: 0xFFFF),
        (key: .insert, keysym: 0xFF63),
        (key: .left, keysym: 0xFF51),
        (key: .up, keysym: 0xFF52),
        (key: .right, keysym: 0xFF53),
        (key: .down, keysym: 0xFF54),
        (key: .home, keysym: 0xFF50),
        (key: .end, keysym: 0xFF57),
        (key: .pageUp, keysym: 0xFF55),
        (key: .pageDown, keysym: 0xFF56),
        (key: .f1, keysym: 0xFFBE),
        (key: .f12, keysym: 0xFFC9),
        (key: .leftShift, keysym: 0xFFE1),
        (key: .rightShift, keysym: 0xFFE2),
        (key: .leftControl, keysym: 0xFFE3),
        (key: .rightControl, keysym: 0xFFE4),
        (key: .leftAlt, keysym: 0xFFE9),
        (key: .rightAlt, keysym: 0xFFEA),
        (key: .leftSuper, keysym: 0xFFEB),
        (key: .leftCommand, keysym: 0xFFE7),
        (key: .rightCommand, keysym: 0xFFE8)
    ])
    func keysymTable(_ sample: (key: LogicalKey, keysym: UInt32)) {
        var encoder = RFBInputEncoder()
        let messages = encoder.encode(.key(sample.key, down: true))
        #expect(messages == [.key(keysym: sample.keysym, down: true)])
    }

    @Test func everyKeyHasNonZeroKeysym() {
        for key in LogicalKey.allCases {
            #expect(RFBInputEncoder.keysym(for: key) != 0, "missing keysym for \(key)")
        }
    }

    @Test func buttonMaskAccumulatesAcrossEvents() {
        var encoder = RFBInputEncoder()
        let leftDown = encoder.encode(.pointerButton(.left, down: true, x: 1, y: 1))
        let rightDown = encoder.encode(.pointerButton(.right, down: true, x: 2, y: 2))
        let move = encoder.encode(.pointerMove(x: 3, y: 3))
        let leftUp = encoder.encode(.pointerButton(.left, down: false, x: 4, y: 4))
        let middleDown = encoder.encode(.pointerButton(.middle, down: true, x: 5, y: 5))
        #expect(leftDown == [.pointer(buttonMask: 0x01, x: 1, y: 1)])
        #expect(rightDown == [.pointer(buttonMask: 0x05, x: 2, y: 2)])
        #expect(move == [.pointer(buttonMask: 0x05, x: 3, y: 3)])
        #expect(leftUp == [.pointer(buttonMask: 0x04, x: 4, y: 4)])
        #expect(middleDown == [.pointer(buttonMask: 0x06, x: 5, y: 5)])
    }

    @Test(arguments: [
        (delta: Int16(120), horizontal: false, bit: UInt8(0x08)),
        (delta: -120, horizontal: false, bit: 0x10),
        (delta: 120, horizontal: true, bit: 0x20),
        (delta: -120, horizontal: true, bit: 0x40)
    ])
    func wheelPressesAndReleasesScrollButton(_ sample: (delta: Int16, horizontal: Bool, bit: UInt8)) {
        var encoder = RFBInputEncoder()
        _ = encoder.encode(.pointerButton(.left, down: true, x: 0, y: 0))
        let messages = encoder.encode(.scroll(delta: sample.delta, horizontal: sample.horizontal, x: 7, y: 8))
        #expect(messages == [
            .pointer(buttonMask: 0x01 | sample.bit, x: 7, y: 8),
            .pointer(buttonMask: 0x01, x: 7, y: 8)
        ])
    }

    @Test func zeroScrollEmitsNothing() {
        var encoder = RFBInputEncoder()
        let messages = encoder.encode(.scroll(delta: 0, horizontal: true, x: 0, y: 0))
        #expect(messages.isEmpty)
    }

    @Test func textUsesLatin1OrUnicodeKeysyms() {
        var encoder = RFBInputEncoder()
        let messages = encoder.encode(.text("é中"))
        #expect(messages == [
            .key(keysym: 0xE9, down: true), .key(keysym: 0xE9, down: false),
            .key(keysym: 0x0100_4E2D, down: true), .key(keysym: 0x0100_4E2D, down: false)
        ])
    }
}
