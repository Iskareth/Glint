//  CodexEngine+Control.swift — what the engine asks Codex outside a turn:
//  the status, the models, the meter and the sign-in.
//
//  Each is a read-only request or the sign-in's own, answered on the live
//  process when there is one — beside a turn, which none of them disturbs —
//  and otherwise on a process spawned for the purpose, on the chain, which
//  goes again once nothing has used it for `controlIdleTeardown`. The meter
//  never spawns one (`refreshUsage`).
//
//  **The sign-in's page, code and id are never logged, in any form**
//  (THREAT-MODEL T6). They live in the `SignInAttempt` and in the challenge
//  the card shows or the page it opens, whose every textual form is redacted
//  (`SignIn.swift`, `BrowserSignIn.swift`); a test scans this folder's log
//  calls for them (`CodexRedactionTests`). The browser sign-in's own steps are
//  `CodexEngine+BrowserSignIn.swift`.

import Foundation
import GlintCore

extension CodexEngine {
    // MARK: - Status (G3)

    /// `account/read` through Codex itself — never `auth.json`, a keychain
    /// item or a token (G3, PLAN §5): not installed, not signed in, or ready
    /// with the account's email and plan. An account that is not a ChatGPT
    /// subscription is reported as a problem, never as ready: Glint never
    /// bills per token.
    public func status() async -> EngineStatus {
        if case let .failure(failure) = await locator.locate(.codex) { return failure.engineStatus }
        let session: Session
        switch await controlSession() {
        case let .success(live): session = live
        case let .failure(error):
            switch error.kind {
            case .notInstalled: return .notInstalled
            case .notSignedIn: return .notSignedIn
            default: return .error(error.message)
            }
        }
        let outcome = await session.connection.call(CodexProtocol.Method.accountRead,
                                                    params: CodexProtocol.accountRead,
                                                    timeout: configuration.statusTimeout)
        scheduleControlTeardown(session)
        guard case let .success(answer) = outcome else { return .error("Codex did not answer its account check.") }
        switch CodexPreflight.account(answer) {
        case let .signedIn(account): return .ready(account)
        case .notSignedIn: return .notSignedIn
        case let .notSubscription(type): return .error(CodexPreflight.notSubscriptionMessage(type))
        case .unreadable: return .error("Codex answered its account check in a shape Glint cannot read.")
        }
    }

    /// The live process if it has passed, else one spawned for control on
    /// the chain — never two at once. Within `refusalHold` of a refusal,
    /// none: the refusal is the answer, and it is what the last process said
    /// (`ensureControl`). After it, the new process hears the refusal again
    /// or lifts it, the thread's checks included (`recheckRefusal`).
    ///
    /// While a refusal stands, a live process is not taken as it is: it is
    /// one whose re-check stopped at a signed-out account, and a sign-in on
    /// it since — Glint's own card signs in on it — made the status read
    /// `.ready` from it while every turn was still refused (the third M4
    /// review). It is re-checked on the chain first, which while still
    /// signed out costs the account alone.
    ///
    /// A control process is checked only as far as these need (XR-17):
    /// `codexHome` and the managed policy. Its server and thread checks are
    /// a thread's, which runs them all before it is used for anything else.
    /// So a sign-in (`forSignIn`) neither waits out a refusal's hold nor
    /// re-checks it: Codex's own device-code flow carries nothing of the
    /// user's, and a Codex whose thread checks refuse — 0.172.0's flags
    /// before the learn, OWNER-CHECKS 703 — can still be signed in. The
    /// status still re-checks, so it never reads `.ready` while every turn is
    /// refused.
    func controlSession(forSignIn: Bool = false) async -> Result<Session, EngineError> {
        if core.refusal == nil || forSignIn, let session, session.process.isRunning, session.answersControl {
            return .success(session)
        }
        let stopEpoch = core.epoch
        let failure = FailureBox()
        await chain { await self.ensureControl(epoch: stopEpoch, forSignIn: forSignIn, failure: failure) }.value
        // A re-check that stopped at a signed-out account leaves a process
        // the account can be read from; any other failure is the answer.
        if let error = failure.error, error.kind != .notSignedIn { return .failure(error) }
        if let session, session.process.isRunning, session.answersControl { return .success(session) }
        return .failure(failure.error ?? EngineError(kind: .processDied, message: "Codex could not be started."))
    }

