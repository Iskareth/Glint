//  Copy+ActConnectCard.swift — the words of the popover's Connect card (the
//  owner's decision of 2026-11-17, PLAN §3.9; DESIGN decisions 290–293).
//  Pinned by `ActConnectCardTests`.
//
//  The service is always the card's subject — Glint's own name for it, never
//  the typed words — and the line under it says how to carry on with the way
//  in that opens Glint for this user (`KeyboardWayIn`), as the menu bar's
//  cleared-shortcut sentence names it (`Copy.Shortcuts.wayInBack`).

import Foundation
import GlintCore

extension Copy.Act {
    public enum Connect {
        /// The card's sentence: the owner's words.
        public static func sentence(_ subject: ActConnectSubject) -> String {
            switch subject.kind {
            case .notConnected: "\(subject.service) isn't connected to your Claude account yet."
            case .signInAgain: "\(subject.service) needs you to sign in again at claude.ai."
            case let .actingOff(engine): actingOff(engine)
            }
        }

        /// The off card's sentence (acting with ChatGPT, §8).
        public static func actingOff(_ engine: EngineID) -> String {
            "Acting with \(Copy.label(engine)) is off until you turn it on in Settings › Connections."
        }

        /// The off card's buttons (§8).
        public static let askWithoutActing = "Ask without acting"
        public static let useClaudeInstead = "Use Claude instead"

        /// Where one connector covers several products: `Jira comes with the
        /// Atlassian connector.`
        public static func partOf(_ product: String, service: String) -> String {
            "\(product) comes with the \(service) connector."
        }

        /// How to carry on: sign in at claude.ai, then press the way in over
        /// the same text.
        public static func howToCarryOn(_ subject: ActConnectSubject, wayIn: KeyboardWayIn?) -> String {
            let first: String
            switch subject.kind {
            case .notConnected: first = "Connect it at claude.ai"
            case .signInAgain: first = "Sign in there"
            // The off card draws no such line (`ActConnectCard.lines`): its
            // buttons are the ways on.
            case .actingOff: return sentence(subject)
            }
            return "\(first), then come back to this text and \(press(wayIn)) to carry on."
        }

        /// The way in, as a verb phrase: `press ⌃Space`, `double-tap ⌃`, or —
        /// with no keyboard way in — `open Glint`.
        static func press(_ wayIn: KeyboardWayIn?) -> String {
            switch wayIn {
            case let .chord(chord)?: "press \(chord.text)"
            case let .doubleTap(tap)?, let .doubleTapTryingChord(tap, _)?: "double-tap \(tap.symbol)"
            case nil: "open Glint"
            }
        }

        /// The primary button.
        public static func connect(_ subject: ActConnectSubject) -> String {
            switch subject.kind {
            case .notConnected: "Connect \(subject.service)"
            case .signInAgain: "Reconnect \(subject.service)"
            // The off card has no Connect: its primary asks without acting.
            case .actingOff: askWithoutActing
            }
        }

        /// The secondary button.
        public static func askWithout(_ subject: ActConnectSubject) -> String {
            if case .actingOff = subject.kind { return askWithoutActing }
            return "Ask without \(subject.service)"
        }

        /// A button's title.
        public static func button(_ button: ActConnectButton, _ subject: ActConnectSubject) -> String {
            switch button {
            case .connect: connect(subject)
            case .askWithout: askWithout(subject)
            case .useClaude: useClaudeInstead
            }
        }

        /// The buttons' VoiceOver hints: what each does, said apart from it.
        public static func buttonHint(_ button: ActConnectButton) -> String {
            switch button {
            case .connect: "Opens claude.ai's connectors page in your browser and closes Glint."
            case .askWithout: "Sends your words as an ordinary question instead."
            case .useClaude: "Switches to Claude, as the Engine menu does, and puts your words back in the field."
            }
        }

        /// While discovery looks for the service.
        public static func checking(_ service: String) -> String {
            "Checking for \(service)…"
        }

        /// What the footer says before ⏎, in Prompt.
        public static func footerStatement(_ subject: ActConnectSubject) -> String {
            switch subject.kind {
            case .notConnected: "\(subject.service) isn't connected yet"
            case .signInAgain: "\(subject.service) needs signing in again"
            case let .actingOff(engine): "Acting with \(Copy.label(engine)) is off"
            }
        }

        /// ⏎'s word in that footer: it shows the card.
        public static let footerNext = "Next"
        public static let close = "Close"

        /// VoiceOver hears the card as it is drawn: its sentence, then how to
        /// carry on.
        public static func announcement(_ card: ActConnectCard) -> String {
            guard !card.isActingOff else { return sentence(card.subject) }
            return sentence(card.subject) + " " + howToCarryOn(card.subject, wayIn: card.wayIn)
        }
    }
}
