//  EngineSetup+DeviceCode.swift — the Connect panel of an engine that signs
//  in inside Glint (`SetupGuide.Connect.inApp`; PLAN §4.4, §11;
//  THREAT-MODEL T6, A3).
//
//  Codex runs on an isolated home that no Terminal command signs in, so its
//  engine signs in through the official `codex app-server` — since
//  2026-11-29 its **browser sign-in first** (the owner's decision, after
//  ChatGPT refused the device code on his account until device-code sign-in
//  was switched on in its security settings), and the device code as the
//  fallback. The names here are the device code's, which came first; the
//  state, the panel and the runner hold both.
//
//  * **The browser sign-in**: the user presses `Sign in to ChatGPT` — here,
//    or the menu's `Sign in to ChatGPT…` — and the page Codex returned opens
//    in their browser, once, as the answer to that press
//    (`pageToOpen(from:to:)`, `DeviceCodeSignIn.requestBrowser`); Codex
//    receives the result on this Mac. While it waits the card says to finish
//    in the browser and offers `Open the page again` and `Cancel`, and under
//    them, quietly, `Sign in with a code instead`. The page is never drawn as
//    text, copied or logged.
//  * **The device code**: a verification page and a one-time code, both
//    shown. The user opens the page **by clicking** (never automatically:
//    Glint does not drive the browser, PLAN §11), enters the code there and
//    finishes in their browser.
//
//  The binary performs and stores the auth; Glint never sees a password or a
//  token, and learns the outcome from the engine's `status()` like any other.
//
//  Three things here are not obvious and are tested in `DeviceCodeSetupTests`
//  and `BrowserSignInSetupTests`:
//
//  * **A challenge or a page is checked again before it is shown or
//    opened.** The engine runs `DeviceCodeChallenge.rejection` or
//    `BrowserSignInPage.rejection` before it yields one; the card runs it
//    too, so a page off the allow-list can never reach the screen — or the
//    browser — whichever caller forgot.
//  * **Only a live attempt listens.** Events are applied while a code is
//    being fetched or is on screen; a late one from an attempt the user
//    already cancelled changes nothing (`receiving(_:)`).
//  * **No expiry is reported** (the 0.155.1 schema has none, ENGINES §4.8),
//    so the card never counts one down: it says what to do if the page calls
//    the code expired, and offers a new code after a failure or a cancel.
//
//  Every word is here, recorded in DESIGN §9.5, so the card holds no literal.

import Foundation
import GlintCore

public extension EngineSetup {
    // MARK: - Where the sign-in is

    /// One in-app sign-in, browser or device code, from the user's first
    /// click to its end. The card is drawn from this and the engine's status;
    /// `DeviceCodeSignIn` keeps one per engine and moves it.
    enum DeviceCodeState: Sendable, Equatable {
        /// Nothing asked yet: the card offers the browser sign-in, and the
        /// code quietly beside it.
        case idle
        /// The engine is asking its server for a code.
        case requesting
        /// The page and the code are on screen; the user is finishing in the
        /// browser.
        case showing(DeviceCodeChallenge)
        /// The engine is starting the browser sign-in; its page opens when it
        /// arrives (`pageToOpen(from:to:)`).
        case openingBrowser
        /// The page is open in the user's browser; Codex waits for its
        /// result. Never drawn as text.
        case inBrowser(BrowserSignInPage)
        /// The provider said the sign-in finished; the status check will
        /// confirm it and turn the card ready.
        case completed
        /// A code's attempt ended without a sign-in, and says why in one
        /// sentence.
        case failed(String)
        /// A code's attempt was cancelled, by the user or the engine.
        case cancelled
        /// A browser sign-in ended without a sign-in, and says why in one
        /// sentence; the card offers it again, and the code.
        case browserFailed(String)
        /// A browser sign-in was cancelled, by the user or the engine.
        case browserCancelled

        /// A code is being fetched or is on screen, or a browser sign-in is
        /// starting or waiting.
        public var isUnderWay: Bool {
            switch self {
            case .requesting, .showing, .openingBrowser, .inBrowser: true
            case .idle, .completed, .failed, .cancelled, .browserFailed, .browserCancelled: false
            }
        }

        /// A browser sign-in is starting or waiting.
        public var isBrowserUnderWay: Bool {
            switch self {
            case .openingBrowser, .inBrowser: true
            default: false
            }
        }

