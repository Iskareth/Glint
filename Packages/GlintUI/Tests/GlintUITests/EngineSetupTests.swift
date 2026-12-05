//  EngineSetupTests.swift — the engine card of Choose your AI and Settings ›
//  AI, and its poll (PLAN §3.7, §4.3; ENGINES §3.9; M6a D26, D39, D45).

import Foundation
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

private let signedIn = EngineStatus.ready(Account(email: "you@example.com", plan: "max"))

private let sampleSignIn = SetupGuide.Command(caption: "Sign in", text: "the-cli auth login")

/// A guide of the shape an engine's module supplies. The real commands are
/// engine knowledge, pinned verbatim where they live (`SetupGuideTests`
/// [Engines]); these only have to be told apart on the card.
private let sampleGuide = SetupGuide(
    install: [
        .init(caption: "Official installer", text: "fetch-the-cli --official"),
        .init(caption: "Or with a package manager", text: "pkg install the-cli"),
    ],
    connect: .terminal(sampleSignIn),
    signInAssurance: "Sign-in happens in the provider's own flow. Glint never sees your password or your token."
)

/// A guide whose Connect is the engine's own device-code sign-in, as Codex's
/// will be (PLAN §4.4).
private let deviceCodeGuide = SetupGuide(
    install: [.init(caption: "With a package manager", text: "pkg install the-other-cli")],
    connect: .inApp,
    signInAssurance: "Sign-in happens in the provider's own flow, in your browser."
)

private func makeCard(
    _ status: EngineStatus?,
    engine: EngineID = .claude,
    guide: SetupGuide? = sampleGuide,
    simulated: Bool = false
) -> EngineSetup.Card {
    EngineSetup.card(for: engine, guide: guide, status: status, isSimulated: simulated)
}

// MARK: - Which panel

@Test func theStatusChoosesThePanel() {
    #expect(EngineSetup.panel(guide: sampleGuide, status: nil) == .checking)
    #expect(EngineSetup.panel(guide: sampleGuide, status: .notInstalled) == .install)
    #expect(EngineSetup.panel(guide: sampleGuide, status: .notSignedIn) == .connect)
    #expect(EngineSetup.panel(guide: sampleGuide, status: signedIn) == .ready)
    #expect(EngineSetup.panel(guide: sampleGuide, status: .error("claude auth status did not answer.")) == .problem)
}

/// Codex is M4, and its module supplies no guide until then. Whatever its
/// slot reports — in simulated mode a `FakeEngine` that says "ready" — the
/// card does not offer a flow this build does not have.
@Test func anEngineWithNoGuideArrivesLaterWhateverItsSlotReports() {
    for engine in EngineID.allCases {
        for status in [nil, EngineStatus.notInstalled, .notSignedIn, signedIn, .error("x")] {
            let card = makeCard(status, engine: engine, guide: nil, simulated: true)
            #expect(card.panel == .later)
            #expect(card.status == "Arrives in a later update.")
            #expect(card.commands.isEmpty)
            #expect(!card.offersTerminal)
            #expect(card.footnote == nil, "a card with no flow has nothing to say about recorded answers")
        }
    }
}

/// Text only, the CLI names (PLAN §3.7, §11; DESIGN §9.1).
@Test func theCardsAreTitledWithTheCLINames() {
    #expect(makeCard(nil).title == "Claude Code CLI")
    #expect(makeCard(nil, engine: .chatgpt, guide: nil).title == "Codex CLI")
}

// MARK: - Install

/// The guide's install commands, all of them, in its order: the official
/// installer first.
@Test func theInstallPanelShowsTheGuidesInstallCommands() {
    let card = makeCard(.notInstalled)
    #expect(card.commands == sampleGuide.install)
    #expect(card.offersTerminal)
}

/// DESIGN §9.4's own sentence for a missing binary, not a second one.
@Test func theInstallPanelSaysWhatDESIGNSaysForAMissingBinary() {
    let card = makeCard(.notInstalled)
    #expect(card.status == "The Claude Code CLI isn't installed.")
    #expect(card.instruction?.contains("Terminal") == true)
}

