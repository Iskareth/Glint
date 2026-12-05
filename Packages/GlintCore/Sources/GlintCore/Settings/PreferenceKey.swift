//  PreferenceKey.swift — every key Glint keeps in `UserDefaults`, in one table
//  (M6a, the owner's decision of 2026-10-10: no Defaults package, one key
//  table instead).
//
//  The type is `GlintPreferenceKey`, not `PreferenceKey`: SwiftUI declares a
//  `PreferenceKey` protocol, and every GlintUI or App file that imports both
//  modules and conforms a view preference to it (`ChipRow.swift`) would stop
//  compiling on an ambiguous name.
//
//  The first six already existed before M6a, each declared by the file that
//  reads it; they are listed here **byte for byte**, so that moving a reader
//  onto this table changes nothing a user already has stored
//  (`PreferenceKeyTests.existingKeysMatchTheirOwners` reads every owner).
//
//  What is deliberately **not** a key here:
//
//  - **Launch at login.** `SMAppService.mainApp` is the truth, and the user can
//    change it in System Settings at any time; a stored copy would only ever
//    be a second answer that can disagree with the first (DESIGN, D17).
//  - **`simulatedEngines`, `glintResumeStep` and `GlintPreviewSetupStatus`.**
//    The first two are launch arguments — read from the process's arguments,
//    never written by Glint (`LaunchArguments` [UI]) — and the third is a
//    debug-build setting the owner writes by hand. None is a preference.
//  - **Content of any kind.** No key ever holds a selection, a prompt, a
//    result, an image, a voice's or a skill's text, or a memory's title or
//    note (PLAN §4.10, CLAUDE.md). Every value below is a switch, a choice
//    from a short list, a number, a bundle id, an onboarding step's id, a
//    dismissed announcement's id, the number of the last announcements
//    document accepted (M7), or — M9 — skill ids in order, an imported
//    skill's source path and digest, the memory folder's bookmark and path,
//    and memories' `glint-id`s — and, M8, actions' ids with the digests of
//    the bindings their auto opt-ins cover.

import Foundation

public enum GlintPreferenceKey: String, CaseIterable, Sendable {
    // MARK: Before M6a, byte for byte

    /// Menu-bar `Pause spark`. Written only by `AppDelegate.setSparkPaused`.
    case sparkPaused = "sparkPaused"
    /// The selected engine's raw value (`EnginePreferences` [UI]).
    case engineSelected = "engine.selected"
    /// M5's active voice's id (`VoicePreferences` [UI]). Since M9 read once,
    /// to migrate into `skillsEnabled` (`SkillMigration` [UI]), and never
    /// written; kept byte for byte.
    case voiceActive = "voice.active"
    /// Whether the capture shortcut is on (`CaptureShortcut` [App]).
    case captureShortcutEnabled = "capture.shortcutEnabled"
    /// KeyboardShortcuts stores a recorded chord under its own prefix and the
    /// shortcut's name (`invokeGlint`, `captureScreenshot`); Glint never writes
    /// these directly, the library does.
    case invokeChord = "KeyboardShortcuts_invokeGlint"
    case captureChord = "KeyboardShortcuts_captureScreenshot"

    // MARK: New in M6a

    /// `control`, `option`, `command`, `shift` or `off`; absent is off since
    /// ⌃Space became the way in (DESIGN decision 251; ⇧ before, ⌃ before
    /// that). Never `fn`.
    case doubleTap = "invoke.doubleTap"
    /// `readAndEdit` or `editOnly`; absent is `readAndEdit` (D10).
    case sparkPlacement = "spark.where"
    /// Milliseconds; absent is 300 (D9). Clamped and snapped on read.
    case sparkDelayMilliseconds = "spark.delayMilliseconds"
    /// Milliseconds; absent is 3,000 (D9). Clamped and snapped on read.
    case sparkStayMilliseconds = "spark.stayMilliseconds"
    /// Absent is on (D24).
    case keepEnginesWarm = "engines.keepWarm"
    /// Absent is on (D25, LD7).
    case offerOtherEngine = "engines.offerOther"
    /// `[String]` of bundle ids, lowercased (D12). Only the user's own
    /// additions: the built-in exclusions are `GuardRail`'s and never stored.
    case excludedApps = "apps.excluded"
    /// The Chromium and Electron preparation; absent is on (D11).
    case prepareApps = "apps.prepareForReading"
    /// The onboarding record (`OnboardingRecord`): whether the window ever
    /// opened, which version of it was completed, and the last step shown.
    case onboardingOpened = "onboarding.opened"
    case onboardingCompletedVersion = "onboarding.completedVersion"
    case onboardingStep = "onboarding.step"

