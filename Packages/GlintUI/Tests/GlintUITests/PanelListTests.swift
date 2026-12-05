//  PanelListTests.swift — the in-panel lists and the history (M5).
//
//  Every list M5 adds is drawn inside the panel, never as an `NSMenu`
//  (DESIGN §3), and moved through with the keyboard. These hold the value and
//  the model: focus movement, disabled rows, the confirmation a removal asks
//  for, and one list open at a time with focus going back where it came from.

import AppKit
import GlintCore
import Testing
@testable import GlintUI

private let rows = [
    PanelRow(id: "none", title: "No voice"),
    PanelRow(id: "work", title: "Work email", isChecked: true, isDeletable: true),
    PanelRow(id: "broken", title: "Broken voice", isEnabled: false),
]

@Test func focusMovesClampedNotWrapped() {
    var list = PanelList(kind: .skills, rows: rows)
    #expect(list.focusedIndex == 0)
    let upFromTop = list.moveFocus(forward: false)
    #expect(!upFromTop, "↑ from the first row moved")
    #expect(list.focusedIndex == 0)
    let down1 = list.moveFocus(forward: true)
    let down2 = list.moveFocus(forward: true)
    #expect(down1 && down2)
    #expect(list.focusedIndex == 2)
    let downFromBottom = list.moveFocus(forward: true)
    #expect(!downFromBottom, "↓ from the last row wrapped")
    #expect(list.focusedIndex == 2)
    // A focused index out of range is clamped, and an empty list has none.
    #expect(PanelList(kind: .skills, rows: rows, focusedIndex: 9).focusedIndex == 2)
    #expect(PanelList(kind: .skills, rows: []).focusedRow == nil)
}

@Test func onlyOneRowConfirmsAtATime() {
    var list = PanelList(kind: .history, rows: rows)
    list.requestConfirmation(rowID: "work", text: "Forget 'Work email'?")
    #expect(list.confirmingRow?.id == "work")
    list.requestConfirmation(rowID: "none", text: "Forget 'No voice'?")
    #expect(list.rows.filter { $0.pendingConfirmation != nil }.map(\.id) == ["none"])
    list.cancelConfirmation()
    #expect(list.confirmingRow == nil)
    // Cancelling keeps every row.
    #expect(list.rows.map(\.id) == rows.map(\.id))
}

@Test func groupLabelsSitAboveTheFirstRowOfEachGroup() {
    let history = PanelList(kind: .history, rows: [
        PanelRow(id: "a", title: "A", group: "Pinned"),
        PanelRow(id: "b", title: "B", group: "Pinned"),
        PanelRow(id: "c", title: "C", group: "Recent"),
    ])
    #expect(history.groupLabels.map(\.label) == ["Pinned", "Recent"])
    #expect(history.groupLabels.map(\.rowIndex) == [0, 2])
    #expect(PanelList(kind: .skills, rows: rows).groupLabels.isEmpty)
}

// MARK: - The model

@MainActor
private func prompt(focus: FocusTarget = .skills) -> SessionModel {
    let model = PopoverFixtures.model(for: .prompt)
    model.voicesExist = true
    model.focus = focus
    return model
}

@MainActor
@Test func openingAListPutsTheKeyboardOnItAndClosingGivesItBack() {
    // From M10a the skills list opens from the model & effort icon.
    let model = prompt(focus: .icon(.modelEffort))
    model.openList(PanelList(kind: .skills, rows: rows, focusedIndex: 1))
    #expect(model.focus == .listRow(1))
    #expect(model.keyContext.list?.kind == .skills)
    model.moveListFocus(forward: true)
    #expect(model.focus == .listRow(2))
    #expect(model.list?.focusedIndex == 2)
    model.closeList()
    #expect(model.list == nil)
    #expect(model.focus == .icon(.modelEffort), "focus did not return to the control that opened the list")
}

