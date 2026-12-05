//  Copy+Cards.swift — lane C's words for M10a: card B, its fold and the
//  working line (DESIGN §9.2 and decisions 330–338). Every string is here,
//  so DESIGN §11 step 8 stays a diff.

import Foundation
import GlintCore

public extension Copy {
    enum Cards {
        /// Card B's eyebrow, over the question: what the card is waiting for.
        public static let needsYourOK = "Needs your OK"

        /// A fixed fact as a locked chip reads it, and as an open fold lists
        /// it: `team: ENG`. The key is the call's own, as the card names it.
        public static func fact(_ name: String, _ value: String) -> String {
            "\(name): \(value)"
        }

        /// What VoiceOver hears on a locked chip: its key, its value, and that
        /// it changes only by asking.
        public static func lockedFactLabel(_ name: String, _ value: String) -> String {
            "\(name), \(value), fixed"
        }

        /// The chip's tooltip and VoiceOver hint: how a fixed fact changes.
        public static let lockedFactHint = "To change it, type the change for Claude, such as “use the Platform team”."
        /// `lockedFactHint`, by engine.
        public static func lockedFactHint(_ engine: EngineID) -> String {
            "To change it, type the change for \(Copy.label(engine)), such as “use the Platform team”."
        }

        /// Approve's hint while the card has not been on screen long enough
        /// to read: a press then does nothing (DESIGN decision 333).
        public static let approveHint = "Runs this call as shown. ⌘⏎ does the same."

        /// Always allow's hint: what pressing it does, said whole.
        public static let alwaysAllowHint =
            "Runs this call, and from then on runs this tool without asking. Change it in Settings › Connections."

        /// Cancel's hint: the call is declined and the conversation goes on.
        public static let cancelHint = "Doesn't run this call. Claude carries on without it."
        /// `cancelHint`, by engine.
        public static func cancelHint(_ engine: EngineID) -> String {
            "Doesn't run this call. \(Copy.label(engine)) carries on without it."
        }

        /// A fold's state, for VoiceOver.
        public static let foldOpen = "Open"
        public static let foldClosed = "Closed"

        /// A fold's hint, for VoiceOver.
        public static let foldHint = "Shows what the request held."

        /// What ⏎ does on a fold Tab reached, in the footer (M10a lane P1).
        public static let foldToggle = "Open or close"

        /// The working line's words while a card waits on the user.
        public static let waitingForYou = "Waiting for your OK"
    }
}
