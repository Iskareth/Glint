//  CodexPreflightActTests.swift — the act profile of the one pre-flight (the
//  ChatGPT act build plan's X0.4), as values.
//
//  The passing transcript is `Tools/fixtures/codex-act-preflight.json`:
//  what `Tools/fake-codex-act.py` answers in its default scenario to an act
//  spawned with Glint's own `-c` flags and read mode's `config.toml`,
//  scrubbed to names and keys. Each row of X0.4's table then fails alone.
//  Read mode's checks (`CodexPreflightTests`) are untouched; nothing here
//  executes anything.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

enum CodexActPreflightFixture {
    static let url = LocalCaptures.fixturesDirectory.appending(path: "codex-act-preflight.json")
    static let paths = CodexRecipe.Paths(support: URL(fileURLWithPath: "/tmp/glint-act-preflight", isDirectory: true))
    static let slot = URL(fileURLWithPath: "/tmp/glint-act-0-config", isDirectory: true)

    static func raw() throws -> JSONValue {
        var text = try String(contentsOf: url, encoding: .utf8)
        let values = [
            "{{CONFIG_FILE}}": paths.configFile.path, "{{CODEX_HOME}}": paths.codexHome.path,
            "{{CWD}}": paths.workingDirectory.path, "{{SLOT}}": slot.path, "{{THREAD_ID}}": "thread-1",
        ]
        for (name, value) in values { text = text.replacingOccurrences(of: name, with: value) }
        guard let value = JSONValue(parsing: text) else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }

    static func answer(_ method: String) throws -> JSONValue {
        try #require(raw()["answers"]?[method])
    }

    static func answers() throws -> CodexPreflight.ActAnswers {
        let all = try #require(raw()["answers"])
        func member(_ name: String) throws -> JSONValue { try #require(all[name]) }
        return try CodexPreflight.ActAnswers(
            initialize: member("initialize"), requirements: member("configRequirements/read"),
            config: member("config/read"), skills: member("skills/list"), hooks: member("hooks/list"),
            plugins: member("plugin/installed"), account: member("account/read"), threadStart: member("thread/start"),
            features: #require(member("experimentalFeature/list").arrayValue),
            servers: #require(member("mcpServerStatus/list").arrayValue)
        )
    }

    static var expectations: CodexPreflight.ActExpectations { .init(slot: slot) }

    static func setting(rules: CodexPreflight.FeatureRules = CodexPreflight.actFeatureRules(),
                        skills: Set<String> = Set(CodexRecipe.disabledSkills)) -> CodexPreflight.ActSetting
    {
        CodexPreflight.ActSetting(paths: paths, expectations: expectations, rules: rules, switchedOffSkills: skills)
    }

    static func run() throws -> CodexActPreflightOutcome {
        try run { _ in }
    }

    static func run(_ edit: (inout CodexPreflight.ActAnswers) -> Void,
                    setting: CodexPreflight.ActSetting = setting()) throws -> CodexActPreflightOutcome
    {
        var answers = try answers()
        edit(&answers)
        return CodexPreflight.act(answers, setting: setting)
    }

    /// The session-flag layer of the config answer, edited.
    static func editingSession(_ config: JSONValue, _ edit: (JSONValue) -> JSONValue) -> JSONValue {
        guard case var .array(layers)? = config["layers"] else { return config }
        for index in layers.indices where layers[index]["name"]?["type"] == "sessionFlags" {
            layers[index] = layers[index].editing(["config"], edit)
        }
        return config.with("layers", .array(layers))
    }

    /// The `codex_apps` entry of the listing, edited.
    static func editingApps(_ servers: [JSONValue], _ edit: (JSONValue) -> JSONValue) -> [JSONValue] {
        servers.map { $0["name"] == "codex_apps" ? edit($0) : $0 }
    }

    static func feature(_ name: String, enabled: Bool, stage: String = "stable",
                        defaultEnabled: Bool = true) -> JSONValue
    {
        ["name": .string(name), "enabled": .bool(enabled), "stage": .string(stage),
         "defaultEnabled": .bool(defaultEnabled)]
    }
}

private func refused(_ outcome: CodexActPreflightOutcome) -> CodexStop? {
    if case let .refuse(stop) = outcome { return stop }
    return nil
}

private func passed(_ outcome: CodexActPreflightOutcome) -> CodexPreflight.ActPass? {
    if case let .pass(pass) = outcome { return pass }
    return nil
}

@Suite("codex act pre-flight")
struct CodexPreflightActTests {
    typealias Fixture = CodexActPreflightFixture

