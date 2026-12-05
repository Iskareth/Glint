//  FollowUpFieldTests.swift — the prompt field stays below the answer.
//
//  The owner, 2026-10-04: "After I've done a prompt, I want to be able to
//  continue talking… I don't want the input text field to disappear. I want it
//  to still be below the answer." (DESIGN decision 61.)
//
//  What has to hold, and what each group below pins:
//
//    · The router: ⏎ from the field applies the answer while the field is
//      empty and sends it once it is not; what is sent leaves the field; a key
//      the field received is answered as the field's, whatever the model last
//      heard about focus.
//    · The field's own keys, delivered as AppKit delivers them: ⏎ reaches the
//      router as the field's, ⇧⏎ stays a newline in every state, Esc and Tab
//      do what the table says from the field.
//    · The model: a finished turn puts focus in the field; a draft survives
//      everything except being sent.
//    · The layout: the rows are in the new order, the arithmetic knows about
//      them at both pixel densities, and the capsule is one view through the
//      move — so the caret is too.

import AppKit
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

// MARK: - Helpers

/// Every callback the router can reach, in the order they were called.
@MainActor
private final class CallbackLog {
    var events: [String] = []
}

@MainActor
private func wired(_ scenario: PopoverFixtures.Scenario) -> (SessionModel, PopoverKeyRouter, CallbackLog) {
    let model = PopoverFixtures.model(for: scenario)
    let log = CallbackLog()
    model.callbacks = PopoverCallbacks(
        send: { log.events.append("send:\($0)") },
        sendFollowUp: { log.events.append("followUp:\($0)") },
        runChip: { chip, typed in log.events.append("chip:\(chip.title):\(typed)") },
        primaryAction: { log.events.append("primary") },
        insert: { log.events.append("insert") },
        copy: { log.events.append("copy") },
        regenerate: { log.events.append("regenerate") },
        interrupt: { log.events.append("interrupt") },
        // Esc's close says it is Esc's (`DismissReason.escape`); any other
        // reason would show up in the log by name.
        dismiss: { log.events.append($0 == .escape ? "dismiss" : "dismiss:\($0)") },
        runErrorAction: { log.events.append("error:\($0)") },
        startCapture: { log.events.append("capture") },
        removeAttachment: { log.events.append("removeAttachment") }
    )
    return (model, PopoverKeyRouter(model: model), log)
}

private let returnKey = KeyChord(.enterOrReturn)

// MARK: - The router

@MainActor
@Test func returnFromAnEmptyFollowUpFieldAppliesTheAnswer() {
    let (model, router, log) = wired(.result)
    #expect(model.focus == .field)
    router.handleFromField(returnKey)
    #expect(log.events == ["primary"])
}

@MainActor
@Test func whitespaceInTheFollowUpFieldIsNothingToSend() {
    // A stray space or newline must not turn Replace into an empty send.
    let (model, router, log) = wired(.result)
    model.promptText = "  \n "
    router.handleFromField(returnKey)
    #expect(log.events == ["primary"])
}

@MainActor
@Test func returnFromATypedFollowUpSendsItAndEmptiesTheField() {
    let (model, router, log) = wired(.result)
    model.promptText = "Shorter"
    model.fieldLineCount = 2
    model.fieldHasSelection = true
    router.handleFromField(returnKey)
    #expect(log.events == ["followUp:Shorter"])
    // The sent text leaves the field — the sent-prompt row shows it once the
    // turn starts — so the next ⏎ cannot send it twice. What the field reported
    // about itself goes with it.
    #expect(model.promptText.isEmpty)
    #expect(model.fieldLineCount == 1)
    #expect(!model.fieldHasSelection)
}

@MainActor
@Test func aKeyTheFieldReceivedIsTheFieldsWhateverFocusSaid() {
    // A click put the caret in the field and the model never heard: focus still
    // says `.result`. ⏎ arrives through the field's own `doCommandBy`, so it is
    // the field's — answered from `.result` it would have been Replace, over a
    // follow-up the user had just typed.
    let (model, router, log) = wired(.result)
    model.focus = .result
    model.promptText = "More formal"
    router.handleFromField(returnKey)
    #expect(log.events == ["followUp:More formal"])
    #expect(model.focus == .field)
}

@MainActor
@Test func returnWhileStreamingSendsNothingAndKeepsTheDraft() {
    let (model, router, log) = wired(.streaming)
    #expect(model.focus == .field, "the field lost focus when the prompt was sent")
    model.promptText = "Now make it shorter"
    router.handleFromField(returnKey)
    router.handle(returnKey)
    router.handle(KeyChord(.enterOrReturn, command: true))
    #expect(log.events.isEmpty, "a key acted mid-turn: \(log.events)")
    #expect(model.promptText == "Now make it shorter")
    // Esc from the field stops the turn.
    router.handleFromField(KeyChord(.escape))
    #expect(log.events == ["interrupt"])
}

@MainActor
@Test func commandReturnInsertsTheAnswerAndLeavesTheDraft() {
    let (model, router, log) = wired(.result)
    model.promptText = "Also translate it"
    router.handle(KeyChord(.enterOrReturn, command: true))
    #expect(log.events == ["insert"])
    #expect(model.promptText == "Also translate it")
}

@MainActor
@Test func commandCCopiesTheAnswerFromTheFieldUnlessItHasASelection() {
    let (model, router, log) = wired(.result)
    model.promptText = "Shorter"
    router.handle(KeyChord(.character("c"), command: true))
    #expect(log.events == ["copy"])
    // With a selection in the field it is the field's own copy, which goes down
    // the responder chain and never reaches `Coordinator`.
    model.fieldHasSelection = true
    router.handle(KeyChord(.character("c"), command: true))
    #expect(log.events == ["copy"], "⌘C on the field's selection copied the answer")
}

@MainActor
@Test func aTurnThatDidNotComeFromTheFieldLeavesTheDraftAlone() {
    // ⌘R regenerates the last prompt; it does not send what the user is in the
    // middle of writing, so it must not empty the field either.
    let (model, router, log) = wired(.result)
    model.promptText = "Half a thought"
    router.handle(KeyChord(.character("r"), command: true))
    #expect(log.events == ["regenerate"])
    #expect(model.promptText == "Half a thought")
    // `Coordinator` then begins the new turn; the draft is still there.
    model.beginStreaming(sentPrompt: "Make this friendlier and a little shorter")
    #expect(model.promptText == "Half a thought")
    #expect(model.focus == .field)
}

