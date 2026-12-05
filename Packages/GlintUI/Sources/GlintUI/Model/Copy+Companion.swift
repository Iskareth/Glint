//  Copy+Companion.swift — the companion window's titles and the menu bar's
//  headline (M6a, D5, D21, D43; DESIGN §9.4, §9.5).
//
//  Sentence case throughout (DESIGN §9.1). The Obsidian readouts and section
//  labels are uppercase by `.textCase(.uppercase)` in the view, never here
//  (D4). Provider names are plain text only: `Claude`, `ChatGPT`, `Claude Code
//  CLI`, `Codex CLI` (PLAN §11).
//
//  The headline's sentences are DESIGN §9.4's, verbatim, plus three new ones;
//  its actions are menu items that open a window, so each ends in an ellipsis
//  — unlike §9.4's popover buttons (`Open setup`, `Connect`), which act in
//  place (D43).

import GlintCore

public extension Copy {
    enum Companion {
        // MARK: - Titles

        /// Settings › {pane} (PLAN §3.7's sidebar, then Advanced).
        public static func paneTitle(_ pane: SettingsPane) -> String {
            switch pane {
            case .general: "General"
            case .appearance: "Appearance"
            case .ai: "AI"
            case .skills: "Skills"
            case .memory: "Memory"
            case .actions: "Actions"
            case .connections: "Connections"
            // M10a (the owner's 2026-11-05 list): what the pane is for.
            case .apps: "Apps Glint stays out of"
            case .privacy: "Privacy"
            case .about: "About"
            case .advanced: "Advanced"
            }
        }

        /// The six onboarding steps (PLAN §3.7). Step 4 is "Shortcut & spark",
        /// as in the mockup the owner picked (D5).
        public static func stepTitle(_ step: OnboardingStep) -> String {
            switch step {
            case .welcome: "Welcome"
            case .chooseAI: "Choose your AI"
            case .permissions: "Permissions"
            case .hotkey: "Shortcut & spark"
            case .voice: "Your skills"
            case .tryIt: "Try it"
            }
        }

        // MARK: - The menu bar (D21)

        public static let openGlint = "Open Glint"
        /// `Open Glint` until onboarding is completed.
        public static let finishSettingUp = "Finish setting up…"

        // MARK: - The headline's sentences

        /// DESIGN §9.4, verbatim.
        public static let accessibilitySentence = "Glint needs Accessibility access to read your selection."

        /// DESIGN §9.4: `The Claude Code CLI isn't installed.` / `The Codex CLI
        /// isn't installed.`
        public static func notInstalledSentence(_ engine: EngineID) -> String {
            "The \(engine.displayName) isn't installed."
        }

        /// DESIGN §9.4: `You're not signed in to Claude.` / `…to ChatGPT.`
        public static func notSignedInSentence(_ engine: EngineID) -> String {
            "You're not signed in to \(Copy.label(engine))."
        }

        /// DESIGN §9.4, verbatim — the popover's own `engineMissingSentence`.
        public static let noEngineSentence = Copy.engineMissingSentence

        /// New in M6a (D43): the status check itself failed — a CLI that
        /// errors, a login shell that did not answer.
        public static func engineErrorSentence(_ engine: EngineID) -> String {
            "Glint couldn't check the \(engine.displayName)."
        }

        /// New in M6a (D43): Carbon does not hold the chord, so every press
        /// reaches the front app instead.
        public static let shortcutNotReceivedSentence = "Glint isn't receiving its shortcut."

        /// New in M6a (D41, D43): a stored chord Glint would now refuse was
        /// cleared at launch; `wayIn` is the keyboard way in now — ⌃Space put
        /// back once a press of it has reached Glint, before that the double
        /// tap with ⌃Space to try, or the double tap (decisions 255 and 280).
        public static func shortcutClearedSentence(_ wayIn: KeyboardWayIn) -> String {
            switch wayIn {
            case let .chord(chord): "Glint cleared your keyboard shortcut. Press \(chord.text) to open Glint."
            case let .doubleTap(tap): "Glint cleared your keyboard shortcut. Double-tap \(tap.symbol) to open Glint."
            case let .doubleTapTryingChord(tap, chord):
                "Glint cleared your keyboard shortcut. Double-tap \(tap.symbol) to open Glint, or try \(chord.text)."
            }
        }

        // MARK: - The headline's actions (menu items, DESIGN §9.5)

        public static let allowAccessibility = "Allow Accessibility…"
        public static let showMeHow = "Show me how…"
        public static func signIn(_ engine: EngineID) -> String {
            "Sign in to \(Copy.label(engine))…"
        }

        /// For no engine and for an engine whose check failed.
        public static let openSetup = "Open setup…"
        /// For a shortcut Glint is not receiving.
        public static let fix = "Fix…"
        /// For a shortcut Glint cleared at launch.
        public static let chooseAShortcut = "Choose a shortcut…"

        // MARK: - Launch at login (D17)

        /// Outside `/Applications` — a disk image, a translocated copy,
        /// `~/Applications`, a build folder.
        public static let loginItemMoveToApplications = "Move Glint to Applications to open it at login."
        /// Registered, and waiting for the user in System Settings.
        public static let loginItemNeedsApproval = "Allow Glint in System Settings to open it at login."
        /// `SMAppService` could not find Glint's login item.
        public static let loginItemNotFound = "Glint couldn't find its login item. Open Glint from Applications and try again."
        /// The row's action for `requiresApproval`: opens System Settings ›
        /// General › Login Items.
        public static let openLoginItems = "Open Login Items"
    }
}
