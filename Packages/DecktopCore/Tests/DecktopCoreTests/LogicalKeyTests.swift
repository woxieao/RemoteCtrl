import Testing
import DecktopCore

@Suite("LogicalKey")
struct LogicalKeyTests {
    @Test func characterRoundTripsForEveryPrintableKey() {
        for key in LogicalKey.allCases {
            guard let character = key.character else { continue }
            #expect(LogicalKey(character: character) == key, "round trip failed for \(key)")
        }
    }

    @Test func uppercaseLettersMapToSameKey() {
        #expect(LogicalKey(character: "Q") == .q)
    }

    @Test func shiftedSymbolsAreNotUnshiftedKeys() {
        #expect(LogicalKey(character: "!") == nil)
        #expect(LogicalKey(character: "中") == nil)
    }

    @Test func modifierClassification() {
        #expect(LogicalKey.leftShift.isModifier)
        #expect(LogicalKey.leftCommand.isModifier)
        #expect(!LogicalKey.capsLock.isModifier)
        #expect(!LogicalKey.a.isModifier)
    }

    @Test func shiftedCharacterFollowsUSLayout() {
        #expect(LogicalKey.digit2.shiftedCharacter == "@")
        #expect(LogicalKey.backslash.shiftedCharacter == "|")
        #expect(LogicalKey.m.shiftedCharacter == "M")
        #expect(LogicalKey.f1.shiftedCharacter == nil)
    }
}
