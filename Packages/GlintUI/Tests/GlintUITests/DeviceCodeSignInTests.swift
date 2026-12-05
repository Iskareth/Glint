//  DeviceCodeSignInTests.swift — the in-app sign-in run against a fake
//  engine: one attempt at a time, and nothing an old attempt reports reaches
//  the next (CLAUDE.md pattern 5, reproduced rather than argued).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

/// Stands in for `Engine.beginSignIn` / `cancelSignIn`: each start hands back
/// a stream the test feeds, and a start can be held open to order it against
/// what the user does meanwhile.
@MainActor
private final class FakeSignInEngine {
    private(set) var starts = 0
    private(set) var cancels = 0
    private(set) var reports: [AsyncStream<SignInEvent>.Continuation] = []
    /// Starts (1-based) that wait for `release` before they answer.
    var held: Set<Int> = []
    private var waiting: [Int: CheckedContinuation<Void, Never>] = [:]

    func start() async -> AsyncStream<SignInEvent> {
        starts += 1
        let number = starts
        let (stream, continuation) = AsyncStream.makeStream(of: SignInEvent.self)
        reports.append(continuation)
        if held.contains(number) {
            await withCheckedContinuation { waiting[number] = $0 }
        }
        return stream
    }

    func release(_ number: Int) {
        held.remove(number)
        waiting.removeValue(forKey: number)?.resume()
    }

    func cancel() async {
        cancels += 1
    }

    func report(_ number: Int) -> AsyncStream<SignInEvent>.Continuation {
        reports[number - 1]
    }
}

/// Lets the main actor run until `condition` holds, or gives up after a
/// bounded number of turns (and the expectation after it fails).
@MainActor
private func settle(until condition: () -> Bool = { false }) async {
    for _ in 0 ..< 500 {
        if condition() { return }
        await Task.yield()
    }
}

@MainActor
private func begin(_ signIn: DeviceCodeSignIn, _ engine: FakeSignInEngine, _ id: EngineID = .chatgpt) {
    signIn.request(id) { await engine.start() }
}

@MainActor
private func cancel(_ signIn: DeviceCodeSignIn, _ engine: FakeSignInEngine, _ id: EngineID = .chatgpt) {
    signIn.cancel(id) { await engine.cancel() }
}

/// One status check that begins now and answers `status` at once.
@MainActor
private func check(_ signIn: DeviceCodeSignIn, _ status: EngineStatus?, _ id: EngineID = .chatgpt) {
    signIn.observe(status, from: signIn.beginStatusCheck(), for: id)
}

// MARK: - One attempt

@MainActor
@Test func aSignInRunsFromTheFirstClickToCompletion() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    #expect(signIn.state(for: .chatgpt) == .idle)

    begin(signIn, engine)
    // Marked at once, before the engine answers: the button is gone on the
    // same click.
    #expect(signIn.state(for: .chatgpt) == .requesting)
    await settle { engine.starts == 1 }

    engine.report(1).yield(.challenge(sampleChallenge))
    await settle { signIn.state(for: .chatgpt) != .requesting }
    #expect(signIn.state(for: .chatgpt) == .showing(sampleChallenge))

    engine.report(1).yield(.completed)
    engine.report(1).finish()
    await signIn.currentAttempt(for: .chatgpt)?.value
    #expect(signIn.state(for: .chatgpt) == .completed)
    #expect(engine.cancels == 0)
}

@MainActor
@Test func aDoubleClickStartsOneAttempt() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    begin(signIn, engine)
    begin(signIn, engine)
    await settle { engine.starts > 1 }
    #expect(engine.starts == 1)
}

@MainActor
@Test func aPageOffTheAllowListIsNeverShown() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    begin(signIn, engine)
    await settle { engine.starts == 1 }
    engine.report(1).yield(.challenge(foreignChallenge))
    await settle { signIn.state(for: .chatgpt) != .requesting }
    #expect(signIn.state(for: .chatgpt) == .failed(EngineSetup.refusedPageLine(host: "auth.openai.com.example.com")))
}

