//  AIStateTests.swift — what Settings › AI and Choose your AI show (M6a lane
//  I; D23, D24, D26, D45).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private let readyStatus = EngineStatus.ready(Account(email: "you@example.com", plan: "plus"))

private let guide = SetupGuide(
    install: [.init(caption: "With a package manager", text: "pkg install the-cli")],
    connect: .inApp,
    signInAssurance: "Sign-in happens in your browser."
)

private func facts(
    _ engine: EngineID,
    status: EngineStatus? = nil,
    installation: EngineInstallation? = .found,
    signIn: EngineSetup.DeviceCodeState = .idle
) -> AIEngineFacts {
    AIEngineFacts(engine: engine, guide: guide, status: status, installation: installation, signIn: signIn)
}

private let passed = SelfTestCopy.Message(title: "Claude works",
                                          detail: "First word in 0.84 s, whole answer in 1.02 s, on a warm engine.",
                                          isFailure: false)

// MARK: - The self-test (D23)

/// A click starts it and the row says so; a second click while it runs does
/// nothing; the result is a row under the button, not an alert.
@MainActor
@Test func theSelfTestIsBusyThenShowsItsResultInline() {
    let state = AIState()
    #expect(!state.selfTestRow.isBusy)
    #expect(state.selfTestRow.result == nil && state.selfTestRow.progress == nil)

    #expect(state.beginSelfTest(on: .claude))
    #expect(state.selfTestRow.isBusy)
    #expect(state.selfTestRow.progress == "Testing Claude…")
    #expect(state.selfTestRow.result == nil)
    #expect(!state.beginSelfTest(on: .claude), "a second turn into the same engine")
    #expect(!state.beginSelfTest(on: .chatgpt), "a second self-test beside the first")

    state.selfTestFinished(passed)
    #expect(!state.selfTestRow.isBusy)
    #expect(state.selfTestRow.progress == nil)
    #expect(state.selfTestRow.result == passed)

    // The next run clears the last result while it runs.
    #expect(state.beginSelfTest(on: .chatgpt))
    #expect(state.selfTestRow.result == nil)
    #expect(state.selfTestRow.progress == "Testing ChatGPT…")
}

/// Refused while a popover is open — its conversation may be the user's —
/// and the refusal is said in the same row.
@MainActor
@Test func aRefusedSelfTestSaysSoInline() {
    let state = AIState()
    #expect(state.beginSelfTest(on: .claude))
    state.selfTestRefused()
    #expect(!state.selfTestRow.isBusy)
    #expect(state.selfTestRow.result == SelfTestCopy.busy)
}

/// The row's own words: the control and what it costs.
@MainActor
@Test func theSelfTestRowSaysItSpendsAlittle() {
    let row = AIState().selfTestRow
    #expect(row.buttonTitle == "Run self-test")
    #expect(row.detail == "Uses a little of your plan.")
}

// MARK: - The memory reading (D24)

@Test func theMemoryTextSaysAbout() throws {
    let line = try #require(AIState.memoryLine(312 * 1_048_576))
    #expect(line == "Uses about 312 MB while warm")
    #expect(line.contains("about"), "a reading of what the engine keeps is never stated as exact")
    // Whole megabytes, rounded, and never under one.
    #expect(AIState.memoryLine(1_048_576 + 600_000) == "Uses about 2 MB while warm")
    #expect(AIState.memoryLine(1000) == "Uses about 1 MB while warm")
}

/// No reading — nothing warm, or nothing that could be read — is no number,
/// never a zero or a guess (U6 stays the owner's measurement).
@MainActor
@Test func nilMemoryShowsNoNumber() {
    #expect(AIState.memoryLine(nil) == nil)
    #expect(AIState.memoryLine(0) == nil)
    #expect(AIState.footprintTotal([]) == nil)
    #expect(AIState.footprintTotal([nil, nil]) == nil)
    #expect(AIState.footprintTotal([100, nil, 23]) == 123)

    let state = AIState()
    #expect(state.pane(selected: .claude, engines: [], offerOther: true, keepWarm: true, now: Date()).memoryLine == nil)
    state.read(footprintBytes: nil, of: .claude)
    #expect(state.memoryLine(selected: .claude) == nil)
}

