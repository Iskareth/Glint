//  HistoryRowsTests.swift — the history's rows and the conversation picker
//  (M5 lane C).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private let now = Date(timeIntervalSince1970: 1_791_000_000)

private func conversation(title: String = "Reply to Sam", outcome: TurnOutcome = .complete, app: String = "Mail",
                          answer: String = "Thanks, Sam.", updated: Date = now - 120, pinned: Bool = false)
    -> Conversation
{
    let turn = ConversationTurn(kind: .first, time: updated, engine: "claude", model: "", app: app, mode: .ask,
                                selection: "", asked: "Reply", answer: answer, outcome: outcome)
    return Conversation(id: UUID(), title: title, createdAt: updated, updatedAt: updated, isPinned: pinned,
                        turns: [turn])
}

@Test func pinnedComeFirstThenRecent() throws {
    let pinned = HistoryRows.Item(conversation(title: "Q3 budget", pinned: true), inFlight: false)
    let recent = HistoryRows.Item(conversation(title: "Reply to Sam"), inFlight: false)
    let list = try #require(HistoryRows.list(pinned: [pinned], recent: [recent], now: now))
    #expect(list.kind == .history)
    #expect(list.rows.map(\.title) == ["Q3 budget", "Reply to Sam"])
    #expect(list.groupLabels.map(\.label) == ["Pinned", "Recent"])
    #expect(list.rows[0].glyph == "pin.fill")
    #expect(list.rows[1].glyph == nil)
    #expect(list.rows[1].detail == "Mail · 2 min ago")
    #expect(list.rows.allSatisfy { $0.isDeletable })
    #expect(HistoryRows.list(pinned: [], recent: [], now: now) == nil, "nothing to show, no section")
}

@Test func aRowSaysHowItsLastAnswerEnded() {
    #expect(HistoryRows.Item(conversation(), inFlight: false).status == nil)
    #expect(HistoryRows.Item(conversation(outcome: .stopped), inFlight: false).status == .stopped)
    #expect(HistoryRows.Item(conversation(outcome: .incomplete(.timedOut)), inFlight: false).status == .didNotFinish)
    #expect(HistoryRows.Item(conversation(), inFlight: true).status == .finishing)

    let row = HistoryRows.row(HistoryRows.Item(conversation(), inFlight: true), group: "Recent", now: now)
    #expect(row.status == "Finishing…")
    #expect(!row.isEnabled, "no live re-attach (L6): it opens once done")
    #expect(row.isDeletable, "Forget stops it first")
}

@Test func anUntitledConversationIsNamedByItsAnswer() {
    let item = HistoryRows.Item(conversation(title: " ", answer: "\n  Dear   Sam,\nthanks"), inFlight: false)
    #expect(item.title == "Dear Sam,")
}

@Test func anUnreadableFileIsListedForForgetOnly() {
    let id = UUID()
    let row = HistoryRows.row(.unreadable(id), group: "Pinned", now: now)
    #expect(row.id == id.uuidString)
    #expect(row.title == "A pinned conversation Glint can't read")
    #expect(!row.isEnabled)
    #expect(row.isDeletable)
    #expect(row.detail == nil)
}

@Test func thePickerOffersANewConversationThenThePinned() {
    let first = HistoryRows.Item(conversation(title: "Q3 budget", pinned: true), inFlight: false)
    let second = HistoryRows.Item(conversation(title: "Trip", pinned: true), inFlight: false)
    let fresh = HistoryRows.picker(pinned: [first, second, .unreadable(UUID())], chosen: nil, now: now)
    #expect(fresh.kind == .conversations)
    #expect(fresh.rows.map(\.title) == ["New conversation", "Q3 budget", "Trip"], "nothing unreadable to continue")
    #expect(fresh.rows[0].isChecked)
    #expect(fresh.focusedIndex == 0)

    let chosen = HistoryRows.picker(pinned: [first, second], chosen: second.id, now: now)
    #expect(chosen.rows.map(\.isChecked) == [false, false, true])
    #expect(chosen.focusedIndex == 2)
}

@Test func theConfirmationNamesTheConversation() {
    let item = HistoryRows.Item(conversation(title: "Q3 budget"), inFlight: false)
    #expect(HistoryRows.confirmation(for: item) == "Forget 'Q3 budget'?")
}
