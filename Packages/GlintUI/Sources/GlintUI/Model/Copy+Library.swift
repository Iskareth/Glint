//  Copy+Library.swift — the Library lane's new words (M6a lane L): Settings ›
//  Voice's screens, Settings › Actions and onboarding's Your skills. DESIGN
//  §9.5 carries them verbatim.
//
//  The voices' own words — the editor, the importer, the refusals, the
//  questions — stay M5's (`Copy.Voices`), and the actions file's
//  (`Copy.Actions`); only what the pane and the step say that the Voices
//  window and `Actions ▸` never did is here. Sentence case (DESIGN §9.1);
//  section labels and readouts are drawn uppercase by the view (D4).

import Foundation

public extension Copy {
    enum Library {
        // MARK: Settings › Skills

        /// The link back from a skill's editor or the importer to the list:
        /// `‹ Your skills`.
        public static let backToVoices = "Your skills"
        /// The link back from a skill's preview to the skills a scan found:
        /// `‹ Skills found`.
        public static let backToSkills = "Skills found"
        /// Where skills made on claude.ai come from (PLAN §4.3), under the
        /// list: the importer lists them, and its `Rescan` picks up new ones.
        public static let syncedFolder = "Skills you made on claude.ai appear in ~/.claude/skills/synced after you "
            + "open Claude Code signed in to that account. Import… lists them from there."
        /// VoiceOver's name for a skill's row, which opens its editor.
        public static func editVoice(_ name: String) -> String { "Edit '\(name)'" }
        /// VoiceOver's name for a skill's row, which opens its preview.
        public static func readSkill(_ name: String) -> String { "Read '\(name)'" }
        /// Beside the counter when the guide is over the cap: the colour is
        /// not the only sign (DESIGN §10).
        public static let overTheLimit = "Over the limit"

        // MARK: Onboarding's Your skills

        /// Under the step's buttons once a skill is on — after an import or a
        /// save there, or one turned on before: `Using 'Work email'`, `Using
        /// 'Work email' and 'Team'`, `Using 3 skills`.
        public static func using(_ names: [String]) -> String? {
            switch names.count {
            case 0: nil
            case 1: "Using '\(names[0])'"
            case 2: "Using '\(names[0])' and '\(names[1])'"
            default: "Using \(names.count) skills"
            }
        }

        // MARK: Settings › Actions

        /// The section label over the file's status.
        public static let actionsFileSection = "actions.json"
        /// Under the status line: when the file is read.
        public static let actionsReadWhen = "Glint reads it when it starts and when you reload. Nothing watches it."
        /// The section label over the full report.
        public static let reportSection = "Report"
        /// The pane's last line (settings research §7.2).
        public static let visualEditorLater = "A visual editor comes in v1.1."
    }
}
