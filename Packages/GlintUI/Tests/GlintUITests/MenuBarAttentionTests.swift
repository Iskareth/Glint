//  MenuBarAttentionTests.swift — why the menu bar wears its dot, in which
//  order, and the headline that says so (D21, D41, D43).
//
//  The §9.4 sentences are checked twice: against `Copy+Companion`, and
//  against DESIGN.md itself, read through this file's path — so a sentence
//  edited in one place and not the other goes red.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private let ready = EngineStatus.ready(Account(email: nil, plan: nil))

private func facts(trusted: Bool = true, engine: EngineID = .claude, registered: Bool = true,
                   status: EngineStatus? = ready, chord: ChordHealth = .none, paused: Bool = false,
                   completed: Bool = true, cleared: KeyboardWayIn? = nil) -> MenuBarAttention.Facts
{
    MenuBarAttention.Facts(trusted: trusted, engine: engine, engineRegistered: registered, engineStatus: status,
                           chord: chord, sparkPaused: paused, onboardingCompleted: completed,
                           clearedShortcutWayIn: cleared)
}

private let controlSpace = KeyboardWayIn.chord(ChordLabel(modifiers: ["⌃"], key: "Space"))

// MARK: - The reasons, in order

@Test func everyReasonInItsOrder() {
    let all = facts(trusted: false, status: .notInstalled, chord: .notHeld, cleared: controlSpace)
    #expect(MenuBarAttention.reasons(all)
        == [.accessibility, .engineNotInstalled(.claude), .shortcutNotReceived, .shortcutCleared(controlSpace)])
    #expect(MenuBarAttention.reasons(facts(trusted: false, status: .notSignedIn))
        == [.accessibility, .notSignedIn(.claude)])
    #expect(MenuBarAttention.reasons(facts(trusted: false, status: .error("x")))
        == [.accessibility, .engineError(.claude)])
    #expect(MenuBarAttention.reasons(facts(trusted: false, registered: false, status: nil, chord: .notHeld))
        == [.accessibility, .noEngine, .shortcutNotReceived])
    // The headline is the first.
    #expect(MenuBarAttention.headline(all)?.sentence == Copy.Companion.accessibilitySentence)
}

@Test func theEngineReasonNamesTheSelectedEngine() {
    #expect(MenuBarAttention.reasons(facts(engine: .chatgpt, status: .notInstalled)) == [.engineNotInstalled(.chatgpt)])
    #expect(MenuBarAttention.reasons(facts(engine: .chatgpt, status: .notSignedIn)) == [.notSignedIn(.chatgpt)])
}

@Test func nothingNeedsAttentionWhenAllIsWell() {
    #expect(MenuBarAttention.reasons(facts()).isEmpty)
    #expect(MenuBarAttention.reasons(facts(status: nil)).isEmpty, "a status not known yet is not a reason")
    #expect(MenuBarAttention.headline(facts()) == nil)
}

/// A near-miss *risk* is the binding's property, said where it is chosen; a
/// chord Carbon holds reaches nothing else, so it is no reason for the dot.
@Test func aNearMissRiskIsNotAReason() {
    #expect(MenuBarAttention.reasons(facts(chord: .held)).isEmpty)
    #expect(MenuBarAttention.reasons(facts(chord: .none)).isEmpty)
}

// MARK: - The dot

@Test func theDotIffThereIsAReason() {
    #expect(MenuBarAttention.iconState(facts()) == .normal)
    for attention in [facts(trusted: false), facts(status: .notInstalled), facts(status: .notSignedIn),
                      facts(registered: false, status: nil), facts(chord: .notHeld), facts(cleared: .doubleTap(.option))]
    {
        #expect(MenuBarAttention.iconState(attention) == .needsAttention, "\(attention)")
    }
}

@Test func anErrorStatusShowsTheDot() {
    #expect(MenuBarAttention.reasons(facts(status: .error("claude auth status did not answer.")))
        == [.engineError(.claude)])
    #expect(MenuBarAttention.iconState(facts(status: .error("x"))) == .needsAttention)
}

@Test func pausedOnlyWithoutAReason() {
    #expect(MenuBarAttention.iconState(facts(paused: true)) == .paused)
    #expect(MenuBarAttention.iconState(facts(trusted: false, paused: true)) == .needsAttention)
}

// MARK: - The headline

/// The headline names the way in now (decision 255): ⌃Space put back, or
/// the double tap when ⌃Space itself was cleared.
@Test func aClearedShortcutShowsTheDotAndNamesTheWayIn() throws {
    let after = facts(cleared: controlSpace)
    #expect(MenuBarAttention.reasons(after) == [.shortcutCleared(controlSpace)])
    #expect(MenuBarAttention.iconState(after) == .needsAttention)
    let headline = try #require(MenuBarAttention.headline(after))
    #expect(headline.sentence == "Glint cleared your keyboard shortcut. Press ⌃Space to open Glint.")
    #expect(headline.action == "Choose a shortcut…")
    #expect(headline.route == .settings(.general))
    #expect(MenuBarAttention.headline(facts(completed: false, cleared: controlSpace))?.route == .onboarding(.hotkey))
    // The double tap in force, whichever it is.
    #expect(MenuBarAttention.headline(facts(cleared: .doubleTap(.shift)))?.sentence
        == "Glint cleared your keyboard shortcut. Double-tap ⇧ to open Glint.")
    #expect(MenuBarAttention.headline(facts(cleared: .doubleTap(.option)))?.sentence.contains("Double-tap ⌥") == true)
}

