//  Copy+Conversations.swift — the words of recall, pins and the history
//  (DESIGN §9.3, M5 lane C). `Copy.waitingForLastAnswer` and the history's
//  group labels (`Copy.History`) were put in place by lane S2.

import Foundation
import GlintCore

extension Copy {
    public enum Conversations {
        // MARK: History rows (DESIGN decision 74)

        /// A row whose answer is still finishing in the background (L6).
        public static let finishing = "Finishing…"
        /// A row whose last answer the user stopped.
        public static let stopped = "Stopped"
        /// A row whose last answer was cut off — an error, a timeout, sleep.
        public static let didNotFinish = "Didn't finish"
        /// A pinned file this Glint cannot read: listed so it can be
        /// forgotten, never removed without that.
        public static let unreadable = "A pinned conversation Glint can't read"
        public static let unreadableStatus = "Can't open"

        /// `Mail · 2 min ago`.
        public static func detail(app: String, when: String) -> String {
            app.isEmpty ? when : "\(app) · \(when)"
        }

        /// The question a row asks before it is forgotten (two steps).
        public static func forgetQuestion(title: String) -> String {
            "Forget '\(title)'?"
        }

        /// The question an unreadable pinned file's row asks.
        public static let forgetUnreadableQuestion = "Forget this conversation?"

        /// How long ago, in the history's short form.
        public static func relativeTime(_ date: Date, now: Date) -> String {
            let seconds = max(0, now.timeIntervalSince(date))
            let minutes = Int(seconds / 60)
            let hours = Int(seconds / 3_600)
            let days = Int(seconds / 86_400)
            switch seconds {
            case ..<60: return "just now"
            case ..<3_600: return "\(minutes) min ago"
            case ..<86_400: return "\(hours) h ago"
            case ..<172_800: return "yesterday"
            case ..<(30 * 86_400): return "\(days) days ago"
            case ..<(365 * 86_400):
                let months = days / 30
                return months == 1 ? "1 month ago" : "\(months) months ago"
            default:
                let years = days / 365
                return years == 1 ? "1 year ago" : "\(years) years ago"
            }
        }

        // MARK: The conversation control (DESIGN decisions 64, 71)

        /// The picker before anything is chosen.
        public static let newConversation = "New conversation"
        /// The pin toggle.
        public static let pin = "Pin"
        public static let pinned = "Pinned"

        /// `Continues 'Q3 budget' · 2 earlier left out · last turn
        /// shortened` — the continuation disclosure (L2).
        public static func continues(title: String, omitted: Int, shortened: Bool) -> String {
            var line = "Continues '\(title)'"
            if omitted > 0 { line += " · \(omitted) earlier left out" }
            if shortened { line += " · last turn shortened" }
            return line
        }

        /// The disclosure for a replay plan; with no plan, the title alone.
        public static func continues(title: String, plan: EarlierTurns?) -> String {
            continues(title: title, omitted: plan?.omitted ?? 0, shortened: plan?.shortened != nil)
        }

        // MARK: VoiceOver (DESIGN §10)

        public static let newConversationLabel = "Conversation: new"
        public static func continuesLabel(title: String) -> String { "Conversation: continues '\(title)'" }
        public static let pinLabel = "Pin conversation"
        public static let pinnedLabel = "Pinned conversation"

        // MARK: The menu bar

        /// Forgets every recent answer; pinned conversations stay.
        public static let forgetRecentAnswers = "Forget recent answers"
    }
}
