//  DeviceCodeSetupTests.swift — the Connect panel of an engine that signs in
//  inside Glint: its states, what each draws, and the words (PLAN §4.4;
//  THREAT-MODEL T6, A3; DESIGN §9.5).

import Foundation
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

typealias DeviceCodeState = EngineSetup.DeviceCodeState

/// Placeholder values in the shape the schema describes, on an allowed host.
let sampleChallenge = DeviceCodeChallenge(
    verificationURL: URL(string: "https://auth.openai.com/codex/device")!, userCode: "QWER-7531"
)
let otherChallenge = DeviceCodeChallenge(verificationURL: URL(string: "https://chatgpt.com/device")!,
                                         userCode: "ZXCV-2468")
/// One the allow-list refuses: a look-alike host.
let foreignChallenge = DeviceCodeChallenge(
    verificationURL: URL(string: "https://auth.openai.com.example.com/codex/device")!, userCode: "QWER-7531"
)

let codexLikeGuide = SetupGuide(
    install: [.init(caption: "With a package manager", text: "pkg install the-other-cli")],
    connect: .inApp,
    signInAssurance: "Sign-in happens in the provider's own flow, in your browser."
)

private let terminalGuide = SetupGuide(
    install: [.init(caption: "Official installer", text: "fetch-the-cli --official")],
    connect: .terminal(.init(caption: "Sign in", text: "the-cli auth login")),
    signInAssurance: "Sign-in happens in the provider's own flow."
)

private let everyState: [DeviceCodeState] = [
    .idle, .requesting, .showing(sampleChallenge), .completed, .failed("The code was not used."), .cancelled,
]

private let everyEvent: [SignInEvent] = [
    .challenge(otherChallenge), .completed, .failed("Nope."), .failed(""), .rejectedPage(host: "evil.example"),
    .rejectedPage(host: nil), .stopped, .cancelled,
]

private func card(
    _ signIn: DeviceCodeState,
    status: EngineStatus? = .notSignedIn,
    guide: SetupGuide = codexLikeGuide,
    simulated: Bool = false
) -> EngineSetup.Card {
    EngineSetup.card(for: .chatgpt, guide: guide, status: status, isSimulated: simulated, signIn: signIn)
}

private func panel(_ signIn: DeviceCodeState) throws -> EngineSetup.DeviceCodePanel {
    try #require(card(signIn).deviceCode)
}

// MARK: - The states

@Test func theFixturesAreWhatTheyClaim() {
    #expect(sampleChallenge.rejection == nil)
    #expect(otherChallenge.rejection == nil)
    #expect(foreignChallenge.rejection == .hostNotAllowed)
}

@Test func onlyIdleOrAnEndedAttemptCanAskForACode() {
    #expect(DeviceCodeState.idle.requested() == .requesting)
    #expect(DeviceCodeState.failed("x").requested() == .requesting)
    #expect(DeviceCodeState.cancelled.requested() == .requesting)
    // A second request while one is live would put two codes in play; once
    // one completed, the status check has the last word.
    #expect(DeviceCodeState.requesting.requested() == nil)
    #expect(DeviceCodeState.showing(sampleChallenge).requested() == nil)
    #expect(DeviceCodeState.completed.requested() == nil)
}

@Test func onlyAnAttemptUnderWayCanBeCancelled() {
    for state in everyState {
        let expected: DeviceCodeState? = state.isUnderWay ? .cancelled : nil
        #expect(state.cancelledByUser() == expected, "\(state)")
    }
    #expect(DeviceCodeState.requesting.isUnderWay)
    #expect(DeviceCodeState.showing(sampleChallenge).isUnderWay)
}

@Test func aChallengeIsShownWhileACodeIsBeingFetched() {
    #expect(DeviceCodeState.requesting.receiving(.challenge(sampleChallenge)) == .showing(sampleChallenge))
}

