//  EngineChoiceTests.swift — which engine a launch selects, which model a
//  request carries, when an engine's models are loaded, and what is
//  remembered (ARCHITECTURE §3.6; PLAN §3.6, §7 M4).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private let both: Set<EngineID> = [.claude, .chatgpt]
private let claudeOnly: Set<EngineID> = [.claude]

private let offered = [
    ModelInfo(id: "first", displayName: "First", isDefault: false),
    ModelInfo(id: "house", displayName: "House", isDefault: true),
]

private let ready = EngineStatus.ready(Account(email: nil, plan: nil))

// MARK: - The selection

@Test func aRememberedSelectionIsRestoredWhileItsEngineIsRegistered() {
    #expect(EngineChoice.restoredSelection(stored: "chatgpt", registered: both) == .chatgpt)
    #expect(EngineChoice.restoredSelection(stored: "claude", registered: both) == .claude)
}

/// A build without ChatGPT's slot — or a remembered value from nowhere —
/// starts on the first engine it has, never on one that cannot answer.
@Test func aSelectionThatCannotBeHonouredFallsBackToTheFirstRegistered() {
    #expect(EngineChoice.restoredSelection(stored: "chatgpt", registered: claudeOnly) == .claude)
    #expect(EngineChoice.restoredSelection(stored: nil, registered: both) == .claude)
    #expect(EngineChoice.restoredSelection(stored: "grok", registered: both) == .claude)
    #expect(EngineChoice.restoredSelection(stored: nil, registered: [.chatgpt]) == .chatgpt)
    #expect(EngineChoice.restoredSelection(stored: nil, registered: []) == .claude)
}

// MARK: - The model a request carries

/// No model name of Glint's: with no choice the request asks for the
/// engine's own default, which the engine resolves (ARCHITECTURE §2.1 rule 2).
/// The M3 registry fell back to "sonnet", which ChatGPT would have been sent.
@Test func withNoChoiceARequestCarriesTheEnginesOwnDefault() {
    #expect(EngineChoice.model(chosen: nil, offered: []) == Request.engineDefaultModel)
    #expect(EngineChoice.model(chosen: nil, offered: offered) == Request.engineDefaultModel)
    #expect(EngineChoice.model(chosen: "", offered: offered) == Request.engineDefaultModel)
}

@Test func aChoiceStillOnOfferIsCarried() {
    #expect(EngineChoice.model(chosen: "first", offered: offered) == "first")
}

/// The models load lazily, so a remembered choice is carried before the
/// engine has said what it offers — and dropped once it says it no longer
/// offers it.
@Test func aChoiceIsTheUsersUntilTheEngineSaysOtherwise() {
    #expect(EngineChoice.model(chosen: "first", offered: []) == "first")
    #expect(EngineChoice.model(chosen: "retired", offered: offered) == Request.engineDefaultModel)
}

@Test func theCheckMarkFollowsWhatARequestWouldCarry() {
    #expect(EngineChoice.checkedModel(chosen: "first", offered: offered) == "first")
    // The engine's own default is marked as the model it names its default.
    #expect(EngineChoice.checkedModel(chosen: nil, offered: offered) == "house")
    #expect(EngineChoice.checkedModel(chosen: "retired", offered: offered) == "house")
    // Nothing named a default: nothing is marked rather than a guess.
    let noDefault = offered.map { ModelInfo(id: $0.id, displayName: $0.displayName, isDefault: false) }
    #expect(EngineChoice.checkedModel(chosen: nil, offered: noDefault) == nil)
}

// MARK: - An action's model (M5 lane A1)

private let claudeOffer = [
    ModelInfo(id: "sonnet", displayName: "Sonnet", isDefault: true),
    ModelInfo(id: "opus", displayName: "Opus", isDefault: false),
]

/// `claude:opus` run on ChatGPT — after `Use ChatGPT instead` — carries
/// ChatGPT's own model, never `opus`, which ChatGPT cannot serve. Mutation:
/// apply the pinned model regardless of engine.
@Test func pinnedModelNeverCrossesEngines() {
    let onChatGPT = EngineChoice.requestModel(pinned: "opus", pinEngine: .claude, runningOn: .chatgpt,
                                              chosen: "first", offered: offered)
    #expect(onChatGPT == ModelRequest(model: "first", pinnedModelUnavailable: false))
    let withNoChoice = EngineChoice.requestModel(pinned: "opus", pinEngine: .claude, runningOn: .chatgpt,
                                                 chosen: nil, offered: [])
    #expect(withNoChoice == ModelRequest(model: Request.engineDefaultModel, pinnedModelUnavailable: false))
    // On its own engine the pin applies, whatever the user chose there.
    let onClaude = EngineChoice.requestModel(pinned: "opus", pinEngine: .claude, runningOn: .claude,
                                             chosen: "sonnet", offered: claudeOffer)
    #expect(onClaude == ModelRequest(model: "opus", pinnedModelUnavailable: false))
}

