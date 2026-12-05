//  DeviceCodeSignIn.swift — runs an engine's in-app sign-in for the
//  Choose-your-AI card, one attempt at a time per engine: the browser
//  sign-in, first since 2026-11-29, or the device code (the name is the
//  code's, which came first).
//
//  `EngineSetup.DeviceCodeState` says what each step means; this runs the
//  steps: it starts the engine's sign-in when the user asks for it
//  (`Engine.beginSignIn` [Engines], handed in as a closure so this package
//  never imports an engine), applies what the engine reports, and cancels
//  when the user does. **A browser sign-in's page is opened here, once**: by
//  the `open` its request was handed, the moment the page arrives for that
//  attempt (`DeviceCodeState.pageToOpen`) — the user's press is what opens
//  it, so an attempt cancelled, superseded or ended before its page arrived
//  opens nothing, and nothing but `Open the page again` opens it a second
//  time. It lives here rather than in the App for the reason
//  `EngineStatusPoller` does — App has no test target, and the rules below
//  are the kind a tidy-up undoes.
//
//  **Every attempt has a token, and only the current one may move the
//  state.** An attempt's report keeps arriving after the user has moved on:
//  cancel, then "Get a new code" while the first `beginSignIn` is still
//  answering, and the first attempt's task wakes up later — its report ends
//  (the task was cancelled) and, without the token, that ending would fail
//  the *second* attempt's "Getting a code…". Anything read before an `await`
//  may be stale after it (CLAUDE.md, pattern 5). The interleaving is
//  reproduced in `DeviceCodeSignInTests`.
//
//  **The calls to one engine go out in the order the user made them.** The
//  token guards what comes *back*; it cannot guard what goes *out*.
//  `Engine.cancelSignIn` names no attempt (m4-architecture §4.3) — it cancels
//  whichever sign-in the engine holds when it gets round to it, and Codex's
//  first ensures its control process, an `await`, before it reads its
//  `loginId`. Sent in the background and left to race, a Cancel followed at
//  once by "Get a new code" reached the engine after the new start and
//  cancelled the *new* code (review 2026-10-05, reproduced in
//  `DeviceCodeSignInTests`). So each start and each cancel waits for the one
//  before it to return: a cancel lands on the attempt it was pressed for — it
//  waits for that attempt's `beginSignIn` to answer — and the next start
//  waits for the cancel.
//
//  Cancelling an attempt does two things: it stops listening (the task is
//  cancelled, which ends its `for await` and drops the engine's stream — the
//  stream's `onTermination` is there for an engine that wants to treat that as
//  a cancel too), and it asks the engine to cancel the sign-in
//  (`Engine.cancelSignIn`), which for Codex is `account/login/cancel`.
//
//  **A completion the status never confirms is not the end.** The provider
//  can say the sign-in finished while the engine's `status()` still finds no
//  account — a respawn, an auth write that failed, a sign-out in between. A
//  check that *began after* the completion and still says not signed in fails
//  it, so the card offers a new code instead of "Checking the connection…"
//  for ever; one that began before cannot, because it was asking about the
//  world before the completion. `beginStatusCheck` numbers the checks so this
//  type can tell the two apart.

import Foundation
import GlintCore
import Observation

@MainActor
@Observable
public final class DeviceCodeSignIn {
    public typealias Start = @MainActor () async -> AsyncStream<SignInEvent>
    public typealias Cancel = @MainActor () async -> Void
    /// Opens a browser sign-in's page in the user's browser — the App's
    /// `NSWorkspace`, which checks the page once more.
    public typealias Open = @MainActor (BrowserSignInPage) -> Void

    /// One status check, numbered as it begins (`beginStatusCheck`).
    public struct StatusCheck: Sendable, Equatable {
        fileprivate let number: Int
    }

    private struct Attempt {
        let token: Int
        let task: Task<Void, Never>
    }

    private var states: [EngineID: EngineSetup.DeviceCodeState] = [:]
    @ObservationIgnored private var attempts: [EngineID: Attempt] = [:]
    @ObservationIgnored private var lastToken = 0
    /// The last start or cancel sent to each engine; the next waits for it.
    @ObservationIgnored private var lastEngineCall: [EngineID: Task<Void, Never>] = [:]
    /// How many status checks had begun, across engines.
    @ObservationIgnored private var checksBegun = 0
    /// `checksBegun` when each engine's state last changed: a check numbered
    /// above it began after the state it is about to judge.
    @ObservationIgnored private var stateSince: [EngineID: Int] = [:]

    public init() {}