        /// The sign-in still needs its card, open and checked, whichever
        /// engine is selected (`EngineChoice.cardIsOpen`, `paneChecks`; D45):
        /// while it is under way, and once the provider has said it finished
        /// — `completed` waits for a status check to confirm it, and that
        /// check is what turns the card ready (`afterStatus`). A card closed
        /// then would never be checked, and never turn ready.
        ///
        /// Not the process's rule: the engine's sign-in is over at
        /// `completed`, so `EngineChoice.retires` stays on `isUnderWay`. Nor
        /// the ended attempts': `failed` and `cancelled` keep nothing open by
        /// themselves — they outlive the visit, and a failure from an earlier
        /// one is not this one's to show. Requesting a code is the user asking
        /// about the engine (`AIState.ask`), so a failure keeps its card, and
        /// its `Get a new code`, for as long as the user stays on it.
        public var keepsItsCard: Bool {
            switch self {
            case .requesting, .showing, .openingBrowser, .inBrowser, .completed: true
            case .idle, .failed, .cancelled, .browserFailed, .browserCancelled: false
            }
        }

        /// The user asked for a code — `Sign in with a code instead`, or `Get
        /// a new code` after a code's failure or cancel. Also while a browser
        /// sign-in waits: the code is its way out, and the engine ends the
        /// browser's attempt as it starts the code's (one at a time). `nil`
        /// while a code is being fetched or is on screen (a second would put
        /// two live codes in play), while the browser sign-in is still
        /// starting, and while a completed one waits for the status check —
        /// which either confirms it or, if it still finds no account, fails it
        /// and so offers a new attempt (`afterStatus(_:checkBegunSince:)`).
        public func requested() -> DeviceCodeState? {
            switch self {
            case .idle, .failed, .cancelled, .browserFailed, .browserCancelled, .inBrowser: .requesting
            case .requesting, .showing, .openingBrowser, .completed: nil
            }
        }

        /// The user asked for the browser sign-in — `Sign in to ChatGPT` on
        /// the card, `Sign in with your browser instead` after a code's
        /// attempt, or the menu's `Sign in to ChatGPT…`. `nil` while any
        /// attempt is under way — the press would open a second page, or end a
        /// code the user is typing — and while a completed one waits for the
        /// status check.
        public func requestedBrowser() -> DeviceCodeState? {
            switch self {
            case .idle, .failed, .cancelled, .browserFailed, .browserCancelled: .openingBrowser
            case .requesting, .showing, .openingBrowser, .inBrowser, .completed: nil
            }
        }

        /// The user pressed Cancel, or the step left the screen with an
        /// attempt under way. `nil` when there is nothing to cancel.
        public func cancelledByUser() -> DeviceCodeState? {
            guard isUnderWay else { return nil }
            return isBrowserUnderWay ? .browserCancelled : .cancelled
        }

        /// The page to open when the state moves from `before` to `after`:
        /// the browser sign-in's page, the moment it arrives for an attempt
        /// the user started — the press that started it is what opens it —
        /// and only one that passes `BrowserSignInPage.rejection`. `nil` for
        /// every other move, so a page opens once per press, and a late one
        /// from an attempt already cancelled, superseded or ended never opens
        /// (`receiving(_:)` has dropped it).
        static func pageToOpen(from before: DeviceCodeState, to after: DeviceCodeState) -> BrowserSignInPage? {
            guard case .openingBrowser = before, case let .inBrowser(page) = after, page.rejection == nil
            else { return nil }
            return page
        }

        /// What the engine reported for the attempt under way. Anything that
        /// arrives when no attempt is under way is a late event from one that
        /// already ended, and changes nothing.
        ///
        /// A challenge is shown only while a code is being fetched, at most
        /// once, and only if it passes `DeviceCodeChallenge.rejection`; one
        /// that does not fails the attempt as a page the engine refused does
        /// (`refusedPageLine`) — never the path, the query or the code.
        ///
        /// The endings Glint knows the reason for arrive typed and are drawn
        /// in DESIGN §9.5's own words, never an engine's: a refused page, a
        /// stopped engine, and a failure that came with no reason (an empty
        /// `failed`, which `failureLine` draws as `Sign-in didn't finish.`).
        public func receiving(_ event: SignInEvent) -> DeviceCodeState {
            guard isUnderWay else { return self }
            if isBrowserUnderWay { return receivingInBrowser(event) }
            switch event {
            case let .challenge(challenge):
                guard case .requesting = self else { return self }
                guard challenge.rejection != nil else { return .showing(challenge) }
                return .failed(EngineSetup.refusedPageLine(host: challenge.refusedHost))
            case .completed: return .completed
            case let .failed(reason): return .failed(reason)
            case let .rejectedPage(host): return .failed(EngineSetup.refusedPageLine(host: host))
            case .stopped: return .failed(EngineSetup.signInStoppedSentence)
            case .cancelled: return .cancelled
            // A code's attempt opens no page; a start refused or a wait cut
            // short read as they do for the browser.
            case .browserPage: return self
            case .notStarted: return .failed(EngineSetup.notStartedSentence)
            case .timedOut: return .failed(EngineSetup.timedOutSentence)
            }
        }

