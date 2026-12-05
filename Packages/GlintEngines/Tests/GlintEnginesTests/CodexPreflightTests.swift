//  CodexPreflightTests.swift — the G1 analogue's checks, one by one, as
//  values (THREAT-MODEL T19 layer 3, ENGINES §4.8).
//
//  Each check passes on the no-usage probe's own answers (`CodexWireFixtures`,
//  scrubbed) — so a check that would refuse every real 0.155.1 server fails
//  here — and fails on each way the server could report a tool, a policy or
//  a config Glint did not write.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

private let paths = CodexRecipe.Paths(support: URL(fileURLWithPath: "/tmp/glint-preflight", isDirectory: true))

private var values: [String: String] {
    [
        "CODEX_HOME": paths.codexHome.path, "CWD": paths.workingDirectory.path,
        "CONFIG_FILE": paths.configFile.path, "THREAD_ID": "thread-1", "TURN_ID": "turn-1",
        "MODEL": CodexWireFixtures.defaultModel, "LOGIN_ID": "l", "USER_CODE": "c",
    ]
}

private func fixture(_ method: String) throws -> JSONValue {
    try #require(CodexWireFixtures.result(for: method, values))
}

@Suite("codex pre-flight: the process")
struct CodexServerCheckTests {
    @Test("the probe's answers pass every server check")
    func theProbePasses() throws {
        #expect(CodexPreflight.initialize(try fixture("initialize"), codexHome: paths.codexHome) == nil)
        #expect(CodexPreflight.requirements(try fixture("configRequirements/read")) == nil)
        #expect(CodexPreflight.config(try fixture("config/read"), configFile: paths.configFile) == nil)
        #expect(CodexPreflight.skills(try fixture("skills/list"), cwd: paths.workingDirectory) == nil)
        #expect(CodexPreflight.hooks(try fixture("hooks/list"), cwd: paths.workingDirectory) == nil)
        #expect(CodexPreflight.plugins(try fixture("plugin/installed")) == nil)
    }