/// The engine checks before it yields; the state checks again, so a page off
/// the allow-list never reaches the card whichever caller forgot — and fails
/// the attempt as an engine's refusal does, naming the host that is why.
@Test func aChallengeOffTheAllowListFailsTheAttemptAndIsNeverShown() {
    let state = DeviceCodeState.requesting.receiving(.challenge(foreignChallenge))
    #expect(state == .failed("Glint didn't show a sign-in page it doesn't recognise. "
            + "The page was on auth.openai.com.example.com."))
    #expect(!EngineSetup.untrustedPageSentence.contains("example.com"))
    #expect(!EngineSetup.untrustedPageSentence.contains(foreignChallenge.userCode))
    guard case let .failed(line) = state else { return }
    #expect(!line.contains("codex/device") && !line.contains(foreignChallenge.userCode), "\(line)")
}

/// The endings the engine reports typed are drawn in DESIGN §9.5's own
/// words — never the engine's (M4 review, finding 9).
@Test func theTypedEndingsAreDrawnInDESIGNsWords() {
    for live in [DeviceCodeState.requesting, .showing(sampleChallenge)] {
        #expect(live.receiving(.rejectedPage(host: nil))
            == .failed("Glint didn't show a sign-in page it doesn't recognise."))
        #expect(live.receiving(.rejectedPage(host: "evil.example"))
            == .failed("Glint didn't show a sign-in page it doesn't recognise. The page was on evil.example."))
        #expect(live.receiving(.stopped) == .failed("Sign-in stopped before it finished."))
    }
}

/// The card checks a host it is handed as it checks a challenge: one that
/// could not have come from `DeviceCodeChallenge.refusedHost` — on the list,
/// not lowercase, not a plain name — is not drawn.
@Test func aRefusedPageNamesOnlyAHostThatCouldHaveBeenNamed() {
    for host in ["auth.openai.com", "chatgpt.com", "Evil.Example", "evil.example/codex/device?code=QWER-7531",
                 "evil example", ""] {
        #expect(EngineSetup.refusedPageLine(host: host) == EngineSetup.untrustedPageSentence, "\(host)")
    }
    #expect(EngineSetup.refusedPageLine(host: "evil.example")
        == EngineSetup.untrustedPageSentence + " " + EngineSetup.refusedHostSentence("evil.example"))
}

/// A host is named whole or not at all. `failureLine` caps a line at
/// `problemLimit`, so a host the line could not hold came out cut — `The
/// page was on aaaa….auth-lo…` — which is not the host the owner is asked to
/// report (OWNER-CHECKS item 27), and the half of a look-alike that reads as
/// an allowed host. Such a host leaves the first sentence alone, which item
/// 27 sends to the log, and the log names it whole (M4 re-review, finding 1).
@Test func aHostTheLineCannotHoldIsNotNamed() {
    let room = EngineSetup.problemLimit
        - (EngineSetup.untrustedPageSentence + " " + EngineSetup.refusedHostSentence("")).count
    let fits = String(repeating: "a", count: room - ".example.com".count) + ".example.com"
    let over = "a" + fits
    #expect(room == 68, "the room the doc comment and DESIGN §9.5 state")
    #expect(fits.count == room && DeviceCodeChallenge.isNameableRefusedHost(over))

    let named = EngineSetup.refusedPageLine(host: fits)
    #expect(named == EngineSetup.untrustedPageSentence + " " + EngineSetup.refusedHostSentence(fits))
    #expect(EngineSetup.failureLine(named) == named, "a line that names a host is never cut")
    #expect(EngineSetup.refusedPageLine(host: over) == EngineSetup.untrustedPageSentence)

    // As the card draws it, from the engine's ending and from a challenge
    // the card refuses itself.
    let reviewers = String(repeating: "a", count: 63) + ".auth-login.example" // 82 characters
    for host in [over, reviewers] {
        let ending = EngineSetup.deviceCodePanel(.requesting.receiving(.rejectedPage(host: host)), engine: .chatgpt)
        #expect(ending.progress == EngineSetup.untrustedPageSentence, "\(host.count)")
    }
    let page = URL(string: "https://\(over)/codex/device")
    #expect(page != nil)
    if let page {
        let refused = DeviceCodeChallenge(verificationURL: page, userCode: "QWER-7531")
        let panel = EngineSetup.deviceCodePanel(.requesting.receiving(.challenge(refused)), engine: .chatgpt)
        #expect(panel.progress == EngineSetup.untrustedPageSentence)
    }
    let fitting = EngineSetup.deviceCodePanel(.requesting.receiving(.rejectedPage(host: fits)), engine: .chatgpt)
    #expect(fitting.progress == named)
}

