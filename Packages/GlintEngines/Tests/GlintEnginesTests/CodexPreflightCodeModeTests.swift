//  CodexPreflightCodeModeTests.swift — the act pre-flight's code-mode
//  checks (run 707, the owner's decision A of 2026-12-04), as values.
//
//  Code mode goes as its table, `features.code_mode.enabled=false`, and on
//  the process that takes the turns with the direct namespaces beside it;
//  `code_mode_host` stays a plain `false`, the only guard against
//  model-written JavaScript on a `code_mode_only` model. Each check fails
//  alone against the act fake's passing transcript.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

private func refusal(_ outcome: CodexActPreflightOutcome) -> CodexStop? {
    if case let .refuse(stop) = outcome { return stop }
    return nil
}

@Suite("codex act pre-flight: code mode")
struct CodexPreflightCodeModeTests {
    typealias Fixture = CodexActPreflightFixture
    static let key = "direct_only_tool_namespaces"
    static let namespaces = ["mcp__codex_apps__linear", "mcp__codex_apps__notion", "mcp__codex_apps__slack"]

    static func list(_ names: [String] = namespaces) throws -> CodexDirectNamespaces.List {
        try #require(CodexDirectNamespaces.List(names))
    }

    static func direct(_ list: CodexDirectNamespaces.List) -> CodexPreflight.ActExpectations {
        .init(slot: Fixture.slot, namespaces: list)
    }

    static func check(_ config: JSONValue,
                      _ expectations: CodexPreflight.ActExpectations = Fixture.expectations) -> CodexStop?
    {
        CodexPreflight.actConfig(config, configFile: Fixture.paths.configFile, expectations: expectations)
    }

    /// The layer of `type`, its config edited.
    static func editingLayer(_ config: JSONValue, _ type: String, _ edit: (JSONValue) -> JSONValue) -> JSONValue {
        guard case var .array(layers)? = config["layers"] else { return config }
        for index in layers.indices where layers[index]["name"]?["type"]?.stringValue == type {
            layers[index] = layers[index].editing(["config"], edit)
        }
        return config.with("layers", .array(layers))
    }

    static func hosting(_ tree: JSONValue, _ value: JSONValue?) -> JSONValue {
        CodexPreflightActTests.setting(tree, "features.code_mode_host", value)
    }

    // MARK: - The direct list

