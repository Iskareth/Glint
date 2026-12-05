//  Copy+Spotlight.swift — M10a's new words, in one place (DESIGN §9.2, §9.3
//  and decisions 300–309; the approved motion study's strings).
//
//  The seam writes every string the three lanes draw, so no lane invents one:
//  the field's placeholders, the two icons, the model & effort list and its
//  first line (what is sent — no tag in the field, the owner's 2026-11-23
//  call), the memory icon, a sent screenshot's line, past conversations and
//  `n earlier left out`, Pin, Settings › Appearance and the text size. Plain
//  sentences, sentence case, no provider's name in a product name (CLAUDE.md;
//  `Claude` and `ChatGPT` are plain text). Counts and names only — never a
//  word of the selection, a note or an answer (THREAT-MODEL T12).

import Foundation
import GlintCore

public extension Copy {
    // MARK: - The memory icon (T33; `SendDisclosure.memoryNotes`)

    /// The small icon at the field's right end, there while a note goes
    /// along, typing or not. A click, ⏎ or ␣ on it opens its list
    /// (`Copy.Memory.listTitle`), which names each note; ⌫ on a row drops
    /// that note whatever the field holds.
    enum MemoryIcon {
        public static let symbolName = "note.text"
        /// Its tooltip: `1 note goes along` · `3 notes go along`.
        public static func help(count: Int) -> String {
            count == 1 ? "1 note goes along" : "\(SelectionSummary.formatted(count)) notes go along"
        }

        public static func label(count: Int) -> String {
            count == 1 ? "Memory, 1 note" : "Memory, \(SelectionSummary.formatted(count)) notes"
        }

        /// Every note it stands for, by title, in the order sent.
        public static func value(_ notes: [MemoryControlState.Note]) -> String {
            notes.isEmpty ? "None" : notes.map(\.title).joined(separator: ", ")
        }

        public static let hint = "Shows the notes. Delete on a note drops it."
        /// A note the turn sends that the memory control does not name —
        /// never expected, and still counted, so the list never says fewer
        /// than go.
        public static let unnamedNote = "A note"
    }

    // MARK: - A sent screenshot, in its exchange's line (T18)

    enum SentScreenshot {
        /// What the small image's tooltip and VoiceOver value say: `1440 ×
        /// 900 of FL Studio — 'beat.flp'`.
        public static func detail(_ image: SendManifest.ImageSummary) -> String {
            "\(image.pixelWidth) × \(image.pixelHeight) of \(image.appName)"
                + (Copy.quotedTitle(image.windowTitle) ?? "")
        }

        public static let label = "Screenshot sent"
        /// ␣ on it enlarges it (the plan's §2).
        public static let hint = "Space enlarges it."
        /// The footer's word for ␣ on the thumbnail Tab reached (M10a lane
        /// P1): larger, or small again.
        public static let enlarge = "Show larger"
        public static let shrink = "Show smaller"
    }

    // MARK: - The field (DESIGN §9.2)

    enum Field {
        /// The bare field's placeholder (the study's): one sentence, whatever
        /// the mode; the model & effort list's first line says what goes.
        public static let askAboutSelection = "Ask about the selection"
        /// With nothing selected.
        public static let askAnything = "Ask anything"
        /// Below an answer, in the conversation.
        public static let reply = "Reply to continue"

        /// The placeholder for the bare field, by what is selected and
        /// whether the field sits in a conversation.
        public static func placeholder(hasSelection: Bool, inConversation: Bool) -> String {
            if inConversation { return reply }
            return hasSelection ? askAboutSelection : askAnything
        }

        /// The capture button's tooltip (the study's).
        public static let addScreenshot = "Add a screenshot"
        /// The scrolled conversation's way back to the latest exchange.
        public static let latest = "Latest ↓"
        public static let latestLabel = "Go to the latest exchange"
    }

    // MARK: - The two icons (model & effort, past conversations)

    enum ModelEffort {
        /// The icon's label and tooltip: `Model · Sonnet, low effort`.
        public static func iconLabel(model: String, effort: Effort) -> String {
            "Model · \(model), \(effortWord(effort).lowercased()) effort"
        }

        public static let title = "Model & effort"

        /// **The list's first line: what a press would send** (principle 5;
        /// no tag in the field, the owner's 2026-11-23 call): `142 words from
        /// Mail — 'Re: Q3 budget'`, ` · truncated` past the 20,000-character
        /// cap, `20,000 characters from …` in a script counted by characters
        /// (decision 48), and `From Mail — 'Re: Q3 budget'` with nothing
        /// selected — the app's name and the window title go with every
        /// first turn (THREAT-MODEL A2).
        public static func firstLine(_ source: SendSummary.Source) -> String {
            let from = source.hasSelection ? sourceCount(source) + " from " : "From "
            return from + source.appName + (Copy.quotedTitle(source.windowTitle) ?? "")
                + (source.truncated ? Copy.separator + "truncated" : "")
        }

        /// VoiceOver: the line, the title said as a window's.
        public static func firstLineLabel(_ source: SendSummary.Source) -> String {
            var label = source.hasSelection ? "Sending " + sourceCount(source) + " from " + source.appName
                : "Nothing selected. Sending the app's name, " + source.appName
            if let title = source.windowTitle, !title.isEmpty { label += ", and the window's title, '\(title)'" }
            if source.truncated {
                label += ", truncated at \(SelectionSummary.formatted(PromptBuilder.selectionCharacterCap)) characters"
            }
            return label
        }

