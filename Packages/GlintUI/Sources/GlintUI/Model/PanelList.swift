//  PanelList.swift — the lists drawn inside the popover panel (M5).
//
//  Four things in M5 are a list of rows the user moves through: the voices,
//  What's sent, the pinned conversations to continue, and the history of
//  recent answers. DESIGN §3 forbids the obvious implementation — "No
//  Glint-owned `NSMenu` is ever opened from the popover panel": one popped from
//  a non-activating panel can deliver `resignKey` and dismiss the popover as it
//  opens. So each is a value the popover draws itself, the same value for all
//  four, and the lanes that own them (B, A2, C) fill it without touching a
//  view or the key table.
//
//  At most one list is open at a time (`SessionModel.openList`), directly
//  below the context line. The history is the exception that is not "open":
//  it is a section of the Prompt state (`SessionModel.history`), reached from
//  the field by ↓.
//
//  A row never carries content the user did not see: it is a title, a detail
//  and a status, each one line of inert text.

import Foundation

/// One row of an in-panel list.
public struct PanelRow: Sendable, Equatable, Identifiable {
    public let id: String
    public var title: String
    /// A second, quieter run on the same line: `Mail · 2 min ago`.
    public var detail: String?
    /// A trailing status: `Finishing…`, `Stopped`, `Didn't finish`.
    public var status: String?
    /// An SF Symbol at the row's trailing edge, e.g. `pin.fill`.
    public var glyph: String?
    /// The current choice — the active voice — drawn with a check mark.
    public var isChecked: Bool
    /// A disabled row is drawn and read, and ⏎ on it does nothing. What's
    /// sent is a list of disabled rows: sentences, nothing to choose.
    public var isEnabled: Bool
    /// ⌫ asks to remove it (`PopoverCallbacks.deleteListRow`).
    public var isDeletable: Bool
    /// Set while the row asks the user to confirm a removal —
    /// `Forget 'Q3 budget'?` — which it shows in place of its title. ⏎
    /// confirms, Esc keeps it.
    public var pendingConfirmation: String?
    /// The history's group, `Pinned` or `Recent`: a label is drawn above the
    /// first row of each group, in row order. `nil` draws none.
    public var group: String?
    /// A quiet key hint at the row's trailing edge (M10a; the glass probe's
    /// list rows): `⌘I`, `⌫ Unpin`. Words for the eye; VoiceOver hears the
    /// row's own label and the list's hint.
    public var hint: String?

    public init(
        id: String,
        title: String,
        detail: String? = nil,
        status: String? = nil,
        glyph: String? = nil,
        isChecked: Bool = false,
        isEnabled: Bool = true,
        isDeletable: Bool = false,
        pendingConfirmation: String? = nil,
        group: String? = nil,
        hint: String? = nil
    ) {
        self.id = id
        self.title = title
        self.detail = detail
        self.status = status
        self.glyph = glyph
        self.isChecked = isChecked
        self.isEnabled = isEnabled
        self.isDeletable = isDeletable
        self.pendingConfirmation = pendingConfirmation
        self.group = group
        self.hint = hint
    }
}

/// One in-panel list.
public struct PanelList: Sendable, Equatable {
    public enum Kind: String, Sendable, Equatable, Hashable, CaseIterable {
        /// The skills, each a switch, opened from the context line's skills
        /// control (M5's voice picker; M9 lane S).
        case skills
        /// What a turn sends, as sentences (THREAT-MODEL T12).
        case whatsSent
        /// The pinned conversations to continue, from the conversation control.
        case conversations
        /// Pinned, then recent answers, below the field in Compose and Ask.
        case history
        /// The memories a first turn would send, opened from the context
        /// line's `Memory · n` control (M9 lane M) — from M10a, the memory
        /// icon at the field's end: checked rows, ⌫ drops one.
        case memories
        /// The model & effort list behind the sliders icon (M10a lane P2):
        /// what will be sent as its first line, then the model, the effort,
        /// the skills and `What's sent ⌘I` (`ModelEffortList`).
        case modelEffort
    }

    public var kind: Kind
    /// A label above the rows, or none.
    public var title: String?
    public var rows: [PanelRow]
    /// The row the keyboard is on. Always a valid index while there are rows.
    public private(set) var focusedIndex: Int

    public init(kind: Kind, title: String? = nil, rows: [PanelRow], focusedIndex: Int = 0) {
        self.kind = kind
        self.title = title
        self.rows = rows
        self.focusedIndex = Self.clamped(focusedIndex, count: rows.count)
    }

    /// At most this many rows are visible; more scroll (DESIGN §6.5).
    public var maxVisibleRows: Int {
        kind == .history ? Tokens.Metric.historyMaxVisibleRows : Tokens.Metric.panelListMaxVisibleRows
    }

    public var focusedRow: PanelRow? {
        rows.indices.contains(focusedIndex) ? rows[focusedIndex] : nil
    }

    /// The row asking for a confirmation, if any. At most one asks at a time.
    public var confirmingRow: PanelRow? {
        rows.first { $0.pendingConfirmation != nil }
    }

    /// Moves the keyboard one row. Clamped at both ends rather than wrapping:
    /// the history's first row hands ↑ back to the field, which a wrap would
    /// swallow. Returns whether it moved.
    @discardableResult
    public mutating func moveFocus(forward: Bool) -> Bool {
        let next = Self.clamped(focusedIndex + (forward ? 1 : -1), count: rows.count)
        guard next != focusedIndex else { return false }
        focusedIndex = next
        return true
    }

    public mutating func focus(index: Int) {
        focusedIndex = Self.clamped(index, count: rows.count)
    }

    /// Puts `text` on the row `id` as the question it asks, and takes any
    /// question off every other row: only one row confirms at a time.
    public mutating func requestConfirmation(rowID id: String, text: String) {
        for index in rows.indices {
            rows[index].pendingConfirmation = rows[index].id == id ? text : nil
        }
    }

    /// Takes the question off every row: the row is kept.
    public mutating func cancelConfirmation() {
        for index in rows.indices { rows[index].pendingConfirmation = nil }
    }

    /// The group labels and the row each sits above, in row order: a label
    /// wherever `group` changes. Rows with no group draw none.
    public var groupLabels: [(label: String, rowIndex: Int)] {
        var labels: [(label: String, rowIndex: Int)] = []
        var previous: String?
        for (index, row) in rows.enumerated() where row.group != previous {
            previous = row.group
            if let group = row.group { labels.append((group, index)) }
        }
        return labels
    }

    private static func clamped(_ index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return min(max(index, 0), count - 1)
    }
}