@MainActor
@Test func aChipConsumesTheFieldByKeyAndByPointer() {
    // ⌘1–⌘5 left the chips in M10a; ⏎ on a focused chip is the key's way.
    // The popover offers no chips (decision 327) and the fixtures none, so
    // the chips' kept code is given its own here.
    for byPointer in [false, true] {
        let (model, router, log) = wired(.prompt)
        model.chips = PopoverFixtures.editChips
        model.promptText = "for a client"
        if byPointer {
            router.run(model.chips[1])
        } else {
            model.focus = .chip(1)
            router.handle(KeyChord(.enterOrReturn))
        }
        #expect(log.events == ["chip:Shorter:for a client"], "pointer: \(byPointer)")
        #expect(model.promptText.isEmpty, "the chip's text stayed in the field (pointer: \(byPointer))")
    }
}

@MainActor
@Test func tabFromTheFieldReachesTheAnswerAndBack() {
    let (model, router, _) = wired(.result)
    model.promptText = "half a thought"
    router.handleFromField(KeyChord(.tab))
    #expect(model.focus == .result)
    router.handle(KeyChord(.tab, shift: true))
    #expect(model.focus == .field)
    // From M10a the two icons are Result stops after the answer, so Tab
    // goes field → answer → model & effort → past conversations → field;
    // the way round costs no draft either.
    router.handleFromField(KeyChord(.tab))
    router.handle(KeyChord(.tab))
    #expect(model.focus == .icon(.modelEffort))
    router.handle(KeyChord(.tab))
    #expect(model.focus == .icon(.pastConversations))
    router.handle(KeyChord(.tab))
    #expect(model.focus == .field)
    #expect(model.promptText == "half a thought")
}

/// With none of M5's state set — no manifest, no screenshot, no Pin —
/// Result Tabs field → answer → the two icons (M10a) → field.
@MainActor
@Test func withNothingOfM5SetResultTabsAsBefore() {
    let (model, router, _) = wired(.result)
    model.skillNames = []
    #expect(model.focusOrder == [.field, .result, .icon(.modelEffort), .icon(.pastConversations)])
    router.handleFromField(KeyChord(.tab))
    #expect(model.focus == .result)
    router.handle(KeyChord(.tab))
    #expect(model.focus == .icon(.modelEffort))
}

/// The capture button and an unsent screenshot below an answer (DESIGN
/// decisions L1, L22): ⏎ in the empty field sends the screenshot as a
/// follow-up — never the answer's write — and ⌫ on the thumbnail removes it
/// and puts the caret back in the field.
@MainActor
@Test func aFollowUpScreenshotIsSentNotDroppedByAnApply() {
    let (model, router, log) = wired(.resultScreenshot)
    #expect(model.hasUnsentAttachment)
    #expect(model.footerText == "⏎ Send screenshot · esc")
    router.handleFromField(KeyChord(.enterOrReturn))
    #expect(log.events == ["followUp:"], "⏎ did \(log.events)")

    let (removing, removeRouter, removeLog) = wired(.resultScreenshot)
    removing.focus = .attachment
    removeRouter.handle(KeyChord(.delete))
    #expect(removeLog.events == ["removeAttachment"])
    #expect(removing.focus == .field)

    removing.focus = .captureButton
    removeRouter.handle(KeyChord(.space))
    #expect(removeLog.events == ["removeAttachment", "capture"])
}

/// A screenshot is marked sent only by a turn that carries it. ⌘R, `Try
/// again`, the other engine and `Send without screenshot` replay an earlier
/// turn's inputs — that turn's images, never one drawn since — so a capture
/// waiting unsent stays unsent: marked sent there, it became a thumbnail the
/// model never saw, with no preview and no way to send it (the 2026-10-07
/// review).
@MainActor
@Test func onlyTheTurnThatCarriesAScreenshotMarksItSent() throws {
    let earlier = try #require(DemoScreenshot.attachment(app: "Mail"))
    let drawnSince = try #require(DemoScreenshot.attachment(app: "FL Studio"))

    // A turn built now carries what waits: it is sent.
    #expect(AttachmentSummary.turnSendsPending(turnImages: [drawnSince], pending: [drawnSince]))
    // The last turn again, with its own (already sent) image, or with none.
    #expect(!AttachmentSummary.turnSendsPending(turnImages: [earlier], pending: [drawnSince]))
    #expect(!AttachmentSummary.turnSendsPending(turnImages: [], pending: [drawnSince]))
    // Nothing waiting, nothing to mark.
    #expect(!AttachmentSummary.turnSendsPending(turnImages: [earlier], pending: []))
    #expect(!AttachmentSummary.turnSendsPending(turnImages: [], pending: []))
}

/// A recalled answer that did not finish, through the model the popover
/// renders: the footer names no write, ⏎ in the empty field writes nothing,
/// ⌘⏎ is not claimed, and ⌘C still copies it (DESIGN decision 65).
@MainActor
@Test func anUnfinishedRecalledAnswerIsNeverWrittenFromThePopover() {
    let (model, router, log) = wired(.promptHistory)
    model.beginRecalledResult(answer: "Half an ans", sentPrompt: "Draft the reply", applicable: false)
    #expect(model.footerText == "⌘C Copy · esc")
    router.handleFromField(returnKey)
    #expect(!router.handle(KeyChord(.enterOrReturn, command: true)))
    router.handle(KeyChord(.character("c"), command: true))
    #expect(log.events == ["copy"])

    // A finished one is applied as before.
    let (finished, finishedRouter, finishedLog) = wired(.promptHistory)
    finished.beginRecalledResult(answer: "A whole answer.", sentPrompt: "Draft the reply", applicable: true)
    #expect(finished.footerText == "⏎ Insert · ⌘C Copy · esc")
    finishedRouter.handleFromField(returnKey)
    #expect(finishedLog.events == ["primary"])
}

