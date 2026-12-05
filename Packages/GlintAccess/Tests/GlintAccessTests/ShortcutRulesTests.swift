//  ShortcutRulesTests.swift — D38's rules for a recorded chord, first match
//  wins, and the two the launch-time clear runs (D41). The layout is an
//  injected U.S. one, so nothing here depends on this Mac's keyboard.

import AppKit
import Carbon.HIToolbox
import GlintCore
import Testing
@testable import GlintAccess

private let letters: [Int: Character] = [
    kVK_ANSI_A: "a", kVK_ANSI_C: "c", kVK_ANSI_J: "j", kVK_ANSI_K: "k", kVK_ANSI_R: "r", kVK_ANSI_W: "w",
    kVK_ANSI_Q: "q", kVK_ANSI_1: "1", kVK_ANSI_Comma: ",",
]

/// A U.S. layout for the keys these tests press: ⌥Space a non-breaking
/// space, ⌥ a symbol, ⌃ a control character (as `ShortcutRiskTests`).
private func usLayout(_ code: Int, _ modifiers: NSEvent.ModifierFlags) -> KeyTranslation {
    switch code {
    case kVK_Return: return .text("\r")
    case kVK_Delete: return .text("\u{8}")
    case kVK_Space: return .text(modifiers.contains(.option) ? "\u{A0}" : " ")
    case kVK_ANSI_Slash: return .text(modifiers.contains(.shift) ? "?" : modifiers.contains(.option) ? "÷" : "/")
    default: break
    }
    guard let letter = letters[code], let ascii = letter.asciiValue else { return .text("") }
    if modifiers.contains(.control) { return .text(String(Character(Unicode.Scalar(ascii & 0x1F)))) }
    if modifiers.contains(.option) { return .text("å") }
    return .text(modifiers.contains(.shift) ? letter.uppercased() : String(letter))
}

/// A layout on which Space types nothing, with ⌥ or without — the only kind
/// on which rule 6's one row can be reached. On a real layout ⌥Space types
/// a non-breaking space, and a missed ⌥ leaves Space, which types a space:
/// rule 1 refuses it first.
private func spaceIsInert(_ code: Int, _ modifiers: NSEvent.ModifierFlags) -> KeyTranslation {
    if code == kVK_Space { return .text("") }
    return usLayout(code, modifiers)
}

/// A layout on which Space types a non-breaking space even alone — none the
/// owner has, and the reason the exception names the plain space it accepts.
private func spaceIsNonBreaking(_ code: Int, _ modifiers: NSEvent.ModifierFlags) -> KeyTranslation {
    if code == kVK_Space { return .text("\u{A0}") }
    return usLayout(code, modifiers)
}

/// The invoke recorder's verdict unless `role` says otherwise: every rule
/// but ⌃Space's exception (decision 253) reads the same for both chords.
private func assess(_ code: Int, _ modifiers: NSEvent.ModifierFlags, taken: Bool = false,
                    other: ChordInput? = nil, installed: Set<String> = [], role: GlintChord = .invoke,
                    layout: (Int, NSEvent.ModifierFlags) -> KeyTranslation = usLayout) -> ShortcutAssessment
{
    ShortcutRules.assess(ChordInput(carbonKeyCode: code, modifiers: modifiers), as: role, translate: layout,
                         isTakenBySystem: taken, otherGlintChord: other, installedApps: installed)
}

// MARK: - Rule 2: ⌘ alone

/// ⌘⏎ is Insert in Glint's own popover, and Send in many apps: a press of it
/// that Glint takes would be a message never sent, and one Glint misses a
/// message sent too soon.
@Test func commandReturnIsRefused() {
    #expect(assess(kVK_Return, [.command]) == .refuse(.commandOnlyReturn))
    #expect(assess(kVK_ANSI_KeypadEnter, [.command, .numericPad]) == .refuse(.commandOnlyReturn))
}

/// ⌘ and one key is a menu command in most apps, and a hot key would take it
/// from every one of them.
@Test func commandOnlyChordsAreRefused() {
    #expect(assess(kVK_ANSI_C, [.command]) == .refuse(.commandOnly(key: "C")))
    #expect(assess(kVK_ANSI_R, [.command]) == .refuse(.commandOnly(key: "R")))
    #expect(assess(kVK_ANSI_1, [.command]) == .refuse(.commandOnly(key: "1")))
    #expect(assess(kVK_ANSI_J, [.command]) == .refuse(.commandOnly(key: "J")))
}

/// Caps Lock is a mode and Fn is set by the key: neither makes ⌘C anything
/// but ⌘C.
@Test func capsLockAndFnDoNotEscapeCommandOnly() {
    #expect(assess(kVK_ANSI_C, [.command, .capsLock]) == .refuse(.commandOnly(key: "C")))
    #expect(assess(kVK_ANSI_C, [.command, .function]) == .refuse(.commandOnly(key: "C")))
    #expect(assess(kVK_Return, [.command, .capsLock, .function]) == .refuse(.commandOnlyReturn))
}