// MARK: - Connect

@Test func theConnectPanelShowsTheGuidesSignIn() {
    let card = makeCard(.notSignedIn)
    #expect(card.commands == [sampleSignIn])
    #expect(card.offersTerminal)
    #expect(card.status == "You're not signed in to Claude.")
}

/// An engine that signs in inside Glint (Codex's isolated home, PLAN §4.4) has
/// no command to paste, so its Connect panel offers neither a command nor
/// Terminal — an Open Terminal button there would send the user to sign in a
/// CLI that Glint's engine does not use.
@Test func anInAppSignInOffersNoCommandAndNoTerminal() {
    let card = makeCard(.notSignedIn, engine: .chatgpt, guide: deviceCodeGuide)
    #expect(card.panel == .connect)
    #expect(card.status == "You're not signed in to ChatGPT.")
    #expect(card.commands.isEmpty)
    #expect(!card.offersTerminal)
    #expect(card.footnote == deviceCodeGuide.signInAssurance)
}

/// The one sentence this panel rests on — the sign-in is the provider's, and
/// Glint never handles a credential (THREAT-MODEL T6) — is the guide's, shown
/// whole. Claude's own wording is pinned in `SetupGuideTests` [Engines].
@Test func theConnectPanelShowsTheGuidesAssurance() {
    #expect(makeCard(.notSignedIn).footnote == sampleGuide.signInAssurance)
}

// MARK: - Nothing to paste

@Test func onlyTheInstallAndConnectPanelsOfferACommand() {
    let statuses: [EngineStatus?] = [nil, .notInstalled, .notSignedIn, signedIn, .error("x")]
    for status in statuses {
        let card = makeCard(status)
        let expectsCommands = card.panel == .install || card.panel == .connect
        #expect(card.commands.isEmpty == !expectsCommands, "\(card.panel)")
        #expect(card.offersTerminal == expectsCommands, "\(card.panel)")
    }
}

@Test func openTerminalOpensTerminal() {
    #expect(EngineSetup.terminalBundleIdentifier == "com.apple.Terminal")
}

// MARK: - The card's controls (DESIGN §9.5)

/// The card's own words, verbatim as DESIGN §9.5 records them: the card holds
/// no literal of its own (DESIGN §11 step 8).
@Test func theCardsControlsSayWhatDESIGNSays() {
    #expect(EngineSetup.openTerminalTitle == "Open Terminal")
    #expect(EngineSetup.copyTitle(copied: false) == "Copy")
    #expect(EngineSetup.copyTitle(copied: true) == "Copied")
    #expect(EngineSetup.copyLabel(for: sampleGuide.install[0]) == "Copy command: Official installer")
    #expect(EngineSetup.copyLabel(for: sampleSignIn) == "Copy command: Sign in")
}

/// VoiceOver names a copy button by what it copies, and never reads the
/// command out as its label — the command is its own text element already.
@Test func aCopyButtonIsNamedByItsCaptionNotItsCommand() {
    let commands = sampleGuide.install + [sampleSignIn]
    let labels = commands.map(EngineSetup.copyLabel(for:))
    for (command, label) in zip(commands, labels) {
        #expect(label.contains(command.caption), "\(label)")
        #expect(!label.contains(command.text), "\(label) reads the command out")
    }
    // One per command, so the rotor's list of buttons tells them apart.
    #expect(Set(labels).count == commands.count)
}

/// The repository's root, from this file: …/Packages/GlintUI/Tests/GlintUITests/.
private var repositoryRoot: URL {
    var root = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { root.deleteLastPathComponent() }
    return root
}

