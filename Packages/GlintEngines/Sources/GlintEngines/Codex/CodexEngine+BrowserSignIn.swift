//  CodexEngine+BrowserSignIn.swift — Codex's own browser sign-in (PLAN §4.4,
//  THREAT-MODEL T6; the owner's decision of 2026-11-29).
//
//  ChatGPT refused the device code on the owner's account until device-code
//  sign-in is switched on in its security settings, so every user would have
//  met that wall: Glint starts Codex's browser sign-in first now, the one
//  `codex login` and the Codex app use, and keeps the device code as the
//  fallback. It runs on the device code's lifetime and ordering
//  (`beginSignIn`, `CodexEngine+Control.swift`): one attempt at a time, on the
//  control process, which it keeps alive until it completes, is cancelled or
//  times out (`Configuration.browserSignInTimeout`).
//
//  `account/login/start {type: "chatgpt"}` answers `{type, loginId, authUrl}`;
//  the page is checked (`BrowserSignInPage.validated`: https, the device-code
//  page's allow-list, no user, password or port, a `redirect_uri` and every
//  one loopback, no `request` or `request_uri`)
//  before it is yielded for the card to open; Codex itself receives the
//  browser's result on this Mac and sends `account/login/completed`, which the
//  device code's handler reads (`signInCompleted`). **Nothing of the page,
//  the `loginId` or any query value is logged** — a refused page's host alone,
//  through `CodexProtocol.loggableRefusedHost` — and nothing is copied or
//  stored (`CodexRedactionTests`).

import Foundation
import GlintCore

extension CodexEngine {
    /// Codex's answer to a browser sign-in's start, for attempt `id` —
    /// still the stored attempt (`beginSignIn` has checked). A start Codex
    /// refused, or answered in another shape, ends `.notStarted`; a page
    /// that fails its check ends `.rejectedPage(host:)` and is cancelled on
    /// Codex's side, never yielded; a page that passes is yielded once, and
    /// the wait for the browser begins.
    func browserSignInStarted(_ outcome: JSONRPCOutcome, id: Int, session: Session) async {
        guard case let .success(answer) = outcome, answer["type"]?.stringValue == "chatgpt",
              let loginID = answer.text("loginId"), let authURL = answer.text("authUrl")
        else {
            // By its shape only: a refusal's message can echo anything
            // (`CodexProtocol.shape`). 0.172.0's strings hold `ChatGPT login
            // is disabled. Use API key login instead.`, a policy's refusal.
            EngineLog.codex.error("""
            the browser sign-in was not started: \(CodexProtocol.shape(of: outcome), privacy: .public)
            """)
            if case let .success(answer) = outcome, let stray = answer.text("loginId") {
                cancelledLogins.insert(stray)
                endSignIn(id, with: .notStarted)
                await cancelLogin(stray, on: session)
                return
            }
            endSignIn(id, with: .notStarted)
            return
        }
        signIn?.loginID = loginID
        switch BrowserSignInPage.validated(authURL: authURL) {
        case let .success(page):
            signIn?.continuation.yield(.browserPage(page))
            EngineLog.codex.notice("a browser sign-in is waiting for the user")
            signIn?.deadline = browserSignInDeadline(id)
            if let early = signIn?.early {
                signIn?.early = nil
                signInCompleted(early, generation: session.generation)
            }
        case let .failure(rejection):
            // Never yielded: an off-list page, or one that would send its
            // result off this Mac, is neither shown nor opened. The reason
            // names no part of the link (`Rejection`); the host is named only
            // when it is off the list and holds nothing of the link's query
            // values or the login's id (`refusedHost`) — the owner's sign-in
            // reads it from here, whole, to widen the allow-list.
            let host = BrowserSignInPage.refusedHost(authURL: authURL, loginID: loginID)
            EngineLog.codex.error("""
            refused a browser sign-in page: \(String(describing: rejection), privacy: .public), \
            host \(CodexProtocol.loggableRefusedHost(host), privacy: .public)
            """)
            endSignIn(id, with: .rejectedPage(host: host))
            cancelledLogins.insert(loginID)
            await cancelLogin(loginID, on: session)
        }
    }

    /// The wait for the browser: after `browserSignInTimeout`, attempt `id`
    /// — if it is still the one under way — ends `.timedOut`, and Codex is
    /// told to cancel it, which closes its loopback listener. `endSignIn`
    /// cancels this for every other ending.
    private func browserSignInDeadline(_ id: Int) -> Task<Void, Never> {
        let wait = configuration.browserSignInTimeout
        return Task { [weak self] in
            do {
                try await Task.sleep(for: wait)
            } catch {
                return
            }
            await self?.browserSignInTimedOut(id)
        }
    }

    private func browserSignInTimedOut(_ id: Int) async {
        guard let attempt = signIn, attempt.id == id, attempt.method == .browser else { return }
        EngineLog.codex.notice("a browser sign-in waited its whole timeout; cancelling it")
        // This runs in the deadline's own task: `endSignIn` must not cancel
        // it, or the cancel below would never be written.
        signIn?.deadline = nil
        endSignIn(id, with: .timedOut)
        guard let loginID = attempt.loginID else { return }
        cancelledLogins.insert(loginID)
        if let session, session.generation == attempt.generation {
            await cancelLogin(loginID, on: session)
        }
    }

    /// The sign-in's kind as the log names it: a constant word, never
    /// anything of the attempt's.
    static func logName(_ method: SignInMethod) -> String {
        switch method {
        case .browser: "browser"
        case .deviceCode: "device-code"
        }
    }
}
