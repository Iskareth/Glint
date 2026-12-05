//  Copy+Context.swift — lane A2's strings: What's sent (DESIGN decision 72,
//  L18 of the M5 plan), as DESIGN §9.3 lists them.
//
//  Each is a plain sentence about what goes to the engine — its size, its
//  source, its name — and never the thing itself: a count of the selected
//  words, never a word of them (THREAT-MODEL T12).

import Foundation
import GlintCore

extension Copy {
    /// ` — 'Re: Q3 budget'`, or nil: a window's or a conversation's name, as
    /// every line that names one quotes it.
    static func quotedTitle(_ title: String?) -> String? {
        guard let title, !title.isEmpty else { return nil }
        return " — '\(title)'"
    }

    public enum Context {
        /// What a model id the user never chose reads as: the engine picks.
        public static let defaultModel = "its default model"

        /// `To Claude — sonnet` · `To ChatGPT — its default model`.
        public static func route(engine: EngineID, model: String) -> String {
            let named = model == Request.engineDefaultModel ? defaultModel : model
            return "To \(Copy.label(engine)) — \(named)"
        }

        /// `From Mail — 'Re: Q3 budget'` · `From Mail`.
        public static func source(app: String, title: String?) -> String {
            "From \(app)" + (Copy.quotedTitle(title) ?? "")
        }

        /// `Claude can use: Linear (looks things up without asking; asks before
        /// changing anything)`: an act conversation's connections, and what
        /// **its own rules** let Claude do with them (the build spec §9; DESIGN
        /// decisions 267, 276) — a lookup that opens web addresses named when
        /// one is loaded, asking or not, and a write set to Always allow said
        /// to go without asking. `connections` as the user says them, joined.
        public static func canUse(connections: String, reach: ActConversationReach = .defaults,
                                  engine: EngineID = .claude) -> String
        {
            var clauses = [reach.looksUpUnasked ? "looks things up without asking" : "asks before looking anything up"]
            switch reach.webLookups {
            case .none: break
            case .ask: clauses.append("asks before opening a web address")
            case .unasked: clauses.append("opens web addresses without asking")
            }
            clauses.append(reach.changesUnasked ? "may make up to three changes a message without asking"
                : "asks before changing anything")
            return "\(Copy.label(engine)) can use: \(connections) (" + clauses.joined(separator: "; ") + ")"
        }

        /// `The selected text: 142 words`, counted as the context line counts
        /// it (decision 48) — `1 word`, or characters for a script written
        /// without spaces.
        public static func selectedText(_ count: String) -> String {
            "The selected text: \(count)"
        }

        /// Appended when the selection was cut at its cap: `142 words ·
        /// truncated`, `20,000 characters · truncated`. Not `truncated at
        /// 20,000 characters`: at a word count that ran past the row's one
        /// line (DESIGN §6.5; stage-3 seam 5), and the context line already
        /// names the cap.
        public static let truncated = Copy.separator + "truncated"

        public static let noSelectedText = "No selected text"

        /// `Skill: 'Work email'` · `Skills: 'Work email', 'Team'` · `No
        /// skills`: every skill the turn sends, by name, in the order sent
        /// (M9 lane S). The names come last, so a long list is what the
        /// row's one line cuts (DESIGN §6.5); VoiceOver reads it whole.
        public static func skills(_ names: [String]) -> String {
            guard !names.isEmpty else { return noSkills }
            let quoted = names.map { "'\($0)'" }.joined(separator: ", ")
            return (names.count == 1 ? "Skill: " : "Skills: ") + quoted
        }

        public static let noSkills = "No skills"


        /// `Action: Polish`.
        public static func action(_ title: String) -> String { "Action: \(title)" }

        /// `Writes to: ENG triage (save_issue)` — where an act writes, by the
        /// user's own label and the tool's own name (M8; DESIGN decision
        /// 196). Never a url or an id: Glint holds neither.
        public static func writesTo(label: String, tool: String) -> String {
            "Writes to: \(label) (\(tool))"
        }

        /// `To Claude instead with the chip 'File in Linear'`: a chip bound to
        /// a tool runs its values turn on its binding's engine, whatever the
        /// list's route (M8 review, BINDINGS-3; DESIGN decision 196). Its
        /// title last, so a long one is what the row's one line cuts.
        public static func boundChip(title: String, engine: String) -> String {
            "To \(engine) instead with the chip '\(title)'"
        }

        /// `A screenshot, 1440 × 900, of FL Studio — 'beat.flp'`: the app and
        /// title are the capture's, which need not be the app Glint was
        /// invoked in (DESIGN decision L3).
        public static func screenshot(width: Int, height: Int, app: String, title: String?) -> String {
            "A screenshot, \(width) × \(height), of \(app)" + (Copy.quotedTitle(title) ?? "")
        }

        /// `3 earlier turns, 2 left out · last turn shortened — 'Q3 budget'`:
        /// the counts first — `, {n} left out` when turns were omitted,
        /// ` · last turn shortened` when the newest alone was over the replay
        /// budget (DESIGN decision L2's wording) — and the conversation's
        /// name last, so a long name is what the row's one line cuts, never a
        /// count (DESIGN §6.5; stage-3 seam 5).
        public static func earlier(turns: Int, conversation: String, omitted: Int, shortened: Bool) -> String {
            var line = turns == 1 ? "1 earlier turn" : "\(SelectionSummary.formatted(turns)) earlier turns"
            if omitted > 0 { line += ", \(SelectionSummary.formatted(omitted)) left out" }
            if shortened { line += Copy.separator + "last turn shortened" }
            return line + (Copy.quotedTitle(conversation) ?? "")
        }

        /// A follow-up's one row about what it carries: only what is typed or
        /// drawn below the answer goes, into the conversation the engine
        /// already holds. It names the channel, not the words, so it is true
        /// of a follow-up that sent a screenshot alone and of the list built
        /// before anything is typed (stage-3 review finding 3); the
        /// screenshot has its own row.
        public static let followUp = "Only what you type or draw, into the conversation"

        /// Always the last row. "What you didn't draw" is every window but
        /// the screenshot's rectangle, and all of them when none was drawn;
        /// the longer `other windows, your clipboard, anything you didn't
        /// draw` ran past the row's one line (stage-3 seam 5). Since M9 a
        /// memory is sent that the user neither selected nor drew, so "what
        /// you didn't draw" was no longer true: the sentence names what is
        /// still never sent — other windows, and every note What's sent does
        /// not list (lane M, T12). The longer forms measured past the row.
        public static let neverSent = "Never sent: your clipboard, other windows or notes."
    }
}
