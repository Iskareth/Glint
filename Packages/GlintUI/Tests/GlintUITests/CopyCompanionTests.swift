//  CopyCompanionTests.swift — the companion's titles and the menu headline's
//  strings, verbatim (D5, D21, D43; DESIGN §9.1, §9.4, §9.5).

import GlintCore
import Testing
@testable import GlintUI

/// Every string `Copy.Companion` holds.
private var everyString: [String] {
    var strings = SettingsPane.allCases.map(Copy.Companion.paneTitle)
        + OnboardingStep.allCases.map(Copy.Companion.stepTitle)
        + [Copy.Companion.openGlint, Copy.Companion.finishSettingUp, Copy.Companion.accessibilitySentence,
           Copy.Companion.noEngineSentence, Copy.Companion.shortcutNotReceivedSentence,
           Copy.Companion.allowAccessibility, Copy.Companion.showMeHow, Copy.Companion.openSetup, Copy.Companion.fix,
           Copy.Companion.chooseAShortcut, Copy.Companion.loginItemMoveToApplications,
           Copy.Companion.loginItemNeedsApproval, Copy.Companion.loginItemNotFound, Copy.Companion.openLoginItems]
    for engine in EngineID.allCases {
        strings += [Copy.Companion.notInstalledSentence(engine), Copy.Companion.notSignedInSentence(engine),
                    Copy.Companion.engineErrorSentence(engine), Copy.Companion.signIn(engine)]
    }
    strings += DoubleTapModifier.allCases.map { Copy.Companion.shortcutClearedSentence(.doubleTap($0)) }
    strings.append(Copy.Companion.shortcutClearedSentence(.chord(ChordLabel(modifiers: ["⌃"], key: "Space"))))
    strings.append(Copy.Companion.shortcutClearedSentence(.doubleTapTryingChord(.control,
                                                                                 ChordLabel(modifiers: ["⌃"], key: "Space"))))
    return strings
}

@Test func theTitlesAreVerbatim() {
    #expect(SettingsPane.allCases.map(Copy.Companion.paneTitle)
        == ["General", "Appearance", "AI", "Skills", "Memory", "Actions", "Connections", "Apps Glint stays out of",
            "Privacy", "About", "Advanced"])
    #expect(OnboardingStep.allCases.map(Copy.Companion.stepTitle)
        == ["Welcome", "Choose your AI", "Permissions", "Shortcut & spark", "Your skills", "Try it"])
    #expect(Copy.Companion.openGlint == "Open Glint")
    #expect(Copy.Companion.finishSettingUp == "Finish setting up…")
}

@Test func theSentencesAreVerbatim() {
    #expect(Copy.Companion.accessibilitySentence == "Glint needs Accessibility access to read your selection.")
    #expect(Copy.Companion.notInstalledSentence(.claude) == "The Claude Code CLI isn't installed.")
    #expect(Copy.Companion.notInstalledSentence(.chatgpt) == "The Codex CLI isn't installed.")
    #expect(Copy.Companion.notSignedInSentence(.claude) == "You're not signed in to Claude.")
    #expect(Copy.Companion.notSignedInSentence(.chatgpt) == "You're not signed in to ChatGPT.")
    #expect(Copy.Companion.noEngineSentence == "Glint needs a connected AI engine.")
    #expect(Copy.Companion.engineErrorSentence(.claude) == "Glint couldn't check the Claude Code CLI.")
    #expect(Copy.Companion.engineErrorSentence(.chatgpt) == "Glint couldn't check the Codex CLI.")
    #expect(Copy.Companion.shortcutNotReceivedSentence == "Glint isn't receiving its shortcut.")
    #expect(Copy.Companion.shortcutClearedSentence(.chord(ChordLabel(modifiers: ["⌃"], key: "Space")))
        == "Glint cleared your keyboard shortcut. Press ⌃Space to open Glint.")
    #expect(Copy.Companion.shortcutClearedSentence(.doubleTap(.control))
        == "Glint cleared your keyboard shortcut. Double-tap ⌃ to open Glint.")
    // Before a ⌃Space press has reached Glint the headline names the tap,
    // and ⌃Space only to try (decision 280).
    #expect(Copy.Companion.shortcutClearedSentence(.doubleTapTryingChord(.control, ChordLabel(modifiers: ["⌃"],
                                                                                          key: "Space")))
        == "Glint cleared your keyboard shortcut. Double-tap ⌃ to open Glint, or try ⌃Space.")
    #expect(Copy.Companion.loginItemMoveToApplications == "Move Glint to Applications to open it at login.")
}

/// The headline and the popover say the same thing about the same problem.
@Test func theHeadlineAgreesWithThePopover() {
    for engine in EngineID.allCases {
        let notInstalled = Copy.error(.engine(kind: .notInstalled, engine: engine, otherEngineReady: false,
                                              providerMessage: nil))
        #expect(notInstalled.sentence == Copy.Companion.notInstalledSentence(engine))
        let notSignedIn = Copy.error(.engine(kind: .notSignedIn, engine: engine, otherEngineReady: false,
                                             providerMessage: nil))
        #expect(notSignedIn.sentence == Copy.Companion.notSignedInSentence(engine))
    }
    #expect(Copy.error(.accessibilityPermissionMissing).sentence == Copy.Companion.accessibilitySentence)
    #expect(Copy.error(.noEngineConfigured).sentence == Copy.Companion.noEngineSentence)
}

@Test func noExclamationMarks() {
    for text in everyString {
        #expect(!text.contains("!"), "\(text)")
    }
}

/// Provider names appear as plain text only (PLAN §11): no provider is
/// Glint's own name, and no string pretends to be the provider's product.
@Test func providerNamesArePlainText() {
    for text in everyString {
        #expect(!text.contains("Anthropic"), "\(text)")
        #expect(!text.contains("OpenAI"), "\(text)")
        #expect(!text.hasPrefix("Claude "), "\(text)")
    }
}

/// Sentence case: uppercase is the view's rendering (D4), never the copy.
@Test func sentenceCaseOnly() {
    for text in everyString where text.count > 3 {
        #expect(text != text.uppercased(), "\(text)")
    }
}
