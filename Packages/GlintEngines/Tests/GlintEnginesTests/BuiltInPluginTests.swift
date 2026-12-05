//  BuiltInPluginTests.swift — Claude Code 2.1.323's `init`, decoded, and the
//  rules for its built-in plugins (ENGINES §3.4, §4f).
//
//  2.1.323 lists built-in plugins in `init.plugins` as objects, even under
//  `--safe-mode` and `--setting-sources ""`. The hard rule is unchanged —
//  `plugins` must be empty — so these hold three things: both shapes decode
//  and any entry fails G1; only a built-in by the strict rule is ever one a
//  respawn may turn off; and what a spawn turns off reaches the CLI only as
//  keys of one JSON map set to `false`.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("Claude Code 2.1.323's init and its built-in plugins")
struct BuiltInPluginTests {
    static func initLine(plugins: String) -> String {
        #"{"type":"system","subtype":"init","tools":[],"mcp_servers":[],"plugins":"# + plugins + "}"
    }

    static func event(plugins: String) -> InitEvent? {
        parseAll([initLine(plugins: plugins)]).inits.first
    }

    // MARK: Decoding both shapes

    /// The measured 2.1.323 lines, as the read-only recipe gets them with
    /// `--settings` turning the three built-ins off: the order is the reset,
    /// the new `background_tasks_changed`, the `init`, the local `result` —
    /// the `init` answers the first `/clear` (§5.1 Q10, on this version) — and
    /// the `init` passes G1.
    @Test func theMeasuredLinesDecodeAndPassG1() throws {
        let messages = parseAll(WireFixtures.clear2_1_323)
        #expect(messages.tags == ["conversation_reset", "system:background_tasks_changed", "init", "result"])
        let event = try #require(messages.inits.first)
        #expect(event.cliVersion == "2.1.323")
        #expect(event.plugins.isEmpty && event.tools.isEmpty && event.mcpServers.isEmpty)
        #expect(event.invariantFailure(for: .readOnly) == nil)
        #expect(event.apiKeySource == "none")
        #expect(event.permissionMode == "default")
        #expect(event.model == "claude-sonnet-5-5")
        #expect(event.memoryPathCount == 0, "2.1.323 sends no memory_paths under the recipe")
        // Feature detection still finds the receipt the interrupt ladder uses.
        #expect(event.advertises(ControlRequest.receiptCapability))
        #expect(event.capabilities.count == 18)
        let result = try #require(messages.results.first)
        #expect(result.isLocalCommand && result.numTurns == 0 && result.durationAPIMilliseconds == 0)
        #expect(ClaudeRecipe.CommandAnswer(result) == .local)
    }