/// At most one challenge per attempt: a second never replaces the code the
/// user may already have typed half of.
@Test func aSecondChallengeDoesNotReplaceTheFirst() {
    let showing = DeviceCodeState.showing(sampleChallenge)
    #expect(showing.receiving(.challenge(otherChallenge)) == showing)
}

@Test func anAttemptUnderWayEndsAsTheEngineSays() {
    for live in [DeviceCodeState.requesting, .showing(sampleChallenge)] {
        #expect(live.receiving(.completed) == .completed)
        #expect(live.receiving(.failed("The code was not used.")) == .failed("The code was not used."))
        #expect(live.receiving(.failed("")) == .failed(""))
        #expect(live.receiving(.cancelled) == .cancelled)
    }
}

/// A late event from an attempt that already ended — the user cancelled, then
/// the server's answer arrived — changes nothing.
@Test func noEventMovesAnAttemptThatHasEnded() {
    for state in everyState where !state.isUnderWay {
        for event in everyEvent {
            #expect(state.receiving(event) == state, "\(state) moved on \(event)")
        }
    }
}

/// A report that ends with no ending of its own fails the attempt rather than
/// leaving "Getting a code…" on screen for ever.
@Test func anAttemptWhoseReportEndsSilentlyFails() {
    #expect(DeviceCodeState.requesting.streamEnded() == .failed(EngineSetup.signInStoppedSentence))
    #expect(DeviceCodeState.showing(sampleChallenge).streamEnded() == .failed(EngineSetup.signInStoppedSentence))
    for state in everyState where !state.isUnderWay {
        #expect(state.streamEnded() == state, "\(state)")
    }
}

/// Ready ends any sign-in, however old the check, so the next sign-out
/// starts fresh. Short of that, only a completion can be moved — below — and
/// above all a failed status check never moves a live attempt.
@Test func aReadyStatusEndsAnySignInAndLittleElseMovesOne() {
    let ready = EngineStatus.ready(Account(email: "you@example.com", plan: "plus"))
    let others: [EngineStatus?] = [nil, .notInstalled, .notSignedIn, .error("account/read did not answer.")]
    for state in everyState {
        for begunSince in [false, true] {
            #expect(state.afterStatus(ready, checkBegunSince: begunSince) == .idle, "\(state)")
            for other in others where !(state == .completed && other == .notSignedIn && begunSince) {
                #expect(state.afterStatus(other, checkBegunSince: begunSince) == state,
                        "\(state) moved on \(String(describing: other)) (begun since: \(begunSince))")
            }
        }
    }
}

/// The provider said done and a check begun since still finds no account:
/// the completion fails, and so offers a new attempt — the browser sign-in
/// again, or a code, since 2026-11-29 — rather than holding "Checking the
/// connection…" until Glint quits (review 2026-10-05). A check begun before
/// the completion was asking about the world before it.
@Test func aCheckBegunAfterACompletionThatFindsNoAccountFailsIt() {
    #expect(DeviceCodeState.completed.afterStatus(.notSignedIn, checkBegunSince: true)
        == .browserFailed(EngineSetup.notConnectedSentence))
    #expect(DeviceCodeState.completed.afterStatus(.notSignedIn, checkBegunSince: false) == .completed)
    #expect(DeviceCodeState.browserFailed(EngineSetup.notConnectedSentence).requested() == .requesting)
    #expect(DeviceCodeState.browserFailed(EngineSetup.notConnectedSentence).requestedBrowser() == .openingBrowser)
}

// MARK: - Which panel

/// The poll runs beside the sign-in; one check that times out must not take
/// the code off the screen the user is copying it from.
@Test func aFailedCheckDoesNotTakeALiveCodeOffTheCard() {
    let failed = EngineStatus.error("account/read did not answer.")
    for live in [DeviceCodeState.requesting, .showing(sampleChallenge)] {
        #expect(EngineSetup.panel(guide: codexLikeGuide, status: failed, signIn: live) == .connect)
        #expect(card(live, status: failed).deviceCode?.state == live)
    }
    // With nothing under way a failed check is the problem it is…
    for ended in everyState where !ended.isUnderWay {
        #expect(EngineSetup.panel(guide: codexLikeGuide, status: failed, signIn: ended) == .problem, "\(ended)")
    }
    // …and a Terminal sign-in has no in-app state to protect.
    #expect(EngineSetup.panel(guide: terminalGuide, status: failed, signIn: .showing(sampleChallenge)) == .problem)
}