    // MARK: - The passing transcript

    @Test("the act fake's default answers pass, freezing the catalogue, the plan and the thread")
    func theFakePasses() throws {
        let outcome = try Fixture.run()
        let pass = try #require(passed(outcome), "\(outcome)")
        #expect(pass.plan == .personal)
        #expect(pass.thread.id == "thread-1")
        #expect(pass.thread.cliVersion == "0.172.0")
        #expect(pass.catalogue.connections == ["Linear", "Notion", "Slack"])
        #expect(pass.catalogue.tools.count == 11)
        #expect(pass.catalogue.contains(connector: "Linear", tool: "linear_create_issue"))
        #expect(!pass.catalogue.contains(connector: "Notion", tool: "linear_create_issue"))
        #expect(!pass.catalogue.contains(connector: "Jira", tool: "jira_create_issue"))
        let save = try #require(pass.catalogue.tool(named: "linear.save_issue"))
        #expect(save.destructiveHint == true && save.annotationsSayWrite)
        #expect(save.inputKeys.contains("title") && save.inputKeys.count == 32)
        let search = try #require(pass.catalogue.tool(named: "linear_search_issues"))
        #expect(search.readOnlyHint == true && !search.annotationsSayWrite)
        #expect(pass.catalogue.tools.values.allSatisfy { !$0.declaresFileParameter })
        #expect(pass.catalogue.resources == 0 && pass.catalogue.resourceTemplates == 0)
        #expect(pass.features.keptAtDefault.isEmpty)
    }

    @Test("the act's initialize is read mode's: experimentalApi off, and CODEX_HOME must be Glint's")
    func initialize() throws {
        #expect(CodexProtocol.initialize(clientVersion: "1")["capabilities"]?["experimentalApi"] == false)
        let outcome = try Fixture.run { $0.initialize = $0.initialize.with("codexHome", "/Users/tester/.codex") }
        #expect(refused(outcome) == .safety("Codex is not using Glint's own CODEX_HOME"))
    }

    @Test("any managed requirement refuses")
    func managed() throws {
        let outcome = try Fixture.run { $0.requirements = ["requirements": ["allowedApprovalPolicies": ["never"]]] }
        guard case .managed? = refused(outcome) else {
            Issue.record("a managed requirement did not refuse as managed: \(outcome)")
            return
        }
    }

    // MARK: - config/read

