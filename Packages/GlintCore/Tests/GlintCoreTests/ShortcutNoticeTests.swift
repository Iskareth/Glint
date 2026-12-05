//  ShortcutNoticeTests.swift — the plain values a shortcut's reasons travel
//  in between GlintAccess's rules and GlintUI's sentences (M6a, D38, D41).

import Testing
@testable import GlintCore

/// A chord reads as macOS writes it — ⌃ ⌥ ⇧ ⌘, then the key — whatever
/// order its modifiers were collected in, so `⇧⌘K` in a sentence matches the
/// keycaps beside it and the menus the user knows.
@Test func aChordsModifiersReadInMacOSOrder() {
    let label = ChordLabel(modifiers: ["⌘", "⇧"], key: "K")
    #expect(label.text == "⇧⌘K")
    #expect(label.keycaps == ["⇧", "⌘", "K"])
    let all = ChordLabel(modifiers: ["⌘", "⇧", "⌥", "⌃"], key: "Space")
    #expect(all.text == "⌃⌥⇧⌘Space")
    #expect(ChordLabel(modifiers: [], key: "F5").keycaps == ["F5"])
}

/// A modifier collected twice is one keycap.
@Test func aRepeatedModifierIsOneKeycap() {
    #expect(ChordLabel(modifiers: ["⌥", "⌥"], key: "K").keycaps == ["⌥", "K"])
}

/// A warning keeps the change — the recorder stores, then shows why — and
/// only a refusal does not (D38: `KeyboardShortcuts.setShortcut` runs on
/// accept and warn only).
@Test func onlyARefusalDropsTheChange() {
    #expect(ShortcutAssessment.accept.keeps)
    #expect(ShortcutAssessment.warn(.knownApp(names: ["Raycast"])).keeps)
    #expect(!ShortcutAssessment.refuse(.commandOnlyReturn).keeps)
    #expect(ShortcutAssessment.accept.notice == nil)
    #expect(ShortcutAssessment.warn(.sparkIsTheOnlyWayIn).notice == .sparkIsTheOnlyWayIn)
    #expect(ShortcutAssessment.refuse(.noWayIn).notice == .noWayIn)
}
