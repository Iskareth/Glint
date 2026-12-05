//  CodexRecipeActTests.swift — an act's spawn recipe, flag for flag (the
//  ChatGPT act build plan's X0.3): read mode's spawn and environment, plus
//  one ordered table of `-c` session flags that mirrors the act probe's
//  `act_settings` as 706 measured it. Read mode's own recipe is pinned
//  unchanged beside it. Nothing here executes anything.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

enum CodexRecipeActFixture {
    static let slot = URL(fileURLWithPath: "/tmp/glint-act-0-config", isDirectory: true)
    static let executable = URL(fileURLWithPath: "/usr/local/bin/codex")

    /// The act's spawn arguments, written out: the golden.
    static let arguments = [
        "app-server", "--strict-config",
        "-c", "features.apps=true",
        "-c", "features.tool_call_mcp_elicitation=false",
        "-c", #"apps._default.default_tools_approval_mode="prompt""#,
        "-c", #"apps._default.approvals_reviewer="user""#,
        "-c", #"approvals_reviewer="user""#,
        "-c", "tools.experimental_request_user_input.enabled=false",
        "-c", #"history.persistence="none""#,
        "-c", "analytics.enabled=false",
        "-c", #"sqlite_home="/tmp/glint-act-0-config/sqlite""#,
        "-c", #"log_dir="/tmp/glint-act-0-config/log""#,
        "-c", "features.codex_apps_mcp_2026_07_28=false",
        "-c", "features.enable_mcp_apps=false",
        "-c", "features.mcp_2026_07_28=false",
        "-c", "features.apps_early_resource_discovery=false",
        "-c", "features.default_mode_request_user_input=false",
        "-c", "features.request_permissions_tool=false",
        "-c", "features.code_mode.enabled=false",
        "-c", "features.connector_tool_result_passthrough=false",
        "-c", "features.in_app_voice=false",
        "-c", "features.browser_annotation_api=false",
        "-c", "features.multi_agent_v2=false",
        "-c", "features.daemon_auto_start=false",
        "-c", "features.non_prefixed_mcp_tool_names=false",
        "-c", "features.multi_environment_mcp=false",
        "-c", "features.code_mode_only_strict_3p_tools=false",
        "-c", "features.mcp_lazy_stdio_startup=true",
        "-c", "features.mcp_oauth_refresh_coordination=true",
    ]

    /// The quoted words of a Python list or set constant, its comments left
    /// out (a comment in `ACT_SWITCHED_OFF` quotes a sentence), across a
    /// `] + [` that joins two literals.
    static func pythonList(_ name: String, in source: String) -> [String] {
        let lines = source.components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.hasPrefix(name + " = ") || $0.hasPrefix(name + ": ") }) else {
            return []
        }
        var words: [String] = []
        for line in lines[start...] {
            let code = line.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first.map(String.init) ?? ""
            let parts = code.components(separatedBy: "\"")
            words += stride(from: 1, to: parts.count - 1, by: 2).map { parts[$0] }
            if code.contains("] + [") { continue }
            if code.contains("]") || code.contains("}") { break }
        }
        return words
    }

    static let list = CodexDirectNamespaces.List(["mcp__codex_apps__notion", "mcp__codex_apps__linear"])
}

