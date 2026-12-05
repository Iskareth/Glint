//  PreferenceKeyTests.swift — the key table, byte for byte, and checked
//  against the files that wrote those keys before M6a.
//
//  Two oracles. The first is the literal table: a key that changes spelling
//  orphans whatever a user already has stored under the old one, silently.
//  The second reads each pre-M6a owner through this file's path and finds
//  either the same literal there or a `GlintPreferenceKey.<case>` reference to the
//  matching case — so a later lane that moves an owner onto the table stays
//  green, and one that edits a literal in only one place goes red.

import Foundation
import Testing
@testable import GlintCore

/// The repository root: `Packages/GlintCore/Tests/GlintCoreTests/<this>`.
private let repositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintCoreTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintCore
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()

private func source(_ path: String) throws -> String {
    try String(contentsOf: repositoryRoot.appendingPathComponent(path), encoding: .utf8)
}

@Test func existingKeysAreByteForByte() {
    #expect(GlintPreferenceKey.sparkPaused.rawValue == "sparkPaused")
    #expect(GlintPreferenceKey.engineSelected.rawValue == "engine.selected")
    #expect(GlintPreferenceKey.voiceActive.rawValue == "voice.active")
    #expect(GlintPreferenceKey.captureShortcutEnabled.rawValue == "capture.shortcutEnabled")
    #expect(GlintPreferenceKey.invokeChord.rawValue == "KeyboardShortcuts_invokeGlint")
    #expect(GlintPreferenceKey.captureChord.rawValue == "KeyboardShortcuts_captureScreenshot")
    #expect(GlintPreferenceKey.model(.claude) == "model.claude")
    #expect(GlintPreferenceKey.model(.chatgpt) == "model.chatgpt")
    #expect(GlintPreferenceKey.thinkingVerdict("2.1.278") == "engines.claude.thinkingVerdict.2.1.278")
    // M10a: each engine's effort, keyed as its model is.
    #expect(GlintPreferenceKey.effort(.claude) == "effort.claude")
    #expect(GlintPreferenceKey.effort(.chatgpt) == "effort.chatgpt")
}

