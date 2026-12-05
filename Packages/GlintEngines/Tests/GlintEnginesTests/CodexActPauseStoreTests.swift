//  CodexActPauseStoreTests.swift — acting with ChatGPT's version pause, kept
//  by `CodexLearnStore` (the ChatGPT act build plan's D11).
//
//  Both stores keep it apart from read mode's `pause()`, read it back as
//  strictly as they write it, and lift it with `nil`. The session's use of it
//  is `CodexActSessionTests`'.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

@Suite("codex act: the version pause is kept apart from read mode's")
struct CodexActPauseStoreTests {
    static let since = Date(timeIntervalSince1970: 1_800_000_000)

    static func pause(_ reason: CodexActMustStop = .unknownItem, version: String = "0.172.0",
                      build: String = "0.4.0 (1)") -> CodexActPause
    {
        CodexActPause(reason: reason, cliVersion: version, glintBuild: build, since: since)
    }

    @Test("it holds on its own version and build; another version or build lifts it; no version holds")
    func holds() {
        let pause = Self.pause()
        #expect(pause.holds(cliVersion: "0.172.0", glintBuild: "0.4.0 (1)"))
        #expect(!pause.holds(cliVersion: "0.173.0", glintBuild: "0.4.0 (1)"))
        #expect(!pause.holds(cliVersion: "0.172.0", glintBuild: "0.4.1 (2)"))
        #expect(pause.holds(cliVersion: nil, glintBuild: "0.4.0 (1)"))
    }

    @Test("in memory: kept apart from read mode's pause, lifted with nil, never a bad version")
    func inMemory() {
        let store = InMemoryCodexLearnStore()
        #expect(store.actPause() == nil)
        store.setActPause(Self.pause(.configChanged))
        #expect(store.actPause() == Self.pause(.configChanged))
        #expect(store.pause() == nil)
        store.setPause(CodexPause(reason: .toolInAnswer, cliVersion: "0.172.0", glintBuild: "0.4.0 (1)",
                                  since: Self.since))
        #expect(store.actPause() == Self.pause(.configChanged))
        store.setActPause(nil)
        #expect(store.actPause() == nil)
        #expect(store.pause() != nil)
        store.setActPause(Self.pause(version: "not a version"))
        #expect(store.actPause() == nil)
    }

    /// A suite of its own under a fixed name (`withScratchDefaults`), never
    /// one named afresh each run (`TestDefaultsGrepTests` [UI]).
    @Test("in UserDefaults: engines.chatgpt.actPause in the pause's shape, read back strictly")
    func userDefaults() throws {
        try withScratchDefaults("codex-act-pause") { defaults in try Self.userDefaults(defaults) }
    }

    static func userDefaults(_ defaults: UserDefaults) throws {
        let store = UserDefaultsCodexLearnStore(defaults: defaults)
        #expect(store.actPause() == nil)
        for reason in CodexActMustStop.allCases {
            store.setActPause(Self.pause(reason))
            #expect(store.actPause() == Self.pause(reason))
            #expect(UserDefaultsCodexLearnStore(defaults: defaults).actPause() == Self.pause(reason))
        }
        let raw = try #require(defaults.dictionary(forKey: "engines.chatgpt.actPause"))
        #expect(Set(raw.keys) == ["reason", "cliVersion", "glintBuild", "since"])
        #expect(defaults.dictionary(forKey: GlintPreferenceKey.codexPause.rawValue) == nil)
        #expect(store.pause() == nil)

        // Anything Glint would not have written is no pause at all.
        defaults.set(["reason": "somethingElse", "cliVersion": "0.172.0", "glintBuild": "0.4.0 (1)",
                      "since": 1.0], forKey: "engines.chatgpt.actPause")
        #expect(store.actPause() == nil)
        defaults.set(["reason": "unknownItem", "cliVersion": "../x", "glintBuild": "0.4.0 (1)", "since": 1.0],
                     forKey: "engines.chatgpt.actPause")
        #expect(store.actPause() == nil)

        store.setActPause(Self.pause())
        store.setActPause(nil)
        #expect(store.actPause() == nil)
        #expect(defaults.object(forKey: "engines.chatgpt.actPause") == nil)
    }
}
