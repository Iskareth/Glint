//  FakeSignInTests.swift — simulated mode's ChatGPT: a device-code sign-in
//  and a usage meter that cost nothing (`FakeSignIn`, `FakeUsage`), so the
//  whole M4 UI can be seen with `Tools/run.sh --simulated`.
//
//  The fake holds the contract `Engine.beginSignIn` states — at most one
//  challenge, then exactly one ending — because the card's states are drawn
//  from it, and a fake that broke it would sign off a card the real engine
//  cannot drive.

import Foundation
import Testing
@testable import GlintCore
@testable import GlintEngines

private let instant: @Sendable (Duration) async throws -> Void = { _ in }

private let plusAccount = Account(email: nil, plan: "plus")

/// Never completes by itself: the code stays on screen until cancelled.
private let waits = FakeSignIn(codeAfter: .milliseconds(1), completesAfter: nil, account: plusAccount)
private let completes = FakeSignIn(codeAfter: .milliseconds(1), completesAfter: .seconds(1), account: plusAccount)

private func signedOutFake(_ plan: FakeSignIn, usage: FakeUsage? = nil,
                           sleeper: @escaping FakeEngine.Sleeper = instant) -> FakeEngine
{
    FakeEngine(id: .chatgpt, status: .notSignedIn, signIn: plan, usage: usage, sleeper: sleeper)
}

/// A sleeper the test opens: each sleep waits until `releaseAll()`, and a
/// cancelled one throws, as `Task.sleep` does.
private final class SleepGate: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [Int: CheckedContinuation<Void, Error>] = [:]
    private var cancelled: Set<Int> = []
    private var counter = 0

    var sleeping: Int { lock.withLock { waiting.count } }

    func sleep() async throws {
        let id = lock.withLock { () -> Int in
            counter += 1
            return counter
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                let alreadyCancelled = lock.withLock { () -> Bool in
                    if cancelled.contains(id) { return true }
                    waiting[id] = continuation
                    return false
                }
                if alreadyCancelled { continuation.resume(throwing: CancellationError()) }
            }
        } onCancel: {
            let continuation = lock.withLock { () -> CheckedContinuation<Void, Error>? in
                cancelled.insert(id)
                return waiting.removeValue(forKey: id)
            }
            continuation?.resume(throwing: CancellationError())
        }
    }

    func releaseAll() {
        let all = lock.withLock { () -> [CheckedContinuation<Void, Error>] in
            defer { waiting = [:] }
            return Array(waiting.values)
        }
        for continuation in all { continuation.resume() }
    }

    /// Returns once `count` sleeps are waiting. Polls the observable count,
    /// never trusting a sleep to be long enough. The test's time limit bounds
    /// it: the poll's own sleep throws once the limit cancels the test, so a
    /// state that never comes ends the test instead of spinning past it.
    func waitUntilSleeping(_ count: Int) async throws {
        while sleeping < count {
            try await Task.sleep(for: .milliseconds(1))
        }
    }

    /// Returns once no sleep is waiting, bounded the same way.
    func waitUntilNoneSleeping() async throws {
        while sleeping > 0 {
            try await Task.sleep(for: .milliseconds(1))
        }
    }
}

private func placeholder() throws -> DeviceCodeChallenge {
    let url = try #require(URL(string: FakeEngine.placeholderVerificationURL))
    return DeviceCodeChallenge(verificationURL: url, userCode: FakeEngine.placeholderUserCode)
}

// MARK: - One attempt

@Test(.timeLimit(.minutes(1)))
func aSimulatedSignInShowsTheCodeThenCompletes() async throws {
    let engine = signedOutFake(completes)
    var events: [SignInEvent] = []
    for await event in await engine.beginSignIn(.deviceCode) { events.append(event) }

    #expect(events == [.challenge(try placeholder()), .completed])
    #expect(await engine.status() == .ready(plusAccount))
    #expect(await engine.signInsStarted == 1)
}

