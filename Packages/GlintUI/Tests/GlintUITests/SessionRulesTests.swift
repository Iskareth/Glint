//  SessionRulesTests.swift — what `Coordinator` decides about a turn that two
//  engines can run (PLAN §7 M4: "switching engines mid-session";
//  THREAT-MODEL T19).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintUI

private let ready = EngineStatus.ready(Account(email: nil, plan: nil))

private let everyKind: [EngineError.Kind] = [
    .notInstalled, .notSignedIn, .noPlanAccess, .shellUnavailable, .rateLimit, .overloaded, .billing,
    .authFailed, .invariantFailed, .processDied, .protocolDrift, .cliChanged, .toolInAnswer, .managed, .busy,
    .emptyResult, .timedOut,
]

private let everyAction: [ErrorAction] = [
    .openSetup, .showInstallHelp, .connect, .useOtherEngine(.claude), .useOtherEngine(.chatgpt),
    .runSelfTest(.claude), .runSelfTest(.chatgpt), .howToUpdate, .checkForUpdates, .tryAgain, .copyInstead, .paste,
    .openSystemSettings, .sendWithoutScreenshot, .openScreenshotSetup,
]

// MARK: - Which engine an error is about

/// The menu says Claude; the follow-up went to ChatGPT, which holds the
/// conversation, and hit its limit. The row names ChatGPT and offers Claude
/// — the M3 label named the selected engine and offered the one that failed.
@Test func anErrorIsLabelledWithTheEngineThatRanTheTurn() {
    let limit = EngineError(kind: .rateLimit, message: "You've reached your usage limit.")
    let situation = SessionRules.errorSituation(
        for: limit, turnEngine: .chatgpt, selected: .claude,
        statuses: [.claude: ready, .chatgpt: ready]
    )
    #expect(situation == .engine(kind: .rateLimit, engine: .chatgpt, otherEngineReady: true,
                                 providerMessage: "You've reached your usage limit."))
    #expect(Copy.error(situation).action == .useOtherEngine(.claude))
}

/// The switch is offered on the turn engine's *other* being ready — not the
/// selected engine's other, which after a menu switch is the failing one.
@Test func theSwitchIsOfferedOnlyWhenTheRunningEnginesOtherIsReady() {
    let limit = EngineError(kind: .rateLimit, message: "Limit.")
    let otherSignedOut = SessionRules.errorSituation(
        for: limit, turnEngine: .chatgpt, selected: .claude,
        statuses: [.claude: .notSignedIn, .chatgpt: ready]
    )
    #expect(otherSignedOut == .engine(kind: .rateLimit, engine: .chatgpt, otherEngineReady: false,
                                      providerMessage: "Limit."))
    let otherUnknown = SessionRules.errorSituation(for: limit, turnEngine: .claude, selected: .claude,
                                                   statuses: [.claude: ready])
    #expect(otherUnknown == .engine(kind: .rateLimit, engine: .claude, otherEngineReady: false,
                                    providerMessage: "Limit."))
}

@Test func withNoTurnTheSelectedEngineIsNamed() {
    let situation = SessionRules.errorSituation(
        for: EngineError(kind: .timedOut, message: "x"), turnEngine: nil, selected: .chatgpt,
        statuses: [.claude: ready]
    )
    #expect(situation == .engine(kind: .timedOut, engine: .chatgpt, otherEngineReady: true, providerMessage: "x"))
}

/// The row's `Run self-test` tests the engine the row names. The menu says
/// Claude; the follow-up ran on ChatGPT, which holds the conversation, and
/// tripped T19. `ChatGPT engine needs attention. [Run self-test]` that then
/// spent a Claude turn and reported Claude healthy answered nothing the
/// user was asked about (the 2026-10-06 review).
@Test func theSelfTestARowOffersIsTheEngineThatRanTheTurn() {
    for kind in [EngineError.Kind.invariantFailed, .busy] {
        let situation = SessionRules.errorSituation(
            for: EngineError(kind: kind, message: "x"), turnEngine: .chatgpt, selected: .claude, statuses: [:]
        )
        #expect(Copy.error(situation).action == .runSelfTest(.chatgpt), "\(kind)")
    }
}

