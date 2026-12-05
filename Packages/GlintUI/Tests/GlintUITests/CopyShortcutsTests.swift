//  CopyShortcutsTests.swift — one sentence for every reason Glint gives about
//  a shortcut or the double tap (D15, D16, D38, D41; DESIGN §9.1, §9.4), and
//  about ⌃Space, the way in since 2026-11-12 (decisions 251–255).

import GlintCore
import Testing
@testable import GlintUI

/// One of every notice. `kind` below has no default, so a case added to
/// `ShortcutNotice` stops this file compiling until it is listed here.
private let everyNotice: [ShortcutNotice] = [
    .noModifier,
    .destructive(MissedPress(effect: .types("\u{A0}"), byTheBindingItself: true)),
    .commandOnlyReturn,
    .commandOnly(key: "J"),
    .sameAsOtherChord,
    .takenByMacOS,
    .sendNearMiss(dropped: "⇧"),
    .knownApp(names: ["Raycast", "Alfred", "ChatGPT"]),
    .missesDestructively(MissedPress(effect: .lineBreak, byTheBindingItself: false)),
    .shadowedBySystem,
    .claudeQuickEntry,
    .typeToSiri,
    .dictationControlTwice,
    .jetBrainsShiftTwice,
    .tapNeedsAccessibility,
    .noWayIn,
    .sparkIsTheOnlyWayIn,
    .inputSourceShortcut,
    .codeCompletion(names: ["VS Code", "Xcode"]),
    .controlSpaceSlip,
    .unprovenChordNoWayIn,
    .unprovenChordSparkIsTheOnlyWayIn,
]

private func kind(_ notice: ShortcutNotice) -> Int {
    switch notice {
    case .noModifier: 0
    case .destructive: 1
    case .commandOnlyReturn: 2
    case .commandOnly: 3
    case .sameAsOtherChord: 4
    case .takenByMacOS: 5
    case .sendNearMiss: 6
    case .knownApp: 7
    case .missesDestructively: 8
    case .shadowedBySystem: 9
    case .claudeQuickEntry: 10
    case .typeToSiri: 11
    case .dictationControlTwice: 12
    case .jetBrainsShiftTwice: 13
    case .tapNeedsAccessibility: 14
    case .noWayIn: 15
    case .sparkIsTheOnlyWayIn: 16
    case .inputSourceShortcut: 17
    case .codeCompletion: 18
    case .controlSpaceSlip: 19
    case .unprovenChordNoWayIn: 20
    case .unprovenChordSparkIsTheOnlyWayIn: 21
    }
}

/// Every notice has its own sentence: one, in sentence case, ending in a
/// full stop, no two alike.
@Test func oneSentencePerNotice() {
    #expect(Set(everyNotice.map(kind)) == Set(0 ... 21), "a notice is missing from the list")
    let sentences = everyNotice.map(Copy.Shortcuts.sentence)
    #expect(Set(sentences).count == sentences.count, "two notices share a sentence")
    for sentence in sentences {
        #expect(sentence.hasSuffix("."), "\(sentence)")
        #expect(!sentence.dropLast().contains(". "), "more than one sentence: \(sentence)")
        // A capital, a symbol (⌘⏎ …) or macOS, which is spelled so.
        #expect(sentence.hasPrefix("macOS") || sentence.first.map { $0.isUppercase || !$0.isLetter } == true,
                "\(sentence)")
    }
}

@Test func shortcutSentencesHaveNoExclamationMarks() {
    for notice in everyNotice {
        #expect(!Copy.Shortcuts.sentence(notice).contains("!"))
    }
    #expect(!Copy.Shortcuts.cleared(ChordLabel(modifiers: ["⌘"], key: "J"), role: .invoke,
                                    reason: .commandOnly(key: "J"), restored: .doubleTap(.shift)).contains("!"))
}

