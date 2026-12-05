//  BrowserSignInSetupTests.swift — the Connect panel's browser sign-in, first
//  since 2026-11-29 (the owner's decision; PLAN §4.4, THREAT-MODEL T6, A3,
//  DESIGN §9.5): its states, what each draws, the menu's way in, the card's
//  one way to open the page again, and the words.

import Foundation
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

/// A page in the shape Codex's browser sign-in builds, on an allowed host,
/// returning to this Mac.
let samplePage = BrowserSignInPage(url: URL(
    string: "https://auth.openai.com/oauth/authorize?redirect_uri=http%3A%2F%2Flocalhost%3A1455%2Fauth%2Fcallback"
        + "&state=QWER7531statevalue"
)!)
private let otherPage = BrowserSignInPage(url: URL(
    string: "https://chatgpt.com/auth/login?redirect_uri=http%3A%2F%2F127.0.0.1%3A1455%2Fauth%2Fcallback"
)!)
/// One the allow-list refuses, by its host.
private let foreignPage = BrowserSignInPage(url: URL(string: "https://login.evil.example/oauth/authorize")!)
/// One on an allowed host whose result would leave this Mac.
private let leavingPage = BrowserSignInPage(url: URL(
    string: "https://auth.openai.com/oauth/authorize?redirect_uri=http%3A%2F%2Fevil.example%2Fcb"
)!)

private let browserStates: [DeviceCodeState] = [
    .openingBrowser, .inBrowser(samplePage), .browserFailed("Login was not completed"), .browserCancelled,
]

private func card(_ signIn: DeviceCodeState, status: EngineStatus? = .notSignedIn) -> EngineSetup.Card {
    EngineSetup.card(for: .chatgpt, guide: codexLikeGuide, status: status, isSimulated: false, signIn: signIn)
}

private func panel(_ signIn: DeviceCodeState) throws -> EngineSetup.DeviceCodePanel {
    try #require(card(signIn).deviceCode)
}

private let fallback = EngineSetup.CodeFallback(
    title: "Sign in with a code instead",
    note: "This needs device-code sign-in switched on in ChatGPT's security settings."
)

@Suite("the browser sign-in on the Connect panel")
struct BrowserSignInSetupTests {
    @Test func theFixturesAreWhatTheyClaim() {
        #expect(samplePage.rejection == nil)
        #expect(otherPage.rejection == nil)
        #expect(foreignPage.rejection == .hostNotAllowed)
        #expect(leavingPage.rejection == .redirectNotLoopback)
    }

    // MARK: - The states

    /// A press while any attempt is under way would open a second page, or
    /// end the code the user is typing; once one completed, the status check
    /// has the last word.
    @Test func onlyIdleOrAnEndedAttemptCanStartTheBrowser() {
        for state: DeviceCodeState in [.idle, .failed("x"), .cancelled, .browserFailed("x"), .browserCancelled] {
            #expect(state.requestedBrowser() == .openingBrowser, "\(state)")
        }
        for state: DeviceCodeState in [.requesting, .showing(sampleChallenge), .openingBrowser,
                                       .inBrowser(samplePage), .completed] {
            #expect(state.requestedBrowser() == nil, "\(state)")
        }
    }

    /// The code is the waiting browser's way out — and the engine ends the
    /// browser's attempt as it starts the code's — but not while the browser
    /// sign-in is still starting, which has nothing to supersede yet.
    @Test func theCodeIsOfferedWhileTheBrowserWaitsAndAfterItEnds() {
        for state: DeviceCodeState in [.inBrowser(samplePage), .browserFailed("x"), .browserCancelled] {
            #expect(state.requested() == .requesting, "\(state)")
        }
        #expect(DeviceCodeState.openingBrowser.requested() == nil)
    }