@Test func aLiveSignInDoesNotOutrankWhatTheStatusOtherwiseSays() {
    let ready = EngineStatus.ready(Account(email: nil, plan: "plus"))
    let live = DeviceCodeState.showing(sampleChallenge)
    #expect(EngineSetup.panel(guide: codexLikeGuide, status: ready, signIn: live) == .ready)
    #expect(EngineSetup.panel(guide: codexLikeGuide, status: .notInstalled, signIn: live) == .install)
    #expect(EngineSetup.panel(guide: codexLikeGuide, status: nil, signIn: live) == .checking)
    #expect(EngineSetup.panel(guide: nil, status: .error("x"), signIn: live) == .later)
}

// MARK: - What each state draws

/// Browser first since 2026-11-29 (the owner's decision): before the first
/// click the card offers Codex's browser sign-in, and the code quietly
/// beside it, with what the code needs.
@Test func beforeTheFirstClickTheCardOffersTheBrowserAndACode() throws {
    let card = card(.idle)
    let panel = try #require(card.deviceCode)
    #expect(card.instruction == EngineSetup.browserInstruction(.chatgpt))
    #expect(panel.browserTitle == "Sign in to ChatGPT")
    #expect(panel.codeFallback == EngineSetup.CodeFallback(
        title: "Sign in with a code instead",
        note: "This needs device-code sign-in switched on in ChatGPT's security settings."
    ))
    #expect(panel.requestTitle == nil)
    #expect(panel.browserPage == nil)
    #expect(panel.progress == nil)
    #expect(panel.challenge == nil)
    #expect(!panel.offersCancel)
    #expect(card.commands.isEmpty)
    #expect(!card.offersTerminal)
    #expect(card.footnote == codexLikeGuide.signInAssurance)
}

@Test func whileACodeIsFetchedTheCardSaysSoAndOffersNothing() throws {
    let panel = try panel(.requesting)
    #expect(panel.progress == "Getting a code…")
    #expect(panel.requestTitle == nil)
    #expect(panel.challenge == nil)
    #expect(!panel.offersCancel)
}

@Test func aShownCodeComesWithItsPageCancelAndWhatToDoIfItExpires() throws {
    let card = card(.showing(sampleChallenge))
    let panel = try #require(card.deviceCode)
    #expect(panel.challenge == sampleChallenge)
    #expect(card.instruction == EngineSetup.enterCodeInstruction)
    #expect(panel.progress == "Waiting for you to finish in your browser…")
    #expect(panel.offersCancel)
    #expect(panel.requestTitle == nil)
    // No expiry is reported (ENGINES §4.8), so the card never counts one down.
    #expect(panel.expiryHint == "If the page says the code has expired, cancel and get a new one.")
}

/// The card runs the check itself: a `showing` handed a page off the list is
/// drawn as the failure it is, with no page to open and no code to copy.
@Test func theCardRefusesToDrawAPageOffTheAllowList() throws {
    let panel = try panel(.showing(foreignChallenge))
    let line = EngineSetup.refusedPageLine(host: "auth.openai.com.example.com")
    #expect(panel.challenge == nil)
    #expect(panel.address == nil)
    #expect(panel.state == .failed(line))
    #expect(panel.progress == line)
    #expect(!panel.offersCancel)
    #expect(panel.requestTitle == "Get a new code")
}

/// Once the provider reports it done, the status line says so — not §9.4's
/// "You're not signed in" above a line that says the opposite (review
/// 2026-10-05) — and nothing below repeats it.
@Test func aCompletedSignInWaitsForTheStatusCheck() throws {
    let card = card(.completed)
    let panel = try #require(card.deviceCode)
    #expect(card.status == "Signed in. Checking the connection…")
    #expect(panel.progress == nil)
    #expect(card.instruction == nil)
    #expect(panel.requestTitle == nil)
    #expect(!panel.offersCancel)
    #expect(panel.challenge == nil)
}