/// DESIGN §9.5 records this card's strings "so that §11 step 8 covers them
/// too" — every visible string verbatim in §9. The controls were missing from
/// it (M3 review); this keeps them there.
@Test func theCardsControlsAreRecordedInDESIGN() throws {
    let design = try String(contentsOf: repositoryRoot.appendingPathComponent("docs/DESIGN.md"), encoding: .utf8)
    guard let start = design.range(of: "### 9.5"),
          let end = design.range(of: "## 10.", range: start.upperBound ..< design.endIndex)
    else {
        Issue.record("DESIGN.md has no §9.5 before §10")
        return
    }
    let section = design[start.upperBound ..< end.lowerBound]
    let label = EngineSetup.copyLabel(for: .init(caption: "{caption}", text: "the command"))
    for string in [EngineSetup.openTerminalTitle, EngineSetup.copyTitle(copied: false),
                   EngineSetup.copyTitle(copied: true), label, EngineSetup.intro] {
        #expect(section.contains("`\(string)`"), "DESIGN §9.5 does not record `\(string)`")
    }
}

/// The card holds no user-facing literal of its own: every title and label it
/// shows comes from `EngineSetup`, where the test above and DESIGN §9.5 see
/// it. Read from the source, because the rendered labels cannot be asked for
/// here: SwiftUI publishes no accessibility tree to a process with no
/// assistive client — measured, a card hosted in a window reported none.
@Test func theCardHoldsNoLiteralOfItsOwn() throws {
    let url = repositoryRoot.appendingPathComponent("Packages/GlintUI/Sources/GlintUI/Views/EngineSetupCard.swift")
    let source = try String(contentsOf: url, encoding: .utf8)
    let code = source.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
    for call in ["Button(\"", "Text(\"", "accessibilityLabel(\"", "Label(\""] {
        let found = code.filter { $0.contains(call) }
        #expect(found.isEmpty, "EngineSetupCard holds a literal: \(found)")
    }
}

// MARK: - Ready

/// M6a: the account is the readout's (`READY · YOU@EXAMPLE.COM · MAX`,
/// uppercase by rendering, D39), not a second "Connected as …" line under it.
@Test func theReadyLineNamesTheAccountAndThePlan() {
    let card = makeCard(signedIn)
    #expect(card.status == "Ready · you@example.com · Max")
    #expect(card.readout == EngineReadout(.detected, "Ready · you@example.com · Max"))
    #expect(card.statusLine == nil, "the readout already names the account")
    #expect(card.footnote == nil)
}

@Test func theReadyLineSaysWhatTheCLIReportedAndNoMore() {
    #expect(EngineSetup.readyLine(Account(email: "you@example.com", plan: nil)) == "Ready · you@example.com")
    #expect(EngineSetup.readyLine(Account(email: nil, plan: "pro")) == "Ready · Pro")
    #expect(EngineSetup.readyLine(Account(email: nil, plan: nil)) == "Ready")
    #expect(EngineSetup.readyLine(nil) == "Ready")
    // Blank is absent, not an empty "Ready ·  · ".
    #expect(EngineSetup.readyLine(Account(email: "  ", plan: "")) == "Ready")
}

// MARK: - The readout (M6a, D39)

/// Every panel says its state as a readout, with a dot whose shape carries
/// it too: lit only when the engine can answer.
@Test func everyPanelHasItsReadout() {
    #expect(makeCard(nil).readout == EngineReadout(.checking, "Checking"))
    #expect(makeCard(.notInstalled).readout == EngineReadout(.missing, "Not found"))
    #expect(makeCard(.notSignedIn).readout == EngineReadout(.missing, "Not signed in"))
    #expect(makeCard(.error("x")).readout == EngineReadout(.missing, "Couldn't check"))
    #expect(makeCard(nil, guide: nil).readout == EngineReadout(.missing, "Not available"))
    for status in [nil, EngineStatus.notInstalled, .notSignedIn, .error("x")] {
        #expect(makeCard(status).readout.state != .detected, "\(String(describing: status))")
    }
}

