//  Selection.swift — what was selected, and how we learned it.
//
//  Produced by GlintAccess, consumed by Coordinator and rendered (indirectly)
//  by GlintUI, so it lives here (ARCHITECTURE §2).
//
//  It holds **no `AXUIElement`**: that handle is not Sendable and never leaves
//  the reader actor. Everything here is a value.

import CoreGraphics
import Foundation

/// Where the popover's anchor rectangle came from. An enum rather than a
/// string because the Inspector prints it and docs/APP-COMPAT.md rows are keyed
/// on it.
public enum BoundsSource: Sendable, Equatable {
    case selectionBounds
    case mouseUpPoint
    case elementFrame
    case windowCentre
}

/// Which link in the strategy chain returned the text (§6).
///
/// `menuCopy` and `commandC` touch the pasteboard and are therefore
/// **explicit-invocation only** — spark click or hotkey, never passive
/// detection (PLAN §4.6 step 3).
public enum ReadStrategy: Sendable, Equatable {
    case axSelectedText
    case textMarkerRange
    case menuCopy
    case commandC
    case none
}

/// One invocation's target.
///
/// There is a `Selection` for **every** invocation, including those with no
/// selected text: Compose mode (caret in an editable field), Ask mode (no
/// selection and no editable focus) and an unreadable read all produce one with
/// `text: ""`, `range: nil`, `bounds: nil` and `strategyUsed: .none`.
///
/// The fields that are not about the selected text — `pid`, `bundleID`,
/// `windowTitle`, `isEditable` — are captured at detect time in every mode, so
/// they are always present. That is what lets the insertion pipeline paste to
/// `pid` in Compose mode without a second representation of "the invocation
/// target".
public struct Selection: Sendable, Equatable {
    /// The selected text, already cleaned of object-replacement characters
    /// where a profile asks for it (Slack substitutes `U+FFFC` for emoji and
    /// mention chips — measured 2026-09-20, APP-COMPAT §8).
    public let text: String
    /// UTF-16, in the source element's own coordinates. `nil` when the strategy
    /// could not report one (menu Copy, ⌘C, flattened Electron text).
    public let range: NSRange?
    /// Already flipped into AppKit screen points (DESIGN §8.1). `nil` when the
    /// app refuses bounds.
    public let bounds: CGRect?
    public let isEditable: Bool
    /// The source process, recorded at selection time. The insertion pipeline
    /// posts to this pid, never to "whatever is frontmost now".
    public let pid: pid_t
    public let bundleID: String
    public let windowTitle: String?
    public let boundsSource: BoundsSource
    public let strategyUsed: ReadStrategy
    /// The reader cut the selection at its 20,000-character cap (PLAN §4.6).
    /// Reported by the reader, the only one that saw the text before the
    /// cut — never guessed from the length of what is left: exactly 20,000
    /// characters read whole is not truncated.
    public let wasTruncated: Bool

    public init(
        text: String,
        range: NSRange?,
        bounds: CGRect?,
        isEditable: Bool,
        pid: pid_t,
        bundleID: String,
        windowTitle: String?,
        boundsSource: BoundsSource,
        strategyUsed: ReadStrategy,
        wasTruncated: Bool = false
    ) {
        self.text = text
        self.range = range
        self.bounds = bounds
        self.isEditable = isEditable
        self.pid = pid
        self.bundleID = bundleID
        self.windowTitle = windowTitle
        self.boundsSource = boundsSource
        self.strategyUsed = strategyUsed
        self.wasTruncated = wasTruncated
    }

    /// True when a read ran and returned usable text. Distinct from "the read
    /// never ran", which `Coordinator` tells apart to choose between the two
    /// notice strings in DESIGN §4.2.
    public var hasText: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// The rectangle the popover anchors to, in AppKit screen points, together with
/// how it was resolved. Carrying the source lets the UI degrade honestly: a
/// `windowCentre` anchor is not a lie about where the text is, it is an
/// admission that we do not know.
public struct AnchorRect: Sendable, Equatable {
    public let rect: CGRect
    public let source: BoundsSource

    public init(rect: CGRect, source: BoundsSource) {
        self.rect = rect
        self.source = source
    }
}

/// Which of the four modes an invocation is in (PLAN §3.3). `Codable` as its
/// raw value — the word `actions.json` and a pinned conversation write.
public enum Mode: String, Sendable, CaseIterable, Codable {
    /// Selection in non-editable content: someone else's email, a web page.
    case read
    /// Selection inside an editable field: the user's own draft.
    case edit
    /// Caret in an editable field, no selection.
    case compose
    /// No selection and no editable focus.
    case ask

    /// What Return does. `Mode` decides it, not the view (DESIGN §4.3).
    public var primaryAction: PrimaryAction {
        switch self {
        case .read: .copy
        case .edit: .replace
        case .compose: .insertAtCaret
        case .ask: .copy
        }
    }
}

public enum PrimaryAction: Sendable, Equatable {
    case replace
    case insertAtCaret
    case copy
}
