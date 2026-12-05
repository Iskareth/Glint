//  ActStep.swift — an act conversation's steps and phase, as the popover
//  draws them (the owner's block of 2026-11-12; the build spec §6).
//
//  GlintUI cannot see GlintEngines, so the popover has its own words for what
//  the session says: App maps each `ActConversationEvent` onto these, as it
//  maps an `ActEvent` onto `ActCardEvent`. Values only; the rules that move
//  them are `ActConversationModel`'s.

import Foundation

/// One call of a conversation, as a row under Claude's words: "Looked in
/// Linear · list_teams", "Created in Linear · save_issue", "Not sent — you
/// asked for a change", "May have happened — check Linear".
public struct ActStep: Sendable, Equatable, Identifiable {
    /// Why a held call was not sent.
    public enum NotSent: Sendable, Equatable {
        /// The user typed a change; Claude revises.
        case changed
        /// The card's Cancel.
        case declined
        /// The card waited past its timeout.
        case expired
        /// The CLI withdrew its request.
        case withdrawn
        /// Glint refused it at its gate: the sentence, already in Glint's
        /// words.
        case refused(String)
    }

    public enum Outcome: Sendable, Equatable {
        /// A read the rules let run, under way.
        case looking
        /// It ran.
        case lookedUp
        /// A held call, approved on its card, ran: the vendor's reply, inert,
        /// or nothing when it was too long to show.
        case sent(reply: String?, tooLongToShow: Bool)
        /// A held call went **without the card** (Always allow): every word
        /// sent, listed under "Sent without asking".
        case sentUnread(reply: String?, tooLongToShow: Bool, words: [String])
        /// Such a call, allowed and not answered yet: every word sent, listed
        /// from the moment it went (`ActConversationModel.sendingUnread`).
        case sendingUnread(words: [String])
        /// It came back an error, shown inert.
        case vendorError(reply: String?)
        /// A call that went **without the card** came back an error: every
        /// word it sent stays, drawn under the error — an error does not say
        /// nothing was written (the act review's F6).
        case vendorErrorUnread(reply: String?, words: [String])
        case notSent(NotSent)
        /// "May have happened — check <connection>."
        case mayHaveHappened
    }

    /// The call's `tool_use_id`.
    public let id: String
    /// The connection as the user says it: `Linear`.
    public let connection: String
    /// The tool's own name: `list_teams`.
    public let toolPart: String
    /// Every URL and address in a lookup's input, shown on its row.
    public var addresses: [String]
    public var outcome: Outcome
    /// The card it was held on, as it was decided — kept in memory only, for
    /// its fold to list (M10a, card B; `ActFold`). Nil for a lookup and for a
    /// call that went unread, which never had a card.
    public var card: ActCardModel?

    public init(id: String, connection: String, toolPart: String, addresses: [String] = [], outcome: Outcome,
                card: ActCardModel? = nil)
    {
        self.id = id
        self.connection = connection
        self.toolPart = toolPart
        self.addresses = addresses
        self.outcome = outcome
        self.card = card
    }
}

/// Where a conversation is, for the keys and the footer (the spec's §6 table;
/// a card on screen is the queue's, not a phase).
public enum ActConversationPhase: Sendable, Equatable {
    /// Spawned; the connections and the pre-flight are not through yet.
    case connecting
    /// A turn is running: Claude is writing, looking or waiting on a card.
    case working
    /// The turn ended; ⏎ sends a reply.
    case idle
    /// The conversation is over; only Esc is left.
    case ended
}
