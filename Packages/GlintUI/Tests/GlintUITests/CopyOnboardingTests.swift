//  CopyOnboardingTests.swift — the words of Welcome, Permissions, Try it and
//  Done (M6a lane O; DESIGN §9.1, §9.5), and the rules that pick them.
//
//  The privacy line is THREAT-MODEL Z2→Z4's disclosure, so it is pinned word
//  for word; Welcome keeps to its word budget; no string shouts; providers are named in plain text, never by a
//  company's mark.

import GlintCore
import Testing
@testable import GlintUI

private typealias C = Copy.Onboarding

/// Every fixed string and every form of every function.
private var everyString: [String] {
    let fixed = [
        C.welcomeTitle, C.welcomeLine, C.welcomePointsLabel, C.privacy, C.moveToApplications,
        C.permissionsIntro, C.permissionsSummoned, C.permissionsLost, C.permissionsGuards, C.allowAccessibility,
        C.openSystemSettings, C.accessibilityOn, C.accessibilityOff, C.staleHint, C.restartGlint, C.screenshots,
        C.setUpScreenshots, C.openPracticeEmail, C.checklistLabel, C.sparkPaused, C.turnSparkOn,
        C.disclosureSimulated, C.tryItComplete, C.needsAccessibilityTitle, C.needsAccessibilitySentence,
        C.needsAccessibilityAction, C.needsEngineTitle, C.needsEngineSentence, C.needsEngineAction, C.doneTitle,
        C.doneTitleMissing,
        C.menuBarHome, C.openAtLogin, C.openAtLoginMoveFirst, C.dotStays, C.done, C.summaryLabel, C.summaryNoAI,
    ]
    let invocations: [OnboardingInvocation] = [.chord("⌃Space"), .doubleTap(.control), .doubleTap(.shift),
                                               .chord("⌥⌘G"), .none]
    var formed: [String] = []
    for engine in EngineID.allCases {
        formed.append(C.disclosure(engine))
        formed += [C.aiReady, C.aiChecking, C.aiNotInstalled, C.aiNotSignedIn, C.aiCouldNotCheck]
            .map { C.summaryAI(engine, $0) }
    }
    formed += C.welcomePoints.flatMap { [$0.title, $0.detail] }
    formed += TryItProgress.Item.allCases.map(C.item)
    formed += [TryItProgress.ItemState.done, .current, .upcoming].map(C.itemState)
    formed += invocations.map(C.itemWhilePaused) + invocations.map(C.summaryShortcut) + invocations.map(C.tryItIntro)
    formed += [C.summaryAccessibility(on: true), C.summaryAccessibility(on: false), C.summarySkills(["Mine"]),
               C.summarySkills(["Mine", "Team"]),
               C.summarySkills([])]
    return fixed + formed
}

@Test func welcomesPrivacyLineIsVerbatim() {
    // "Saves nothing to disk", not "keeps nothing": recent answers are kept
    // in memory until quit or a day of disuse (lead's decision, from lane
    // O's review finding 7). "Pin or save it": a pinned conversation and a
    // saved memory are the two things that do write (PLAN §3.10). It may never
    // read as if nothing leaves the Mac.
    #expect(C.privacy == "What you send goes to the AI you choose. "
        + "Glint saves nothing to disk unless you pin or save it.")
    #expect(C.welcomeTitle == "Welcome to Glint")
}

/// Five seconds to get what Glint does (owner, 2026-11-05: "it's too much
/// text"): the whole screen stays near the 45 words it was asked to, the
/// provider's name stays off it (PLAN §11), and each of the three points has
/// a symbol, a title and a few words.
@Test func welcomeKeepsToItsWordBudget() {
    let words = C.welcomeWords
    #expect(words.count >= 30, "only \(words.count) words read")
    #expect(words.count <= 47, "the Welcome screen has grown to \(words.count) words")
    let screen = words.joined(separator: " ").lowercased()
    for name in ["claude", "anthropic", "codex", "chatgpt", "openai"] {
        #expect(!screen.contains(name), "Welcome names \(name)")
    }
    #expect(C.welcomePoints.count == 3)
    for point in C.welcomePoints {
        #expect(!point.symbol.isEmpty && !point.title.isEmpty && !point.detail.isEmpty)
        #expect(point.title.split(separator: " ").count <= 2, "\(point.title)")
        #expect(point.detail.split(separator: " ").count <= 5, "\(point.detail)")
    }
}