/// A reading belongs to the engine it was read for: after a switch, the old
/// engine's figure is not shown for the new one; turning keep-warm off drops
/// it with the process.
@MainActor
@Test func aReadingIsShownOnlyForTheEngineItWasReadFor() {
    let state = AIState()
    state.read(footprintBytes: 200 * 1_048_576, of: .claude)
    #expect(state.memoryLine(selected: .claude) == "Uses about 200 MB while warm")
    #expect(state.memoryLine(selected: .chatgpt) == nil)
    state.warmProcessEnding()
    #expect(state.memoryLine(selected: .claude) == nil)
}

// MARK: - The cards (D45)

/// The engine that is not selected shows its installation alone — whatever
/// status the registry already holds for it — with `Check` and `Use
/// ChatGPT`, until the user asks; then its status, setup and usage.
@MainActor
@Test func theOtherCardShowsNoStatusUntilAsked() throws {
    let state = AIState()
    let engines = [facts(.claude, status: readyStatus), facts(.chatgpt, status: readyStatus)]
    let before = state.pane(selected: .claude, engines: engines, offerOther: true, keepWarm: true, now: Date())
    let other = try #require(before.cards.last)
    #expect(other.engine == .chatgpt)
    #expect(other.content == .closed(title: "Codex CLI", detail: "Runs Codex with your ChatGPT account.",
                                     readout: EngineReadout(.detected, "Found")))
    #expect(other.checkTitle == "Check")
    #expect(other.useTitle == "Use ChatGPT")

    state.ask(.chatgpt)
    let after = state.pane(selected: .claude, engines: engines, offerOther: true, keepWarm: true, now: Date())
    guard case let .open(card)? = after.cards.last?.content else {
        Issue.record("the asked card stayed closed")
        return
    }
    #expect(card.readout == EngineReadout(.detected, "Ready · you@example.com · Plus"))
    #expect(after.cards.last?.checkTitle == nil)
    #expect(after.cards.last?.useTitle == "Use ChatGPT")
}

/// The selected card comes first and is always open; it offers neither
/// `Check` nor `Use`.
@MainActor
@Test func theSelectedCardComesFirstAndOpen() throws {
    let engines = [facts(.claude, status: .notInstalled, installation: .notFound), facts(.chatgpt, status: nil)]
    let state = AIState().pane(selected: .chatgpt, engines: engines, offerOther: false, keepWarm: false, now: Date())
    let first = try #require(state.cards.first)
    #expect(first.engine == .chatgpt && first.isSelected)
    guard case let .open(card) = first.content else {
        Issue.record("the selected card is closed")
        return
    }
    #expect(card.readout == EngineReadout(.checking, "Checking"))
    #expect(first.useTitle == nil && first.checkTitle == nil)
    // The other — Claude, not installed — shows that from the filesystem.
    #expect(state.cards.last?.content == .closed(title: "Claude Code CLI",
                                                 detail: "Runs Claude Code with your Claude subscription.",
                                                 readout: EngineReadout(.missing, "Not found")))
    #expect(!state.offerOther && !state.keepWarm)
}

/// A sign-in under way keeps its card open whichever engine is selected
/// (OWNER-CHECKS 27), in the pane and in the step.
@MainActor
@Test func aSignInUnderWayKeepsItsCardOpenInThePaneAndTheStep() {
    // Fetching a code, showing it, and finished in the browser but not yet
    // confirmed by a status check: the card is what turns ready then.
    let states: [EngineSetup.DeviceCodeState] = [.requesting, .showing(sampleChallenge), .completed]
    for state in states {
        let signingIn = facts(.chatgpt, status: .notSignedIn, signIn: state)
        let pane = AIState().pane(selected: .claude, engines: [facts(.claude, status: readyStatus), signingIn],
                                  offerOther: true, keepWarm: true, now: Date())
        if case .closed = pane.cards.last?.content { Issue.record("the \(state) card closed in the pane") }
        let step = AIState.chooseAI(selected: .claude, engines: [facts(.claude, status: readyStatus), signingIn],
                                    asked: [], now: Date())
        #expect(step.cards.map(\.engine) == [.claude, .chatgpt], "the \(state) card closed in the step")
    }
}

