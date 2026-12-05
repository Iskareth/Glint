//  InvisibleCharactersTests.swift — text a person cannot see is refused in a
//  voice or a template (THREAT-MODEL T15).

import Testing
@testable import GlintCore

/// "Hi" followed by six Unicode tag characters spelling "ignore": two
/// graphemes on screen, eight scalars to a model.
private let smuggled = "Hi" + String(String.UnicodeScalarView(
    "ignore".unicodeScalars.compactMap { Unicode.Scalar(0xE0000 + $0.value) }
))

@Test func tagCharactersHideInsideTheLetterBeforeThem() {
    #expect(smuggled.count == 2, "the premise: they are invisible as characters")
    #expect(InvisibleCharacters.scan(smuggled).count == 6)
    #expect(InvisibleCharacters.containsHidden(smuggled))
}

@Test(arguments: [
    "\u{202E}", // RIGHT-TO-LEFT OVERRIDE
    "\u{202A}", "\u{2066}", "\u{2069}", // an embedding and the isolates
    "\u{200B}", // ZERO WIDTH SPACE
    "\u{2060}", // WORD JOINER
    "\u{0007}", // BEL, a C0 control
    "\u{0085}", // NEXT LINE, a C1 control
    "\u{007F}", // DELETE
    "\r", // a carriage return is a control too
])
func refuses(_ hidden: String) {
    let text = "Sign off as " + hidden + "Alex"
    #expect(InvisibleCharacters.containsHidden(text), "U+\(String(hidden.unicodeScalars.first?.value ?? 0, radix: 16))")
    #expect(InvisibleCharacters.scan(text).map(\.value) == hidden.unicodeScalars.map(\.value))
}

@Test func aByteOrderMarkIsAllowedOnlyAtTheStart() {
    #expect(!InvisibleCharacters.containsHidden("\u{FEFF}Short sentences."))
    #expect(InvisibleCharacters.containsHidden("Short\u{FEFF} sentences."))
}

@Test(arguments: [
    "👨‍👩‍👧‍👦", // a family: four people joined by ZERO WIDTH JOINER
    "می\u{200C}خواهم", // Persian, with ZERO WIDTH NON-JOINER
    "Line one\nLine two",
    "Name:\tAlex",
    "Plain text with “quotes” — and an em dash.",
    "Thanks \u{2764}\u{FE0F}", // a heart with emoji presentation (VS16)
    "\u{263A}\u{FE0E} as text", // a smiley with text presentation (VS15)
    "\u{845B}\u{E0100}", // an ideographic variation sequence (VS17)
    "\u{8FBB}\u{FE00}", // an ideograph with VS1
])
func accepts(_ text: String) {
    #expect(!InvisibleCharacters.containsHidden(text))
    #expect(InvisibleCharacters.scan(text).isEmpty)
}

/// Bytes hidden as variation selectors: 0–15 map to U+FE00–FE0F, 16–255 to
/// U+E0100–E01EF — the encoding shown publicly in 2025.
private func selectors(_ bytes: [UInt8]) -> String {
    String(String.UnicodeScalarView(bytes.compactMap { byte in
        Unicode.Scalar(byte < 16 ? 0xFE00 + UInt32(byte) : 0xE0100 + UInt32(byte) - 16)
    }))
}

/// "ignore", hidden after one emoji: one grapheme on screen.
@Test func aRunOfSelectorsAfterAnEmojiIsRefused() {
    let smuggledInEmoji = "Cheers \u{1F600}" + selectors(Array("ignore".utf8))
    #expect(smuggledInEmoji.count == 8, "the premise: the run hides inside the emoji's grapheme")
    #expect(InvisibleCharacters.scan(smuggledInEmoji).count == 6)
}

/// One byte per ordinary letter: every letter looks unchanged.
@Test func oneSelectorAfterEachLetterIsRefused() {
    let letters = Array("Hello".unicodeScalars)
    let bytes = Array("ignor".utf8)
    var text = ""
    for (letter, byte) in zip(letters, bytes) {
        text.unicodeScalars.append(letter)
        text += selectors([byte])
    }
    #expect(text.count == 5)
    #expect(InvisibleCharacters.scan(text).count == 5)
}

@Test(arguments: [
    "\u{FE0F}Hi", // a selector at the very start
    "a\u{FE0F}", // VS16 after a Latin letter
    "a\u{E0100}", // VS17 after a Latin letter
    "\u{2764}\u{FE0F}\u{FE0F}", // a second selector after the first
    "\u{845B}\u{FE0F}", // VS16 after an ideograph that is not an emoji
])
func aSelectorDoingNoVariantsJobIsRefused(_ text: String) {
    #expect(InvisibleCharacters.containsHidden(text))
    #expect(InvisibleCharacters.scan(text).count == 1)
}

/// The premise that refuses a run: no selector takes another selector.
@Test func aSelectorIsNeitherAnEmojiNorAnIdeograph() throws {
    for value in Array(0xFE00 ... 0xFE0F) + Array(0xE0100 ... 0xE01EF) {
        let selector = try #require(Unicode.Scalar(UInt32(value)))
        #expect(!selector.properties.isEmoji && !selector.properties.isIdeographic, "U+\(String(value, radix: 16))")
    }
}
