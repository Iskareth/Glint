//  Copy+Onboarding.swift — the words of Welcome, Permissions, Try it and Done
//  (M6a lane O; DESIGN §9.5).
//
//  Sentence case, second person, no exclamation marks, no product-speak
//  (DESIGN §9.1). Provider names are plain text — `Claude`, `ChatGPT`,
//  `Claude Code CLI`, `Codex CLI` — never a mark (PLAN §11). The readouts are
//  drawn uppercase by the view (D4), never written so here.
//
//  The practice email's own text is not here: it is a constant in the helper
//  (`Practice/main.swift`) and nowhere else, and Glint never holds it.

import GlintCore

/// One of Welcome's three moves: an SF Symbol, its title and a few words.
public struct WelcomePoint: Sendable, Equatable {
    public let symbol: String
    public let title: String
    public let detail: String

    public init(symbol: String, title: String, detail: String) {
        self.symbol = symbol
        self.title = title
        self.detail = detail
    }
}

public extension Copy {
    enum Onboarding {
        // MARK: - Welcome

        public static let welcomeTitle = "Welcome to Glint"
        /// What it is and why it is different, in one line. Plain words only:
        /// no provider's name on this screen (PLAN §11). It never says every
        /// app: Glint always refuses terminals and password managers
        /// (`SecureInput`).
        public static let welcomeLine = "The AI you already pay for, where you work."
        /// How it works, in three moves, read in order. ⏎ replaces a selection
        /// you can edit and copies the answer from one you can't, an email you
        /// received (PLAN §3.3), so its line names both.
        public static let welcomePoints = [
            WelcomePoint(symbol: "text.cursor", title: "Select", detail: "Text in your apps"),
            WelcomePoint(symbol: "text.bubble", title: "Ask", detail: "Rewrite, reply, summarize"),
            WelcomePoint(symbol: "return", title: "Press ⏎", detail: "Replace or copy it"),
        ]
        /// VoiceOver's name for the three points.
        public static let welcomePointsLabel = "How Glint works"
        /// THREAT-MODEL Z2→Z4, disclosed in onboarding. It never says nothing
        /// leaves the Mac. "Saves nothing to disk": the recent answers stay in
        /// memory until quit or a day of disuse (`RecallList`), so "keeps
        /// nothing" was not exact; "pin or save it" are the two things that do
        /// write, in the words the app uses for them (PLAN §3.10). "On your own
        /// plan" is the line above: `welcomeLine`.
        public static let privacy = "What you send goes to the AI you choose. "
            + "Glint saves nothing to disk unless you pin or save it."
        /// Every word on the screen, for its budget (decision 244).
        public static var welcomeWords: [String] {
            ([welcomeTitle, welcomeLine, privacy] + welcomePoints.flatMap { [$0.title, $0.detail] })
                .flatMap { $0.split(whereSeparator: \.isWhitespace).map(String.init) }
        }

        /// Run from a disk image or a translocated copy.
        public static let moveToApplications = "Move Glint to Applications, then open it from there."

        // MARK: - Permissions

        public static let permissionsIntro = "Glint needs Accessibility access to read the text you select and "
            + "to put the answer back."
        /// The window is the answer to a key press (DESIGN §9.4).
        public static let permissionsSummoned = "You pressed the Glint shortcut — Glint needs Accessibility "
            + "access before it can read your selection."
        /// Launched untrusted after onboarding was completed.
        public static let permissionsLost = "Glint lost its Accessibility access. This can happen after an update."
        public static let permissionsGuards = "It reads nothing while a password field is focused, in a password "
            + "manager, or while secure input is on, and it never reads your clipboard."
        /// The one button that asks for the system's prompt.
        public static let allowAccessibility = Copy.Companion.allowAccessibility
        public static let openSystemSettings = "Open System Settings"
        /// `PermissionStep`'s granted state.
        public static let accessibilityOn = "Accessibility is on."
        public static let accessibilityOff = "Accessibility isn't on yet."
        /// The stale-grant hint (D19).
        public static let staleHint = "Already on in System Settings? Switch Glint off and on again, or restart Glint."
        public static let restartGlint = "Restart Glint"
        /// Screenshots are offered, never asked for (LD3, D31).
        public static let screenshots = "Screenshots are optional. Glint asks for that permission the first time "
            + "you use the capture button."
        public static let setUpScreenshots = "Set up screenshots…"

        // MARK: - Try it