/// Welcome promises only what Glint does. Glint always refuses terminals and
/// password managers (`SecureInput`, Settings › Apps), and step 03 says so of the
/// password managers, so no word here reaches every app. On read-only text, an
/// email you received, ⏎ is Copy (PLAN §3.3, `Destination.default(for:)`), so
/// ⏎'s line names both things it does and never says the answer lands.
@Test func welcomePromisesOnlyWhatGlintDoes() throws {
    let screen = C.welcomeWords.joined(separator: " ").lowercased()
    for claim in ["every app", "any app", "all apps", "any text", "anywhere", "everywhere", "in place", "lands"] {
        #expect(!screen.contains(claim), "Welcome says `\(claim)`")
    }
    let press = try #require(C.welcomePoints.last)
    #expect(press.title == "Press ⏎")
    #expect(press.detail.lowercased().contains("replace"), "\(press.detail)")
    #expect(press.detail.lowercased().contains("copy"), "\(press.detail)")
}

@Test func onboardingCopyNeverShouts() {
    let strings = everyString
    #expect(strings.count >= 75, "only \(strings.count) strings read")
    for string in strings {
        #expect(!string.contains("!"), "\(string)")
        #expect(!string.isEmpty)
        // Sentence case: uppercase is the view's rendering (D4).
        #expect(string != string.uppercased() || string.allSatisfy { !$0.isLetter }, "\(string)")
    }
}

/// Providers in plain text, by the names DESIGN §9.1 uses — never a
/// company's mark or a trademark sign.
@Test func onboardingNamesProvidersInPlainText() {
    for string in everyString {
        for mark in ["Anthropic", "OpenAI", "®", "™"] {
            #expect(!string.contains(mark), "\(string)")
        }
    }
    #expect(C.disclosure(.claude) == "This sends the sample to Claude and uses a little of your plan.")
    #expect(C.disclosure(.chatgpt) == "This sends the sample to ChatGPT and uses a little of your plan.")
}

@Test func onboardingStepsSayWhatTheBriefSays() {
    #expect(C.allowAccessibility == "Allow Accessibility…")
    #expect(C.staleHint == "Already on in System Settings? Switch Glint off and on again, or restart Glint.")
    #expect(C.restartGlint == "Restart Glint")
    #expect(C.setUpScreenshots == "Set up screenshots…")
    #expect(C.accessibilityOn == "Accessibility is on.")
    #expect(C.moveToApplications == "Move Glint to Applications, then open it from there.")
    #expect(TryItProgress.Item.allCases.map(C.item)
        == ["Select the second paragraph", "Pick a rewrite", "The answer arrives", "Press ⏎ to replace it"])
    #expect(C.disclosureSimulated == "Answers are recorded in simulated mode, so this costs nothing.")
    #expect(C.tryItComplete == "That's it. ⌘Z undoes a rewrite in any app.")
    #expect(C.menuBarHome == "Glint lives in the menu bar.")
    #expect(C.openAtLoginMoveFirst == "Move Glint to Applications to open it at login.")
    #expect(C.dotStays == "The dot in the menu bar stays until it's fixed.")
}

// MARK: - The rules behind the words

/// Welcome asks to move a disk-image or translocated copy; Done offers the
/// login item from `/Applications` only (LD4, D17).
@Test func whereGlintRunsDecidesTheMoveAndTheLoginBox() {
    #expect(OnboardingState.asksToMove(.diskImage))
    #expect(OnboardingState.asksToMove(.translocated))
    #expect(!OnboardingState.asksToMove(.applications))
    #expect(!OnboardingState.asksToMove(.elsewhere))
    #expect(OnboardingState.offersOpenAtLogin(.applications))
    for location in [InstallLocation.diskImage, .translocated, .elsewhere] {
        #expect(!OnboardingState.offersOpenAtLogin(location))
    }
}

