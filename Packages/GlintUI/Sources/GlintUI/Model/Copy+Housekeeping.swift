//  Copy+Housekeeping.swift — Settings › Apps, Privacy, About and Advanced
//  (M6a lane H; DESIGN §9.5).
//
//  Sentence case, second person, no product-speak (DESIGN §9.1). The section
//  labels and the readouts — a bundle id, the version, a permission's status —
//  are drawn uppercase by the view (D4, D39); every string here stays as it
//  is written.
//
//  Privacy's `What Glint sends` restates the popover's What's sent rows
//  (`Copy.Context`, DESIGN §9.3) as standing sentences, one per row, in its
//  order, with the caps taken from `PromptBuilder` [Core] — the numbers the
//  envelope enforces — so the pane cannot promise a different cut.

import Foundation
import GlintCore

public extension Copy {
    enum Housekeeping {
        // MARK: Apps

        /// The pane's one sentence (D12).
        public static let appsSentence = "Glint won't read text there and leaves it out of screenshots."
        /// The user's own section.
        public static let yourApps = "Excluded by you"
        public static let noUserApps = "No apps yet"
        public static let addApp = "Add app…"
        public static let remove = "Remove"
        public static func removeLabel(_ app: String) -> String { "Remove \(app)" }

        /// The add flow, in the pane.
        public static let addTitle = "Add an app"
        public static let chooseApp = "Choose an app…"
        public static let anyApp = "Any app on this Mac"
        public static let anyAppDetail = "From Applications, or anywhere else."
        public static let openNow = "Open now"
        public static let add = "Add"
        public static func addLabel(_ app: String) -> String { "Exclude \(app)" }
        public static let noOtherOpenApps = "Every open app is excluded already."
        public static let cancel = "Cancel"

        /// `Choose an app…`'s open panel.
        public static let choosePanelMessage = "Choose an app for Glint to leave alone."
        public static let choosePanelPrompt = "Exclude"

        /// The built-ins, read-only (D12; `GuardRail` [Access]).
        public static let builtInTitle = "Always excluded"
        public static let builtInNote = "Glint never reads text in these apps, and they can't be removed."
        public static func groupTitle(_ kind: ExcludedAppsGroup.Kind) -> String {
            switch kind {
            case .passwordManagers: "Password managers"
            case .terminals: "Terminals"
            case .system: "System"
            case .glint: "Glint"
            }
        }

        /// `Password managers · 8 apps`, the group's row before it is opened.
        public static func groupCount(_ count: Int) -> String {
            count == 1 ? "1 app" : "\(count) apps"
        }

        public static let showApps = "Show"
        public static let hideApps = "Hide"
        public static func showAppsLabel(_ kind: ExcludedAppsGroup.Kind) -> String {
            "Show \(groupTitle(kind).lowercased())"
        }

        public static func hideAppsLabel(_ kind: ExcludedAppsGroup.Kind) -> String {
            "Hide \(groupTitle(kind).lowercased())"
        }

        /// What an `Add` that changed nothing says (`ExcludedAppsList
        /// .AddResult`); nil for one that did.
        public static func addMessage(_ result: ExcludedAppsList.AddResult) -> String? {
            switch result {
            case .added: nil
            case .alreadyExcluded: "Already excluded."
            case .practiceHelper: "Glint Practice is part of Glint's setup."
            case .noBundleID: "Glint can't tell which app that is, so it can't exclude it."
            case .full:
                "Glint keeps at most \(SelectionSummary.formatted(GlintPreferences.maxExcludedApps)) excluded apps."
            }
        }

        // MARK: Privacy — what Glint sends

        public static let whatsSentTitle = "What Glint sends"
        /// One sentence per What's sent row, in its order (DESIGN §9.3) —
        /// since M9's seam with the memories' row after the skills', so
        /// lane S and lane M each reword their own row in place.
        public static let sentRows: [String] = [
            "The AI and model you chose, through its own command-line tool.",
            "The app's name and the window's title.",
            "The text you selected, up to "
                + "\(SelectionSummary.formatted(PromptBuilder.selectionCharacterCap)) characters — "
                + "nothing else of the document.",
            "The skills you turned on, and the action you picked, when there is one.",
            "Memories you saved with ⌘S, only relevant ones, shown to you first.",
            "A screenshot, only one you drew.",
            "Earlier turns, when you continue a conversation.",
        ]
        /// Since M9 a memory is sent that the user neither selected nor drew:
        /// a note Glint saved. What it never sends of the folder is every
        /// other note (lane M, T12).
        public static let neverSent = "Never sent: other windows, your clipboard, anything you didn't draw, "
            + "notes Glint didn't save."
        /// Points at the popover's own list, which says it for each turn.
        public static let whatsSentPointer = "Before each send, What's sent in the popover lists exactly what goes."

        // MARK: Privacy — on this Mac

        public static let onThisMacTitle = "On this Mac"
        /// Everything Glint keeps on disk (PLAN §4.10, `StoredLocation`).
        public static func locationTitle(_ location: StoredLocation) -> String {
            switch location {
            case .settings: "Settings"
            case .voices: "Skills"
            case .actions: "Actions"
            case .pinned: "Pinned conversations"
            case .memories: "Memories"
            case .systemPrompt: "System prompt"
            case .codex: "Codex"
            case .workingFolders: "Working folders"
            case .updates: "Updates"
            case .networkStorage: "Network storage"
            }
        }