/// Launch and activation no longer ask the other engine (`EngineChoice
/// .routineStatusChecks`), so a row that can offer the switch asks it first
/// — and only such a row: the switch is the one thing on a row that turns
/// on the other engine's status (DESIGN §9.4, decision 58).
@Test func onlyARowThatCanOfferTheSwitchAsksTheOtherEngineFirst() {
    for kind in everyKind {
        let offers = Copy.error(.engine(kind: kind, engine: .claude, otherEngineReady: true,
                                        providerMessage: nil)).action == .useOtherEngine(.chatgpt)
        #expect(SessionRules.checksOtherEngineFirst(kind) == offers, "\(kind)")
    }
    #expect(SessionRules.checksOtherEngineFirst(.rateLimit))
    #expect(!SessionRules.checksOtherEngineFirst(.invariantFailed))
}

// MARK: - A model that cannot read images (DESIGN decision L12)

private func imageTurn(typed: String, instruction: ActionInstruction? = nil) throws -> TurnInputs {
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00])
    let image = try #require(ImageAttachment(data: png, format: .png, pixelWidth: 4, pixelHeight: 4,
                                             origin: ImageOrigin(appName: "FL Studio", windowTitle: nil)))
    let selection = Selection(text: "Quarterly numbers", range: nil, bounds: nil, isEditable: true, pid: 1,
                              bundleID: "com.apple.mail", windowTitle: nil, boundsSource: .elementFrame,
                              strategyUsed: .axSelectedText)
    return TurnInputs(mode: .edit, selection: selection,
                      context: PromptBuilder.Context(appName: "Mail", windowTitle: nil),
                      instruction: instruction, typedPrompt: typed, images: [image])
}

/// A refused image turn whose screenshot was the whole question has nothing
/// to send without it, so its row must not offer `Send without screenshot`
/// — which then sent nothing and only moved the caret (lane A1's report).
/// The failed turn says which it was; words typed or an action's
/// instruction leave the row as it was.
@Test func aScreenshotThatWasTheQuestionIsSaidOnItsRow() throws {
    let refused = EngineError(kind: .imagesUnsupported, message: "x")
    let statuses: [EngineID: EngineStatus] = [.claude: ready, .chatgpt: ready]
    func situation(_ turn: TurnInputs?) -> ErrorSituation {
        SessionRules.errorSituation(for: refused, turnEngine: .claude, selected: .claude, statuses: statuses,
                                    failedTurn: turn)
    }

    let alone = try imageTurn(typed: " \n")
    #expect(situation(alone) == .engine(kind: .imagesUnsupported, engine: .claude, otherEngineReady: true,
                                        providerMessage: "x", screenshotWasTheQuestion: true))
    #expect(Copy.error(situation(alone)).action == .useOtherEngine(.chatgpt))

    let asked = try imageTurn(typed: "What is wrong here?")
    #expect(situation(asked) == .engine(kind: .imagesUnsupported, engine: .claude, otherEngineReady: true,
                                        providerMessage: "x", screenshotWasTheQuestion: false))
    #expect(Copy.error(situation(asked)).action == .sendWithoutScreenshot)

    let chip = try imageTurn(typed: "", instruction: ActionInstruction(title: "Explain", text: "Explain it."))
    #expect(Copy.error(situation(chip)).action == .sendWithoutScreenshot)

    // No turn to go by — a row raised before any turn — keeps the old row.
    #expect(Copy.error(situation(nil)).action == .sendWithoutScreenshot)

    // A turn that carried no screenshot had none for its question.
    var noImage = try imageTurn(typed: "")
    noImage.images = []
    #expect(!SessionRules.screenshotWasTheQuestion(noImage))
    #expect(SessionRules.screenshotWasTheQuestion(alone))
}

/// `Use ChatGPT instead` on an image the other engine's model cannot read
/// either would only fail again on the other side, and offer the way back:
/// the switch is offered for an image turn only where the other engine's
/// model reads images. Every other kind ignores it.
@Test func theOtherEngineIsOfferedForAnImageOnlyWhereItsModelReadsOne() throws {
    let statuses: [EngineID: EngineStatus] = [.claude: ready, .chatgpt: ready]
    let alone = try imageTurn(typed: "")
    let refused = SessionRules.errorSituation(
        for: EngineError(kind: .imagesUnsupported, message: "x"), turnEngine: .claude, selected: .claude,
        statuses: statuses, failedTurn: alone, otherEngineReadsImages: false
    )
    #expect(refused == .engine(kind: .imagesUnsupported, engine: .claude, otherEngineReady: false,
                               providerMessage: "x", screenshotWasTheQuestion: true))
    #expect(Copy.error(refused).action == .openSetup)

    let limit = SessionRules.errorSituation(
        for: EngineError(kind: .rateLimit, message: "Limit."), turnEngine: .claude, selected: .claude,
        statuses: statuses, failedTurn: alone, otherEngineReadsImages: false
    )
    #expect(Copy.error(limit).action == .useOtherEngine(.chatgpt))
}