    @Test("every -c key is one the pre-flight checks: each changed, dropped or added alone refuses")
    func everySessionFlagIsChecked() throws {
        let config = try Fixture.answer("config/read")
        #expect(CodexPreflight.config(config, configFile: Fixture.paths.configFile, profile: .act(Fixture.expectations))
            == nil)
        for flag in CodexRecipe.actSessionFlags(slot: Fixture.slot) {
            let other: JSONValue = switch flag.value {
            case let .bool(value): .bool(!value)
            case .string: .string("something-else")
            case .namespaces: .array(["mcp__codex_apps__other"])
            }
            let changed = Fixture.editingSession(config) { CodexPreflightActTests.setting($0, flag.key, other) }
            #expect(CodexPreflight.actConfig(changed, configFile: Fixture.paths.configFile,
                                             expectations: Fixture.expectations) != nil, "changed \(flag.key)")
            let dropped = Fixture.editingSession(config) { CodexPreflightActTests.setting($0, flag.key, nil) }
            #expect(CodexPreflight.actConfig(dropped, configFile: Fixture.paths.configFile,
                                             expectations: Fixture.expectations) != nil, "dropped \(flag.key)")
        }
        let added = Fixture.editingSession(config) { $0.with("model_provider", "elsewhere") }
        #expect(CodexPreflight.actConfig(added, configFile: Fixture.paths.configFile, expectations: Fixture.expectations)
            == .safety("the session-flag layer holds 1 settings Glint did not pass"))
        // Read mode refuses any session flag at all.
        #expect(CodexPreflight.config(config, configFile: Fixture.paths.configFile, profile: .read) != nil)
    }

    @Test("a folder flag is compared as a folder, not as text")
    func folderFlags() throws {
        let config = try Fixture.answer("config/read")
        let slash = Fixture.editingSession(config) {
            $0.with("sqlite_home", .string(Fixture.slot.path + "/./sqlite/"))
        }
        #expect(CodexPreflight.actConfig(slash, configFile: Fixture.paths.configFile, expectations: Fixture.expectations)
            == nil)
    }

    @Test("no session-flag layer, a managed or project layer, or another user file refuses")
    func layers() throws {
        let config = try Fixture.answer("config/read")
        let layers = try #require(config["layers"]?.arrayValue)
        let without = config.with("layers", .array(layers.filter { $0["name"]?["type"] != "sessionFlags" }))
        #expect(refused(try Fixture.run { $0.config = without }) == .safety("the act's session flags are not a config layer"))
        let managed = config.with("layers", .array(layers + [["name": ["type": "mdm"], "config": [:]]]))
        guard case .managed? = refused(try Fixture.run { $0.config = managed }) else {
            Issue.record("a managed layer did not refuse as managed")
            return
        }
        let project = config.with("layers", .array(layers + [["name": ["type": "project"], "config": [:]]]))
        #expect(refused(try Fixture.run { $0.config = project }) == .safety("a project config layer is loaded"))
        let other = config.with("layers", .array(layers.map {
            $0["name"]?["type"] == "user" ? $0.editing(["name"]) { $0.with("file", "/Users/tester/.codex/config.toml") } : $0
        }))
        #expect(refused(try Fixture.run { $0.config = other }) == .safety("a user config other than Glint's is loaded"))
        let web = config.editing(["config"]) { $0.with("web_search", "live") }
        #expect(refused(try Fixture.run { $0.config = web }) == .safety("web search is not disabled"))
        let server = config.editing(["config"]) { $0.with("mcp_servers", ["files": ["command": "x"]]) }
        #expect(refused(try Fixture.run { $0.config = server }) == .safety("an MCP server is configured"))
        let origin = config.editing(["origins"]) { $0.with("model", ["name": ["type": "system"]]) }
        #expect(refused(try Fixture.run { $0.config = origin })
            == .safety("a setting in effect comes from neither Glint's config.toml nor the act's flags"))
    }

    @Test("apps with a second key refuses, counted and never read; _default must be prompt, reviewed by the user")
    func apps() throws {
        let config = try Fixture.answer("config/read")
        let planted = "connector-planted-key"
        let second = config.editing(["config"]) {
            $0.editing(["apps"]) { $0.with(planted, ["approval_mode": "approve"]) }
        }
        let stop = try #require(refused(try Fixture.run { $0.config = second }))
        #expect(stop == .safety("the apps config holds 2 keys, not exactly the default"))
        #expect(!stop.reason.contains(planted))
        let auto = config.editing(["config"]) {
            $0.editing(["apps", "_default"]) { $0.with("default_tools_approval_mode", "auto") }
        }
        #expect(refused(try Fixture.run { $0.config = auto })
            == .safety("the default app policy is not prompt mode reviewed by the user"))
        // `config/read.apps` is experimental and may be absent: then only
        // `apps._default.` origins may be in effect.
        let absent = config.editing(["config"]) { $0.with("apps", nil) }
        #expect(passed(try Fixture.run { $0.config = absent }) != nil)
        let origin = absent.editing(["origins"]) {
            $0.with("apps.\(planted).approval_mode", ["name": ["type": "sessionFlags"]])
        }
        let originStop = try #require(refused(try Fixture.run { $0.config = origin }))
        #expect(originStop == .safety("1 apps settings other than the default are in effect"))
        #expect(!originStop.reason.contains(planted))
    }

    @Test("the top-level reviewer must be the user, and the model's request_user_input tool off")
    func reviewerAndRequestUserInput() throws {
        let config = try Fixture.answer("config/read")
        let reviewer = config.editing(["config"]) { $0.with("approvals_reviewer", "auto_review") }
        #expect(refused(try Fixture.run { $0.config = reviewer })
            == .safety("the top-level approvals reviewer is not the user"))
        let tool = config.editing(["config"]) {
            $0.editing(["tools", "experimental_request_user_input"]) { $0.with("enabled", true) }
        }
        #expect(refused(try Fixture.run { $0.config = tool })
            == .safety("the model's own request_user_input tool is not off"))
    }

    // MARK: - Skills, hooks, plugins, the account, the thread

    @Test("skills, hooks and plugins: none; a bundled skill the list predates is learnable")
    func inventories() throws {
        let skills = try Fixture.answer("skills/list")
        let user = skills.editingFirst(["data", "skills"]) { _ in
            ["name": "my-notes", "enabled": true, "scope": "user", "path": "/Users/someone/.agents/skills/my-notes/SKILL.md"]
        }
        #expect(refused(try Fixture.run { $0.skills = user }) == .cliChanged("a Codex skill is enabled"))
        let bundled = skills.editingFirst(["data", "skills"]) { _ in
            ["name": "create-statusline", "enabled": true, "scope": "system",
             "path": .string(Fixture.paths.codexHome.appendingPathComponent("skills/.system/create-statusline/SKILL.md").path)]
        }
        #expect(try Fixture.run { $0.skills = bundled } == .learnable(CodexLearned(skills: ["create-statusline"])))
        let hooks = try Fixture.answer("hooks/list").editingFirst(["data"]) { $0.with("hooks", [["event": "x"]]) }
        #expect(refused(try Fixture.run { $0.hooks = hooks }) == .safety("a Codex hook is configured"))
        let plugins: JSONValue = ["marketplaces": [["plugins": [["installed": true, "enabled": true]]]]]
        #expect(refused(try Fixture.run { $0.plugins = plugins }) == .safety("a Codex plugin is installed"))
    }

    @Test("the account must be ChatGPT's; its plan is read here and nowhere else")
    func account() throws {
        #expect(refused(try Fixture.run { $0.account = ["account": .null] })
            == .safety("Codex is not signed in to ChatGPT"))
        #expect(refused(try Fixture.run { $0.account = ["account": ["type": "apiKey"]] })
            == .safety("Codex is signed in without a ChatGPT subscription (apiKey)"))
        #expect(refused(try Fixture.run { $0.account = [:] }) == .cliChanged("account/read did not report the account"))
        for (plan, expected) in [("plus", CodexActPlan.personal), ("business", .workspace), ("brand-new", .workspace)] {
            let outcome = try Fixture.run { $0.account = ["account": ["type": "chatgpt", "planType": .string(plan)]] }
            #expect(passed(outcome)?.plan == expected, "\(plan)")
        }
        let none = try Fixture.run { $0.account = ["account": ["type": "chatgpt"]] }
        #expect(passed(none)?.plan == .workspace)
    }

    @Test("the thread is read mode's: read-only, untrusted, reviewed by the user, ephemeral, no path, Glint's folder")
    func thread() throws {
        let start = try Fixture.answer("thread/start")
        let writable = start.with("sandbox", ["type": "workspaceWrite"])
        #expect(refused(try Fixture.run { $0.threadStart = writable }) == .safety("the thread's sandbox is not read-only"))
        let kept = start.editing(["thread"]) { $0.with("ephemeral", false) }
        #expect(refused(try Fixture.run { $0.threadStart = kept }) == .safety("the thread is not ephemeral"))
        let path = start.editing(["thread"]) { $0.with("path", "/tmp/x.jsonl") }
        #expect(refused(try Fixture.run { $0.threadStart = path }) == .safety("the thread has a path on disk"))
        let reviewer = start.with("approvalsReviewer", "auto_review")
        #expect(refused(try Fixture.run { $0.threadStart = reviewer })
            == .safety("the thread's approvals are reviewed by something other than Glint"))
    }

    // MARK: - Features

    @Test("apps on is the act's; a newer switch-off reported on, or apps reported off, refuses")
    func features() throws {
        let entries = try Fixture.answers().features
        let voice = entries.map { $0["name"] == "in_app_voice" ? Fixture.feature("in_app_voice", enabled: true) : $0 }
        #expect(refused(try Fixture.run { $0.features = voice })
            == .cliChanged(CodexPreflight.notAllowed(["in_app_voice"])))
        let off = entries.map { $0["name"] == "apps" ? Fixture.feature("apps", enabled: false) : $0 }
        #expect(refused(try Fixture.run { $0.features = off })
            == .cliChanged("experimentalFeature/list did not report apps on"))
        // Read mode's rules refuse the act's `apps`.
        #expect(CodexPreflight.featureCheck(entries, rules: .read()).outcome
            == .refused(CodexPreflight.notAllowed(["apps"])))
    }

    @Test("a new default-on flag is learned off for the version, never refused; an act word is kept at default")
    func learnable() throws {
        let entries = try Fixture.answers().features
        let daybreak = entries + [Fixture.feature("cli_daybreak", enabled: true)]
        #expect(try Fixture.run { $0.features = daybreak } == .learnable(CodexLearned(features: ["cli_daybreak"])))
        let catalog = entries + [Fixture.feature("mcp_eager_catalog", enabled: true)]
        let pass = try #require(passed(try Fixture.run { $0.features = catalog }))
        #expect(pass.features.keptAtDefault == ["mcp_eager_catalog"])
    }

    @Test("a learned flag still reported on after the respawn refuses, and is not learnable again")
    func learnedStillOn() throws {
        let entries = try Fixture.answers().features + [Fixture.feature("cli_daybreak", enabled: true)]
        let learned = CodexLearned(features: ["cli_daybreak"])
        let rules = CodexPreflight.actFeatureRules(forVersion: learned, written: learned)
        let outcome = try Fixture.run({ $0.features = entries }, setting: Fixture.setting(rules: rules))
        #expect(refused(outcome) == .cliChanged(CodexPreflight.notAllowed(["cli_daybreak"])))
        // Reported off, as the learned config says: it passes.
        let off = try Fixture.answers().features + [Fixture.feature("cli_daybreak", enabled: false)]
        #expect(passed(try Fixture.run({ $0.features = off }, setting: Fixture.setting(rules: rules))) != nil)
        // And it must be reported: a learned flag the server stopped listing
        // while Glint's config still switches it off is not "off".
        #expect(rules.reportedOff.contains("cli_daybreak"))
    }

    @Test("the two reviewed MCP flags are allowed on although read mode learned them off")
    func reviewedFlags() throws {
        let learned = CodexLearned(features: CodexRecipe.actSwitchedOnFeatures)
        let rules = CodexPreflight.actFeatureRules(forVersion: learned, written: learned,
                                                   everSwitchedOff: Set(CodexRecipe.actSwitchedOnFeatures))
        let entries = try Fixture.answers().features
            + CodexRecipe.actSwitchedOnFeatures.map { Fixture.feature($0, enabled: true) }
        #expect(passed(try Fixture.run({ $0.features = entries }, setting: Fixture.setting(rules: rules))) != nil)
        #expect(rules.allowed.isSuperset(of: Set(CodexRecipe.actSwitchedOnFeatures + ["apps"])))
        #expect(!rules.reportedOff.contains("apps"))
        #expect(rules.profile == .act)
    }

    @Test("a flag the act switches off that turned permanent refuses")
    func permanent() throws {
        let entries = try Fixture.answers().features.map {
            $0["name"] == "daemon_auto_start"
                ? Fixture.feature("daemon_auto_start", enabled: true, stage: "removed") : $0
        }
        let stop = try #require(refused(try Fixture.run { $0.features = entries }))
        #expect(stop.reason.contains("daemon_auto_start"))
    }

    // MARK: - The catalogue

    @Test("a tool without a connector id refuses the pre-flight as a must-stop, never a drop")
    func aToolWithoutAConnectorIdRefuses() throws {
        let outcome = try Fixture.run {
            $0.servers = Fixture.editingApps($0.servers) {
                $0.editing(["tools", "notion_fetch", "_meta"]) { $0.with(CodexActWire.ToolMeta.connectorID, nil) }
            }
        }
        #expect(outcome == .mustStop(.connectorlessTool))
        // A tool with an id and no name: its app is left out (decision A's
        // rule 1), never offered, and the act's start goes on without it.
        let nameless = try Fixture.run {
            $0.servers = Fixture.editingApps($0.servers) {
                $0.editing(["tools", "notion_fetch", "_meta"]) { $0.with(CodexActWire.ToolMeta.connectorName, nil) }
            }
        }
        let pass = try #require(passed(nameless), "\(nameless)")
        #expect(pass.catalogue.connections == ["Linear", "Slack"])
        #expect(pass.catalogue.tool(named: "notion_fetch") == nil)
        #expect(pass.apps.direct.list?.namespaces == ["mcp__codex_apps__linear", "mcp__codex_apps__slack"])
        let empty = try Fixture.run {
            $0.servers = Fixture.editingApps($0.servers) {
                $0.editing(["tools", "notion_fetch", "_meta"]) { $0.with(CodexActWire.ToolMeta.connectorID, "") }
            }
        }
        #expect(empty == .mustStop(.connectorlessTool))
    }

    @Test("listed resources are counted and do not refuse; none is read")
    func listedResourcesAreCountedAndDoNotRefuse() throws {
        let resources = JSONValue.array((0 ..< 22).map { _ in ["uri": "{{URL}}", "name": "r"] })
        let outcome = try Fixture.run {
            $0.servers = Fixture.editingApps($0.servers) { $0.with("resources", resources) }
        }
        let pass = try #require(passed(outcome))
        #expect(pass.catalogue.resources == 22 && pass.catalogue.resourceTemplates == 0)
    }

    @Test("exactly ChatGPT's apps, connected, with their tools listed")
    func servers() throws {
        let extra = try Fixture.run { $0.servers += [["name": "rogue", "tools": [:], "resources": [], "resourceTemplates": []]] }
        #expect(refused(extra) == .safety("the MCP servers are not exactly ChatGPT's apps (2 listed)"))
        #expect(refused(try Fixture.run { $0.servers = [] })
            == .safety("the MCP servers are not exactly ChatGPT's apps (0 listed)"))
        let renamed = try Fixture.run { $0.servers = Fixture.editingApps($0.servers) { $0.with("name", "codex") } }
        #expect(refused(renamed) != nil)
        let failed = try Fixture.run { $0.servers = Fixture.editingApps($0.servers) { $0.with("runtimeStatus", "failed") } }
        #expect(refused(failed) == .safety("ChatGPT's apps are not connected"))
        let connected = try Fixture.run {
            $0.servers = Fixture.editingApps($0.servers) { $0.with("runtimeStatus", "connected") }
        }
        #expect(passed(connected) != nil)
        let error = try Fixture.run { $0.servers = Fixture.editingApps($0.servers) { $0.with("toolsError", "x") } }
        #expect(refused(error) == .safety("ChatGPT's apps did not list their tools"))
    }

    @Test("a tool declaring a file parameter is kept and marked, by either marker")
    func fileParameterTools() throws {
        let outcome = try Fixture.run {
            $0.servers = Fixture.editingApps($0.servers) {
                $0.editing(["tools", "linear_create_issue"]) {
                    $0.editing(["_meta"]) { $0.with(CodexActWire.FileParams.metaKey, ["description"]) }
                }.editing(["tools", "notion_append", "inputSchema", "properties", "text"]) {
                    $0.with("description", .string("  " + CodexActWire.FileParams.descriptionMarker + ". More."))
                }
            }
        }
        let pass = try #require(passed(outcome))
        #expect(pass.catalogue.tool(named: "linear_create_issue")?.fileParams == ["description"])
        #expect(pass.catalogue.tool(named: "notion_append")?.fileParams == ["text"])
        #expect(pass.catalogue.tools.count == 11, "a file-parameter tool was dropped")
        // A marker Glint cannot read marks every input key.
        let unreadable = CodexPreflight.fileParams(meta: [CodexActWire.FileParams.metaKey: ["x": 1]],
                                                   properties: ["a": [:], "b": [:]])
        #expect(unreadable == ["a", "b"])
    }

    @Test("ids are dropped at decode: the frozen catalogue holds names, hints and keys only")
    func idsAreDropped() throws {
        let raw = try Fixture.answers().servers.map {
            $0.editing(["tools"]) { tools in
                .object((tools.objectValue ?? [:]).mapValues { tool in
                    let app = tool["_meta"]?["connector_name"]?.stringValue ?? "x"
                    return tool.editing(["_meta"]) {
                        $0.with(CodexActWire.ToolMeta.connectorID, .string("connector_planted9" + app))
                            .with("link_id", .string("link_planted9" + app))
                    }
                })
            }
        }
        let pass = try #require(passed(try Fixture.run { $0.servers = raw }))
        #expect(pass.catalogue.connections == ["Linear", "Notion", "Slack"])
        for held in [String(describing: pass.catalogue), String(describing: pass.apps)] {
            #expect(!held.contains("planted9"))
            #expect(!held.contains("://"))
        }
    }

    @Test("a changed toolListMeta is a changed catalogue; the meta itself is never kept")
    func toolListMeta() throws {
        let meta: JSONValue = ["etag": "planted-etag-1"]
        let outcome = try Fixture.run {
            $0.servers = Fixture.editingApps($0.servers) { $0.with(CodexActWire.CatalogueSignal.toolListMeta, meta) }
        }
        let catalogue = try #require(passed(outcome)).catalogue
        #expect(catalogue.toolListMetaDigest?.count == 64)
        #expect(!String(describing: catalogue).contains("planted-etag-1"))
        #expect(!catalogue.metaChanged(in: [CodexActWire.CatalogueSignal.toolListMeta: meta]))
        #expect(catalogue.metaChanged(in: [CodexActWire.CatalogueSignal.toolListMeta: ["etag": "2"]]))
        #expect(catalogue.metaChanged(in: [:]))
    }

    @Test("annotations only tighten (D15)")
    func annotations() {
        #expect(CodexActCatalogue.annotationsSayWrite(readOnlyHint: false, destructiveHint: nil))
        #expect(CodexActCatalogue.annotationsSayWrite(readOnlyHint: true, destructiveHint: true))
        #expect(!CodexActCatalogue.annotationsSayWrite(readOnlyHint: nil, destructiveHint: nil))
        #expect(!CodexActCatalogue.annotationsSayWrite(readOnlyHint: true, destructiveHint: false))
        let tool = CodexActCatalogue.Tool(name: "list_x", connection: "Linear", readOnlyHint: false,
                                          destructiveHint: nil, inputKeys: [], fileParams: [])
        #expect(tool.kind(byName: .read) == .write)
        let plain = CodexActCatalogue.Tool(name: "list_x", connection: "Linear", readOnlyHint: nil,
                                           destructiveHint: nil, inputKeys: [], fileParams: [])
        #expect(plain.kind(byName: .read) == .read)
        #expect(plain.kind(byName: .write) == .write)
    }

    @Test("the act's listing asks for the full inventory, so resources can be counted")
    func listingParams() {
        #expect(CodexProtocol.actMcpServerStatus(threadID: "t", cursor: nil) == ["threadId": "t", "detail": "full"])
        #expect(CodexProtocol.actMcpServerStatus(threadID: "t", cursor: "c")["cursor"] == "c")
    }

    @Test("the fixture is scrubbed: no address, account, id shape or home path")
    func theFixtureIsScrubbed() throws {
        let text = try String(contentsOf: Fixture.url, encoding: .utf8)
        #expect(!text.contains("://"))
        #expect(!text.contains("@"))
        #expect(!text.contains("/Users/"))
        #expect(text.range(of: "[0-9A-Fa-f]{12,}", options: .regularExpression) == nil)
        #expect(text.range(of: "(connector|link|acct|asdk|page|team|issue)_[A-Za-z0-9]*[0-9]",
                           options: .regularExpression) == nil)
    }

    /// `value` with the dotted `key` set (or removed, for `nil`).
    static func setting(_ value: JSONValue, _ key: String, _ new: JSONValue?) -> JSONValue {
        let parts = key.split(separator: ".").map(String.init)
        func set(_ node: JSONValue, _ path: ArraySlice<String>) -> JSONValue {
            guard let first = path.first else { return new ?? .null }
            guard case var .object(members) = node else { return node }
            if path.count == 1 {
                members[first] = new
            } else {
                members[first] = set(members[first] ?? .object([:]), path.dropFirst())
            }
            return .object(members)
        }
        return set(value, parts[...])
    }
}

@Suite("codex act plan")
struct CodexActPlanTests {
    @Test("exactly free, go, plus, pro and prolite are personal; every other plan the schema names is a workspace")
    func theSplitIsExhaustive() throws {
        let schema = try CodexActSchema.file("v2/GetAccountResponse.json")
        let plans = (schema["definitions"]?["PlanType"]?["enum"]?.arrayValue ?? []).compactMap(\.stringValue)
        #expect(plans.count >= 20, "the schema's plans were not read")
        #expect(CodexActPlan.personalPlans.isSubset(of: Set(plans)))
        for plan in plans {
            #expect(CodexActPlan.of(planType: plan)
                == (CodexActPlan.personalPlans.contains(plan) ? .personal : .workspace), "\(plan)")
        }
        #expect(CodexActPlan.of(planType: "promax") == .workspace)
    }

    @Test("an unknown plan, a new value or none at all is a workspace (XA-7)")
    func anUnknownPlanIsAWorkspace() {
        for plan in ["unknown", "team", "ent27", "PLUS", " plus", "", "plus-2027"] {
            #expect(CodexActPlan.of(planType: plan) == .workspace, "\(plan)")
        }
        #expect(CodexActPlan.of(planType: nil) == .workspace)
    }
}