        /// What to do, naming the way in the user has (decision 256): the
        /// shortcut — ⌃Space by default — else the double tap, else the
        /// spark alone.
        public static func tryItIntro(_ invocation: OnboardingInvocation) -> String {
            let open = switch invocation {
            case let .chord(glyphs): "Open the practice email, select its second paragraph and press \(glyphs)."
            case let .doubleTap(modifier):
                "Open the practice email, select its second paragraph and tap \(modifier.symbol) twice."
            case .none: "Open the practice email and select its second paragraph."
            }
            return open + " Glint works there as it does in any app."
        }
        public static let openPracticeEmail = "Open the practice email"
        /// VoiceOver's name for the checklist.
        public static let checklistLabel = "Try it steps"

        public static func item(_ item: TryItProgress.Item) -> String {
            switch item {
            case .select: "Select the second paragraph"
            case .pick: "Pick a rewrite"
            case .answer: "The answer arrives"
            case .apply: "Press ⏎ to replace it"
            }
        }

        /// What VoiceOver says after an item's words.
        public static func itemState(_ state: TryItProgress.ItemState) -> String {
            switch state {
            case .done: "done"
            case .current: "to do now"
            case .upcoming: "not yet"
            }
        }

        /// Item 1 while the spark is paused (D44): the shortcut, which still
        /// works.
        public static func itemWhilePaused(_ invocation: OnboardingInvocation) -> String {
            switch invocation {
            case let .doubleTap(modifier): "Press \(modifier.symbol) twice in the practice email"
            case let .chord(glyphs): "Press \(glyphs) in the practice email"
            case .none: "Open Glint with your shortcut in the practice email"
            }
        }

        public static let sparkPaused = "The spark is paused, so open Glint with your shortcut."
        public static let turnSparkOn = "Turn the spark on"

        /// A real rewrite spends usage: said before it is started.
        public static func disclosure(_ engine: EngineID) -> String {
            "This sends the sample to \(Copy.label(engine)) and uses a little of your plan."
        }

        /// `--simulated`: the answer is a recording (D37).
        public static let disclosureSimulated = "Answers are recorded in simulated mode, so this costs nothing."
        public static let tryItComplete = "That's it. ⌘Z undoes a rewrite in any app."

        public static let needsAccessibilityTitle = "Glint needs Accessibility"
        public static let needsAccessibilitySentence = "Allow it, and the practice email is ready to try."
        public static let needsAccessibilityAction = "Allow Accessibility"
        public static let needsEngineTitle = "Set up an AI first"
        public static let needsEngineSentence = "Try it sends the sample to the AI you choose. Set one up, "
            + "then come back."
        public static let needsEngineAction = "Set up an AI"

        // MARK: - Done

        public static let doneTitle = "You're set up"
        /// Done's title when the dot stays: onboarding finishes with
        /// something still missing.
        public static let doneTitleMissing = "Almost set up"
        public static let menuBarHome = "Glint lives in the menu bar."
        public static let openAtLogin = "Open Glint when you log in"
        /// Outside `/Applications` (D17), the login item's own sentence.
        public static let openAtLoginMoveFirst = Copy.Companion.loginItemMoveToApplications
        /// Something the menu bar's dot stands for is missing.
        public static let dotStays = "The dot in the menu bar stays until it's fixed."
        public static let done = "Done"
        /// VoiceOver's name for the summary.
        public static let summaryLabel = "Summary"

        /// `AI · Claude · ready`.
        public static func summaryAI(_ engine: EngineID, _ state: String) -> String {
            "AI" + Copy.separator + Copy.label(engine) + Copy.separator + state
        }

        public static let summaryNoAI = "AI" + Copy.separator + "none"
        public static let aiReady = "ready"
        public static let aiChecking = "checking"
        public static let aiNotInstalled = "not installed"
        public static let aiNotSignedIn = "not signed in"
        public static let aiCouldNotCheck = "couldn't check"

        /// `Accessibility · on`.
        public static func summaryAccessibility(on: Bool) -> String {
            "Accessibility" + Copy.separator + (on ? "on" : "off")
        }

        /// `Shortcut · ⌃Space`, `Shortcut · double-tap ⇧`, `Shortcut · none`.
        public static func summaryShortcut(_ invocation: OnboardingInvocation) -> String {
            let value = switch invocation {
            case let .doubleTap(modifier): "double-tap \(modifier.symbol)"
            case let .chord(glyphs): glyphs
            case .none: "none"
            }
            return "Shortcut" + Copy.separator + value
        }

        /// `Skills · {name}` for one on, `Skills · {n} on` for several, or
        /// `Skills · none` (M9).
        public static func summarySkills(_ names: [String]) -> String {
            let value = switch names.count {
            case 0: "none"
            case 1: names[0]
            default: "\(names.count) on"
            }
            return "Skills" + Copy.separator + value
        }
    }
}