/// The row that can offer the switch waits for the other engine's status
/// first — the image row too, once the screenshot was the question.
@Test func anImageOnlyRowAsksTheOtherEngineFirst() {
    #expect(SessionRules.checksOtherEngineFirst(.imagesUnsupported, screenshotWasTheQuestion: true))
    #expect(!SessionRules.checksOtherEngineFirst(.imagesUnsupported, screenshotWasTheQuestion: false))
    for kind in everyKind {
        #expect(SessionRules.checksOtherEngineFirst(kind, screenshotWasTheQuestion: true)
            == SessionRules.checksOtherEngineFirst(kind), "\(kind)")
    }
}

// MARK: - What a failed turn leaves behind

@Test func theConversationEndsOnlyWithTheProcess() {
    for kind in everyKind {
        let expected = [EngineError.Kind.processDied, .invariantFailed, .protocolDrift, .cliChanged, .toolInAnswer,
                        .managed].contains(kind)
        #expect(SessionRules.endsConversation(kind) == expected, "\(kind)")
    }
}

/// THREAT-MODEL T19: a refused turn's text is thrown away — a safety
/// refusal's, and since 2026-11-17 a changed CLI's; every other failure keeps
/// what arrived. Mutation: drop `.cliChanged` from `discardsStreamedText`;
/// since 2026-11-26 a tool used in a plain answer too: drop `.toolInAnswer`;
/// since 2026-11-29 a managed Codex found mid-turn (F5, the safety-core
/// review): drop `.managed`.
@Test func onlyARefusedTurnsTextIsThrownAway() {
    for kind in everyKind {
        let refused = kind == .invariantFailed || kind == .cliChanged || kind == .toolInAnswer || kind == .managed
        #expect(SessionRules.discardsStreamedText(kind) == refused, "\(kind)")
    }
}

/// The fix round's WORDS-OLDER: what the popover and the run ask is the
/// error. A refusal discards in every kind's words — `.protocolDrift`'s "How
/// to update" on an older Claude Code among them; anything else follows its
/// kind. Mutation: ignore `isRefusal` — the refusal rows of the kinds that
/// keep text go red; ignore the kind — the old refusal kinds' plain rows red.
@Test func aRefusalsTextIsThrownAwayWhateverItsKind() {
    for kind in everyKind {
        #expect(SessionRules.discardsStreamedText(EngineError(kind: kind, message: "", isRefusal: true)), "\(kind)")
        #expect(SessionRules.discardsStreamedText(EngineError(kind: kind, message: ""))
            == SessionRules.discardsStreamedText(kind), "\(kind)")
    }
}

/// What the Coordinator does with that rule: the text leaves the result
/// area, so the Error carries no result to apply or copy, and a ⏎ with text
/// is a new turn rather than a change to the refused answer.
@MainActor
@Test func aDiscardedResultLeavesTheErrorWithNothingToApplyOrChange() {
    let session = SessionModel()
    session.beginStreaming(sentPrompt: "make this friendlier")
    session.appendDelta("Text a refused turn streamed")
    #expect(session.result.hasText)

    session.discardResult()
    session.showError(SessionRules.errorSituation(
        for: EngineError(kind: .invariantFailed, message: "a tool item mid-turn"),
        turnEngine: .chatgpt, selected: .chatgpt, statuses: [:]
    ))

    #expect(session.result.text.isEmpty)
    #expect(!session.hasResultArea)
    #expect(!session.isFollowUpField)
    #expect(!SessionRules.mayApply(state: session.state, errorAction: session.error?.action,
                                   hasResultText: !session.result.text.isEmpty, resultIsApplicable: true))
}

// MARK: - Applying