    @Test("codexHome must be Glint's — compared as a folder, not as text")
    func codexHome() throws {
        let answer = try fixture("initialize")
        #expect(CodexPreflight.initialize(answer.with("codexHome", "/Users/tester/.codex"),
                                          codexHome: paths.codexHome) == .safety("Codex is not using Glint's own CODEX_HOME"))
        #expect(CodexPreflight.initialize(answer.with("codexHome", nil), codexHome: paths.codexHome)
            == .cliChanged("initialize did not report a codexHome"))
        // A trailing slash or a `.` is the same folder.
        #expect(CodexPreflight.initialize(answer.with("codexHome", .string(paths.codexHome.path + "/./")),
                                          codexHome: paths.codexHome) == nil)
    }

    @Test("a managed policy refuses in its own words, and an answer that does not say as Codex changed")
    func requirements() {
        guard case .managed = CodexPreflight.requirements(["requirements": ["allowedWebSearchModes": ["live"]]]) else {
            Issue.record("a managed policy is not the managed stop")
            return
        }
        guard case .cliChanged = CodexPreflight.requirements([:]) else {
            Issue.record("an answer that does not say is not a changed Codex")
            return
        }
    }

    @Test("web search must read disabled, from Glint's file, with no web-search tool or MCP server configured")
    func config() throws {
        let answer = try fixture("config/read")
        for mode in ["live", "cached", "indexed"] {
            let live = answer.editing(["config"]) { $0.with("web_search", .string(mode)) }
            #expect(CodexPreflight.config(live, configFile: paths.configFile) == .safety("web search is not disabled"))
        }
        let missing = answer.editing(["config"]) { $0.with("web_search", nil) }
        #expect(CodexPreflight.config(missing, configFile: paths.configFile) != nil)
        let tool = answer.editing(["config"]) { $0.with("tools", ["web_search": ["context_size": "low"]]) }
        #expect(CodexPreflight.config(tool, configFile: paths.configFile) == .safety("a web-search tool is configured"))
        let server = answer.editing(["config"]) { $0.with("mcp_servers", ["files": ["command": "x"]]) }
        #expect(CodexPreflight.config(server, configFile: paths.configFile) == .safety("an MCP server is configured"))
        #expect(CodexPreflight.config(answer.with("config", nil), configFile: paths.configFile)
            == .cliChanged("config/read did not report the effective config"))
    }

    @Test("a project, MDM or enterprise layer refuses; a system layer only when it adds settings")
    func layers() throws {
        let answer = try fixture("config/read")
        let layers = answer["layers"]?.arrayValue ?? []
        func adding(_ layer: JSONValue) -> JSONValue { answer.with("layers", .array(layers + [layer])) }
        #expect(CodexPreflight.config(adding(["name": ["type": "project", "dotCodexFolder": "/Users/tester/repo/.codex"],
                                              "version": "v", "config": [:]]), configFile: paths.configFile)
            == .safety("a project config layer is loaded"))
        // An organisation's layers are the managed stop, in their own words.
        for source: JSONValue in [
            ["type": "mdm", "domain": "com.openai.codex", "key": "config"],
            ["type": "enterpriseManaged", "id": "1", "name": "Corp"],
            ["type": "legacyManagedConfigTomlFromMdm"],
            ["type": "legacyManagedConfigTomlFromFile", "file": "/etc/codex/managed_config.toml"],
        ] {
            let failure = CodexPreflight.config(adding(["name": source, "version": "v", "config": [:]]),
                                                configFile: paths.configFile)
            guard case let .managed(reason) = failure else {
                Issue.record("\(source) is not the managed stop")
                continue
            }
            #expect(reason.hasSuffix("config layer is loaded"), "\(source)")
        }
        // The probe's own system layer is empty, and passes (above); one with
        // a setting in it does not.
        let system = layers.map { layer -> JSONValue in
            layer["name"]?["type"]?.stringValue == "system" ? layer.with("config", ["web_search": "live"]) : layer
        }
        #expect(CodexPreflight.config(answer.with("layers", .array(system)), configFile: paths.configFile)
            == .safety("a system config layer adds settings to Glint's"))
        // A second user config, or Glint's missing from the layers.
        let foreign = adding(["name": ["type": "user", "file": "/Users/tester/.codex/config.toml"], "version": "v",
                              "config": [:]])
        #expect(CodexPreflight.config(foreign, configFile: paths.configFile)
            == .safety("a user config other than Glint's is loaded"))
        let without = answer.with("layers", .array(layers.filter { $0["name"]?["type"]?.stringValue != "user" }))
        #expect(CodexPreflight.config(without, configFile: paths.configFile)
            == .safety("Glint's config.toml is not among the loaded layers"))
        #expect(CodexPreflight.config(answer.with("layers", nil), configFile: paths.configFile)
            == .cliChanged("config/read did not report its layers"))
        #expect(CodexPreflight.config(adding(["name": ["file": "x"], "version": "v", "config": [:]]),
                                      configFile: paths.configFile)
            == .cliChanged("config/read reported a layer Glint cannot read"))
    }

    /// XR-10: a layer type a later Codex adds is tolerated only when its
    /// `config` is present and an empty object — every origin must still be
    /// Glint's file. Absent, null, a setting, or anything else is a layer
    /// Glint cannot see into, and refuses as Codex having changed. Mutation:
    /// tolerate an absent `config` (as a known empty layer may be) — the
    /// absent and null rows go red; tolerate any — the settings row does.
    @Test("an unknown layer passes only with a config that is present and empty")
    func unknownLayer() throws {
        let answer = try fixture("config/read")
        let layers = answer["layers"]?.arrayValue ?? []
        func with(config: JSONValue?) -> JSONValue {
            var layer: JSONValue = ["name": ["type": "somethingNew"], "version": "v"]
            if let config { layer = layer.with("config", config) }
            return answer.with("layers", .array(layers + [layer]))
        }
        #expect(CodexPreflight.config(with(config: [:]), configFile: paths.configFile) == nil)
        #expect(CodexPreflight.unknownLayerTypes(with(config: [:])) == ["somethingNew"])
        let refused = CodexStop.cliChanged("a somethingNew config layer Glint does not know is loaded")
        #expect(CodexPreflight.config(with(config: nil), configFile: paths.configFile) == refused, "absent")
        #expect(CodexPreflight.config(with(config: .null), configFile: paths.configFile) == refused, "null")
        #expect(CodexPreflight.config(with(config: ["web_search": "live"]), configFile: paths.configFile) == refused)
        #expect(CodexPreflight.config(with(config: []), configFile: paths.configFile) == refused, "an array")
        #expect(CodexPreflight.config(with(config: "x"), configFile: paths.configFile) == refused, "a string")
        // Tolerated, but every origin is still Glint's file.
        let elsewhere = with(config: [:]).editing(["origins", "web_search", "name"]) { _ in ["type": "somethingNew"] }
        #expect(CodexPreflight.config(elsewhere, configFile: paths.configFile)
            == .safety("a setting in effect does not come from Glint's config.toml"))
    }

    @Test("every setting in effect must come from Glint's file")
    func origins() throws {
        let answer = try fixture("config/read")
        let elsewhere = answer.editing(["origins", "web_search", "name"]) { $0.with("file", "/etc/codex/config.toml") }
        #expect(CodexPreflight.config(elsewhere, configFile: paths.configFile)
            == .safety("a setting in effect does not come from Glint's config.toml"))
        let managed = answer.editing(["origins", "web_search", "name"]) { _ in ["type": "mdm", "domain": "d", "key": "k"] }
        #expect(CodexPreflight.config(managed, configFile: paths.configFile) != nil)
        // No origins at all, or none for web search, is no evidence: the
        // finding was an empty map passing "every origin is Glint's".
        let reason = CodexStop.cliChanged("config/read did not report where its settings came from")
        #expect(CodexPreflight.config(answer.with("origins", [:]), configFile: paths.configFile) == reason)
        var origins = answer["origins"]?.objectValue ?? [:]
        origins.removeValue(forKey: "web_search")
        #expect(origins.count == 44, "the probe's other origins are all Glint's file's")
        #expect(CodexPreflight.config(answer.with("origins", .object(origins)), configFile: paths.configFile) == reason)
    }

    @Test("an enabled skill, a hook or an installed plugin refuses")
    func inventories() throws {
        let cwd = paths.workingDirectory
        let skills = try fixture("skills/list").editingFirst(["data", "skills"]) { $0.with("enabled", true) }
        #expect(CodexPreflight.skills(skills, cwd: cwd) == "a Codex skill is enabled")
        // A skill that does not say is not taken as disabled.
        let silent = try fixture("skills/list").editingFirst(["data", "skills"]) { $0.with("enabled", nil) }
        #expect(CodexPreflight.skills(silent, cwd: cwd) != nil)
        #expect(CodexPreflight.skills([:], cwd: cwd) != nil)

        let hooks: JSONValue = ["data": [["cwd": .string(cwd.path), "hooks": [["key": "h", "enabled": false]],
                                          "warnings": [], "errors": []]]]
        #expect(CodexPreflight.hooks(hooks, cwd: cwd) == .safety("a Codex hook is configured"),
                "disabled or not, a hook is refused")
        #expect(CodexPreflight.hooks([:], cwd: cwd) == .cliChanged("hooks/list did not report the hooks of Glint's folder"))

        let plugins: JSONValue = ["marketplaces": [["name": "m", "plugins": [["id": "p", "installed": true,
                                                                                "enabled": false]]]]]
        #expect(CodexPreflight.plugins(plugins) == .safety("a Codex plugin is installed"))
        #expect(CodexPreflight.plugins([:]) == .cliChanged("plugin/installed did not report its plugins"))
        let enabled: JSONValue = ["marketplaces": [["name": "m", "plugins": [["id": "p", "installed": false,
                                                                                "enabled": true]]]]]
        #expect(CodexPreflight.plugins(enabled) != nil)
        let listed: JSONValue = ["marketplaces": [["name": "m", "plugins": [["id": "p", "installed": false,
                                                                               "enabled": false]]]]]
        #expect(CodexPreflight.plugins(listed) == nil, "a plugin offered but neither installed nor enabled is none")
    }

    @Test("skills/list and hooks/list must answer for Glint's folder, once: an empty answer is no evidence")
    func inventoriesNameTheFolder() throws {
        let cwd = paths.workingDirectory
        let checks: [(String, (JSONValue, URL) -> String?)] = [
            ("skills/list", CodexPreflight.skills), ("hooks/list", { CodexPreflight.hooks($0, cwd: $1)?.reason }),
        ]
        for (method, check) in checks {
            let answer = try fixture(method)
            let entry = try #require(answer["data"]?.arrayValue?.first)
            let silent = "\(method) did not report the \(method == "skills/list" ? "skills" : "hooks") of Glint's folder"
            // The finding: `data: []` passed.
            #expect(check(["data": []], cwd) == silent, "\(method)")
            // Another folder's, or Glint's and another's.
            #expect(check(["data": [entry.with("cwd", "/Users/tester/project")]], cwd) == silent, "\(method)")
            #expect(check(["data": [entry, entry.with("cwd", "/Users/tester/project")]], cwd) == silent, "\(method)")
            // Glint's folder, however the server spells it.
            #expect(check(["data": [entry.with("cwd", .string(cwd.path + "/."))]], cwd) == nil, "\(method)")
        }
        // plugin/installed is not asked about a folder: the probe's empty
        // answer is the real one, and passes.
        #expect(CodexPreflight.plugins(try fixture("plugin/installed")) == nil)
    }
}