/// D38's new sentences, verbatim, and the near-miss naming the modifier a
/// missed press drops.
@Test func theNewSentencesAreVerbatimAndNameTheNearMiss() {
    #expect(Copy.Shortcuts.sentence(.commandOnlyReturn)
        == "⌘⏎ is Insert in Glint's popover and sends the message in many apps.")
    #expect(Copy.Shortcuts.sentence(.commandOnly(key: "J"))
        == "⌘J is a menu command in most apps — Glint would take it from all of them.")
    #expect(Copy.Shortcuts.sentence(.sendNearMiss(dropped: "⇧"))
        == "Missing ⇧ presses ⌘⏎, which sends the message in many apps.")
    #expect(Copy.Shortcuts.sentence(.sendNearMiss(dropped: "⌃")).contains("Missing ⌃ presses ⌘⏎"))
    #expect(Copy.Shortcuts.sentence(.knownApp(names: ["ChatGPT", "Raycast", "Alfred"]))
        .hasPrefix("ChatGPT, Raycast and Alfred "))
    #expect(Copy.Shortcuts.sentence(.knownApp(names: ["Alfred"])).hasPrefix("Alfred can use"))
}

/// `HotkeyRisk`'s sentences moved verbatim (M4–M5, `Hotkey.swift:197–255`).
@Test func theMovedSentencesAreVerbatim() {
    func risk(_ effect: MissedPressEffect, itself: Bool) -> String {
        Copy.Shortcuts.sentence(.missesDestructively(MissedPress(effect: effect, byTheBindingItself: itself)))
    }
    func refusal(_ effect: MissedPressEffect) -> String {
        Copy.Shortcuts.sentence(.destructive(MissedPress(effect: effect, byTheBindingItself: true)))
    }
    #expect(risk(.types("\u{A0}"), itself: true)
        == "If Glint ever misses this shortcut, pressing it types a non-breaking space over your selection.")
    #expect(risk(.types(" "), itself: false) == "Missing one key types a space over your selection.")
    #expect(risk(.lineBreak, itself: true)
        == "If Glint ever misses this shortcut, pressing it types a line break over your selection.")
    #expect(risk(.deletes, itself: false) == "Missing one key deletes your selection.")
    #expect(risk(.tab, itself: true) == "If Glint ever misses this shortcut, pressing it types a tab over your selection.")
    #expect(risk(.changes, itself: false) == "Missing one key changes your selection.")
    #expect(risk(.types("å"), itself: false) == "Missing one key types “å” over your selection.")
    #expect(refusal(.types("å"))
        == "This shortcut types “å” over your selection when Glint misses it — add ⌘, or use a key that types nothing.")
    #expect(refusal(.deletes) == "This shortcut deletes your selection when Glint misses it — use a different key.")
    #expect(Copy.Shortcuts.sentence(.tapNeedsAccessibility)
        == "The double tap needs Accessibility — until then, open Glint from the menu bar.")
}

/// The advice for a layout Glint cannot read names a function key, never
/// Escape: a lone Esc is refused now (D38), and as a global shortcut it
/// would take every Esc press from every app.
@Test func theMovedAdviceNamesNoEscape() {
    let unknown = MissedPress(effect: .unknownLayout, byTheBindingItself: true)
    for sentence in [Copy.Shortcuts.sentence(.destructive(unknown)), Copy.Shortcuts.sentence(.missesDestructively(unknown)),
                     Copy.General.shortcutExplanation]
    {
        #expect(!sentence.contains("Escape"), "\(sentence)")
        #expect(sentence.contains("function key like F5"), "\(sentence)")
    }
    #expect(Copy.Shortcuts.sentence(.destructive(unknown))
        == "Glint can't tell what this shortcut types on your keyboard layout — add ⌘, or use a function key like F5.")
}