        /// What the engine reported for a browser sign-in under way. Its page
        /// is taken while it starts, at most once, and only if it passes
        /// `BrowserSignInPage.rejection`; one that does not fails the attempt
        /// as a page the engine refused does (`refusedBrowserPageLine`). A
        /// code's challenge is not this attempt's, and changes nothing.
        private func receivingInBrowser(_ event: SignInEvent) -> DeviceCodeState {
            switch event {
            case let .browserPage(page):
                guard case .openingBrowser = self else { return self }
                guard page.rejection != nil else { return .inBrowser(page) }
                return .browserFailed(EngineSetup.refusedBrowserPageLine(host: page.refusedHost))
            case .challenge: return self
            case .completed: return .completed
            case let .failed(reason): return .browserFailed(reason)
            case let .rejectedPage(host): return .browserFailed(EngineSetup.refusedBrowserPageLine(host: host))
            case .stopped: return .browserFailed(EngineSetup.signInStoppedSentence)
            case .cancelled: return .browserCancelled
            case .notStarted: return .browserFailed(EngineSetup.notStartedSentence)
            case .timedOut: return .browserFailed(EngineSetup.timedOutSentence)
            }
        }

        /// The engine's report ended with no ending of its own — the process
        /// went, or the engine has no in-app sign-in at all. An attempt under
        /// way fails rather than waiting for ever on a code, or a browser,
        /// that is not coming.
        public func streamEnded() -> DeviceCodeState {
            guard isUnderWay else { return self }
            return isBrowserUnderWay ? .browserFailed(EngineSetup.signInStoppedSentence)
                : .failed(EngineSetup.signInStoppedSentence)
        }

        /// The engine's status, seen while this sign-in exists.
        /// `checkBegunSince` says whether the check that returned it began
        /// after this state was reached (`DeviceCodeSignIn.beginStatusCheck`).
        ///
        /// * Ready means the sign-in is over, whatever this attempt last heard
        ///   — and the next sign-out starts fresh, not on a stale "Signed in".
        /// * Not signed in, from a check begun after a completion, fails it:
        ///   the provider said done and the engine still finds no account (a
        ///   respawn, an auth write that failed, a sign-out between), and a
        ///   completion with no way out would hold "Checking the connection…"
        ///   until Glint quit (review 2026-10-05). It fails as a browser
        ///   sign-in does, whichever method completed: the card then offers
        ///   the browser again and the code (2026-11-29). A check begun
        ///   *before* the completion was asking about the world before it, and
        ///   is not evidence either way.
        /// * Anything else changes nothing: a check that failed must not take
        ///   a live code off the screen (`panel(guide:status:signIn:)`), and a
        ///   live attempt is not signed in yet by definition.
        public func afterStatus(_ status: EngineStatus?, checkBegunSince: Bool) -> DeviceCodeState {
            switch (self, status) {
            case (_, .ready): .idle
            case (.completed, .notSignedIn) where checkBegunSince: .browserFailed(EngineSetup.notConnectedSentence)
            default: self
            }
        }
    }

    // MARK: - When the step goes away

    /// Why Choose your AI stopped being on screen, as far as a sign-in under
    /// way is concerned.
    enum StepDeparture: Sendable, Equatable {
        /// Still open, but not visible: covered — by the browser the user
        /// just opened the sign-in page in, most of all — miniaturised, or on
        /// a Space the user left.
        case covered
        /// The user moved to another step of the window.
        case otherStep
        /// The window was closed.
        case windowClosed
    }