/// The Stop control and the turn's end, interleaved (the 2026-10-07 review).
/// The end moves focus to the field, where ⏎ is the answer's write, so a ⏎
/// meant for Stop — a second press, or one that lands as the turn finishes
/// on its own — must not Replace the selection with what arrived.
@MainActor
@Test func aReturnMeantForStopNeverAppliesTheAnswer() {
    // ⏎ on Stop, the turn ending, ⏎ again.
    let (model, router, log) = wired(.streaming)
    model.focus = .stopButton
    router.handle(returnKey)
    model.finishTurn()
    #expect(model.focus == .field)
    #expect(model.footerText == "⌘⏎ Insert · ⌘C Copy · esc", "the footer named a ⏎ that does nothing")
    router.handleFromField(returnKey)
    #expect(log.events.isEmpty, "a ⏎ meant for Stop did \(log.events)")
    // The key after it is the user's own again, and the footer says so.
    #expect(model.footerText == "⏎ Replace · ⌘⏎ Insert · ⌘C Copy · esc")
    router.handleFromField(returnKey)
    #expect(log.events == ["primary"])

    // Stopped with ␣, then ⏎: the turn ends under Stop all the same.
    let (spaced, spacedRouter, spacedLog) = wired(.streaming)
    spaced.focus = .stopButton
    spacedRouter.handle(KeyChord(.space))
    #expect(spacedLog.events == ["interrupt"])
    spaced.finishTurn()
    spacedRouter.handleFromField(returnKey)
    #expect(spacedLog.events == ["interrupt"], "⏎ after ␣ Stop did \(spacedLog.events)")

    // Stopped before anything arrived: the Error's action does not run on it.
    let (empty, emptyRouter, emptyLog) = wired(.streamingThinking)
    empty.focus = .stopButton
    emptyRouter.handle(KeyChord(.space))
    empty.showError(.engine(kind: .emptyResult, engine: .claude, otherEngineReady: false, providerMessage: nil))
    emptyRouter.handleFromField(returnKey)
    #expect(emptyLog.events == ["interrupt"], "⏎ after Stop ran \(emptyLog.events)")
    emptyRouter.handleFromField(returnKey)
    #expect(emptyLog.events.count == 2)

    // Stopped before the turn was handed over, `Coordinator.interrupt` ends
    // it at once — inside the ␣'s own dispatch. The ␣ must not clear what
    // the end it caused has just set.
    let (sync, syncRouter, syncLog) = wired(.streaming)
    let logInterrupt = sync.callbacks.interrupt
    sync.callbacks.interrupt = {
        logInterrupt()
        sync.finishTurn()
    }
    sync.focus = .stopButton
    syncRouter.handle(KeyChord(.space))
    #expect(sync.state == .result)
    syncRouter.handleFromField(returnKey)
    #expect(syncLog.events == ["interrupt"], "⏎ after a synchronous stop did \(syncLog.events)")

    // A turn that ended with focus anywhere else is M4's Return, Return.
    let (plain, plainRouter, plainLog) = wired(.streaming)
    plain.finishTurn()
    plainRouter.handleFromField(returnKey)
    #expect(plainLog.events == ["primary"])
    // And the next turn starts clean.
    model.beginStreaming(sentPrompt: "again")
    #expect(!model.endedUnderStop)
}

@MainActor
@Test func errorReturnFromTheFieldFollowsTheTable() {
    // Retained answer: empty runs the button's action, text is a follow-up.
    let (withResult, router, log) = wired(.errorWithResult)
    withResult.focusField()
    router.handleFromField(returnKey)
    #expect(log.events == ["error:paste"])
    withResult.promptText = "Shorter"
    router.handleFromField(returnKey)
    #expect(log.events == ["error:paste", "followUp:Shorter"])

    // No answer: text is a new turn.
    let (empty, emptyRouter, emptyLog) = wired(.errorEmpty)
    empty.promptText = "Try it with fewer words"
    emptyRouter.handleFromField(returnKey)
    #expect(emptyLog.events == ["send:Try it with fewer words"])
}

// MARK: - The model

@MainActor
@Test func aFinishedTurnPutsTheCaretInTheFollowUpField() {
    let model = PopoverFixtures.model(for: .streaming)
    // Tabbed to the answer to scroll it while it streamed…
    model.focus = .result
    model.finishTurn()
    // …and the field still takes focus when the turn ends, so the user can
    // simply type.
    #expect(model.focus == .field)
}

@MainActor
@Test func aDraftTypedWhileStreamingSurvivesTheTurnsEnd() {
    let finished = PopoverFixtures.model(for: .streaming)
    finished.promptText = "Shorter"
    finished.finishTurn()
    #expect(finished.promptText == "Shorter")
    #expect(finished.footerText == "⏎ Send · ⌘⏎ Insert · esc")

    let failed = PopoverFixtures.model(for: .streamingThinking)
    failed.promptText = "Shorter"
    failed.showError(.engine(kind: .timedOut, engine: .claude, otherEngineReady: false, providerMessage: nil))
    #expect(failed.promptText == "Shorter")
    // …and so does the caret: the error does not take the keys the user is
    // typing with to its button (decision 62).
    #expect(failed.focus == .field)
}

/// Decision 62: an error takes focus to its button only when nothing was
/// being typed — not when it ends a turn, where the user may be writing the
/// next message, and not while the field holds focus or text. Each clause of
/// the rule has a row that only it decides.
@MainActor
@Test func anErrorTakesFocusToItsButtonOnlyWhenNothingWasBeingTyped() {
    let unverified = ErrorSituation.pasteUnverified
    let timedOut = ErrorSituation.engine(kind: .timedOut, engine: .claude, otherEngineReady: false, providerMessage: nil)
    struct Row {
        let scenario: PopoverFixtures.Scenario
        let focus: FocusTarget
        let typed: String
        let situation: ErrorSituation
        let expected: FocusTarget
        let why: String
    }
    let rows = [
        Row(scenario: .streaming, focus: .field, typed: "", situation: timedOut, expected: .field,
            why: "a turn ended under the caret"),
        // Tabbed to the answer to read it while it streamed: the turn still
        // ended under keys the user was using, and ␣ there was page-down.
        Row(scenario: .streaming, focus: .result, typed: "", situation: timedOut, expected: .field,
            why: "a turn ended while the user read the answer"),
        Row(scenario: .result, focus: .field, typed: "", situation: unverified, expected: .field,
            why: "⏎ in the empty field applied, and the paste came back unverified"),
        Row(scenario: .result, focus: .result, typed: "More formal", situation: unverified, expected: .field,
            why: "a draft is waiting in the field"),
        Row(scenario: .result, focus: .result, typed: "  ", situation: unverified, expected: .button,
            why: "⏎ on the answer applied it; whitespace is not a draft"),
    ]
    for row in rows {
        let model = PopoverFixtures.model(for: row.scenario)
        model.focus = row.focus
        model.promptText = row.typed
        model.showError(row.situation)
        #expect(model.focus == row.expected, "\(row.why): focus went to \(model.focus)")
        #expect(model.promptText == row.typed, "\(row.why): the draft changed")
    }
}