    @Test("the process that takes the turns passes only with exactly its list, in order, in both places")
    func theDirectListIsExact() throws {
        let config = try Fixture.answer("config/read")
        let list = try Self.list()
        let expected = Self.direct(list)
        #expect(Self.check(FakeCodexActHost.listing(list.namespaces, in: config), expected) == nil)
        // Dropped from both: the session layer misses Glint's key.
        #expect(Self.check(config, expected)
            == .safety("the session-flag layer is missing Glint's features.code_mode.direct_only_tool_namespaces"))
        // A different list, a shorter one, or the same names reordered.
        let flag = "the session flag features.code_mode.direct_only_tool_namespaces does not read as Glint set it"
        for other in [
            ["mcp__codex_apps__linear", "mcp__codex_apps__notion", "mcp__codex_apps__jira"],
            ["mcp__codex_apps__linear", "mcp__codex_apps__notion"],
            Array(Self.namespaces.reversed()),
            Self.namespaces + ["mcp__codex_apps__slack"],
        ] {
            #expect(Self.check(FakeCodexActHost.listing(other, in: config), expected) == .safety(flag), "\(other)")
        }
        // In the session layer but not in effect: the server is not running it.
        let notInEffect = FakeCodexActHost.listing(list.namespaces, in: config)
            .editing(["config", "features", "code_mode"]) { $0.with(Self.key, nil) }
        #expect(Self.check(notInEffect, expected)
            == .safety("the effective config's direct tool namespaces are not exactly the act's"))
        // In effect, but another list than the one sent.
        let otherInEffect = FakeCodexActHost.listing(list.namespaces, in: config)
            .editing(["config", "features", "code_mode"]) { $0.with(Self.key, ["mcp__codex_apps__linear"]) }
        #expect(Self.check(otherInEffect, expected)
            == .safety("the effective config's direct tool namespaces are not exactly the act's"))
    }

    @Test("the discovery process refuses a list, in its session layer or in effect")
    func discoveryHasNoList() throws {
        let config = try Fixture.answer("config/read")
        #expect(Self.check(config) == nil)
        let listed = FakeCodexActHost.listing(Self.namespaces, in: config)
        #expect(Self.check(listed) == .safety("the session-flag layer holds 1 settings Glint did not pass"))
        let inEffect = config.editing(["config", "features", "code_mode"]) {
            $0.with(Self.key, .array(Self.namespaces.map(JSONValue.string)))
        }
        #expect(Self.check(inEffect) == .safety("the effective config's direct tool namespaces are not exactly the act's"))
        // An empty list is a list.
        let empty = config.editing(["config", "features", "code_mode"]) { $0.with(Self.key, .array([])) }
        #expect(Self.check(empty) != nil)
    }

    @Test("the whole pre-flight passes the direct process with its list, and the discovery one without")
    func theWholePreflight() throws {
        let list = try Self.list()
        let setting = CodexPreflight.ActSetting(paths: Fixture.paths, expectations: Self.direct(list),
                                                rules: CodexPreflight.actFeatureRules(),
                                                switchedOffSkills: Set(CodexRecipe.disabledSkills))
        let direct = try Fixture.run({ $0.config = FakeCodexActHost.listing(list.namespaces, in: $0.config) },
                                     setting: setting)
        guard case .pass = direct else {
            Issue.record("the direct process did not pass: \(direct)")
            return
        }
        let withoutList = try Fixture.run({ _ in }, setting: setting)
        #expect(refusal(withoutList) != nil)
        let discoveryListed = try Fixture.run { $0.config = FakeCodexActHost.listing(list.namespaces, in: $0.config) }
        #expect(refusal(discoveryListed) != nil)
    }

    // MARK: - code_mode_host

    @Test("code_mode_host as a table refuses in every layer, the user layer included")
    func aHostTableRefusesInEveryLayer() throws {
        let config = try Fixture.answer("config/read")
        let layers = try #require(config["layers"]?.arrayValue).compactMap { $0["name"]?["type"]?.stringValue }
        #expect(Set(layers) == ["system", "user", "sessionFlags"])
        for type in layers {
            for table: JSONValue in [["enabled": false], [:], ["tool_input_schema_max_bytes": 16000]] {
                let edited = Self.editingLayer(config, type) { Self.hosting($0, table) }
                #expect(Self.check(edited) == .safety("a config layer sets code_mode_host as a table"), "\(type)")
            }
        }
    }

    @Test("Glint's own layer must read code_mode_host exactly false: missing, true or a string refuses")
    func theUserLayerReadsTheHostFalse() throws {
        let config = try Fixture.answer("config/read")
        for value: JSONValue? in [nil, .bool(true), .string("false"), .int(0), .null] {
            let edited = Self.editingLayer(config, "user") { Self.hosting($0, value) }
            #expect(Self.check(edited) == .safety("Glint's config.toml layer does not read code_mode_host = false"),
                    "\(String(describing: value))")
        }
    }

    @Test("the effective code_mode_host: a table or anything but false refuses")
    func theEffectiveHost() throws {
        let config = try Fixture.answer("config/read")
        let table = config.editing(["config"]) { Self.hosting($0, ["enabled": false]) }
        #expect(Self.check(table) == .safety("the effective config sets code_mode_host as a table"))
        for value: JSONValue in [.bool(true), .string("false")] {
            let edited = config.editing(["config"]) { Self.hosting($0, value) }
            #expect(Self.check(edited) == .safety("the effective config does not read code_mode_host = false"))
        }
    }

    // MARK: - The effective code_mode

    @Test("the effective code_mode: its table with enabled false and no other key, or the boolean false")
    func theEffectiveCodeMode() throws {
        let config = try Fixture.answer("config/read")
        func mode(_ value: JSONValue?) -> JSONValue {
            config.editing(["config"]) { CodexPreflightActTests.setting($0, "features.code_mode", value) }
        }
        // The boolean form, or absent, on the discovery process.
        #expect(Self.check(mode(.bool(false))) == nil)
        #expect(Self.check(mode(nil)) == nil)
        #expect(Self.check(mode(["enabled": false])) == nil)
        // An extra key Glint does not know.
        #expect(Self.check(mode(["enabled": false, "excluded_tool_namespaces": []]))
            == .safety("the effective code_mode holds 2 settings, more than Glint knows"))
        // On, in either form, or the table without `enabled`.
        for on: JSONValue in [["enabled": true], .bool(true), [:], ["enabled": "false"], .string("off")] {
            #expect(Self.check(mode(on)) == .safety("the effective config does not read code_mode as off"), "\(on)")
        }
    }

    // MARK: - The features run 707 requires listed and off

    @Test("each flag an act requires listed and off refuses when unlisted, and when listed on")
    func requiredListedOff() throws {
        let entries = try Fixture.answers().features
        for name in CodexRecipe.actRequiredListedOff {
            #expect(entries.contains { $0.text("name") == name }, "\(name) is not in the fixture")
            let unlisted = entries.filter { $0.text("name") != name }
            let gone = try #require(refusal(try Fixture.run { $0.features = unlisted }), "unlisted \(name)")
            #expect(gone.reason.contains(name), "unlisted \(name): \(gone.reason)")
            let on = entries.map { $0.text("name") == name ? Fixture.feature(name, enabled: true) : $0 }
            #expect(refusal(try Fixture.run { $0.features = on }) == .cliChanged(CodexPreflight.notAllowed([name])),
                    "on \(name)")
        }
    }

    @Test("a learned respawn still refuses code mode reported on")
    func aLearnedRespawnStillRefusesCodeMode() throws {
        let learned = CodexLearned(features: ["cli_daybreak"])
        let rules = CodexPreflight.actFeatureRules(forVersion: learned, written: learned)
        let entries = try Fixture.answers().features.map {
            $0.text("name") == "code_mode" ? Fixture.feature("code_mode", enabled: true) : $0
        } + [Fixture.feature("cli_daybreak", enabled: false)]
        let outcome = try Fixture.run({ $0.features = entries }, setting: Fixture.setting(rules: rules))
        #expect(refusal(outcome) == .cliChanged(CodexPreflight.notAllowed(["code_mode"])))
        // And a learn can never take code mode off by the boolean: it is
        // the act's own switch-off, so on is refused, not learnable.
        #expect(rules.writtenOff.contains("code_mode"))
    }

    @Test("unified_exec is allowed only while shell_tool is reported off")
    func unifiedExecNeedsTheShellOff() throws {
        let entries = try Fixture.answers().features
        #expect(entries.contains { $0.text("name") == "unified_exec" && $0["enabled"] == true })
        let unlisted = entries.filter { $0.text("name") != "shell_tool" }
        let stop = try #require(refusal(try Fixture.run { $0.features = unlisted }))
        #expect(stop.reason.contains("unified_exec"))
        let on = entries.map { $0.text("name") == "shell_tool" ? Fixture.feature("shell_tool", enabled: true) : $0 }
        let onStop = try #require(refusal(try Fixture.run { $0.features = on }))
        #expect(onStop.reason.contains("unified_exec") && onStop.reason.contains("shell_tool"))
    }
}