@Suite("codex pre-flight: the thread")
struct CodexThreadCheckTests {
    @Test("the probe's thread passes, and its id, model and version are read")
    func theProbePasses() throws {
        let result = CodexPreflight.threadStart(try fixture("thread/start"), cwd: paths.workingDirectory, model: nil)
        #expect(result == .success(.init(id: "thread-1", model: CodexWireFixtures.defaultModel, cliVersion: "0.155.1")))
        #expect(CodexPreflight.features(try fixture("experimentalFeature/list")["data"]?.arrayValue ?? []) == nil)
        #expect(CodexPreflight.mcpServers(try fixture("mcpServerStatus/list")) == nil)
        #expect(CodexPreflight.apps(try fixture("app/installed")) == nil)
    }

    @Test("each way a thread differs from what Glint set refuses", arguments: [
        "sandbox", "network", "policy", "reviewer", "cwd", "instructions", "ephemeral", "path", "id",
    ])
    func threadStart(change: String) throws {
        var answer = try fixture("thread/start")
        let model: String? = nil
        switch change {
        case "sandbox": answer = answer.with("sandbox", ["type": "workspaceWrite"])
        case "network": answer = answer.with("sandbox", ["type": "readOnly", "networkAccess": true])
        case "policy": answer = answer.with("approvalPolicy", "never")
        case "reviewer": answer = answer.with("approvalsReviewer", "auto_review")
        case "cwd": answer = answer.with("cwd", "/Users/tester/project")
        case "instructions": answer = answer.with("instructionSources", ["/Users/tester/AGENTS.md"])
        case "ephemeral": answer = answer.editing(["thread"]) { $0.with("ephemeral", false) }
        case "path": answer = answer.editing(["thread"]) { $0.with("path", "/Users/tester/.codex/sessions/t.jsonl") }
        default: answer = answer.editing(["thread"]) { $0.with("id", nil) }
        }
        guard case let .failure(failure) = CodexPreflight.threadStart(answer, cwd: paths.workingDirectory, model: model)
        else {
            Issue.record("\(change) passed")
            return
        }
        #expect(!failure.reason.isEmpty)
        // A thread that is not what Glint set is a safety refusal; one with
        // no id is a shape Glint cannot read.
        if change == "id" {
            #expect(failure.stop == .cliChanged("thread/start did not report a thread"))
        } else {
            #expect(failure.stop == .safety(failure.reason), "\(change)")
        }
    }

    /// XR-23: the model `thread/start` reports is never a refusal. It is the
    /// one asked for, an alias the model list ties to it (its `id` or its
    /// `model`), its successor (`upgrade`, `upgradeInfo.model`), or another —
    /// logged for the owner's amber read. Mutation: drop the successor rule —
    /// the upgrade rows read `.other`.
    @Test("the model reported is the one asked for, an alias, a successor, or another — never a refusal")
    func modelEcho() throws {
        let data = try #require(CodexWireFixtures.result(for: "model/list", values)?["data"]?.arrayValue)
        let listed = data.compactMap(CodexModel.init)
        let first = try #require(listed.first)
        let edited = try #require(data.first).with("model", "gpt-alias").with("upgrade", "gpt-next")
            .with("upgradeInfo", ["model": "gpt-after", "retirementAt": 1_700_000_000])
        let entry = try #require(CodexModel(edited))
        #expect(CodexPreflight.modelEcho(asked: nil, reported: "x", listed: listed) == .notAsked)
        #expect(CodexPreflight.modelEcho(asked: first.id, reported: first.id, listed: listed) == .same)
        #expect(CodexPreflight.modelEcho(asked: entry.id, reported: "gpt-alias", listed: [entry]) == .alias)
        #expect(CodexPreflight.modelEcho(asked: entry.id, reported: "gpt-next", listed: [entry]) == .upgrade)
        #expect(CodexPreflight.modelEcho(asked: entry.id, reported: "gpt-after", listed: [entry]) == .upgrade)
        #expect(CodexPreflight.modelEcho(asked: entry.id, reported: "gpt-unrelated", listed: [entry]) == .other)
        #expect(CodexPreflight.modelEcho(asked: entry.id, reported: "gpt-next", listed: nil) == .other)
        let answer = try fixture("thread/start")
        guard case let .success(thread) = CodexPreflight.threadStart(answer, cwd: paths.workingDirectory,
                                                                     model: "gpt-5.5", listed: listed)
        else {
            Issue.record("another model was refused")
            return
        }
        #expect(thread.modelEcho == .other)
    }