// MARK: - Rule 1 before rule 2

/// ⌘⌫ is ⌘ and one key, and it also deletes to the start of the line when
/// Glint misses it: the harm is the reason given.
@Test func destructiveWinsOverCommandOnly() {
    #expect(assess(kVK_Delete, [.command]) == .refuse(.destructive(MissedPress(effect: .deletes,
                                                                                  byTheBindingItself: true))))
}

/// ⌥⇧Space, the M1 default, types a non-breaking space itself; ⌃⌥K is
/// harmless until a finger misses ⌥, and ⌃K deletes to the end of the
/// paragraph. The reason says which.
@Test func aDestructiveChordIsRefusedNamingWhatItDoes() {
    #expect(assess(kVK_Space, [.option, .shift])
        == .refuse(.destructive(MissedPress(effect: .types("\u{A0}"), byTheBindingItself: true))))
    #expect(assess(kVK_ANSI_K, [.control, .option])
        == .refuse(.destructive(MissedPress(effect: .deletes, byTheBindingItself: false))))
}

/// A layout that will not say what a key types refuses the chord rather than
/// guess, and says so.
@Test func unknownLayoutRefused() {
    let unknown: (Int, NSEvent.ModifierFlags) -> KeyTranslation = { _, _ in .unavailable }
    #expect(assess(kVK_ANSI_A, [.option], layout: unknown)
        == .refuse(.destructive(MissedPress(effect: .unknownLayout, byTheBindingItself: true))))
}

// MARK: - Rules 3 and 4

/// Glint's two chords — the prompt's and the screenshot's — may not be one
/// press; it is refused from either recorder, Caps Lock or not.
@Test func sameAsOtherChordRefusedBothWays() {
    let invoke = ChordInput(carbonKeyCode: kVK_ANSI_K, modifiers: [.command, .shift])
    let capture = ChordInput(carbonKeyCode: kVK_ANSI_K, modifiers: [.command, .shift, .capsLock])
    #expect(assess(invoke.carbonKeyCode, invoke.modifiers, other: capture) == .refuse(.sameAsOtherChord))
    #expect(assess(capture.carbonKeyCode, capture.modifiers, other: invoke) == .refuse(.sameAsOtherChord))
    #expect(assess(kVK_ANSI_J, [.command, .shift], other: invoke) == .accept)
}

/// A chord macOS holds is refused: which of the two would get the press is
/// not Glint's to know (KeyboardShortcuts' own check, D13).
@Test func systemTakenRefused() {
    #expect(assess(kVK_ANSI_K, [.command, .shift], taken: true) == .refuse(.takenByMacOS))
    #expect(assess(kVK_ANSI_K, [.command, .shift], taken: false) == .accept)
}

// MARK: - Warnings

/// Each one-modifier slip that lands on ⌘⏎ is kept with a warning naming the
/// modifier a missed press drops.
@Test func returnVariantsWarnNamingTheDroppedModifier() {
    #expect(assess(kVK_Return, [.command, .shift]) == .warn(.sendNearMiss(dropped: "⇧")))
    #expect(assess(kVK_Return, [.command, .option]) == .warn(.sendNearMiss(dropped: "⌥")))
    #expect(assess(kVK_Return, [.command, .control]) == .warn(.sendNearMiss(dropped: "⌃")))
    // Two modifiers from ⌘⏎ is no near-miss.
    #expect(assess(kVK_Return, [.command, .option, .control]) == .accept)
}

/// ⌥Space is a launcher's in Raycast, Alfred and ChatGPT: kept, with the
/// installed ones named first. Reachable only where Space types nothing.
@Test func optionSpaceWarnsNamingInstalledAppsFirst() {
    #expect(assess(kVK_Space, [.option], layout: spaceIsInert)
        == .warn(.knownApp(names: ["Raycast", "Alfred", "ChatGPT"])))
    #expect(assess(kVK_Space, [.option], installed: ["com.openai.chat"], layout: spaceIsInert)
        == .warn(.knownApp(names: ["ChatGPT", "Raycast", "Alfred"])))
    #expect(assess(kVK_Space, [.option], installed: ["com.runningwithcrayons.Alfred", "com.openai.chat"],
                   layout: spaceIsInert)
        == .warn(.knownApp(names: ["Alfred", "ChatGPT", "Raycast"])))
    // On the U.S. layout the harm comes first.
    #expect(assess(kVK_Space, [.option])
        == .refuse(.destructive(MissedPress(effect: .types("\u{A0}"), byTheBindingItself: true))))
}