/// Once the engine has said what it offers, a pinned id it does not offer
/// gives way to the engine's own default — not the user's choice — and says
/// so. Mutation: pass the id through regardless of the offer.
@Test func aPinnedModelMissingFromAKnownOfferFallsBackToTheDefault() {
    let missing = EngineChoice.requestModel(pinned: "opus-9", pinEngine: .claude, runningOn: .claude,
                                            chosen: "opus", offered: claudeOffer)
    #expect(missing == ModelRequest(model: Request.engineDefaultModel, pinnedModelUnavailable: true))
}

/// Before the offer is loaded the id passes through, as the user's own
/// choice does; the engine resolves it.
@Test func aPinnedModelPassesThroughAnUnknownOffer() {
    let unknown = EngineChoice.requestModel(pinned: "gpt-6", pinEngine: .chatgpt, runningOn: .chatgpt,
                                            chosen: nil, offered: [])
    #expect(unknown == ModelRequest(model: "gpt-6", pinnedModelUnavailable: false))
}

/// A pin with no model, or no pin at all, is the user's Engine ▸ Model.
@Test func withoutAPinnedModelTheUsersChoiceStands() {
    #expect(EngineChoice.requestModel(pinned: nil, pinEngine: .claude, runningOn: .claude, chosen: "opus",
                                      offered: claudeOffer) == ModelRequest(model: "opus",
                                                                            pinnedModelUnavailable: false))
    #expect(EngineChoice.requestModel(pinned: nil, pinEngine: nil, runningOn: .claude, chosen: "retired",
                                      offered: claudeOffer) == ModelRequest(model: Request.engineDefaultModel,
                                                                            pinnedModelUnavailable: false))
    #expect(EngineChoice.requestModel(pinned: "", pinEngine: .claude, runningOn: .claude, chosen: nil,
                                      offered: claudeOffer).model == Request.engineDefaultModel)
}

// MARK: - Whether a model reads images (M5)

private let mixedOffer = [
    ModelInfo(id: "sees", displayName: "Sees", isDefault: false, acceptsImages: true),
    ModelInfo(id: "blind", displayName: "Blind", isDefault: true, acceptsImages: false),
]

/// A listed model says for itself; the engine's own default is the model the
/// offer names its default. Mutation: read `acceptsImages` off the first
/// model whatever the request names.
@Test func aListedModelSaysWhetherItReadsImages() {
    #expect(EngineChoice.acceptsImages(model: "sees", offered: mixedOffer))
    #expect(!EngineChoice.acceptsImages(model: "blind", offered: mixedOffer))
    #expect(!EngineChoice.acceptsImages(model: Request.engineDefaultModel, offered: mixedOffer))
}

/// A model the offer does not name — or an offer not loaded yet, or one with
/// no default — is taken to read images: the engine refuses an image turn
/// it cannot take before anything is written, and the popover offers `Send
/// without screenshot`. Mutation: treat an unknown model as `false`.
@Test func anUnknownModelIsTakenToReadImages() {
    #expect(EngineChoice.acceptsImages(model: "unlisted", offered: mixedOffer))
    #expect(EngineChoice.acceptsImages(model: "anything", offered: []))
    #expect(EngineChoice.acceptsImages(model: Request.engineDefaultModel, offered: []))
    let noDefault = [ModelInfo(id: "blind", displayName: "Blind", isDefault: false, acceptsImages: false)]
    #expect(EngineChoice.acceptsImages(model: Request.engineDefaultModel, offered: noDefault))
}

// MARK: - The model a follow-up continues on (M5 lane A1)

