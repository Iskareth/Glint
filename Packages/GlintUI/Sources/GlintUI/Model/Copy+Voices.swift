//  Copy+Voices.swift — every string of the skills' library (M5 lane B's
//  voices; M9 lane S's skills): Settings › Skills — the list, the editor and
//  the importer, which were the Voices window's until M6a (D27) — and
//  onboarding's Your skills. DESIGN §9.5 carries them verbatim. The enum keeps
//  M5's name; what M9 added is `Copy.Skills`, and what the pane and the step
//  say that the window never did is `Copy.Library`'s.
//
//  §9.1 holds here as everywhere: sentence case, second person, no
//  exclamation marks. A refusal says what is wrong in the file, never quotes
//  the file's text.

import Foundation
import GlintCore

extension Copy {
    public enum Voices {
        // MARK: Onboarding

        public static let onboardingIntro = "A skill tells the AI how you write and what you work on. Glint "
            + "sends the skills you turn on with every request, so answers sound like you on either engine."
        public static let onboardingDetail = "Import skills you already have, write one here, or skip this and "
            + "add them later."
        public static let onboardingImport = "Import a skill…"
        public static let onboardingWrite = "Write one…"

        // MARK: Settings › Skills

        public static let new = "New"
        public static let importSkill = "Import…"
        public static let remove = "Remove"
        public static let reload = "Reload"
        public static let save = "Save"
        public static let empty = "No skills yet. Write one, or import one you already have."
        public static let reloadHelp = "Glint reads this folder when it starts and after it saves. "
            + "Reload picks up a change made in another editor."

        public static func removeTitle(_ name: String) -> String { "Move '\(name)' to the Trash?" }
        public static let removeDetail = "Glint stops using it. You can put it back from the Trash."
        public static let removeConfirm = "Move to Trash"
        public static let cancel = "Cancel"

        public static func discardTitle(_ name: String) -> String { "Discard your changes to '\(name)'?" }
        public static let discard = "Discard"
        public static let keepEditing = "Keep editing"

        // MARK: The editor

        public static let nameLabel = "Name"
        public static let descriptionLabel = "Description"
        public static let descriptionHelp = "Shown only here. Never sent."
        public static let guideLabel = "Instructions"
        public static let guideHelp = "Sent with every request while the skill is on: how you write — tone, "
            + "greetings and sign-offs, the words you use and avoid — and what you work on. An emoji can count "
            + "as several characters."
        /// `n / 20,000`, counted the way the file is checked
        /// (`VoiceLimits.guideLength`).
        public static func counter(_ length: Int) -> String {
            "\(SelectionSummary.formatted(length)) / \(SelectionSummary.formatted(VoiceLimits.maxGuideScalars))"
        }

        /// A new skill's name and instructions: PLAN §3.5's headings — the
        /// style, then the context M9 added — each with a line saying what
        /// goes there.
        public static let starterName = "My style"
        public static let starterGuide = """
        ## Tone
        How you sound: warm or reserved, direct or careful, formal or casual.

        ## Greetings and sign-offs
        How you open and close a whole message, and when you leave them out.

        ## Sentence length
        Short and plain, long and flowing, or a mix.

        ## Vocabulary
        Words and phrases you use, and the ones you never would.

        ## Context
        What you work on, who you write to, and the names they go by.

        ## Do and don't
        - Do …
        - Don't …

        ## Examples
        Three to five short passages you wrote yourself.
        """

        // MARK: Problems

        public static let problemsTitle = "Not loaded"

        public static func problemRow(_ problem: VoiceProblem) -> String {
            problem.fileName + " — " + reason(problem.reason)
        }

        public static func reason(_ reason: VoiceProblem.Reason) -> String {
            switch reason {
            case let .rejected(rejection): problem(rejection)
            case let .unreadable(error): unreadable(error)
            case .badFileName: "The file name must be lowercase letters, digits and hyphens, ending in .md."
            }
        }

        public static func folderProblem(_ error: OwnerOnlyFileError) -> String {
            "Glint can't use its skills folder. " + unreadable(error)
        }

        /// `128 KB`: the file cap, as the refusals say it.
        static var fileCap: String { "\(VoiceLimits.maxFileBytes / 1_024) KB" }

