//  UserDefaultsThinkingVerdictStoreTests.swift — a verdict outlives the store
//  that recorded it, per CLI version, and "never decided" stays nil.

import Foundation
@testable import GlintEngines
import Testing

/// A suite of the test's own, emptied before and after it runs. Fixed names,
/// one per test, because `cfprefsd` keeps a suite's plist once it exists even
/// after its domain is removed: with a fresh name per run, every run left two
/// more files in ~/Library/Preferences. These leave one each, reused. One per
/// test, because tests run in parallel. The engine tests' one maker of a
/// suite (`TestDefaultsGrepTests` [UI] holds it so): the Codex learn
/// store's tests use it too.
func withScratchDefaults(_ name: String, _ body: (UserDefaults) throws -> Void) throws {
    let suite = "com.iskareth.glint.tests.\(name)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defaults.removePersistentDomain(forName: suite)
    defer { defaults.removePersistentDomain(forName: suite) }
    try body(defaults)
}

/// The same for a body that awaits: an engine test run over the App's own
/// store. A name of its own, so that no caller of the synchronous one
/// resolves to it.
func withAsyncScratchDefaults(_ name: String, _ body: (UserDefaults) async throws -> Void) async throws {
    let suite = "com.iskareth.glint.tests.\(name)"
    let defaults = try #require(UserDefaults(suiteName: suite))
    defaults.removePersistentDomain(forName: suite)
    defer { defaults.removePersistentDomain(forName: suite) }
    try await body(defaults)
}

@Test func aVerdictIsReadBackByAStoreBuiltLater() throws {
    try withScratchDefaults("verdict-read-back") { defaults in
        UserDefaultsThinkingVerdictStore(defaults: defaults).record(applies: false, forCLIVersion: "2.1.278")

        // A new store over the same defaults: what the next launch builds.
        let later = UserDefaultsThinkingVerdictStore(defaults: defaults)
        #expect(later.verdict(forCLIVersion: "2.1.278") == false)
    }
}

/// "Never decided" is not "decided no": a version nobody has asked about must
/// be tried, so it reads nil, not false.
@Test func anUndecidedVersionIsNil() throws {
    try withScratchDefaults("verdict-undecided") { defaults in
        let store = UserDefaultsThinkingVerdictStore(defaults: defaults)
        store.record(applies: true, forCLIVersion: "2.1.278")

        #expect(store.verdict(forCLIVersion: "2.1.278") == true)
        #expect(store.verdict(forCLIVersion: "2.1.279") == nil)
    }
}

// MARK: - The built-in plugins learned per CLI version (ENGINES §4f)

/// What one launch learned, the next launch's spawn turns off from the start:
/// the union of every version's sources, each read back through the strict
/// check — a value written into the defaults by anyone else that is not a
/// `<name>@builtin` word is dropped, never handed to the CLI.
@Test func learnedBuiltInsAreReadBackByAStoreBuiltLater() throws {
    try withScratchDefaults("builtin-plugins-read-back") { defaults in
        let store = UserDefaultsBuiltInPluginStore(defaults: defaults)
        store.record(["cc-plugin-new@builtin", "a-mod@market"], forCLIVersion: "2.1.323")
        store.record(["cc-plugin-other@builtin"], forCLIVersion: "2.1.330")
        store.record(["cc-plugin-new@builtin"], forCLIVersion: "2.1.323")

        let later = UserDefaultsBuiltInPluginStore(defaults: defaults)
        #expect(later.sources(forCLIVersion: "2.1.323") == ["cc-plugin-new@builtin"])
        #expect(later.learned() == ["cc-plugin-new@builtin", "cc-plugin-other@builtin"])
        #expect(defaults.dictionary(forKey: "engines.claude.builtInPlugins")?.keys.sorted() == ["2.1.323", "2.1.330"])

        // Planted by something else: only what passes the check survives.
        defaults.set(["2.1.400": ["--bare", "x@builtin", #"y","z"#], "2.1.401": "x@builtin"],
                     forKey: "engines.claude.builtInPlugins")
        #expect(later.learned() == ["x@builtin"])
    }
}

/// Nothing learned is nothing stored: a store over empty defaults turns off
/// no more than the measured three.
@Test func anEmptyBuiltInStoreLearnsNothing() throws {
    try withScratchDefaults("builtin-plugins-empty") { defaults in
        let store = UserDefaultsBuiltInPluginStore(defaults: defaults)
        #expect(store.learned().isEmpty)
        store.record(["a-mod@market"], forCLIVersion: "2.1.323")
        #expect(defaults.object(forKey: "engines.claude.builtInPlugins") == nil)
    }
}
