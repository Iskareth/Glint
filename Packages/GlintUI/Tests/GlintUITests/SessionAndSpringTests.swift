//  SessionAndSpringTests.swift — the model's state rules and the height spring.
//
//  The spring matters because DESIGN §7.1 drives the window's height with it per
//  frame: if it overshot visibly, every streamed answer would wobble the window
//  ("nothing bounces, nothing overshoots visibly").

import Testing
@testable import GlintUI

// MARK: - SpringSolver

@Test func theSpringSettlesOnItsTarget() {
    var spring = SpringSolver(value: 149)
    spring.retarget(320)
    for _ in 0 ..< 240 where !spring.isSettled {
        spring.advance(by: 1.0 / 60.0)
    }
    #expect(spring.isSettled)
    #expect(abs(spring.value - 320) < 0.5)
}

@Test func theSpringDoesNotOvershootVisibly() {
    var spring = SpringSolver(value: 149)
    spring.retarget(320)
    var peak = 0.0
    for _ in 0 ..< 240 {
        spring.advance(by: 1.0 / 60.0)
        peak = max(peak, spring.value)
    }
    // dampingFraction 0.82 allows a hair of overshoot; more than 2 pt on a
    // 171 pt growth would read as a bounce.
    #expect(peak - 320 < 2)
}

@Test func theSpringSurvivesADroppedFrame() {
    var spring = SpringSolver(value: 100)
    spring.retarget(400)
    spring.advance(by: 0.5) // half a second between ticks
    #expect(spring.value.isFinite)
    #expect(spring.value <= 402)
}

@Test func snapIsTheReduceMotionPath() {
    var spring = SpringSolver(value: 100)
    spring.snap(to: 260)
    #expect(spring.value == 260)
    #expect(spring.isSettled)
}

// MARK: - SessionModel

@MainActor
@Test func theChipRowIsOmittedWhenThereAreNoChips() {
    let model = PopoverFixtures.model(for: .promptAsk)
    #expect(model.chips.isEmpty)
    #expect(!model.showsChipRow)
    #expect(model.mode == .ask)
}

@MainActor
@Test func theStatusLineIsTheResultAreaUntilTheFirstDelta() {
    let model = PopoverFixtures.model(for: .streamingThinking)
    #expect(model.showsStatusLine)
    #expect(model.isThinking)
    // The status line *is* the result area until the first delta: showing both
    // would put `Thinking…` above an empty text view (DESIGN §6.5).
    #expect(!model.hasResultArea)

    model.appendDelta("Thanks for")
    #expect(!model.showsStatusLine)
    #expect(!model.isThinking) // the shimmer stops at the first delta
    #expect(model.hasResultArea)
}

@MainActor
@Test func theChipRowIsHiddenOnceATurnHasStarted() {
    let model = PopoverFixtures.model(for: .prompt)
    // The popover offers no chips (M10a, decision 327); the chips' kept code
    // is given its own.
    model.chips = PopoverFixtures.editChips
    #expect(model.showsChipRow)
    model.beginStreaming(sentPrompt: "Polish this")
    #expect(!model.showsChipRow)
    #expect(model.footerText == "esc Stop")
}

@MainActor
@Test func aNewTurnClearsTheResultArea() {
    let model = PopoverFixtures.model(for: .result)
    #expect(model.result.hasText)
    model.beginStreaming(sentPrompt: "Shorter")
    #expect(!model.result.hasText)
    #expect(model.showsStatusLine)
}

@MainActor
@Test func aFinishedTurnLeavesAnEmptyFollowUpFieldBelowTheAnswer() {
    // Decision 61 supersedes 45: the field does not have to be Tabbed back to;
    // it is below the answer, empty, focused, with the follow-up placeholder.
    let model = PopoverFixtures.model(for: .result)
    #expect(model.sentPrompt != nil)
    #expect(model.capsulePlacement == .belowBody)
    #expect(model.focus == .field)
    #expect(model.isFollowUpField)
    #expect(model.promptText.isEmpty)
    // M10a: the bare field's reply (DESIGN §9.2), where decision 61 said
    // `Ask for a change…`.
    #expect(model.placeholder == "Reply to continue")
    // Empty, so ⏎ applies the answer and the footer is the answer's.
    #expect(model.footerText == "⏎ Replace · ⌘⏎ Insert · ⌘C Copy · esc")
    model.promptText = "Shorter"
    #expect(model.footerText == "⏎ Send · ⌘⏎ Insert · esc")
}

@MainActor
@Test func anErrorKeepsTheResultAreaOnlyWhenItCarriesAResult() {
    let withResult = PopoverFixtures.model(for: .errorWithResult)
    #expect(withResult.state == .error)
    #expect(withResult.hasResultArea) // the `Paste` action needs visible text

    let withoutResult = PopoverFixtures.model(for: .errorEmpty)
    #expect(withoutResult.state == .error)
    #expect(!withoutResult.hasResultArea)
    #expect(withoutResult.error?.actionTitle == "Try again")
}

