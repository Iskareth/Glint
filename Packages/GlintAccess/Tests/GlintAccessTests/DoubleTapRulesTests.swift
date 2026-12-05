//  DoubleTapRulesTests.swift — a double-tap choice gets notes, never a
//  refusal (D16).

import GlintCore
import Testing
@testable import GlintAccess

/// The notes a double tap can carry. Anything else — a chord's refusal
/// reason — would be the rules refusing a modifier, which cannot type.
private let tapNotes: [ShortcutNotice] = [
    .claudeQuickEntry, .typeToSiri, .dictationControlTwice, .jetBrainsShiftTwice, .tapNeedsAccessibility,
]

/// Every choice, with every app installed or none, trusted or not, gets only
/// the notes a tap can have — and each modifier's own one.
@Test func aDoubleTapNeverRefuses() {
    for modifier in DoubleTapModifier.allCases {
        for installed in [Set<String>(), [DoubleTapRules.claudeAppBundleID], DoubleTapRules.jetBrainsBundleIDs] {
            for trusted in [true, false] {
                let notes = DoubleTapRules.notes(for: modifier, installedApps: installed, trusted: trusted)
                #expect(notes.allSatisfy(tapNotes.contains), "\(modifier): \(notes)")
            }
        }
    }
    #expect(DoubleTapRules.notes(for: .command, installedApps: [], trusted: true) == [.typeToSiri])
    #expect(DoubleTapRules.notes(for: .control, installedApps: [], trusted: true) == [.dictationControlTwice])
    #expect(DoubleTapRules.notes(for: .shift, installedApps: [], trusted: true) == [])
    #expect(DoubleTapRules.notes(for: nil, installedApps: [DoubleTapRules.claudeAppBundleID], trusted: false) == [])
}

/// ⌥⌥ is the Claude app's quick entry: said when that app is installed, and
/// not otherwise.
@Test func optionNamesTheClaudeAppOnlyWhenItIsInstalled() {
    #expect(DoubleTapRules.notes(for: .option, installedApps: [DoubleTapRules.claudeAppBundleID], trusted: true)
        == [.claudeQuickEntry])
    #expect(DoubleTapRules.notes(for: .option, installedApps: ["com.raycast.macos"], trusted: true) == [])
    #expect(DoubleTapRules.claudeAppBundleID == "com.anthropic.claudefordesktop")
}

/// ⇧⇧ is the default now, so the note must not greet everyone: said only when
/// an IDE that uses it is installed, as ⌥'s is for the Claude app.
@Test func shiftNamesJetBrainsOnlyWhenAnIDEIsInstalled() {
    for ide in DoubleTapRules.jetBrainsBundleIDs {
        #expect(DoubleTapRules.notes(for: .shift, installedApps: [ide], trusted: true) == [.jetBrainsShiftTwice], "\(ide)")
    }
    #expect(DoubleTapRules.jetBrainsBundleIDs.contains("com.jetbrains.intellij"))
    #expect(DoubleTapRules.notes(for: .shift, installedApps: ["com.raycast.macos", DoubleTapRules.claudeAppBundleID],
                                 trusted: true) == [])
    #expect(DoubleTapRules.notes(for: .shift, installedApps: ["com.jetbrains.intellij"], trusted: false)
        == [.jetBrainsShiftTwice, .tapNeedsAccessibility])
    // No other key's note hangs on it, and ⌃ keeps its Dictation note.
    #expect(DoubleTapRules.notes(for: .option, installedApps: DoubleTapRules.jetBrainsBundleIDs, trusted: true) == [])
    #expect(DoubleTapRules.notes(for: .control, installedApps: DoubleTapRules.jetBrainsBundleIDs, trusted: true)
        == [.dictationControlTwice])
}

/// Before the grant the double tap does not exist yet: said after the
/// modifier's own note.
@Test func untrustedSaysTheTapNeedsAccessibility() {
    #expect(DoubleTapRules.notes(for: .control, installedApps: [], trusted: false)
        == [.dictationControlTwice, .tapNeedsAccessibility])
    #expect(DoubleTapRules.notes(for: .option, installedApps: [], trusted: false) == [.tapNeedsAccessibility])
}