/// Every other state keeps §9.4's status line: the user is not signed in.
@Test func onlyACompletedSignInChangesTheStatusLine() {
    for state in everyState where state != .completed {
        #expect(card(state).status == "You're not signed in to ChatGPT.", "\(state)")
    }
}

/// The readout beside the title follows the line under it (M6a, D39): a
/// completed sign-in reads as checking, never `NOT SIGNED IN` above `Signed
/// in. Checking the connection…`; every other state is not signed in.
@Test func theReadoutNeverContradictsTheStatusLine() {
    #expect(card(.completed).readout == EngineReadout(.checking, "Checking"))
    for state in everyState where state != .completed {
        #expect(card(state).readout == EngineReadout(.missing, "Not signed in"), "\(state)")
    }
}

@Test func aCompletionTheStatusDidNotConfirmOffersANewCode() throws {
    let card = card(.failed(EngineSetup.notConnectedSentence))
    let panel = try #require(card.deviceCode)
    #expect(card.status == "You're not signed in to ChatGPT.")
    #expect(panel.progress == "The sign-in finished, but no account is connected yet.")
    #expect(panel.requestTitle == "Get a new code")
    #expect(card.instruction == EngineSetup.getCodeInstruction)
}

@Test func aFailureOrACancelOffersANewCode() throws {
    let failed = try panel(.failed("The code was not used.\nstack: …"))
    #expect(failed.progress == "The code was not used.")
    #expect(failed.requestTitle == "Get a new code")
    #expect(!failed.offersCancel)

    let cancelled = try panel(.cancelled)
    #expect(cancelled.progress == "Sign-in cancelled.")
    #expect(cancelled.requestTitle == "Get a new code")
    #expect(cancelled.challenge == nil)
}

@Test func aFailureWithNoWordsStillSaysSomethingAndALongOneIsCapped() throws {
    #expect(EngineSetup.failureLine("") == "Sign-in didn't finish.")
    // The engine's "no reason given" (an empty `failed`), as drawn.
    #expect(try panel(DeviceCodeState.requesting.receiving(.failed(""))).progress == "Sign-in didn't finish.")
    #expect(EngineSetup.failureLine(" \n\t") == "Sign-in didn't finish.")
    let long = EngineSetup.failureLine(String(repeating: "x", count: 300))
    #expect(long.count == Copy.providerMessageLimit)
    #expect(long.hasSuffix("…"))
}

/// Every state, every time: the note that this sign-in is Glint's own, naming
/// the CLI as the card's title does.
@Test func everyStateSaysTheSignInIsSeparateFromTerminal() throws {
    for state in everyState {
        let panel = try panel(state)
        #expect(panel.separateSignInNote == "This sign-in is Glint's own, separate from any Codex CLI you use in "
            + "Terminal — signing in here doesn't change that one.")
    }
}

/// The panel exists only on Connect, and only for an in-app sign-in.
@Test func onlyAnInAppConnectPanelHasADeviceCodePanel() {
    for state in everyState {
        #expect(card(state, guide: terminalGuide).deviceCode == nil, "a Terminal sign-in drew \(state)")
        for status in [nil, EngineStatus.notInstalled, .ready(Account(email: nil, plan: nil))] {
            #expect(card(state, status: status).deviceCode == nil, "\(String(describing: status))")
        }
    }
    #expect(card(.idle, status: .error("x")).deviceCode == nil)
}

@Test func aSimulatedEngineStillSaysItReplaysRecordings() {
    let card = card(.idle, simulated: true)
    #expect(card.footnote == EngineSetup.recordedAnswersNote)
    #expect(card.deviceCode != nil)
}

// MARK: - The page's address