    /// MD-2, XR-23: an empty list asks for no model; a listed model whose
    /// retirement has passed asks for the first successor the list still
    /// offers, else none — the account's default; anything else as asked.
    /// Mutation: ignore `retirementAt` — the retired row asks for itself.
    @Test("the model asked for: none from an empty list, a retired one's successor, else as chosen")
    func substitute() throws {
        let data = try #require(CodexWireFixtures.result(for: "model/list", values)?["data"]?.arrayValue)
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let retired = try #require(CodexModel(data[0].with("id", "gpt-old").with("model", "gpt-old")
                .with("upgrade", "gpt-new").with("upgradeInfo", ["model": "gpt-new", "retirementAt": 1_700_000_000])))
        let later = try #require(CodexModel(data[0].with("id", "gpt-old").with("model", "gpt-old")
                .with("upgrade", "gpt-new").with("upgradeInfo", ["model": "gpt-new", "retirementAt": 1_900_000_000])))
        let successor = try #require(CodexModel(data[0].with("id", "gpt-new").with("model", "gpt-new")))
        #expect(CodexModel.substitute("gpt-old", in: nil, now: now) == "gpt-old", "the list unread")
        #expect(CodexModel.substitute("gpt-old", in: [], now: now) == nil, "an empty list sends no model")
        #expect(CodexModel.substitute("gpt-old", in: [retired, successor], now: now) == "gpt-new")
        #expect(CodexModel.substitute("gpt-old", in: [retired], now: now) == nil, "a successor not offered")
        #expect(CodexModel.substitute("gpt-old", in: [later, successor], now: now) == "gpt-old", "not yet retired")
        #expect(CodexModel.substitute("gpt-unlisted", in: [successor], now: now) == "gpt-unlisted")
    }

    @Test("a thread's settings, reported later, are held to what thread/start set; the model and effort may move")
    func threadSettings() {
        func settings(_ edit: (JSONValue) -> JSONValue = { $0 }) -> JSONValue {
            ["threadId": "thread-1", "threadSettings": edit([
                "approvalPolicy": "untrusted", "approvalsReviewer": "user",
                "collaborationMode": ["mode": "default", "settings": ["model": "gpt-6-astra"]],
                "cwd": .string(paths.workingDirectory.path), "model": "gpt-6-astra", "modelProvider": "openai",
                "sandboxPolicy": ["type": "readOnly", "networkAccess": false],
            ])]
        }
        let cwd = paths.workingDirectory
        #expect(CodexPreflight.threadSettings(settings(), cwd: cwd) == nil)
        #expect(CodexPreflight.threadSettings(settings { $0.with("effort", "high").with("model", "gpt-5.5") },
                                              cwd: cwd) == nil)
        let departures: [(JSONValue, String)] = [
            (settings { $0.with("sandboxPolicy", ["type": "dangerFullAccess"]) }, "the thread's sandbox is not read-only"),
            (settings { $0.with("sandboxPolicy", ["type": "workspaceWrite"]) }, "the thread's sandbox is not read-only"),
            (settings { $0.with("sandboxPolicy", ["type": "readOnly", "networkAccess": true]) },
             "the thread's sandbox has network access"),
            (settings { $0.with("approvalPolicy", "never") }, "the thread's approval policy is not the one Glint set"),
            (settings { $0.with("approvalPolicy", ["granular": ["mcp_elicitations": true, "rules": true,
                                                                "sandbox_approval": true]]) },
             "the thread's approval policy is not the one Glint set"),
            (settings { $0.with("approvalsReviewer", "guardian_subagent") },
             "the thread's approvals are reviewed by something other than Glint"),
            (settings { $0.with("cwd", "/Users/tester") }, "the thread is not in Glint's empty folder"),
        ]
        for (answer, reason) in departures {
            #expect(CodexPreflight.threadSettings(answer, cwd: cwd) == .safety(reason), "\(reason)")
        }
        #expect(CodexPreflight.threadSettings(["threadId": "thread-1"], cwd: cwd)
            == .cliChanged("thread/settings/updated did not report the thread's settings"))
    }

    @Test("every enabled feature must be allowed by name; the probe's removed flags only at stage removed")
    func features() throws {
        let entries = try fixture("experimentalFeature/list")["data"]?.arrayValue ?? []
        func with(_ name: String, enabled: Bool, stage: String = "stable") -> [JSONValue] {
            entries.filter { $0["name"]?.stringValue != name }
                + [["name": .string(name), "enabled": .bool(enabled), "stage": .string(stage),
                    "defaultEnabled": true]]
        }
        // Each tool Glint switched off, reported back on — but unified_exec,
        // which has its own rule (`unifiedExec` below).
        for flag in CodexRecipe.disabledFeatures where flag != CodexRecipe.shellGatedFeature {
            #expect(CodexPreflight.features(with(flag, enabled: true)) != nil, "\(flag)")
        }
        // A default-on tool a later Codex adds is refused, not trusted.
        #expect(CodexPreflight.features(with("brand_new_tool", enabled: true))
            == "a Codex feature Glint does not allow is enabled (brand_new_tool)")
        // A removed flag the probe saw enabled passes at its stage, and is
        // refused at any other.
        #expect(CodexPreflight.features(with("steer", enabled: true, stage: "removed")) == nil)
        #expect(CodexPreflight.features(with("steer", enabled: true, stage: "stable")) != nil)
        // A flag a later Codex removes while enabled is allowed by its stage
        // alone (XR-3, the owner's O2 c), and reported.
        #expect(CodexPreflight.features(with("shell_tool_v2", enabled: true, stage: "removed")) == nil)
        #expect(CodexPreflight.featureCheck(with("shell_tool_v2", enabled: true, stage: "removed")).removedByStage
            == ["shell_tool_v2"])
        // An entry Glint cannot read refuses.
        #expect(CodexPreflight.features(entries + [["name": "x"]]) != nil)
    }

    @Test("every feature Glint switches off must be reported off: an empty or a short list refuses")
    func switchedOffFeaturesAreReported() throws {
        let entries = try fixture("experimentalFeature/list")["data"]?.arrayValue ?? []
        // The finding: an allow-list of what is enabled passed an empty list.
        #expect(CodexPreflight.features([])
            == "experimentalFeature/list did not report every feature Glint switches off as off "
            + "(30 of them, shell_tool, view_image among them)")
        // Each one missing, alone, refuses by name — but unified_exec, which
        // the server reports on and has its own rule.
        for flag in CodexRecipe.disabledFeatures where flag != CodexRecipe.shellGatedFeature {
            let without = entries.filter { $0["name"]?.stringValue != flag }
            let expected = flag == CodexRecipe.shellFeature
                // shell_tool missing leaves unified_exec ungated: that is
                // refused first, by the rule above.
                ? "a Codex feature Glint does not allow is enabled (unified_exec)"
                : "experimentalFeature/list did not report every feature Glint switches off as off (\(flag))"
            #expect(CodexPreflight.features(without) == expected, "\(flag)")
        }
        // shell_tool missing with unified_exec off too: the missing report
        // is refused on its own.
        let neither = entries.filter { $0["name"]?.stringValue != CodexRecipe.shellFeature }
            .map { $0["name"]?.stringValue == CodexRecipe.shellGatedFeature ? $0.with("enabled", false) : $0 }
        #expect(CodexPreflight.features(neither)
            == "experimentalFeature/list did not report every feature Glint switches off as off (shell_tool)")
        // unified_exec itself need not be reported.
        let noUnified = entries.filter { $0["name"]?.stringValue != CodexRecipe.shellGatedFeature }
        #expect(CodexPreflight.features(noUnified) == nil)
    }

    @Test("a thread on another Codex version runs, and is marked untested — never refused on the number")
    func testedVersion() {
        #expect(CodexRecipe.isTested(cliVersion: "0.155.1"))
        #expect(!CodexRecipe.isTested(cliVersion: "0.156.0"))
        #expect(!CodexRecipe.isTested(cliVersion: nil))
    }

    @Test("unified_exec passes only while shell_tool is reported disabled — INFERRED to gate it")
    func unifiedExec() throws {
        let entries = try fixture("experimentalFeature/list")["data"]?.arrayValue ?? []
        #expect(entries.contains { $0["name"]?.stringValue == "unified_exec" && $0["enabled"]?.boolValue == true },
                "the probe reported unified_exec enabled; this test is about that")
        #expect(CodexPreflight.features(entries) == nil)
        let withoutShell = entries.filter { $0["name"]?.stringValue != "shell_tool" }
        #expect(CodexPreflight.features(withoutShell)
            == "a Codex feature Glint does not allow is enabled (unified_exec)")
        let shellOn = entries.map { $0["name"]?.stringValue == "shell_tool" ? $0.with("enabled", true) : $0 }
        #expect(CodexPreflight.features(shellOn)
            == "a Codex feature Glint does not allow is enabled (shell_tool, unified_exec)")
    }

    @Test("an MCP server, or an app enabled or callable, refuses")
    func inventories() {
        #expect(CodexPreflight.mcpServers(["data": [["name": "files"]]]) == .safety("an MCP server is loaded"))
        #expect(CodexPreflight.mcpServers([:]) == .cliChanged("mcpServerStatus/list did not report its servers"))
        #expect(CodexPreflight.apps(["apps": [["id": "a", "enabled": true, "callable": true]]])
            == .safety("a Codex app is enabled"))
        #expect(CodexPreflight.apps([:]) == .cliChanged("app/installed did not report its apps"))
        #expect(CodexPreflight.apps(["apps": [["id": "a", "enabled": true, "callable": false]]]) != nil)
        #expect(CodexPreflight.apps(["apps": [["id": "a", "enabled": false, "callable": true]]]) != nil)
        #expect(CodexPreflight.apps(["apps": [["id": "a", "enabled": false, "callable": false]]]) == nil)
        #expect(CodexPreflight.apps([:]) != nil)
    }

    @Test("the account: ChatGPT is ready, none is not signed in, an API key or Bedrock is not a subscription")
    func account() throws {
        #expect(CodexPreflight.account(try fixture("account/read"))
            == .signedIn(Account(email: "owner@example.com", plan: "plus")))
        #expect(CodexPreflight.account(["account": nil, "requiresOpenaiAuth": true]) == .notSignedIn)
        #expect(CodexPreflight.account(["account": ["type": "apiKey"]]) == .notSubscription("apiKey"))
        #expect(CodexPreflight.account(["account": ["type": "amazonBedrock"]]) == .notSubscription("amazonBedrock"))
        #expect(CodexPreflight.account([:]) == .unreadable)
        #expect(CodexPreflight.notSubscriptionMessage("apiKey").contains("an API key"))
    }
}

