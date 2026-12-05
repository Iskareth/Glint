//  Copy+Skills.swift — the words M9's skills add (lane S, PLAN §3.5): the
//  popover's skills control and list, What's sent's skills row, the budget's
//  refusals, what a rescan says, the order in Settings › Skills, and the
//  memory row on onboarding's Your skills. DESIGN §9.3 and §9.5 carry them.
//
//  M5's voice strings that the skills keep — the editor, the importer, the
//  file's refusals — stay `Copy.Voices`, reworded. §9.1 holds: sentence
//  case, second person, no exclamation marks; a refusal says what is wrong
//  and never quotes a skill's text.

import Foundation
import GlintCore

extension Copy {
    public enum Skills {
        // MARK: The popover's control

        /// The skills control once skills exist and none is on.
        public static let none = "No skills"

        /// What the skills control says: the one skill's name, or `{n}
        /// skills` — the control is at most 120 pt wide (decision 47), and
        /// What's sent names every one, in order. Nil with none on.
        public static func controlTitle(_ names: [String]) -> String? {
            switch names.count {
            case 0: nil
            case 1: names[0]
            default: "\(names.count) skills"
            }
        }

        /// The control's VoiceOver value: every skill on, in order, or `none`.
        public static func controlValue(_ names: [String]) -> String {
            names.isEmpty ? "none" : names.joined(separator: ", ")
        }

        // MARK: The budget (owner, 2026-10-23)

        /// The list's title when switching a skill on was refused: what is
        /// wrong, with its count, and what to do. One line at the list title's
        /// size (`theSkillsSentencesFitTheirLines`).
        public static func switchRefused(_ refusal: SkillBudgetRefusal) -> String {
            switch refusal {
            case let .tooLongTogether(scalars, limit):
                "Together that's \(SelectionSummary.formatted(scalars)) characters, over "
                    + "\(SelectionSummary.formatted(limit)). Turn one off first."
            case let .skillTooLong(_, scalars, limit):
                "That skill is \(SelectionSummary.formatted(scalars)) characters, over "
                    + "\(SelectionSummary.formatted(limit))."
            }
        }

        /// The list's title while the skills on are already over the budget —
        /// one edited in another editor and read on Reload.
        public static func overBudgetNow(_ refusal: SkillBudgetRefusal) -> String {
            switch refusal {
            case let .tooLongTogether(scalars, limit):
                "These are \(SelectionSummary.formatted(scalars)) characters, over "
                    + "\(SelectionSummary.formatted(limit)). Turn one off."
            case let .skillTooLong(name, _, _):
                "'\(name)' is over the limit. Turn it off."
            }
        }

        /// The error row of a turn refused for its skills (`ErrorSituation
        /// .skillsOverBudget`): never sent with one dropped or cut.
        public static func turnRefused(_ refusal: SkillBudgetRefusal) -> String {
            switch refusal {
            case let .tooLongTogether(scalars, limit):
                "Your skills are \(SelectionSummary.formatted(scalars)) characters together. The limit is "
                    + "\(SelectionSummary.formatted(limit))."
            case let .skillTooLong(name, scalars, limit):
                "'\(name)' is \(SelectionSummary.formatted(scalars)) characters. The limit is "
                    + "\(SelectionSummary.formatted(limit))."
            }
        }

        /// The error row's one action: the skills list, in the panel.
        public static let chooseSkills = "Choose skills"

        /// A skill on whose file is still there but no longer loads: its row
        /// in the skills list and in Settings › Skills.
        public static let notLoaded = "Can't be loaded"

        /// The error row of a first turn refused for such a skill
        /// (`ErrorSituation.skillNotLoaded`).
        public static func turnRefusedNotLoaded(_ fileName: String) -> String {
            "A skill that's on can't be loaded: \(fileName). Fix it, or turn it off."
        }

        /// Settings › Skills' budget readout: `12,400 / 30,000`.
        public static func budget(_ length: Int) -> String {
            "\(SelectionSummary.formatted(length)) / \(SelectionSummary.formatted(VoiceLimits.maxEnabledScalars))"
        }