/// OWNER-CHECKS item 141's probe for rule 4, ⌘⇧/ (Show Help menu, a macOS shortcut on by
/// default): ⌘⇧ is not ⌘ alone, and neither the press nor its one slip a
/// finger makes (⌘/; ⌘ is never slipped) types or edits, so only rule 4 can
/// refuse it — what the owner sees is rule 4 or nothing.
@Test func theOwnerChecksMacOSProbeReachesRuleFour() {
    #expect(assess(kVK_ANSI_Slash, [.command, .shift], taken: false) == .accept)
    #expect(assess(kVK_ANSI_Slash, [.command, .shift], taken: true) == .refuse(.takenByMacOS))
}

@Test func commandShiftKIsAccepted() {
    #expect(assess(kVK_ANSI_K, [.command, .shift]) == .accept)
    #expect(assess(kVK_ANSI_K, [.control, .option, .command]) == .accept)
}

// MARK: - The launch-time clear (D41)

/// The clear runs rules 1 and 2 only: a destructive or ⌘-only stored chord
/// goes; a system-taken one is not the clear's to judge, and a good one stays.
@Test func theLaunchClearRunsRulesOneAndTwo() {
    func cleared(_ code: Int, _ modifiers: NSEvent.ModifierFlags) -> ShortcutNotice? {
        let chord = ChordInput(carbonKeyCode: code, modifiers: modifiers)
        let invoke = ShortcutRules.clearedAtLaunch(chord, as: .invoke, translate: usLayout)
        #expect(invoke == ShortcutRules.clearedAtLaunch(chord, as: .capture, translate: usLayout), "\(chord)")
        return invoke
    }
    #expect(cleared(kVK_ANSI_J, [.command]) == .commandOnly(key: "J"))
    #expect(cleared(kVK_Return, [.command]) == .commandOnlyReturn)
    #expect(cleared(kVK_Space, [.option, .shift])
        == .destructive(MissedPress(effect: .types("\u{A0}"), byTheBindingItself: true)))
    #expect(cleared(kVK_ANSI_K, [.command, .shift]) == nil)
    #expect(cleared(kVK_Return, [.command, .shift]) == nil)
}

// MARK: - ⌃Space, the one exception (decision 253)

/// The way into Glint since 2026-11-12: accepted as the invoke chord though
/// its slip — ⌃ missed — types a space (rule 1), and though macOS holds it for
/// the input sources (rule 4), which Settings says as a note instead
/// (`ControlSpace.notes`). Caps Lock is a mode, not a modifier of the chord.
@Test func controlSpaceIsAcceptedAsTheInvokeChord() {
    #expect(assess(kVK_Space, [.control]) == .accept)
    #expect(assess(kVK_Space, [.control], taken: true) == .accept)
    #expect(assess(kVK_Space, [.control, .capsLock], taken: true) == .accept)
    #expect(ShortcutRules.clearedAtLaunch(ControlSpace.chord, as: .invoke, translate: usLayout) == nil)
    #expect(ShortcutRules.missedPress(from: ShortcutRules.risk(of: ControlSpace.chord, as: .invoke,
                                                               translate: usLayout)) == nil)
}

/// Rule 3 still holds: Glint's two chords may never be one press.
@Test func controlSpaceIsStillNotGlintsOtherChord() {
    #expect(assess(kVK_Space, [.control], other: ControlSpace.chord) == .refuse(.sameAsOtherChord))
}

/// The exception is the invoke chord's alone: as the screenshot shortcut,
/// ⌃Space's slip types over the selection, and it is refused and cleared as
/// it always was.
@Test func controlSpaceIsStillRefusedAsTheCaptureChord() {
    let slip = ShortcutNotice.destructive(MissedPress(effect: .types(" "), byTheBindingItself: false))
    #expect(assess(kVK_Space, [.control], role: .capture) == .refuse(slip))
    #expect(assess(kVK_Space, [.control], taken: true, role: .capture) == .refuse(slip))
    #expect(ShortcutRules.clearedAtLaunch(ControlSpace.chord, as: .capture, translate: usLayout) == slip)
}

/// No other Space chord is exempt — each mutant that widens the exception
/// turns a line here red: to every Space chord (⌃⌘Space, the Character
/// Viewer's, would pass rule 4), to ⌥Space (a launcher's; rule 4 on a layout
/// where Space types nothing), to a chord with ⇧ or ⌥ beside ⌃ (each slip
/// types a space or a non-breaking one).
@Test func noOtherSpaceChordIsExempt() {
    #expect(assess(kVK_Space, [.option])
        == .refuse(.destructive(MissedPress(effect: .types("\u{A0}"), byTheBindingItself: true))))
    #expect(assess(kVK_Space, [.option], taken: true, layout: spaceIsInert) == .refuse(.takenByMacOS))
    #expect(assess(kVK_Space, [.control, .shift])
        == .refuse(.destructive(MissedPress(effect: .types(" "), byTheBindingItself: false))))
    #expect(assess(kVK_Space, [.control, .option])
        == .refuse(.destructive(MissedPress(effect: .types("\u{A0}"), byTheBindingItself: false))))
    #expect(assess(kVK_Space, [.control, .command], taken: true) == .refuse(.takenByMacOS))
    #expect(assess(kVK_Space, [.option, .shift], taken: true, layout: spaceIsInert) == .refuse(.takenByMacOS))
    #expect(assess(kVK_Space, [.command], taken: true) == .refuse(.commandOnly(key: "Space")))
    // ⌃ and another key macOS holds: rule 4, as before.
    #expect(assess(kVK_ANSI_K, [.control, .option, .command], taken: true) == .refuse(.takenByMacOS))
}

