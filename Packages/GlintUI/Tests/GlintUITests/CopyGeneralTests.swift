//  CopyGeneralTests.swift — Settings › General's and step 4's words (D9,
//  D10, D16; DESIGN §9.1, §9.5).

import GlintCore
import Testing
@testable import GlintUI

private let controlSpace = ChordLabel(modifiers: ["⌃"], key: "Space")

/// Every fixed string, and each varying one at every value it takes.
private var everyString: [String] {
    var strings = [
        Copy.General.startupSection, Copy.General.shortcutSection, Copy.General.sparkSection,
        Copy.General.screenshotsSection, Copy.General.openAtLogin, Copy.General.doubleTap,
        Copy.General.doubleTapPicker, Copy.General.keyboardShortcut, Copy.General.keyboardShortcutDetail,
        Copy.General.recordShortcut, Copy.General.typeShortcut, Copy.General.recorderHint, Copy.General.notReceived,
        Copy.General.stillNotReceived, Copy.General.tryAgain, Copy.General.permissions, Copy.General.showSpark,
        Copy.General.showSparkDetail, Copy.General.whereItShows, Copy.General.delay, Copy.General.stay,
        Copy.General.resetTiming, Copy.General.screenshotShortcut, Copy.General.screenshotShortcutDetail,
        Copy.General.screenshotRecorder, Copy.General.practiceDone, Copy.General.replay, Copy.General.tapOnce,
        Copy.General.tapAgain, Copy.General.useADoubleTapInstead, Copy.General.stepIntroNoKey,
        Copy.General.shortcutExplanation, Copy.General.openKeyboardSettings, Copy.General.practiceDoneChord,
        Copy.General.holdModifier, Copy.General.pressKey,
        Copy.General.controlSpaceAsk, Copy.General.controlSpaceAskPath, Copy.General.keepMacOSShortcut,
        Copy.General.controlSpaceFreed, Copy.General.stepIntroSpark,
        Copy.General.standInDetail(.control, chord: controlSpace),
        Copy.General.meanwhile(.spark), Copy.General.meanwhile(.menuBar),
    ]
    for chord in [controlSpace, ChordLabel(modifiers: ["⌥", "⌘"], key: "G")] {
        strings += [Copy.General.stepIntro(chord), Copy.General.practice(chord), Copy.General.demoLabel(chord)]
    }
    strings += SparkPlacement.allCases.map(Copy.General.placement)
    strings += ([nil] + DoubleTapModifier.allCases.map(Optional.some)).flatMap { tap in
        [Copy.General.doubleTapDetail(tap), Copy.General.doubleTapChoice(tap)]
    }
    for tap in DoubleTapModifier.allCases {
        strings += [Copy.General.keyName(tap), Copy.General.stepIntro(tap), Copy.General.stepWhy(tap),
                    Copy.General.practice(tap), Copy.General.demoLabel(tap),
                    Copy.General.stepIntroAfterAccessibility(tap), Copy.General.meanwhile(.doubleTap(tap)),
                    Copy.General.meanwhile(.doubleTapAfterAccessibility(tap))]
    }
    return strings
}

@Test func theGeneralStringsAreVerbatim() {
    #expect(Copy.General.openAtLogin == "Open Glint when you log in")
    #expect(Copy.General.showSpark == "Show the spark when you select text")
    #expect(Copy.General.whereItShows == "Where it shows")
    #expect(SparkPlacement.allCases.map(Copy.General.placement) == ["Read and edit", "Edit only"])
    #expect(Copy.General.delay == "Delay before it appears")
    #expect(Copy.General.stay == "How long it stays")
    #expect(Copy.General.resetTiming == "Reset timing")
    #expect(Copy.General.useADoubleTapInstead == "Use a double tap instead…")
    #expect(Copy.General.keyboardShortcutDetail == "Opens Glint from any app, with or without a selection.")
    #expect(Copy.General.openKeyboardSettings == "Open Keyboard Settings")
    #expect(Copy.General.recordShortcut == "Record shortcut")
    #expect(Copy.General.doubleTapChoice(.control) == "Double-tap Control")
    #expect(Copy.General.doubleTapChoice(nil) == "Off")
}

/// The step says the key the double tap is on — ⇧ by default — where M1's
/// said ⌥ (`OnboardingView.swift:359–361`'s drift).
@Test func theStepNamesTheChosenKey() {
    #expect(Copy.General.stepIntro(.control) == "Select text anywhere, tap ⌃ twice, and the prompt opens next to it.")
    #expect(Copy.General.practice(.control) == "Try it here: tap ⌃ twice")
    #expect(Copy.General.stepWhy(.control).contains("Holding ⌃ works as it always did"))
    #expect(Copy.General.stepIntro(.shift).contains("tap ⇧ twice"))
    for tap in DoubleTapModifier.allCases where tap != .option {
        #expect(!Copy.General.stepWhy(tap).contains("⌥"), "\(tap)")
        #expect(!Copy.General.stepIntro(tap).contains("⌥"), "\(tap)")
    }
}