/// The sentence under the readout is drawn where it says more: §9.4's
/// sentences and a failed check's line, never "Checking…" twice or the
/// account twice.
@Test func theStatusLineIsDrawnWhereItSaysMoreThanTheReadout() {
    #expect(makeCard(.notInstalled).statusLine == "The Claude Code CLI isn't installed.")
    #expect(makeCard(.notSignedIn).statusLine == "You're not signed in to Claude.")
    #expect(makeCard(.error("claude auth status did not answer.")).statusLine
        == "claude auth status did not answer.")
    #expect(makeCard(nil, guide: nil).statusLine == "Arrives in a later update.")
    #expect(makeCard(nil).statusLine == nil)
    #expect(makeCard(signedIn).statusLine == nil)
}

/// `Check again` wherever there is a flow to follow and the engine is not
/// ready (D26): it is how an npm or nvm install since launch is found.
@Test func checkAgainIsOfferedUntilTheEngineIsReady() {
    for status in [nil, EngineStatus.notInstalled, .notSignedIn, .error("x")] {
        #expect(makeCard(status).offersCheckAgain, "\(String(describing: status))")
    }
    #expect(!makeCard(signedIn).offersCheckAgain)
    #expect(!makeCard(.notInstalled, guide: nil).offersCheckAgain, "no flow, nothing to check again")
}

/// A tile, and the other card in Settings › AI, read the filesystem's answer
/// alone; not knowing yet is not "missing" (D26, D45).
@Test func theInstallationReadoutIsTheFilesystemsAnswer() {
    #expect(EngineSetup.installationReadout(.found) == EngineReadout(.detected, "Found"))
    #expect(EngineSetup.installationReadout(.notFound) == EngineReadout(.missing, "Not found"))
    #expect(EngineSetup.installationReadout(.unknown) == EngineReadout(.checking, "Checking"))
    #expect(EngineSetup.installationReadout(nil) == EngineReadout(.checking, "Checking"))
}

// MARK: - The model row (M6a)

private let claudeModels = [
    ModelInfo(id: "sonnet", displayName: "Sonnet", isDefault: true),
    ModelInfo(id: "opus", displayName: "Opus", isDefault: false),
]

/// The models by their own names, the chosen one marked — never by speed
/// (PLAN §3.6) — and only on the ready panel, only with a choice to make.
@Test func theModelRowIsDrawnOnlyWhenReadyWithAChoice() {
    let ready = EngineSetup.card(for: .claude, guide: sampleGuide, status: signedIn, isSimulated: false,
                                 models: claudeModels, checkedModel: "opus")
    #expect(ready.models == [.init(id: "sonnet", title: "Sonnet"), .init(id: "opus", title: "Opus ✓")])
    #expect(ready.modelLabel == "Opus")
    for status in [nil, EngineStatus.notInstalled, .notSignedIn, .error("x")] {
        let card = EngineSetup.card(for: .claude, guide: sampleGuide, status: status, isSimulated: false,
                                    models: claudeModels, checkedModel: "opus")
        #expect(card.models.isEmpty && card.modelLabel == nil, "\(card.panel)")
    }
    let one = EngineSetup.card(for: .claude, guide: sampleGuide, status: signedIn, isSimulated: false,
                               models: [claudeModels[0]], checkedModel: "sonnet")
    #expect(one.models.isEmpty && one.modelLabel == nil, "one model is no choice")
    // Nothing chosen and no default named: the label does not guess.
    let unnamed = [ModelInfo(id: "a", displayName: "A", isDefault: false),
                   ModelInfo(id: "b", displayName: "B", isDefault: false)]
    let unmarked = EngineSetup.card(for: .chatgpt, guide: sampleGuide, status: signedIn, isSimulated: false,
                                    models: unnamed, checkedModel: nil)
    #expect(unmarked.modelLabel == "Engine default")
    #expect(unmarked.models.allSatisfy { !$0.title.contains("✓") })
}

// MARK: - Problem