/// The address is drawn as selectable text, and a selection reaches the
/// clipboard without the code's markers: it never carries a query or a
/// fragment, where a link that holds the code puts it (RFC 8628 §3.3.1), nor
/// a path that holds the code (THREAT-MODEL A3; review 2026-10-05).
@Test func theShownAddressNeverCarriesTheCode() throws {
    func shown(_ url: String, code: String = "QWER-7531") throws -> String {
        try EngineSetup.shownAddress(of: DeviceCodeChallenge(verificationURL: #require(URL(string: url)), userCode: code))
    }
    #expect(try shown("https://auth.openai.com/codex/device") == "https://auth.openai.com/codex/device")
    #expect(try shown("https://auth.openai.com/codex/device?user_code=QWER-7531")
        == "https://auth.openai.com/codex/device")
    #expect(try shown("https://auth.openai.com/codex/device#QWER-7531") == "https://auth.openai.com/codex/device")
    #expect(try shown("https://auth.openai.com/codex/device?x=1#y") == "https://auth.openai.com/codex/device")
    #expect(try shown("https://auth.openai.com/device/QWER-7531") == "https://auth.openai.com")
    #expect(try shown("https://auth.openai.com/device/qwer7531") == "https://auth.openai.com")
    #expect(try shown("https://Auth.OpenAI.com/") == "https://auth.openai.com")
    #expect(try shown("https://chatgpt.com") == "https://chatgpt.com")
}

@Test func theShownAddressComesOnlyWithAShownCode() throws {
    for state in everyState {
        let panel = try panel(state)
        if case let .showing(challenge) = state {
            #expect(panel.address == EngineSetup.shownAddress(of: challenge))
            #expect(panel.address == "https://auth.openai.com/codex/device")
        } else {
            #expect(panel.address == nil, "\(state)")
        }
    }
    #expect(try panel(.showing(foreignChallenge)).address == nil)
}

// MARK: - The code

/// The code's clipboard write is the App's (this package never touches the
/// pasteboard); these are what it must carry — transient and concealed,
/// because the code is a credential until redeemed (THREAT-MODEL A3).
@Test func theCodesClipboardWriteIsTransientAndConcealed() {
    #expect(EngineSetup.codeClipboardMarkerTypes == ["org.nspasteboard.TransientType", "org.nspasteboard.ConcealedType"])
}

@Test func voiceOverReadsTheCodeACharacterAtATime() {
    #expect(EngineSetup.spokenCode("QWER-7531") == "Sign-in code: Q W E R - 7 5 3 1")
    #expect(EngineSetup.copyCodeLabel == "Copy sign-in code")
}

// MARK: - The card

/// `EngineSetupCard.swift`'s lines that are code, not comment, with their
/// line numbers — what a view does on appearance or on hover cannot be asked
/// of a rendered one here, so these rules are read from the source.
private func cardSourceLines() throws -> [(number: Int, text: String)] {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let url = root.appendingPathComponent("Packages/GlintUI/Sources/GlintUI/Views/EngineSetupCard.swift")
    return try String(contentsOf: url, encoding: .utf8)
        .split(separator: "\n", omittingEmptySubsequences: false)
        .enumerated()
        .map { (number: $0.offset + 1, text: String($0.element)) }
        .filter { !$0.text.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
}

/// The name of the `private func` each line sits in, if any.
private func enclosingFunction(of number: Int, in lines: [(number: Int, text: String)]) -> String? {
    let header = lines.last { $0.number <= number && $0.text.contains("private func ") }
    return header.flatMap { line in
        line.text.components(separatedBy: "private func ").last?.components(separatedBy: "(").first
    }
}

/// PLAN §11: Glint never opens a browser on its own. The card's one call that
/// opens the page is the first statement of `Open sign-in page`'s own action
/// — not a `.task`, an `.onAppear`, an `.onChange` that would open it the
/// moment a code arrived, nor an `.onHover` that would open it as the pointer
/// passed — and the card opens nothing itself: no `NSWorkspace`, no
/// `openURL`, no `Link`. The callback is named only where it is declared,
/// stored and called, so it cannot be handed to a trigger under another name.
@Test func theSignInPageOpensOnlyFromItsButton() throws {
    let lines = try cardSourceLines()
    let forbidden = [
        "NSWorkspace", "openURL", "Link(", ".onAppear", ".onChange", ".onHover", ".onContinuousHover",
        ".onDisappear", ".onReceive", ".onTapGesture", ".onLongPressGesture", ".onKeyPress", ".gesture(",
        ".simultaneousGesture(", ".highPriorityGesture(",
    ]
    for word in forbidden {
        let uses = lines.filter { $0.text.contains(word) }.map(\.number)
        #expect(uses.isEmpty, "EngineSetupCard uses \(word) on line \(uses)")
    }

    let mentions = lines.filter { $0.text.contains("onOpenSignInPage") }
    let declared = mentions.filter { $0.text.contains("let onOpenSignInPage: (DeviceCodeChallenge) -> Void") }
    let parameter = mentions.filter { $0.text.contains("onOpenSignInPage: @escaping (DeviceCodeChallenge) -> Void") }
    let stored = mentions.filter { $0.text.contains("self.onOpenSignInPage = onOpenSignInPage") }
    let calls = mentions.filter { $0.text.contains("onOpenSignInPage(") }
    #expect(declared.count == 1 && parameter.count == 1 && stored.count == 1)
    #expect(mentions.count == 4, "onOpenSignInPage is named on lines \(mentions.map(\.number))")
    #expect(calls.count == 1, "expected one call that opens the page, found \(calls.count)")

    for call in calls {
        #expect(call.text.trimmingCharacters(in: .whitespaces) == "onOpenSignInPage(challenge)",
                "the page is opened with something other than the challenge")
        let previous = lines.last { $0.number < call.number }
        #expect(previous?.number == call.number - 1, "a comment sits between the button and its action")
        #expect(previous?.text.trimmingCharacters(in: .whitespaces) == "Button(EngineSetup.openSignInPageTitle) {",
                "opened from: \(previous?.text ?? "nothing")")
    }
}

