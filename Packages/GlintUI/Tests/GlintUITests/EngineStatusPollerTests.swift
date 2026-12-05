//  EngineStatusPollerTests.swift — the Choose-your-AI poll, run on a fake
//  clock: spaced from the end of each check, stopped by the step or window
//  leaving, and never cutting a started check short.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

/// Time that moves only when the poll sleeps or a check takes time.
///
/// Fake time costs nothing, so a poll that never stops would spin for ever
/// and hang the suite instead of failing it. Counting sleeps alone does not
/// catch every runaway: lose a check's end time and the poll checks back to
/// back, lose the wait and it asks again at once, and neither sleeps. So the
/// clock also counts the poll's **passes** — each time it asks whether the
/// step is showing, which it does before every check and every wait. Past
/// `runawayLimit` of either, the step reports itself gone (and a sleep throws,
/// as a cancelled `Task.sleep` does), the poll returns, and the runaway shows
/// up as a wrong count of checks, which a test can see.
@MainActor
private final class TestClock {
    static let runawayLimit = 50
    let base = ContinuousClock.now
    var elapsed: Duration = .zero
    private(set) var passes = 0
    private(set) var sleeps = 0
    var now: ContinuousClock.Instant { base.advanced(by: elapsed) }

    func advance(by duration: Duration) { elapsed += duration }

    /// One pass of the poll; `false` once it has run away.
    func pass() -> Bool {
        passes += 1
        return passes <= Self.runawayLimit
    }

    func sleep(for duration: Duration) throws {
        sleeps += 1
        guard sleeps <= Self.runawayLimit else { throw CancellationError() }
        elapsed += duration
    }
}

/// Holds a check open until the test lets it finish.
@MainActor
private final class Gate {
    private var waiter: CheckedContinuation<Void, Never>?
    private var isOpen = false

    func wait() async {
        guard !isOpen else { return }
        await withCheckedContinuation { waiter = $0 }
    }

    func open() {
        isOpen = true
        waiter?.resume()
        waiter = nil
    }
}

@MainActor
private func makePoller(_ clock: TestClock) -> EngineStatusPoller {
    EngineStatusPoller(
        now: { clock.now },
        sleep: { duration in
            // As `Task.sleep` does: a cancelled sleeper throws.
            try Task.checkCancellation()
            try await clock.sleep(for: duration)
        }
    )
}

/// `run` for an engine with a setup flow unless told otherwise, behind the
/// clock's runaway guard. Every test goes through here, so none can hang the
/// suite by spinning.
@MainActor
private func poll(
    _ poller: EngineStatusPoller,
    _ clock: TestClock,
    hasSetupFlow: Bool = true,
    status: @MainActor () -> EngineStatus?,
    stepShowing: @MainActor () -> Bool = { true },
    windowOnScreen: @MainActor () -> Bool = { true },
    cardExpanded: @MainActor () -> Bool = { true },
    check: @escaping @MainActor () async -> Void
) async {
    await poller.run(.claude, hasSetupFlow: hasSetupFlow, status: status,
                     stepShowing: { clock.pass() && stepShowing() },
                     windowOnScreen: windowOnScreen, cardExpanded: cardExpanded, check: check)
}

/// Lets the poll's tasks run until `condition` holds, without a wall-clock wait.
@MainActor
private func settle(until condition: () -> Bool) async {
    for _ in 0 ..< 10000 where !condition() {
        await Task.yield()
    }
}

private let signedIn = EngineStatus.ready(Account(email: "you@example.com", plan: "max"))

@MainActor
@Test func checksAreSpacedFromTheEndOfTheLastOneAndStopWhenReady() async {
    let clock = TestClock()
    let poller = makePoller(clock)
    var answers: [EngineStatus] = [.notInstalled, .notSignedIn, .notSignedIn, signedIn]
    var status: EngineStatus?
    var started: [Duration] = []

    await poll(poller, clock, status: { status }) {
        started.append(clock.elapsed)
        clock.advance(by: .seconds(1)) // `claude auth status` takes a second
        guard !answers.isEmpty else { return } // asked again after ready: the count below says so
        status = answers.removeFirst()
    }

    // 0 → ends 1 → +2 → 3 → ends 4 → +2 → 6 → ends 7 → +2 → 9 → ready.
    #expect(started == [.zero, .seconds(3), .seconds(6), .seconds(9)])
    #expect(status == signedIn)
    #expect(answers.isEmpty)
}