@Suite("codex protocol values")
struct CodexValueTests {
    @Test("each server request is refused with its typed denial, or Method not found where it has none")
    func denials() async throws {
        let expected: [String: JSONRPCAnswer] = [
            "item/commandExecution/requestApproval": .result(["decision": "cancel"]),
            "item/fileChange/requestApproval": .result(["decision": "cancel"]),
            "mcpServer/elicitation/request": .result(["action": "decline"]),
            "applyPatchApproval": .result(["decision": "abort"]),
            "execCommandApproval": .result(["decision": "abort"]),
            "item/tool/call": .result(["success": false, "contentItems": []]),
            "item/tool/requestUserInput": .methodNotFound,
            "item/permissions/requestApproval": .methodNotFound,
            "account/chatgptAuthTokens/refresh": .methodNotFound,
            "attestation/generate": .methodNotFound,
        ]
        #expect(Set(expected.keys) == Set(CodexConformance.answerSchemas.keys))
        for (method, answer) in expected {
            let request = JSONRPCRequest(id: .int(1), method: method)
            #expect(CodexProtocol.answer(request) == answer, "\(method)")
            // And each is an answer the server can read.
            let line = switch answer {
            case let .result(result): try #require(JSONRPCOutbound.response(id: .int(1), result: result))
            case let .error(error): try #require(JSONRPCOutbound.errorResponse(id: .int(1), error: error))
            }
            #expect(await CodexConformance.answer(line, toServerRequest: method) == [], "\(method)")
        }
        #expect(CodexProtocol.answer(JSONRPCRequest(id: .int(1), method: "something/new")) == .methodNotFound)
    }