    /// Whether leaving the step this way cancels a sign-in under way
    /// (`DeviceCodeSignIn.cancel`, which does nothing when none is). Leaving
    /// the step or closing the window does: nothing would show the code any
    /// more, and a live code with no card is a credential nobody is watching
    /// (THREAT-MODEL A3). Being covered does **not** — the browser covering
    /// the window is the sign-in happening, and cancelling then would end
    /// every attempt at the moment the user went to finish it. The status
    /// poll pauses while covered (`nextCheck`) and checks at once on return.
    static func cancelsSignIn(_ departure: StepDeparture) -> Bool {
        switch departure {
        case .covered: false
        case .otherStep, .windowClosed: true
        }
    }

    /// Whether Choose your AI or Settings › AI going away cancels a sign-in
    /// under way, given the route the window shows now — read when the view
    /// disappears, after the window has moved. Not when that route is the
    /// other of the two: they draw the same card from the same sign-in, so
    /// nothing stops showing it. The menu's `Sign in to ChatGPT…` moves the
    /// window so once onboarding is completed and the window was on Choose
    /// your AI, and its browser sign-in, started on the new route, must not
    /// be ended by the old one's disappearing. Any other route is another
    /// step, and no route a closed window (`cancelsSignIn(_:)`).
    static func leavingCancelsSignIn(nowShowing route: CompanionRoute?) -> Bool {
        guard let route else { return cancelsSignIn(.windowClosed) }
        return route.section == .ai ? false : cancelsSignIn(.otherStep)
    }

    // MARK: - The menu's sign-in (D22, amended 2026-11-29)

    /// What the menu's `Sign in to {Engine}…` — `Engine ▸`'s and the
    /// headline's — starts once it has moved the window to the engine's
    /// setup: the browser sign-in, whose page then opens as the answer to
    /// that press, for an engine whose guide signs in inside Glint — and only
    /// when the route now on screen is the engine's card (Choose your AI or
    /// Settings › AI). `nil` otherwise: Claude's sign-in is a command in
    /// Terminal, which only the user runs, and a window still asking about
    /// unsaved changes has not moved (D32), so nothing starts behind the
    /// question; the item then only opens the window, as before.
    static func menuSignIn(guide: SetupGuide?, routeOnScreen: CompanionRoute?) -> SignInMethod? {
        guard guide?.connect == .inApp, routeOnScreen?.section == .ai else { return nil }
        return .browser
    }

    // MARK: - What the panel draws

    /// The quiet way to the device code under the browser sign-in: its
    /// button, and the sentence that says what it needs.
    struct CodeFallback: Sendable, Equatable {
        public let title: String
        public let note: String
    }

    /// The in-app sign-in on the Connect panel, as plain values.
    struct DeviceCodePanel: Sendable, Equatable {
        /// The state as drawn: a `showing` whose challenge, or an `inBrowser`
        /// whose page, fails `rejection` is drawn as the failure it is.
        public let state: DeviceCodeState
        /// The card's status line, where the sign-in has moved past §9.4's
        /// "You're not signed in": once the provider reports it done, the
        /// line above must not still say the opposite (review 2026-10-05).
        /// `nil` keeps the card's own.
        public let status: String?
        /// The card's instruction for this state.
        public let instruction: String?
        /// One line saying where the attempt is; `nil` before the first click,
        /// and once completed — the status line says it then.
        public let progress: String?
        /// The page and the code — while one is on screen, and only one that
        /// passed `DeviceCodeChallenge.rejection`.
        public let challenge: DeviceCodeChallenge?
        /// The page's address as drawn, beside `Open sign-in page`
        /// (`shownAddress(of:)`); with `challenge`, and only with it.
        public let address: String?
        /// The button that starts an attempt, where one is offered.
        public let requestTitle: String?
        /// Cancel is offered while the code is on screen.
        public let offersCancel: Bool
        /// Under the code: what to do when the page says it has expired.
        public let expiryHint: String?
        /// That this sign-in is Glint's own and leaves a Terminal one alone.
        public let separateSignInNote: String
        /// The browser sign-in's button (`Sign in to ChatGPT`), where an
        /// attempt can start: before the first click and after any attempt
        /// of its own ended.
        public var browserTitle: String? = nil
        /// The page a browser sign-in opened, while it waits: `Open the page
        /// again` reopens it, beside `Cancel`. Never drawn as text.
        public var browserPage: BrowserSignInPage? = nil
        /// Under a browser sign-in's failure: the sentence that offers it
        /// again, and the code.
        public var retryLine: String? = nil
        /// The quiet `Sign in with a code instead`, with its sentence,
        /// wherever the browser sign-in is offered or waits.
        public var codeFallback: CodeFallback? = nil
        /// The quiet way back to the browser sign-in after a code's attempt
        /// ended (`Sign in with your browser instead`).
        public var browserFallbackTitle: String? = nil
    }