@MainActor
@Test func theCardAndNoticeLayoutsHaveNoFieldNoChipsAndNoContextLine() {
    let card = PopoverFixtures.model(for: .engineMissing)
    #expect(!card.showsCapsule)
    #expect(!card.showsChipRow)
    // M10a: no state draws a context line (it was deleted with its view).
    #expect(card.focus == .button)

    let notice = PopoverFixtures.model(for: .secureInput)
    #expect(!notice.showsCapsule)
    #expect(notice.footerText == nil)
    #expect(notice.noticeRow == .secureInput(appName: "1Password"))
}

@MainActor
@Test func theNoSelectionStateIsAnAskPromptWithAnInlineNotice() {
    let model = PopoverFixtures.model(for: .noSelection)
    #expect(model.state == .prompt)
    #expect(model.mode == .ask)
    #expect(model.noticeRow == .noSelection)
    // The row stays for the popover session: it is part of a working Prompt.
    #expect(model.footerText == "⏎ Send · answer will Copy · esc")
}

@MainActor
@Test func everyStateInTheDesignTableIsReachable() {
    // DESIGN §11 step 3, as a test rather than as a click-through.
    for scenario in PopoverFixtures.Scenario.allCases {
        let model = PopoverFixtures.model(for: scenario)
        #expect(PopoverState.allCases.contains(model.state), "\(scenario) produced no state")
    }
    let states = Set(PopoverFixtures.Scenario.allCases.map { PopoverFixtures.model(for: $0).state })
    #expect(states == Set(PopoverState.allCases))
}

@MainActor
@Test func theResultStoreCopiesTheWholeTurnWhenNothingIsSelected() {
    let store = ResultTextStore()
    store.append("Hello, ")
    store.append("world.")
    #expect(store.text == "Hello, world.")
    #expect(store.copyableText() == "Hello, world.")
    store.beginTurn()
    #expect(store.text.isEmpty)
    #expect(!store.hasText)
}

// MARK: - The view and the arithmetic agree (DESIGN §6.5, §7.1)

/// M10a: no row is a divider any more — the body divider and the footer's
/// went with the context line's layout — so the rule this held ("the view
/// draws a body exactly where the arithmetic counts one") is now that the
/// bar grows into the card in exactly the states that have a conversation,
/// and the card counts its latest exchange's body in exactly those. That the
/// drawn card is as tall as counted is `popoverLayoutRowsMatchTheRenderedPopover`.
@MainActor
@Test func theDividerAgreesWithTheHeightArithmetic() {
    for scenario in PopoverFixtures.Scenario.allCases {
        let model = PopoverFixtures.model(for: scenario)
        let rows = PopoverLayout.rows(for: model)
        let conversation = [.streaming, .result, .error, .act].contains(model.state)
        #expect(rows.card == conversation, "\(scenario): the card and the state disagree")
        #expect((rows.capsuleLines > 0) == (model.state == .prompt), "\(scenario): the bar and the state disagree")
        let hasBody = model.showsStatusLine || model.hasResultArea || model.state == .error
            || model.showsActLine || model.actCardLines != nil
            || (model.state == .act && model.actConversation != nil)
            || model.connectCardOnScreen?.phase == .shown
        let counted = rows.statusLine || rows.resultAreaHeight > 0 || rows.errorSentenceLines > 0
            || rows.actLineHeight > 0 || rows.actCardHeight > 0 || rows.actConversationHeight > 0
            || rows.actConnectCardHeight > 0
        #expect(hasBody == counted, "\(scenario): the view and the arithmetic disagree about the body")
        if hasBody { #expect(rows.card, "\(scenario): a body outside the card") }
    }

    // And the thinking state is one of them — the state every single use passes
    // through.
    let thinking = PopoverFixtures.model(for: .streamingThinking)
    #expect(thinking.showsStatusLine)
    #expect(PopoverLayout.rows(for: thinking).statusLine)
}

@MainActor
@Test func theResultStoreReadsReduceMotionAtAnimationTime() {
    // DESIGN §7.2: read at animation time, never cached at launch. It is also
    // what makes the demo harness's Reduce Motion picker reach the result area,
    // which is the substitute DESIGN §11 step 5 asks the reviewer to confirm.
    defer { DesignContextOverride.current = nil }
    let store = ResultTextStore()
    DesignContextOverride.current = DesignContext(reduceMotion: true, opaqueChrome: false, dark: false)
    #expect(store.reduceMotion)
    DesignContextOverride.current = DesignContext(reduceMotion: false, opaqueChrome: false, dark: false)
    #expect(!store.reduceMotion)
}

@MainActor
@Test func aTurnBoundaryEmptiesTheTurnEvenWhileTheOldTextFadesOut() {
    defer { DesignContextOverride.current = nil }
    DesignContextOverride.current = DesignContext(reduceMotion: false, opaqueChrome: false, dark: false)
    let store = ResultTextStore()
    store.append("The previous turn.")
    store.beginTurn()
    // The cross-fade is what the reader sees; the turn itself is empty at once,
    // so `hasText`, the status line and ⌘C never lag a turn behind.
    #expect(store.text.isEmpty)
    #expect(!store.hasText)
    #expect(store.copyableText().isEmpty)
    store.append("The new turn.")
    #expect(store.text == "The new turn.")
}