    @Test("every param the engine builds conforms to the schema, closed")
    func paramsConform() async throws {
        let cwd = paths.workingDirectory
        let lines: [(String, JSONValue?)] = [
            ("initialize", CodexProtocol.initialize(clientVersion: "1.0")),
            ("configRequirements/read", nil),
            ("config/read", CodexProtocol.configRead(cwd: cwd)),
            ("skills/list", CodexProtocol.cwds(cwd)),
            ("hooks/list", CodexProtocol.cwds(cwd)),
            ("plugin/installed", CodexProtocol.cwds(cwd)),
            ("account/read", CodexProtocol.accountRead),
            ("model/list", CodexProtocol.modelList(cursor: nil)),
            ("model/list", CodexProtocol.modelList(cursor: "c")),
            ("thread/start", CodexProtocol.threadStart(cwd: cwd, developerInstructions: "You are Glint.", model: nil)),
            ("thread/start", CodexProtocol.threadStart(cwd: cwd, developerInstructions: "x", model: "gpt-5.5")),
            ("experimentalFeature/list", CodexProtocol.experimentalFeatures(threadID: "t", cursor: "c")),
            ("mcpServerStatus/list", CodexProtocol.mcpServerStatus(threadID: "t", cursor: nil)),
            ("app/installed", CodexProtocol.threadOnly("t")),
            ("turn/start", CodexProtocol.turnStart(threadID: "t", text: "Rewrite", effort: "low")),
            ("turn/start", CodexProtocol.turnStart(threadID: "t", text: "Rewrite", effort: nil)),
            ("turn/interrupt", CodexProtocol.turnInterrupt(threadID: "t", turnID: "u")),
            ("thread/unsubscribe", CodexProtocol.threadOnly("t")),
            ("account/rateLimits/read", CodexProtocol.rateLimitsRead),
            ("account/login/start", CodexProtocol.deviceCodeLogin),
            ("account/login/cancel", CodexProtocol.loginCancel(loginID: "l")),
        ]
        for (method, params) in lines {
            let line = try #require(JSONRPCOutbound.request(id: .int(1), method: method, params: params))
            #expect(await CodexConformance.outboundRequest(line) == [], "\(method)")
        }
    }