@Test func newKeysAreTheTablesSpelling() {
    let expected: [GlintPreferenceKey: String] = [
        .doubleTap: "invoke.doubleTap",
        .sparkPlacement: "spark.where",
        .sparkDelayMilliseconds: "spark.delayMilliseconds",
        .sparkStayMilliseconds: "spark.stayMilliseconds",
        .keepEnginesWarm: "engines.keepWarm",
        .offerOtherEngine: "engines.offerOther",
        .excludedApps: "apps.excluded",
        .prepareApps: "apps.prepareForReading",
        .onboardingOpened: "onboarding.opened",
        .onboardingCompletedVersion: "onboarding.completedVersion",
        .onboardingStep: "onboarding.step",
        // M7: the one-time updates row, the dismissed announcements and the
        // highest announcements document accepted.
        .updatesOfferTaken: "updates.offerTaken",
        .announcementsDismissed: "announcements.dismissed",
        .announcementsSequence: "announcements.sequence",
        // M9's seam.
        .skillsEnabled: "skills.enabled",
        .skillsSources: "skills.sources",
        .memoryEnabled: "memory.enabled",
        .memoryFolderBookmark: "memory.folderBookmark",
        .memoryFolderDisplay: "memory.folderDisplay",
        .memoryWritten: "memory.written",
        .memoryForgotten: "memory.forgotten",
    ]
    for (key, raw) in expected {
        #expect(key.rawValue == raw, "\(key)")
    }
    // M9's seam: the skills' and the memory folder's keys, each holding ids,
    // a digest, a switch, a bookmark or a folder's path — never a skill's or
    // a memory's text.
    let m9 = ["skills.enabled", "skills.sources", "memory.enabled", "memory.folderBookmark", "memory.folderDisplay",
              "memory.written", "memory.forgotten"]
    for raw in m9 {
        #expect(GlintPreferenceKey(rawValue: raw) != nil, "\(raw) is not in the table")
    }
    // M8: the auto opt-ins, ids and digests only.
    #expect(GlintPreferenceKey.actAutoOptIns.rawValue == "act.autoOptIns")
    // Typed acts: what discovery listed.
    #expect(GlintPreferenceKey.actConnections.rawValue == "act.connections")
    // The act conversation (2026-11-12): the user's tool rules and the web
    // reads switch — names, rules and a switch, never a value.
    #expect(GlintPreferenceKey.actToolRules.rawValue == "act.toolRules")
    #expect(GlintPreferenceKey.actWebReadsUnasked.rawValue == "act.webReadsUnasked")
    // The keys it retires are the typed design's, byte for byte: raw strings
    // that no case of the table names any more, so nothing reads them back.
    #expect(GlintPreferenceKey.retired == ["act.places", "act.alwaysAllow", "act.chatgpt.connections"])
    for raw in GlintPreferenceKey.retired {
        #expect(GlintPreferenceKey(rawValue: raw) == nil, "\(raw) is still a key")
    }
    // ⌃Space (decision 252): whether the one-time move to it has run.
    #expect(GlintPreferenceKey.invokeDefaultMigrated.rawValue == "invoke.controlSpaceMigrated")
    // A chord seen working, and the tap that stands in until then (decision
    // 280): a chord's key code and modifiers, and a word.
    #expect(GlintPreferenceKey.chordSeenWorking.rawValue == "invoke.chordSeenWorking")
    #expect(GlintPreferenceKey.standInTap.rawValue == "invoke.standInTap")
    // Claude Code 2.1.323 (2026-11-16): the built-in plugins learned per CLI
    // version — `<name>@builtin` words, never content.
    #expect(GlintPreferenceKey.claudeBuiltInPlugins.rawValue == "engines.claude.builtInPlugins")
    // Unseen Codex versions (2026-11-26): the flags and bundled skills each
    // version taught, and every flag ever learned off — names, never content.
    #expect(GlintPreferenceKey.codexLearned.rawValue == "engines.chatgpt.learned")
    #expect(GlintPreferenceKey.codexEverSwitchedOff.rawValue == "engines.chatgpt.everSwitchedOff")
    // Lane C's second half (2026-11-26): comfort settings a Codex version
    // refused, the versions seen and passing, and a pause after a tool in a
    // plain answer — words, versions and a date, never content.
    #expect(GlintPreferenceKey.codexComfortsDropped.rawValue == "engines.chatgpt.comfortsDropped")
    #expect(GlintPreferenceKey.codexVersionsSeen.rawValue == "engines.chatgpt.versionsSeen")
    #expect(GlintPreferenceKey.codexPause.rawValue == "engines.chatgpt.pause")
    // Lane A (2026-11-27): what each Claude Code version taught read mode,
    // the comfort flags it refused, the versions seen and completing a turn,
    // and a pause after a tool in a plain answer — names, words, versions
    // and a date, never content.
    #expect(GlintPreferenceKey.claudeLearned.rawValue == "engines.claude.learned")
    #expect(GlintPreferenceKey.claudeComfortsDropped.rawValue == "engines.claude.comfortsDropped")
    #expect(GlintPreferenceKey.claudeVersionsSeen.rawValue == "engines.claude.versionsSeen")
    #expect(GlintPreferenceKey.claudePause.rawValue == "engines.claude.pause")
    // Lane A part 2 (2026-11-27): what each Claude Code version taught act
    // mode, and the version an act last completed on — names, words and
    // versions, never content.
    #expect(GlintPreferenceKey.claudeActLearned.rawValue == "engines.claude.actLearned")
    // M10a's Settings › Appearance: a word and a percentage.
    #expect(GlintPreferenceKey.glassClearness.rawValue == "appearance.glassClearness")
    #expect(GlintPreferenceKey.textScale.rawValue == "appearance.typeSize")
    // Lane W (2026-11-27): each engine's act breaker — a generation, a
    // version, a build, a date and a schema word, never content.
    #expect(GlintPreferenceKey.claudeActBreaker.rawValue == "engines.claude.actBreaker")
    #expect(GlintPreferenceKey.chatgptActBreaker.rawValue == "engines.chatgpt.actBreaker")
    // Six before M6a, eleven new, three in M7, seven in M9, two left of M8,
    // two for the act conversation, three for ⌃Space, one for 2.1.323, two
    // for M10a's Appearance, five for unseen Codex versions, five for unseen
    // Claude Code versions (four read mode's, one act's), two for the
    // breakers, one for ChatGPT acting's version pause: a key added without
    // a row here is a key nobody decided on.
    #expect(GlintPreferenceKey.allCases.count == 50)
    // Sparkle's own keys are Sparkle's, never this table's: it writes them
    // itself (`SUEnableAutomaticChecks`, `SULastCheckTime`, …).
    #expect(!GlintPreferenceKey.allCases.contains { $0.rawValue.hasPrefix("SU") })
    #expect(Set(GlintPreferenceKey.allCases.map(\.rawValue)).count == GlintPreferenceKey.allCases.count, "two keys share a name")
}