/// One list at a time: opening another replaces it, and closing returns
/// focus to the control that opened the first.
@MainActor
@Test func oneListAtATime() {
    let model = prompt(focus: .icon(.modelEffort))
    model.openList(PanelList(kind: .skills, rows: rows))
    model.openList(PanelList(kind: .conversations, rows: [PanelRow(id: "new", title: "New conversation")]))
    #expect(model.list?.kind == .conversations)
    #expect(model.focus == .listRow(0))
    model.closeList()
    #expect(model.list == nil)
    #expect(model.focus == .icon(.modelEffort))
}

/// Disabled rows are drawn and read; ⏎ on one reaches no lane.
@MainActor
@Test func aDisabledRowPicksNothing() {
    let model = prompt()
    var picked: [String] = []
    model.callbacks.pickListRow = { _, id in picked.append(id) }
    model.openList(PanelList(kind: .skills, rows: rows, focusedIndex: 2))
    let router = PopoverKeyRouter(model: model)
    #expect(router.handle(KeyChord(.enterOrReturn)), "⏎ on a disabled row fell through to the field")
    #expect(picked.isEmpty)
    model.moveListFocus(forward: false)
    router.handle(KeyChord(.enterOrReturn))
    #expect(picked == ["work"])
}

/// The confirmation round trip through the router: ⌫ asks the lane, the lane
/// puts the question on the row, ⏎ confirms and Esc keeps it.
@MainActor
@Test func theConfirmationStateRoundTrips() {
    let model = prompt()
    var events: [String] = []
    model.callbacks.deleteListRow = { kind, id in
        events.append("delete:\(kind):\(id)")
        model.list?.requestConfirmation(rowID: id, text: "Forget '\(id)'?")
    }
    model.callbacks.confirmRow = { kind, id in events.append("confirm:\(kind):\(id)") }
    model.callbacks.cancelConfirmation = { kind, id in
        events.append("keep:\(kind):\(id)")
        model.list?.cancelConfirmation()
    }
    model.openList(PanelList(kind: .skills, rows: rows, focusedIndex: 1))
    let router = PopoverKeyRouter(model: model)
    router.handle(KeyChord(.delete))
    #expect(model.list?.confirmingRow?.id == "work")
    #expect(model.footerText == "⏎ Forget · esc Keep")
    // Esc keeps the row and the list stays open.
    router.handle(KeyChord(.escape))
    #expect(model.list != nil)
    #expect(model.list?.confirmingRow == nil)
    router.handle(KeyChord(.delete))
    router.handle(KeyChord(.enterOrReturn))
    #expect(events == ["delete:skills:work", "keep:skills:work", "delete:skills:work", "confirm:skills:work"])
}

/// A lane that empties or shrinks its list does not leave the keyboard on a
/// row that is gone.
@MainActor
@Test func aListThatShrinksKeepsFocusOnARow() {
    let model = prompt(focus: .skills)
    model.openList(PanelList(kind: .skills, rows: rows, focusedIndex: 2))
    model.list = PanelList(kind: .skills, rows: Array(rows.prefix(1)))
    #expect(model.focus == .listRow(0))
    model.list = nil
    #expect(model.focus == .skills)
}

// MARK: - The history

@MainActor
private func composeWithHistory() -> SessionModel {
    PopoverFixtures.model(for: .promptHistory)
}

@MainActor
@Test func theHistoryIsEnteredByDownAndLeftByUp() {
    let model = composeWithHistory()
    let router = PopoverKeyRouter(model: model)
    #expect(model.showsHistory)
    router.handleFromField(KeyChord(.downArrow))
    #expect(model.focus == .historyRow(0))
    router.handle(KeyChord(.downArrow))
    #expect(model.focus == .historyRow(1))
    router.handle(KeyChord(.upArrow))
    router.handle(KeyChord(.upArrow))
    #expect(model.focus == .field, "↑ from the first history row did not return to the field")
    // With text in the field ↓ is the field's own.
    model.promptText = "Draft a reply"
    #expect(!router.handleFromField(KeyChord(.downArrow)))
    #expect(model.focus == .field)
}

