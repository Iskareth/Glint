//  TryItProgressTests.swift — Try it's checklist and readiness (M6a lane O,
//  D30, D44).
//
//  The checklist hears every app's Coordinator events and keeps the practice
//  helper's; a close before the apply starts the attempt again; the shortcut's
//  path (no spark) and the paste notice both complete it; and a paused spark
//  still shows the steps.

import GlintCore
import Testing
@testable import GlintUI

private let practice = GlintBundleID.practice
private let mail = "com.apple.mail"

/// Feeds `events` and returns the list's ticks after each.
private func ticks(_ events: [TryItEvent], into progress: inout TryItProgress) -> [Int] {
    events.map { event in
        progress.handle(event)
        return progress.ticked
    }
}

// MARK: - Which app

/// Another app's spark, popover, turn, answer, apply and close tick nothing
/// and reset nothing — a close in Mail included, mid-attempt.
@Test func otherAppsAreIgnored() {
    var progress = TryItProgress()
    let others: [TryItEvent] = [
        .sparkShown(bundleID: mail), .popoverOpened(bundleID: mail), .turnStarted(bundleID: mail),
        .answerArrived(bundleID: mail), .applied(bundleID: mail, verified: true), .closed(bundleID: mail),
        .closed(bundleID: nil),
    ]
    #expect(ticks(others, into: &progress) == [0, 0, 0, 0, 0, 0, 0])

    progress.handle(.popoverOpened(bundleID: practice))
    progress.handle(.turnStarted(bundleID: practice))
    #expect(progress.ticked == 2)
    #expect(ticks([.closed(bundleID: mail), .closed(bundleID: nil), .applied(bundleID: mail, verified: true)],
                  into: &progress) == [2, 2, 2])
    #expect(progress.current == .answer)
}

/// The helper's attempt survives a popover closed in another app.
@Test func aCloseInAnotherAppDoesNotReset() {
    var progress = TryItProgress()
    progress.handle(.sparkShown(bundleID: practice))
    progress.handle(.turnStarted(bundleID: practice))
    progress.handle(.answerArrived(bundleID: practice))
    progress.handle(.closed(bundleID: "com.tinyspeck.slackmacgap"))
    #expect(progress.ticked == 3)
    #expect(progress.state(of: .answer) == .done)
    #expect(progress.state(of: .apply) == .current)
    progress.handle(.applied(bundleID: practice, verified: true))
    #expect(progress.isComplete)
}

// MARK: - The four items

@Test func fourItemsInOrder() {
    var progress = TryItProgress()
    #expect(progress.current == .select)
    #expect(TryItProgress.Item.allCases.map { progress.state(of: $0) } == [.current, .upcoming, .upcoming, .upcoming])
    #expect(progress.handle(.sparkShown(bundleID: practice)) == [.select])
    #expect(progress.handle(.popoverOpened(bundleID: practice)) == [], "the popover after a spark is no new item")
    #expect(progress.handle(.turnStarted(bundleID: practice)) == [.pick])
    #expect(TryItProgress.Item.allCases.map { progress.state(of: $0) } == [.done, .done, .current, .upcoming])
    #expect(progress.handle(.answerArrived(bundleID: practice)) == [.answer])
    #expect(!progress.isComplete)
    #expect(progress.handle(.applied(bundleID: practice, verified: true)) == [.apply])
    #expect(progress.isComplete)
    #expect(progress.current == nil)
    #expect(TryItProgress.Item.allCases.map { progress.state(of: $0) } == [.done, .done, .done, .done])
    #expect(TryItProgress.Item.allCases.map(\.id) == ["select", "pick", "answer", "apply"])
}

/// The shortcut opens the popover with no spark: item 1 takes the popover.
@Test func hotkeyPathCompletesWithoutSpark() {
    var progress = TryItProgress()
    let events: [TryItEvent] = [
        .popoverOpened(bundleID: practice), .turnStarted(bundleID: practice),
        .answerArrived(bundleID: practice), .applied(bundleID: practice, verified: true),
    ]
    #expect(ticks(events, into: &progress) == [1, 2, 3, 4])
    #expect(progress.isComplete)
}

/// Where nothing can be read back, the paste ends in a notice — it landed
/// all the same, and it completes the list.
@Test func pasteNoticeCounts() {
    var progress = TryItProgress()
    progress.handle(.sparkShown(bundleID: practice))
    progress.handle(.turnStarted(bundleID: practice))
    progress.handle(.answerArrived(bundleID: practice))
    #expect(progress.handle(.applied(bundleID: practice, verified: false)) == [.apply])
    #expect(progress.isComplete)
}