@Test func aProblemShowsItsFirstLineWhole() {
    #expect(EngineSetup.problemSentence("claude auth status did not answer.", engine: .claude)
        == "claude auth status did not answer.")
    // A version number is not the end of a sentence.
    #expect(EngineSetup.problemSentence("Unexpected answer from claude auth status: v2.1.278 ok", engine: .claude)
        == "Unexpected answer from claude auth status: v2.1.278 ok")
    // Leading blank lines and runs of whitespace go; the rest of the output stays out.
    #expect(EngineSetup.problemSentence("\n  first   line \nsecond line", engine: .claude) == "first line")
}

@Test func aLongProblemIsCappedAtTheProviderMessageLimit() {
    let long = String(repeating: "word ", count: 60)
    let sentence = EngineSetup.problemSentence(long, engine: .claude)
    #expect(sentence.count <= Copy.providerMessageLimit)
    #expect(sentence.hasSuffix("…"))
}

/// The cap exactly, with the ellipsis counted. The words above put the cut on
/// a space, and trimming it hides a cut one character too long; a line with no
/// whitespace near the cut does not.
@Test func theCapIsExactWhenNothingNearTheCutCanBeTrimmed() {
    let limit = Copy.providerMessageLimit
    let unbroken = EngineSetup.problemSentence(String(repeating: "x", count: 300), engine: .claude)
    #expect(unbroken.count == limit)
    #expect(unbroken == String(repeating: "x", count: limit - 1) + "…")

    // At the limit a line is whole; one past it, it is cut back to the limit.
    let atLimit = String(repeating: "x", count: limit)
    #expect(EngineSetup.problemSentence(atLimit, engine: .claude) == atLimit)
    #expect(EngineSetup.problemSentence(atLimit + "y", engine: .claude).count == limit)
}

@Test func anEmptyProblemStillSaysSomething() {
    #expect(EngineSetup.problemSentence("", engine: .claude) == "Glint couldn't check the Claude Code CLI.")
    #expect(EngineSetup.problemSentence(" \n\t", engine: .claude) == "Glint couldn't check the Claude Code CLI.")
    #expect(makeCard(.error("\n")).status == "Glint couldn't check the Claude Code CLI.")
}

// MARK: - Simulated

/// A `FakeEngine` reports whatever it was given; "Connected" from one is not a
/// sign-in, and the card says so.
@Test func aSimulatedEngineSaysItReplaysRecordings() {
    #expect(makeCard(signedIn, simulated: true).footnote == EngineSetup.recordedAnswersNote)
    #expect(makeCard(signedIn).footnote == nil)
}

// MARK: - The poll

private func next(
    _ status: EngineStatus?,
    since: Duration?,
    flow: Bool = true,
    step: Bool = true,
    window: Bool = true,
    expanded: Bool = true
) -> Duration? {
    EngineSetup.nextCheck(hasSetupFlow: flow, status: status, sinceLastCheck: since,
                          stepShowing: step, windowOnScreen: window, cardExpanded: expanded)
}

/// D26, D45: a card showing only its installation is never polled, whatever
/// its status and however long since its last check — a ChatGPT check starts
/// `codex app-server`, and a tile on screen is not a request for one. The
/// expanded card polls as before.
@Test func onlyTheExpandedCardPolls() {
    for status in [nil, EngineStatus.notInstalled, .notSignedIn, signedIn, .error("x")] {
        for since in [nil, Duration.seconds(30)] {
            #expect(next(status, since: since, expanded: false) == nil,
                    "\(String(describing: status)) polled while its card is closed")
            #expect(next(status, since: since, expanded: true) == .zero,
                    "\(String(describing: status)) not polled while its card is open")
        }
    }
}

@Test func thePollRunsOnlyWhileTheStepIsShowingInAWindowOnScreen() {
    for status in [nil, EngineStatus.notInstalled, .notSignedIn, .error("x")] {
        #expect(next(status, since: nil) == .zero)
        #expect(next(status, since: nil, step: false) == nil, "another step is showing")
        #expect(next(status, since: nil, window: false) == nil, "the window is closed or covered")
        #expect(next(status, since: nil, step: false, window: false) == nil)
    }
}