/// The code reaches the clipboard only through its Copy button, whose write
/// carries the transient and concealed markers; a selectable code could be
/// ⌘C'd without them. Selection is enabled only on the two texts meant to be
/// selected — a setup command, and the page's shown address, which carries
/// no code (`shownAddress(of:)`) — and nowhere it could spread to the code
/// from a container.
@Test func theCodeIsNotSelectable() throws {
    let lines = try cardSourceLines()
    let codeRow = lines.filter { enclosingFunction(of: $0.number, in: lines) == "codeRow" }
    #expect(codeRow.contains { $0.text.contains("Text(challenge.userCode)") }, "the code row no longer draws the code")

    let selections = lines.filter { $0.text.contains(".textSelection") }
    let places = selections.map { enclosingFunction(of: $0.number, in: lines) ?? "body" }
    #expect(places.sorted() == ["commandRow", "pageRow"], "selection is enabled in \(places)")
    for selection in selections {
        #expect(selection.text.trimmingCharacters(in: .whitespaces) == ".textSelection(.enabled)")
    }
    // In each, on the row's own `Text` — the command or the address — not on a
    // container that could later hold something else.
    for (function, text) in [("commandRow", "Text(command.text)"), ("pageRow", "Text(address)")] {
        let body = lines.filter { enclosingFunction(of: $0.number, in: lines) == function }
        let drawn = try #require(body.firstIndex { $0.text.contains(text) }, "\(function) no longer draws \(text)")
        let selected = try #require(body.firstIndex { $0.text.contains(".textSelection") })
        try #require(selected > drawn, "\(function)'s selection comes before \(text)")
        let between = body[drawn + 1 ..< selected]
        #expect(between.allSatisfy { $0.text.trimmingCharacters(in: .whitespaces).hasPrefix(".") },
                "\(function)'s selection is not on \(text)")
    }
    // The address drawn is the panel's, never the URL itself.
    #expect(!lines.contains { $0.text.contains("verificationURL") }, "the card draws or passes the bare URL")
}

/// Every state of the in-app sign-in draws, light on the glass and under
/// opaque chrome. M6a's card is Obsidian and always dark (O1), so the two
/// appearances the M4 test rendered are now the window's two contexts, and
/// the render's lit pixels are counted rather than its size (`AIPixels`).
@MainActor
@Test func everyDeviceCodeStateDrawsLightOnTheGlass() {
    for state in everyState + [.showing(foreignChallenge)] {
        for design in AIPixels.contexts {
            let lit = AIPixels.lit(EngineSetupCard(card: card(state)).frame(width: 472), design: design)
            #expect((lit ?? 0) >= AIPixels.cardMinimum,
                    "\(state) lit \(lit ?? -1) pixels (opaque: \(design.opaqueChrome))")
        }
    }
}

