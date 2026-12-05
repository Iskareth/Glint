//  ActFold.swift — a decided card as one flat line (M10a lane C; the plan's
//  §1 step 6; the motion study's card B; DESIGN decision 331).
//
//  Once approved or cancelled, card B folds into one line in the
//  conversation: the connection's badge and what ran — or that it was not
//  sent, or that it may have happened — and it opens to show what the card
//  held. **Only a decided card folds**: one that is Ready is drawn whole,
//  every fixed fact and every field with it, because that is the preview of
//  exactly what will run (THREAT-MODEL T24). Approved, it folds at once into
//  `Sending to Linear…`; at its call's end it becomes a step and its fold
//  says how it ended. "May have happened" is the fold's own line, never
//  folded away.

import Foundation

/// One folded card, as drawn and counted (`PopoverLayout.actFoldHeight`).
public struct ActFold: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// Approved; the vendor has not answered yet.
        case sending
        /// It ran.
        case done
        /// Nothing was sent: cancelled, changed, past its time, withdrawn or
        /// refused.
        case notSent
        /// It came back an error, or it may have happened.
        case alert
    }

    /// The call's `tool_use_id` — what opens and closes it.
    public let id: String
    /// The connection's badge: `L` for Linear.
    public let badge: String
    /// The one line: `Saved in Linear · save_issue`, `Not sent — you cancelled.`
    public let text: String
    public let kind: Kind
    public let isOpen: Bool
    /// Open, what the card held, read-only and whole: its question, where it
    /// went, every fixed fact and every field (`ActFold.details`).
    public let details: [String]

    public init(id: String, badge: String, text: String, kind: Kind, isOpen: Bool, details: [String]) {
        self.id = id
        self.badge = badge
        self.text = text
        self.kind = kind
        self.isOpen = isOpen
        self.details = details
    }

    /// What `card` held, as its fold lists it open: the question, the
    /// where-line, then the fixed facts and the fields in the order the card
    /// drew them, each `name: value`, whole.
    public static func details(of card: ActCardModel) -> [String] {
        var details = [card.title, card.whereLine].filter { !$0.isEmpty }
        for line in card.readOnlyLines {
            switch line {
            case let .fixed(name, value), let .frozen(name, value): details.append(Copy.Cards.fact(name, value))
            default: break
            }
        }
        return details
    }

    /// The kind a step's outcome folds to.
    public static func kind(_ outcome: ActStep.Outcome) -> Kind {
        switch outcome {
        case .looking, .sendingUnread: .sending
        case .lookedUp, .sent, .sentUnread: .done
        case .notSent: .notSent
        case .vendorError, .vendorErrorUnread, .mayHaveHappened: .alert
        }
    }
}

/// The connection's badge on card B and its fold: the first letter of the
/// name the user says, upper-cased — `Linear` → `L`. Monochrome, so the
/// letter is the badge.
public enum ActBadge {
    public static func letters(for connection: String) -> String {
        guard let first = connection.trimmingCharacters(in: .whitespacesAndNewlines).first else { return "•" }
        return String(first).uppercased()
    }
}

extension ActCardModel {
    /// Card B folds (`ActFold`): a conversation's card, once decided — no
    /// longer editable, and not one a change replaced, which is drawn dimmed
    /// until the next comes. A Ready card is never folded: it is the preview.
    public var isFolded: Bool {
        style == .typed && !isSuperseded && !status.isEditable
    }

    /// The card's lines as read-only: every editor as a fixed line, so a fold
    /// opened lists the values as they were sent.
    var readOnlyLines: [ActCardLine] {
        var card = self
        card.isSuperseded = true
        card.foldOpen = false
        return card.scrolledLines
    }

    /// The fold of this card while it is being sent: `Sending to Linear…`.
    var sendingFold: ActFold {
        ActFold(id: toolUseID, badge: ActBadge.letters(for: vendor),
                text: typedStatusLine ?? statusSentence, kind: Self.foldKind(status), isOpen: foldOpen,
                details: ActFold.details(of: self))
    }

    static func foldKind(_ status: Status) -> ActFold.Kind {
        switch status {
        case .waiting, .ready, .sending, .withdrawing, .expired: .sending
        case .sent: .done
        case .refused: .notSent
        case .vendorError, .mayHaveHappened: .alert
        }
    }
}