/// A route change forgets what was asked: the next visit asks nothing about
/// the other engine again (D45).
@MainActor
@Test func aRouteChangeForgetsWhatWasAsked() {
    let state = AIState()
    state.ask(.chatgpt)
    #expect(state.asked == [.chatgpt])
    state.routeChanged()
    #expect(state.asked.isEmpty)
}

/// Review finding 13: an error row's `Run self-test` on the engine that is not
/// selected opens that engine's card for the visit — after the route change
/// that showed the pane — so the status the test refreshed is drawn, and a
/// `notReady` result's "Its card above shows how to sign in." has a card
/// above that does. On the selected engine it asks nothing more: its card is
/// open already, and asking would keep it open after a switch.
@MainActor
@Test func aSelfTestFromAnErrorRowOpensItsEnginesCard() throws {
    let state = AIState()
    let engines = [facts(.claude, status: readyStatus), facts(.chatgpt, status: .notSignedIn)]
    state.routeChanged()
    state.selfTestRequested(on: .chatgpt, selected: .claude)
    #expect(state.asked == [.chatgpt])
    let pane = state.pane(selected: .claude, engines: engines, offerOther: true, keepWarm: true, now: Date())
    guard case let .open(card)? = pane.cards.last?.content else {
        Issue.record("the tested engine's card stayed closed")
        return
    }
    #expect(card.readout == EngineReadout(.missing, "Not signed in"))
    #expect(EngineChoice.paneChecks(selected: .claude, explicitlyAsked: state.asked, signingIn: []) == [.claude, .chatgpt])

    let selected = AIState()
    selected.selfTestRequested(on: .claude, selected: .claude)
    #expect(selected.asked.isEmpty)
}

/// A sign-in that failed after the user picked the other engine keeps its
/// card — the sentence saying why, and `Get a new code` — for as long as the
/// user stays: asking for the code asked about the engine
/// (`EngineSettings.requestCode` [App]). On the next visit the old failure
/// opens nothing, in either surface, and is checked by no one.
@MainActor
@Test func aFailedSignInKeepsItsCardForTheVisitOnly() {
    let state = AIState()
    state.ask(.chatgpt)
    let engines = [facts(.claude, status: readyStatus),
                   facts(.chatgpt, status: .notSignedIn, signIn: .failed("Sign-in didn't finish."))]
    func openCards() -> (pane: [EngineID], step: [EngineID]) {
        let pane = state.pane(selected: .claude, engines: engines, offerOther: true, keepWarm: true, now: Date())
        let step = AIState.chooseAI(selected: .claude, engines: engines, asked: state.asked, now: Date())
        return (pane.cards.compactMap { if case .open = $0.content { $0.engine } else { nil } },
                step.cards.map(\.engine))
    }
    #expect(openCards().pane == [.claude, .chatgpt])
    #expect(openCards().step == [.claude, .chatgpt])
    state.routeChanged()
    #expect(openCards().pane == [.claude])
    #expect(openCards().step == [.claude])
    #expect(EngineChoice.paneChecks(selected: .claude, explicitlyAsked: state.asked,
                                    signingIn: engines[1].signIn.keepsItsCard ? [.chatgpt] : []) == [.claude])
}

// MARK: - Choose your AI (D26)

/// Two tiles from the filesystem, the picked one marked; only the picked
/// engine's card is open — a tile on screen opens nothing.
@MainActor
@Test func theStepOpensOnlyThePickedCard() {
    let step = AIState.chooseAI(selected: .claude,
                                engines: [facts(.claude, status: .notSignedIn),
                                          facts(.chatgpt, status: readyStatus, installation: .notFound)],
                                asked: [], now: Date())
    #expect(step.tiles.map(\.title) == ["Claude Code CLI", "Codex CLI"])
    #expect(step.tiles.map(\.isSelected) == [true, false])
    #expect(step.tiles.map(\.readout) == [EngineReadout(.detected, "Found"), EngineReadout(.missing, "Not found")])
    #expect(step.cards.map(\.engine) == [.claude])
    #expect(step.intro == EngineSetup.intro)
    #expect(step.footnote == nil)
}