    /// The refusal, while it is recent enough to answer with
    /// (`Configuration.refusalHold`).
    private var heldRefusal: EngineError? {
        guard let refusal = core.refusal, let refusedAt,
              configuration.now() < refusedAt.advanced(by: configuration.refusalHold)
        else { return nil }
        return refusal
    }

    private func ensureControl(epoch stopEpoch: Int, forSignIn: Bool, failure: FailureBox) async {
        // Read on the chain, not before it: a poll queued behind the spawn
        // that refused must not spawn another (CLAUDE.md pattern 5).
        let live = session.map { $0.process.isRunning && $0.answersControl } ?? false
        if !live, !forSignIn, let held = heldRefusal {
            failure.error = held
            return
        }
        do {
            let session = try await ensureProcess(.control, epoch: stopEpoch)
            if !forSignIn, let refusal = core.refusal, session.thread == nil, signIn?.generation == session.generation {
                // A sign-in runs on this process: a re-check could end it
                // under the user. The refusal is the answer until it is over.
                failure.error = refusal
                return
            }
            if !forSignIn, core.refusal != nil, session.thread == nil {
                try await recheckRefusal(on: session, epoch: stopEpoch)
            }
        } catch let error as EngineError {
            failure.error = error
        } catch {
            failure.error = EngineError(kind: .processDied, message: String(describing: error))
        }
    }

    /// A refusal stands and its hold has run out: whatever refused is asked
    /// again — the server's checks, which a control spawn never runs
    /// (XR-17), and the thread's: most refusals are a thread's — a
    /// default-on feature in a Homebrew-updated Codex, an MCP server, an
    /// app, what `thread/start` reports — so without this the status read
    /// `.ready` once the hold ran out while every turn was still refused
    /// (the M4 review). A thread that passes lifts the refusal and is
    /// dropped: the next turn starts its own, with every check run again.
    /// One that fails refuses again, which ends the process and starts a new
    /// hold — one spawn per hold, as before. Nothing of the user's is sent:
    /// `thread/start` carries Glint's own system prompt. The account comes
    /// after the thread's checks (XR-22): signed out, the refusal is lifted
    /// all the same — every safety check passed — and the status reads
    /// signed out.
    private func recheckRefusal(on session: Session, epoch stopEpoch: Int) async throws {
        EngineLog.codex.notice("a refusal's hold is over: checking a thread on the control codex again")
        let checked = try await startThreadLearning(on: session, system: PromptBuilder.systemPrompt(), model: warmModel,
                                                    epoch: stopEpoch)
        await dropThread(of: checked)
    }

    // MARK: - Models

    /// `model/list`, every page, hidden models dropped; kept until the
    /// account changes, and read again on every spawn's first thread (MD-2).
    /// Listed before any sign-in (ENGINES §4.8).
    public func listModels() async -> [ModelInfo] {
        if let models { return models.map(\.info) }
        guard case let .success(session) = await controlSession() else { return [] }
        await loadModels(on: session)
        scheduleControlTeardown(session)
        return (models ?? []).map(\.info)
    }

    func loadModels(on session: Session) async {
        // Once per process, answered or not (MD-2): a list that will not come
        // leaves the last one read, or none.
        session.modelsRead = true
        var collected: [CodexModel] = []
        var listed = 0
        var cursor: String?
        var pages = 0
        repeat {
            let asked = ContinuousClock.now
            let outcome = await session.connection.call(CodexProtocol.Method.modelList,
                                                        params: CodexProtocol.modelList(cursor: cursor),
                                                        timeout: configuration.requestTimeout)
            // Against `requestTimeout` (ENGINES §4.9 item 6).
            EngineLog.codex.notice("""
            model/list on pid \(session.process.processIdentifier, privacy: .public): \
            \(CodexProtocol.shape(of: outcome), privacy: .public) after \
            \(EngineLog.milliseconds(since: asked), privacy: .public) ms
            """)
            guard case let .success(page) = outcome, let data = page["data"]?.arrayValue else {
                EngineLog.codex.error("model/list was not answered; the models stay unknown")
                return
            }
            listed += data.count
            collected += data.compactMap(CodexModel.init)
            cursor = page.text("nextCursor")
            pages += 1
        } while cursor != nil && pages < 20
        // Models listed and none readable is a shape Glint does not know, not
        // an empty list (R7): read as empty, the model the user chose would
        // be dropped for Codex's default (`CodexModel.substitute`). The list
        // is left as it was, like one that was not answered.
        guard listed == 0 || !collected.isEmpty else {
            EngineLog.codex.error("""
            model/list listed \(listed, privacy: .public) models in a shape Glint cannot read; the models stay unknown
            """)
            return
        }
        models = collected.filter { !$0.hidden }
    }