@MainActor
@Test func aHistoryRowOpensAndForgetsByItsID() {
    let model = composeWithHistory()
    var events: [String] = []
    model.callbacks.openHistoryRow = { events.append("open:\($0)") }
    model.callbacks.forgetHistoryRow = { events.append("forget:\($0)") }
    let router = PopoverKeyRouter(model: model)
    model.enterHistory()
    router.handle(KeyChord(.downArrow))
    router.handle(KeyChord(.enterOrReturn))
    router.handle(KeyChord(.delete))
    #expect(events == ["open:b", "forget:b"])
    #expect(model.footerText == "⏎ Open · ⌫ Forget · esc")
}

/// A row still finishing, or unreadable, opens nothing — by ⏎ (claimed and
/// inert, `KeyMap`) and by a click, which performs `openHistoryRow` on the
/// row it focuses — and ⌫ still forgets it (lane C's seam request: until now
/// only `ConversationBook.openRow` [App] ignored it). Mutation: the router
/// opens a disabled row.
@MainActor
@Test func aDisabledHistoryRowOpensNothingByKeyOrClick() {
    let model = composeWithHistory()
    guard var history = model.history else {
        Issue.record("the fixture has no history")
        return
    }
    history.rows.append(PanelRow(id: "finishing", title: "Finishing", status: "Finishing…", isEnabled: false,
                                 isDeletable: true, group: "Recent"))
    model.history = history
    let disabled = history.rows.count - 1
    var events: [String] = []
    model.callbacks.openHistoryRow = { events.append("open:\($0)") }
    model.callbacks.forgetHistoryRow = { events.append("forget:\($0)") }
    let router = PopoverKeyRouter(model: model)

    model.focusHistoryRow(disabled)
    #expect(router.handle(KeyChord(.enterOrReturn)), "⏎ on a disabled row fell through")
    router.perform(.openHistoryRow) // what a click does
    #expect(events.isEmpty)
    #expect(model.footerText == "⌫ Forget · esc")
    router.handle(KeyChord(.delete))
    #expect(events == ["forget:finishing"])
}

/// ↓ with no modifier goes straight to the first responder — the field — and
/// never past the panel's `performKeyEquivalent`, so the panel claims it
/// before dispatch, and only when the table says `enterHistory`. No window is
/// shown: the event is handed to the controller's check directly.
@MainActor
@Test func downIntoTheHistoryIsClaimedBeforeTheFieldSeesIt() {
    let model = composeWithHistory()
    let controller = PopoverPanelController(model: model)
    defer { controller.invalidate() }
    func key(_ characters: String, _ code: UInt16) -> NSEvent? {
        NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                         context: nil, characters: characters, charactersIgnoringModifiers: characters,
                         isARepeat: false, keyCode: code)
    }
    guard let down = key("\u{F701}", 125), let up = key("\u{F700}", 126) else {
        Issue.record("could not build the arrow keys")
        return
    }
    #expect(!controller.claimFromField(up))
    #expect(controller.claimFromField(down))
    #expect(model.focus == .historyRow(0))
    // With text in the field, ↓ is the caret's.
    model.focus = .field
    model.promptText = "Draft a reply"
    #expect(!controller.claimFromField(down))
    #expect(model.focus == .field)
}

/// An input method composing the first word in the empty field holds marked
/// text the model never sees (`PromptFieldView`), and ↓ is how it steps
/// through its candidates. The claim is made before the field — and so the
/// input method — gets the key, so it asks the field itself: while it
/// composes, ↓ is not the history's (the M5 review, finding 8). A real
/// field with real marked text, in the controller's own content view, with
/// no window shown. Mutation: drop the check in `claimFromField` — ↓ is
/// claimed mid-composition and focus leaves the field.
@MainActor
@Test func downIsNotClaimedWhileAnInputMethodComposes() {
    let model = composeWithHistory()
    let controller = PopoverPanelController(model: model)
    defer { controller.invalidate() }
    let field = FieldTextView(frame: CGRect(x: 0, y: 0, width: 300, height: 20))
    controller.panel.contentView?.addSubview(field)
    guard let down = NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                      windowNumber: 0, context: nil, characters: "\u{F701}",
                                      charactersIgnoringModifiers: "\u{F701}", isARepeat: false, keyCode: 125)
    else {
        Issue.record("could not build ↓")
        return
    }
    field.setMarkedText("ka", selectedRange: NSRange(location: 2, length: 0),
                        replacementRange: NSRange(location: NSNotFound, length: 0))
    #expect(field.hasMarkedText(), "nothing is being composed: nothing to test")
    #expect(model.promptText.isEmpty, "the model saw the composition; the premise is gone")

    #expect(!controller.claimFromField(down), "↓ was taken from the input method mid-composition")
    #expect(model.focus == .field)

    // Committed and gone, the field is empty to both again: ↓ is the
    // history's, as before.
    field.unmarkText()
    field.string = ""
    #expect(!field.hasMarkedText())
    #expect(controller.claimFromField(down))
    #expect(model.focus == .historyRow(0))
}