@Test func eachHeadlineHasItsActionAndRoute() {
    let cases: [(MenuBarAttention.Facts, String, String, CompanionRoute)] = [
        (facts(trusted: false), "Glint needs Accessibility access to read your selection.", "Allow Accessibility…",
         .onboarding(.permissions)),
        (facts(status: .notInstalled), "The Claude Code CLI isn't installed.", "Show me how…", .settings(.ai)),
        (facts(engine: .chatgpt, status: .notInstalled), "The Codex CLI isn't installed.", "Show me how…",
         .settings(.ai)),
        (facts(status: .notSignedIn), "You're not signed in to Claude.", "Sign in to Claude…", .settings(.ai)),
        (facts(engine: .chatgpt, status: .notSignedIn), "You're not signed in to ChatGPT.", "Sign in to ChatGPT…",
         .settings(.ai)),
        (facts(status: .error("x")), "Glint couldn't check the Claude Code CLI.", "Open setup…", .settings(.ai)),
        (facts(engine: .chatgpt, status: .error("x")), "Glint couldn't check the Codex CLI.", "Open setup…",
         .settings(.ai)),
        (facts(registered: false, status: nil), "Glint needs a connected AI engine.", "Open setup…", .settings(.ai)),
        (facts(chord: .notHeld), "Glint isn't receiving its shortcut.", "Fix…", .settings(.general)),
    ]
    for (given, sentence, action, route) in cases {
        let headline = MenuBarAttention.headline(given)
        #expect(headline?.sentence == sentence)
        #expect(headline?.action == action, "\(sentence)")
        #expect(headline?.route == route, "\(sentence)")
    }
    // Before onboarding is completed, setup is Choose your AI, the shortcut is
    // step 4 — and Accessibility is Permissions either way.
    #expect(MenuBarAttention.headline(facts(status: .notSignedIn, completed: false))?.route == .onboarding(.chooseAI))
    #expect(MenuBarAttention.headline(facts(chord: .notHeld, completed: false))?.route == .onboarding(.hotkey))
    #expect(MenuBarAttention.headline(facts(trusted: false, completed: false))?.route == .onboarding(.permissions))
}

// MARK: - DESIGN §9.4, the second oracle

private let repositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()

/// DESIGN.md §9.4's text, from its heading to §9.5's.
private func designSection94() throws -> String {
    let design = try String(contentsOf: repositoryRoot.appendingPathComponent("docs/DESIGN.md"), encoding: .utf8)
    let start = try #require(design.range(of: "### 9.4 Error and notice pattern"))
    let end = try #require(design.range(of: "### 9.5", range: start.upperBound ..< design.endIndex))
    return String(design[start.upperBound ..< end.lowerBound])
}

@Test func theSentencesAreDesignsVerbatim() throws {
    let section = try designSection94()
    for sentence in [Copy.Companion.accessibilitySentence, Copy.Companion.noEngineSentence,
                     Copy.Companion.notInstalledSentence(.claude), Copy.Companion.notInstalledSentence(.chatgpt),
                     Copy.Companion.notSignedInSentence(.claude)]
    {
        #expect(section.contains("`\(sentence)`"), "DESIGN §9.4 has no `\(sentence)`")
    }
    // §9.4 elides the ChatGPT sign-in sentence as `…to ChatGPT.` after
    // Claude's; it is Claude's with the engine changed.
    #expect(section.contains("`…to ChatGPT.`"))
    let claude = Copy.Companion.notSignedInSentence(.claude)
    #expect(Copy.Companion.notSignedInSentence(.chatgpt)
        == claude.replacingOccurrences(of: "to Claude.", with: "to ChatGPT."))
}

@Test func theHeadlineActionsAreCopysMenuStrings() {
    #expect(Copy.Companion.allowAccessibility == "Allow Accessibility…")
    #expect(Copy.Companion.showMeHow == "Show me how…")
    #expect(Copy.Companion.signIn(.claude) == "Sign in to Claude…")
    #expect(Copy.Companion.signIn(.chatgpt) == "Sign in to ChatGPT…")
    #expect(Copy.Companion.openSetup == "Open setup…")
    #expect(Copy.Companion.fix == "Fix…")
    #expect(Copy.Companion.chooseAShortcut == "Choose a shortcut…")
    // A menu item that opens a window ends in an ellipsis (D43).
    for action in [Copy.Companion.allowAccessibility, Copy.Companion.showMeHow, Copy.Companion.signIn(.claude),
                   Copy.Companion.openSetup, Copy.Companion.fix, Copy.Companion.chooseAShortcut]
    {
        #expect(action.hasSuffix("…"), "\(action)")
    }
}
