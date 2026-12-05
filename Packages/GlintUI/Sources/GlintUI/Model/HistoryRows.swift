//  HistoryRows.swift — the history section's rows, and the conversation
//  picker's (DESIGN decisions 71, 74; M5 lane C).
//
//  Pinned first, then Recent, each newest first. A row is one inert line:
//  the conversation's title — or, without one, the first line of its last
//  answer — then `{App} · {relative time}`, a status, and `pin.fill` on a
//  pinned one. A row whose answer is still finishing in the background, or
//  whose file cannot be read, opens nothing (L6) and can still be forgotten.

import Foundation
import GlintCore

public enum HistoryRows {
    /// The id of the picker's `New conversation` row.
    public static let newConversationRowID = "new-conversation"
    public static let pinGlyph = "pin.fill"

    /// What a row shows of a conversation.
    public struct Item: Sendable, Equatable {
        public enum Status: Sendable, Equatable {
            case finishing
            case stopped
            case didNotFinish
            case unreadable
        }

        public let id: UUID
        public let title: String
        public let appName: String
        public let updatedAt: Date?
        public let isPinned: Bool
        public let status: Status?

        public init(id: UUID, title: String, appName: String, updatedAt: Date?, isPinned: Bool, status: Status?) {
            self.id = id
            self.title = title
            self.appName = appName
            self.updatedAt = updatedAt
            self.isPinned = isPinned
            self.status = status
        }

        /// A conversation's row: titled, or named by its last answer's first
        /// line; its status from whether it is still running and how its
        /// last turn ended.
        public init(_ conversation: Conversation, inFlight: Bool) {
            let last = conversation.lastTurn
            let title = conversation.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let status: Status? = if inFlight {
                .finishing
            } else {
                switch last?.outcome {
                case .stopped: .stopped
                case .incomplete: .didNotFinish
                case .complete, nil: nil
                }
            }
            self.init(id: conversation.id,
                      title: title.isEmpty ? HistoryRows.firstLine(of: last?.answer ?? "") : title,
                      appName: last?.app ?? "",
                      updatedAt: conversation.updatedAt,
                      isPinned: conversation.isPinned,
                      status: status)
        }

        /// A pinned file that could not be read.
        public static func unreadable(_ id: UUID) -> Item {
            Item(id: id, title: Copy.Conversations.unreadable, appName: "", updatedAt: nil, isPinned: true,
                 status: .unreadable)
        }

        /// Whether ⏎ opens it.
        public var opens: Bool { status != .finishing && status != .unreadable }
    }

    /// The history: Pinned, then Recent; `nil` when there is nothing to show.
    public static func list(pinned: [Item], recent: [Item], now: Date) -> PanelList? {
        let rows = rows(pinned: pinned, recent: recent, now: now)
        return rows.isEmpty ? nil : PanelList(kind: .history, rows: rows)
    }

    public static func rows(pinned: [Item], recent: [Item], now: Date) -> [PanelRow] {
        pinned.map { row($0, group: Copy.History.pinned, now: now) }
            + recent.filter { !$0.isPinned }.map { row($0, group: Copy.History.recent, now: now) }
    }

    /// One row of the history, or of the picker (`group` nil).
    public static func row(_ item: Item, group: String?, now: Date, isChecked: Bool = false) -> PanelRow {
        PanelRow(
            id: item.id.uuidString,
            title: item.title,
            detail: item.updatedAt.map {
                Copy.Conversations.detail(app: item.appName, when: Copy.Conversations.relativeTime($0, now: now))
            },
            status: item.status.map(statusText),
            glyph: item.isPinned ? pinGlyph : nil,
            isChecked: isChecked,
            isEnabled: item.opens,
            isDeletable: true,
            group: group
        )
    }

    /// The picker: `New conversation`, then the pinned conversations to
    /// continue; the chosen one checked.
    public static func picker(pinned: [Item], chosen: UUID?, now: Date) -> PanelList {
        let rows = [PanelRow(id: newConversationRowID, title: Copy.Conversations.newConversation,
                             isChecked: chosen == nil)]
            + pinned.filter { $0.status != .unreadable }
            .map { row($0, group: nil, now: now, isChecked: $0.id == chosen) }
        let focused = rows.firstIndex { $0.isChecked } ?? 0
        return PanelList(kind: .conversations, rows: rows, focusedIndex: focused)
    }

    /// The question asked before a row is forgotten.
    public static func confirmation(for item: Item) -> String {
        Copy.Conversations.forgetQuestion(title: item.title)
    }

    public static func statusText(_ status: Item.Status) -> String {
        switch status {
        case .finishing: Copy.Conversations.finishing
        case .stopped: Copy.Conversations.stopped
        case .didNotFinish: Copy.Conversations.didNotFinish
        case .unreadable: Copy.Conversations.unreadableStatus
        }
    }

    /// The first line with any text, whitespace collapsed.
    static func firstLine(of text: String) -> String {
        let line = text.components(separatedBy: .newlines)
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        return line.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