@MainActor
@Test func focusingTheFieldNoLongerEmptiesIt() {
    // Until decision 61 Tab back to the field emptied it, because the field was
    // standing in for the sent prompt. It no longer does: Tab to the answer and
    // back must not cost a draft.
    let model = PopoverFixtures.model(for: .resultFollowUp)
    let draft = model.promptText
    #expect(!draft.isEmpty)
    // Tab there and back. From M10a the two icons are Result stops too
    // (field → answer → icons → field), so "back" is the way round the ring;
    // the draft survives every stop of it.
    model.moveFocus(forward: true)
    #expect(model.focus == .result)
    #expect(model.focusOrder == [.field, .result, .icon(.modelEffort), .icon(.pastConversations)])
    model.moveFocus(forward: true)
    #expect(model.focus == .icon(.modelEffort))
    #expect(model.promptText == draft)
    model.moveFocus(forward: true)
    model.moveFocus(forward: true)
    #expect(model.focus == .field)
    #expect(model.promptText == draft)
    // `focusField()` from elsewhere — where a click in the field, a letter
    // typed with the answer focused and the opening of the panel all end. It
    // has to start from a focus that is not `.field`, or its early return
    // would pass this whatever the rest of it did.
    model.focus = .result
    model.focusField()
    #expect(model.focus == .field)
    #expect(model.promptText == draft)
    // In Error too, where the old rule also emptied it — from the button,
    // where the error leaves focus only when nothing was being typed
    // (decision 62), so it is put there.
    model.showError(.pasteUnverified)
    model.focus = .button
    model.focusField()
    #expect(model.focus == .field)
    #expect(model.promptText == draft)
}

@MainActor
@Test func theFollowUpPlaceholderBelongsToAFieldBelowAnAnswer() {
    // M10a: the bare field's words (DESIGN §9.2) — the field asks about the
    // selection, or replies once it sits under an answer; the mode is the
    // field's VoiceOver hint, not its placeholder.
    #expect(PopoverFixtures.model(for: .prompt).placeholder == "Ask about the selection")
    #expect(PopoverFixtures.model(for: .streamingThinking).placeholder == "Reply to continue")
    #expect(PopoverFixtures.model(for: .result).placeholder == "Reply to continue")
    #expect(PopoverFixtures.model(for: .errorWithResult).placeholder == "Reply to continue")
    // With no answer to change, a send from the field is a new turn.
    #expect(PopoverFixtures.model(for: .errorEmpty).placeholder == "Ask about the selection")
}

@MainActor
@Test func theSentPromptIsOneQuietLine() {
    let model = PopoverFixtures.model(for: .prompt)
    #expect(model.sentPromptLine == nil)
    model.beginStreaming(sentPrompt: "Make it warmer\n\nand  shorter ")
    #expect(model.sentPromptLine == "Make it warmer and shorter")
    #expect(model.showsSentPromptRow)
    // Nothing but whitespace is no row at all.
    model.beginStreaming(sentPrompt: " \n ")
    #expect(!model.showsSentPromptRow)
}

/// ` · ChatGPT` on a turn that ran on another engine than the selected one
/// (DESIGN decision L18) begins with its turn, in the one call that clears
/// the last turn's: set after the turn began, a later Streaming start
/// cleared it and the row named no engine (lane A1's seam request).
@MainActor
@Test func theEngineNoteBeginsWithItsTurn() {
    let model = PopoverFixtures.model(for: .prompt)
    model.beginStreaming(sentPrompt: "Polish", engineNote: Copy.Actions.engineNote(ranOn: .chatgpt, selected: .claude))
    #expect(model.sentPromptLine == "Polish · ChatGPT")
    model.finishTurn()
    #expect(model.sentPromptLine == "Polish · ChatGPT")
    // The next turn ran on the selected engine: no note left over.
    model.beginStreaming(sentPrompt: "Shorter", engineNote: Copy.Actions.engineNote(ranOn: .claude, selected: .claude))
    #expect(model.sentPromptLine == "Shorter")
    model.beginStreaming(sentPrompt: "Again", engineNote: " · ChatGPT")
    model.beginStreaming(sentPrompt: "Warmer")
    #expect(model.sentPromptLine == "Warmer")
}

/// What's sent under a finished answer is what the field would send next —
/// a follow-up's shape while an engine holds the conversation — from the
/// moment the answer is done, not only once a screenshot or a voice
/// refreshes it: before, the list kept the first turn's selection rows
/// until then (stage-3 review finding 2). With nothing to
/// describe, the sent turn's stays. Mutations: `next` ignored; `next` set
/// even when nil.
@MainActor
@Test func aFinishedAnswerDisclosesTheTurnTypedBelowIt() {
    let route = TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true)
    let sent = SendManifest(engine: .claude, model: "sonnet", mode: .edit, appName: "Mail", windowTitle: "Q3",
                            selectionCharacters: 812, selectionWords: 142, selectionWasTruncated: false,
                            skillNames: [], memoryIDs: [], actionTitle: nil,
                            hasTypedPrompt: true, images: [], earlier: nil)
    let next = PromptBuilder.manifest(followUp: "", images: [], route: route, mode: .edit, appName: "Mail")

    let model = PopoverFixtures.model(for: .prompt)
    model.manifest = sent
    model.beginStreaming(sentPrompt: "Fix")
    model.finishTurn(disclosing: next)
    #expect(model.state == .result)
    #expect(model.manifest == next)
    #expect(WhatsSent.rows(model.manifest ?? sent).map(\.id) == ["route", "followUp", "never"])

    let kept = PopoverFixtures.model(for: .prompt)
    kept.manifest = sent
    kept.beginStreaming(sentPrompt: "Fix")
    kept.finishTurn(disclosing: nil)
    #expect(kept.state == .result)
    #expect(kept.manifest == sent)
}

// MARK: - The rows and their arithmetic

@MainActor
@Test func theCapsuleMovesBelowTheAnswerInTheArithmetic() {
    let prompt = PopoverLayout.rows(for: PopoverFixtures.model(for: .prompt))
    #expect(prompt.capsuleLines == 1)
    #expect(prompt.followUpCapsuleLines == 0)
    #expect(!prompt.youLine && !prompt.card)

    for scenario in [PopoverFixtures.Scenario.streamingThinking, .streaming, .result, .errorEmpty,
                     .errorWithResult] {
        let rows = PopoverLayout.rows(for: PopoverFixtures.model(for: scenario))
        #expect(rows.capsuleLines == 0, "\(scenario.rawValue): a capsule above the answer")
        #expect(rows.followUpCapsuleLines == 1, "\(scenario.rawValue): no capsule below the answer")
        // M10a: what was asked is the latest exchange's `YOU` line, in the
        // card the bar grew into; no chip row exists to come back.
        #expect(rows.youLine && rows.card, "\(scenario.rawValue): no `YOU` line")
    }
    #expect(PopoverLayout.rows(for: PopoverFixtures.model(for: .streamingThinking))
        == PopoverLayout.streamingThinking())
    #expect(PopoverLayout.rows(for: PopoverFixtures.model(for: .errorEmpty))
        == PopoverLayout.errorWithoutResult())

    // The lines the field reports are the lines the arithmetic counts.
    let typed = PopoverFixtures.model(for: .result)
    typed.fieldLineCount = 3
    #expect(PopoverLayout.rows(for: typed).followUpCapsuleLines == 3)
}

