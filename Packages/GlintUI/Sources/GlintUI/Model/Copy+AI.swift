//  Copy+AI.swift — the words of Settings › AI and Choose your AI (M6a lane I;
//  D23–D26, D45; DESIGN §9.5).
//
//  Sentence case throughout (DESIGN §9.1). The readouts — an engine's status
//  or installation, the usage line — are uppercase by `.textCase(.uppercase)`
//  in the view, never here (D4, D39). Provider names are plain text only, as
//  `Copy.label` and `EngineID.displayName` give them (PLAN §11). Every string
//  is pinned in `CopyAITests`; the engine card's own words stay
//  `EngineSetup`'s, and the self-test's `SelfTestCopy`'s.

import GlintCore

public extension Copy {
    enum AI {
        // MARK: - The readouts (D39)

        /// An engine whose CLI was found, and whose status nobody has asked
        /// for — a tile, or Settings › AI's other card (D26, D45).
        public static let found = "Found"
        /// No CLI on any path Glint looks in (`EngineInstallation.notFound`,
        /// or `EngineStatus.notInstalled`).
        public static let notFound = "Not found"
        /// Not known yet: no answer has come back, or the login shell could
        /// not say (`EngineInstallation.unknown`).
        public static let checking = "Checking"
        /// `EngineStatus.notSignedIn`.
        public static let notSignedIn = "Not signed in"
        /// `EngineStatus.error`: the check itself failed, and the card's line
        /// below says why.
        public static let couldNotCheck = "Couldn't check"
        /// An engine this build has no flow for (`EngineSetup.Panel.later`).
        public static let notAvailable = "Not available"

        /// `Ready · {email} · {plan}`, with whichever half the CLI reported:
        /// the selected engine's readout once it can answer. The email is the
        /// user's own, on their own screen; it is never logged.
        public static func ready(email: String?, plan: String?) -> String {
            (["Ready"] + [email, plan].compactMap { $0 }).joined(separator: Copy.separator)
        }

        // MARK: - Choose your AI (D26)

        /// Under the tiles and the card, while the picked engine's CLI is not
        /// installed: the step never holds the user back.
        public static let chooseFootnote =
            "You can keep going while it installs — Glint checks again when you come back."
        /// What VoiceOver adds to the tile that is picked; the tile also draws
        /// a filled mark, so the choice never rests on brightness alone
        /// (DESIGN §10).
        public static let selected = "Selected"

        // MARK: - The engine cards (D45)

        /// Re-captures the login shell's `PATH`, then looks again: a CLI npm
        /// or nvm installed since launch is found without a relaunch (D26).
        public static let checkAgain = "Check again"
        /// Settings › AI's other card: ask for its status — the one click
        /// that may start its process (D45).
        public static let check = "Check"
        /// Settings › AI's other card: make it the selected engine.
        public static func use(_ engine: EngineID) -> String {
            "Use \(Copy.label(engine))"
        }

        /// The model row. Its choices are `EngineMenu.modelTitle`'s — the
        /// engine's own display names, never a speed (PLAN §3.6).
        public static let model = "Model"
        /// The picker's label when the engine names no default and none was
        /// chosen: nothing is marked rather than a guess (`EngineChoice
        /// .checkedModel`).
        public static let engineDefaultModel = "Engine default"

        // MARK: - The pane's sections

        public static let enginesSection = "Engines"
        public static let answersSection = "Answers"

        // MARK: - Answers (D24, D25)

        /// `engines.offerOther`, default on (LD7): off, an error row never
        /// offers the other engine.
        public static let offerOther = "When one AI can't answer, offer the other"
        /// `engines.keepWarm`, default on (PLAN §4.3).
        public static let keepWarm = "Keep engines warm"

        /// A live reading of the selected engine's warm processes, never an
        /// estimate (ENGINES §3.8, U6). "About", because what the engine
        /// keeps may not be every process it started.
        public static func memory(megabytes: Int) -> String {
            "Uses about \(megabytes) MB while warm"
        }

        // MARK: - The self-test (D23)

        public static let selfTest = "Self-test"
        /// It spends a turn, so it runs only on a click (PLAN M3).
        public static let selfTestCost = "Uses a little of your plan."
        public static let runSelfTest = "Run self-test"
        /// While the one tiny turn runs.
        public static func selfTestRunning(_ engine: EngineID) -> String {
            "Testing \(Copy.label(engine))…"
        }
    }
}