/// What a real engine reports for each ending Glint knows the reason for —
/// a page it refused (`CodexEngine.beginSignIn` never yields one as a
/// challenge), its process ending, a failure with no reason — run through
/// the real sign-in and drawn as the card draws it: DESIGN §9.5's sentences,
/// never the engine's own. With the engine's sentences the card said "Codex
/// offered a sign-in page Glint will not show." (M4 review, finding 9).
///
/// The card is drawn while the report is still open: a report that ends
/// says `Sign-in stopped before it finished.` on its own (`streamEnded`), so
/// drawn after `finish()` the `.stopped` row passed with the ending ignored
/// (M4 re-review, finding 2). The report finishing afterwards changes nothing.
@MainActor
@Test(arguments: [
    (SignInEvent.rejectedPage(host: nil), "Glint didn't show a sign-in page it doesn't recognise."),
    (.rejectedPage(host: "evil.example"),
     "Glint didn't show a sign-in page it doesn't recognise. The page was on evil.example."),
    (.stopped, "Sign-in stopped before it finished."),
    (.failed(""), "Sign-in didn't finish."),
])
func anEndingTheEngineReportsIsDrawnInDESIGNsWords(ending: SignInEvent, drawn: String) async throws {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    begin(signIn, engine)
    await settle { engine.starts == 1 }
    engine.report(1).yield(ending)
    await settle { signIn.state(for: .chatgpt) != .requesting }
    func drawnPanel() throws -> EngineSetup.DeviceCodePanel {
        let card = EngineSetup.card(for: .chatgpt, guide: codexLikeGuide, status: .notSignedIn, isSimulated: false,
                                    signIn: signIn.state(for: .chatgpt))
        return try #require(card.deviceCode)
    }
    let panel = try drawnPanel()
    #expect(panel.progress == drawn)
    #expect(panel.challenge == nil && panel.address == nil)
    #expect(panel.requestTitle == EngineSetup.getNewCodeTitle)

    engine.report(1).finish()
    await signIn.currentAttempt(for: .chatgpt)?.value
    #expect(try drawnPanel() == panel)
}

/// An engine with no in-app sign-in finishes its report at once; the card
/// says the sign-in stopped instead of "Getting a code…" for ever.
@MainActor
@Test func aReportThatEndsWithNoEndingFailsTheAttempt() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    begin(signIn, engine)
    await settle { engine.starts == 1 }
    engine.report(1).finish()
    await signIn.currentAttempt(for: .chatgpt)?.value
    #expect(signIn.state(for: .chatgpt) == .failed(EngineSetup.signInStoppedSentence))
}

// MARK: - Cancel

@MainActor
@Test func cancelStopsListeningAndAsksTheEngineOnce() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    begin(signIn, engine)
    await settle { engine.starts == 1 }
    engine.report(1).yield(.challenge(sampleChallenge))
    await settle { signIn.state(for: .chatgpt) != .requesting }

    cancel(signIn, engine)
    #expect(signIn.state(for: .chatgpt) == .cancelled, "cancelled on the click, not when the engine answers")
    #expect(signIn.currentAttempt(for: .chatgpt) == nil, "still listening to a cancelled attempt")
    cancel(signIn, engine) // A second click has nothing to cancel.
    await settle { engine.cancels > 1 }
    #expect(engine.cancels == 1)

    // What the server says after the user cancelled changes nothing.
    engine.report(1).yield(.completed)
    engine.report(1).finish()
    await settle()
    #expect(signIn.state(for: .chatgpt) == .cancelled)
}

/// Reproduced, not argued: the first attempt's challenge is already on its
/// way when the user cancels and asks again. The old code must never appear
/// as the new attempt's — the user would type a cancelled code.
@MainActor
@Test func anOldAttemptsChallengeNeverReachesTheNextAttempt() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    begin(signIn, engine)
    await settle { engine.starts == 1 }
    await settle() // The first attempt is now waiting on its report.

    // All on one turn of the main actor, so the first attempt's task cannot
    // run in between: the challenge is handed to it, then the user moves on.
    engine.report(1).yield(.challenge(sampleChallenge))
    cancel(signIn, engine)
    begin(signIn, engine)
    #expect(signIn.state(for: .chatgpt) == .requesting)

    await settle { engine.starts == 2 }
    await settle()
    #expect(signIn.state(for: .chatgpt) == .requesting, "the cancelled attempt's code was shown")

    engine.report(2).yield(.challenge(otherChallenge))
    await settle { signIn.state(for: .chatgpt) != .requesting }
    #expect(signIn.state(for: .chatgpt) == .showing(otherChallenge))
}

