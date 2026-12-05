//  ShortcutCaptureTests.swift — what the recorder does with each key while it
//  records (D14, D38): the pre-check, what is consumed and what goes on, and
//  the double tap recorded from four detectors.

import AppKit
import Carbon.HIToolbox
import GlintCore
import Testing
@testable import GlintAccess

private func press(_ code: Int, _ modifiers: NSEvent.ModifierFlags = []) -> ShortcutCapture.Decision {
    var capture = ShortcutCapture()
    return capture.handle(.keyDown(carbonKeyCode: code, modifiers: modifiers), now: ContinuousClock.now)
}

// MARK: - The pre-check

/// F1–F20 type nothing on any layout, so one may be a shortcut alone.
@Test func aLoneFunctionKeyIsAccepted() {
    #expect(press(kVK_F5) == .chord(ChordInput(carbonKeyCode: kVK_F5, modifiers: [])))
    // A laptop's F-row key carries Fn: it is not part of the chord.
    #expect(press(kVK_F5, [.function]) == .chord(ChordInput(carbonKeyCode: kVK_F5, modifiers: [])))
    #expect(press(kVK_F20, [.shift]) == .chord(ChordInput(carbonKeyCode: kVK_F20, modifiers: [.shift])))
}

/// A lone Esc with ⇧, a letter, a letter with ⇧: none has a modifier that can
/// carry a chord, so each would reach the user's document.
@Test func aLoneEscapeOrLetterIsRefused() {
    #expect(press(kVK_ANSI_A) == .refuse(.noModifier))
    #expect(press(kVK_ANSI_A, [.shift]) == .refuse(.noModifier))
    #expect(press(kVK_Escape, [.shift]) == .refuse(.noModifier))
    #expect(press(kVK_Space, [.capsLock]) == .refuse(.noModifier))
    // With a real modifier it is a chord, for the rules to judge.
    #expect(press(kVK_ANSI_A, [.option]) == .chord(ChordInput(carbonKeyCode: kVK_ANSI_A, modifiers: [.option])))
}

/// Arrow and navigation keys always carry Fn (and an arrow the numeric-pad
/// flag): neither is a modifier, so ↓ alone — which `ShortcutRisk` scores
/// inert — is refused, with ⇧ or without.
@Test func aLoneArrowIsRefused() {
    #expect(press(kVK_DownArrow, [.function, .numericPad]) == .refuse(.noModifier))
    #expect(press(kVK_DownArrow, [.function]) == .refuse(.noModifier))
    #expect(press(kVK_DownArrow, [.shift, .function, .numericPad]) == .refuse(.noModifier))
    #expect(press(kVK_Home, [.function]) == .refuse(.noModifier))
    #expect(press(kVK_PageDown, [.function]) == .refuse(.noModifier))
    // ⌥↓ is a chord.
    #expect(press(kVK_DownArrow, [.option, .function, .numericPad])
        == .chord(ChordInput(carbonKeyCode: kVK_DownArrow, modifiers: [.option, .numericPad])))
}

// MARK: - What is consumed

/// While recording, every key-down is the recorder's: ⏎ cannot press the
/// window's Continue and ⌘W, ⌘Q and ⌘, cannot act — each is recorded or
/// refused. Tab alone ends recording and goes on, so focus moves.
@Test func everyKeyDownButTabIsConsumedWhileRecording() {
    let returnKey = press(kVK_Return)
    #expect(returnKey == .refuse(.noModifier))
    #expect(returnKey.consumesEvent)
    for code in [kVK_ANSI_W, kVK_ANSI_Q, kVK_ANSI_Comma] {
        let decision = press(code, [.command])
        #expect(decision == .chord(ChordInput(carbonKeyCode: code, modifiers: [.command])))
        #expect(decision.consumesEvent)
    }
    let tab = press(kVK_Tab)
    #expect(tab == .endAndPassOn)
    #expect(!tab.consumesEvent)
}

/// With no modifier, Esc cancels and ⌫ or ⌦ clears, as the library's
/// recorder does; both are consumed.
@Test func escapeCancelsAndDeleteClears() {
    #expect(press(kVK_Escape) == .cancel)
    #expect(press(kVK_Delete) == .clear)
    #expect(press(kVK_ForwardDelete, [.function]) == .clear)
    #expect(press(kVK_Escape).consumesEvent && press(kVK_Delete).consumesEvent)
    // ⌘⌫ is a chord, for rule 1 to refuse.
    #expect(press(kVK_Delete, [.command]) == .chord(ChordInput(carbonKeyCode: kVK_Delete, modifiers: [.command])))
}

// MARK: - The double tap

/// Two clean taps of a modifier record a double tap of it, and the
/// `flagsChanged` events go on; a key pressed during a tap makes it a chord.
@Test func aDoubleTapIsRecordedAndAChordDuringATapIsNot() {
    let start = ContinuousClock.now
    func tap(_ capture: inout ShortcutCapture, _ flags: NSEvent.ModifierFlags, at offset: Int,
             keyInside: Bool = false) -> [ShortcutCapture.Decision]
    {
        var decisions = [capture.handle(.flagsChanged(flags), now: start + .milliseconds(offset))]
        if keyInside {
            decisions.append(capture.handle(.keyDown(carbonKeyCode: kVK_ANSI_C, modifiers: flags),
                                            now: start + .milliseconds(offset + 20)))
        }
        decisions.append(capture.handle(.flagsChanged([]), now: start + .milliseconds(offset + 60)))
        return decisions
    }

    var option = ShortcutCapture()
    #expect(tap(&option, .option, at: 0) == [.passOn, .passOn])
    #expect(tap(&option, .option, at: 200) == [.passOn, .doubleTap(.option)])
    #expect(!ShortcutCapture.Decision.doubleTap(.option).consumesEvent)

    var chord = ShortcutCapture()
    _ = tap(&chord, .command, at: 0, keyInside: true)
    #expect(tap(&chord, .command, at: 200) == [.passOn, .passOn], "⌘C then ⌘ is no double tap")

    var mixed = ShortcutCapture()
    _ = tap(&mixed, .control, at: 0)
    #expect(tap(&mixed, .shift, at: 200) == [.passOn, .passOn], "⌃ then ⇧ is no pair")
}