/// The height `PopoverView` lays itself out at given all the room it wants, as
/// SwiftUI reports it.
///
/// Not `NSHostingView.fittingSize`: a windowless hosting view rounds that to
/// the main screen's pixel grid, so on this Mac's 1× display a 148.5 pt Prompt
/// measures 149 and the comparison would be against the rounding, not the
/// layout. The geometry SwiftUI reports is unrounded — and it is what
/// `PopoverView` itself hands the panel.
@MainActor
private func renderedHeight(_ model: SessionModel, hairline: CGFloat) -> CGFloat {
    var measured: CGFloat = 0
    let view = PopoverView(model: model)
        .environment(\.glintHairline, hairline)
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { measured = proxy.size.height }
                    .onChange(of: proxy.size.height) { _, new in measured = new }
            }
        }
        .frame(maxHeight: .infinity, alignment: .top)
    let hosting = NSHostingView(rootView: AnyView(view))
    hosting.sizingOptions = []
    hosting.frame = CGRect(x: 0, y: 0, width: Tokens.Metric.popoverWidth, height: 900)
    hosting.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.2))
    hosting.layoutSubtreeIfNeeded()
    return measured
}

/// The arithmetic `PopoverPanelController` places the popover on is the
/// popover it then draws, row for row, with the sent-prompt row and the
/// capsule below the body — at both pixel densities, stated rather than
/// inherited from whichever display the run happens on (CLAUDE.md: this Mac's
/// main screen is 1×).
@MainActor
@Test func theRowsAreTheRenderedPopoverAtEitherPixelDensity() {
    let scenarios: [PopoverFixtures.Scenario] = [
        .prompt, .promptAsk, .noSelection, .streamingThinking, .errorEmpty, .errorLimit, .engineMissing,
    ]
    for hairline: CGFloat in [1, 0.5] {
        for scenario in scenarios {
            let model = PopoverFixtures.model(for: scenario)
            let arithmetic = PopoverLayout.height(of: PopoverLayout.rows(for: model), hairline: hairline)
            let rendered = renderedHeight(model, hairline: hairline)
            #expect(rendered > 0, "\(scenario.rawValue): nothing was measured")
            #expect(abs(arithmetic - rendered) < 0.25,
                    "\(scenario.rawValue) at a \(hairline) pt hairline: arithmetic \(arithmetic), rendered \(rendered)")
        }
    }
}

// MARK: - The view

@MainActor
private func hosted(_ model: SessionModel, height: CGFloat = 600) -> NSHostingView<AnyView> {
    let hosting = NSHostingView(rootView: AnyView(PopoverView(model: model)))
    hosting.sizingOptions = []
    hosting.frame = CGRect(x: 0, y: 0, width: Tokens.Metric.popoverWidth, height: height)
    hosting.layoutSubtreeIfNeeded()
    return hosting
}

@MainActor
private func settle(_ view: NSView, for seconds: TimeInterval = 0.4) {
    RunLoop.current.run(until: Date().addingTimeInterval(seconds))
    view.layoutSubtreeIfNeeded()
}

@MainActor
private func descendants<V: NSView>(of type: V.Type, in root: NSView) -> [V] {
    var found: [V] = []
    func walk(_ view: NSView) {
        if let match = view as? V { found.append(match) }
        view.subviews.forEach(walk)
    }
    walk(root)
    return found
}

/// Distance from the top of `root` to the top of `view`, whichever way `root`
/// is flipped.
@MainActor
private func top(of view: NSView, in root: NSView) -> CGFloat {
    let rect = view.convert(view.bounds, to: root)
    return root.isFlipped ? rect.minY : root.bounds.height - rect.maxY
}

@MainActor
private func bottom(of view: NSView, in root: NSView) -> CGFloat {
    let rect = view.convert(view.bounds, to: root)
    return root.isFlipped ? rect.maxY : root.bounds.height - rect.minY
}

@MainActor
@Test func theFieldIsTheSameViewBeforeAndAfterTheSend() {
    // The capsule keeps one structural slot in `PopoverView`, so a send moves
    // it rather than rebuilding it — and the text view that holds first
    // responder, and the caret, is the same object below the answer as it was
    // under the context line.
    let model = PopoverFixtures.model(for: .prompt)
    let hosting = hosted(model)
    settle(hosting)
    let before = hosting.firstDescendant(of: FieldTextView.self)
    #expect(before != nil, "no prompt field in Prompt")

    model.beginStreaming(sentPrompt: "Polish this")
    settle(hosting)
    model.appendDelta(PopoverFixtures.sampleResult)
    model.finishTurn()
    settle(hosting)

    let fields = descendants(of: FieldTextView.self, in: hosting)
    #expect(fields.count == 1, "\(fields.count) prompt fields after the send")
    #expect(fields.first === before, "the field was rebuilt by the send, so the caret was dropped")
}

@MainActor
@Test func theFieldIsBelowTheAnswer() {
    let hosting = hosted(PopoverFixtures.model(for: .result))
    settle(hosting)
    guard let field = hosting.firstDescendant(of: FieldTextView.self),
          let answer = descendants(of: NSScrollView.self, in: hosting)
          .first(where: { $0.documentView is NSTextView && !($0.documentView is FieldTextView) })
    else {
        Issue.record("the field or the result area did not lay out")
        return
    }
    #expect(top(of: field, in: hosting) > bottom(of: answer, in: hosting),
            "the field is not below the answer")

    // In Prompt it is the bar (M10a): nothing above it, nothing beside it
    // but the capture button — no chips below it, no context line above.
    // Hosted at its own height: a taller host centres the bar in it.
    let promptModel = PopoverFixtures.model(for: .prompt)
    let prompt = hosted(promptModel, height: PopoverLayout.height(of: PopoverLayout.rows(for: promptModel)))
    settle(prompt)
    guard let promptField = prompt.firstDescendant(of: FieldTextView.self) else {
        Issue.record("the Prompt field did not lay out")
        return
    }
    #expect(top(of: promptField, in: prompt) < SpotlightMetric.barHeight,
            "the Prompt field is not in the bar at the top")
    #expect(descendants(of: NSScrollView.self, in: prompt).allSatisfy { $0.documentView is FieldTextView },
            "Prompt draws a scrolled row besides the field")
}