@Test func aFinishedAnswerMayBeApplied() {
    #expect(SessionRules.mayApply(state: .result, errorAction: nil, hasResultText: true, resultIsApplicable: true))
    #expect(!SessionRules.mayApply(state: .result, errorAction: nil, hasResultText: false, resultIsApplicable: true))
}

/// A recalled answer that did not finish (DESIGN decision L4) is shown in
/// Result so it can be read and copied, and is never written into a
/// document as if it were whole — not by ⏎, not by ⌘⏎, not by `Paste`.
@Test func recalledButUnfinishedIsNotApplicable() {
    #expect(!SessionRules.mayApply(state: .result, errorAction: nil, hasResultText: true, resultIsApplicable: false))
    #expect(!SessionRules.mayApply(state: .error, errorAction: .paste, hasResultText: true,
                                   resultIsApplicable: false))
    // A recalled answer that finished applies like any other.
    #expect(SessionRules.mayApply(state: .result, errorAction: nil, hasResultText: true, resultIsApplicable: true))
}

/// The model's side of it: a recalled answer opens in Result with nothing to
/// regenerate, and an unfinished one says it may not be applied.
@MainActor
@Test func aRecalledResultSaysWhatItMayDo() {
    let session = SessionModel()
    session.beginPrompt(mode: .compose, summary: nil, chips: [], skillNames: [],
                        insertAvailable: true)
    session.beginRecalledResult(answer: "An earlier answer", sentPrompt: "Draft a reply", applicable: false)
    #expect(session.state == .result)
    #expect(session.result.text == "An earlier answer")
    #expect(!session.canRegenerate)
    #expect(!session.resultIsApplicable)
    #expect(!SessionRules.mayApply(state: session.state, errorAction: session.error?.action,
                                   hasResultText: session.result.hasText,
                                   resultIsApplicable: session.resultIsApplicable))
    // The next session starts from scratch.
    session.beginPrompt(mode: .ask, summary: nil, chips: [], skillNames: [],
                        insertAvailable: false)
    #expect(session.canRegenerate)
    #expect(session.resultIsApplicable)
}

/// From an Error, only the manual `Paste` recovery writes — a stream that
/// died or a turn that was refused left text the user never accepted.
@Test func fromAnErrorOnlyThePasteRecoveryMayApply() {
    for action in everyAction {
        #expect(SessionRules.mayApply(state: .error, errorAction: action, hasResultText: true,
                                      resultIsApplicable: true) == (action == .paste),
                "\(action)")
    }
    #expect(!SessionRules.mayApply(state: .error, errorAction: nil, hasResultText: true, resultIsApplicable: true))
    #expect(!SessionRules.mayApply(state: .error, errorAction: .paste, hasResultText: false,
                                   resultIsApplicable: true))
}

/// The half-finished answer of a turn still streaming is never written.
@Test func noOtherStateMayApply() {
    for state in PopoverState.allCases where state != .result && state != .error {
        #expect(!SessionRules.mayApply(state: state, errorAction: .paste, hasResultText: true,
                                       resultIsApplicable: true), "\(state)")
    }
}

// MARK: - A conversation that moves

/// A menu switch, then ⌘R on the first turn: the conversation moves to the
/// new engine, and the old engine's is ended.
@Test func aFirstTurnOnAnotherEngineEndsTheOldConversation() {
    #expect(SessionRules.engineToEnd(previousTurn: .claude, nextTurn: .chatgpt, continuesConversation: false)
        == .claude)
}

@Test func nothingIsEndedWhenTheConversationStaysPut() {
    // A follow-up continues on the engine that holds the conversation.
    #expect(SessionRules.engineToEnd(previousTurn: .claude, nextTurn: .chatgpt, continuesConversation: true)
        == nil)
    // The same engine again.
    #expect(SessionRules.engineToEnd(previousTurn: .claude, nextTurn: .claude, continuesConversation: false)
        == nil)
    // The session's first turn.
    #expect(SessionRules.engineToEnd(previousTurn: nil, nextTurn: .chatgpt, continuesConversation: false) == nil)
}

// MARK: - "Use ChatGPT instead", for one session

