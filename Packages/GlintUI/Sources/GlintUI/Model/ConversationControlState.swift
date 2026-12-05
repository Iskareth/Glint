//  ConversationControlState.swift — the one conversation control in the
//  context line (DESIGN decision L15).
//
//  A 380 pt line cannot hold both a picker and a pin toggle, so it holds one
//  control whose meaning follows the session: in Prompt, a picker of the
//  pinned conversations to continue (shown only when there are any); after the
//  first send, a pin toggle. Unpinning is Forget, confirmed in the panel. The
//  conversations lane (C) fills it; GlintUI only draws it and reports its
//  activation (`PopoverCallbacks.openConversationControl`).

import Foundation

public struct ConversationControlState: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// Prompt: choose a pinned conversation to continue, or a new one.
        case picker
        /// After the first send: pin this conversation, or unpin and forget
        /// it.
        case pin(isPinned: Bool)
    }

    /// The control's own text, e.g. `New conversation`, `Pin`,
    /// `Continues 'Q3 budget' · 2 earlier left out` (DESIGN decision L2).
    public var title: String
    public var kind: Kind
    public var accessibilityLabel: String

    public init(title: String, kind: Kind, accessibilityLabel: String) {
        self.title = title
        self.kind = kind
        self.accessibilityLabel = accessibilityLabel
    }
}