/// The first `beginSignIn` is still answering when the user cancels and asks
/// again. The engine is asked nothing more until it answers — the cancel is
/// for that attempt, and the second start waits for the cancel. When it does
/// answer, its task — cancelled — finds its report ended, and that ending must
/// not fail the second attempt.
@MainActor
@Test func anOldAttemptThatAnswersLateCannotFailTheNextOne() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    engine.held = [1]
    begin(signIn, engine)
    await settle { engine.starts == 1 }

    cancel(signIn, engine)
    begin(signIn, engine)
    await settle()
    #expect(signIn.state(for: .chatgpt) == .requesting)
    #expect(engine.cancels == 0, "the cancel went out before the start it cancels had answered")
    #expect(engine.starts == 1, "the second start went out before the first was cancelled")

    engine.release(1)
    await settle { engine.starts == 2 }
    #expect(engine.cancels == 1)
    #expect(engine.starts == 2)
    await settle()
    #expect(signIn.state(for: .chatgpt) == .requesting, "the first attempt's ending failed the second")

    engine.report(2).yield(.challenge(otherChallenge))
    await settle { signIn.state(for: .chatgpt) != .requesting }
    #expect(signIn.state(for: .chatgpt) == .showing(otherChallenge))
}

// MARK: - The status

@MainActor
@Test func aReadyStatusEndsTheSignInAndAFailedCheckDoesNot() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    begin(signIn, engine)
    await settle { engine.starts == 1 }
    engine.report(1).yield(.challenge(sampleChallenge))
    await settle { signIn.state(for: .chatgpt) != .requesting }

    check(signIn, .error("account/read did not answer."))
    check(signIn, .notSignedIn)
    #expect(signIn.state(for: .chatgpt) == .showing(sampleChallenge))
    #expect(signIn.currentAttempt(for: .chatgpt) != nil, "still listening")

    check(signIn, .ready(Account(email: nil, plan: "plus")))
    #expect(signIn.state(for: .chatgpt) == .idle)
    #expect(signIn.currentAttempt(for: .chatgpt) == nil, "stopped listening")
    #expect(engine.cancels == 0, "a sign-in that finished is not cancelled")

    // A sign-out later starts fresh: the card offers a code again.
    begin(signIn, engine)
    await settle { engine.starts == 2 }
    #expect(signIn.state(for: .chatgpt) == .requesting)
}

@MainActor
@Test func eachEngineHasItsOwnSignIn() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    begin(signIn, engine, .chatgpt)
    await settle { engine.starts == 1 }
    #expect(signIn.state(for: .claude) == .idle)
    cancel(signIn, engine, .claude)
    #expect(signIn.state(for: .chatgpt) == .requesting)
    await settle()
    #expect(engine.cancels == 0)
}


/// Reproduced, not argued (review 2026-10-05): the provider said done, and
/// the status keeps saying not signed in. A check that began before the
/// completion is no evidence; one that began after it fails the completion,
/// and the card offers a new code instead of "Checking the connection…" for
/// ever.
@MainActor
@Test func aCompletionTheStatusNeverConfirmsOffersANewCode() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    begin(signIn, engine)
    await settle { engine.starts == 1 }
    engine.report(1).yield(.challenge(sampleChallenge))
    await settle { signIn.state(for: .chatgpt) != .requesting }

    // A check is asking while the user finishes in the browser…
    let early = signIn.beginStatusCheck()
    engine.report(1).yield(.completed)
    engine.report(1).finish()
    await signIn.currentAttempt(for: .chatgpt)?.value
    #expect(signIn.state(for: .chatgpt) == .completed)
    // …and answers after the completion: it asked about the world before it.
    signIn.observe(.notSignedIn, from: early, for: .chatgpt)
    #expect(signIn.state(for: .chatgpt) == .completed, "a check begun before the completion failed it")

    check(signIn, .notSignedIn)
    #expect(signIn.state(for: .chatgpt) == .browserFailed(EngineSetup.notConnectedSentence))

    begin(signIn, engine)
    await settle { engine.starts == 2 }
    #expect(engine.starts == 2, "no way out of a completion the status never confirmed")
    #expect(signIn.state(for: .chatgpt) == .requesting)
}

@MainActor
@Test func aCompletionTheStatusConfirmsEndsTheSignIn() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    begin(signIn, engine)
    await settle { engine.starts == 1 }
    engine.report(1).yield(.completed)
    engine.report(1).finish()
    await signIn.currentAttempt(for: .chatgpt)?.value
    check(signIn, .ready(Account(email: nil, plan: "plus")))
    #expect(signIn.state(for: .chatgpt) == .idle)
}