@Test func thePollNeverAsksAnEngineWithNoFlow() {
    #expect(next(.notInstalled, since: nil, flow: false) == nil)
    #expect(next(nil, since: .seconds(10), flow: false) == nil)
}

@Test func untilReadyItAsksEveryTwoSecondsFromTheEndOfTheLastCheck() {
    #expect(EngineSetup.pollInterval == .seconds(2))
    #expect(next(.notInstalled, since: .zero) == .seconds(2))
    #expect(next(.notSignedIn, since: .milliseconds(500)) == .milliseconds(1500))
    #expect(next(.notSignedIn, since: .seconds(2)) == .zero)
    #expect(next(.error("x"), since: .seconds(30)) == .zero)
}

/// Once when the step comes on screen, so a sign-out made elsewhere shows;
/// then nothing.
@Test func whenReadyItChecksOnceAndStops() {
    #expect(next(signedIn, since: nil) == .zero)
    #expect(next(signedIn, since: .seconds(5)) == .zero)
    #expect(next(signedIn, since: .zero) == nil)
    #expect(next(signedIn, since: .milliseconds(1999)) == nil)
}

/// Whatever restarted the loop — a flapping status, the window coming and
/// going — no check is made closer than the interval to the one before.
@Test func noTwoChecksAreEverCloserThanTheInterval() {
    let statuses: [EngineStatus?] = [nil, .notInstalled, .notSignedIn, signedIn, .error("x")]
    for status in statuses {
        for millis in stride(from: 0, to: 2000, by: 125) {
            let since = Duration.milliseconds(millis)
            guard let wait = next(status, since: since) else { continue }
            #expect(since + wait >= EngineSetup.pollInterval, "\(String(describing: status)) at \(millis) ms")
        }
    }
}

/// The App's loop, run on a timeline: install, then sign in, then stop.
@Test func aSetupSessionPollsUntilReadyAndThenStops() {
    // What `claude auth status` says at each check, in order.
    var answers: [EngineStatus] = [.notInstalled, .notInstalled, .notSignedIn, .notSignedIn, signedIn]
    var status: EngineStatus?
    var now = Duration.zero
    var lastCheck: Duration?
    var checks: [Duration] = []

    while let wait = next(status, since: lastCheck.map { now - $0 }) {
        now += wait
        guard !answers.isEmpty else {
            Issue.record("the poll kept asking after the engine was ready")
            break
        }
        status = answers.removeFirst()
        checks.append(now)
        lastCheck = now
    }

    #expect(checks == [.zero, .seconds(2), .seconds(4), .seconds(6), .seconds(8)])
    #expect(status == signedIn)
}

private func trigger(
    _ status: EngineStatus?,
    step: Bool = true,
    window: Bool = true,
    expanded: Bool = true
) -> EngineSetup.PollTrigger {
    EngineSetup.pollTrigger(status: status, stepShowing: step, windowOnScreen: window, cardExpanded: expanded)
}

@Test func thePollRestartsWhenTheStepComesOnScreenOrReadinessIsLost() {
    let open = trigger(.notSignedIn)
    // Going off screen cancels; coming back restarts.
    #expect(open != trigger(.notSignedIn, step: false))
    #expect(open != trigger(.notSignedIn, window: false))
    // So does a card closing, and opening again (D45: `Check`).
    #expect(open != trigger(.notSignedIn, expanded: false))
    // A sign-out seen while ready restarts the loop that had stopped.
    #expect(trigger(signedIn) != open)
    // Installed but not signed in is the same loop, not a restart (and so not
    // an extra check).
    #expect(trigger(.notInstalled) == open)
    #expect(trigger(.error("x")) == open)
}

@Test func thePollTriggerIsOnScreenOnlyWhenAllThreeAreTrue() {
    #expect(trigger(nil).onScreen)
    #expect(!trigger(nil, window: false).onScreen)
    #expect(!trigger(nil, step: false).onScreen)
    #expect(!trigger(nil, expanded: false).onScreen)
}