    // MARK: - The meter (PLAN §7 M4)

    /// `account/rateLimits/read` on a process that is already running —
    /// never one spawned for the meter. The answer replaces the meter's last
    /// figures (`CodexUsage`).
    public func refreshUsage() async {
        guard let session, session.process.isRunning, session.answersControl else { return }
        let outcome = await session.connection.call(CodexProtocol.Method.rateLimitsRead,
                                                    params: CodexProtocol.rateLimitsRead,
                                                    timeout: configuration.requestTimeout)
        guard case let .success(answer) = outcome else { return }
        guard rateLimits.read(answer) else {
            EngineLog.codex.error("account/rateLimits/read was answered in a shape Glint cannot read")
            return
        }
        usage.publish(rateLimits.snapshot(observedAt: Date()))
    }

    // MARK: - Sign-in (PLAN §4.4, THREAT-MODEL T6)

    struct SignInAttempt {
        let id: Int
        /// The browser sign-in or the device code.
        let method: SignInMethod
        /// The process it runs in; its end ends the attempt.
        let generation: Int
        /// The server's id for it — never logged.
        var loginID: String?
        /// The code shown, so a provider's message that repeats it is not
        /// passed on.
        var userCode: String?
        /// An `account/login/completed` read before Codex's answer to the
        /// start: held until that answer says which login this is.
        var early: JSONValue?
        let continuation: AsyncStream<SignInEvent>.Continuation
        /// A browser sign-in's wait for the browser
        /// (`Configuration.browserSignInTimeout`); cancelled as it ends.
        var deadline: Task<Void, Never>?
    }