    /// What `EngineSetup.card(… signIn:)` draws for `engine`.
    public func state(for engine: EngineID) -> EngineSetup.DeviceCodeState {
        states[engine] ?? .idle
    }

    /// The user's `Sign in with a code instead` or `Get a new code`. Does
    /// nothing unless the card offers it now (`requested()`), so a double
    /// click never starts two attempts. The engine is asked once the last
    /// call to it — a cancel, usually — has returned.
    public func request(_ engine: EngineID, start: @escaping Start) {
        guard let next = state(for: engine).requested() else { return }
        begin(next, for: engine, start: start, open: nil)
    }

    /// The user's `Sign in to ChatGPT` — on the card, or the menu's `Sign in
    /// to ChatGPT…` — or `Sign in with your browser instead`: the browser
    /// sign-in. Does nothing unless one may start now (`requestedBrowser()`),
    /// so a double click never opens two pages. Its page is handed to `open`
    /// once, as it arrives.
    public func requestBrowser(_ engine: EngineID, start: @escaping Start, open: @escaping Open) {
        guard let next = state(for: engine).requestedBrowser() else { return }
        begin(next, for: engine, start: start, open: open)
    }

    private func begin(_ next: EngineSetup.DeviceCodeState, for engine: EngineID, start: @escaping Start,
                       open: Open?)
    {
        stopListening(engine)
        lastToken += 1
        let token = lastToken
        setState(next, for: engine)
        let before = lastEngineCall[engine]
        let task = Task { [weak self] in
            await before?.value
            // Cancelled while it waited: the user moved on before the engine
            // was asked, so it is not asked at all.
            guard !Task.isCancelled else { return }
            let report = await start()
            for await event in report {
                guard let self, self.isCurrent(token, for: engine) else { return }
                let was = self.state(for: engine)
                let now = was.receiving(event)
                self.setState(now, for: engine)
                if let open, let page = EngineSetup.DeviceCodeState.pageToOpen(from: was, to: now) {
                    open(page)
                }
            }
            guard let self, self.isCurrent(token, for: engine) else { return }
            self.setState(self.state(for: engine).streamEnded(), for: engine)
            self.attempts[engine] = nil
        }
        attempts[engine] = Attempt(token: token, task: task)
        lastEngineCall[engine] = task
    }

    /// The user's `Cancel` — or the step leaving the screen with an attempt
    /// under way. Does nothing when nothing is under way. The card says
    /// cancelled at once; the engine is asked once the attempt's own start
    /// has returned, so the cancel lands on that attempt and no other. An
    /// attempt that was cancelled before its start was sent never sends one,
    /// and the engine's cancel then finds nothing to cancel.
    public func cancel(_ engine: EngineID, cancel: @escaping Cancel) {
        guard let next = state(for: engine).cancelledByUser() else { return }
        stopListening(engine)
        setState(next, for: engine)
        let before = lastEngineCall[engine]
        lastEngineCall[engine] = Task {
            await before?.value
            await cancel()
        }
    }

    /// Call as a status check begins — before the engine is asked — and hand
    /// what it answered to `observe(_:from:for:)`.
    public func beginStatusCheck() -> StatusCheck {
        checksBegun += 1
        return StatusCheck(number: checksBegun)
    }

    /// The engine's status, from the check `check` began. Ready ends the
    /// sign-in — whatever the attempt last heard, it is over — and stops
    /// listening to it; a check begun after a completion that still finds
    /// no account fails it (`afterStatus(_:checkBegunSince:)`); nothing else
    /// moves it.
    public func observe(_ status: EngineStatus?, from check: StatusCheck, for engine: EngineID) {
        let current = state(for: engine)
        let begunSince = check.number > stateSince[engine, default: 0]
        let next = current.afterStatus(status, checkBegunSince: begunSince)
        guard next != current else { return }
        stopListening(engine)
        setState(next, for: engine)
    }

    // MARK: - Attempts

    private func setState(_ state: EngineSetup.DeviceCodeState, for engine: EngineID) {
        guard state != self.state(for: engine) else { return }
        states[engine] = state
        stateSince[engine] = checksBegun
    }

    private func isCurrent(_ token: Int, for engine: EngineID) -> Bool {
        attempts[engine]?.token == token
    }

    /// Ends the current attempt's claim on the state: from here on nothing it
    /// reports is applied, and its task stops waiting for more.
    private func stopListening(_ engine: EngineID) {
        attempts[engine]?.task.cancel()
        attempts[engine] = nil
    }

    // MARK: - For tests

    /// The current attempt's task, so a test can wait for its report to end.
    func currentAttempt(for engine: EngineID) -> Task<Void, Never>? {
        attempts[engine]?.task
    }
}