// MARK: - The installation look (review finding 11)

private func look(
    _ installation: EngineInstallation?,
    since: Duration?,
    step: Bool = true,
    window: Bool = true
) -> Duration? {
    EngineSetup.nextInstallationLook(installation: installation, sinceLastLook: since,
                                     stepShowing: step, windowOnScreen: window)
}

/// A tile follows its CLI while the step is on screen — the look is a
/// filesystem one, so every tile is looked at, open card or not — every two
/// seconds from the end of the last look until it is found; found, once when
/// the step comes on screen, then nothing.
@Test func aTileLooksForItsCLIUntilItIsFound() {
    for installation in [nil, EngineInstallation.notFound] {
        #expect(look(installation, since: nil) == .zero, "\(String(describing: installation)): not looked at first")
        #expect(look(installation, since: .zero) == EngineSetup.pollInterval)
        #expect(look(installation, since: .milliseconds(500)) == .milliseconds(1500))
        #expect(look(installation, since: .seconds(2)) == .zero)
    }
    #expect(look(.found, since: nil) == .zero)
    #expect(look(.found, since: .seconds(5)) == .zero)
    #expect(look(.found, since: .zero) == nil)
    #expect(look(.found, since: .milliseconds(1999)) == nil)
}

/// Review finding 11, second round: `unknown` is a login shell that has not
/// answered — timed out or failed — and a look then asks it again once its
/// back-off has passed (`LoginShell.retryAfter`, a minute), running the
/// user's whole profile each time, for the engine whose card is closed too.
/// So a tile that could not be told is looked at as a found one is: once when
/// the step comes on screen, then not again until it comes back, `Check
/// again` re-captures the shell, or the open card's own status check answers.
@Test func aTileWhoseLoginShellHasNotAnsweredIsLookedAtOncePerAppearance() {
    #expect(look(.unknown, since: nil) == .zero, "never looked at, and not looked at")
    #expect(look(.unknown, since: .seconds(5)) == .zero, "the step came back, and the tile was not looked at")
    #expect(look(.unknown, since: .zero) == nil, "looked at again straight after a look that could not tell")
    #expect(look(.unknown, since: .milliseconds(1999)) == nil)
}

/// Only while the step or pane is showing in a window on screen, and never two
/// looks closer than the interval, whatever restarted the loop.
@Test func aTileLooksOnlyOnScreenAndNeverCloserThanTheInterval() {
    for installation in [nil, EngineInstallation.notFound, .unknown, .found] {
        #expect(look(installation, since: nil, step: false) == nil, "another step is showing")
        #expect(look(installation, since: nil, window: false) == nil, "the window is closed or covered")
        for millis in stride(from: 0, to: 2000, by: 125) {
            let since = Duration.milliseconds(millis)
            guard let wait = look(installation, since: since) else { continue }
            #expect(since + wait >= EngineSetup.pollInterval, "\(String(describing: installation)) at \(millis) ms")
        }
    }
}

/// The look restarts when the step comes on screen and when an
/// installation it stopped at — found, or not known — turns not found, which
/// a look that has stopped would never see; and only then.
@Test func theInstallationLookRestartsOnScreenOrWhenFoundIsLost() {
    let missing = EngineSetup.installationLookTrigger(installation: .notFound, stepShowing: true, windowOnScreen: true)
    #expect(missing.onScreen)
    #expect(missing != EngineSetup.installationLookTrigger(installation: .notFound, stepShowing: false,
                                                           windowOnScreen: true))
    #expect(missing != EngineSetup.installationLookTrigger(installation: .notFound, stepShowing: true,
                                                           windowOnScreen: false))
    #expect(missing != EngineSetup.installationLookTrigger(installation: .found, stepShowing: true,
                                                           windowOnScreen: true))
    #expect(missing != EngineSetup.installationLookTrigger(installation: .unknown, stepShowing: true,
                                                           windowOnScreen: true),
            "a shell that answers at last after the look stopped at unknown does not restart it")
    #expect(missing == EngineSetup.installationLookTrigger(installation: nil, stepShowing: true,
                                                           windowOnScreen: true))
}