    @Test func aBrowserAttemptIsUnderWayKeepsItsCardAndCancelsAsItsOwn() {
        for state: DeviceCodeState in [.openingBrowser, .inBrowser(samplePage)] {
            #expect(state.isUnderWay && state.isBrowserUnderWay && state.keepsItsCard, "\(state)")
            #expect(state.cancelledByUser() == .browserCancelled, "\(state)")
        }
        for state: DeviceCodeState in [.browserFailed("x"), .browserCancelled] {
            #expect(!state.isUnderWay && !state.keepsItsCard && state.cancelledByUser() == nil, "\(state)")
        }
        // A code's attempt cancels as before.
        #expect(DeviceCodeState.showing(sampleChallenge).cancelledByUser() == .cancelled)
        #expect(!DeviceCodeState.showing(sampleChallenge).isBrowserUnderWay)
    }

    @Test func thePageIsTakenWhileTheSignInStartsAtMostOnce() {
        #expect(DeviceCodeState.openingBrowser.receiving(.browserPage(samplePage)) == .inBrowser(samplePage))
        #expect(DeviceCodeState.inBrowser(samplePage).receiving(.browserPage(otherPage)) == .inBrowser(samplePage))
        // A code's challenge is not this attempt's.
        #expect(DeviceCodeState.openingBrowser.receiving(.challenge(sampleChallenge)) == .openingBrowser)
        // …nor is a page a code's attempt's.
        #expect(DeviceCodeState.requesting.receiving(.browserPage(samplePage)) == .requesting)
    }