/// ARCHITECTURE §3.6: "The switch is per-session unless the user changes the
/// setting." Claude hit its limit and the user took ChatGPT for this
/// popover: its first turns — the switch's own, ⌘R, Try again, a follow-up
/// whose conversation died — go to ChatGPT while the menu still says
/// Claude. Until the review the switch moved the selection itself, wrote
/// it to `engine.selected` and retired Claude's warm process, so every later
/// popover and every later launch spent ChatGPT usage.
@Test func theSwitchAnErrorOffersLastsOneSession() {
    let fallback = SessionRules.fallback(to: .chatgpt, wouldUse: .claude)
    #expect(fallback == .chatgpt)
    #expect(SessionRules.firstTurnEngine(selected: .claude, fallback: fallback) == .chatgpt)
    // The next session has none: its first turn goes to the selected engine.
    #expect(SessionRules.firstTurnEngine(selected: .claude, fallback: nil) == .claude)
}

/// A switch to the engine the next turn would use anyway is no switch.
@Test func switchingToTheEngineInUseIsNoFallback() {
    #expect(SessionRules.fallback(to: .claude, wouldUse: .claude) == nil)
    #expect(SessionRules.firstTurnEngine(
        selected: .claude, fallback: SessionRules.fallback(to: .claude, wouldUse: .claude)
    ) == .claude)
}

/// The F7 fix. A chip pinned to ChatGPT, Claude selected, ChatGPT out of
/// usage: `Use Claude instead` is compared with the engine the failed turn
/// ran on — ChatGPT — not with the selected Claude, so the switch is kept
/// and outranks the pin (lane A1's `firstTurnRoute`). Compared with the
/// selected engine it was dropped as "no switch", and the pin sent the turn
/// straight back to the engine that had just failed.
@Test func fallbackKeepsAnExplicitSwitchAwayFromAPin() {
    #expect(SessionRules.fallback(to: .claude, wouldUse: .chatgpt) == .claude)
    // And the other way round: Claude pinned, ChatGPT selected.
    #expect(SessionRules.fallback(to: .chatgpt, wouldUse: .claude) == .chatgpt)
}

/// The switch's turn moves the conversation, so the engine that failed has
/// its conversation ended first, by `beginTurn`'s own rule and in the slot
/// a session ending takes (G7) — with nothing awaited before it that a turn
/// typed meanwhile could slip into (the review's reentrancy finding: the
/// switch used to await the old engine's reset and then forget which engine
/// a turn begun during it had gone to).
@Test func theSwitchsFirstTurnEndsTheFailedEnginesConversation() {
    let next = SessionRules.firstTurnEngine(selected: .claude,
                                            fallback: SessionRules.fallback(to: .chatgpt, wouldUse: .claude))
    #expect(SessionRules.engineToEnd(previousTurn: .claude, nextTurn: next, continuesConversation: false)
        == .claude)
}

// MARK: - An action pinned to an engine (M5 lane A1)

private let chatgptPin = EnginePin(engine: .chatgpt, model: nil)
private let opusPin = EnginePin(engine: .claude, model: "opus")

/// A chip pinned to ChatGPT runs there while Claude is selected; a typed
/// prompt, which has no pin, goes to the selected engine; and the user's own
/// switch from an error row outranks the pin for the rest of the session.
/// Mutation: pin before fallback.
@Test func fallbackOutranksPin() {
    #expect(SessionRules.firstTurnRoute(pin: chatgptPin, fallback: nil, selected: .claude) == .chatgpt)
    #expect(SessionRules.firstTurnRoute(pin: nil, fallback: nil, selected: .claude) == .claude)
    #expect(SessionRules.firstTurnRoute(pin: chatgptPin, fallback: .claude, selected: .claude) == .claude)
    #expect(SessionRules.firstTurnRoute(pin: opusPin, fallback: .chatgpt, selected: .claude) == .chatgpt)
    #expect(SessionRules.firstTurnRoute(pin: nil, fallback: .chatgpt, selected: .claude) == .chatgpt)
}