/// After a chip pinned to `claude:opus`, the field below its answer continues
/// that conversation — on Opus, whatever Engine ▸ Model says, since the
/// conversation's process runs it — and What's sent names Opus. Mutation:
/// take the user's model whatever the last turn carried.
@Test func aFollowUpKeepsThePinnedModelOfItsConversation() {
    let lastTurn = TurnRoute(engine: .claude, model: "opus", acceptsImages: true)
    let route = EngineChoice.conversationRoute(on: .claude, lastTurn: lastTurn, chosen: "sonnet",
                                               offered: claudeOffer)
    #expect(route == TurnRoute(engine: .claude, model: "opus", acceptsImages: true))
}

/// A last turn on the other engine says nothing about this one's model: the
/// user's Engine ▸ Model there, never a model id that crossed engines.
/// Mutation: drop the engine comparison.
@Test func aFollowUpOnAnotherEngineTakesTheUsersModel() {
    let lastTurn = TurnRoute(engine: .chatgpt, model: "gpt-5.5", acceptsImages: true)
    let route = EngineChoice.conversationRoute(on: .claude, lastTurn: lastTurn, chosen: "sonnet",
                                               offered: claudeOffer)
    #expect(route.model == "sonnet")
    #expect(route.engine == .claude)
}

/// With no turn to go by, the user's choice as a request would carry it: a
/// choice the known offer lacks, or none, is the engine's own default.
/// Mutation: pass `chosen` through without the offer.
@Test func withNoTurnToGoByAFollowUpTakesTheUsersModel() {
    #expect(EngineChoice.conversationRoute(on: .claude, lastTurn: nil, chosen: "sonnet",
                                           offered: claudeOffer).model == "sonnet")
    #expect(EngineChoice.conversationRoute(on: .claude, lastTurn: nil, chosen: "retired",
                                           offered: claudeOffer).model == Request.engineDefaultModel)
    #expect(EngineChoice.conversationRoute(on: .claude, lastTurn: nil, chosen: nil,
                                           offered: claudeOffer).model == Request.engineDefaultModel)
}

/// Whether the capture button is offered below an answer follows the model
/// the conversation runs, read from the offer as it is now — not the
/// user's choice, and not what the last turn's route said when the offer
/// may not have been loaded. Mutation: read `acceptsImages` for `chosen`.
@Test func aFollowUpsImagesFollowTheConversationsModel() {
    let lastTurn = TurnRoute(engine: .claude, model: "blind", acceptsImages: true)
    let route = EngineChoice.conversationRoute(on: .claude, lastTurn: lastTurn, chosen: "sees",
                                               offered: mixedOffer)
    #expect(route == TurnRoute(engine: .claude, model: "blind", acceptsImages: false))
    let onDefault = TurnRoute(engine: .claude, model: Request.engineDefaultModel, acceptsImages: true)
    #expect(!EngineChoice.conversationRoute(on: .claude, lastTurn: onDefault, chosen: "sees",
                                            offered: mixedOffer).acceptsImages)
}

// MARK: - When models are loaded

/// Turning ready — a sign-in finished in Choose your AI — loads, selected or
/// not: Codex lists no models before sign-in, so the list taken at launch or
/// selection was empty.
@Test func aStatusThatTurnsReadyLoadsTheModels() {
    for previous in [EngineStatus.notInstalled, .notSignedIn, .error("x")] {
        for isSelected in [true, false] {
            #expect(EngineChoice.loadsModels(previous: previous, now: ready, isSelected: isSelected,
                                             hasModels: false))
            #expect(EngineChoice.loadsModels(previous: previous, now: ready, isSelected: isSelected,
                                             hasModels: true))
        }
    }
}

/// Launch: every engine's first status arrives from nothing. Only the
/// selected engine's models are loaded then, and only if its launch load
/// came back empty — another engine's are never listed at launch, because
/// listing them spawns its process (ARCHITECTURE §3.6).
@Test func theFirstStatusAfterLaunchLoadsNothingForAnotherEngine() {
    #expect(!EngineChoice.loadsModels(previous: nil, now: ready, isSelected: false, hasModels: false))
    #expect(!EngineChoice.loadsModels(previous: nil, now: ready, isSelected: true, hasModels: true))
    #expect(EngineChoice.loadsModels(previous: nil, now: ready, isSelected: true, hasModels: false))
}

@Test func onlyAReadyEngineIsAskedForItsModels() {
    for now in [EngineStatus.notInstalled, .notSignedIn, .error("x"), nil] {
        for previous in [EngineStatus.notInstalled, .notSignedIn, .error("x"), ready, nil] {
            #expect(!EngineChoice.loadsModels(previous: previous, now: now, isSelected: true, hasModels: false))
        }
    }
}