        /// Why the parser refused a file — what is wrong, never its text.
        public static func problem(_ rejection: VoiceRejection) -> String {
            switch rejection {
            case .tooLarge: "The file is over \(fileCap)."
            case .notText: "The file isn't UTF-8 text."
            case .noFrontmatter: "The file doesn't start with a line of three hyphens."
            case .frontmatterNotClosed: "The block at the top doesn't close with three hyphens within 64 lines."
            case let .unreadableLine(line): "Line \(line) at the top isn't a 'key: value' line."
            case let .duplicateKey(key): "'\(key)' appears twice at the top."
            case let .flowValue(key): "'\(key)' is written as a list. Write it as plain text."
            case let .unsupportedValue(key): "Glint can't read how '\(key)' is written."
            case let .unterminatedQuote(key): "'\(key)' opens a quote that doesn't close."
            case let .badEscape(key): "'\(key)' has a backslash escape Glint doesn't know."
            case .missingName: "The skill has no name."
            case .nameNotOneLine: "The name must be one line."
            case let .nameTooLong(count):
                "The name is \(SelectionSummary.formatted(count)) characters. The limit is "
                    + "\(VoiceLimits.maxNameCharacters)."
            case let .descriptionTooLong(count):
                "The description is \(SelectionSummary.formatted(count)) characters. The limit is "
                    + "\(SelectionSummary.formatted(VoiceLimits.maxSummaryCharacters))."
            case .emptyGuide: "The skill has no instructions."
            case let .guideTooLong(count):
                "The instructions are \(SelectionSummary.formatted(count)) characters. The limit is "
                    + "\(SelectionSummary.formatted(VoiceLimits.maxGuideScalars)), and Glint never shortens them."
            case let .hiddenCharacters(part, count):
                "The \(partName(part)) \(part == .guide ? "hold" : "holds") "
                    + (count == 1 ? "a hidden character" : "\(count) hidden characters")
                    + " — text you can't see that a model would read."
            }
        }

        static func partName(_ part: VoicePart) -> String {
            switch part {
            case .name: "name"
            case .description: "description"
            case .guide: "instructions"
            case .frontmatter: "block at the top"
            }
        }

        static func unreadable(_ error: OwnerOnlyFileError) -> String {
            switch error {
            case .symlink: "It's a link, and Glint only reads files kept in its own folder."
            case .notARegularFile, .notADirectory: "It isn't a regular file."
            case .tooLarge: "The file is over \(fileCap)."
            case .notOwned: "It belongs to another user."
            case .notFound: "It's gone."
            case .system: "Glint couldn't read it."
            }
        }

        /// A save, import or removal that did not happen.
        public static func storeError(_ error: VoiceStoreError) -> String {
            switch error {
            case let .rejected(rejection): problem(rejection)
            case .file: "Glint couldn't write the skill."
            case .notFound: "That skill is no longer there. Reload to see what is."
            case .trashFailed: "The skill couldn't be moved to the Trash."
            case .noFreeName: "Too many skills share that name. Rename one first."
            }
        }

        // MARK: The importer

        public static let importTitle = "Import a skill"
        public static let importIntro = "Glint looks in ~/.claude/skills, its synced folder and ~/.agents/skills. "
            + "It reads only each skill's SKILL.md and copies the one you import. Nothing in a skill runs."
        public static let syncedHelp = "Skills you made on claude.ai appear in the synced folder after you "
            + "open Claude Code signed in to that account. Then choose Rescan."
        public static let scanning = "Looking for skills…"
        public static let rescan = "Rescan"
        public static let importConfirm = "Import"
        public static let noSkills = "No skills found."
        public static let previewHeading = "All of this is sent with every request while the skill is on. Read it "
            + "before you import."
        public static let choosePreview = "Choose a skill to read it."
        public static let outsidePreview = "This skill is outside the skill folders. Glint reads it only if you ask."
        public static let readOutside = "Read it"

        /// A root not listed into: a link there leads outside the skill
        /// folders.
        public static func skippedRoot(_ displayPath: String) -> String {
            "Skipped \(displayPath): it links outside the skill folders."
        }

        public static let textOnly = "Text only"
        public static func otherFiles(_ count: Int) -> String {
            count == 1 ? "Includes 1 other file" : "Includes \(count) other files"
        }

        public static let asksForTools = "Asks for tools — Glint never gives it any"
        public static let outside = "Outside the skill folders"

        public static func cannotImport(_ reason: String) -> String { "Can't be imported: " + reason }

        public static func unreadableSkill(_ reason: SkillUnreadable) -> String {
            switch reason {
            case .tooLarge: "The file is over \(fileCap)."
            case .notARegularFile: "It isn't a regular file."
            case .notASkillFile: "Its SKILL.md links to another file, which Glint doesn't open."
            case .tooManyLinks: "It's behind too many links."
            case .unreadable: "Glint couldn't read it."
            }
        }
    }
}