/// The footnote is about waiting for an install, so it shows only while the
/// picked engine's CLI is not installed. Under a tile that reads `Found` it would
/// be untrue: a card waiting for a sign-in says `This card updates once you're
/// signed in.` itself, and a card still checking or with a problem has nothing
/// installing.
@MainActor
@Test func onlyAMissingCLIHasTheFootnote() {
    func footnote(_ status: EngineStatus?) -> String? {
        AIState.chooseAI(selected: .claude, engines: [facts(.claude, status: status), facts(.chatgpt, status: nil)],
                         asked: [], now: Date()).footnote
    }
    #expect(footnote(.notInstalled) == Copy.AI.chooseFootnote)
    #expect(footnote(readyStatus) == nil)
    #expect(footnote(.notSignedIn) == nil)
    #expect(footnote(.error("The check did not answer.")) == nil)
    #expect(footnote(nil) == nil)
}

/// It answers for the picked engine, never the other: a missing CLI on the tile
/// beside the picked one is not what the card below is waiting for.
@MainActor
@Test func theFootnoteIsThePickedEnginesOwn() {
    func footnote(selected: EngineID) -> String? {
        AIState.chooseAI(selected: selected,
                         engines: [facts(.claude, status: .notInstalled, installation: .notFound),
                                   facts(.chatgpt, status: .notSignedIn)],
                         asked: [], now: Date()).footnote
    }
    #expect(footnote(selected: .claude) == Copy.AI.chooseFootnote)
    #expect(footnote(selected: .chatgpt) == nil)
}

/// The pick is remembered for the run: after it, Glint no longer moves the
/// selection by itself (`EngineChoice.onboardingSelection`).
@MainActor
@Test func aPickIsTheUsers() {
    let state = AIState()
    #expect(!state.userPicked)
    state.picked()
    #expect(state.userPicked)
}

// MARK: - What is checked is what is drawn (D45)

/// The cards the poll checks (`EngineChoice.paneChecks`, as `EngineSettings`
/// [App] feeds it) are exactly the cards each surface draws open: a check for
/// a card nobody sees would start `codex app-server` for nothing, and an open
/// card nobody checks never turns ready.
@MainActor
@Test func theCheckedCardsAreTheDrawnCards() {
    let signIns: [EngineSetup.DeviceCodeState] = [.idle, .requesting, .showing(sampleChallenge), .completed,
                                                  .failed("x"), .cancelled]
    let askedSets: [Set<EngineID>] = [[], [.claude], [.chatgpt], [.claude, .chatgpt]]
    for selected in EngineID.allCases {
        for asked in askedSets {
            for signIn in signIns {
                let engines = EngineID.allCases.map {
                    facts($0, status: .notSignedIn, signIn: $0 == selected ? .idle : signIn)
                }
                let signingIn = Set(engines.filter { $0.signIn.keepsItsCard }.map(\.engine))
                let checked = EngineChoice.paneChecks(selected: selected, explicitlyAsked: asked, signingIn: signingIn)
                let pane = Set(engines.compactMap { facts -> EngineID? in
                    let card = AIState.card(for: facts, selected: selected, asked: asked, now: Date())
                    if case .open = card.content { return facts.engine } else { return nil }
                })
                let step = Set(AIState.chooseAI(selected: selected, engines: engines, asked: asked, now: Date())
                    .cards.map(\.engine))
                let label = "\(selected) selected, asked \(asked.sorted { $0.rawValue < $1.rawValue }), other \(signIn)"
                #expect(pane == checked, "Settings › AI: \(label)")
                #expect(step == checked, "Choose your AI: \(label)")
            }
        }
    }
}