/// What's sent opened mid-turn (a click on the context line's lead — DESIGN
/// §9.3 describes the list while a turn streams): Esc closes it and the turn
/// goes on; the Stop control is not drawn under it and is no Tab stop while
/// it is open; and the turn's end closes it, the first ⏎ after it inert,
/// since a ⏎ pressed then was meant for the row. Until the M5 review (finding
/// 7) Esc stopped the turn with the list still open, and the list outlived
/// the turn with focus in the field, where the next ⏎ Replaced. Mutations:
/// test Streaming before the list in `escapeAction`; drop `closeList` from
/// `finishTurn`.
@MainActor
@Test func aListOpenedMidTurnIsClosedByEscAndByTheTurnsEnd() {
    let model = PopoverFixtures.model(for: .streaming)
    var events: [String] = []
    model.callbacks.interrupt = { events.append("interrupt") }
    model.callbacks.closeList = { events.append("closeList") }
    let router = PopoverKeyRouter(model: model)
    let whatsSent = PanelList(kind: .whatsSent, rows: [PanelRow(id: "route", title: "To Claude", isEnabled: false)])

    model.openList(whatsSent)
    #expect(model.focus == .listRow(0))
    #expect(model.footerText == "esc Close")
    #expect(!model.showsStopControl, "the Stop control is drawn under a list whose footer is `esc Close`")
    #expect(!model.focusOrder.contains(.stopButton))
    router.handle(KeyChord(.escape))
    #expect(events == ["closeList"], "Esc did \(events)")
    #expect(model.list == nil)
    #expect(model.state == .streaming)
    #expect(model.showsStopControl)
    #expect(model.footerText == "esc Stop")

    model.openList(whatsSent)
    model.finishTurn()
    #expect(model.list == nil, "the list outlived the turn")
    #expect(model.focus == .field)
    #expect(model.endedUnderStop, "the ⏎ meant for the list's row would write")
    #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: model.keyContext) == .inert)
}

/// No question outlives the turn it was asked under: a confirming row open
/// as the turn ends goes with it, whichever way it ends.
@MainActor
@Test func noQuestionOutlivesTheTurn() {
    var asking = PanelList(kind: .conversations, rows: [PanelRow(id: "c1", title: "T")])
    asking.requestConfirmation(rowID: "c1", text: "Forget 'T'?")
    let finished = PopoverFixtures.model(for: .streaming)
    finished.openList(asking)
    finished.finishTurn()
    #expect(finished.list == nil)
    #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: finished.keyContext) == .inert)

    let failed = PopoverFixtures.model(for: .streaming)
    failed.openList(asking)
    failed.showError(.engine(kind: .processDied, engine: .claude, otherEngineReady: false, providerMessage: nil))
    #expect(failed.list == nil)
    #expect(failed.endedUnderStop, "the ⏎ meant for the question would run Try again")
}

/// The history is part of Prompt only: it is not drawn, keyed or counted in
/// any other state.
@MainActor
@Test func theHistoryIsAPromptSection() {
    let model = composeWithHistory()
    #expect(model.focusOrder.last == .historyRow(0))
    model.beginStreaming(sentPrompt: "Draft a reply")
    #expect(!model.showsHistory)
    #expect(!model.focusOrder.contains(.historyRow(0)))
    #expect(PopoverLayout.rows(for: model).historyRows == 0)
}

