//  TurnTypes.swift — a turn on its way to an engine, and the last one sent
//  (M5, ARCHITECTURE §5).
//
//  `Coordinator+Request` decides what a turn is — its inputs, the engine and
//  model it goes to, the request built from them — and hands a `PreparedTurn`
//  to `Coordinator+Turns`, which runs it. The two meet only here: the request
//  side writes no turn state, and the running side builds no request.

import GlintCore
import GlintEngines

/// A turn ready to run.
struct PreparedTurn: Sendable {
    enum Kind: Sendable {
        /// A first turn: a full request over the selection.
        case first(Request)
        /// A follow-up that continues `Coordinator.conversationEngine`'s
        /// conversation.
        case followUp(FollowUp)
    }

    let engine: any Engine
    let kind: Kind
    /// The quiet row above the answer: what the user typed, a chip's title, or
    /// `Screenshot of {App}` for a screenshot sent alone (DESIGN decision L22).
    let sentPrompt: String
    /// Everything the turn was built from, for the manifest, ⌘R and Try again.
    let inputs: TurnInputs
    let route: TurnRoute
    /// The chip's action, or nil for a typed prompt.
    let actionID: String?
    /// ` · ChatGPT` when the turn goes to an engine other than the selected
    /// one (DESIGN decision L18, `Copy.Actions.engineNote`): the sent-prompt
    /// row's, set by the same `beginStreaming` that shows the row, so no
    /// later Streaming start can clear it.
    let engineNote: String?

    var continuesConversation: Bool {
        if case .followUp = kind { return true }
        return false
    }
}

/// The last turn sent — what ⌘R, Try again, an engine switch and `Send
/// without screenshot` repeat. Replaces M4's `(prompt, isFollowUp)`.
struct LastTurn: Sendable {
    let inputs: TurnInputs
    let sentPrompt: String
    /// Whether it continued the conversation; a follow-up whose conversation
    /// was gone ran as a first turn and is recorded as one.
    let isFollowUp: Bool
    let route: TurnRoute
    let actionID: String?
}