/// The step teaches the shortcut in force — ⌃Space by default — with or
/// without a selection, and its practice and demo name it (decision 256).
@Test func theStepTeachesTheChordInForce() {
    #expect(Copy.General.stepIntro(controlSpace)
        == "Select text anywhere, press ⌃Space, and the prompt opens next to it. "
        + "With nothing selected, ⌃Space opens it too.")
    #expect(Copy.General.practice(controlSpace) == "Try it here: press ⌃Space")
    #expect(Copy.General.practiceDoneChord == "That's the shortcut — it works the same in every app.")
    #expect(Copy.General.demoLabel(controlSpace) == "Control and Space pressed together")
    #expect(Copy.General.demoLabel(ChordLabel(modifiers: ["⌥", "⌘"], key: "G")) == "Option, Command and G pressed together")
    #expect(Copy.General.stepIntro(ChordLabel(modifiers: ["⌥", "⌘"], key: "G")).contains("press ⌥⌘G,"))
    // Nothing on the step names the double tap as the way in while a chord is
    // set: its sentences are the tap's own, shown only with no chord.
    for text in [Copy.General.stepIntro(controlSpace), Copy.General.practice(controlSpace),
                 Copy.General.practiceDoneChord, Copy.General.keyboardShortcutDetail]
    {
        #expect(!text.contains("twice") && !text.contains("double"), "\(text)")
    }
}

/// The readouts: whole milliseconds for the delay, seconds to one decimal for
/// the stay, so `2.5 S` and `3.0 S` line up (uppercase is the view's).
@Test func theReadoutsShowTheirUnits() {
    #expect(Copy.General.milliseconds(300) == "300 ms")
    #expect(Copy.General.milliseconds(1_000) == "1000 ms")
    #expect(Copy.General.seconds(fromMilliseconds: 3_000) == "3.0 s")
    #expect(Copy.General.seconds(fromMilliseconds: 2_500) == "2.5 s")
    #expect(Copy.General.seconds(fromMilliseconds: 10_000) == "10.0 s")
}

@Test func noExclamationMarksInGeneral() {
    for text in everyString {
        #expect(!text.contains("!"), "\(text)")
    }
}

/// Sentence case: uppercase is the view's rendering (D4), never the copy.
@Test func generalIsSentenceCase() {
    // Names keep their capitals: the keys, Glint, and Accessibility — and
    // macOS's own labels on the way to its ⌃Space (decision 280).
    let names: Set<String> = ["Accessibility", "Glint", "Control", "Option", "Command", "Shift", "Delete", "Esc", "F5",
                              "Space", "Keyboard", "Settings", "G", "System", "Shortcuts", "Input", "Sources",
                              "Select"]
    for text in everyString {
        let words = text.split(separator: " ").map(String.init)
        for (index, word) in words.enumerated() where index > 0 && word.first?.isUppercase == true {
            let bare = word.trimmingCharacters(in: .punctuationCharacters)
            let startsASentence = words[index - 1].hasSuffix(".")
            #expect(startsASentence || names.contains(bare), "\(text): \(word)")
        }
    }
}

/// The offer to free ⌃Space is the owner's words, verbatim, with the path in
/// words, the no and the follow-up (decision 280) — and what works meanwhile
/// never presents the tap as working before the grant.
@Test func theAskIsTheOwnersWords() {
    #expect(Copy.General.controlSpaceAsk == "macOS uses ⌃Space to switch keyboard languages. Give it to Glint?")
    #expect(Copy.General.controlSpaceAskPath
        == "Keyboard Shortcuts… › Input Sources › untick “Select the previous input source”.")
    #expect(Copy.General.keepMacOSShortcut == "Keep macOS's shortcut")
    #expect(Copy.General.controlSpaceFreed == "macOS has let go of ⌃Space — press it to try it.")
    #expect(Copy.General.standInDetail(.control, chord: ChordLabel(modifiers: ["⌃"], key: "Space"))
        == "Tap ⌃ twice to open Glint — on until ⌃Space has opened it once.")
    #expect(Copy.General.meanwhile(.doubleTapAfterAccessibility(.control))
        == "Until then, open Glint from the menu bar — double-tapping ⌃ works once Glint has Accessibility.")
    #expect(Copy.General.meanwhile(.menuBar) == "Until then, open Glint from the menu bar.")
    #expect(Copy.General.stepIntroAfterAccessibility(.control)
        == "For now, open Glint from the menu bar. Once Glint has Accessibility, select text anywhere and tap ⌃ twice.")
}
