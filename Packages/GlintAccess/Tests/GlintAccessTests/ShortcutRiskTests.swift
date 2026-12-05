//  ShortcutRiskTests.swift — a shortcut that reaches the app un-consumed must
//  not edit the user's selection (DESIGN decision L13). The layout is an
//  injected U.S. one, so the tests say nothing about this Mac's keyboard.

import AppKit
import Carbon.HIToolbox
import Testing
@testable import GlintAccess

private let letters: [Int: Character] = [
    kVK_ANSI_A: "a", kVK_ANSI_D: "d", kVK_ANSI_G: "g", kVK_ANSI_H: "h", kVK_ANSI_K: "k", kVK_ANSI_O: "o",
    kVK_ANSI_T: "t", kVK_ANSI_Y: "y",
]
private let optionLetters: [Int: String] = [
    kVK_ANSI_A: "å", kVK_ANSI_D: "∂", kVK_ANSI_G: "©", kVK_ANSI_H: "˙", kVK_ANSI_K: "˚", kVK_ANSI_O: "ø",
    kVK_ANSI_T: "†", kVK_ANSI_Y: "¥",
]

/// What `UCKeyTranslate` gives on a U.S. layout for the keys these tests
/// press: ⏎ is a carriage return and ⌫ a backspace whatever the modifiers,
/// ⌥Space and ⌥⇧Space a non-breaking space (measured, `App/Hotkey.swift`),
/// ⌃ a control character, ⌥ a symbol, ⇧ a capital.
private func usLayout(_ code: Int, _ modifiers: NSEvent.ModifierFlags) -> KeyTranslation {
    switch code {
    case kVK_Return: return .text("\r")
    case kVK_Delete: return .text("\u{8}")
    case kVK_Space: return .text(modifiers.contains(.option) ? "\u{A0}" : " ")
    default: break
    }
    guard let letter = letters[code], let ascii = letter.asciiValue else { return .text("") }
    if modifiers.contains(.control) { return .text(String(Character(Unicode.Scalar(ascii & 0x1F)))) }
    if modifiers.contains(.option) { return .text(optionLetters[code] ?? "") }
    return .text(modifiers.contains(.shift) ? letter.uppercased() : String(letter))
}

private func score(_ code: Int, _ modifiers: NSEvent.ModifierFlags,
                   layout: (Int, NSEvent.ModifierFlags) -> KeyTranslation = usLayout) -> ShortcutRisk
{
    ShortcutRisk.score(carbonKeyCode: code, modifiers: modifiers, translate: layout)
}

/// Each of these, pressed un-consumed, edits a selection through the
/// system's key bindings — whatever its modifiers.
@Test(arguments: [
    (kVK_Return, NSEvent.ModifierFlags(), "insertNewline:"), // ⏎
    (kVK_Return, [.option], "insertNewlineIgnoringFieldEditor:"), // ⌥⏎
    (kVK_Return, [.shift], "insertNewline:"), // ⇧⏎
    (kVK_Return, [.option, .shift], "insertNewlineIgnoringFieldEditor:"), // ⌥⇧⏎, the retired Repeat key
    (kVK_ANSI_K, [.control], "deleteToEndOfParagraph:"), // ⌃K
    (kVK_ANSI_D, [.control], "deleteForward:"), // ⌃D
    (kVK_ANSI_H, [.control], "deleteBackward:"), // ⌃H
    (kVK_ANSI_O, [.control], "insertNewlineIgnoringFieldEditor:"), // ⌃O
    (kVK_ANSI_T, [.control], "transpose:"), // ⌃T
    (kVK_ANSI_Y, [.control], "yank:"), // ⌃Y
    (kVK_Delete, [.command], "deleteToBeginningOfLine:"), // ⌘⌫
] as [(Int, NSEvent.ModifierFlags, String)])
func editingBindingsAreDestructive(code: Int, modifiers: NSEvent.ModifierFlags, selector: String) {
    let risk = score(code, modifiers)
    #expect(risk.isDestructive)
    #expect(risk.fallThrough.effect == .edits(selector: selector))
    #expect(risk.example?.effect == .edits(selector: selector))
}

/// M1's case: ⌥⇧Space's one-modifier slip, ⌥Space, types a non-breaking
/// space over the selection.
@Test func optionShiftSpaceIsDestructiveThroughItsSlip() throws {
    let risk = score(kVK_Space, [.option, .shift])
    #expect(risk.isDestructive)
    let slip = try #require(risk.slips.first { $0.modifiers == [.option] })
    #expect(slip.effect == .types("\u{A0}"))
}

@Test(arguments: [
    (kVK_ANSI_K, NSEvent.ModifierFlags([.command, .shift])), // ⌘⇧K
    (kVK_ANSI_G, NSEvent.ModifierFlags([.control, .option, .command])), // ⌃⌥⌘G
])
func keyEquivalentsAreInert(code: Int, modifiers: NSEvent.ModifierFlags) {
    let risk = score(code, modifiers)
    #expect(!risk.isDestructive)
    #expect(risk.fallThrough.effect == .inert)
    #expect(risk.slips.isEmpty)
    #expect(risk.example == nil)
}

@Test func aPlainLetterTypesItself() {
    #expect(score(kVK_ANSI_A, []).fallThrough.effect == .types("a"))
    #expect(score(kVK_ANSI_A, [.option]).fallThrough.effect == .types("å"))
}

/// A layout that will not say what a key types counts as destructive — the
/// direction a scorer may fail in — except where no binding with those
/// modifiers could edit text whatever the key: ⌘ combinations stay
/// recordable, as they were in M4.
@Test func anUnknownLayoutIsDestructive() {
    let unknown: (Int, NSEvent.ModifierFlags) -> KeyTranslation = { _, _ in .unavailable }
    #expect(score(kVK_ANSI_A, [.option], layout: unknown).fallThrough.effect == .unknown)
    #expect(score(kVK_ANSI_A, [.option], layout: unknown).isDestructive)
    #expect(score(kVK_ANSI_K, [.control], layout: unknown).fallThrough.effect == .unknown)
    #expect(score(kVK_ANSI_K, [.command, .shift], layout: unknown).fallThrough.effect == .inert)
    // Keys AppKit names the same on every layout are still known: what the
    // refusal suggests instead — a key like Escape or F5 — stays recordable.
    #expect(score(kVK_Return, [.option], layout: unknown).fallThrough.effect
        == .edits(selector: "insertNewlineIgnoringFieldEditor:"))
    #expect(!score(kVK_Escape, [], layout: unknown).isDestructive)
    #expect(!score(kVK_F5, [.option], layout: unknown).isDestructive)
    #expect(!score(kVK_Escape, []).isDestructive)
}

/// The derived table is the system's, not a hand-picked list.
@Test func theTableIsTheDerivedOne() {
    #expect(StandardKeyBindings.table.count == 105)
    #expect(StandardKeyBindings.table["^k"] == ["deleteToEndOfParagraph:"])
    #expect(StandardKeyBindings.table["@\u{7F}"] == ["deleteToBeginningOfLine:"])
    #expect(StandardKeyBindings.table.values.allSatisfy { $0 != ["noop:"] })
}