// MARK: - Rendering

/// Every panel draws — light on the glass, since M6a's card is Obsidian and
/// always dark (O1) — in the glass and the opaque contexts. The M3 test
/// rendered each panel in both appearances and checked the image had a size,
/// which white ink on a clear background has whether it drew or not; this
/// counts its lit pixels over the Obsidian stand-in (`AIPixels`).
@MainActor
@Test func everyPanelDrawsLightOnTheGlass() {
    let samples: [(EngineID, SetupGuide?, EngineStatus?)] = [
        (.claude, sampleGuide, nil), (.claude, sampleGuide, .notInstalled), (.claude, sampleGuide, .notSignedIn),
        (.claude, sampleGuide, signedIn), (.claude, sampleGuide, .error("claude auth status did not answer.")),
        (.chatgpt, nil, nil),
    ]
    for (engine, guide, status) in samples {
        for design in AIPixels.contexts {
            let card = makeCard(status, engine: engine, guide: guide)
            let lit = AIPixels.lit(EngineSetupCard(card: card).frame(width: Tokens.Obsidian.Content.width),
                                   design: design)
            #expect((lit ?? 0) >= AIPixels.cardMinimum,
                    "\(card.panel) lit \(lit ?? -1) pixels (opaque: \(design.opaqueChrome))")
        }
    }
}

// MARK: - The meter on the card (M4)

/// The usage line sits on the Connected panel and nowhere else: an engine
/// that cannot answer has no usage to speak of (DESIGN §9.5). Its bar comes
/// with it, never without it.
@Test func theUsageLineIsDrawnOnTheConnectedPanelOnly() {
    let line = "Claude · 23 % of the 5-hour limit"
    let connected = EngineSetup.card(for: .claude, guide: sampleGuide, status: signedIn, isSimulated: false,
                                     usageLine: line, usageFraction: 0.23)
    #expect(connected.usage == line)
    #expect(connected.usageFraction == 0.23)
    for guide in [sampleGuide, deviceCodeGuide] {
        for status in [nil, EngineStatus.notInstalled, .notSignedIn, .error("x")] {
            let card = EngineSetup.card(for: .chatgpt, guide: guide, status: status, isSimulated: false,
                                        usageLine: line, usageFraction: 0.23)
            #expect(card.usage == nil, "\(card.panel)")
            #expect(card.usageFraction == nil, "\(card.panel)")
        }
    }
    let later = EngineSetup.card(for: .chatgpt, guide: nil, status: signedIn, isSimulated: false, usageLine: line)
    #expect(later.usage == nil)
    // A caller that draws no meter gets none, and no bar without its line.
    #expect(makeCard(signedIn).usage == nil)
    let barOnly = EngineSetup.card(for: .claude, guide: sampleGuide, status: signedIn, isSimulated: false,
                                   usageFraction: 0.5)
    #expect(barOnly.usageFraction == nil)
}

/// The Connected panel with its usage line and bar draws more than without
/// them: the meter is on the card, not only in its values.
@MainActor
@Test func theConnectedPanelDrawsItsUsageLineAndBar() throws {
    let bare = EngineSetup.card(for: .claude, guide: sampleGuide, status: signedIn, isSimulated: false)
    let metered = EngineSetup.card(for: .claude, guide: sampleGuide, status: signedIn, isSimulated: false,
                                   usageLine: "Claude · 23 % of the 5-hour limit", usageFraction: 0.23)
    let width = Tokens.Obsidian.Content.width
    let without = try #require(AIPixels.lit(EngineSetupCard(card: bare).frame(width: width), design: AIPixels.glass))
    let with = try #require(AIPixels.lit(EngineSetupCard(card: metered).frame(width: width), design: AIPixels.glass))
    #expect(with > without + 300, "the usage line and bar added \(with - without) lit pixels")
}