/// The page and code pass the same allow-list the card applies, so the card
/// shows the simulated challenge exactly as it would a real one.
@Test func thePlaceholderChallengeIsOneTheCardWillShow() throws {
    #expect(try placeholder().rejection == nil)
    let host = URLComponents(string: FakeEngine.placeholderVerificationURL)?.host
    #expect(host == "auth.openai.com")
}

@Test(.timeLimit(.minutes(1)))
func aFailingSignInEndsWithTheProvidersSentenceAndNoAccount() async throws {
    var plan = completes
    plan.failure = "The code was not accepted."
    let engine = signedOutFake(plan)
    var events: [SignInEvent] = []
    for await event in await engine.beginSignIn(.deviceCode) { events.append(event) }

    #expect(events == [.challenge(try placeholder()), .failed("The code was not accepted.")])
    #expect(await engine.status() == .notSignedIn)
}

// MARK: - Cancelling

@Test(.timeLimit(.minutes(1)))
func cancellingWhileTheCodeIsShownEndsTheAttemptCancelled() async throws {
    let engine = signedOutFake(waits)
    var report = await engine.beginSignIn(.deviceCode).makeAsyncIterator()
    #expect(await report.next() == .challenge(try placeholder()))

    await engine.cancelSignIn()
    #expect(await report.next() == .cancelled)
    #expect(await report.next() == nil)
    #expect(await engine.status() == .notSignedIn)
    #expect(await engine.signInCancels == 1)
}

/// `DeviceCodeSignIn` may cancel when nothing is under way — the step left
/// with no attempt — and that is harmless.
@Test(.timeLimit(.minutes(1)))
func cancellingWithNothingUnderWayIsHarmless() async {
    let engine = signedOutFake(waits)
    await engine.cancelSignIn()
    #expect(await engine.status() == .notSignedIn)
}

/// One login at a time, as the real server holds one: a second begin ends
/// the first, which reports `.cancelled` — never a completion that would
/// claim the second attempt's result.
@Test(.timeLimit(.minutes(1)))
func aSecondAttemptReplacesTheFirst() async throws {
    let engine = signedOutFake(waits)
    var first = await engine.beginSignIn(.deviceCode).makeAsyncIterator()
    #expect(await first.next() == .challenge(try placeholder()))

    var second = await engine.beginSignIn(.deviceCode).makeAsyncIterator()
    #expect(await first.next() == .cancelled)
    #expect(await first.next() == nil)
    #expect(await second.next() == .challenge(try placeholder()))
    #expect(await engine.signInsStarted == 2)
}

/// A consumer that stops listening — the card's attempt cancelled — abandons
/// the attempt: it never completes behind the user's back, and the fake
/// stays signed out.
@Test(.timeLimit(.minutes(1)))
func anAttemptNobodyListensToNeverCompletes() async throws {
    let gate = SleepGate()
    let engine = signedOutFake(completes, sleeper: { _ in try await gate.sleep() })
    let report = await engine.beginSignIn(.deviceCode)
    let listener = Task {
        var events: [SignInEvent] = []
        for await event in report { events.append(event) }
        return events
    }
    try await gate.waitUntilSleeping(1) // Getting a code…
    gate.releaseAll()
    try await gate.waitUntilSleeping(1) // The code is shown; the completion waits.

    listener.cancel()
    _ = await listener.value
    // The completion's sleep is cancelled with the attempt, so nothing is
    // left waiting that could complete it.
    try await gate.waitUntilNoneSleeping()
    gate.releaseAll()
    #expect(await engine.status() == .notSignedIn)
}

/// An engine without a simulated sign-in signs in elsewhere, as Claude does:
/// nothing to report.
@Test(.timeLimit(.minutes(1)))
func aFakeWithoutASignInReportsNothing() async {
    let engine = FakeEngine(id: .claude, status: .notSignedIn, sleeper: instant)
    var events: [SignInEvent] = []
    for await event in await engine.beginSignIn(.deviceCode) { events.append(event) }
    #expect(events.isEmpty)
}

