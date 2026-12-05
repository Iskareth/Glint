//  Copy+Memory.swift — the words of memory (M9 lane M; DESIGN decisions
//  215–229): the popover's `Memory · n` control and its list, ⌘S's card,
//  What's sent's memory rows, and Settings › Memory.
//
//  None of them quotes a note: a sentence names a count, a title the user
//  sees in their own list, or a reason. The owner's disclosure (PLAN §3.10,
//  2026-10-23) is `Pane.intro`, word for word as M9's plan gives it.

import Foundation
import GlintCore

extension Copy {
    public enum Memory {
        // MARK: The context line (decision 216)

        /// `Memory · 2`: how many memories the first turn sends.
        public static func control(count: Int) -> String {
            "Memory" + Copy.separator + SelectionSummary.formatted(count)
        }

        public static let listTitle = "Memories sent first"

        /// A linked memory's row detail: `linked from 'Q3 budget'`.
        public static func linkedFrom(_ title: String) -> String {
            "linked from '\(title)'"
        }

        // MARK: ⌘S's card (decisions 218–221)

        public static let drafting = "Drafting a memory…"
        public static let cardTitle = "Remember this"
        /// The card's one rule about its text, which is the field's.
        public static let firstLineIsTitle = "First line: the title. Below it: the note."
        /// `Saves to Vault/Glint`.
        public static func destination(_ folder: String) -> String {
            "Saves to \(folder)/\(PosixVaultFileSystem.notesFolderName)"
        }

        /// `People: Ada Lovelace · Topics: Hiring`, or that there are none.
        public static func links(_ links: MemoryLinks) -> String {
            let parts = [("People", links.people), ("Projects", links.projects), ("Topics", links.topics)]
                .filter { !$0.1.isEmpty }
                .map { "\($0.0): \($0.1.joined(separator: ", "))" }
            return parts.isEmpty ? noLinks : parts.joined(separator: Copy.separator)
        }

        public static let noLinks = "No links"

        /// The card surfaces every address in the note before ⏎ writes it
        /// (`MemoryMarkdown.addresses`): `Holds a link: obsidian://…`, and how
        /// many more.
        public static func addresses(_ addresses: [String]) -> String? {
            guard let first = addresses.first else { return nil }
            let more = addresses.count - 1
            return "Holds a link: \(first)" + (more > 0 ? " and \(SelectionSummary.formatted(more)) more" : "")
        }

        /// The field's placeholder while it holds the card.
        public static let cardPlaceholder = "A title, then the note"

        public static let writeItYourself = "Write it yourself"

        /// Why the model's draft is not one Glint can save. No Try again:
        /// another draft would spend usage on a guess (PLAN §3.10).
        public static func refused(_ refusal: MemoryDraft.Refusal) -> String {
            switch refusal {
            case .shape: "The AI's draft wasn't in the form Glint saves."
            case .title: "The AI's title can't be a note's file name."
            case .emptyNote: "The AI's draft had no note in it."
            case .noteTooLong: "The AI's draft was too long to save."
            }
        }

        /// The draft did not arrive: stopped, cut off, refused by the engine.
        public static let draftFailed = "The draft didn't arrive."

        /// ⌘S with memory off: one sentence, and nothing was spent.
        public static let memoryOff = "Memory is off. Turn it on in Settings › Memory."
        /// ⌘S with the folder not ready.
        public static let folderNotReady = "Glint can't reach the memory folder. See Settings › Memory."

        /// What ⏎ on the card found wrong with its text: nothing was written.
        public static func problem(_ problem: MemoryCardText.Problem) -> String {
            switch problem {
            case let .title(name): title(name)
            case .emptyNote: "Write the note below the title."
            case .noteTooLong:
                "The note is longer than \(SelectionSummary.formatted(MemoryDraft.noteMaxCharacters)) characters."
            case .hiddenInNote: "The note holds characters you can't see. Remove them to save it."
            }
        }

        static func title(_ problem: MemoryName.Problem) -> String {
            switch problem {
            case .empty: "The first line is the title, and it's empty."
            case .tooLong: "The title is longer than \(MemoryName.titleMaxCharacters) characters."
            case .tooManyBytes: "The title is too long to be a file name."
            case .noLetter: "The title needs a letter."
            case .newline: "The title is one line."
            case .forbiddenCharacter: "A title can't hold [ ] # ^ | \\ / : * \" < > ? or %."
            case .forbiddenLeading: "A title can't start with . - or !"
            case .hiddenCharacters: "The title holds characters you can't see."
            }
        }

        /// The write failed: the note stays on the card, never retried.
        public static func writeFailed(_ error: VaultFileError) -> String {
            switch error {
            case .readOnly: "The memory folder is read-only. The note wasn't saved."
            case .permissionDenied: "macOS didn't let Glint write to the memory folder. The note wasn't saved."
            case .noSpace: "The disk is full. The note wasn't saved."
            case .nameTaken: "Too many notes have this title today. Change the title."
            case .folderMissing, .notFound: "The memory folder isn't there any more. The note wasn't saved."
            case .symlink, .notAFolder, .notOwned:
                "The memory folder's Glint folder isn't one Glint writes into. The note wasn't saved."
            case .cancelled: "The note wasn't saved."
            case .notDownloaded, .tooLarge, .notARegularFile, .notTheNote, .invalidName, .system:
                "The note couldn't be saved."
            }
        }

        /// VoiceOver, after ⏎ wrote the note (DESIGN §10's list, decision 221).
        public static let savedAnnouncement = "Saved to memory"

        // MARK: What's sent (decision 217)

        /// `2 memories you saved, sent first` — a count, never a title.
        public static func sent(_ count: Int) -> String {
            let noun = count == 1 ? "memory" : "memories"
            return "\(SelectionSummary.formatted(count)) \(noun) you saved, sent first"
        }