/// The chord when one is set — ⌃Space by default, the way in since
/// decision 251 — else the double tap, else neither.
@MainActor
@Test func theInvocationPrefersTheChord() {
    #expect(OnboardingInvocation.from(doubleTap: .option, chord: "⌥⌘G") == .chord("⌥⌘G"))
    #expect(OnboardingInvocation.from(doubleTap: nil, chord: "⌃Space") == .chord("⌃Space"))
    #expect(OnboardingInvocation.from(doubleTap: .shift, chord: nil) == .doubleTap(.shift))
    #expect(OnboardingInvocation.from(doubleTap: .shift, chord: "") == .doubleTap(.shift))
    #expect(OnboardingInvocation.from(doubleTap: nil, chord: "") == OnboardingInvocation.none)
    #expect(OnboardingInvocation.from(doubleTap: nil, chord: nil) == OnboardingInvocation.none)
    #expect(OnboardingState().invocation == .chord("⌃Space"), "a new state names the default way in")
}

/// Try it says what to press: ⌃Space by default, or the user's way in
/// (decision 256).
@Test func tryItNamesTheWayIn() {
    #expect(C.tryItIntro(.chord("⌃Space")) == "Open the practice email, select its second paragraph and press "
        + "⌃Space. Glint works there as it does in any app.")
    #expect(C.tryItIntro(.doubleTap(.shift)) == "Open the practice email, select its second paragraph and tap ⇧ "
        + "twice. Glint works there as it does in any app.")
    #expect(C.tryItIntro(.none) == "Open the practice email and select its second paragraph. Glint works there as "
        + "it does in any app.")
    #expect(C.summaryShortcut(.chord("⌃Space")) == "Shortcut · ⌃Space")
}

@Test func doneSummarisesWhatWasSetUp() {
    let ready = DoneSummary.make(engine: .claude, engineRegistered: true,
                                 engineStatus: .ready(Account(email: nil, plan: nil)), trusted: true,
                                 invocation: .doubleTap(.control), skills: ["Plain"], dotShows: false)
    #expect(ready.rows.map(\.text) == ["AI · Claude · ready", "Accessibility · on", "Shortcut · double-tap ⌃",
                                       "Skills · Plain"])
    #expect(ready.rows.map(\.state) == [.detected, .detected, .detected, .detected])
    #expect(!ready.dotStays)

    let missing = DoneSummary.make(engine: .chatgpt, engineRegistered: true, engineStatus: .notSignedIn,
                                   trusted: false, invocation: .chord("⌥⌘G"), skills: [], dotShows: true)
    #expect(missing.rows.map(\.text) == ["AI · ChatGPT · not signed in", "Accessibility · off", "Shortcut · ⌥⌘G",
                                         "Skills · none"])
    #expect(missing.rows.map(\.state) == [.missing, .missing, .detected, .missing])
    #expect(missing.dotStays)

    let unknown = DoneSummary.make(engine: .claude, engineRegistered: true, engineStatus: nil, trusted: true,
                                   invocation: .none, skills: [], dotShows: false)
    #expect(unknown.rows[0] == DoneSummary.Row(state: .checking, text: "AI · Claude · checking"))
    #expect(unknown.rows[2] == DoneSummary.Row(state: .missing, text: "Shortcut · none"))
    let failed = DoneSummary.make(engine: .claude, engineRegistered: true, engineStatus: .error("no shell"),
                                  trusted: true, invocation: .none, skills: [], dotShows: true)
    #expect(failed.rows[0].text == "AI · Claude · couldn't check")
    let none = DoneSummary.make(engine: .claude, engineRegistered: false, engineStatus: nil, trusted: true,
                                invocation: .none, skills: [], dotShows: true)
    #expect(none.rows[0] == DoneSummary.Row(state: .missing, text: "AI · none"))
}

/// Done completes onboarding: the record reads completed for this version,
/// opened, with the last step kept — so the menu stops offering
/// `Finish setting up…`. An older version's completion is raised.
@Test func doneCompletesTheRecord() {
    let fresh = OnboardingState.completed(OnboardingRecord())
    #expect(fresh.isCompleted)
    #expect(fresh.opened)
    #expect(fresh.completedVersion == OnboardingRecord.currentVersion)

    let walked = OnboardingState.completed(OnboardingRecord(opened: true, completedVersion: 0, lastStepID: "tryIt"))
    #expect(walked == OnboardingRecord(opened: true, completedVersion: OnboardingRecord.currentVersion,
                                       lastStepID: "tryIt"))
}