    /// The engine checks before it yields; the state checks again, so a page
    /// off the allow-list, or one sending its result off this Mac, is never
    /// opened whichever caller forgot — naming the host only when it is why.
    @Test func aPageThatFailsItsCheckFailsTheAttemptAndIsNeverOpened() {
        let foreign = DeviceCodeState.openingBrowser.receiving(.browserPage(foreignPage))
        #expect(foreign == .browserFailed("Glint didn't open a sign-in page it doesn't recognise. "
                + "The page was on login.evil.example."))
        #expect(DeviceCodeState.pageToOpen(from: .openingBrowser, to: foreign) == nil)
        let leaving = DeviceCodeState.openingBrowser.receiving(.browserPage(leavingPage))
        #expect(leaving == .browserFailed(EngineSetup.untrustedBrowserPageSentence))
        guard case let .browserFailed(line) = leaving else { return }
        #expect(!line.contains("evil.example") && !line.contains("oauth"), "\(line)")
    }

    /// The endings the engine reports typed are drawn in DESIGN §9.5's own
    /// words, as the code's are.
    @Test func theBrowsersEndingsAreDrawnInDESIGNsWords() {
        for live in [DeviceCodeState.openingBrowser, .inBrowser(samplePage)] {
            #expect(live.receiving(.completed) == .completed)
            #expect(live.receiving(.failed("Login was not completed")) == .browserFailed("Login was not completed"))
            #expect(live.receiving(.failed("")) == .browserFailed(""))
            #expect(live.receiving(.rejectedPage(host: nil))
                == .browserFailed("Glint didn't open a sign-in page it doesn't recognise."))
            #expect(live.receiving(.rejectedPage(host: "evil.example"))
                == .browserFailed("Glint didn't open a sign-in page it doesn't recognise. The page was on evil.example."))
            #expect(live.receiving(.stopped) == .browserFailed("Sign-in stopped before it finished."))
            #expect(live.receiving(.cancelled) == .browserCancelled)
            #expect(live.receiving(.notStarted) == .browserFailed("Sign-in didn't start."))
            #expect(live.receiving(.timedOut) == .browserFailed("Sign-in timed out."))
            #expect(live.streamEnded() == .browserFailed("Sign-in stopped before it finished."))
        }
        // A code's attempt reads the two new endings the same way.
        #expect(DeviceCodeState.requesting.receiving(.notStarted) == .failed("Sign-in didn't start."))
        #expect(DeviceCodeState.showing(sampleChallenge).receiving(.timedOut) == .failed("Sign-in timed out."))
    }

    @Test func aLateEventFromAnEndedBrowserAttemptChangesNothing() {
        for ended: DeviceCodeState in [.browserFailed("x"), .browserCancelled] {
            for event: SignInEvent in [.browserPage(samplePage), .completed, .failed("y"), .timedOut, .notStarted] {
                #expect(ended.receiving(event) == ended, "\(ended) moved on \(event)")
            }
        }
    }

    /// The page opens as the answer to the press, once: only on the move from
    /// starting to waiting, and only a page that passes its check.
    @Test func thePageOpensOnlyOnTheMoveFromStartingToWaiting() {
        #expect(DeviceCodeState.pageToOpen(from: .openingBrowser, to: .inBrowser(samplePage)) == samplePage)
        #expect(DeviceCodeState.pageToOpen(from: .inBrowser(samplePage), to: .inBrowser(samplePage)) == nil)
        for before: DeviceCodeState in [.idle, .requesting, .browserCancelled, .browserFailed("x"), .completed] {
            #expect(DeviceCodeState.pageToOpen(from: before, to: .inBrowser(samplePage)) == nil, "\(before)")
        }
        #expect(DeviceCodeState.pageToOpen(from: .openingBrowser, to: .inBrowser(foreignPage)) == nil)
        #expect(DeviceCodeState.pageToOpen(from: .openingBrowser, to: .browserCancelled) == nil)
    }

    // MARK: - What each state draws

    @Test func whileTheSignInStartsTheCardSaysSoAndOffersNothing() throws {
        let panel = try panel(.openingBrowser)
        #expect(panel.progress == "Opening the sign-in page…")
        #expect(panel.browserTitle == nil && panel.browserPage == nil && panel.codeFallback == nil)
        #expect(panel.requestTitle == nil && !panel.offersCancel)
    }

    /// While the browser has the page: one line saying to finish there, `Open
    /// the page again` and `Cancel`, and the code quietly under them.
    @Test func whileTheBrowserHasThePageTheCardOffersItAgainCancelAndTheCode() throws {
        let card = card(.inBrowser(samplePage))
        let panel = try #require(card.deviceCode)
        #expect(panel.progress == "Waiting for you to finish in your browser…")
        #expect(panel.browserPage == samplePage)
        #expect(panel.offersCancel)
        #expect(panel.codeFallback == fallback)
        #expect(panel.browserTitle == nil && panel.requestTitle == nil && panel.retryLine == nil)
        #expect(panel.challenge == nil && panel.address == nil, "the page is never drawn as text")
        #expect(card.instruction == nil)
        #expect(card.status == "You're not signed in to ChatGPT.")
        #expect(card.readout == EngineReadout(.missing, Copy.AI.notSignedIn))
    }

    /// A failure ends in a plain sentence offering the browser again and the
    /// code — whatever the provider's reason, its first line capped.
    @Test func aFailedBrowserSignInOffersItAgainAndTheCode() throws {
        for reason in ["Login was not completed", "", EngineSetup.notConnectedSentence] {
            let panel = try panel(.browserFailed(reason))
            #expect(panel.progress == EngineSetup.failureLine(reason), "\(reason)")
            #expect(panel.retryLine == "Try again, or sign in with a code instead.")
            #expect(panel.browserTitle == "Sign in to ChatGPT")
            #expect(panel.codeFallback == fallback)
            #expect(panel.browserPage == nil && !panel.offersCancel)
        }
        #expect(try panel(.browserFailed("")).progress == "Sign-in didn't finish.")
    }

    @Test func aCancelledBrowserSignInOffersItAgainAndTheCode() throws {
        let panel = try panel(.browserCancelled)
        #expect(panel.progress == "Sign-in cancelled.")
        #expect(panel.browserTitle == "Sign in to ChatGPT")
        #expect(panel.codeFallback == fallback)
        #expect(panel.retryLine == nil && panel.browserPage == nil)
    }

    /// After a code's attempt ends, `Get a new code` as before, and a quiet
    /// way back to the browser.
    @Test func anEndedCodeOffersANewCodeAndTheBrowser() throws {
        for ended: DeviceCodeState in [.failed("The code was not used."), .cancelled] {
            let panel = try panel(ended)
            #expect(panel.requestTitle == "Get a new code", "\(ended)")
            #expect(panel.browserFallbackTitle == "Sign in with your browser instead", "\(ended)")
            #expect(panel.browserTitle == nil && panel.codeFallback == nil, "\(ended)")
        }
        for live: DeviceCodeState in [.requesting, .showing(sampleChallenge), .completed] {
            #expect(try panel(live).browserFallbackTitle == nil, "\(live)")
        }
    }

    /// The panel checks a page it is handed, as it checks a challenge: a
    /// waiting state whose page fails is drawn as the failure, its page gone.
    @Test func aWaitingPageThatFailsItsCheckIsDrawnAsTheFailure() throws {
        let foreign = try panel(.inBrowser(foreignPage))
        #expect(foreign.state == .browserFailed(EngineSetup.refusedBrowserPageLine(host: "login.evil.example")))
        #expect(foreign.browserPage == nil)
        let leaving = try panel(.inBrowser(leavingPage))
        #expect(leaving.state == .browserFailed(EngineSetup.untrustedBrowserPageSentence))
        #expect(leaving.browserPage == nil)
    }

    /// The browser's refused line names a host as the code's does: whole, or
    /// not at all, and only one that could have been named.
    @Test func aRefusedBrowserPageNamesOnlyAHostThatCouldHaveBeenNamed() {
        for host in ["auth.openai.com", "chatgpt.com", "Evil.Example", "evil example", "",
                     String(repeating: "a", count: 80) + ".example"] {
            #expect(EngineSetup.refusedBrowserPageLine(host: host) == EngineSetup.untrustedBrowserPageSentence, "\(host)")
        }
        #expect(EngineSetup.refusedBrowserPageLine(host: "evil.example")
            == EngineSetup.untrustedBrowserPageSentence + " " + EngineSetup.refusedHostSentence("evil.example"))
    }

    /// Every browser state draws, light on the glass and under opaque chrome.
    @MainActor
    @Test func everyBrowserStateDrawsLightOnTheGlass() {
        for state in browserStates + [.idle, .failed("x"), .inBrowser(foreignPage)] {
            for design in AIPixels.contexts {
                let lit = AIPixels.lit(EngineSetupCard(card: card(state)).frame(width: 472), design: design)
                #expect((lit ?? 0) >= AIPixels.cardMinimum,
                        "\(state) lit \(lit ?? -1) pixels (opaque: \(design.opaqueChrome))")
            }
        }
    }

    // MARK: - The menu's way in (D22, amended 2026-11-29)

    /// The menu's `Sign in to ChatGPT…` starts the browser sign-in once the
    /// window shows the engine's card; Claude's sign-in is a Terminal
    /// command, and a window that has not moved starts nothing.
    @Test func theMenuStartsTheBrowserOnlyWhereTheCardIsShown() {
        let terminal = SetupGuide(install: [], connect: .terminal(.init(caption: "Sign in", text: "the-cli auth login")),
                                  signInAssurance: "")
        for route: CompanionRoute in [.settings(.ai), .onboarding(.chooseAI)] {
            #expect(EngineSetup.menuSignIn(guide: codexLikeGuide, routeOnScreen: route) == .browser, "\(route)")
            #expect(EngineSetup.menuSignIn(guide: terminal, routeOnScreen: route) == nil, "\(route)")
            #expect(EngineSetup.menuSignIn(guide: nil, routeOnScreen: route) == nil, "\(route)")
        }
        for route: CompanionRoute? in [nil, .settings(.general), .onboarding(.permissions), .onboardingDone] {
            #expect(EngineSetup.menuSignIn(guide: codexLikeGuide, routeOnScreen: route) == nil,
                    "\(String(describing: route))")
        }
    }

    /// The headline's `Sign in to {Engine}…` says which engine it signs in;
    /// no other item does.
    @Test func onlyTheSignInHeadlineSignsIn() {
        for engine in EngineID.allCases {
            #expect(MenuBarAttention.headline(for: .notSignedIn(engine), onboardingCompleted: true).signsIn == engine)
        }
        for reason: MenuBarAttention.Reason in [.accessibility, .engineNotInstalled(.chatgpt), .engineError(.chatgpt),
                                                .noEngine, .shortcutNotReceived] {
            #expect(MenuBarAttention.headline(for: reason, onboardingCompleted: true).signsIn == nil, "\(reason)")
        }
    }

    /// Moving between Choose your AI and Settings › AI draws the same card
    /// from the same sign-in, so it ends nothing; any other route, or a
    /// closed window, still does.
    @Test func leavingForTheOtherAISurfaceCancelsNothing() {
        #expect(!EngineSetup.leavingCancelsSignIn(nowShowing: .settings(.ai)))
        #expect(!EngineSetup.leavingCancelsSignIn(nowShowing: .onboarding(.chooseAI)))
        for route: CompanionRoute? in [nil, .settings(.general), .onboarding(.permissions), .onboarding(.welcome),
                                       .onboardingDone, .settings(.connections)] {
            #expect(EngineSetup.leavingCancelsSignIn(nowShowing: route), "\(String(describing: route))")
        }
    }

    // MARK: - The card opens the page again only from its button

    /// PLAN §11: Glint never opens a browser on its own. The card's one call
    /// that opens the waiting page again is the first statement of `Open the
    /// page again`'s own action, with the page itself — never a URL — and the
    /// callback is named only where it is declared, stored and called. The
    /// first opening is not the card's at all: it is the press's
    /// (`DeviceCodeSignIn.requestBrowser`).
    @Test func thePageOpensAgainOnlyFromItsButton() throws {
        let lines = try browserCardSourceLines()
        let mentions = lines.filter { $0.text.contains("onReopenSignInPage") }
        #expect(mentions.filter { $0.text.contains("let onReopenSignInPage: (BrowserSignInPage) -> Void") }.count == 1)
        #expect(mentions.filter {
            $0.text.contains("onReopenSignInPage: @escaping (BrowserSignInPage) -> Void")
        }.count == 1)
        #expect(mentions.filter { $0.text.contains("self.onReopenSignInPage = onReopenSignInPage") }.count == 1)
        let calls = mentions.filter { $0.text.contains("onReopenSignInPage(") }
        #expect(mentions.count == 4, "onReopenSignInPage is named on lines \(mentions.map(\.number))")
        #expect(calls.count == 1, "expected one call that opens the page again, found \(calls.count)")
        for call in calls {
            #expect(call.text.trimmingCharacters(in: .whitespaces) == "onReopenSignInPage(page)")
            let previous = lines.last { $0.number < call.number }
            #expect(previous?.number == call.number - 1, "a comment sits between the button and its action")
            #expect(previous?.text.trimmingCharacters(in: .whitespaces) == "Button(EngineSetup.reopenPageTitle) {",
                    "opened from: \(previous?.text ?? "nothing")")
        }
        // The page is never drawn or passed as a bare URL.
        #expect(!lines.contains { $0.text.contains(".url") }, "the card reads a page's URL")
    }

    // MARK: - DESIGN §9.5

    /// Every word the browser sign-in can show, recorded in DESIGN §9.5.
    @Test func theBrowserWordsAreRecordedInDESIGN() throws {
        let section = try designSection95()
        let strings = [
            EngineSetup.browserInstruction(.chatgpt), EngineSetup.browserSignInTitle(.chatgpt),
            EngineSetup.openingPageLine, EngineSetup.reopenPageTitle, EngineSetup.retryLine,
            EngineSetup.codeInsteadTitle, EngineSetup.codeInsteadNote(.chatgpt), EngineSetup.browserInsteadTitle,
            EngineSetup.untrustedBrowserPageSentence, EngineSetup.notStartedSentence, EngineSetup.timedOutSentence,
        ]
        for string in strings {
            #expect(section.contains("`\(string)`"), "DESIGN §9.5 does not record `\(string)`")
        }
    }
}

/// `EngineSetupCard.swift`'s lines that are code, not comment, numbered.
private func browserCardSourceLines() throws -> [(number: Int, text: String)] {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    let url = root.appendingPathComponent("Packages/GlintUI/Sources/GlintUI/Views/EngineSetupCard.swift")
    return try String(contentsOf: url, encoding: .utf8)
        .split(separator: "\n", omittingEmptySubsequences: false)
        .enumerated()
        .map { (number: $0.offset + 1, text: String($0.element)) }
        .filter { !$0.text.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
}