/// The popover in a real window — first responder needs one — placed far off
/// any display and never ordered front, so the run never puts it on screen.
/// The caller closes it.
@MainActor
private func windowed(_ model: SessionModel) -> (PopoverPanel, NSHostingView<AnyView>) {
    _ = NSApplication.shared
    let window = PopoverPanel(
        contentRect: CGRect(x: -10_000, y: -10_000, width: Tokens.Metric.popoverWidth, height: 600),
        styleMask: [.borderless, .nonactivatingPanel],
        backing: .buffered,
        defer: false
    )
    window.alphaValue = 0
    window.isReleasedWhenClosed = false
    let hosting = NSHostingView(rootView: AnyView(PopoverView(model: model)))
    hosting.sizingOptions = []
    hosting.frame = CGRect(x: 0, y: 0, width: Tokens.Metric.popoverWidth, height: 600)
    window.contentView?.addSubview(hosting)
    settle(hosting)
    return (window, hosting)
}

@MainActor
@Test func theFieldIsFirstResponderWhenATurnFinishes() {
    let model = PopoverFixtures.model(for: .streaming)
    let (window, hosting) = windowed(model)
    defer { window.close() }

    // The user tabbed to the answer while it streamed: the field let go.
    model.focus = .result
    settle(hosting)
    let field = hosting.firstDescendant(of: FieldTextView.self)
    #expect(field != nil)
    #expect(window.firstResponder !== field, "the field kept first responder with focus on the answer")

    model.finishTurn()
    settle(hosting)
    #expect(window.firstResponder === field, "the turn finished without a caret in the follow-up field")
}

/// An act conversation's field holds the keyboard from the press to the end
/// (the build spec §6): a card coming does not take it — a change is typed
/// there — nor does the turn's end, where the reply is; once the conversation
/// has ended the field goes.
@MainActor
@Test func aConversationsFieldHoldsTheKeyboardUntilItEnds() throws {
    let model = PopoverFixtures.model(for: .prompt)
    model.beginActConversation(sentPrompt: "send this to #glint-test on slack", connections: ["claude.ai Slack"])
    model.actConnected()
    let (window, hosting) = windowed(model)
    defer { window.close() }
    #expect(window.firstResponder === hosting.firstDescendant(of: FieldTextView.self))

    let held = try ActProposal.held(serverName: "claude.ai Slack", toolName: "mcp__claude_ai_Slack__slack_send_message",
                                    input: ["channel_id": "glint-test", "message": "Hello"]).get()
    model.enqueueActCard(ActCardModel.held(id: "r1", toolUseID: "t1", binding: held.binding,
                                           sanitised: ActSanitised(values: held.values, report: ActSanitiserReport()),
                                           connection: "Slack", toolPart: held.toolPart, shape: .measured,
                                           askedByGlint: true))
    settle(hosting)
    #expect(window.firstResponder === hosting.firstDescendant(of: FieldTextView.self), "the card took the keyboard")

    model.actCardCommitted(id: "r1")
    model.actCallEnded(id: "t1", .vendorError(reply: "channel_not_found"))
    model.actTurnEnded(note: nil)
    settle(hosting)
    let field = hosting.firstDescendant(of: FieldTextView.self)
    #expect(field != nil, "no field to reply in")
    #expect(window.firstResponder === field, "\(String(describing: window.firstResponder))")

    model.actConversationEnded(.closed)
    settle(hosting)
    #expect(hosting.firstDescendant(of: FieldTextView.self) == nil, "the field stayed after the end")
}

@MainActor
@Test func aClickInTheFieldMovesFocusThere() {
    // A click makes the field first responder without any key passing through
    // `KeyMap`. Focus has to follow, or the next update hands the caret back
    // to the answer mid-word and the footer names the answer's ⏎.
    let model = PopoverFixtures.model(for: .result)
    let (window, hosting) = windowed(model)
    defer { window.close() }
    model.focus = .result
    settle(hosting)
    guard let field = hosting.firstDescendant(of: FieldTextView.self) else {
        Issue.record("no follow-up field")
        return
    }
    #expect(window.firstResponder !== field)

    window.makeFirstResponder(field) // what a click does
    #expect(model.focus == .field, "the click put the caret in the field and focus stayed on the answer")
    model.promptText = "Shorter" // any later update
    settle(hosting)
    #expect(window.firstResponder === field, "the next update took the caret back out of the field")
}

@MainActor
@Test func aSelectionInTheFieldIsWhatCommandCCopies() {
    // The field reports its selection and the key map reads it (⌘C,
    // DESIGN §4.3). Asked of the table rather than performed: performing the
    // field's copy here would send `copy:` down a responder chain that ends in
    // a live text view, and a test has no business writing the owner's
    // clipboard.
    let model = PopoverFixtures.model(for: .result)
    let (window, hosting) = windowed(model)
    defer { window.close() }
    model.promptText = "Shorter, and warmer"
    settle(hosting)
    guard let field = hosting.firstDescendant(of: FieldTextView.self) else {
        Issue.record("no follow-up field")
        return
    }
    let copy = KeyChord(.character("c"), command: true)
    func answer() -> PopoverKeyAction? {
        KeyMap.action(for: copy, state: model.state, mode: model.mode, focus: model.focus,
                      fieldHasText: model.fieldHasText, fieldHasSelection: model.fieldHasSelection)
    }

    field.setSelectedRange(NSRange(location: 0, length: 7))
    #expect(model.fieldHasSelection, "the field's selection never reached the model")
    #expect(answer() == .copyField)

    field.setSelectedRange(NSRange(location: 3, length: 0))
    #expect(!model.fieldHasSelection)
    #expect(answer() == .copy)
}

// MARK: - The field's own keys, as AppKit delivers them