/// An event ticks its item and every one before it: a recalled answer can
/// be applied with no new turn.
@Test func aLaterEventTicksTheItemsBeforeIt() {
    var progress = TryItProgress()
    #expect(progress.handle(.applied(bundleID: practice, verified: true)) == [.select, .pick, .answer, .apply])
    #expect(progress.isComplete)
}

// MARK: - A close

/// A close before the apply starts the attempt again at item 1 — the popover
/// that ticked the items is gone — and is never progress.
@Test func closeResetsTheCurrentItem() {
    var progress = TryItProgress()
    progress.handle(.sparkShown(bundleID: practice))
    progress.handle(.turnStarted(bundleID: practice))
    #expect(progress.current == .answer)
    progress.handle(.closed(bundleID: practice))
    #expect(progress.ticked == 0)
    #expect(progress.current == .select)
    #expect(TryItProgress.Item.allCases.map { progress.state(of: $0) } == [.current, .upcoming, .upcoming, .upcoming])
    // A close on a fresh list ticks nothing either.
    progress.handle(.closed(bundleID: practice))
    #expect(progress.ticked == 0)
}

/// It completes once: the close that follows every apply, and anything after,
/// changes nothing; a new appearance of the step keeps a finished list.
@Test func itCompletesOnce() {
    var progress = TryItProgress()
    progress.handle(.applied(bundleID: practice, verified: true))
    #expect(progress.handle(.closed(bundleID: practice)) == [])
    #expect(progress.handle(.sparkShown(bundleID: practice)) == [])
    #expect(progress.isComplete)
    progress.restart()
    #expect(progress.isComplete)

    var partial = TryItProgress()
    partial.handle(.popoverOpened(bundleID: practice))
    partial.restart()
    #expect(partial.ticked == 0)
}

// MARK: - Readiness (D44)

@Test func pausedShowsTheStepsWithTheHotkey() {
    #expect(TryItReadiness.from(.off(.paused)) == .sparkPaused)
    #expect(TryItReadiness.from(.off(.paused)).showsSteps)
    #expect(Copy.Onboarding.itemWhilePaused(.doubleTap(.control)) == "Press ⌃ twice in the practice email")
    #expect(Copy.Onboarding.itemWhilePaused(.chord("⌥⌘G")) == "Press ⌥⌘G in the practice email")
}

@Test func eachVerdictHasItsReadiness() {
    #expect(TryItReadiness.from(.allowed) == .ready)
    #expect(TryItReadiness.from(.off(.untrusted)) == .needsAccessibility)
    #expect(TryItReadiness.from(.off(.noEngine)) == .needsEngine)
    #expect(TryItReadiness.from(.off(.engineNotInstalled)) == .needsEngine)
    #expect(TryItReadiness.from(.off(.notSignedIn)) == .needsEngine)
    #expect(!TryItReadiness.needsAccessibility.showsSteps)
    #expect(!TryItReadiness.needsEngine.showsSteps)
}

/// The gate puts the pause first; Try it puts it last — a paused spark with
/// the grant missing still asks for the grant, and a paused spark with a
/// failed check (which keeps the spark) shows the steps.
@Test func thePauseCountsOnlyWhenNothingElseIsMissing() {
    let account = Account(email: nil, plan: nil)
    #expect(TryItReadiness.assess(paused: true, trusted: false, engineRegistered: true,
                                  engineStatus: .ready(account)) == .needsAccessibility)
    #expect(TryItReadiness.assess(paused: true, trusted: true, engineRegistered: true,
                                  engineStatus: .notSignedIn) == .needsEngine)
    #expect(TryItReadiness.assess(paused: true, trusted: true, engineRegistered: true,
                                  engineStatus: .ready(account)) == .sparkPaused)
    #expect(TryItReadiness.assess(paused: false, trusted: true, engineRegistered: true,
                                  engineStatus: .error("the shell did not answer")) == .ready)
    #expect(TryItReadiness.assess(paused: false, trusted: true, engineRegistered: true, engineStatus: nil) == .ready)
    #expect(TryItReadiness.assess(paused: false, trusted: true, engineRegistered: false, engineStatus: nil)
        == .needsEngine)
}