/// F7, end to end through the values `Coordinator` runs: a chip pinned to
/// ChatGPT, Claude selected, ChatGPT out of usage. `Use Claude instead` is
/// compared with the engine the failed turn ran on, so it is kept, and the
/// repeated turn — the same pinned chip — goes to Claude. Compared with the
/// selected Claude it was "no switch", and the pin sent the turn straight
/// back to ChatGPT. Mutation: compare with `selected`.
@Test func useClaudeInsteadSticksAgainstAChatGPTPin() {
    let ranOn = SessionRules.firstTurnRoute(pin: chatgptPin, fallback: nil, selected: .claude)
    let fallback = SessionRules.fallback(to: .claude, failedTurn: ranOn, selected: .claude)
    #expect(fallback == .claude)
    #expect(SessionRules.firstTurnRoute(pin: chatgptPin, fallback: fallback, selected: .claude) == .claude)
    // With no turn run yet the selected engine is the one compared with.
    #expect(SessionRules.fallback(to: .claude, failedTurn: nil, selected: .claude) == nil)
    #expect(SessionRules.fallback(to: .chatgpt, failedTurn: nil, selected: .claude) == .chatgpt)
}

/// Below an answer the field continues the conversation, on the engine that
/// holds it — after a pinned chip, the pin's — and What's sent and the
/// capture button follow it; in Prompt a typed turn is a first turn, which no
/// pin routes. Mutation: ignore `continuesConversation`.
@Test func aTypedTurnBelowAnAnswerStaysWithItsConversation() {
    #expect(SessionRules.typedTurnEngine(conversation: .chatgpt, continuesConversation: true, fallback: nil,
                                         selected: .claude) == .chatgpt)
    #expect(SessionRules.typedTurnEngine(conversation: .chatgpt, continuesConversation: false, fallback: nil,
                                         selected: .claude) == .claude)
    // The conversation is gone (its process died): a first turn again.
    #expect(SessionRules.typedTurnEngine(conversation: nil, continuesConversation: true, fallback: .chatgpt,
                                         selected: .claude) == .chatgpt)
}

/// A turn typed below an answer is a follow-up only while an engine holds
/// the conversation; What's sent describes the same shape the turn will
/// have (`PromptBuilder.manifest(followUp:…)`, lane A2's review finding 3).
/// Mutations: ignore the conversation; ignore the field's place.
@Test func aTypedTurnIsAFollowUpOnlyWhileAConversationIsHeld() {
    #expect(SessionRules.typedTurnIsFollowUp(conversation: .chatgpt, continuesConversation: true))
    #expect(!SessionRules.typedTurnIsFollowUp(conversation: nil, continuesConversation: true))
    #expect(!SessionRules.typedTurnIsFollowUp(conversation: .claude, continuesConversation: false))
    #expect(!SessionRules.typedTurnIsFollowUp(conversation: nil, continuesConversation: false))
}

private func voice(_ id: String, guide: String) -> Voice {
    // Fixture ids are valid by construction.
    Voice(id: VoiceID(id)!, name: id, summary: "", guide: guide, asksForTools: false)
}

private func memory(_ id: String) -> MemoryRef {
    MemoryRef(id: id, title: "Note \(id)", text: "What note \(id) says.")
}

private func lastTurn(voice: Voice?, memories: [MemoryRef] = []) -> TurnInputs {
    let selection = Selection(text: "See you then.", range: nil, bounds: nil, isEditable: true, pid: 1,
                              bundleID: "com.apple.mail", windowTitle: "Re: Q3", boundsSource: .selectionBounds,
                              strategyUsed: .axSelectedText)
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A]) + Data(repeating: 1, count: 24)
    // Within every limit, so it is made.
    let image = ImageAttachment(data: png, format: .png, pixelWidth: 4, pixelHeight: 4,
                                origin: ImageOrigin(appName: "FL Studio", windowTitle: nil))!
    let earlier = ReplayBudget.plan([
        EarlierTurn(app: "Mail", mode: .edit, selection: "Hi", asked: "Shorter", answered: "Hi.", outcome: .complete),
    ], title: "Reply to Sam")
    return TurnInputs(mode: .edit, selection: selection, context: .init(appName: "Mail", windowTitle: "Re: Q3"),
                      instruction: ActionInstruction(title: "Polish", text: "Polish the selected text."),
                      typedPrompt: "and warmer", images: [image], earlier: earlier,
                      skills: voice.map { [$0] } ?? [], memories: memories,
                      appHints: "The text is part of an email.")
}