    static func deviceCodePanel(_ state: DeviceCodeState, engine: EngineID) -> DeviceCodePanel {
        var drawn = state
        if case let .showing(challenge) = state, challenge.rejection != nil {
            drawn = .failed(refusedPageLine(host: challenge.refusedHost))
        }
        if case let .inBrowser(page) = state, page.rejection != nil {
            drawn = .browserFailed(refusedBrowserPageLine(host: page.refusedHost))
        }
        let note = separateSignInNote(engine)
        let fallback = CodeFallback(title: codeInsteadTitle, note: codeInsteadNote(engine))
        switch drawn {
        case .idle:
            return DeviceCodePanel(state: drawn, status: nil, instruction: browserInstruction(engine), progress: nil,
                                   challenge: nil, address: nil, requestTitle: nil, offersCancel: false,
                                   expiryHint: nil, separateSignInNote: note, browserTitle: browserSignInTitle(engine),
                                   codeFallback: fallback)
        case .openingBrowser:
            return DeviceCodePanel(state: drawn, status: nil, instruction: browserInstruction(engine),
                                   progress: openingPageLine, challenge: nil, address: nil, requestTitle: nil,
                                   offersCancel: false, expiryHint: nil, separateSignInNote: note)
        case let .inBrowser(page):
            // The progress line says it all — `Waiting for you to finish in
            // your browser…` — and the card fits its band without a second.
            return DeviceCodePanel(state: drawn, status: nil, instruction: nil, progress: waitingLine,
                                   challenge: nil, address: nil, requestTitle: nil, offersCancel: true,
                                   expiryHint: nil, separateSignInNote: note, browserPage: page,
                                   codeFallback: fallback)
        case let .browserFailed(reason):
            return DeviceCodePanel(state: drawn, status: nil, instruction: browserInstruction(engine),
                                   progress: failureLine(reason), challenge: nil, address: nil, requestTitle: nil,
                                   offersCancel: false, expiryHint: nil, separateSignInNote: note,
                                   browserTitle: browserSignInTitle(engine), retryLine: retryLine,
                                   codeFallback: fallback)
        case .browserCancelled:
            return DeviceCodePanel(state: drawn, status: nil, instruction: browserInstruction(engine),
                                   progress: cancelledLine, challenge: nil, address: nil, requestTitle: nil,
                                   offersCancel: false, expiryHint: nil, separateSignInNote: note,
                                   browserTitle: browserSignInTitle(engine), codeFallback: fallback)
        case .requesting:
            return DeviceCodePanel(state: drawn, status: nil, instruction: getCodeInstruction,
                                   progress: requestingLine, challenge: nil, address: nil, requestTitle: nil,
                                   offersCancel: false, expiryHint: nil, separateSignInNote: note)
        case let .showing(challenge):
            return DeviceCodePanel(state: drawn, status: nil, instruction: enterCodeInstruction,
                                   progress: waitingLine, challenge: challenge,
                                   address: shownAddress(of: challenge), requestTitle: nil, offersCancel: true,
                                   expiryHint: expiryHint, separateSignInNote: note)
        case .completed:
            return DeviceCodePanel(state: drawn, status: completedLine, instruction: nil, progress: nil,
                                   challenge: nil, address: nil, requestTitle: nil, offersCancel: false,
                                   expiryHint: nil, separateSignInNote: note)
        case let .failed(reason):
            return DeviceCodePanel(state: drawn, status: nil, instruction: getCodeInstruction,
                                   progress: failureLine(reason), challenge: nil, address: nil,
                                   requestTitle: getNewCodeTitle, offersCancel: false, expiryHint: nil,
                                   separateSignInNote: note, browserFallbackTitle: browserInsteadTitle)
        case .cancelled:
            return DeviceCodePanel(state: drawn, status: nil, instruction: getCodeInstruction,
                                   progress: cancelledLine, challenge: nil, address: nil,
                                   requestTitle: getNewCodeTitle, offersCancel: false, expiryHint: nil,
                                   separateSignInNote: note, browserFallbackTitle: browserInsteadTitle)
        }
    }