// MARK: - The order of calls to the engine

/// An engine whose cancel awaits before it reads which attempt is current —
/// the shape of a Codex cancel that first ensures its control process, then
/// cancels whichever `loginId` it holds — and that reports the cancel on that
/// attempt's stream, as the real one does.
@MainActor
private final class SlowCancelEngine {
    private(set) var log: [String] = []
    private var current: Int?
    private var starts = 0
    private var reports: [Int: AsyncStream<SignInEvent>.Continuation] = [:]
    private var gate: CheckedContinuation<Void, Never>?
    private var holdCancel = true

    func start() async -> AsyncStream<SignInEvent> {
        starts += 1
        let number = starts
        let (stream, continuation) = AsyncStream.makeStream(of: SignInEvent.self)
        reports[number] = continuation
        current = number
        log.append("begin \(number)")
        return stream
    }

    func cancel() async {
        if holdCancel { await withCheckedContinuation { gate = $0 } }
        log.append("cancel \(current.map(String.init) ?? "none")")
        if let current, let report = reports[current] {
            report.yield(.cancelled)
            report.finish()
        }
        current = nil
    }

    func releaseCancel() {
        holdCancel = false
        gate?.resume()
        gate = nil
    }

    func report(_ number: Int) -> AsyncStream<SignInEvent>.Continuation? { reports[number] }
}

/// Reproduced, not argued (review 2026-10-05; CLAUDE.md pattern 5): Cancel,
/// then at once Get a new code. Sent in the background and left to race, the
/// cancel reached the engine after the new start and cancelled the new code
/// — `["begin 1", "begin 2", "cancel 2"]`, and the card said cancelled.
@MainActor
@Test func aCancelLandsOnTheAttemptItWasPressedFor() async {
    let signIn = DeviceCodeSignIn()
    let engine = SlowCancelEngine()
    signIn.request(.chatgpt) { await engine.start() }
    await settle { engine.log == ["begin 1"] }
    engine.report(1)?.yield(.challenge(sampleChallenge))
    await settle { signIn.state(for: .chatgpt) != .requesting }

    signIn.cancel(.chatgpt) { await engine.cancel() }
    signIn.request(.chatgpt) { await engine.start() }
    await settle()
    #expect(engine.log == ["begin 1"], "the new start went out before the cancel had returned")

    engine.releaseCancel()
    await settle { engine.log.count >= 3 }
    await settle()
    #expect(engine.log == ["begin 1", "cancel 1", "begin 2"])
    #expect(signIn.state(for: .chatgpt) == .requesting, "the new attempt was cancelled")

    engine.report(2)?.yield(.challenge(otherChallenge))
    await settle { signIn.state(for: .chatgpt) != .requesting }
    #expect(signIn.state(for: .chatgpt) == .showing(otherChallenge))
}

/// The user cancels the new attempt while it is still waiting for the last
/// cancel: the engine is never asked for a code nobody wants.
@MainActor
@Test func anAttemptCancelledBeforeItsStartWentOutNeverSendsOne() async {
    let signIn = DeviceCodeSignIn()
    let engine = SlowCancelEngine()
    signIn.request(.chatgpt) { await engine.start() }
    await settle { engine.log == ["begin 1"] }

    signIn.cancel(.chatgpt) { await engine.cancel() }
    signIn.request(.chatgpt) { await engine.start() }
    signIn.cancel(.chatgpt) { await engine.cancel() }
    #expect(signIn.state(for: .chatgpt) == .cancelled)

    engine.releaseCancel()
    await settle { engine.log.count >= 3 }
    await settle()
    #expect(engine.log == ["begin 1", "cancel 1", "cancel none"])
    #expect(signIn.state(for: .chatgpt) == .cancelled)
}

// MARK: - The browser sign-in (2026-11-29)

/// Every page handed to the opener, in order.
@MainActor
private final class Opened {
    private(set) var pages: [BrowserSignInPage] = []
    func open(_ page: BrowserSignInPage) { pages.append(page) }
}

@MainActor
private func beginBrowser(_ signIn: DeviceCodeSignIn, _ engine: FakeSignInEngine, _ opened: Opened) {
    signIn.requestBrowser(.chatgpt, start: { await engine.start() }, open: { opened.open($0) })
}