/// A key press the way a keystroke reaches the field: `keyDown(with:)` →
/// `interpretKeyEvents` → the delegate's `doCommandBy`, then whichever closure
/// `PopoverView` handed the field. The router tests above call
/// `handleFromField` themselves, so they cannot see that hookup — and it is
/// where ⇧⏎ lost its shift: the key bindings turn ⏎ and ⇧⏎ into the same
/// `insertNewline:` (measured: an off-screen `NSTextView` logs `insertNewline:`
/// for both, `noop:` for ⌘⏎, `insertBacktab:` for ⇧⇥).
@MainActor
private func press(
    _ characters: String,
    keyCode: UInt16,
    _ modifiers: NSEvent.ModifierFlags = [],
    in field: NSTextView
) {
    guard let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers,
        timestamp: ProcessInfo.processInfo.systemUptime,
        windowNumber: field.window?.windowNumber ?? 0, context: nil,
        characters: characters, charactersIgnoringModifiers: characters,
        isARepeat: false, keyCode: keyCode
    ) else {
        Issue.record("could not build the key event for keyCode \(keyCode)")
        return
    }
    field.keyDown(with: event)
}

@MainActor private func pressReturn(in field: NSTextView) { press("\r", keyCode: 36, in: field) }
@MainActor private func pressShiftReturn(in field: NSTextView) { press("\r", keyCode: 36, .shift, in: field) }
@MainActor private func pressEscape(in field: NSTextView) { press("\u{1b}", keyCode: 53, in: field) }
@MainActor private func pressTab(in field: NSTextView) { press("\t", keyCode: 48, in: field) }
/// ⇧⇥ arrives as the back-tab character, which is what the key bindings map
/// to `insertBacktab:`.
@MainActor private func pressShiftTab(in field: NSTextView) { press("\u{19}", keyCode: 48, .shift, in: field) }

@MainActor
@Test func shiftReturnIsANewlineInTheFieldInEveryState() {
    // DESIGN §4.3: ⇧⏎ is a newline in the field in Prompt, Streaming, Result
    // and Error. Below an answer it matters most with the field empty — the
    // default after every turn — where ⏎ is Replace: a ⇧⏎ read as ⏎ there
    // applied the answer to the source app on a key meant to start a second
    // line.
    for scenario in [PopoverFixtures.Scenario.prompt, .streaming, .result, .errorWithResult] {
        let (model, _, log) = wired(scenario)
        let (window, hosting) = windowed(model)
        defer { window.close() }
        model.focusField()
        settle(hosting)
        guard let field = hosting.firstDescendant(of: FieldTextView.self) else {
            Issue.record("\(scenario.rawValue): no prompt field")
            continue
        }
        model.promptText = "Shorter"
        settle(hosting)
        field.setSelectedRange(NSRange(location: (field.string as NSString).length, length: 0))

        pressShiftReturn(in: field)
        settle(hosting)
        #expect(log.events.isEmpty, "\(scenario.rawValue): ⇧⏎ acted: \(log.events)")
        #expect(field.string == "Shorter\n", "\(scenario.rawValue): the field reads \(field.string.debugDescription)")
        #expect(model.promptText == "Shorter\n", "\(scenario.rawValue): the newline never reached the model")
        #expect(model.fieldLineCount == 2, "\(scenario.rawValue): the capsule did not grow a line")
    }

    // And with the field empty below an answer, where ⏎ would be Replace.
    let (model, _, log) = wired(.result)
    let (window, hosting) = windowed(model)
    defer { window.close() }
    guard let field = hosting.firstDescendant(of: FieldTextView.self) else {
        Issue.record("no follow-up field")
        return
    }
    #expect(model.promptText.isEmpty)
    pressShiftReturn(in: field)
    settle(hosting)
    #expect(log.events.isEmpty, "⇧⏎ in an empty follow-up field acted: \(log.events)")
    #expect(field.string == "\n")
}

@MainActor
@Test func shiftReturnIsNeverClaimedFromThePanel() {
    // The other way a key can arrive: the panel's `performKeyEquivalent` asks
    // the router before the field sees the key. Claimed there, ⇧⏎ would be
    // swallowed before the field could type it, so the router leaves it alone
    // — and nothing is called back.
    for scenario in [PopoverFixtures.Scenario.prompt, .streaming, .result, .errorWithResult] {
        let (model, router, log) = wired(scenario)
        model.focusField()
        #expect(!router.handle(KeyChord(.enterOrReturn, shift: true)), "\(scenario.rawValue): ⇧⏎ was claimed")
        #expect(!router.handleFromField(KeyChord(.enterOrReturn, shift: true)),
                "\(scenario.rawValue): ⇧⏎ from the field was claimed")
        #expect(log.events.isEmpty, "\(scenario.rawValue): ⇧⏎ acted: \(log.events)")
    }
    // Through the panel itself, as AppKit calls it.
    let model = PopoverFixtures.model(for: .result)
    let log = CallbackLog()
    model.callbacks = PopoverCallbacks(primaryAction: { log.events.append("primary") })
    let controller = PopoverPanelController(model: model)
    defer { controller.invalidate() }
    guard let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: .shift,
        timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: 0, context: nil,
        characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
    ) else {
        Issue.record("could not build ⇧⏎")
        return
    }
    #expect(!controller.panel.performKeyEquivalent(with: event), "the panel claimed ⇧⏎")
    #expect(log.events.isEmpty)
}

@MainActor
@Test func returnFromTheFieldIsAnsweredAsTheFields() {
    let (model, _, log) = wired(.result)
    let (window, hosting) = windowed(model)
    defer { window.close() }
    guard let field = hosting.firstDescendant(of: FieldTextView.self) else {
        Issue.record("no follow-up field")
        return
    }
    // Empty: the answer as it is.
    pressReturn(in: field)
    #expect(log.events == ["primary"])

    // Typed: a follow-up — even with focus last reported on the answer, which
    // the field's ⏎ must not be answered from (`handleFromField`).
    model.promptText = "More formal"
    settle(hosting)
    model.focus = .result
    pressReturn(in: field)
    #expect(log.events == ["primary", "followUp:More formal"])
    #expect(model.promptText.isEmpty)
}

@MainActor
@Test func escapeFromTheFieldStopsATurnOrCloses() {
    let (streaming, _, streamingLog) = wired(.streaming)
    let (window, hosting) = windowed(streaming)
    defer { window.close() }
    guard let field = hosting.firstDescendant(of: FieldTextView.self) else {
        Issue.record("no field mid-turn")
        return
    }
    pressEscape(in: field)
    #expect(streamingLog.events == ["interrupt"], "Esc in the field mid-turn did not stop it")

    let (result, _, resultLog) = wired(.result)
    let (resultWindow, resultHosting) = windowed(result)
    defer { resultWindow.close() }
    guard let resultField = resultHosting.firstDescendant(of: FieldTextView.self) else {
        Issue.record("no follow-up field")
        return
    }
    pressEscape(in: resultField)
    #expect(resultLog.events == ["dismiss"])
}