        public static let noneRelevant = "No memory relevant to this"
        /// The folder is ready but its last read failed.
        public static let notRead = "No memories: Glint can't read the folder"

        /// Why a first turn carries no memory when memory is on.
        public static func notSent(_ folder: MemoryFolderState) -> String? {
            switch folder {
            case .ready, .notChosen: nil
            case .missing, .lost: "No memories: the folder isn't there"
            case .notConnected: "No memories: the folder's disk isn't connected"
            case .refused: "No memories: the folder can't hold them"
            }
        }

        // MARK: Accessibility (DESIGN §10)

        public static let cardLabel = "Memory to save"
    }
}

// MARK: - Settings › Memory (decisions 223–227)

extension Copy.Memory {
    public enum Pane {
        public static let title = "Memory"
        /// The owner's disclosure (PLAN §3.10; M9's plan, lane S's step 5 says
        /// the same).
        public static let intro = "Memories are notes Glint saves when you ask, in a folder you choose. They stay "
            + "on this Mac unless that folder syncs. When one is relevant, Glint sends it with your request and "
            + "shows it first."
        public static let howToSave = "To save one, press ⌘S on an answer, check the card, then press ⏎."

        public static let useMemories = "Use memories"
        public static let useMemoriesDetail = "Relevant memories go with the first message of a conversation, "
            + "to whichever AI answers it."

        public static let folder = "Folder"
        public static let noFolder = "No folder chosen"
        public static let chooseFolder = "Choose folder…"
        public static let changeFolder = "Change…"
        public static let revealFolder = "Reveal in Finder"
        /// The Open panel's words.
        public static let choosePanelMessage = "Choose the folder for memories — an Obsidian vault, say. Glint "
            + "keeps its notes in a Glint folder inside it."
        public static let choosePanelPrompt = "Choose"
        /// Where the notes go, inside the folder.
        public static let whereNotesGo = "Glint keeps its notes in a Glint folder inside it, one Markdown file "
            + "each, and reads nothing else there."

        /// Always shown: Glint cannot see every kind of sync (T31).
        public static let mayLeave = "If the folder syncs — iCloud, Dropbox, Obsidian Sync, Git — your memories "
            + "go wherever it goes."
        /// Shown in place of it when sync is detected.
        public static let syncs = "This folder syncs with a cloud service: your memories leave this Mac with it."

        public static func folderState(_ state: MemoryFolderState) -> String? {
            switch state {
            case .notChosen, .ready: nil
            case .missing: "The folder isn't there any more. Choose it again, or another."
            case .notConnected: "The disk the folder is on isn't connected."
            case .lost: "Glint can't find the folder any more. Choose it again."
            case let .refused(_, reason): refused(reason)
            }
        }

        public static func refused(_ reason: MemoryFolderRefusal) -> String {
            switch reason {
            case .insideGlint: "That's Glint's own folder. Choose one of yours."
            case .insideToolConfiguration: "That folder belongs to the AI tools' own settings. Choose another."
            case .symlink: "That's a link to a folder. Choose the folder itself."
            case .notAFolder: "That isn't a folder."
            case .notOwned: "That folder belongs to another user on this Mac."
            case .cannotCreateExclusively: "That disk can't save a file without risking another. Choose a folder on another disk."
            }
        }

        public static let savedTitle = "Saved on this Mac"
        public static let noneSaved = "None yet."
        public static let notSavedTitle = "Not saved on this Mac"
        public static let notSavedAbout = "Notes in the Glint folder that this Mac didn't save — from another Mac, "
            + "or someone sharing the folder. Glint uses one only after you choose Use."
        public static let use = "Use"
        public static func useLabel(_ title: String) -> String { "Use '\(title)'" }
        public static func forgetLabel(_ title: String) -> String { "Forget '\(title)'" }
        public static let cameBackTitle = "Forgotten, and back"
        public static let notDownloadedTitle = "Not downloaded"
        public static let refusedTitle = "Not used"

        public static func refusedReason(_ reason: RefusedMemory.Reason) -> String {
            switch reason {
            case .hiddenCharacters: "Holds characters you can't see"
            case .tooLarge: "Too large"
            case .notText: "Not text"
            case .duplicate: "A copy of another note"
            case .unreadable: "Can't be read"
            }
        }

        public static let overLimit = "Some notes weren't read: Glint reads at most 5,000 notes and 16 MB."
        public static let notRead = "Glint couldn't read the Glint folder — macOS or the folder's permissions said "
            + "no. Nothing from it is sent."
        public static let folderNotDownloaded = "The Glint folder is in iCloud and not downloaded, so nothing "
            + "in it was read."

        public static let forget = "Forget"
        public static func forgetQuestion(_ title: String) -> String {
            "Forget '\(title)'? The file is deleted at once — not moved to the Trash."
        }

        public static let keep = "Keep"
        /// What Forget can't reach (PLAN §3.10, T31), said where Forget is.
        public static let forgetReach = "Forget deletes the file here. It can't reach copies elsewhere: iCloud's "
            + "Recently Deleted, Obsidian's file recovery, a sync service's history or a Git repository."

        public static func forgetOutcome(_ outcome: MemoryForgetOutcome) -> String? {
            switch outcome {
            case .removed: nil
            case .notDownloaded:
                "It isn't downloaded, so Glint couldn't delete the file — but Glint won't use it again."
            case .notTheNote:
                "Another note is under that name now. Nothing was deleted, and Glint won't use the forgotten one."
            case .failed:
                "Glint couldn't delete the file. Glint won't use it again; delete it in Finder if you want it gone."
            }
        }

        public static let reload = "Read again"
    }
}