    // MARK: New in M7

    /// The menu bar's one-time `Check for updates automatically…` row was
    /// taken — opened, or the switch in About used. Absent is not yet.
    /// Whether checks are on is **not** Glint's to store: Sparkle keeps it as
    /// `SUEnableAutomaticChecks` in the same domain, and Sparkle's `SU…`
    /// keys are Sparkle's, not this table's (ARCHITECTURE §9).
    case updatesOfferTaken = "updates.offerTaken"
    /// `[String]` of the announcement ids the user dismissed — slugs from a
    /// signed document, never its text (`AnnouncementBoard`).
    case announcementsDismissed = "announcements.dismissed"
    /// The highest `sequence` of a signed announcements document this Mac
    /// accepted: a lower one is never accepted again (`AnnouncementsLoader`).
    case announcementsSequence = "announcements.sequence"

    // MARK: New in M9 (the seam; lane S owns the skills', lane M the memory's)

    /// `[String]` of the skills switched on, by id, **in the user's order**
    /// — the order their frames are sent in (PLAN §3.5). All off stores `[]`
    /// and never removes the key: an absent key is "not yet migrated", which
    /// takes `voiceActive` once (lane S). `voiceActive` stays, byte for byte.
    case skillsEnabled = "skills.enabled"
    /// Per imported skill, where its copy came from: the scanned root, the
    /// path relative to it and the SHA-256 of the source bytes as imported
    /// (CryptoKit) — so a rescan can say "changed upstream" without ever
    /// following the source (T15). Paths and a digest, never the text.
    case skillsSources = "skills.sources"
    /// Whether memory is on; absent is off (PLAN §3.10).
    case memoryEnabled = "memory.enabled"
    /// The chosen folder as a plain bookmark (Glint is not sandboxed),
    /// resolved without UI and without mounting.
    case memoryFolderBookmark = "memory.folderBookmark"
    /// The chosen folder's path as Settings › Memory shows it, for when the
    /// bookmark cannot be resolved.
    case memoryFolderDisplay = "memory.folderDisplay"
    /// The ledger: `[String]` of the `glint-id`s of the notes Glint wrote on
    /// this Mac, or the user chose to **Use** — UUIDs only, never a title.
    case memoryWritten = "memory.written"
    /// The tombstones: `[String]` of the `glint-id`s the user forgot, so a
    /// note that comes back is listed as such and never read. UUIDs only.
    case memoryForgotten = "memory.forgotten"

    // MARK: New in M8 (lane B)

    /// The opt-ins to auto (`ActAutoOptInStore`): per action id, the
    /// SHA-256 of the binding it was given for and whether the send-class
    /// confirmation was given — an id, a digest and a switch, never a label,
    /// a tool's name or a value. Absent is no action in auto.
    case actAutoOptIns = "act.autoOptIns"
    /// The connections as discovery last listed them (`ActConnectionsStore`):
    /// names, statuses and tool names, never a url or an id.
    case actConnections = "act.connections"

    // MARK: New in the act conversation (the owner's block of 2026-11-12)

    /// The user's own rule per tool (`ActToolRuleStore`): `[full tool name:
    /// "allow" | "ask" | "never"]`, only where the user changed the default.
    /// Names and rules, never a value.
    case actToolRules = "act.toolRules"
    /// Whether lookups that open web addresses run without asking; absent is
    /// off.
    case actWebReadsUnasked = "act.webReadsUnasked"

    // MARK: New for Claude Code 2.1.323 (the 2026-11-16 fix round)

    /// The built-in plugins each Claude Code version was seen to load beyond
    /// the three measured ones (`UserDefaultsBuiltInPluginStore` [Engines],
    /// ENGINES §4f): `[CLI version: [plugin source]]`, each source a
    /// `<name>@builtin` word that every spawn turns off. A fact about a CLI,
    /// never content.
    case claudeBuiltInPlugins = "engines.claude.builtInPlugins"

    // MARK: New for unseen Codex versions (the owner's rule of 2026-11-26)