        /// What a place holds, above its path, where its title does not say
        /// it; Codex's in the lead's words (lane H's review, finding 6).
        public static func locationAbout(_ location: StoredLocation) -> String? {
            switch location {
            case .settings: "Your choices and shortcuts, and the updater's own, never your text."
            case .systemPrompt: "The instructions Glint gives the AI, the skills you turned on among them."
            case .codex: "Codex keeps its own files here, including its sign-in. Glint never reads them."
            case .workingFolders: "Empty working folders the AI tools start in, so no project's settings reach them."
            case .updates: "A downloaded update until it installs, and macOS's cache of the updater's requests."
            case .networkStorage: "What macOS keeps for the updater's requests to GitHub. Glint lets it keep no cookies."
            case .memories: "Notes Glint saved when you asked, in the folder you chose — which may sync."
            case .voices, .actions, .pinned: nil
            }
        }

        public static let revealInFinder = "Reveal in Finder"
        public static func revealLabel(_ location: StoredLocation) -> String {
            switch location {
            case .codex: "Reveal Codex's files in Finder"
            default: "Reveal \(locationTitle(location).lowercased()) in Finder"
            }
        }

        /// A location with nothing at it yet: nothing to reveal.
        public static let nothingHereYet = "Nothing here yet"
        public static let recentAnswers = "Recent answers"
        /// `RecallList.defaultCapacity` [Core]: 20 conversations, each until
        /// quit or a day of disuse. Conversations, not answers: one with
        /// follow-ups holds several, and the pane says exactly what is kept.
        public static func recentAnswersDetail(capacity: Int) -> String {
            "Your last \(capacity) conversations stay in memory only, until Glint quits or a day goes by unused."
        }

        public static let recentAnswersForgotten = "Recent answers forgotten. Pinned conversations stay."

        // MARK: Privacy — permissions

        public static let permissionsTitle = "Permissions"
        public static let accessibility = "Accessibility"
        public static let accessibilityDetail = "Lets Glint read the text you select and put the answer back."
        /// The system's own name for the permission (macOS 15).
        public static let screenRecording = "Screen & System Audio Recording"
        public static let screenRecordingDetail = "Only for a screenshot you draw. Glint works fully without it."
        public static let allowed = "Allowed"
        public static let notAllowed = "Not allowed"
        public static func permissionReadout(_ allowed: Bool) -> String {
            allowed ? Self.allowed : notAllowed
        }

        public static let openSystemSettings = "Open System Settings"
        public static let setUpScreenshots = "Set up…"

        // MARK: Privacy — logging (owner, 2026-10-10: no debug trace, O9)

        public static let loggingTitle = "Logging"
        public static let logging = "Glint keeps no log file. Its lines go to the system log under "
            + "com.iskareth.glint and never contain your text."

        // MARK: About

        /// The readout under the badge: `Glint 1.0 (42)`.
        public static func version(_ version: String, build: String) -> String {
            "Glint \(version) (\(build))"
        }

        public static let licence = "Glint is open source under the MIT License."
        public static let sourceCode = "Source code"
        /// The link's title; the URL is `HousekeepingState.repository`.
        public static let repositoryTitle = "github.com/Iskareth/glint"
        /// The row's title; its line, button and switch are `Copy.Updates`' (M7).
        public static let updates = "Updates"
        public static let setup = "Setup"
        public static let setupDetail = "Walk through the setup steps again."
        public static let showSetupAgain = "Show setup again"
        public static let noticesTitle = "Third-party notices"
        /// `KeyboardShortcuts 3.1.0`.
        public static func noticeTitle(_ notice: ThirdPartyNotice) -> String {
            "\(notice.name) \(notice.version)"
        }

        public static let showNotice = "Show notice"
        public static let hideNotice = "Hide notice"

        // MARK: Advanced

        public static let inspectorTitle = "Inspector"
        public static let inspectorDetail = "How Glint read each recent selection: the app, the field, the strategy "
            + "and the time it took, never the text. Its window doesn't take focus from the app you're watching."
        public static let openInspector = "Open Inspector"
        public static let readingTitle = "Reading"
        /// D11's switch.
        public static let prepareApps = "Prepare browsers and Electron apps for reading"
        /// Only what the switch does (M6a review, finding 15). Off, no profile
        /// asks for `AXEnhancedUserInterface` or `AXManualAccessibility`
        /// (`AppOverrides.prepareApps` [Access]), so the passive read may find
        /// nothing there and the spark may not show — "may": that Chromium
        /// needs the preparation is APP-COMPAT Q1, unconfirmed, and Slack read
        /// without it in the measured run. The shortcut's explicit read keeps
        /// its whole chain, menu Copy and ⌘C included, so it still reads them;
        /// an exclusion in Apps is the control that keeps Glint out.
        public static let prepareAppsDetail = "Off: Glint stops preparing Chrome, Edge and Electron apps such as "
            + "Slack, so the spark may not show there; your shortcut can still read them. To keep Glint out of an "
            + "app, exclude it in Apps. Some window managers behave better with it off. Apps already open keep "
            + "Electron's setting until they quit."
    }
}