// MARK: - The focus ring inside a scrolled list (the M10a seam review)

/// **A focused row's ring fits inside the scroll view that clips it** —
/// every row of a list and of the history, at the popover's width: the ring
/// stands `focusRingOutset` outside the row, and the rows' content keeps that
/// much room on every side. `PopoverLayout` counts the room, so the panel is
/// placed for it, and both views pad by it. Mutations: `ScrolledRowRing.room`
/// 0; the history without the padding; `PopoverLayout` not counting it.
@MainActor
@Test func aFocusedRowsRingFitsInsideItsScrollView() throws {
    let width = Tokens.Metric.contentWidth
    for (rows, height) in [(Tokens.Metric.panelListMaxVisibleRows, Tokens.Metric.panelListRowHeight),
                           (Tokens.Metric.historyMaxVisibleRows, Tokens.Metric.historyRowHeight)]
    {
        let content = CGRect(origin: .zero, size: ScrolledRowRing.contentSize(rows: rows, rowHeight: height,
                                                                            width: width))
        for index in 0 ..< rows {
            let ring = ScrolledRowRing.ringRect(row: index, rowHeight: height, width: width)
            #expect(content.contains(ring), "row \(index): its ring \(ring) is clipped by \(content)")
        }
    }
    #expect(ScrolledRowRing.room >= Tokens.Shape.focusRingOutset)

    // The list's arithmetic counts the room the views pad by. M10a: the
    // list is a piece of glass of its own below the bar, `pieceGap` apart,
    // as tall as `SpotlightListLayout` counts it — the room included.
    let two = PanelList(kind: .skills, rows: [PanelRow(id: "a", title: "A"), PanelRow(id: "b", title: "B")])
    var rows = PopoverLayout.bar()
    rows.listHeight = SpotlightListLayout.height(of: two, scale: .standard)
    let listHeight = PopoverLayout.height(of: rows) - PopoverLayout.height(of: PopoverLayout.bar())
    #expect(listHeight == SpotlightMetric.pieceGap + SpotlightListLayout.header(.standard)
        + SpotlightListLayout.ruleHeight + 2 * SpotlightListLayout.row(.standard) + 2 * ScrolledRowRing.room
        + SpotlightListLayout.bottomInset)
    var history = PopoverLayout.bar()
    history.historyRows = 1
    #expect(PopoverLayout.height(of: history) - PopoverLayout.height(of: PopoverLayout.bar())
        == SpotlightMetric.pieceGap + 2 * SpotlightMetric.piecePadV + Tokens.Metric.historyRowHeight
        + 2 * ScrolledRowRing.room)

    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    let source = try String(contentsOf: root.appendingPathComponent("Sources/GlintUI/Views/PanelListView.swift"),
                            encoding: .utf8)
    // M10a: the old in-panel list went with the context line; the history
    // is the one scrolled list left in this file.
    #expect(codeLines(of: source).filter { $0.contains(".padding(ScrolledRowRing.room)") }.count == 1,
            "the history pads its rows")

    // M10a's lists behind the icons scroll too (lane P2's
    // `SpotlightListView`): their rows keep the same room inside the clip,
    // and their arithmetic counts it.
    let spotlight = try String(contentsOf: root.appendingPathComponent(
        "Sources/GlintUI/Views/Spotlight/SpotlightListView.swift"), encoding: .utf8)
    #expect(codeLines(of: spotlight).filter { $0.contains(".padding(ScrolledRowRing.room)") }.count == 1,
            "the Spotlight list pads its rows")
    let one = PanelList(kind: .memories, rows: [PanelRow(id: "a", title: "A")])
    #expect(SpotlightListLayout.height(of: one, scale: .standard)
        == SpotlightListLayout.header(.standard) + SpotlightListLayout.ruleHeight + SpotlightListLayout.row(.standard)
        + 2 * ScrolledRowRing.room + SpotlightListLayout.bottomInset)
}