    /// The page's address as the card draws it: scheme, host and path —
    /// enough to check the host and to type it into another browser. Never
    /// the query or the fragment, which is where a link that carries the code
    /// puts it (RFC 8628 §3.3.1, `verification_uri_complete`): the address is
    /// selectable, a selection reaches the clipboard without the markers the
    /// code's own Copy carries (`codeClipboardMarkerTypes`), and the URL is
    /// credential material until redeemed (THREAT-MODEL A3). A path that holds
    /// the code is cut to the host for the same reason. The whole URL is
    /// still what `Open sign-in page` opens: the App opens the challenge's.
    static func shownAddress(of challenge: DeviceCodeChallenge) -> String {
        guard let components = URLComponents(url: challenge.verificationURL, resolvingAgainstBaseURL: false),
              let scheme = components.scheme, let host = components.host
        else { return "" }
        let origin = "\(scheme.lowercased())://\(host.lowercased())"
        let path = components.path
        guard path != "/", !path.isEmpty else { return origin }
        // Compared without case or punctuation, so `QWER7531` and
        // `qwer-7531` in a path are the code too.
        func letters(_ text: String) -> String {
            String(text.unicodeScalars.filter(CharacterSet.alphanumerics.contains)).lowercased()
        }
        let code = letters(challenge.userCode)
        return !code.isEmpty && letters(path).contains(code) ? origin : origin + path
    }

    // MARK: - Its words (DESIGN §9.5)

    static let getCodeInstruction = "Get a one-time code, then enter it on the sign-in page in your browser. "
        + "This card updates once you're signed in."
    static let enterCodeInstruction = "Open the sign-in page, enter the code and finish signing in there. "
        + "This card updates once you're signed in."

    /// After a code's failure or cancel. Before the first click the code is
    /// `codeInsteadTitle`, beside the browser sign-in (2026-11-29); `Get a
    /// sign-in code`, its title until then, is gone.
    static let getNewCodeTitle = "Get a new code"
    static let openSignInPageTitle = "Open sign-in page"
    static let cancelSignInTitle = "Cancel"

    static let requestingLine = "Getting a code…"
    static let waitingLine = "Waiting for you to finish in your browser…"
    static let completedLine = "Signed in. Checking the connection…"
    /// A check begun after the completion still found no account. Offered
    /// with `Get a new code`; the poll keeps checking, so a slow account
    /// still turns the card ready.
    static let notConnectedSentence = "The sign-in finished, but no account is connected yet."
    static let cancelledLine = "Sign-in cancelled."
    static let expiryHint = "If the page says the code has expired, cancel and get a new one."

    /// A challenge that fails `DeviceCodeChallenge.rejection`. It names
    /// neither the page nor the code: both are credentials, and this
    /// sentence can reach a log.
    static let untrustedPageSentence = "Glint didn't show a sign-in page it doesn't recognise."

    /// What follows it when the page's host is why it was refused: the host
    /// alone, so the user can say which host it was and the allow-list can
    /// be widened from that (ENGINES §5.2 Q2, OWNER-CHECKS item 27). A host is
    /// not a credential; one that holds the code is never named
    /// (`DeviceCodeChallenge.refusedHost`).
    static func refusedHostSentence(_ host: String) -> String {
        "The page was on \(host)."
    }

    /// A refused page's line: `untrustedPageSentence`, then the host when it
    /// is one `DeviceCodeChallenge.refusedHost` could have named — checked
    /// again here, whichever engine named it, as a challenge is — and the
    /// whole line fits `problemLimit`. The host is named whole or not at all:
    /// `failureLine` would cut a longer line mid-host, leaving neither the
    /// host the user is asked to report nor anything safe to show half of (a
    /// look-alike's first half is the allowed host). Room is 68 characters;
    /// a longer host is in the engine's log, whole (OWNER-CHECKS item 27).
    static func refusedPageLine(host: String?) -> String {
        guard let host, DeviceCodeChallenge.isNameableRefusedHost(host) else { return untrustedPageSentence }
        let line = untrustedPageSentence + " " + refusedHostSentence(host)
        return line.count <= problemLimit ? line : untrustedPageSentence
    }

