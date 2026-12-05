//  PastConversationsList.swift — the list behind the past-conversations icon
//  (M10a lane P2; the plan's §2 row for the conversation picker; DESIGN
//  decision 322; THREAT-MODEL T17).
//
//  One list for what the history section and the conversation picker did:
//  **Pinned**, then **Recent** (memory only, PLAN §3.10), each newest first,
//  a row per conversation as `HistoryRows` draws it — its title, `{App} ·
//  {when}`, a status, `pin.fill` on a pinned one. ⏎ on a row opens the
//  **whole conversation**, every exchange, not only its last answer
//  (`ConversationBook.openWhole` [App], `SessionModel.beginRecalledConversation`);
//  ⌫ asks first and then unpins — which forgets the copy on disk at once
//  (decision 99) — or forgets a recent one. A row still finishing, or a
//  pinned file Glint cannot read, opens nothing and can still be forgotten.
//
//  **Nothing is pinned from here.** The list opens, unpins and forgets; Pin
//  is the conversation's own corner button, a press of its own (T17,
//  `PinCorner`), so `noRowOfThePastConversationsListPins` holds.

import Foundation
import GlintCore

public enum PastConversationsList {
    /// The list, or a one-row list saying there is nothing yet. The keyboard
    /// starts on the first row that opens.
    public static func list(pinned: [HistoryRows.Item], recent: [HistoryRows.Item], now: Date,
                            focusedRowID: String? = nil) -> PanelList
    {
        let rows = rows(pinned: pinned, recent: recent, now: now)
        guard !rows.isEmpty else {
            return PanelList(kind: .conversations, title: Copy.PastConversations.title,
                             rows: [PanelRow(id: emptyRowID, title: Copy.PastConversations.empty, isEnabled: false)])
        }
        let focused = focusedRowID.flatMap { id in rows.firstIndex { $0.id == id } }
            ?? rows.firstIndex(where: \.isEnabled) ?? 0
        return PanelList(kind: .conversations, title: Copy.PastConversations.title, rows: rows, focusedIndex: focused)
    }

    /// Pinned, then recent — a recent one that is also pinned is listed once,
    /// as pinned — each with what ⌫ does as its hint.
    public static func rows(pinned: [HistoryRows.Item], recent: [HistoryRows.Item], now: Date) -> [PanelRow] {
        pinned.map { row($0, group: Copy.PastConversations.pinnedSection, now: now) }
            + recent.filter { !$0.isPinned }.map { row($0, group: Copy.PastConversations.recentSection, now: now) }
    }

    static func row(_ item: HistoryRows.Item, group: String, now: Date) -> PanelRow {
        var row = HistoryRows.row(item, group: group, now: now)
        row.hint = item.isPinned ? Copy.Lists.unpinHint : Copy.Lists.forgetHint
        return row
    }

    /// Whether `list` is this list — not the Prompt picker, not the unpin
    /// question, which share its kind.
    public static func isPastConversations(_ list: PanelList?) -> Bool {
        guard let list else { return false }
        return list.kind == .conversations && list.title == Copy.PastConversations.title
    }

    // MARK: - The whole conversation

    /// The turns a conversation opens with, oldest first: what each asked —
    /// or `Screenshot of {App}` for a screenshot sent alone (decision 75) —
    /// its answer, and whether it finished or was stopped.
    public static func recalledTurns(_ conversation: Conversation) -> [RecalledTurn] {
        conversation.turns.map { turn in
            RecalledTurn(prompt: sentPrompt(of: turn), answer: turn.answer,
                         finished: ConversationRules.mayApplyRecalled(turn.outcome))
        }
    }

    /// What a recalled turn's `YOU` line says: what was asked, or the
    /// screenshot it was asked about.
    public static func sentPrompt(of turn: ConversationTurn) -> String {
        if turn.asked.isEmpty, let screenshot = turn.screenshots.first {
            return Copy.imageOnlySentPrompt(app: screenshot.appName)
        }
        return turn.asked
    }

    /// The id of the row that says there is nothing yet.
    public static let emptyRowID = "past-conversations-empty"

    /// The question ⌫ asks on `row`: unpinning forgets the file on disk, so
    /// it says so; a recent one is forgotten from memory; an unreadable file
    /// is named as one.
    public static func question(for row: PanelRow, isPinned: Bool, isUnreadable: Bool) -> String {
        if isUnreadable { return Copy.Conversations.forgetUnreadableQuestion }
        return isPinned ? Copy.PastConversations.unpinConfirmation(row.title)
            : Copy.Conversations.forgetQuestion(title: row.title)
    }

    /// What a row of this list may lead to. None of them pins: pinning is
    /// the corner's Pin, pressed (T17).
    public enum Effect: Sendable, Equatable {
        /// ⏎: the whole conversation, opened.
        case open(UUID)
        /// ⌫: the question, asked on the row.
        case ask(UUID)
        /// ⏎ on the question: unpinned and forgotten, or forgotten.
        case forget(UUID)
        case nothing
    }

    /// What ⏎ (`confirming` false) or ⏎ on a question (`true`) does on the
    /// row `rowID`, which `opens` says may open.
    public static func effectOfReturn(rowID: String, opens: Bool, confirming: Bool) -> Effect {
        guard let id = UUID(uuidString: rowID) else { return .nothing }
        if confirming { return .forget(id) }
        return opens ? .open(id) : .nothing
    }

    /// What ⌫ does on the row `rowID`.
    public static func effectOfDelete(rowID: String, isDeletable: Bool) -> Effect {
        guard isDeletable, let id = UUID(uuidString: rowID) else { return .nothing }
        return .ask(id)
    }
}