// MARK: - The meter

private let sampleUsage = FakeUsage(primaryUsed: 0.42, secondaryUsed: 0.17)

@Test(.timeLimit(.minutes(1)))
func aSignedInFakeReportsItsUsageFromTheStart() async throws {
    let engine = FakeEngine(id: .chatgpt, usage: sampleUsage, sleeper: instant)
    var updates = engine.usageUpdates.makeAsyncIterator()
    let first = try #require(await updates.next())
    #expect(first.primary?.usedFraction == 0.42)
    #expect(first.primary?.windowMinutes == 300)
    #expect(first.secondary?.usedFraction == 0.17)
    #expect(first.secondary?.windowMinutes == 7 * 24 * 60)
    #expect(first.usageAllowed == true)
    #expect(!first.isAtLimit)

    // A refresh is the same figure as of now: its age moves, its resets do not.
    await engine.refreshUsage()
    let refreshed = try #require(await updates.next())
    #expect(refreshed.observedAt >= first.observedAt)
    #expect(refreshed.primary?.resetsAt == first.primary?.resetsAt)
}

/// A real engine has no figure before sign-in; nor does the fake. Its first
/// report is the one the completed sign-in makes.
@Test(.timeLimit(.minutes(1)))
func aSignedOutFakeReportsUsageOnlyOnceSignedIn() async throws {
    let engine = signedOutFake(completes, usage: sampleUsage)
    var updates = engine.usageUpdates.makeAsyncIterator()
    await engine.refreshUsage() // Signed out: nothing to report.
    #expect(await engine.usageReports == 0)

    for await _ in await engine.beginSignIn(.deviceCode) {}
    #expect(await engine.usageReports == 1)
    let first = try #require(await updates.next())
    #expect(first.primary?.usedFraction == 0.42)
    #expect(await engine.status() == .ready(plusAccount))
}

// MARK: - The browser sign-in (2026-11-29)

/// Simulated mode shows the browser sign-in Glint now starts first: the
/// page, then the completion, as the real engine reports them.
@Test(.timeLimit(.minutes(1)))
func aSimulatedBrowserSignInHandsOverThePageThenCompletes() async throws {
    let engine = signedOutFake(completes)
    var events: [SignInEvent] = []
    for await event in await engine.beginSignIn(.browser) { events.append(event) }
    let url = try #require(URL(string: FakeEngine.placeholderAuthURL))
    #expect(events == [.browserPage(BrowserSignInPage(url: url)), .completed])
    #expect(await engine.status() == .ready(plusAccount))
}

/// The placeholder passes the opener's own check, on OpenAI's sign-in host
/// with a loopback `redirect_uri`, and carries nothing of a real flow.
@Test func thePlaceholderPageIsOneGlintWillOpen() throws {
    let url = try #require(URL(string: FakeEngine.placeholderAuthURL))
    #expect(BrowserSignInPage(url: url).rejection == nil)
    let components = try #require(URLComponents(string: FakeEngine.placeholderAuthURL))
    #expect(components.host == "auth.openai.com")
    #expect(components.queryItems?.map(\.name) == ["redirect_uri"])
}

/// One attempt at a time, whichever the method: the code asked for beside a
/// waiting browser sign-in ends it cancelled.
@Test(.timeLimit(.minutes(1)))
func aCodeBesideAWaitingBrowserSignInCancelsIt() async throws {
    let engine = signedOutFake(waits)
    var browser = await engine.beginSignIn(.browser).makeAsyncIterator()
    guard case .browserPage = await browser.next() else {
        Issue.record("no page")
        return
    }
    var code = await engine.beginSignIn(.deviceCode).makeAsyncIterator()
    #expect(await browser.next() == .cancelled)
    #expect(await code.next() == .challenge(try placeholder()))
    await engine.cancelSignIn()
    #expect(await code.next() == .cancelled)
}