/// A chord cleared at launch is named, with why — the reason's sentence
/// continuing after the colon — and what came back (D41, decision 255):
/// ⌃Space, or the double tap when ⌃Space itself was cleared.
@Test func aClearedChordIsNamedWithWhy() {
    let controlSpace = ChordLabel(modifiers: ["⌃"], key: "Space")
    #expect(Copy.Shortcuts.cleared(ChordLabel(modifiers: ["⌘"], key: "J"), role: .invoke,
                                   reason: .commandOnly(key: "J"), restored: .chord(controlSpace))
        == "⌘J was cleared: ⌘J is a menu command in most apps — Glint would take it from all of them. "
        + "Press ⌃Space to open Glint.")
    #expect(Copy.Shortcuts.cleared(controlSpace, role: .invoke,
                                   reason: .destructive(MissedPress(effect: .unknownLayout, byTheBindingItself: true)),
                                   restored: .doubleTap(.shift))
        == "⌃Space was cleared: Glint can't tell what this shortcut types on your keyboard layout — add ⌘, or use a "
        + "function key like F5. Double-tap ⇧ to open Glint.")
    #expect(Copy.Shortcuts.cleared(ChordLabel(modifiers: ["⌥", "⇧"], key: "Space"), role: .invoke,
                                   reason: .destructive(MissedPress(effect: .types("\u{A0}"), byTheBindingItself: true)),
                                   restored: nil)
        == "⌥⇧Space was cleared: this shortcut types a non-breaking space over your selection when Glint misses it "
        + "— add ⌘, or use a key that types nothing.")
    #expect(Copy.Shortcuts.cleared(ChordLabel(modifiers: ["⌘"], key: "K"), role: .capture,
                                   reason: .commandOnly(key: "K"), restored: nil)
        .hasPrefix("⌘K, the screenshot shortcut, was cleared: "))
}

/// ⌃Space's notes (decision 254), verbatim: what macOS's input-source
/// shortcut may do to it — macOS 15.7 took every press, macOS 27.2.1 let them
/// through (decision 280) — and where to turn that off, the editors it is code
/// completion in, and the slip the owner accepted — a note, with ⌘Z.
@Test func theControlSpaceNotesAreVerbatim() {
    #expect(Copy.Shortcuts.sentence(.inputSourceShortcut)
        == "macOS uses ⌃Space to switch keyboard languages, so it may not reach Glint — turn that off in Keyboard "
        + "Shortcuts › Input Sources.")
    #expect(Copy.Shortcuts.sentence(.codeCompletion(names: ["VS Code", "Xcode"]))
        == "⌃Space is code completion in VS Code and Xcode — Glint takes it from them.")
    #expect(Copy.Shortcuts.sentence(.codeCompletion(names: ["VS Code", "JetBrains IDEs", "Xcode"]))
        .hasPrefix("⌃Space is code completion in VS Code, JetBrains IDEs and Xcode"))
    #expect(Copy.Shortcuts.sentence(.controlSpaceSlip) == "Missing ⌃ types a space over your selection — ⌘Z undoes it.")
}

/// The ways-in sentences lead with the shortcut, the way in now.
@Test func theWaysInLeadWithTheShortcut() {
    #expect(Copy.Shortcuts.sentence(.noWayIn)
        == "Glint needs a way to open — record a shortcut, keep a double tap or show the spark.")
    #expect(Copy.Shortcuts.sentence(.sparkIsTheOnlyWayIn)
        == "With no shortcut and no double tap, the spark is the only way to open Glint.")
}

/// With a chord no press of which has reached Glint, "no shortcut" would be
/// false: the sentences say to press it once (decision 280).
@Test func theWaysInSayToPressAnUnprovenShortcut() {
    #expect(Copy.Shortcuts.sentence(.unprovenChordNoWayIn)
        == "Glint hasn't received your shortcut yet — press it once, and until then keep a double tap or the spark.")
    #expect(Copy.Shortcuts.sentence(.unprovenChordSparkIsTheOnlyWayIn)
        == "Glint hasn't received your shortcut yet, so with no double tap the spark is the only sure way to open it.")
}

/// Before ⌃Space has reached Glint, a cleared shortcut's line names the tap
/// and ⌃Space to try (decision 280).
@Test func theWayInBackNamesTheTapAndTheChordToTry() {
    let controlSpace = ChordLabel(modifiers: ["⌃"], key: "Space")
    #expect(Copy.Shortcuts.wayInBack(.doubleTapTryingChord(.control, controlSpace))
        == "Double-tap ⌃ to open Glint, or try ⌃Space.")
    #expect(Copy.Shortcuts.wayInBack(.chord(controlSpace)) == "Press ⌃Space to open Glint.")
}

/// Provider names as plain text only (PLAN §11).
@Test func shortcutSentencesNameProvidersAsPlainText() {
    for notice in everyNotice {
        let sentence = Copy.Shortcuts.sentence(notice)
        #expect(!sentence.contains("Anthropic"), "\(sentence)")
        #expect(!sentence.contains("OpenAI"), "\(sentence)")
    }
}