/// ⌘R and `Try again` take the voice active when pressed: a voice chosen
/// after the turn applies to the next one, and a repeat is the next one
/// (DESIGN decision L7). Mutation: keep the old voice.
@Test func regenerateUsesActiveVoice() {
    let work = voice("work", guide: "Short.")
    let home = voice("home", guide: "Warm.")
    #expect(SessionRules.inputsForRegenerate(lastTurn(voice: work), activeSkills: [home], memories: []).skills
        == [home])
    #expect(SessionRules.inputsForRegenerate(lastTurn(voice: work), activeSkills: [], memories: []).skills.isEmpty)
    #expect(SessionRules.inputsForRegenerate(lastTurn(voice: nil), activeSkills: [work], memories: []).skills
        == [work])
}

/// M9's seam: a repeat's memories are what may still be sent **at the
/// moment of pressing** — the caller's, after lane M re-checks the
/// tombstones and that memory is still on — never the turn's own copied
/// forward: a note forgotten, or memory turned off, since the turn must not
/// go again with ⌘R, `Try again`, the other engine or `Send without
/// screenshot` (PLAN §3.10). Mutation: keep the turn's memories.
@Test func regenerateTakesTheMemoriesOfThePress() {
    let kept = memory("A")
    let forgotten = memory("B")
    let last = lastTurn(voice: nil, memories: [kept, forgotten])
    #expect(SessionRules.inputsForRegenerate(last, activeSkills: [], memories: [kept]).memories == [kept])
    #expect(SessionRules.inputsForRegenerate(last, activeSkills: [], memories: []).memories.isEmpty,
            "memory off, or every note forgotten: nothing of the turn's goes again")
    let failed = SessionRules.retryManifest(of: last, failedAsFollowUp: false, conversationHeld: false,
                                            activeSkills: [], memories: [kept],
                                            route: TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true))
    #expect(failed.memoryIDs == [kept.id], "the error row names what Try again sends")
}

/// Everything else of the turn is repeated as it was: its instruction, its
/// words, its screenshot and the earlier turns it continued. Mutation: drop
/// images.
@Test func regenerateKeepsImagesAndEarlier() {
    let last = lastTurn(voice: voice("work", guide: "Short."))
    let again = SessionRules.inputsForRegenerate(last, activeSkills: [], memories: [])
    #expect(again.images == last.images)
    #expect(again.images.count == 1)
    #expect(again.earlier == last.earlier)
    #expect(again.earlier != nil)
    #expect(again.instruction == last.instruction)
    #expect(again.typedPrompt == last.typedPrompt)
    #expect(again.selection == last.selection)
    #expect(again.context == last.context)
    #expect(again.mode == last.mode)
    #expect(again.appHints == last.appHints)
}

// MARK: - The chip row changing under the focus (M5 lane A1)

/// Turning `+ context` off in Compose takes `Continue writing` away
/// (`ActionAvailability.sendsSurroundings`). A click on the toggle leaves the
/// focus where it was, so a focused chip that is gone gives the focus to the
/// field — otherwise ⏎ would press nothing and no chip would show focus.
/// Any other focus, and a chip still there, stays. Mutation: keep the focus
/// as it was.
@Test func aFocusedChipThatGoesGivesTheFocusToTheField() {
    #expect(SessionRules.focus(.chip(1), keptAmong: 1) == .field)
    #expect(SessionRules.focus(.chip(0), keptAmong: 0) == .field)
    #expect(SessionRules.focus(.chip(0), keptAmong: 1) == .chip(0))
    #expect(SessionRules.focus(.whatsSent, keptAmong: 0) == .whatsSent)
    #expect(SessionRules.focus(.skills, keptAmong: 2) == .skills)
}

// MARK: - What's sent on an error row (DESIGN §9.3; the M5 review, finding 1)

/// A follow-up in Mail over a selection — the review's case (which had text
/// around it until D1, M10a).
private func followUpTurn() -> TurnInputs {
    let selection = Selection(text: "Numbers for Friday", range: nil, bounds: nil, isEditable: true, pid: 1,
                              bundleID: "com.apple.mail", windowTitle: "Re: Q3", boundsSource: .selectionBounds,
                              strategyUsed: .axSelectedText)
    return TurnInputs(mode: .edit, selection: selection,
                      context: .init(appName: "Mail", windowTitle: "Re: Q3"),
                      typedPrompt: "shorter")
}

/// A turn continues the conversation only while an engine holds one: a
/// follow-up whose conversation went with its process goes as a first turn
/// over the same selection (`prepareTurn`).
@Test func aTurnContinuesOnlyAConversationStillHeld() {
    #expect(SessionRules.continuesConversation(followUp: true, conversationHeld: true))
    #expect(!SessionRules.continuesConversation(followUp: true, conversationHeld: false))
    #expect(!SessionRules.continuesConversation(followUp: false, conversationHeld: true))
    #expect(!SessionRules.continuesConversation(followUp: false, conversationHeld: false))
}