@Test func readyToReadyRetriesOnlyTheSelectedEnginesEmptyList() {
    #expect(!EngineChoice.loadsModels(previous: ready, now: ready, isSelected: false, hasModels: false))
    #expect(!EngineChoice.loadsModels(previous: ready, now: ready, isSelected: true, hasModels: true))
    #expect(EngineChoice.loadsModels(previous: ready, now: ready, isSelected: true, hasModels: false))
}

// MARK: - Which statuses are checked unasked

/// Launch, activation and wake check the selected engine only. ChatGPT's
/// check starts `codex app-server`, which lives a minute and writes its
/// stores into Glint's `CODEX_HOME` (ENGINES §4.8): spent at every
/// activation of a user who never picks ChatGPT, it is the warm process
/// ARCHITECTURE §3.6 keeps off `other`. The other engine is asked when
/// Choose your AI shows its card and when a row could offer the switch
/// (`SessionRules.checksOtherEngineFirst`).
@Test func aRoutineCheckAsksOnlyTheSelectedEngine() {
    #expect(EngineChoice.routineStatusChecks(selected: .claude, registered: both) == [.claude])
    #expect(EngineChoice.routineStatusChecks(selected: .chatgpt, registered: both) == [.chatgpt])
    // Nothing registered for the selection: nothing to ask.
    #expect(EngineChoice.routineStatusChecks(selected: .chatgpt, registered: claudeOnly).isEmpty)
}

// MARK: - Retiring the engine switched away from

/// Checked when the idle moment comes: switched away and straight back, the
/// engine is current again and keeps its warm process.
@Test func anEngineIsRetiredOnlyIfItIsStillNotSelected() {
    #expect(EngineChoice.retires(.claude, selectedNow: .chatgpt, signInUnderWay: false))
    #expect(!EngineChoice.retires(.claude, selectedNow: .claude, signInUnderWay: false))
}

/// A menu switch away from an engine whose in-app sign-in is under way — a
/// code being fetched or on screen, perhaps half typed in the browser — does
/// not end it: shutting the process down killed the code (M4 review, finding
/// 10). The engine's own teardown ends that process once the sign-in is over.
@Test func anEngineSigningInIsNotRetired() {
    #expect(!EngineChoice.retires(.chatgpt, selectedNow: .claude, signInUnderWay: true))
    #expect(!EngineChoice.retires(.chatgpt, selectedNow: .chatgpt, signInUnderWay: true))
    // Over — completed, failed, cancelled — it is retired as any other.
    #expect(EngineChoice.retires(.chatgpt, selectedNow: .claude, signInUnderWay: false))
}

/// What the registry asks with: whether the sign-in state it holds for the
/// engine is under way. Only fetching or showing a code is.
@Test func onlyACodeBeingFetchedOrShownHoldsTheRetire() {
    let challenge = DeviceCodeChallenge(verificationURL: URL(fileURLWithPath: "/"), userCode: "QWER-7531")
    let held: [EngineSetup.DeviceCodeState] = [.requesting, .showing(challenge)]
    let free: [EngineSetup.DeviceCodeState] = [.idle, .completed, .failed("x"), .cancelled]
    for state in held {
        #expect(!EngineChoice.retires(.chatgpt, selectedNow: .claude, signInUnderWay: state.isUnderWay), "\(state)")
    }
    for state in free {
        #expect(EngineChoice.retires(.chatgpt, selectedNow: .claude, signInUnderWay: state.isUnderWay), "\(state)")
    }
}

// MARK: - What is remembered

/// The calling test's own suite (`withScratchDefaults`).
@MainActor
private func withDefaults(test: String = #function, _ body: (UserDefaults) throws -> Void) rethrows {
    try withScratchDefaults(test: test, body)
}

@MainActor
@Test func theSelectionAndTheModelsAreKeptUnderTheirKeys() {
    withDefaults { defaults in
        let preferences = EnginePreferences(defaults: defaults, writes: true)
        preferences.setSelected(.chatgpt)
        preferences.setChosenModel("first", for: .chatgpt)

        #expect(defaults.string(forKey: "engine.selected") == "chatgpt")
        #expect(defaults.string(forKey: "model.chatgpt") == "first")
        #expect(preferences.selectedEngine(registered: both) == .chatgpt)
        #expect(preferences.chosenModel(for: .chatgpt) == "first")
        #expect(preferences.chosenModel(for: .claude) == nil)
    }
}