    /// Codex's own sign-in, `account/login/start`: `.browser` — `{type:
    /// "chatgpt"}`, the one `codex login` uses, first since 2026-11-29 —
    /// whose page is checked before it is yielded to be opened (https, a
    /// host on the allow-list, a loopback `redirect_uri`;
    /// `BrowserSignInPage`, `browserSignInStarted`); or `.deviceCode` —
    /// `{type: "chatgptDeviceCode"}`, the fallback — whose page is checked
    /// before it is shown (https, a host on the allow-list;
    /// `DeviceCodeChallenge`). Then the stream waits for
    /// `account/login/completed`. Returns once Codex has answered the start,
    /// so a cancel that follows always names this attempt
    /// (`DeviceCodeSignIn`'s ordering, GlintUI). One attempt at a time,
    /// whichever the method: a new one cancels the old, so a code asked for
    /// beside a waiting browser sign-in ends that one on Codex's side too.
    ///
    /// "New" is the order of the calls, not of their answers. The id is taken
    /// before the first suspension, and every later `beginSignIn` or
    /// `cancelSignIn` moves `signInCounter` on, so a call that is still
    /// waiting for its process when a later one arrives ends `.cancelled`
    /// instead of storing an attempt over the later one's — which left its
    /// own stream open forever, never yielding and never ending (two callers
    /// at once, reproduced in `twoAtOnce`; CLAUDE.md pattern 5).
    public func beginSignIn(_ method: SignInMethod) async -> AsyncStream<SignInEvent> {
        signInCounter += 1
        let id = signInCounter
        let (stream, continuation) = AsyncStream<SignInEvent>.makeStream()
        continuation.onTermination = { [weak self] termination in
            // The card dropped the stream: a cancel, as far as Codex goes.
            guard case .cancelled = termination else { return }
            Task { await self?.signInAbandoned(id) }
        }
        await cancelStoredSignIn()
        let session: Session
        switch await controlSession(forSignIn: true) {
        case let .success(live): session = live
        case .failure:
            continuation.yield(signInCounter == id ? .failed("Codex could not be started to sign in.") : .cancelled)
            continuation.finish()
            return stream
        }
        // Read again after the waits: a later call, or a cancel, while this
        // one waited for its process supersedes it.
        guard signInCounter == id else {
            continuation.yield(.cancelled)
            continuation.finish()
            return stream
        }
        signIn = SignInAttempt(id: id, method: method, generation: session.generation, loginID: nil, userCode: nil,
                               continuation: continuation)
        let outcome = await session.connection.call(CodexProtocol.Method.loginStart,
                                                    params: CodexProtocol.loginStart(method),
                                                    timeout: configuration.requestTimeout)
        guard signIn?.id == id else {
            // Cancelled, superseded or ended while Codex answered: the login
            // it started is not left waiting on the server.
            if case let .success(answer) = outcome, let loginID = answer.text("loginId") {
                cancelledLogins.insert(loginID)
                await cancelLogin(loginID, on: session)
            }
            return stream
        }
        if method == .browser {
            await browserSignInStarted(outcome, id: id, session: session)
            return stream
        }
        guard case let .success(answer) = outcome, answer["type"]?.stringValue == "chatgptDeviceCode",
              let loginID = answer.text("loginId"), let page = answer.text("verificationUrl"),
              let code = answer.text("userCode")
        else {
            endSignIn(id, with: .failed("Codex did not start the sign-in."))
            return stream
        }
        signIn?.loginID = loginID
        signIn?.userCode = code
        switch DeviceCodeChallenge.validated(verificationURL: page, userCode: code) {
        case let .success(challenge):
            continuation.yield(.challenge(challenge))
            EngineLog.codex.notice("a device-code sign-in is waiting for the user")
            if let early = signIn?.early {
                signIn?.early = nil
                signInCompleted(early, generation: session.generation)
            }
        case let .failure(rejection):
            // Never yielded as a challenge: an off-list page is neither shown
            // nor opened. The reason names no page and no code (`Rejection`);
            // the host is named only when it is why and holds nothing of the
            // code (`refusedHost`) — the owner's sign-in reads it from here,
            // whole, to widen the allow-list (OWNER-CHECKS item 27).
            let host = DeviceCodeChallenge.refusedHost(verificationURL: page, userCode: code)
            EngineLog.codex.error("""
            refused a device-code challenge: \(String(describing: rejection), privacy: .public), \
            host \(CodexProtocol.loggableRefusedHost(host), privacy: .public)
            """)
            endSignIn(id, with: .rejectedPage(host: host))
            cancelledLogins.insert(loginID)
            await cancelLogin(loginID, on: session)
        }
        return stream
    }

    /// The sign-in under way ends `.cancelled`, and Codex is told
    /// (`account/login/cancel`) — and so does one still waiting for its
    /// process, which the moved counter tells, when it resumes, that it was
    /// cancelled (`beginSignIn`). Harmless when there is none.
    public func cancelSignIn() async {
        signInCounter += 1
        await cancelStoredSignIn()
    }

    /// The stored attempt, if any, ends `.cancelled`, and Codex is told.
    private func cancelStoredSignIn() async {
        guard let attempt = signIn else { return }
        endSignIn(attempt.id, with: .cancelled)
        guard let loginID = attempt.loginID else { return }
        cancelledLogins.insert(loginID)
        if let session, session.generation == attempt.generation {
            await cancelLogin(loginID, on: session)
        }
    }

    /// Only the stored attempt, and only if it is still `id`: the counter is
    /// left alone, so a newer call cannot be cancelled by an older stream.
    private func signInAbandoned(_ id: Int) async {
        guard signIn?.id == id else { return }
        await cancelStoredSignIn()
    }

    func cancelLogin(_ loginID: String, on session: Session) async {
        let outcome = await session.connection.call(CodexProtocol.Method.loginCancel,
                                                    params: CodexProtocol.loginCancel(loginID: loginID),
                                                    timeout: configuration.requestTimeout)
        if case .failure = outcome {
            EngineLog.codex.notice("a sign-in's cancel was not answered")
        }
    }