/// The one rule both lists are built by — `prepareTurn`'s for the turn as it
/// goes, the error row's for the turn `Try again` sends: a follow-up's shape
/// only while it continues the conversation.
@Test func aTurnsManifestHasTheShapeItIsSentIn() {
    let inputs = followUpTurn()
    let route = TurnRoute(engine: .chatgpt, model: "gpt-5", acceptsImages: true)
    #expect(SessionRules.manifest(of: inputs, continuesConversation: true, route: route)
        == PromptBuilder.manifest(followUp: "shorter", images: [], route: route, mode: .edit, appName: "Mail"))
    #expect(SessionRules.manifest(of: inputs, continuesConversation: false, route: route)
        == PromptBuilder.manifest(inputs, route: route))
}

/// After an error that ends the conversation (`.processDied`), What's sent
/// on the row is what `Try again` sends: the follow-up again as a **first
/// turn** — the selection, the voice active now — on the
/// route that turn takes, never the follow-up's `Only what you type or
/// draw` on the conversation's engine. Until the review the row kept the
/// follow-up's list while `Try again` sent the selection, as a first turn,
/// to another provider (T12). Mutations: decide the shape by
/// `failedAsFollowUp` alone; keep the failed turn's voice.
@Test func anErrorRowDisclosesWhatTryAgainSends() throws {
    let failed = followUpTurn()
    let conversation = TurnRoute(engine: .chatgpt, model: "gpt-5", acceptsImages: true)
    let firstTurn = TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true)
    let work = try #require(VoiceID("work"))
    let voice = Voice(id: work, name: "Work", summary: "", guide: "Short.", asksForTools: false)
    #expect(SessionRules.endsConversation(.processDied))

    // The conversation went with its process: a first turn, voice and all.
    let ended = SessionRules.retryManifest(of: failed, failedAsFollowUp: true, conversationHeld: false,
                                           activeSkills: [voice], memories: [], route: firstTurn)
    var resent = failed
    resent.skills = [voice]
    #expect(ended == PromptBuilder.manifest(resent, route: firstTurn))
    #expect(!ended.isFollowUp && ended.engine == .claude && ended.selectionWords > 0)
    #expect(ended != PromptBuilder.manifest(followUp: "shorter", images: [], route: conversation, mode: .edit,
                                             appName: "Mail"))

    // Still held — a usage limit, a timeout — it is the follow-up again.
    let held = SessionRules.retryManifest(of: failed, failedAsFollowUp: true, conversationHeld: true,
                                          activeSkills: [voice], memories: [], route: conversation)
    #expect(held.isFollowUp && held.engine == .chatgpt && held.selectionWords == 0)
}

// MARK: - Offer the other AI (M6a, D25)

/// Settings › AI's `When one AI can't answer, offer the other`, off: the row
/// never offers the switch, even with the other engine ready and the failure
/// one the switch would answer.
@Test func offerOffHidesTheSwitch() {
    let limit = EngineError(kind: .rateLimit, message: "Limit.")
    let statuses: [EngineID: EngineStatus] = [.claude: ready, .chatgpt: ready]
    let offered = SessionRules.errorSituation(for: limit, turnEngine: .claude, selected: .claude,
                                              statuses: statuses)
    #expect(Copy.error(offered).action == .useOtherEngine(.chatgpt), "the switch is offered by default")

    let off = SessionRules.errorSituation(for: limit, turnEngine: .claude, selected: .claude,
                                          statuses: statuses, offersOtherEngine: false)
    #expect(off == .engine(kind: .rateLimit, engine: .claude, otherEngineReady: false, providerMessage: "Limit."))
    #expect(Copy.error(off).action != .useOtherEngine(.chatgpt))
    for kind in everyKind {
        let situation = SessionRules.errorSituation(for: EngineError(kind: kind, message: "x"), turnEngine: .claude,
                                                    selected: .claude, statuses: statuses, offersOtherEngine: false)
        #expect(Copy.error(situation).action != .useOtherEngine(.chatgpt), "\(kind)")
    }
}