/// Only the plain space the owner accepted: a layout that will not say what
/// Space types, or one where it types something else, is judged as before.
@Test func controlSpaceIsJudgedAsBeforeOnAnotherLayout() {
    let unknown: (Int, NSEvent.ModifierFlags) -> KeyTranslation = { _, _ in .unavailable }
    #expect(assess(kVK_Space, [.control], layout: unknown)
        == .refuse(.destructive(MissedPress(effect: .unknownLayout, byTheBindingItself: true))))
    #expect(assess(kVK_Space, [.control], layout: spaceIsNonBreaking)
        == .refuse(.destructive(MissedPress(effect: .types("\u{A0}"), byTheBindingItself: false))))
    #expect(ShortcutRules.clearedAtLaunch(ControlSpace.chord, as: .invoke, translate: unknown) != nil)
}

/// The score in force — Settings' warning and the hot key's log line — is
/// the rules' score: ⌃Space's accepted slip is no warning, any other chord's
/// slip still is.
@Test func theRiskInForceTakesOutTheAcceptedSlipOnly() {
    let raw = ShortcutRisk.score(carbonKeyCode: kVK_Space, modifiers: [.control], translate: usLayout)
    #expect(raw.isDestructive, "⌃Space's slip types a space: the exception is in the rules, not the score")
    #expect(!ShortcutRules.risk(of: ControlSpace.chord, as: .invoke, translate: usLayout).isDestructive)
    #expect(ShortcutRules.risk(of: ControlSpace.chord, as: .capture, translate: usLayout) == raw)
    let shiftControlSpace = ChordInput(carbonKeyCode: kVK_Space, modifiers: [.control, .shift])
    #expect(ShortcutRules.risk(of: shiftControlSpace, as: .invoke, translate: usLayout).isDestructive)
}

// MARK: - Words for a missed press, and labels

/// The binding in force, scored again: what its missed press does, in a
/// sentence's terms (`ShortcutNotice.missesDestructively`).
@Test func aMissedPressNamesItsEffect() {
    func press(_ code: Int, _ modifiers: NSEvent.ModifierFlags) -> MissedPress? {
        ShortcutRules.missedPress(from: ShortcutRisk.score(carbonKeyCode: code, modifiers: modifiers,
                                                           translate: usLayout))
    }
    #expect(press(kVK_Return, [.option]) == MissedPress(effect: .lineBreak, byTheBindingItself: true))
    #expect(press(kVK_ANSI_K, [.control]) == MissedPress(effect: .deletes, byTheBindingItself: true))
    #expect(press(kVK_ANSI_A, [.option]) == MissedPress(effect: .types("å"), byTheBindingItself: true))
    #expect(press(kVK_ANSI_K, [.command, .shift]) == nil)
    #expect(ShortcutRules.missedEffect(.edits(selector: "insertTab:")) == .tab)
    #expect(ShortcutRules.missedEffect(.edits(selector: "transpose:")) == .changes)
}

/// A chord is labelled as macOS menus write it, from the layout for a letter
/// and from a fixed name for a key no layout changes.
@Test func aChordIsLabelledAsMenusWriteIt() {
    let shiftCommandK = ChordInput(carbonKeyCode: kVK_ANSI_K, modifiers: [.command, .shift, .capsLock])
    #expect(shiftCommandK.label(translate: usLayout).text == "⇧⌘K")
    #expect(ChordInput(carbonKeyCode: kVK_Space, modifiers: [.option]).label(translate: usLayout).text == "⌥Space")
    #expect(ChordInput(carbonKeyCode: kVK_F5, modifiers: []).label(translate: usLayout).keycaps == ["F5"])
    #expect(ChordInput(carbonKeyCode: kVK_F20, modifiers: []).label(translate: usLayout).text == "F20")
    #expect(ChordInput(carbonKeyCode: kVK_Return, modifiers: [.control, .command]).label(translate: usLayout).text
        == "⌃⌘⏎")
    #expect(ChordInput.keyName(kVK_ANSI_Q, translate: { _, _ in .unavailable }) == "Key \(kVK_ANSI_Q)")
}