/// The press opens the page, once, as it arrives; nothing else does.
@MainActor
@Test func aBrowserSignInOpensItsPageOnceAsItArrives() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    let opened = Opened()
    beginBrowser(signIn, engine, opened)
    #expect(signIn.state(for: .chatgpt) == .openingBrowser, "the button is gone on the same click")
    await settle { engine.starts == 1 }
    #expect(opened.pages.isEmpty, "opened before the page arrived")

    engine.report(1).yield(.browserPage(samplePage))
    await settle { signIn.state(for: .chatgpt) != .openingBrowser }
    #expect(signIn.state(for: .chatgpt) == .inBrowser(samplePage))
    #expect(opened.pages == [samplePage])

    // A second page from the same attempt opens nothing.
    engine.report(1).yield(.browserPage(samplePage))
    engine.report(1).yield(.completed)
    engine.report(1).finish()
    await signIn.currentAttempt(for: .chatgpt)?.value
    #expect(signIn.state(for: .chatgpt) == .completed)
    #expect(opened.pages == [samplePage])
}

@MainActor
@Test func aDoubleClickStartsOneBrowserSignIn() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    let opened = Opened()
    beginBrowser(signIn, engine, opened)
    beginBrowser(signIn, engine, opened)
    await settle { engine.starts > 1 }
    #expect(engine.starts == 1)
}

/// Cancelled before its page arrived — the window closed, the user pressed
/// Cancel — the attempt's page never opens, however late it comes.
@MainActor
@Test func aPageThatArrivesAfterTheCancelNeverOpens() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    engine.held = [1]
    let opened = Opened()
    beginBrowser(signIn, engine, opened)
    await settle { engine.starts == 1 }
    cancel(signIn, engine)
    #expect(signIn.state(for: .chatgpt) == .browserCancelled)
    engine.release(1)
    await settle { engine.cancels == 1 }
    engine.report(1).yield(.browserPage(samplePage))
    await settle()
    #expect(opened.pages.isEmpty, "a cancelled attempt's page opened")
    #expect(signIn.state(for: .chatgpt) == .browserCancelled)
}

/// The code asked for while the browser waits supersedes it: a late page of
/// the browser's attempt neither opens nor moves the code's.
@MainActor
@Test func aCodeBesideTheWaitingBrowserSupersedesIt() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    let opened = Opened()
    beginBrowser(signIn, engine, opened)
    await settle { engine.starts == 1 }
    engine.report(1).yield(.browserPage(samplePage))
    await settle { signIn.state(for: .chatgpt) != .openingBrowser }

    begin(signIn, engine)
    #expect(signIn.state(for: .chatgpt) == .requesting)
    await settle { engine.starts == 2 }
    engine.report(1).yield(.browserPage(otherPage()))
    engine.report(1).yield(.cancelled)
    engine.report(2).yield(.challenge(sampleChallenge))
    await settle { signIn.state(for: .chatgpt) != .requesting }
    #expect(signIn.state(for: .chatgpt) == .showing(sampleChallenge))
    #expect(opened.pages == [samplePage], "the superseded attempt's page opened")
}

/// A page off the allow-list is never handed to the opener.
@MainActor
@Test func aBrowserPageOffTheAllowListIsNeverOpened() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    let opened = Opened()
    beginBrowser(signIn, engine, opened)
    await settle { engine.starts == 1 }
    let foreign = BrowserSignInPage(url: URL(string: "https://login.evil.example/oauth")!)
    engine.report(1).yield(.browserPage(foreign))
    await settle { signIn.state(for: .chatgpt) != .openingBrowser }
    #expect(signIn.state(for: .chatgpt) == .browserFailed(EngineSetup.refusedBrowserPageLine(host: "login.evil.example")))
    #expect(opened.pages.isEmpty)
}

/// A code's attempt has no opener: a stray page it heard opens nothing.
@MainActor
@Test func aCodesAttemptOpensNoPage() async {
    let signIn = DeviceCodeSignIn()
    let engine = FakeSignInEngine()
    begin(signIn, engine)
    await settle { engine.starts == 1 }
    engine.report(1).yield(.browserPage(samplePage))
    await settle()
    #expect(signIn.state(for: .chatgpt) == .requesting)
}

private func otherPage() -> BrowserSignInPage {
    BrowserSignInPage(url: URL(
        string: "https://chatgpt.com/auth/login?redirect_uri=http%3A%2F%2F127.0.0.1%3A1455%2Fauth%2Fcallback"
    )!)
}
