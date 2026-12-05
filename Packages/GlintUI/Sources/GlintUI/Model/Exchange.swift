//  Exchange.swift — the conversation as a list of exchanges (M10a's seam).
//
//  Until M10a the popover held one sent prompt and one answer: a follow-up
//  replaced both. From M10a the card scrolls through the whole conversation —
//  the latest exchange at the top of the view, older ones above it, faded
//  until scrolled to — so the session keeps every exchange of this popover,
//  in order. Lane P draws the scroll view; this is what it draws from.
//
//  **The keys act on the latest exchange, and only on it** (the plan's §1
//  step 5): ⏎ applies its answer, ⌘C copies it, ⌘R asks it again — never an
//  older one scrolled into view (`ExchangeRules.actsOn`). The latest
//  exchange's answer is the live `ResultTextStore`, as it always was, so every
//  behaviour that reads `result` is unchanged; an earlier exchange keeps the
//  text it finished with, read-only.
//
//  Memory only, like the result store: an exchange is never written anywhere
//  (PLAN §4.10). A pinned conversation's turns are `ConversationTurn` [Core]'s.

import Foundation
import GlintCore

/// One question and its answer.
public struct Exchange: Sendable, Equatable, Identifiable {
    public enum Outcome: Sendable, Equatable {
        /// The answer is still arriving.
        case streaming
        /// It finished.
        case complete
        /// It ended in an error row, with or without text.
        case failed
    }

    /// Counts up through a popover session, from 1.
    public let id: Int
    /// What was asked, as sent (the sent-prompt row's words).
    public let prompt: String
    /// ` · ChatGPT` when it ran on another engine than the selected one.
    public let engineNote: String?
    /// The answer as it finished. Empty for the latest exchange, whose text is
    /// the live `ResultTextStore` until the next one begins.
    public var answer: String
    public var outcome: Outcome
    /// A recalled answer, opened from the history: nothing to repeat.
    public let isRecalled: Bool
    /// The screenshots this turn sent, drawn small in the exchange's own line
    /// (M10a; T18) — what went (`SendSummary.screenshots` [Core] of the
    /// turn's manifest), never one still pending.
    public let screenshots: [SendManifest.ImageSummary]
    /// A continued conversation's earlier turns as this turn replayed them —
    /// the first exchange's is `n earlier left out` atop the conversation
    /// (`SessionModel.earlierLeftOutLine`). Nil when none were replayed.
    public let earlier: SendSummary.Continues?

    public init(id: Int, prompt: String, engineNote: String? = nil, answer: String = "",
                outcome: Outcome = .streaming, isRecalled: Bool = false,
                screenshots: [SendManifest.ImageSummary] = [], earlier: SendSummary.Continues? = nil)
    {
        self.id = id
        self.prompt = prompt
        self.engineNote = engineNote
        self.answer = answer
        self.outcome = outcome
        self.isRecalled = isRecalled
        self.screenshots = screenshots
        self.earlier = earlier
    }
}

/// Which exchange a key acts on.
public enum ExchangeRules {
    /// The exchange ⏎, ⌘⏎, ⌘C, ⌘R and ⌘S act on: **the latest**, whatever is
    /// scrolled into view. `nil` for an action that acts on no exchange, or
    /// with none yet.
    public static func actsOn(_ action: PopoverKeyAction, in exchanges: [Exchange]) -> Exchange.ID? {
        switch action {
        case .primaryAction, .insert, .copy, .regenerate, .remember, .done:
            exchanges.last?.id
        default:
            nil
        }
    }
}

/// What ⌘−, ⌘+ and ⌘0 ask of the text size (`SessionModel.changeTextScale`).
public enum TextScaleChange: Sendable, Equatable {
    case larger, smaller, standard
}