/// Simulated mode shares the live build's defaults: what it chooses must not
/// become the live build's choice at its next launch.
@MainActor
@Test func aSimulatedRunReadsThePreferencesAndWritesNone() {
    withDefaults { defaults in
        defaults.set("chatgpt", forKey: "engine.selected")
        defaults.set("live-choice", forKey: "model.claude")
        let simulated = EnginePreferences(defaults: defaults, writes: false)

        #expect(simulated.selectedEngine(registered: both) == .chatgpt)
        #expect(simulated.chosenModel(for: .claude) == "live-choice")

        simulated.setSelected(.claude)
        simulated.setChosenModel("replayed", for: .claude)
        #expect(defaults.string(forKey: "engine.selected") == "chatgpt")
        #expect(defaults.string(forKey: "model.claude") == "live-choice")
    }
}

@MainActor
@Test func aBlankRememberedModelIsNoChoice() {
    withDefaults { defaults in
        defaults.set("", forKey: "model.claude")
        #expect(EnginePreferences(defaults: defaults, writes: true).chosenModel(for: .claude) == nil)
    }
}

// MARK: - Choose your AI and Settings › AI (M6a, D24, D26, D45)

private func installations(_ claude: EngineInstallation?, _ chatgpt: EngineInstallation?)
    -> [EngineID: EngineInstallation]
{
    var found: [EngineID: EngineInstallation] = [:]
    found[.claude] = claude
    found[.chatgpt] = chatgpt
    return found
}

/// D26: Glint moves the selection only off an engine whose CLI is not on this
/// Mac, onto one whose CLI is — and never once the user has picked. An engine
/// that is installed but signed out is still the user's choice: its card
/// offers the sign-in.
@Test func onboardingSelectionSwitchesOnlyFromAMissingEngine() {
    #expect(EngineChoice.onboardingSelection(selected: .claude, installations: installations(.notFound, .found),
                                             userPicked: false) == .chatgpt)
    #expect(EngineChoice.onboardingSelection(selected: .chatgpt, installations: installations(.found, .notFound),
                                             userPicked: false) == .claude)
    // Installed — signed in or not, which the filesystem cannot say and
    // nothing asks — stays selected.
    #expect(EngineChoice.onboardingSelection(selected: .claude, installations: installations(.found, .found),
                                             userPicked: false) == nil)
    // Nothing to move to.
    #expect(EngineChoice.onboardingSelection(selected: .claude, installations: installations(.notFound, .notFound),
                                             userPicked: false) == nil)
    #expect(EngineChoice.onboardingSelection(selected: .claude, installations: installations(.notFound, .unknown),
                                             userPicked: false) == nil)
    // A look that could not finish is not "missing".
    #expect(EngineChoice.onboardingSelection(selected: .claude, installations: installations(.unknown, .found),
                                             userPicked: false) == nil)
    #expect(EngineChoice.onboardingSelection(selected: .claude, installations: installations(nil, .found),
                                             userPicked: false) == nil)
    // The user's pick stands, whatever the filesystem says.
    #expect(EngineChoice.onboardingSelection(selected: .claude, installations: installations(.notFound, .found),
                                             userPicked: true) == nil)
}

/// D26: only a sign-in replaces the warm process — not installed or not
/// signed in turning ready — never the first status after launch, ready
/// again, or a failed check answering again.
@Test func respawnsAfterSignInOnlyOnTheTransition() {
    #expect(EngineChoice.respawnsAfterSignIn(previous: .notSignedIn, now: ready))
    #expect(EngineChoice.respawnsAfterSignIn(previous: .notInstalled, now: ready))
    #expect(!EngineChoice.respawnsAfterSignIn(previous: nil, now: ready), "the first status after launch")
    #expect(!EngineChoice.respawnsAfterSignIn(previous: ready, now: ready), "ready, again")
    #expect(!EngineChoice.respawnsAfterSignIn(previous: .error("x"), now: ready), "a check that failed")
    let statuses: [EngineStatus?] = [nil, .notInstalled, .notSignedIn, ready, .error("x")]
    for previous in statuses {
        for now in [nil, EngineStatus.notInstalled, .notSignedIn, .error("x")] {
            #expect(!EngineChoice.respawnsAfterSignIn(previous: previous, now: now),
                    "\(String(describing: previous)) → \(String(describing: now))")
        }
    }
}