@MainActor
@Test func thePollStopsWhenTheStepOrTheWindowGoes() async {
    for leave in ["step", "window"] {
        let clock = TestClock()
        let poller = makePoller(clock)
        var checks = 0
        var stepShowing = true
        var windowOnScreen = true

        await poll(poller, clock, status: { .notSignedIn },
                   stepShowing: { stepShowing }, windowOnScreen: { windowOnScreen }) {
            checks += 1
            if leave == "step" { stepShowing = false } else { windowOnScreen = false }
        }

        #expect(checks == 1, "the \(leave) went, and the poll checked again anyway")
    }
}

/// D26, D45: a card showing only its installation — a tile nobody picked,
/// Settings › AI's other engine before `Check` — is never asked, and a card
/// that closes mid-poll stops it before the next check.
@MainActor
@Test func aClosedCardIsNeverCheckedAndClosingOneStopsThePoll() async {
    let clock = TestClock()
    var checks = 0
    await poll(makePoller(clock), clock, status: { .notSignedIn }, cardExpanded: { false }) {
        checks += 1
    }
    #expect(checks == 0, "a closed card was checked")

    let second = TestClock()
    var open = true
    var afterClosing = 0
    await poll(makePoller(second), second, status: { .notSignedIn }, cardExpanded: { open }) {
        afterClosing += 1
        open = false
    }
    #expect(afterClosing == 1, "the poll checked again after its card closed")
}

/// An engine whose module supplies no guide — Codex until M4 — is never
/// asked, on screen or not: its card has nothing to follow.
@MainActor
@Test func anEngineWithNoSetupFlowIsNeverChecked() async {
    let clock = TestClock()
    var checks = 0

    await poll(makePoller(clock), clock, hasSetupFlow: false, status: { nil }) {
        checks += 1
    }

    #expect(checks == 0)
}

@MainActor
private final class Screen {
    var windowOnScreen = true
    func cover() { windowOnScreen = false }
}

/// The window is covered while the poll waits between checks. SwiftUI's
/// cancellation normally arrives first; if the model's flag gets there before
/// it, the poll still asks again after waiting and does not spend a check.
@MainActor
@Test func aWindowCoveredDuringTheWaitStopsThePollBeforeTheNextCheck() async {
    let clock = TestClock()
    let screen = Screen()
    let poller = EngineStatusPoller(
        now: { clock.now },
        sleep: { duration in
            try Task.checkCancellation()
            try await clock.sleep(for: duration)
            await screen.cover()
        }
    )
    var checks = 0

    await poll(poller, clock, status: { .notSignedIn }, windowOnScreen: { screen.windowOnScreen }) {
        checks += 1
    }

    #expect(checks == 1)
}

/// The user presses Continue, closes the window, or Terminal covers it, while
/// `claude auth status` is running. The check must finish as itself: cancelled
/// half-way, `status()` reports a failure the registry would publish.
@MainActor
@Test func aCheckThatHasStartedFinishesWhenThePollIsCancelled() async {
    let clock = TestClock()
    let poller = makePoller(clock)
    let gate = Gate()
    var checks = 0
    var checkSawCancellation: Bool?

    let running = Task { @MainActor in
        await poll(poller, clock, status: { .notSignedIn }) {
            checks += 1
            await gate.wait()
            checkSawCancellation = Task.isCancelled
        }
    }
    await settle { checks == 1 }
    running.cancel()
    gate.open()
    await running.value

    #expect(checks == 1, "the cancelled poll started another check")
    #expect(checkSawCancellation == false, "the check ran inside the cancelled poll's task")
}

/// Leave the step and come straight back while a check is running: the new
/// poll waits for that check and spaces from its end, rather than starting a
/// second `claude auth status` beside it.
@MainActor
@Test func aRestartedPollWaitsForTheCheckStillRunning() async {
    let clock = TestClock()
    let poller = makePoller(clock)
    let gate = Gate()
    var running = 0
    var mostAtOnce = 0
    var started: [Duration] = []
    var status: EngineStatus?

    let check: @MainActor () async -> Void = {
        running += 1
        mostAtOnce = max(mostAtOnce, running)
        started.append(clock.elapsed)
        if started.count == 1 { await gate.wait() }
        clock.advance(by: .seconds(1))
        status = started.count < 2 ? .notSignedIn : signedIn
        running -= 1
    }
    let first = Task { @MainActor in
        await poll(poller, clock, status: { status }, check: check)
    }
    await settle { started.count == 1 }
    first.cancel()
    let second = Task { @MainActor in
        await poll(poller, clock, status: { status }, check: check)
    }
    // Give the restarted poll every chance to start a check of its own.
    for _ in 0 ..< 100 { await Task.yield() }
    #expect(started.count == 1, "a second check started beside the one still running")

    gate.open()
    await first.value
    await second.value

    #expect(mostAtOnce == 1)
    // The first check ends at 1 s; the second starts two seconds after that.
    #expect(started == [.zero, .seconds(3)])
    #expect(status == signedIn)
}