/// Each owner names its key either as the old literal or through the table.
@Test func existingKeysMatchTheirOwners() throws {
    let owners: [(file: String, key: GlintPreferenceKey, literal: String)] = [
        ("App/AppDelegate.swift", .sparkPaused, "\"sparkPaused\""),
        ("Packages/GlintUI/Sources/GlintUI/Model/EngineChoice.swift", .engineSelected, "\"engine.selected\""),
        ("Packages/GlintUI/Sources/GlintUI/Model/VoicePreferences.swift", .voiceActive, "\"voice.active\""),
        ("App/CaptureShortcut.swift", .captureShortcutEnabled, "\"capture.shortcutEnabled\""),
        // KeyboardShortcuts stores `KeyboardShortcuts_` + the name; the name is
        // the half Glint owns.
        ("App/Hotkey.swift", .invokeChord, "Self(\"invokeGlint\""),
        ("App/CaptureShortcut.swift", .captureChord, "Self(\"captureScreenshot\""),
    ]
    for owner in owners {
        let text = try source(owner.file)
        let reference = "GlintPreferenceKey.\(owner.key)"
        #expect(text.contains(owner.literal) || text.contains(reference),
                "\(owner.file) names neither \(owner.literal) nor \(reference)")
    }

    let engineChoice = try source("Packages/GlintUI/Sources/GlintUI/Model/EngineChoice.swift")
    #expect(engineChoice.contains("\"model.\\(") || engineChoice.contains("GlintPreferenceKey.model("),
            "EngineChoice.swift's model key is neither \"model.\\(…)\" nor GlintPreferenceKey.model(")

    let builtIns = try source("Packages/GlintEngines/Sources/GlintEngines/Claude/ClaudeBuiltInPlugins.swift")
    #expect(builtIns.contains("GlintPreferenceKey.claudeBuiltInPlugins"),
            "the built-in plugins' key moved without the table")

    let learned = try source("Packages/GlintEngines/Sources/GlintEngines/Codex/CodexLearn.swift")
    #expect(learned.contains("GlintPreferenceKey.codexLearned") && learned.contains("GlintPreferenceKey.codexEverSwitchedOff"),
            "the Codex learn store's keys moved without the table")
    for key in ["codexComfortsDropped", "codexVersionsSeen", "codexPause"] {
        #expect(learned.contains("GlintPreferenceKey.\(key)"), "the Codex learn store's \(key) moved without the table")
    }
    let claudeLearned = try source("Packages/GlintEngines/Sources/GlintEngines/Claude/ClaudeLearn.swift")
    for key in ["claudeLearned", "claudeComfortsDropped", "claudeVersionsSeen", "claudePause"] {
        #expect(claudeLearned.contains("GlintPreferenceKey.\(key)"), "the Claude learn store's \(key) moved without the table")
    }
    let claudeActLearned = try source("Packages/GlintEngines/Sources/GlintEngines/Claude/ClaudeActLearn.swift")
    #expect(claudeActLearned.contains("GlintPreferenceKey.claudeActLearned"),
            "the Claude act learn store's key moved without the table")

    let verdicts = try source("Packages/GlintEngines/Sources/GlintEngines/Claude/UserDefaultsThinkingVerdictStore.swift")
    #expect(verdicts.contains("\"engines.claude.thinkingVerdict.\\(") || verdicts.contains("GlintPreferenceKey.thinkingVerdict("),
            "the thinking verdict's key moved without the table")
}

/// No key may hold content (PLAN §4.10): the table's own words say what each
/// key holds, and none of them is a prompt, a selection or a result.
@Test func noKeyNamesContent() {
    for key in GlintPreferenceKey.allCases {
        let raw = key.rawValue.lowercased()
        for word in ["prompt", "selection", "result", "answer", "history", "text", "image"] {
            #expect(!raw.contains(word), "\(key.rawValue) sounds like content")
        }
    }
}