/// D26 fed what the registry feeds it: each status is compared with the last
/// one that answered (`lastAnswer`), so a sign-in seen through a failed check
/// — `claude auth status` timing out under load while the user signs in in
/// Terminal, or a check failing during the in-app sign-in, which the card is
/// built to ride out — still replaces the process spawned before it, which
/// carries no account (review finding 7). Ready again through a failed check
/// is still not a sign-in, and neither is a first status that failed.
@Test func aSignInSeenThroughAFailedCheckStillRespawns() {
    func respawns(_ sequence: [EngineStatus]) -> [Bool] {
        var answered: EngineStatus?
        return sequence.map { status in
            defer { answered = EngineChoice.lastAnswer(before: answered, now: status) }
            return EngineChoice.respawnsAfterSignIn(previous: answered, now: status)
        }
    }
    #expect(respawns([.notSignedIn, .error("timed out"), ready]) == [false, false, true])
    #expect(respawns([.notInstalled, .error("x"), .error("y"), ready]) == [false, false, false, true])
    #expect(respawns([.notSignedIn, ready]) == [false, true])
    #expect(respawns([ready, .error("x"), ready]) == [false, false, false], "ready again")
    #expect(respawns([.error("x"), ready]) == [false, false], "the first answer after launch")
    #expect(respawns([.notSignedIn, ready, .error("x"), ready]) == [false, true, false, false], "one sign-in, once")
    #expect(EngineChoice.lastAnswer(before: .notSignedIn, now: .error("x")) == .notSignedIn)
    #expect(EngineChoice.lastAnswer(before: .notSignedIn, now: ready) == ready)
    #expect(EngineChoice.lastAnswer(before: ready, now: .notSignedIn) == .notSignedIn)
    #expect(EngineChoice.lastAnswer(before: nil, now: .error("x")) == nil)
}

/// D45: the pane appearing asks the selected engine and no other; the other
/// is asked once the user expands, checks or selects it, or while its
/// sign-in is under way.
@Test func thePaneChecksOnlyTheSelectedEngineUntilAsked() {
    #expect(EngineChoice.paneChecks(selected: .claude, explicitlyAsked: [], signingIn: []) == [.claude])
    #expect(EngineChoice.paneChecks(selected: .chatgpt, explicitlyAsked: [], signingIn: []) == [.chatgpt])
    #expect(EngineChoice.paneChecks(selected: .claude, explicitlyAsked: [.chatgpt], signingIn: []) == both)
    #expect(EngineChoice.paneChecks(selected: .claude, explicitlyAsked: [.claude], signingIn: []) == [.claude])
}

/// OWNER-CHECKS 27, restated for M6a: mid-sign-in on ChatGPT, Claude picked
/// in `Engine ▸` — the ChatGPT card stays open with its code, and keeps being
/// checked, though nobody expanded it.
@Test func aSignInUnderWayKeepsItsCardOpen() {
    #expect(EngineChoice.cardIsOpen(engine: .chatgpt, selected: .claude, expanded: false, signInUnderWay: true))
    #expect(EngineChoice.paneChecks(selected: .claude, explicitlyAsked: [], signingIn: [.chatgpt]).contains(.chatgpt))
    // The rest of the rule: the selected card is open, an expanded one is,
    // and the other engine's is not by itself.
    #expect(EngineChoice.cardIsOpen(engine: .claude, selected: .claude, expanded: false, signInUnderWay: false))
    #expect(EngineChoice.cardIsOpen(engine: .chatgpt, selected: .claude, expanded: true, signInUnderWay: false))
    #expect(!EngineChoice.cardIsOpen(engine: .chatgpt, selected: .claude, expanded: false, signInUnderWay: false))

    // A sign-in needs its card until a status check confirms it: fetching a
    // code, showing it, and finished in the browser — the check that turns
    // the card ready runs only while the card is open (review finding 0).
    let needsItsCard: [DeviceCodeState] = [.requesting, .showing(sampleChallenge), .completed]
    for state in needsItsCard {
        #expect(state.keepsItsCard, "\(state)")
        #expect(EngineChoice.cardIsOpen(engine: .chatgpt, selected: .claude, expanded: false,
                                        signInUnderWay: state.keepsItsCard), "\(state)")
    }
    // An ended attempt opens nothing by itself — it outlives the visit; the
    // code the user asked for keeps a failure's card for that visit
    // (`AIState.ask`).
    let ended: [DeviceCodeState] = [.idle, .failed("Sign-in didn't finish."), .cancelled]
    for state in ended {
        #expect(!state.keepsItsCard, "\(state)")
    }
    // The process's rule is not the card's: a completed sign-in no longer
    // holds the engine's process, so retiring it may go ahead.
    #expect(EngineChoice.retires(.chatgpt, selectedNow: .claude, signInUnderWay: DeviceCodeState.completed.isUnderWay))
}