    /// 2.1.323's shape: objects. Each is an entry, so G1 fails on any — the
    /// mutation that dropped object entries (or decoded them as "no plugin")
    /// turns this red.
    @Test func objectsInPluginsDecodeAndFailG1() throws {
        let event = try #require(parseAll([WireFixtures.init2_1_323(builtIns: ClaudeBuiltInPlugins.measured)]).inits
            .first)
        #expect(event.plugins == ClaudeBuiltInPlugins.measured.map(InitPlugin.builtIn))
        let failure = try #require(event.invariantFailure(for: .readOnly))
        #expect(failure.contains("plugins reported 3 entries"))
    }

    /// 2.1.278's shape: strings. Still an entry each; never a built-in.
    @Test func stringsInPluginsDecodeAndFailG1() throws {
        let event = try #require(Self.event(plugins: #"["a-mod"]"#))
        #expect(event.plugins == [.named])
        #expect(event.invariantFailure(for: .readOnly) != nil)
    }

    /// Mixed shapes decode. Since lane A an entry that is neither a string
    /// nor an object is counted as one that is not a built-in (CR-3), so G1
    /// refuses it and nothing learns it; `plugins` that is not an array at
    /// all does not decode, which is a refusal (drift).
    @Test func anEntryNeitherStringNorObjectIsCounted() throws {
        #expect(Self.event(plugins: #"["a-mod",{"name":"x","path":"builtin","source":"x@builtin"}]"#)?.plugins.count
            == 2)
        for plugins in [#"[1]"#, #"[null]"#, #"[["x"]]"#, #"[true]"#] {
            let event = try #require(Self.event(plugins: plugins), "\(plugins) did not decode")
            #expect(event.plugins == [.named], "\(plugins)")
            #expect(event.invariantFailure(for: .readOnly) != nil, "\(plugins) passed G1")
        }
        for plugins in [#""a-mod""#, #"{}"#, #"null"#] {
            let messages = parseAll([Self.initLine(plugins: plugins)])
            #expect(messages.drifts.map(\.tag) == ["undecodable_init"], "\(plugins) decoded")
        }
    }

    /// Of an object only `source` and whether `path` is the word `builtin`
    /// are read: an installed plugin's folder is never kept.
    @Test func aPluginsPathIsNeverKept() throws {
        let event = try #require(Self.event(
            plugins: #"[{"name":"a-mod","path":"/Users/tester/glint-path-marker/a-mod","source":"a-mod@market","url":"https://glint-url-marker.invalid"}]"#
        ))
        #expect(event.plugins == [InitPlugin(source: "a-mod@market", pathIsBuiltIn: false)])
        let everything = String(describing: event) + String(reflecting: event)
        #expect(!everything.contains("glint-path-marker") && !everything.contains("glint-url-marker"))
    }

    /// `mcp_servers[].source` is a closed word: a connector's url or id there
    /// is compared with `claudeai` as the line is parsed and dropped — never
    /// kept, so never logged or shown (the 2026-11-16 fix round).
    @Test func aServersSourceIsAClosedWord() throws {
        let line = #"{"type":"system","subtype":"init","tools":[],"plugins":[],"mcp_servers":[{"name":"claude.ai Linear","status":"connected","source":"https://mcp.example.invalid/glint-source-marker"},{"name":"b","status":"connected","source":"claudeai"},{"name":"c","status":"connected","source":7},{"name":"d","status":"connected"}]}"#
        let event = try #require(parseAll([line]).inits.first)
        #expect(event.servers.map(\.source) == ["other", "claudeai", nil, nil])
        let everything = String(describing: event) + String(reflecting: event)
        #expect(!everything.contains("glint-source-marker") && !everything.contains("mcp.example"))
    }

    /// The 2.1.323 act recipe's `init`, scrubbed: its `source` a placeholder
    /// never read, so `other`; its capabilities are eighteen, the three the
    /// act recipe relies on among them, so the act invariant no longer refuses
    /// it `cliChanged` (owner, 2026-11-17, after M1 re-ran on 2.1.323: ENGINES
    /// §4f). It refuses the placeholder's source instead, as it would any
    /// server that is not a claude.ai connector.
    @Test func the2_1_323ActInitDecodesAndItsCapabilitiesPass() throws {
        let event = try #require(parseAll(ActWireFixtures.actInit2_1_323).inits.first)
        #expect(event.cliVersion == "2.1.323")
        #expect(event.plugins.isEmpty)
        #expect(event.servers == [MCPServerEntry(name: "claude.ai Linear", status: "connected", source: "other")])
        #expect(Set(event.capabilities) != ActRecipe.measuredCapabilities)
        #expect(ActRecipe.measuredCapabilities.isSubset(of: Set(event.capabilities)))
        let expectation = ActInvariant.Expectation(purpose: .act(ActTestTargets.linear()),
                                                   workingDirectory: ActWireFixtures.cwdPlaceholder, model: "haiku")
        let verdict = ActInvariant.check(event, expectation)
        #expect(verdict != .refuse(.cliChanged))
        #expect(verdict != .pass, "the placeholder source is not a claude.ai connector")
    }

    // MARK: Which plugins are built-ins

    @Test func theStrictCharacterCheck() {
        for source in ClaudeBuiltInPlugins.measured + ["a@builtin", "x1-y2@builtin", "cc-plugin-new@builtin",
                                                         String(repeating: "a", count: 64) + "@builtin"]
        {
            #expect(ClaudeBuiltInPlugins.isBuiltInSource(source), "\(source)")
        }
        let refused = [
            "@builtin", "a-mod@market", "a-mod", "A-mod@builtin", "a_mod@builtin", "a.mod@builtin", "a mod@builtin",
            "-a@builtin", "a-@builtin", "a--b@builtin", "--settings@builtin", "a@builtin@builtin", "a@Builtin",
            "a/b@builtin", "a\"b@builtin", "a\\b@builtin", "a,b@builtin", "é@builtin", "a\u{0}@builtin",
            "a\n@builtin", "a@builtin\n", String(repeating: "a", count: 65) + "@builtin", "",
        ]
        for source in refused {
            #expect(!ClaudeBuiltInPlugins.isBuiltInSource(source), "\(source.debugDescription)")
        }
    }

    /// Learnable only when every entry is a built-in — `path: builtin` and a
    /// source that passes the check. One that is not, among built-ins,
    /// makes none learnable; nothing listed is nothing to learn.
    @Test func onlyAllBuiltInsAreLearnable() {
        let new = InitPlugin.builtIn("cc-plugin-new@builtin")
        #expect(ClaudeBuiltInPlugins.learnable([new, .builtIn("cc-plugin-a@builtin"), new])
            == ["cc-plugin-a@builtin", "cc-plugin-new@builtin"])
        #expect(ClaudeBuiltInPlugins.learnable([]) == nil)
        #expect(ClaudeBuiltInPlugins.learnable([.named]) == nil)
        #expect(ClaudeBuiltInPlugins.learnable([new, .named]) == nil)
        #expect(ClaudeBuiltInPlugins.learnable([new, InitPlugin(source: "a-mod@market", pathIsBuiltIn: true)]) == nil)
        #expect(ClaudeBuiltInPlugins.learnable([InitPlugin(source: "x@builtin", pathIsBuiltIn: false)]) == nil)
        #expect(ClaudeBuiltInPlugins.learnable([InitPlugin(source: nil, pathIsBuiltIn: true)]) == nil)
    }

    // MARK: A built-in listed without a source (CR-4)

    /// A later Claude Code may list a built-in as `{"name", "path":
    /// "builtin"}`. It is tried as `<name>@builtin`, so the one respawn turns
    /// it off like a listed source — with `source` absent or `null`. Still an
    /// entry: G1 refuses it. Mutation: read `source` alone again (the gap the
    /// completeness check found) — every row goes red, and the `init` is
    /// refused instead of learned.
    @Test func aBuiltInWithNoSourceIsTriedAsItsName() throws {
        for entry in [#"{"name":"cc-plugin-new","path":"builtin"}"#,
                      #"{"name":"cc-plugin-new","path":"builtin","source":null}"#]
        {
            let event = try #require(parseAll([WireFixtures.init2_1_323(plugins: [entry])]).inits.first, "\(entry)")
            #expect(event.plugins == [InitPlugin(source: "cc-plugin-new@builtin", pathIsBuiltIn: true,
                                                 sourceIsFromName: true)], "\(entry)")
            #expect(event.invariantFailure(for: .readOnly) != nil, "\(entry) passed G1")
            #expect(ClaudeBuiltInPlugins.learnable(event.plugins) == ["cc-plugin-new@builtin"], "\(entry)")
        }
    }

    /// The name is tried only for a built-in whose `source` is absent or
    /// `null`: never for an entry whose `path` is not `builtin`, never in
    /// place of a listed `source` that fails the check or is not a string,
    /// and never when `name` itself is missing or not a string. Each stays an
    /// entry that is not a built-in, which G1 refuses; that the rule that
    /// runs learns none of them is held by `ClaudeLearnTests`'
    /// `everyPluginShapeIsJudgedByTheStrictRule`.
    /// Mutations: drop `pathIsBuiltIn` from the guard — the installed row is
    /// tried as `a-mod@builtin` (still refused, as its path is not
    /// `builtin`), red; fall back to the name whenever the
    /// listed `source` is not a built-in's — the `a-mod@market` row is
    /// tried as its name, red; treat a `source` of any shape as absent — the
    /// `7` row is tried as its name, red.
    @Test func theNameIsTriedOnlyForABuiltInWithNoSource() throws {
        let rows = [
            #"{"name":"a-mod","path":"/glint-fixture/plugins/a-mod"}"#,
            #"{"name":"a-mod"}"#,
            #"{"name":"a-mod","path":"builtin","source":"a-mod@market"}"#,
            #"{"name":"a-mod","path":"builtin","source":""}"#,
            #"{"name":"a-mod","path":"builtin","source":7}"#,
            #"{"name":"a-mod","path":"builtin","source":{"name":"a-mod"}}"#,
            #"{"path":"builtin"}"#,
            #"{"name":null,"path":"builtin"}"#,
            #"{"name":7,"path":"builtin"}"#,
            #"{"name":"cc-plugin-new","path":"Builtin"}"#,
        ]
        for entry in rows {
            let event = try #require(parseAll([WireFixtures.init2_1_323(plugins: [entry])]).inits.first, "\(entry)")
            #expect(event.plugins.count == 1, "\(entry)")
            #expect(event.plugins.allSatisfy { !$0.sourceIsFromName }, "\(entry)")
            #expect(!event.plugins.contains(where: ClaudeBuiltInPlugins.isBuiltIn), "\(entry)")
            #expect(event.invariantFailure(for: .readOnly) != nil, "\(entry) passed G1")
        }
    }

    /// A name that would not make a built-in's source is never kept: the
    /// word `<name>@builtin` must pass the strict check, or the entry holds
    /// no source at all — so nothing of a name that could be read as a flag,
    /// a path or JSON is carried, and none is learned. Mutation: keep the
    /// tried word whatever it is — the `source == nil` rows go red (and the
    /// name is kept, though still never learned).
    @Test func aNameThatFailsTheCheckIsNeverKept() throws {
        for name in ["A-Mod", "a_mod", "a-mod@market", "--settings", "a/b", "a\\\"b", "", "-a", "a--b",
                     String(repeating: "a", count: 65), "x@builtin"]
        {
            let object: [String: Any] = ["name": name, "path": "builtin"]
            let plugin = InitPlugin.reading(object)
            #expect(plugin == InitPlugin(source: nil, pathIsBuiltIn: true), "\(name.debugDescription)")
            #expect(!ClaudeBuiltInPlugins.isBuiltIn(plugin), "\(name.debugDescription)")
        }
    }

    // MARK: What a spawn turns off

    /// The read-only recipe's `--settings` value: `enabledPlugins` alone,
    /// every key a built-in set to `false`, keys sorted, one line.
    @Test func theSettingsArgumentIsEnabledPluginsAlone() throws {
        #expect(ClaudeBuiltInPlugins.settingsArgument(disabling: ClaudeBuiltInPlugins.measured)
            == #"{"enabledPlugins":{"cc-plugin-agents-md@builtin":false,"cc-plugin-plugin-authoring@builtin":false,"cc-plugin-privacy@builtin":false}}"#)
        // A learned source that fails the check, or one forged into the
        // store, never reaches the CLI — not even as a key.
        let forged = ClaudeBuiltInPlugins.settingsArgument(
            disabling: ["cc-plugin-new@builtin", #"x","enabledPlugins":{"y@builtin":true}}"#, "--bare", "a-mod@market"]
        )
        #expect(forged == #"{"enabledPlugins":{"cc-plugin-new@builtin":false}}"#)
        let parsed = try #require(JSONValue(parsing: forged))
        #expect(parsed.objectValue?.keys.sorted() == ["enabledPlugins"])
    }

    /// Every spawn turns off the measured three and what was learned, each
    /// learned source checked again as it is read back.
    @Test func whatASpawnTurnsOff() {
        #expect(ClaudeBuiltInPlugins.disabled(learned: []) == ClaudeBuiltInPlugins.measured.sorted())
        #expect(ClaudeBuiltInPlugins.disabled(learned: ["cc-plugin-new@builtin", "a-mod@market",
                                                        "cc-plugin-privacy@builtin"])
            == ["cc-plugin-agents-md@builtin", "cc-plugin-new@builtin", "cc-plugin-plugin-authoring@builtin",
                "cc-plugin-privacy@builtin"])
    }

    /// The read-only recipe carries the settings as one argv element, after
    /// `--no-session-persistence` — where the 2026-11-16 probe put it — and a
    /// learned source never becomes an element of its own.
    @Test func theRecipeCarriesTheSettingsAsOneElement() {
        let paths = ClaudeRecipe.Paths(support: URL(fileURLWithPath: "/glint-fixture/support"))
        let arguments = ClaudeRecipe.arguments(.init(), paths: paths,
                                               disabledPlugins: ClaudeBuiltInPlugins.disabled(
                                                   learned: ["cc-plugin-new@builtin"]
                                               ))
        let index = arguments.firstIndex(of: "--settings")
        #expect(index.map { arguments[$0 - 1] } == "--no-session-persistence")
        #expect(arguments.filter { $0.contains("cc-plugin-new@builtin") }.count == 1)
        #expect(index.map { arguments[$0 + 1].contains("cc-plugin-new@builtin") } == true)
        #expect(!arguments.contains("cc-plugin-new@builtin"))
        // The rest of the recipe is untouched: still safe mode, no setting
        // sources, strict MCP config.
        #expect(arguments.contains("--safe-mode") && arguments.contains("--strict-mcp-config"))
        #expect(arguments.firstIndex(of: "--setting-sources").map { arguments[$0 + 1] } == "")
    }

    // MARK: The store

    @Test func theInMemoryStoreKeepsPerVersionAndHandsBackTheUnion() {
        let store = InMemoryBuiltInPluginStore()
        #expect(store.learned().isEmpty)
        store.record(["cc-plugin-new@builtin", "a-mod@market"], forCLIVersion: "2.1.323")
        store.record(["cc-plugin-other@builtin"], forCLIVersion: "2.1.330")
        store.record(["--bare"], forCLIVersion: "2.1.331")
        #expect(store.sources(forCLIVersion: "2.1.323") == ["cc-plugin-new@builtin"])
        #expect(store.sources(forCLIVersion: "2.1.331").isEmpty)
        #expect(store.learned() == ["cc-plugin-new@builtin", "cc-plugin-other@builtin"])
    }
}
