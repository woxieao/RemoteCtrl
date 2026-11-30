import Testing
import DecktopCore

@Suite("VT100InputEncoder")
struct VT100InputEncoderTests {
    private func tap(_ key: LogicalKey, holding modifiers: [LogicalKey] = [], encoder: inout VT100InputEncoder) -> [UInt8] {
        var output: [UInt8] = []
        for modifier in modifiers { output += encoder.encode(.key(modifier, down: true)) }
        output += encoder.encode(.key(key, down: true))
        output += encoder.encode(.key(key, down: false))
        for modifier in modifiers.reversed() { output += encoder.encode(.key(modifier, down: false)) }
        return output
    }

    @Test(arguments: [
        (key: LogicalKey.up, bytes: "\u{1B}[A"),
        (key: .down, bytes: "\u{1B}[B"),
        (key: .right, bytes: "\u{1B}[C"),
        (key: .left, bytes: "\u{1B}[D"),
        (key: .home, bytes: "\u{1B}[H"),
        (key: .end, bytes: "\u{1B}[F"),
        (key: .pageUp, bytes: "\u{1B}[5~"),
        (key: .pageDown, bytes: "\u{1B}[6~"),
        (key: .insert, bytes: "\u{1B}[2~"),
        (key: .delete, bytes: "\u{1B}[3~"),
        (key: .escape, bytes: "\u{1B}"),
        (key: .tab, bytes: "\t"),
        (key: .enter, bytes: "\r"),
        (key: .backspace, bytes: "\u{7F}"),
        (key: .f1, bytes: "\u{1B}OP"),
        (key: .f4, bytes: "\u{1B}OS"),
        (key: .f5, bytes: "\u{1B}[15~"),
        (key: .f12, bytes: "\u{1B}[24~")
    ])
    func controlSequences(_ sample: (key: LogicalKey, bytes: String)) {
        var encoder = VT100InputEncoder()
        let output = tap(sample.key, encoder: &encoder)
        #expect(output == Array(sample.bytes.utf8))
    }

    @Test func plainLetterDigitAndSpace() {
        var encoder = VT100InputEncoder()
        let letter = tap(.a, encoder: &encoder)
        let digit = tap(.digit7, encoder: &encoder)
        let space = tap(.space, encoder: &encoder)
        #expect(letter == Array("a".utf8))
        #expect(digit == Array("7".utf8))
        #expect(space == Array(" ".utf8))
    }

    @Test func shiftProducesUppercaseAndSymbols() {
        var encoder = VT100InputEncoder()
        let upper = tap(.a, holding: [.leftShift], encoder: &encoder)
        let bang = tap(.digit1, holding: [.rightShift], encoder: &encoder)
        let doubleQuote = tap(.quote, holding: [.leftShift], encoder: &encoder)
        #expect(upper == Array("A".utf8))
        #expect(bang == Array("!".utf8))
        #expect(doubleQuote == Array("\"".utf8))
    }

    @Test func capsLockTogglesLetterCaseOnly() {
        var encoder = VT100InputEncoder()
        let toggle = tap(.capsLock, encoder: &encoder)
        let capsOn = encoder.capsLockOn
        let upper = tap(.a, encoder: &encoder)
        let shiftedLower = tap(.a, holding: [.leftShift], encoder: &encoder)
        let digit = tap(.digit1, encoder: &encoder)
        _ = tap(.capsLock, encoder: &encoder)
        let capsOff = !encoder.capsLockOn
        #expect(toggle.isEmpty)
        #expect(capsOn)
        #expect(upper == Array("A".utf8))
        #expect(shiftedLower == Array("a".utf8))
        #expect(digit == Array("1".utf8))
        #expect(capsOff)
    }

    @Test func controlLetterBecomesControlByte() {
        var encoder = VT100InputEncoder()
        let ctrlC = tap(.c, holding: [.leftControl], encoder: &encoder)
        let ctrlD = tap(.d, holding: [.rightControl], encoder: &encoder)
        let ctrlZ = tap(.z, holding: [.leftControl], encoder: &encoder)
        #expect(ctrlC == [0x03])
        #expect(ctrlD == [0x04])
        #expect(ctrlZ == [0x1A])
    }

    @Test func altPrefixesEscape() {
        var encoder = VT100InputEncoder()
        let altX = tap(.x, holding: [.leftAlt], encoder: &encoder)
        let altShiftB = tap(.b, holding: [.rightAlt, .leftShift], encoder: &encoder)
        #expect(altX == [0x1B] + Array("x".utf8))
        #expect(altShiftB == [0x1B] + Array("B".utf8))
    }

    @Test func modifiersAndKeyUpsAreSilent() {
        var encoder = VT100InputEncoder()
        let modifierDown = encoder.encode(.key(.leftControl, down: true))
        let modifierUp = encoder.encode(.key(.leftControl, down: false))
        let keyUp = encoder.encode(.key(.a, down: false))
        #expect(modifierDown.isEmpty)
        #expect(modifierUp.isEmpty)
        #expect(keyUp.isEmpty)
    }

    @Test func releasedModifierNoLongerApplies() {
        var encoder = VT100InputEncoder()
        _ = tap(.a, holding: [.leftControl], encoder: &encoder)
        let plain = tap(.a, encoder: &encoder)
        #expect(plain == Array("a".utf8))
    }

    @Test func textIsUTF8() {
        var encoder = VT100InputEncoder()
        let bytes = encoder.encode(.text("héllo 中"))
        #expect(bytes == Array("héllo 中".utf8))
    }

    @Test func pointerEventsAreIgnored() {
        var encoder = VT100InputEncoder()
        let move = encoder.encode(.pointerMove(x: 1, y: 1))
        let wheel = encoder.encode(.scroll(delta: 120, horizontal: false, x: 1, y: 1))
        #expect(move.isEmpty)
        #expect(wheel.isEmpty)
    }
}