/// D24: on warms now, off ends the warm process in its lane, the same value
/// twice does nothing.
@Test func keepWarmOnWarmsAndOffEndsTheWarmProcess() {
    #expect(EngineChoice.keepWarmChange(from: false, to: true) == .warmNow)
    #expect(EngineChoice.keepWarmChange(from: true, to: false) == .endWarmProcess)
    #expect(EngineChoice.keepWarmChange(from: true, to: true) == nil)
    #expect(EngineChoice.keepWarmChange(from: false, to: false) == nil)
}

/// D24, review finding 10: turning keep-warm off ends the warm process only
/// while the setting is still off when the lane's moment comes **and** no
/// in-app sign-in is under way on the engine — a code being fetched or on
/// screen runs in that process, and ending it killed a code the user may be
/// typing in the browser (`retires` keeps the same rule for a switch). The
/// engine's own teardown, or the respawn after the sign-in, ends it later.
@Test func keepWarmOffEndsNothingWhileASignInIsUnderWay() {
    #expect(EngineChoice.endsWarmProcess(keepWarm: false, signInUnderWay: false))
    #expect(!EngineChoice.endsWarmProcess(keepWarm: false, signInUnderWay: true))
    // Turned back on meanwhile: the process — maybe warmed afresh — stays.
    #expect(!EngineChoice.endsWarmProcess(keepWarm: true, signInUnderWay: false))
    #expect(!EngineChoice.endsWarmProcess(keepWarm: true, signInUnderWay: true))
    // What the registry asks with: only fetching or showing a code holds it.
    let held: [DeviceCodeState] = [.requesting, .showing(sampleChallenge)]
    let free: [DeviceCodeState] = [.idle, .completed, .failed("Sign-in didn't finish."), .cancelled]
    for state in held {
        #expect(!EngineChoice.endsWarmProcess(keepWarm: false, signInUnderWay: state.isUnderWay), "\(state)")
    }
    for state in free {
        #expect(EngineChoice.endsWarmProcess(keepWarm: false, signInUnderWay: state.isUnderWay), "\(state)")
    }
}

// MARK: - The effort (M10a)

/// Each engine's effort is kept under its own key, Low until chosen; a
/// stored word that is not one of the three offered — damaged, or the CLIs'
/// `xhigh` and `max`, which the list does not offer — reads as Low, so no
/// usage is spent that the user did not choose. Simulated mode writes none.
/// Mutations: default to Medium; let `max` through.
@MainActor
@Test func theEffortIsKeptPerEngineAndLowUnlessChosen() {
    withDefaults { defaults in
        let preferences = EnginePreferences(defaults: defaults, writes: true)
        #expect(preferences.chosenEffort(for: .claude) == .low)
        preferences.setChosenEffort(.high, for: .claude)
        #expect(defaults.string(forKey: "effort.claude") == "high")
        #expect(preferences.chosenEffort(for: .claude) == .high)
        #expect(preferences.chosenEffort(for: .chatgpt) == .low, "per engine")
        for damage in ["max", "xhigh", "HIGH", "", "fast"] {
            defaults.set(damage, forKey: "effort.chatgpt")
            #expect(preferences.chosenEffort(for: .chatgpt) == .low, "\(damage)")
        }
        let simulated = EnginePreferences(defaults: defaults, writes: false)
        simulated.setChosenEffort(.medium, for: .claude)
        #expect(defaults.string(forKey: "effort.claude") == "high")
    }
    #expect(EngineChoice.offeredEfforts == [.low, .medium, .high])
    #expect(Copy.ModelEffort.effortDetail(.low) == "Default")
    #expect(Copy.ModelEffort.effortDetail(.high) == "Uses more of your plan")
    #expect(Copy.ModelEffort.actsFixed.contains("Sonnet at low effort"))
}