@MainActor
@Test func tabFromTheFieldMovesFocusEachWay() {
    // Error with a result is the one ring with three stops, so it is the one
    // where Tab and ⇧Tab from the field land in different places: down past
    // the bottom to the answer, and back up to the button (`FocusRing`).
    let (model, _, _) = wired(.errorWithResult)
    let (window, hosting) = windowed(model)
    defer { window.close() }
    model.focusField()
    settle(hosting)
    guard let field = hosting.firstDescendant(of: FieldTextView.self) else {
        Issue.record("no follow-up field")
        return
    }
    pressTab(in: field)
    #expect(model.focus == .result, "⇥ from the field went to \(model.focus)")

    model.focusField()
    settle(hosting)
    pressShiftTab(in: field)
    #expect(model.focus == .button, "⇧⇥ from the field went to \(model.focus)")
}

// MARK: - Growth below the answer

@MainActor
private func reportedHeight(_ model: SessionModel, hostedAt height: CGFloat, hairline: CGFloat) -> CGFloat {
    var reported: CGFloat = 0
    let view = PopoverView(model: model) { reported = $0 }
        .environment(\.glintHairline, hairline)
    let hosting = NSHostingView(rootView: AnyView(view))
    hosting.sizingOptions = []
    hosting.frame = CGRect(x: 0, y: 0, width: Tokens.Metric.popoverWidth, height: height)
    hosting.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.35))
    hosting.layoutSubtreeIfNeeded()
    return reported
}

/// `PopoverGrowthTests`' promise for every state with a compressible answer
/// and a capsule below it: what the popover asks for does not depend on what
/// it was given, at either pixel density.
@MainActor
@Test func theRequestDoesNotFollowTheGrantBelowTheAnswer() {
    for scenario in [PopoverFixtures.Scenario.streaming, .result, .resultFollowUp, .errorWithResult] {
        for hairline: CGFloat in [1, 0.5] {
            let cramped = reportedHeight(PopoverFixtures.model(for: scenario), hostedAt: 149, hairline: hairline)
            let roomy = reportedHeight(PopoverFixtures.model(for: scenario), hostedAt: 900, hairline: hairline)
            #expect(cramped > 0 && roomy > 0)
            #expect(abs(cramped - roomy) < 0.25,
                    "\(scenario.rawValue) at \(hairline) pt: \(cramped) pt given 149, \(roomy) pt given 900")
        }
    }
}

/// Mid-turn the window only grows — except when the follow-up field gives back
/// lines the user typed, where refusing would leave the popover centred low in
/// a window too tall for it.
@Test func aMidTurnShrinkIsTheFieldGivingBackLinesOrNothing() {
    // The stream re-laying out does not shrink the window mid-turn.
    #expect(!PopoverLayout.allowsShrink(state: .streaming, atTurnBoundary: false,
                                        fieldLines: 2, fieldLinesAtLastHeight: 2))
    #expect(!PopoverLayout.allowsShrink(state: .streaming, atTurnBoundary: false,
                                        fieldLines: 3, fieldLinesAtLastHeight: 2))
    // ⌫ through a ⇧⏎ newline does.
    #expect(PopoverLayout.allowsShrink(state: .streaming, atTurnBoundary: false,
                                       fieldLines: 1, fieldLinesAtLastHeight: 3))
    // As do a turn boundary and every other state.
    #expect(PopoverLayout.allowsShrink(state: .streaming, atTurnBoundary: true,
                                       fieldLines: 1, fieldLinesAtLastHeight: 1))
    for state in [PopoverState.prompt, .result, .error] {
        #expect(PopoverLayout.allowsShrink(state: state, atTurnBoundary: false,
                                           fieldLines: 1, fieldLinesAtLastHeight: 1))
    }
}

/// The same rule as the controller runs it. `allowsShrink` alone cannot catch a
/// controller that stops recording the field's lines with each height it takes:
/// the count it compares against then stays at one, and no mid-turn shrink can
/// ever be the field's. Nothing here is shown — with no placement the
/// controller takes the height and stops before touching a window.
@MainActor
@Test func theControllerLetsTheFieldGiveBackLinesMidTurn() {
    let model = PopoverFixtures.model(for: .streaming)
    let controller = PopoverPanelController(model: model)
    defer { controller.invalidate() }
    #expect(model.state == .streaming)

    // The turn's first height spends the boundary's one shrink.
    controller.contentHeightChanged(300)
    #expect(controller.targetHeight == 300)
    // ⇧⏎ twice: three lines, and the window grows by two steps.
    model.fieldLineCount = 3
    controller.contentHeightChanged(340)
    #expect(controller.targetHeight == 340)
    // The stream re-laying out shorter, the field unchanged: refused.
    controller.contentHeightChanged(330)
    #expect(controller.targetHeight == 340, "the window shrank mid-turn with the field unchanged")
    // ⌫ twice: the field gives its lines back, and the window follows.
    model.fieldLineCount = 1
    controller.contentHeightChanged(300)
    #expect(controller.targetHeight == 300, "the field gave back two lines and the window kept them")
}

/// ⇧⏎ grows the follow-up field to three lines below the answer. The answer is
/// the only compressible row, so unless the arithmetic counts those lines the
/// 40 pt come out of the answer instead of being added to the window — and the
/// request follows the grant again.
@MainActor
@Test func aThreeLineFollowUpGrowsTheWindowNotIntoTheAnswer() {
    for hairline: CGFloat in [1, 0.5] {
        let oneLine = reportedHeight(PopoverFixtures.model(for: .result), hostedAt: 900, hairline: hairline)

        let tall = { () -> SessionModel in
            let model = PopoverFixtures.model(for: .result)
            model.promptText = "Shorter\nwarmer\nand in French"
            return model
        }
        let cramped = reportedHeight(tall(), hostedAt: 149, hairline: hairline)
        let roomy = reportedHeight(tall(), hostedAt: 900, hairline: hairline)
        #expect(abs(cramped - roomy) < 0.25,
                "at \(hairline) pt: a three-line follow-up asked \(cramped) given 149, \(roomy) given 900")
        #expect(abs((roomy - oneLine) - 2 * Tokens.Shape.capsuleLineStep) < 0.25,
                "at \(hairline) pt: three lines asked \(roomy - oneLine) pt more than one")
    }
}