/// The code itself is drawn: the same card with a longer code lights more,
/// by about the extra glyphs — everything else on it (the page, the
/// progress, Cancel, the hint) is the same, so only the code row can make the
/// difference. (Against the card before the first click, the rest of the
/// shown state made the difference with the code row gone.)
@MainActor
@Test func theShownCodeIsDrawn() throws {
    let page = sampleChallenge.verificationURL
    let short = DeviceCodeChallenge(verificationURL: page, userCode: "Q")
    let long = DeviceCodeChallenge(verificationURL: page, userCode: "QWER-7531")
    #expect(short.rejection == nil && long.rejection == nil)
    let one = try #require(AIPixels.lit(EngineSetupCard(card: card(.showing(short))).frame(width: 472),
                                        design: AIPixels.glass))
    let nine = try #require(AIPixels.lit(EngineSetupCard(card: card(.showing(long))).frame(width: 472),
                                         design: AIPixels.glass))
    #expect(nine > one + 1600, "eight more glyphs of the code added \(nine - one) lit pixels")
}

/// The code row and the page row are drawn only with a code on screen: the
/// card is taller then than before the first click.
@MainActor
@Test func theCodeAndThePageAreDrawnOnlyWhileShown() throws {
    func height(_ state: DeviceCodeState) throws -> CGFloat {
        let renderer = ImageRenderer(content: EngineSetupCard(card: card(state)).frame(width: 472))
        renderer.scale = 1
        return try #require(renderer.nsImage).size.height
    }
    #expect(try height(.showing(sampleChallenge)) > height(.idle))
    #expect(try height(.showing(foreignChallenge)) < height(.showing(sampleChallenge)))
}

// MARK: - DESIGN §9.5

/// Every word the panel can show, recorded in DESIGN §9.5 so §11 step 8
/// covers it (the card holds no literal of its own).
@Test func theDeviceCodeWordsAreRecordedInDESIGN() throws {
    let section = try designSection95()
    let strings = [
        EngineSetup.getCodeInstruction, EngineSetup.enterCodeInstruction,
        EngineSetup.getNewCodeTitle, EngineSetup.openSignInPageTitle, EngineSetup.cancelSignInTitle,
        EngineSetup.requestingLine, EngineSetup.waitingLine, EngineSetup.completedLine, EngineSetup.cancelledLine,
        EngineSetup.notConnectedSentence,
        EngineSetup.expiryHint, EngineSetup.untrustedPageSentence, EngineSetup.refusedHostSentence("{host}"),
        EngineSetup.signInStoppedSentence,
        EngineSetup.signInFailedFallback, EngineSetup.copyCodeLabel,
        EngineSetup.separateSignInNote(.chatgpt), EngineSetup.spokenCode("{code}").replacingOccurrences(
            of: "{ c o d e }", with: "{code}"
        ),
    ]
    for string in strings {
        #expect(section.contains("`\(string)`"), "DESIGN §9.5 does not record `\(string)`")
    }
}

/// DESIGN §9.5's text, from `### 9.5` to `## 10.`.
func designSection95() throws -> Substring {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let design = try String(contentsOf: root.appendingPathComponent("docs/DESIGN.md"), encoding: .utf8)
    let start = try #require(design.range(of: "### 9.5"))
    let end = try #require(design.range(of: "## 10.", range: start.upperBound ..< design.endIndex))
    return design[start.upperBound ..< end.lowerBound]
}

// MARK: - When the step goes away (M4, the App's wiring)

/// The browser covering Glint's window is the sign-in happening — the user
/// opened the page and is entering the code — so it must not cancel the
/// attempt. Leaving the step or closing the window does: nothing shows the
/// code any more (THREAT-MODEL A3).
@Test func onlyLeavingTheStepOrClosingTheWindowCancelsASignIn() {
    #expect(!EngineSetup.cancelsSignIn(.covered))
    #expect(EngineSetup.cancelsSignIn(.otherStep))
    #expect(EngineSetup.cancelsSignIn(.windowClosed))
}