    /// `account/login/completed` for the attempt under way — matched by its
    /// id where both name one; one Glint cancelled is ignored. Codex has
    /// stored the sign-in by now; whether the engine is signed in is still
    /// `status()`'s to say.
    ///
    /// The answer to the start and this notification are read in that order
    /// or the other, and resume here in no fixed order (CLAUDE.md pattern
    /// 5): one that comes before the start is answered is held for it — it
    /// once ended the attempt before its challenge was shown, and the
    /// answer that followed then cancelled a login that was already over
    /// (`completionBeforeTheAnswer`, reproduced first).
    func signInCompleted(_ params: JSONValue, generation: Int) {
        guard let attempt = signIn, attempt.generation == generation else { return }
        let loginID = params.text("loginId")
        if let loginID, cancelledLogins.contains(loginID) { return }
        guard let known = attempt.loginID else {
            signIn?.early = params
            return
        }
        if let loginID, known != loginID { return }
        let kind = Self.logName(attempt.method)
        if params["success"]?.boolValue == true {
            // The account, and so its models, may have changed: they are read
            // again before this process's next first turn (MD-2), as after
            // `account/updated`, or that turn would go with no list — no
            // effort, no substitution and no image check.
            models = nil
            if let session, session.generation == generation { session.modelsRead = false }
            EngineLog.codex.notice("the \(kind, privacy: .public) sign-in completed")
            endSignIn(attempt.id, with: .completed)
            Task { await self.confirmSignIn(generation: generation) }
        } else {
            EngineLog.codex.notice("the \(kind, privacy: .public) sign-in did not complete")
            endSignIn(attempt.id, with: .failed(Self.signInFailure(params.text("error"), code: attempt.userCode)))
        }
    }

    /// After a completed sign-in, `account/read` — the question `status()`
    /// asks next — so the log says whether it took: by account type and
    /// plan, never the email. The card learns it from `status()`; a
    /// completion the status does not confirm is the card's to handle
    /// (`DeviceCodeSignIn`, GlintUI).
    private func confirmSignIn(generation: Int) async {
        guard let session, session.generation == generation else { return }
        let outcome = await session.connection.call(CodexProtocol.Method.accountRead,
                                                    params: CodexProtocol.accountRead,
                                                    timeout: configuration.statusTimeout)
        guard case let .success(answer) = outcome else {
            EngineLog.codex.notice("account/read after the sign-in was not answered")
            return
        }
        switch CodexPreflight.account(answer) {
        case let .signedIn(account):
            EngineLog.codex.notice("signed in with a ChatGPT account (plan \(account.plan ?? "?", privacy: .private))")
        case .notSignedIn:
            EngineLog.codex.error("the sign-in completed, but Codex reports no account")
        case let .notSubscription(type):
            EngineLog.codex.error("the sign-in completed with a \(Self.named(type), privacy: .public) account, which Glint does not use")
        case .unreadable:
            EngineLog.codex.error("account/read after the sign-in was answered in a shape Glint cannot read")
        }
    }

    /// Ends attempt `id` with `event`, once.
    func endSignIn(_ id: Int, with event: SignInEvent) {
        guard let attempt = signIn, attempt.id == id else { return }
        signIn = nil
        attempt.deadline?.cancel()
        attempt.continuation.yield(event)
        attempt.continuation.finish()
        if let session, session.generation == attempt.generation { scheduleControlTeardown(session) }
    }

    /// The provider's reason, when it is a short sentence that repeats
    /// neither the code nor a link; empty otherwise, which the card draws as
    /// its own `Sign-in didn't finish.` (DESIGN §9.5) — the engine has no
    /// sentence of its own to put there. `SignInEvent.failed` never carries a
    /// code or a URL.
    static func signInFailure(_ reason: String?, code: String?) -> String {
        let fallback = ""
        guard let reason, !reason.isEmpty, reason.count <= 200, !reason.contains("://"),
              !reason.lowercased().contains("www.")
        else { return fallback }
        if let code, !code.isEmpty, reason.contains(code) { return fallback }
        return reason
    }
}

/// One control op's failure, handed back from the chain.
final class FailureBox: @unchecked Sendable {
    private let lock = NSLock()
    private var stored: EngineError?

    var error: EngineError? {
        get { lock.withLock { stored } }
        set { lock.withLock { stored = newValue } }
    }
}