    /// The engine stopped, or its report ended, before the sign-in did.
    static let signInStoppedSentence = "Sign-in stopped before it finished."
    /// The provider would not start the sign-in (`SignInEvent.notStarted`):
    /// never its own refusal, which can say anything.
    static let notStartedSentence = "Sign-in didn't start."
    /// Glint stopped waiting for the browser and cancelled the sign-in
    /// (`SignInEvent.timedOut`).
    static let timedOutSentence = "Sign-in timed out."

    // MARK: - The browser sign-in's words (DESIGN §9.5, 2026-11-29)

    /// The panel's instruction before the first click, and after an attempt
    /// ended. It names the provider in plain text, as the status line does.
    static func browserInstruction(_ engine: EngineID) -> String {
        "Sign in with your \(Copy.label(engine)) account in your browser. This card updates once you're signed in."
    }

    /// The button that starts the browser sign-in: the menu's item, without
    /// its ellipsis, because it acts in place (DESIGN §9.5).
    static func browserSignInTitle(_ engine: EngineID) -> String {
        "Sign in to \(Copy.label(engine))"
    }

    static let openingPageLine = "Opening the sign-in page…"
    static let reopenPageTitle = "Open the page again"
    /// Under a browser sign-in's failure.
    static let retryLine = "Try again, or sign in with a code instead."
    /// The quiet way to the device code.
    static let codeInsteadTitle = "Sign in with a code instead"
    /// What the code needs, which the owner's own account did not have on
    /// 2026-11-29.
    static func codeInsteadNote(_ engine: EngineID) -> String {
        "This needs device-code sign-in switched on in \(Copy.label(engine))'s security settings."
    }

    /// The quiet way back to the browser sign-in after a code's attempt.
    static let browserInsteadTitle = "Sign in with your browser instead"

    /// A browser page that fails `BrowserSignInPage.rejection`: not opened,
    /// and named as `refusedPageLine` names a shown one — never the link.
    static let untrustedBrowserPageSentence = "Glint didn't open a sign-in page it doesn't recognise."

    /// `refusedPageLine`'s rule, for a page Glint would have opened: the host
    /// whole or not at all, and only one `isNameableRefusedHost` allows.
    static func refusedBrowserPageLine(host: String?) -> String {
        guard let host, DeviceCodeChallenge.isNameableRefusedHost(host) else { return untrustedBrowserPageSentence }
        let line = untrustedBrowserPageSentence + " " + refusedHostSentence(host)
        return line.count <= problemLimit ? line : untrustedBrowserPageSentence
    }
    /// A failure that came with no words of its own.
    static let signInFailedFallback = "Sign-in didn't finish."

    /// Layout (b) gives Glint a home of its own (PLAN §4.4), so this sign-in
    /// is separate from any the user made in Terminal — in both directions,
    /// which is what a user who already signed in there needs to hear.
    static func separateSignInNote(_ engine: EngineID) -> String {
        "This sign-in is Glint's own, separate from any \(engine.displayName) you use in Terminal — "
            + "signing in here doesn't change that one."
    }

    /// A failure's first non-blank line, capped as a problem is
    /// (`problemSentence`): the provider's text is shown, never a stack of it.
    static func failureLine(_ reason: String) -> String {
        firstLine(of: reason) ?? signInFailedFallback
    }

    /// What VoiceOver calls the code's Copy button.
    static let copyCodeLabel = "Copy sign-in code"

    /// What VoiceOver reads for the code: a character at a time, because a
    /// code read as a word is a code the user cannot type.
    static func spokenCode(_ code: String) -> String {
        "Sign-in code: " + code.map(String.init).joined(separator: " ")
    }

    /// What the code's clipboard write must carry, besides Glint's source
    /// label (`org.nspasteboard.source`). The App performs the write — this
    /// package never touches the pasteboard (ARCHITECTURE §2.1 rule 4) — and
    /// these are its contract: **transient**, so a clipboard manager keeps no
    /// history of it, and **concealed**, so one that shows the clipboard does
    /// not show it. The code is a credential until it is redeemed
    /// (THREAT-MODEL A3). Unlike a setup command (`writeSourced`), which must
    /// stay for the user to paste into Terminal, the code is pasted into the
    /// browser at once and is worth nothing to keep.
    static let codeClipboardMarkerTypes = ["org.nspasteboard.TransientType", "org.nspasteboard.ConcealedType"]
}