    /// What each Codex version taught (`UserDefaultsCodexLearnStore`
    /// [Engines]): `[CLI version: ["features": [flag], "skills": [skill]]]`,
    /// each name one Glint's own `config.toml` switches off. Facts about a
    /// CLI, never content.
    case codexLearned = "engines.chatgpt.learned"
    /// Every Codex flag Glint has ever learned off, on any version: `[flag]`,
    /// only ever added to. One of them reported permanent stops ChatGPT
    /// answers.
    case codexEverSwitchedOff = "engines.chatgpt.everSwitchedOff"
    /// The comfort settings Glint stopped sending to each Codex version
    /// (`UserDefaultsCodexLearnStore` [Engines]): `[CLI version: [word]]`,
    /// `noStrictConfig` and `noEffort`. Facts about a CLI, never content.
    case codexComfortsDropped = "engines.chatgpt.comfortsDropped"
    /// The Codex version the last spawn named, the last whose checks all
    /// passed, and the last that completed a turn (lane W, R8):
    /// `["lastSeen": version, "lastPassing": version, "lastCompleted":
    /// version]`. Version numbers only.
    case codexVersionsSeen = "engines.chatgpt.versionsSeen"
    /// ChatGPT answers paused after a tool, or an item Glint does not know,
    /// in a plain answer: `["reason": word, "cliVersion": version,
    /// "glintBuild": build, "since": seconds]`, nothing of the user's. Lifted
    /// by another Codex version or another Glint build.
    case codexPause = "engines.chatgpt.pause"

    // MARK: New for unseen Claude Code versions (lane A, 2026-11-27)

    /// What each Claude Code version taught read mode (`UserDefaultsClaudeLearnStore`
    /// [Engines]): `[CLI version: ["tools": [name], "unremovable": [name],
    /// "marks": [word]]]` — built-in tools `--disallowedTools` turns off, the
    /// names a respawn could not remove, and words such as `clearNotLocal`.
    /// Facts about a CLI, never content.
    case claudeLearned = "engines.claude.learned"
    /// The comfort flags Glint stopped passing to each Claude Code version:
    /// `[CLI version: [word]]` — `noEffort`, `noFallbackModel`,
    /// `noPartialMessages`. Facts about a CLI, never content.
    case claudeComfortsDropped = "engines.claude.comfortsDropped"
    /// The Claude Code version the last `init` named and the last that
    /// completed a turn: `["lastSeen": version, "lastCompleted": version]`.
    /// Version numbers only; they pick a stop's words, never what runs.
    case claudeVersionsSeen = "engines.claude.versionsSeen"
    /// Claude answers paused after a tool in a plain answer: `["reason": word,
    /// "cliVersion": version, "glintBuild": build, "since": seconds]` —
    /// `engines.chatgpt.pause`'s shape, nothing of the user's. It holds only
    /// for that Claude Code version on that Glint build.
    case claudePause = "engines.claude.pause"
    /// What each Claude Code version taught act mode (`UserDefaultsClaudeActLearnStore`
    /// [Engines], lane A part 2): `["versions": [CLI version: ["tools": [name],
    /// "unremovable": [name], "marks": [word]]], "lastCompleted": version]` —
    /// built-in tools the one free respawn removed, the names it could not
    /// remove, words such as `clearNotLocal`, and the version an act last
    /// completed on (which picks a stop's words, never what runs). Facts about
    /// a CLI and the names of what it would not switch off, never content.
    case claudeActLearned = "engines.claude.actLearned"

    /// Keys earlier act designs kept and this one removes at a live launch
    /// (`ActRetiredPreferences`), never read again: the typed design's
    /// remembered places (`act.places`) and its narrow Always allow rules
    /// (`act.alwaysAllow`); and ChatGPT's connections as builds before the
    /// owner's decision A (2026-12-04) listed them (`act.chatgpt.connections`),
    /// which held Codex's own apps beside the user's — an empty listing keeps
    /// the cache (`ActConnectionsCache.merged`), so only a new key drops them.
    /// Raw strings only — no case of this table names them, so nothing can
    /// read them back.
    public static let retired: [String] = ["act.places", "act.alwaysAllow", "act.chatgpt.connections"]

    // MARK: New for ⌃Space (owner, 2026-11-12)

    /// Whether the one-time move to ⌃Space has run (DESIGN decision 252):
    /// a switch; absent is not yet.
    case invokeDefaultMigrated = "invoke.controlSpaceMigrated"
    /// Why the double tap is on while the invoke chord has not reached Glint
    /// (`StandInTap`, DESIGN decision 280): `glint`, `user` or `declined`;
    /// absent is none of these. A word, never anything typed.
    case standInTap = "invoke.standInTap"
    /// The invoke chord a press of which has reached Glint, as its Carbon key
    /// code and modifiers (`KeyboardAccess.chordID`): `49:4096` for ⌃Space.
    /// Absent, or another chord, is unproven (decision 280). Written only by
    /// the hot key's own handler, through `ShortcutSettings` [App].
    case chordSeenWorking = "invoke.chordSeenWorking"

    // MARK: New in M10a (Settings › Appearance; the seam)