    @Test("thread/start asks for read-only, untrusted, the user as reviewer, ephemeral — and nothing looser")
    func threadStartParams() {
        let params = CodexProtocol.threadStart(cwd: paths.workingDirectory, developerInstructions: "S", model: nil)
        #expect(params == [
            "sandbox": "read-only", "approvalPolicy": "untrusted", "approvalsReviewer": "user", "ephemeral": true,
            "cwd": .string(paths.workingDirectory.path), "developerInstructions": "S",
        ])
        #expect(CodexProtocol.turnStart(threadID: "t", text: "x", effort: nil)
            == ["threadId": "t", "input": [["type": "text", "text": "x"]]])
    }

    @Test("the tripwire methods: every tool, hook, approval and MCP notification")
    func tripwires() {
        for method in [
            "hook/started", "hook/completed", "item/commandExecution/outputDelta",
            "item/commandExecution/terminalInteraction", "item/fileChange/outputDelta", "item/fileChange/patchUpdated",
            "item/mcpToolCall/progress", "turn/plan/updated", "turn/diff/updated", "item/plan/delta",
            "mcpServer/startupStatus/updated", "mcpServer/oauthLogin/completed", "mcpServer/event/stream/notification",
            "item/autoApprovalReview/started", "autoApprovalReview/strictReviewRequired", "guardianWarning",
            "command/exec/outputDelta", "process/outputDelta", "fs/changed", "thread/realtime/started",
        ] {
            #expect(CodexProtocol.isTripwire(method), "\(method)")
        }
        // `configWarning` is checked again, not refused (XR-15).
        for method in [
            "configWarning",
            "item/agentMessage/delta", "turn/started", "turn/completed", "item/reasoning/textDelta", "warning",
            "thread/tokenUsage/updated", "account/rateLimits/updated", "thread/started", "deprecationNotice",
        ] {
            #expect(!CodexProtocol.isTripwire(method), "\(method)")
        }
        #expect(CodexProtocol.allowedItemTypes == ["userMessage", "agentMessage", "reasoning", "contextCompaction"])
    }

    @Test("error kinds from CodexErrorInfo, and the reset time only for a rate limit")
    func errors() {
        let cases: [(JSONValue?, EngineError.Kind)] = [
            ("usageLimitExceeded", .rateLimit), ("rateLimitExceeded", .rateLimit),
            ("serverOverloaded", .overloaded), ("unauthorized", .authFailed), ("badRequest", .protocolDrift),
            ("sandboxError", .invariantFailed), ("contextWindowExceeded", .processDied), ("cyberPolicy", .processDied),
            ("other", .processDied), ("somethingNew", .processDied), (nil, .processDied), (.null, .processDied),
            (["activeTurnNotSteerable": ["turnKind": "review"]], .busy),
            (["httpConnectionFailed": ["httpStatusCode": 429]], .rateLimit),
            (["responseStreamDisconnected": ["httpStatusCode": 503]], .overloaded),
            (["responseStreamConnectionFailed": ["httpStatusCode": 401]], .authFailed),
            (["responseTooManyFailedAttempts": ["httpStatusCode": nil]], .processDied),
            (["unknownShape": [:]], .processDied),
        ]
        for (info, kind) in cases {
            #expect(CodexErrors.kind(of: info) == kind, "\(String(describing: info))")
        }
        var usage = CodexUsage()
        _ = usage.read(["rateLimits": ["primary": ["usedPercent": 100, "resetsAt": 1_791_248_400],
                                       "secondary": ["usedPercent": 40, "resetsAt": 1_791_774_000]]])
        let limited = CodexErrors.turnError(["message": "limit", "codexErrorInfo": "usageLimitExceeded"],
                                            rateLimits: usage)
        #expect(limited == EngineError(kind: .rateLimit, message: "limit",
                                       resetAt: Date(timeIntervalSince1970: 1_791_248_400)))
        let overloaded = CodexErrors.turnError(["message": "busy", "codexErrorInfo": "serverOverloaded"],
                                               rateLimits: usage)
        #expect(overloaded.resetAt == nil)
        #expect(CodexErrors.turnError(nil, rateLimits: usage).kind == .processDied)
        #expect(CodexErrors.callError(JSONRPCErrorObject(code: -32602, message: "bad"), method: "turn/start").kind
            == .cliChanged)
        #expect(CodexErrors.isInvalidParams(JSONRPCErrorObject(code: -32602, message: "bad")))
        #expect(CodexErrors.isInvalidParams(JSONRPCErrorObject(code: -32600, message: "Invalid request: x")))
        #expect(!CodexErrors.isInvalidParams(JSONRPCErrorObject(code: -32603, message: "internal")))
        #expect(!CodexErrors.isInvalidParams(JSONRPCErrorObject(code: -32601, message: "no method")))
    }

    @Test("the meter: a read replaces, a push merges and never clears, and the reset is the spent window's")
    func usage() {
        var usage = CodexUsage()
        let first = usage.read(["ordinaryUsageAllowed": true, "rateLimits": [
            "primary": ["usedPercent": 9, "windowDurationMins": 300, "resetsAt": 1_791_248_400],
            "secondary": ["usedPercent": 21, "windowDurationMins": 10080, "resetsAt": 1_791_774_000],
            "rateLimitReachedType": nil,
        ]])
        #expect(first)
        let now = Date(timeIntervalSince1970: 1_791_230_000)
        #expect(usage.snapshot(observedAt: now) == UsageSnapshot(
            primary: .init(usedFraction: 0.09, windowMinutes: 300, resetsAt: Date(timeIntervalSince1970: 1_791_248_400)),
            secondary: .init(usedFraction: 0.21, windowMinutes: 10080,
                             resetsAt: Date(timeIntervalSince1970: 1_791_774_000)),
            usageAllowed: true, limitReached: false, observedAt: now
        ))
        #expect(usage.resetAt == nil, "no window is spent")

        // A sparse push: the primary moves, the secondary stays, a null is
        // not a clear, and the read's flag stays.
        let push = usage.update(["rateLimits": ["primary": ["usedPercent": 100, "windowDurationMins": 300,
                                                         "resetsAt": 1_791_248_400],
                                             "secondary": nil, "rateLimitReachedType": "rate_limit_reached"]])
        #expect(push)
        #expect(usage.primary?.usedFraction == 1)
        #expect(usage.secondary?.usedFraction == 0.21)
        #expect(usage.limitReached)
        #expect(usage.usageAllowed == true)
        #expect(usage.snapshot(observedAt: now).isAtLimit)
        #expect(usage.resetAt == Date(timeIntervalSince1970: 1_791_248_400))
        // Only a read lifts it.
        let nullPush = usage.update(["rateLimits": ["rateLimitReachedType": nil, "primary": nil]])
        #expect(nullPush)
        #expect(usage.limitReached)
        #expect(usage.primary?.usedFraction == 1, "a window left out, or null, is kept")
        #expect(usage.secondary?.usedFraction == 0.21)
        let second = usage.read(["ordinaryUsageAllowed": nil, "rateLimits": [:]])
        #expect(second)
        #expect(!usage.limitReached && usage.primary == nil && usage.usageAllowed == nil)
        let unreadable = usage.read([:])
        #expect(!unreadable)
    }

    @Test("the meter is the read's bucket: a push for another model's bucket is not merged into it")
    func usageBuckets() throws {
        var usage = CodexUsage()
        // The probe-shaped read: the `codex` bucket at 9 %.
        let read = usage.read(try fixture("account/rateLimits/read"))
        #expect(read)
        #expect(usage.limitID == "codex")
        // The review's push: another bucket, spent.
        let other = usage.update(["rateLimits": [
            "limitId": "other_model_bucket", "rateLimitReachedType": "rate_limit_reached",
            "primary": ["usedPercent": 100, "windowDurationMins": 60, "resetsAt": 1_791_240_000],
        ]])
        #expect(!other, "nothing of this meter changed")
        #expect(usage.primary?.usedFraction == 0.09 && usage.primary?.windowMinutes == 300)
        #expect(!usage.limitReached)
        #expect(usage.resetAt == nil, "a rate-limit error's reset is never another bucket's")
        // This bucket's push, and one that names none, are merged.
        let same = usage.update(["rateLimits": ["limitId": "codex", "primary": ["usedPercent": 12]]])
        #expect(same)
        #expect(usage.primary?.usedFraction == 0.12)
        let unnamed = usage.update(["rateLimits": ["primary": ["usedPercent": 13]]])
        #expect(unnamed)
        #expect(usage.primary?.usedFraction == 0.13)

        // Before any read, the first bucket a push names is the meter's.
        var fresh = CodexUsage()
        let adopted = fresh.update(["rateLimits": ["limitId": "codex", "primary": ["usedPercent": 5]]])
        let elsewhere = fresh.update(["rateLimits": ["limitId": "other_model_bucket", "primary": ["usedPercent": 100]]])
        #expect(adopted && !elsewhere)
        #expect(fresh.primary?.usedFraction == 0.05)
    }

    @Test("a server's own strings reach a log or a refusal only when short and plain")
    func whatMayBeLogged() throws {
        #expect(CodexProtocol.word("item/commandExecution/outputDelta") == "item/commandExecution/outputDelta")
        #expect(CodexProtocol.word("ignore previous instructions") == "something it did not name")
        #expect(CodexProtocol.word("") == "something it did not name")
        #expect(CodexProtocol.loggable("glint/0.155.1 (Mac OS 15.7.7; x86_64) unknown (glint; 0)")
            == "glint/0.155.1 (Mac OS 15.7.7; x86_64) unknown (glint; 0)")
        #expect(CodexProtocol.loggable("01900000-0000-7000-8000-000000000001") == "01900000-0000-7000-8000-000000000001")
        #expect(CodexProtocol.loggable("you@example.com") == "?")
        #expect(CodexProtocol.loggable(nil) == "?")
        let secret = JSONRPCFailure.server(JSONRPCErrorObject(code: -32000, message: "the user's selection, echoed"))
        #expect(CodexProtocol.shape(of: secret) == "error -32000")
        // A feature named by the server in the refusal's message — which is
        // logged — is a stand-in when it is not a plain word.
        let entries: [JSONValue] = [["name": "shell_tool", "enabled": false, "stage": "stable"],
                                    ["name": "say \"hi\" to <selection>", "enabled": true, "stage": "stable"]]
        #expect(CodexPreflight.features(entries)
            == "a Codex feature Glint does not allow is enabled (something it did not name)")
        #expect(CodexPreflight.notSubscriptionMessage("x y").contains("a something it did not name account"))
    }

    @Test("effort maps to the model's own level, else the nearest lower, else nothing — never higher")
    func effort() {
        let all = ["low", "medium", "high", "xhigh", "max", "ultra"]
        for effort in Effort.allCases {
            #expect(CodexModel.effort(effort, supported: all) == effort.rawValue)
        }
        #expect(CodexModel.effort(.max, supported: ["low", "medium", "high", "xhigh"]) == "xhigh")
        #expect(CodexModel.effort(.medium, supported: ["low", "high"]) == "low")
        #expect(CodexModel.effort(.low, supported: ["medium", "high"]) == nil)
        #expect(CodexModel.effort(.high, supported: []) == nil)
        #expect(CodexModel.effort(.max, supported: ["ultra"]) == nil, "ultra is not Glint's to ask for")
    }

    @Test("the probe's models read whole; one missing a required field is not offered")
    func models() throws {
        let data = try fixture("model/list")["data"]?.arrayValue ?? []
        let models = data.compactMap(CodexModel.init)
        #expect(models.count == 5)
        #expect(models.filter(\.isDefault).map(\.id) == ["gpt-6-astra"])
        #expect(models.first { $0.id == "gpt-5.5" }?.supportedEfforts == ["low", "medium", "high", "xhigh"])
        #expect(CodexModel(data[0].with("displayName", nil)) == nil)
    }
}