@Suite("codex act recipe")
struct CodexRecipeActTests {
    @Test("the act's spawn is read mode's arguments plus one -c per session flag, in the golden order")
    func theFlagsAreTheGolden() {
        #expect(CodexRecipe.actArguments(slot: CodexRecipeActFixture.slot) == CodexRecipeActFixture.arguments)
        let flags = CodexRecipe.actSessionFlags(slot: CodexRecipeActFixture.slot)
        #expect(flags.count == (CodexRecipeActFixture.arguments.count - 2) / 2)
        #expect(Set(flags.map(\.key)).count == flags.count, "a key set twice")
        // Without the comfort flag, only the comfort flag goes.
        #expect(CodexRecipe.actArguments(slot: CodexRecipeActFixture.slot, strictConfig: false)
            == CodexRecipeActFixture.arguments.filter { $0 != CodexRecipe.strictConfigFlag })
    }

    @Test("the act's lists are the act probe's: the newer switch-offs, and the two flags 706 reviewed")
    func theListsAreTheProbes() throws {
        let probe = try String(contentsOf: LocalCaptures.repositoryRoot.appending(path: "Tools/spike-codex-act.py"),
                               encoding: .utf8)
        #expect(CodexRecipeActFixture.pythonList("ACT_SWITCHED_OFF", in: probe) == CodexRecipe.actSwitchedOffFeatures)
        #expect(CodexRecipeActFixture.pythonList("ACT_ALLOWED_AFTER_706", in: probe).sorted()
            == CodexRecipe.actSwitchedOnFeatures.sorted())
        // Every switch-off is a name read mode's own config does not hold.
        #expect(Set(CodexRecipe.actSwitchedOffFeatures).isDisjoint(with: CodexRecipe.disabledFeatures))
        // The two set back on are the ones read mode learns off (they name
        // MCP) and an act keeps at Codex's default.
        for name in CodexRecipe.actSwitchedOnFeatures {
            #expect(CodexLearn.mayLearnOff(name, profile: .read), "\(name)")
            #expect(CodexLearn.keepsAtDefault(name, profile: .act), "\(name)")
        }
    }

    @Test("an act uses read mode's folders and environment rule: RUST_LOG, OPENAI_*, CODEX_* and *_API_KEY go")
    func theEnvironmentIsReadModes() {
        let paths = CodexRecipeFixture.paths()
        let captured = [
            "PATH": "/bin", "HTTPS_PROXY": "http://proxy.invalid:8080", "RUST_LOG": "codex_core=trace",
            "OPENAI_API_KEY": "k", "OPENAI_BASE_URL": "u", "CODEX_HOME": "/elsewhere", "CODEX_ACCESS_TOKEN": "t",
            "CODEX_CA_CERTIFICATE": "/etc/ca.pem", "ANTHROPIC_API_KEY": "k", "SOME_API_KEY": "k",
            "XDG_CONFIG_HOME": "/x", "HOME": "/Users/someone",
        ]
        guard let spec = CodexRecipe.actSpawn(executable: CodexRecipeActFixture.executable, paths: paths,
                                              captured: captured, slot: CodexRecipeActFixture.slot)
        else {
            Issue.record("the act's spawn was refused")
            return
        }
        #expect(spec.environment == [
            "PATH": "/bin", "HTTPS_PROXY": "http://proxy.invalid:8080", "CODEX_CA_CERTIFICATE": "/etc/ca.pem",
            "HOME": paths.home.path, "CODEX_HOME": paths.codexHome.path,
        ])
        #expect(spec.environment == CodexRecipe.environment(from: captured, paths: paths))
        #expect(spec.workingDirectory == paths.workingDirectory)
        #expect(spec.executable == CodexRecipeActFixture.executable)
        #expect(spec.arguments == CodexRecipeActFixture.arguments)
        #expect(spec.keepsStartupError)
    }

    @Test("no flag writes an app id, an MCP server, a remembered approval or telemetry; values are plain")
    func noForbiddenKey() {
        let flags = CodexRecipe.actSessionFlags(slot: CodexRecipeActFixture.slot)
        for flag in flags {
            let segments = flag.key.split(separator: ".").map(String.init)
            if segments.first == "apps" {
                #expect(segments.count == 3 && segments[1] == "_default", "\(flag.key): an apps key other than _default")
            }
            #expect(!segments.contains("mcp_servers"), "\(flag.key)")
            #expect(!segments.contains("persist"), "\(flag.key)")
            #expect(!segments.contains("otel"), "\(flag.key)")
            #expect(!segments.contains("approval_mode"), "\(flag.key)")
            #expect(!segments.contains("default_permissions") && !segments.contains("permissions"), "\(flag.key)")
            #expect(segments.allSatisfy { !$0.isEmpty && !$0.contains("\"") }, "\(flag.key)")
        }
        // History is off, not persisted.
        #expect(flags.first { $0.key == "history.persistence" }?.value == .string("none"))
        // Codex's state and logs go in the act's slot, never CODEX_HOME.
        #expect(flags.first { $0.key == "sqlite_home" }?.value == .string("/tmp/glint-act-0-config/sqlite"))
        #expect(flags.first { $0.key == "log_dir" }?.value == .string("/tmp/glint-act-0-config/log"))
    }

    @Test("a string flag is a TOML basic string: quotes, backslashes and control characters escaped")
    func tomlStrings() {
        #expect(CodexRecipe.tomlBasicString("/tmp/a b/c") == #""/tmp/a b/c""#)
        #expect(CodexRecipe.tomlBasicString(#"a"b\c"#) == #""a\"b\\c""#)
        #expect(CodexRecipe.tomlBasicString("a\nb\u{1}") == #""a\nb\u0001""#)
        // Not JSON's: TOML has no `\/`.
        #expect(!CodexRecipe.tomlBasicString("/a/b").contains("\\/"))
    }

    @Test("a start-up death naming a session flag's key is Glint's word")
    func startupWords() {
        let words = CodexRecipe.actStartupErrorWords(learned: .none, slot: CodexRecipeActFixture.slot)
        for flag in CodexRecipe.actSessionFlags(slot: CodexRecipeActFixture.slot) {
            #expect(words.contains(flag.key), "\(flag.key)")
        }
        #expect(Set(CodexRecipe.startupErrorWords(learned: .none)).isSubset(of: Set(words)))
    }

    @Test("read mode's spawn and config.toml are unchanged by the act's recipe")
    func readModeIsUnchanged() {
        #expect(CodexRecipe.arguments == ["app-server", "--strict-config"])
        var expected = CodexRecipeFixture.probeConfig
        let range = expected.range(of: "\n[[skills.config]]")
        #expect(range != nil)
        if let range { expected.insert(contentsOf: "\n[skills.bundled]\nenabled = false\n", at: range.lowerBound) }
        #expect(CodexRecipe.configTOML == expected)
        // The act's flags never reach the file read mode writes.
        for flag in CodexRecipe.actSessionFlags(slot: CodexRecipeActFixture.slot)
            where !flag.key.hasPrefix("features.")
        {
            #expect(!CodexRecipe.configTOML.contains(flag.key), "\(flag.key)")
        }
        let paths = CodexRecipeFixture.paths()
        let read = CodexRecipe.spawn(executable: CodexRecipeActFixture.executable, paths: paths, captured: [:])
        #expect(read.arguments == ["app-server", "--strict-config"])
    }

    // MARK: - Code mode's table form and the direct list (run 707-2, decision A)

    @Test("code mode goes only as its table: enabled=false once, never the boolean, the list right after")
    func codeModeIsItsTable() throws {
        let slot = CodexRecipeActFixture.slot
        let list = try #require(CodexRecipeActFixture.list)
        for namespaces in [nil, list] {
            let flags = CodexRecipe.actSessionFlags(slot: slot, namespaces: namespaces)
            let keys = flags.map(\.key)
            #expect(!keys.contains("features.code_mode"))
            #expect(keys.filter { $0 == "features.code_mode.enabled" }.count == 1)
            #expect(flags.first { $0.key == "features.code_mode.enabled" }?.value == .bool(false))
            let enabled = try #require(keys.firstIndex(of: "features.code_mode.enabled"))
            let listed = keys.firstIndex(of: CodexRecipe.directNamespacesKey)
            if namespaces == nil {
                #expect(listed == nil)
            } else {
                #expect(listed == enabled + 1, "the list goes right after enabled")
            }
            // The three switch-offs run 707 added, each written false.
            for name in ["non_prefixed_mcp_tool_names", "multi_environment_mcp", "code_mode_only_strict_3p_tools"] {
                #expect(flags.first { $0.key == "features." + name }?.value == .bool(false), "\(name)")
            }
            let arguments = try #require(CodexRecipe.actArguments(slot: slot, namespaces: namespaces))
            #expect(!arguments.contains("features.code_mode=false"))
            #expect(arguments.filter { $0 == "features.code_mode.enabled=false" }.count == 1)
        }
    }

    @Test("exactly one flag may hold an array, under its one key, rendered as a TOML string array")
    func theOneArray() throws {
        let list = try #require(CodexRecipeActFixture.list)
        let flags = CodexRecipe.actSessionFlags(slot: CodexRecipeActFixture.slot, namespaces: list)
        let arrays = flags.filter { if case .namespaces = $0.value { true } else { false } }
        #expect(arrays.map(\.key) == [CodexRecipe.directNamespacesKey])
        #expect(arrays.first?.argument == #"features.code_mode.direct_only_tool_namespaces=["mcp__codex_apps__linear","mcp__codex_apps__notion"]"#)
        #expect(arrays.first?.value.json == ["mcp__codex_apps__linear", "mcp__codex_apps__notion"])
        let arguments = try #require(CodexRecipe.actArguments(slot: CodexRecipeActFixture.slot, namespaces: list))
        #expect(arguments.suffix(arguments.count - 2) == flags.flatMap { ["-c", $0.argument] }[...])
        // Every other value is a boolean or a string.
        for flag in flags where flag.key != CodexRecipe.directNamespacesKey {
            switch flag.value {
            case .bool, .string: break
            case .namespaces: Issue.record("\(flag.key) holds an array")
            }
        }
        // The list under any other key: the act's arguments are refused.
        for key in ["features.code_mode.enabled", "features.code_mode.excluded_tool_namespaces", "apps._default",
                    "features.code_mode"]
        {
            let stray = CodexRecipe.SessionFlag(key, .namespaces(list))
            #expect(!stray.isWellFormed, "\(key)")
            #expect(CodexRecipe.arguments(for: flags + [stray]) == nil, "\(key)")
        }
        #expect(CodexRecipe.arguments(for: flags) != nil)
        #expect(CodexRecipe.SessionFlag.directNamespaces(list).isWellFormed)
    }

    @Test("a start-up death naming code mode's keys is Glint's word, with or without the list")
    func startupWordsNameCodeModesKeys() {
        let words = CodexRecipe.actStartupErrorWords(learned: .none, slot: CodexRecipeActFixture.slot)
        #expect(words.contains("features.code_mode.enabled"))
        #expect(words.contains(CodexRecipe.directNamespacesKey))
        #expect(!words.contains { $0.contains("mcp__codex_apps__") }, "keys only, never a namespace")
    }

    @Test("the flags an act requires listed and off: code mode, the three namespace flags and the host")
    func requiredListedOff() {
        #expect(CodexRecipe.actRequiredListedOff == [
            "code_mode", "non_prefixed_mcp_tool_names", "multi_environment_mcp", "code_mode_only_strict_3p_tools",
            "code_mode_host",
        ])
        // Every one but the host is switched off by the act; the host by
        // read mode's config.toml, which the act shares.
        for name in CodexRecipe.actRequiredListedOff where name != "code_mode_host" {
            #expect(CodexRecipe.actSwitchedOffFeatures.contains(name), "\(name)")
        }
        #expect(CodexRecipe.disabledFeatures.contains("code_mode_host"))
    }
}