// MARK: - The installation look (review finding 11)

/// `lookForInstallation` behind the clock's runaway guard.
@MainActor
private func lookFor(
    _ poller: EngineStatusPoller,
    _ clock: TestClock,
    installation: @MainActor () -> EngineInstallation?,
    stepShowing: @MainActor () -> Bool = { true },
    windowOnScreen: @MainActor () -> Bool = { true },
    look: @escaping @MainActor () async -> Void
) async {
    await poller.lookForInstallation(.chatgpt, installation: installation,
                                     stepShowing: { clock.pass() && stepShowing() },
                                     windowOnScreen: windowOnScreen, look: look)
}

/// A tile whose CLI the user installs while the step is on screen: looked at
/// every two seconds until it is found, then not again — so the tile turns
/// `Found` without the step being left and entered.
@MainActor
@Test func aTileIsLookedAtUntilItsCLIIsFoundThenStops() async {
    let clock = TestClock()
    var answers: [EngineInstallation] = [.notFound, .notFound, .found]
    var installation: EngineInstallation?
    var looked: [Duration] = []

    await lookFor(makePoller(clock), clock, installation: { installation }) {
        looked.append(clock.elapsed)
        guard !answers.isEmpty else { return } // looked at again once found: the count below says so
        installation = answers.removeFirst()
    }

    #expect(looked == [.zero, .seconds(2), .seconds(4)])
    #expect(installation == .found)
    #expect(answers.isEmpty)
}

/// A tile whose login shell has not answered is looked at once and then
/// left: every further look could run the user's failing profile again
/// (review finding 11, second round).
@MainActor
@Test func aTileWhoseLoginShellHasNotAnsweredIsLookedAtOnce() async {
    let clock = TestClock()
    var installation: EngineInstallation?
    var looked: [Duration] = []

    await lookFor(makePoller(clock), clock, installation: { installation }) {
        looked.append(clock.elapsed)
        installation = .unknown
    }

    #expect(looked == [.zero])
    #expect(clock.passes < TestClock.runawayLimit, "the look ran until the clock stopped it")
}

@MainActor
@Test func theInstallationLookStopsWhenTheStepOrTheWindowGoes() async {
    for leave in ["step", "window"] {
        let clock = TestClock()
        var looks = 0
        var stepShowing = true
        var windowOnScreen = true
        await lookFor(makePoller(clock), clock, installation: { .notFound },
                      stepShowing: { stepShowing }, windowOnScreen: { windowOnScreen }) {
            looks += 1
            if leave == "step" { stepShowing = false } else { windowOnScreen = false }
        }
        #expect(looks == 1, "the \(leave) went, and the tile was looked at again anyway")
    }
}

/// The look and the status check are separate loops: a status check still
/// running — `claude auth status` can take seconds — does not hold a tile's
/// look, and a look is not the card's check.
@MainActor
@Test func theLookAndTheStatusCheckAreKeptApart() async {
    let clock = TestClock()
    let poller = makePoller(clock)
    let gate = Gate()
    var checking = false
    let status = Task { @MainActor in
        await poller.run(.chatgpt, hasSetupFlow: true, status: { .notSignedIn },
                         stepShowing: { clock.pass() }, windowOnScreen: { true }, cardExpanded: { true }) {
            checking = true
            await gate.wait()
        }
    }
    await settle { checking }

    var looks = 0
    let look = Task { @MainActor in
        await lookFor(poller, clock, installation: { looks > 0 ? .found : .notFound }) { looks += 1 }
    }
    await settle { looks == 1 }
    #expect(looks == 1, "the tile's look waited for the card's status check")

    gate.open()
    status.cancel()
    await status.value
    await look.value
}