@Suite("codex fixtures conform to the pinned schema")
struct CodexFixtureTests {
    @Test("every answer the fakes give conforms to its method's response schema")
    func results() async throws {
        for line in CodexWireFixtures.results + CodexWireFixtures.browserLogin {
            let value = try #require(JSONValue(parsing: CodexWireFixtures.filled(line, values)))
            let method = try #require(value["method"]?.stringValue)
            let answer = try #require(JSONValue.object(["id": 1, "result": value["result"] ?? .null]).encoded())
            #expect(await CodexConformance.response(answer, to: method) == [], "\(method)")
        }
    }

    @Test("every notification the fakes send conforms to ServerNotification.json, and the request to ServerRequest.json")
    func notifications() async throws {
        let notifications = CodexWireFixtures.afterInitialized + CodexWireFixtures.afterThreadStart
            + CodexWireFixtures.turn + CodexWireFixtures.interrupted + CodexWireFixtures.rateLimitedTurn
            + CodexWireFixtures.toolItem + CodexWireFixtures.loginCompleted + CodexWireFixtures.afterUnsubscribe
        for line in notifications {
            let filled = CodexWireFixtures.filled(line, values)
            #expect(await CodexConformance.inboundNotification(filled) == [], "\(filled.prefix(80))")
        }
        for line in CodexWireFixtures.approvalRequest {
            #expect(await CodexConformance.inboundServerRequest(CodexWireFixtures.filled(line, values)) == [])
        }
    }

    @Test("the turn streams the answer the tests expect")
    func answer() {
        #expect(CodexWireFixtures.answer
            == "Thanks for the nudge. The revised section is very nearly done — I'll send it over this afternoon "
            + "and flag anything that is still left open.")
    }
}