        /// A switch in Settings › Skills that did not happen, said under the
        /// list.
        public static func paneRefused(_ refusal: SkillBudgetRefusal) -> String {
            switch refusal {
            case let .tooLongTogether(scalars, limit):
                "Glint didn't turn it on: the skills on would be \(SelectionSummary.formatted(scalars)) "
                    + "characters together, and the limit is \(SelectionSummary.formatted(limit)). Turn one "
                    + "off first. Glint never shortens a skill."
            case let .skillTooLong(name, scalars, limit):
                "'\(name)' is \(SelectionSummary.formatted(scalars)) characters, and a skill may be "
                    + "\(SelectionSummary.formatted(limit)). Glint never shortens a skill."
            }
        }

        /// A save or an update refused because the skill is on and the skills
        /// on would be over the budget.
        public static func saveRefused(_ refusal: SkillBudgetRefusal) -> String {
            switch refusal {
            case let .tooLongTogether(scalars, limit):
                "This skill is on, and with it the skills on would be \(SelectionSummary.formatted(scalars)) "
                    + "characters together. The limit is \(SelectionSummary.formatted(limit)): shorten it, or "
                    + "turn another off."
            case let .skillTooLong(name, scalars, limit):
                "'\(name)' is \(SelectionSummary.formatted(scalars)) characters. The limit is "
                    + "\(SelectionSummary.formatted(limit)), and Glint never shortens it."
            }
        }

        // MARK: Settings › Skills

        /// The section over the skills on, in the order they are sent.
        public static let onSection = "On · first wins"
        /// The section over the rest.
        public static let offSection = "Off"
        /// The skills-on section with none in it.
        public static let noneOn = "No skills are on. Turn one on below, and Glint sends it with every request."
        /// Under the skills on: what their order means.
        public static let orderHelp = "Glint sends these in this order. Where two disagree, the first one wins."
        /// The switch's label, for VoiceOver: `Use 'Work email'`.
        public static func switchLabel(_ name: String) -> String { "Use '\(name)'" }
        public static func moveUp(_ name: String) -> String { "Move '\(name)' up" }
        public static func moveDown(_ name: String) -> String { "Move '\(name)' down" }
        /// The editor's switch row.
        public static let onLabel = "On"
        public static let onHelp = "Sent with every request, in its place in the order."

        // MARK: What a rescan says (M9)

        public static let imported = "Imported"

        /// A skill imported before that has changed at its source since —
        /// never followed: the user reviews it, then updates.
        public static func changedUpstream(_ root: SkillScanner.Root) -> String {
            "Changed in \(rootName(root)) — review to update"
        }

        /// The folder a root is, as the user knows it.
        public static func rootName(_ root: SkillScanner.Root) -> String {
            switch root {
            case .claudeSkills: "~/.claude/skills"
            case .claudeSynced: "~/.claude/skills/synced"
            case .agentsSkills: "~/.agents/skills"
            }
        }

        /// The preview of a skill changed upstream.
        public static let updateHeading = "This is the skill as it is now at its source. Update replaces Glint's "
            + "copy with it."
        public static let update = "Update"
        /// The preview of a skill already imported, unchanged.
        public static let alreadyImported = "Glint has this skill already, as it is here."
        /// The preview of a skill that has no name of its own.
        public static func addedName(_ name: String) -> String {
            "This skill has no name, so Glint adds its folder's, '\(name)', at the top."
        }

        // MARK: Onboarding's Your skills: memory (the owner's disclosure)

        /// The memory row's title.
        public static let memoryTitle = "Memories"
        /// What memory is, said before anything is saved (owner, 2026-10-23;
        /// PLAN §3.10).
        public static let memoryDisclosure = "Memories are notes Glint saves when you ask, in a folder you "
            + "choose. They stay on this Mac unless that folder syncs. When one is relevant, Glint sends it with "
            + "your request and shows it first."
        /// Where it is set up.
        public static let memorySetUp = "Set up in Settings › Memory"
    }
}