        /// A follow-up's first line: only the reply goes, and any screenshot
        /// with it — never the selection again.
        public static func followUpFirstLine(screenshots: Int) -> String {
            switch screenshots {
            case 0: "Only your reply goes"
            case 1: "Your reply and a screenshot"
            default: "Your reply and \(SelectionSummary.formatted(screenshots)) screenshots"
            }
        }

        /// `142 words` / `1 word` / `20,000 characters`, as the context line
        /// counted (`SelectionSummary.countPhrase`).
        static func sourceCount(_ source: SendSummary.Source) -> String {
            SelectionSummary(wordCount: source.words, characterCount: source.characters, appName: source.appName,
                             windowTitle: nil, wasTruncated: source.truncated).countPhrase
        }

        /// The first line before there is a turn to describe — the manifest
        /// not made yet: nothing goes until ⏎ (`ModelEffortList.firstLine`).
        public static let noTurnYet = "Nothing is sent until you press Return"

        /// The list's last row, and its key.
        public static let whatsSent = "What's sent"
        public static let whatsSentKey = "⌘I"
        public static let modelSection = "Model"
        public static let effortSection = "Effort"
        public static let skillsSection = "Skills"

        /// The three levels offered (`EngineChoice.offeredEfforts`).
        public static func effortWord(_ effort: Effort) -> String {
            switch effort {
            case .low: "Low"
            case .medium: "Medium"
            case .high: "High"
            case .xhigh: "Extra high"
            case .max: "Max"
            }
        }

        /// The row's detail: Low says it is the default; the higher ones say
        /// they use more of the plan (the owner's 2026-11-05 list).
        public static func effortDetail(_ effort: Effort) -> String? {
            effort == .low ? "Default" : usesMore
        }

        public static let usesMore = "Uses more of your plan"
        /// Said under the list: a change is for the next conversation, never
        /// the one on screen.
        public static let appliesNext = "Applies from your next conversation."
        /// Acts always run on Sonnet at low effort (`ActRecipe.conversationModel`).
        public static let actsFixed = "Actions with your connections always run on Sonnet at low effort."
    }

    enum PastConversations {
        public static let iconLabel = "Past conversations"
        public static let title = "Past conversations"
        public static let recentSection = "Recent"
        public static let pinnedSection = "Pinned"
        public static let empty = "No conversations yet"
        public static let unpin = "Unpin"
        /// Unpin's confirmation: it forgets the copy on disk (decision 99).
        public static func unpinConfirmation(_ title: String) -> String {
            "Unpin '\(title)' and forget it? This deletes it at once."
        }
        public static let open = "Open"
        /// The quiet line atop a continued conversation: `2 earlier left
        /// out`, then ` · last turn shortened` (L2's wording); nil when
        /// nothing was left out or shortened.
        public static func earlierLeftOut(_ continues: SendSummary.Continues) -> String? {
            var parts: [String] = []
            if continues.omitted > 0 { parts.append("\(SelectionSummary.formatted(continues.omitted)) earlier left out") }
            if continues.shortened { parts.append(parts.isEmpty ? "Last turn shortened" : "last turn shortened") }
            return parts.isEmpty ? nil : parts.joined(separator: Copy.separator)
        }

        /// `3 turns` on a row.
        public static func turns(_ count: Int) -> String {
            count == 1 ? "1 turn" : "\(SelectionSummary.formatted(count)) turns"
        }
    }

    /// Pin, in the card's corner, and the pinned mark beside it.
    enum Pin {
        public static let pin = "Pin"
        public static let unpin = "Unpin"
        public static let pinnedMark = "Pinned"
        public static let pinLabel = "Pin this conversation"
        public static let pinnedLabel = "Pinned conversation"
        public static let pinHint = "Keeps it on this Mac until you unpin it."
    }

    // MARK: - Settings › Appearance and the text size

    enum Appearance {
        public static let title = "Appearance"
        public static let glassHeading = "Glass"
        /// Says what the setting does, and no more: over a white page, Clear
        /// and Balanced are below 4.5:1 (the owner's call, 2026-11-23).
        public static let glassDetail = "How much of what is behind Glint shows through."
        public static func clearness(_ clearness: GlassClearness) -> String {
            switch clearness {
            case .clear: "Clear"
            case .balanced: "Balanced"
            case .frosted: "Frosted"
            }
        }

        /// Reduce Transparency or Increase Contrast: solid, whatever is
        /// chosen.
        public static let glassSolid = "Solid while Reduce Transparency or Increase Contrast is on."
        public static let textSizeHeading = "Text size"
        public static let textSizeDetail = "Also ⌘− and ⌘+ in the popover, and ⌘0 for the default."
        public static let smaller = "A−"
        public static let larger = "A+"
        public static let smallerLabel = "Smaller text"
        public static let largerLabel = "Larger text"

        /// `125 %`, as the readout and VoiceOver value say it.
        public static func percent(_ scale: TextScale) -> String { "\(scale.percent) %" }

        /// What VoiceOver hears when ⌘−, ⌘+ or ⌘0 changes the size (DESIGN
        /// §10's announcement for it): `Text size 125 %`, and the ends.
        public static func sizeAnnouncement(_ scale: TextScale) -> String {
            if scale.isLargest { return "Text size \(percent(scale)), the largest" }
            if scale.isSmallest { return "Text size \(percent(scale)), the smallest" }
            return "Text size \(percent(scale))"
        }
    }
}
