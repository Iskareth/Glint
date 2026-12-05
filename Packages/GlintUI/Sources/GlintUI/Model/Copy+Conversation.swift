//  Copy+Conversation.swift — lane P2's words (M10a): the lists' hints and
//  the conversation view (DESIGN decisions 320–329, §9.3).
//
//  The seam wrote the lists' titles, sections and the model & effort list's
//  first line (`Copy+Spotlight.swift`, `SendDisclosure`); these are the few
//  sentences the lists and the conversation add. Counts
//  and names only — never a word of the selection, a note or an answer
//  (THREAT-MODEL T12) — and sentence case, no provider's name in a product
//  name (CLAUDE.md).

import Foundation
import GlintCore

public extension Copy {
    // MARK: - The lists' rows

    enum Lists {
        /// A row ⌫ drops or forgets, said by its hint.
        public static let deleteKey = "⌫"
        /// A pinned conversation's hint: ⌫ unpins it, asking first.
        public static let unpinHint = "⌫ " + PastConversations.unpin
        /// A recent conversation's hint: ⌫ forgets it, asking first — the
        /// key alone, as the history's rows had it; VoiceOver says the rest.
        public static let forgetHint = "⌫"
        /// The memory list's first line (the probe's): what the icon stands for.
        public static func memoryHeader(count: Int) -> String {
            count == 1 ? "A memory note goes along" : "\(SelectionSummary.formatted(count)) memory notes go along"
        }

        /// What a memory row says to VoiceOver as its hint.
        public static let memoryRowHint = "Delete drops this note from what is sent."
        /// What a past conversation's row says to VoiceOver as its hint.
        public static func conversationRowHint(isPinned: Bool) -> String {
            isPinned ? "Return opens the whole conversation. Delete unpins it."
                : "Return opens the whole conversation. Delete forgets it."
        }

        /// An effort row's label in the list (`Low`, `Medium`, `High`).
        public static func effortTitle(_ effort: Effort) -> String { ModelEffort.effortWord(effort) }
    }

    // MARK: - The conversation (DESIGN decisions 323–326)

    enum Conversation {
        /// The quiet word before each sent text.
        public static let you = "YOU"
        public static let youLabel = "You asked"
        /// The enlarged screenshot's hint; the thumbnail's words are
        /// `Copy.SentScreenshot`'s.
        public static let screenshotClose = "Space or a click shows it small again."
        /// An earlier exchange's answer, read-only.
        public static let earlierAnswerLabel = "Earlier answer"
        /// What an earlier exchange that did not finish says beside its answer.
        public static let didNotFinish = "Didn't finish"
    }
}
