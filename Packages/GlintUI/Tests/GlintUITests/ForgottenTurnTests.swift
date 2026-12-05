//  ForgottenTurnTests.swift — nothing of a forgotten conversation is sent
//  again (DESIGN decision 99; the M5 review, findings 0 and 5).
//
//  Forgetting the conversation a popover is in — unpin, `Forget recent
//  answers` — reset the engine's conversation, but the session kept its last
//  turn: ⌘R, `Try again`, `Use {Other} instead` and `Send without
//  screenshot` sent it again, with every forgotten earlier turn a continued
//  conversation had replayed, and the answer was recorded into a new
//  conversation. These hold the rule as values: once forgotten, no turn of
//  that conversation is replayable, ⌘R is not claimed, and an error row —
//  one already showing, or the one the stopped answer brings afterwards —
//  offers `Close` where it would have repeated the turn.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private let commandR = KeyChord(.character("r"), command: true)

/// A continued conversation's first turn: it replays the earlier turns.
private func continuedTurn() throws -> TurnInputs {
    let selection = Selection(text: "Numbers for Friday", range: nil, bounds: nil, isEditable: true, pid: 1,
                              bundleID: "com.apple.mail", windowTitle: "Re: Q3", boundsSource: .selectionBounds,
                              strategyUsed: .axSelectedText)
    let earlier = try #require(ReplayBudget.plan([
        EarlierTurn(app: "Mail", mode: .edit, selection: "FORGOTTEN-SELECTION", asked: "FORGOTTEN-ASKED",
                    answered: "FORGOTTEN-ANSWER", outcome: .complete),
    ], title: "Budget thread"))
    return TurnInputs(mode: .edit, selection: selection, context: .init(appName: "Mail", windowTitle: "Re: Q3"),
                      typedPrompt: "and shorter", earlier: earlier)
}

/// The gate every repeat goes through: the last turn, or — its conversation
/// forgotten — nothing at all to build a request from. Mutation: return
/// `last` whatever was forgotten.
@Test func aForgottenConversationsTurnIsNotReplayable() throws {
    let last = try continuedTurn()
    let route = TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true)
    // Before the Forget, a repeat really does carry the forgotten turns…
    let kept = try #require(SessionRules.replayable(last, conversationForgotten: false))
    let request = PromptBuilder.request(kept, route: route)
    #expect(request.user.contains("<earlier") && request.user.contains("FORGOTTEN-ANSWER"),
            "the fixture replays nothing: nothing to test")
    // …and after it there is no turn to repeat.
    #expect(SessionRules.replayable(last, conversationForgotten: true) == nil)
    #expect(SessionRules.replayable(nil, conversationForgotten: false) == nil)
}

/// Every error row, once its turn's conversation is forgotten, keeps its
/// sentence and offers nothing that sends the turn again: `Close` stands
/// where `Try again`, `Use {Other} instead` and `Send without screenshot`
/// stood, and every other action is left as it was. Mutation: keep the
/// action in `forgettingTurn`.
@Test func noErrorRowRepeatsAForgottenTurn() {
    let kinds: [EngineError.Kind] = [
        .notInstalled, .notSignedIn, .noPlanAccess, .shellUnavailable, .rateLimit, .overloaded, .billing,
        .authFailed, .invariantFailed, .processDied, .protocolDrift, .cliChanged, .toolInAnswer, .managed, .busy,
        .imagesUnsupported, .emptyResult, .timedOut,
    ]
    var repeated = 0
    for kind in kinds {
        for otherReady in [true, false] {
            for screenshotOnly in [true, false] {
                let row = Copy.error(.engine(kind: kind, engine: .chatgpt, otherEngineReady: otherReady,
                                             providerMessage: "Limit reached.", screenshotWasTheQuestion: screenshotOnly))
                let forgotten = row.forgettingTurn()
                #expect(!forgotten.action.repeatsLastTurn, "\(kind): \(forgotten.action)")
                #expect(forgotten.sentence == row.sentence, "\(kind)")
                if row.action.repeatsLastTurn {
                    repeated += 1
                    #expect(forgotten.action == .close && forgotten.actionTitle == "Close", "\(kind)")
                } else {
                    #expect(forgotten == row, "\(kind): a row that repeats nothing changed")
                }
            }
        }
    }
    #expect(repeated > 0, "no row repeats a turn: nothing was tested")
    // Exactly these send the last turn again.
    #expect(ErrorAction.tryAgain.repeatsLastTurn)
    #expect(ErrorAction.useOtherEngine(.claude).repeatsLastTurn)
    #expect(ErrorAction.sendWithoutScreenshot.repeatsLastTurn)
    for action in [ErrorAction.openSetup, .showInstallHelp, .connect, .runSelfTest(.claude), .howToUpdate,
                   .copyInstead, .paste, .openSystemSettings, .openScreenshotSetup, .close] {
        #expect(!action.repeatsLastTurn, "\(action)")
    }
    // `Close` leaves the popover, as Esc does.
    #expect(ErrorAction.close.closesPopover)
}

/// The popover after the Forget: ⌘R is not claimed and not named; the error
/// the stopped answer brings afterwards offers `Close`, and ⏎ in the empty
/// field runs that, never `Try again`; an error already showing loses its
/// repeat at once. A new turn is the user's own and is repeatable again.
/// Mutations: leave `canRegenerate` alone in `lastTurnWasForgotten`; drop
/// the flag from `showError`; reset it nowhere.
@MainActor
@Test func theForgottenTurnCannotBeRepeatedFromThePopover() {
    let model = PopoverFixtures.model(for: .result)
    var actions: [ErrorAction] = []
    model.callbacks.runErrorAction = { actions.append($0) }
    let router = PopoverKeyRouter(model: model)
    #expect(KeyMap.action(for: commandR, in: model.keyContext) == .regenerate, "the fixture cannot regenerate")

    model.lastTurnWasForgotten()
    #expect(KeyMap.action(for: commandR, in: model.keyContext) == nil)
    #expect(model.footerText?.contains("⌘R") == false, "the footer offers \(model.footerText ?? "")")

    model.showError(.engine(kind: .emptyResult, engine: .claude, otherEngineReady: false, providerMessage: nil))
    #expect(model.error?.action == .close)
    #expect(model.footerText == "⏎ Close · ⇧⇥ Back · esc")
    router.handleFromField(KeyChord(.enterOrReturn))
    #expect(actions == [.close], "⏎ ran \(actions)")

    // A new turn — typed by the user, a first turn in a new conversation —
    // can be repeated like any other.
    model.beginStreaming(sentPrompt: "Something new")
    model.showError(.engine(kind: .emptyResult, engine: .claude, otherEngineReady: false, providerMessage: nil))
    #expect(model.error?.action == .tryAgain)
}

/// An error row already showing when its conversation is forgotten — the
/// usage limit's `Use ChatGPT instead` — loses its repeat at once.
@MainActor
@Test func anErrorAlreadyShowingLosesItsRepeat() {
    let model = PopoverFixtures.model(for: .result)
    model.showError(.engine(kind: .rateLimit, engine: .claude, otherEngineReady: true, providerMessage: "Limit."))
    #expect(model.error?.action == .useOtherEngine(.chatgpt), "the fixture offers no switch")
    model.lastTurnWasForgotten()
    #expect(model.error?.action == .close)
    #expect(model.error?.sentence == "Limit.")
}