    /// `clear`, `balanced` or `frosted`; absent, or anything else, is clear
    /// (`GlassClearness`).
    case glassClearness = "appearance.glassClearness"
    /// Glint's text size in percent, one of `TextScale.steps`; absent is
    /// 100, and anything else snaps to the ladder. `typeSize`, not
    /// `textScale`: no key may sound like content (`noKeyNamesContent`).
    case textScale = "appearance.typeSize"

    // MARK: New for the breakers (lane W of the owner's rule of 2026-11-26)

    /// Acting with Claude turned off after a call Glint never allowed ran
    /// (`UserDefaultsActBreakerStore`, the resilience design's §5.5):
    /// `["generation": n, "cliVersion": version, "glintBuild": build,
    /// "since": seconds, "reason": word]`, nothing of the user's. Lifted only
    /// by a Glint build whose breaker generation for Claude is higher.
    case claudeActBreaker = "engines.claude.actBreaker"
    /// The same for acting with ChatGPT (XA-6; tripped from lane X's act
    /// session).
    case chatgptActBreaker = "engines.chatgpt.actBreaker"

    // MARK: New for acting with ChatGPT (the seam, 2026-12-02)

    /// Acting with ChatGPT paused on one Codex version (the build plan's
    /// D11, XA-3): `engines.chatgpt.pause`'s shape, `["reason": word,
    /// "cliVersion": version, "glintBuild": build, "since": seconds]`,
    /// nothing of the user's. Written by ChatGPT's act session alone, after a
    /// must-stop; lifted by another Codex version or another Glint build.
    case codexActPause = "engines.chatgpt.actPause"

    // MARK: Keyed by a value

    /// An engine's chosen model (`EnginePreferences.modelKey` [UI]):
    /// `model.claude`, `model.chatgpt`.
    public static func model(_ engine: EngineID) -> String {
        "model.\(engine.rawValue)"
    }

    /// An engine's chosen effort (M10a, `EnginePreferences.effortKey` [UI]):
    /// `effort.claude`, `effort.chatgpt` — `low`, `medium` or `high`;
    /// absent is low, today's.
    public static func effort(_ engine: EngineID) -> String {
        "effort.\(engine.rawValue)"
    }

    /// Claude's thinking-setting verdict for one CLI version
    /// (`UserDefaultsThinkingVerdictStore` [Engines], ENGINES §3.3).
    public static func thinkingVerdict(_ version: String) -> String {
        "engines.claude.thinkingVerdict.\(version)"
    }

    // MARK: Each engine's acting (lane N of acting with ChatGPT, 2026-12-01)

    // One key per engine, so no rule or listing of one engine is ever read for
    // the other's connection or tool of the same name (THREAT-MODEL T29).
    // Claude's are the table's own cases, byte for byte: nothing it stored
    // changes meaning. ChatGPT's are not cases, so the table's count stands.

    /// Whether acting with ChatGPT is on: a switch the user turns on in
    /// Settings › Connections, where it says "Experimental" (the owner,
    /// 2026-12-01). Absent is off, and so is anything stored that is not a
    /// Bool (`ActExperimental`). Not a case, as ChatGPT's other act keys are
    /// not; Claude has no such switch.
    public static let actChatGPTExperimentalKey = "act.chatgpt.experimental"

    /// Each engine's tool rules (`ActToolRuleStore`): Claude's `act.toolRules`
    /// (`[full tool name: rule]`); ChatGPT's `act.chatgpt.toolRules`
    /// (`[connection: [tool: rule]]`). Names and rules, never a value.
    public static func actToolRulesKey(_ engine: EngineID) -> String {
        switch engine {
        case .claude: GlintPreferenceKey.actToolRules.rawValue
        case .chatgpt: "act.chatgpt.toolRules"
        }
    }

    /// Each engine's connections as its discovery last listed them
    /// (`ActConnectionsStore`): Claude's `act.connections`; ChatGPT's
    /// `act.chatgpt.connections.2`, the same shape — the user's own apps only
    /// (decision A, 2026-12-04; the first key is retired). Names, statuses
    /// and tool names, never a url or an id.
    public static func actConnectionsKey(_ engine: EngineID) -> String {
        switch engine {
        case .claude: GlintPreferenceKey.actConnections.rawValue
        case .chatgpt: "act.chatgpt.connections.2"
        }
    }

    /// Whether each engine's lookups at web addresses run without asking:
    /// Claude's `act.webReadsUnasked`; ChatGPT's `act.chatgpt.webReadsUnasked`.
    /// Absent is off.
    public static func actWebReadsUnaskedKey(_ engine: EngineID) -> String {
        switch engine {
        case .claude: GlintPreferenceKey.actWebReadsUnasked.rawValue
        case .chatgpt: "act.chatgpt.webReadsUnasked"
        }
    }
}
