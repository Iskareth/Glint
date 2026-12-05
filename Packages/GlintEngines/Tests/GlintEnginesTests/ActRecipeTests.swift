//  ActRecipeTests.swift — the act recipe, flag for flag (M8 design §0.1).
//
//  Written against the design as the act-mode threat-model review amended it
//  (S1, S2, S17, P5, P13). **The lead's F7 and L4 runs confirm it flag for
//  flag before it merges** (P1); when they are in ENGINES §4e, these tests are
//  checked against them — `theActArgvIsTheRecipe` the way
//  `theSpawnIsTheRecipeTheLiveRunUsed` is for Read mode.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

enum ActTestTargets {
    static let linearInput: JSONValue = ["description": "description", "team": "ENG", "title": "title"]

    /// Linear as production binds it: the lists are what the fake
    /// discovery's `init` lists besides it (`ActBindingTargetTests
    /// .theConnectFlowsListsReachTheFirstSpawn`, PROCESS-1).
    static func linear(otherServers: [String] = ["claude.ai Notion", "claude.ai Slack", "claude.ai Gmail"],
                       otherTools: [String] = ["mcp__claude_ai_Linear__list_issues",
                                               "mcp__claude_ai_Linear__save_comment"]) -> ActTarget
    {
        // A test fixture: valid by construction.
        // swiftlint:disable:next force_try
        try! ActTarget(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                       constantInput: linearInput,
                       modelFilled: [ActFieldPath(key: "title"), ActFieldPath(key: "description")],
                       otherServers: otherServers, otherTools: otherTools)
    }

    static func notion() -> ActTarget {
        // swiftlint:disable:next force_try
        try! ActTarget(serverName: "claude.ai Notion", toolName: "mcp__claude_ai_Notion__notion-create-pages",
                       constantInput: ["content": "content", "creation_mode": "draft"],
                       modelFilled: [ActFieldPath(key: "content")])
    }

    static func slack() -> ActTarget {
        // swiftlint:disable:next force_try
        try! ActTarget(serverName: "claude.ai Slack", toolName: "mcp__claude_ai_Slack__slack_send_message_draft",
                       constantInput: ["channel_id": "C0FIXTURE", "message": "message"],
                       modelFilled: [ActFieldPath(key: "message")])
    }

    /// A connector whose vendor publishes no MCP endpoint Glint knows: its
    /// acts run on the wildcard.
    static func asana() -> ActTarget {
        // swiftlint:disable:next force_try
        try! ActTarget(serverName: "claude.ai Asana", toolName: "mcp__claude_ai_Asana__create_task",
                       constantInput: linearInput,
                       modelFilled: [ActFieldPath(key: "title"), ActFieldPath(key: "description")])
    }

    static let paths = ActRecipe.Paths(temporary: URL(fileURLWithPath: "/private/var/folders/xx/T", isDirectory: true),
                                       slot: 0)
}

@Suite("The act recipe")
struct ActRecipeTests {
    static let paths = ActTestTargets.paths

    /// ENGINES §3.12's argv for an act, in its order.
    @Test func theActArgvIsTheRecipe() {
        let arguments = ActRecipe.arguments(.act(ActTestTargets.linear()), paths: Self.paths)
        #expect(arguments == [
            "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--model", "haiku", "--effort", "low", "--no-session-persistence",
            "--tools", "", "--setting-sources", "", "--restricted",
            "--permission-mode", "default", "--permission-prompt-tool", "stdio", "--no-chrome", "--max-turns", "1",
            "--disallowedTools", "mcp__claude_ai_Linear__list_issues", "mcp__claude_ai_Linear__save_comment",
            "--settings", Self.paths.settingsFile.path,
            "--system-prompt-file", Self.paths.systemPromptFile.path,
        ])
    }

    /// Learn asserts `dontAsk`, so the CLI itself denies any call (P9);
    /// discovery names no tool, so it has no `--disallowedTools`, and sends
    /// no model message, so no `--max-turns` (F7 measured it without).
    @Test func learnRunsUnderDontAskAndDiscoveryDisallowsNothing() {
        let learn = ActRecipe.arguments(.learn(ActTestTargets.linear()), paths: Self.paths)
        #expect(learn.contains("dontAsk"))
        #expect(!learn.contains("default"))
        let discovery = ActRecipe.arguments(.discovery, paths: Self.paths)
        #expect(!discovery.contains("--disallowedTools"))
        #expect(!discovery.contains("--max-turns"))
        #expect(Array(discovery.drop { $0 != "--permission-mode" }.prefix(2)) == ["--permission-mode", "default"])
        #expect(ActRecipe.arguments(.act(ActTestTargets.notion()), paths: Self.paths).contains("--disallowedTools")
            == false)
    }

    /// L4b: with `--max-turns 1` the allowed call still runs, its
    /// `tool_result` comes, and the turn then ends without the model reading
    /// it. Every act and learn carries it, after `--no-chrome`.
    @Test func actAndLearnEndAfterOneTurn() {
        for purpose in [ActRecipe.Purpose.act(ActTestTargets.linear()), .learn(ActTestTargets.linear()),
                        .act(ActTestTargets.notion())]
        {
            let arguments = ActRecipe.arguments(purpose, paths: Self.paths)
            #expect(Array(arguments.drop { $0 != "--max-turns" }.prefix(2)) == ["--max-turns", "1"], "\(purpose.kind)")
            #expect(arguments.filter { $0 == "--max-turns" }.count == 1)
        }
    }

    /// The review's T29 test: no flag that loads what the recipe keeps out,
    /// pre-approves a call or writes a debug log, in any purpose.
    @Test func argvNeverDebugOrMcpConfig() {
        for purpose in [ActRecipe.Purpose.discovery, .learn(ActTestTargets.linear()), .act(ActTestTargets.linear())] {
            let arguments = ActRecipe.arguments(purpose, paths: Self.paths)
            for flag in ActRecipe.neverFlags {
                #expect(!arguments.contains(flag), "\(flag) in the \(purpose.kind) argv")
            }
            #expect(!arguments.contains { $0.hasPrefix("--debug") })
            #expect(!arguments.contains("mcp_status"))
        }
    }

    /// The review's S1 test: every process carries an allowlist of URL
    /// entries only — so no stdio server ever starts — whatever its purpose.
    @Test func everyRecipeCarriesAURLOnlyAllowlist() throws {
        for purpose in [ActRecipe.Purpose.discovery, .learn(ActTestTargets.linear()), .act(ActTestTargets.linear()),
                        .act(ActTestTargets.notion()), .act(ActTestTargets.slack())]
        {
            let allowed = try #require(ActRecipe.settings(purpose)["allowedMcpServers"]?.arrayValue)
            #expect(allowed.count == 1, "\(purpose.kind)")
            for entry in allowed {
                #expect(entry.objectValue?.keys.sorted() == ["serverUrl"], "\(purpose.kind): a non-URL entry")
                #expect(entry["serverUrl"]?.stringValue?.hasPrefix("https://") == true)
            }
        }
    }

    @Test func discoveryNeverRunsWithoutAllowlist() {
        let settings = ActRecipe.settings(.discovery)
        #expect(settings["allowedMcpServers"] == [["serverUrl": "https://*/*"]])
        #expect(settings["permissions"] == nil, "discovery names no tool to ask about")
    }

    /// F7 (2026-10-26): on its vendor's published pattern each of Linear,
    /// Notion and Slack held the act invariant, ~2.4 s from the spawn. An
    /// act or a learn on a known vendor narrows the allowlist to it; any other
    /// connector, and discovery, run on the wildcard.
    @Test func measuredVendorPatternsNarrowTheAllowlist() {
        #expect(ActRecipe.Vendor.allCases.filter(\.measured) == ActRecipe.Vendor.allCases)
        for (target, pattern) in [(ActTestTargets.linear(), "https://mcp.linear.app/*"),
                                  (ActTestTargets.notion(), "https://mcp.notion.com/*"),
                                  (ActTestTargets.slack(), "https://mcp.slack.com/*")]
        {
            #expect(ActRecipe.settings(.act(target))["allowedMcpServers"] == [["serverUrl": .string(pattern)]])
            #expect(ActRecipe.settings(.learn(target))["allowedMcpServers"] == [["serverUrl": .string(pattern)]])
            #expect(!ActRecipe.allowsAnyRemoteServer(.act(target)))
            #expect(!ActRecipe.allowsAnyRemoteServer(.learn(target)))
        }
        for purpose in [ActRecipe.Purpose.discovery, .act(ActTestTargets.asana()), .learn(ActTestTargets.asana())] {
            #expect(ActRecipe.settings(purpose)["allowedMcpServers"] == [["serverUrl": "https://*/*"]],
                    "\(purpose.kind)")
            #expect(ActRecipe.allowsAnyRemoteServer(purpose), "\(purpose.kind)")
        }
    }

    /// F7x: on the wildcard, with every other connector denied, Linear was
    /// still `pending` at the last `/clear` (~10 s). The wildcard path polls
    /// longer — free `/clear`s at ~3, 10, 20 and 30 s — before it refuses; a
    /// known vendor keeps the short polls.
    @Test func theWildcardPathPollsLonger() {
        #expect(ActRecipe.vendorPolls == [.seconds(3), .seconds(10)])
        #expect(ActRecipe.wildcardPolls == [.seconds(3), .seconds(10), .seconds(20), .seconds(30)])
        let configuration = ClaudeActSession.Configuration()
        #expect(configuration.connectorPolls == ActRecipe.vendorPolls)
        #expect(configuration.wildcardPolls == ActRecipe.wildcardPolls)
    }

    @Test func settingsDenyEveryOtherServerAndTheBrowser() {
        let denied = ActRecipe.settings(.act(ActTestTargets.linear()))["deniedMcpServers"]
        #expect(denied == [["serverName": "claude.ai Notion"], ["serverName": "claude.ai Slack"],
                           ["serverName": "claude.ai Gmail"], ["serverName": "claude-in-chrome"]])
        #expect(ActRecipe.settings(.discovery)["deniedMcpServers"] == [["serverName": "claude-in-chrome"]])
    }

    /// The ask rule names the bound tool and nothing else; hooks are off,
    /// and auto-memory is off beside its variable (CA-3).
    @Test func askRuleOnTheBoundToolAndHooksOff() {
        let settings = ActRecipe.settings(.act(ActTestTargets.linear()))
        #expect(settings["permissions"] == ["ask": ["mcp__claude_ai_Linear__save_issue"]])
        #expect(settings["disableAllHooks"] == true)
        #expect(settings.objectValue?.keys.sorted()
            == ["allowedMcpServers", "autoMemoryEnabled", "deniedMcpServers", "disableAllHooks", "enabledPlugins",
                "permissions"])
        #expect(ActRecipe.settings(.discovery)["disableAllHooks"] == true)
    }

    /// CA-3: every purpose's settings turn auto-memory off — `false`, the
    /// JSON boolean — beside `CLAUDE_CODE_DISABLE_AUTO_MEMORY`, which stays.
    /// With both gone `memory_paths` is not empty, and the invariant refuses.
    @Test func autoMemoryIsOffTwice() {
        let purposes: [ActRecipe.Purpose] = [.discovery, .learn(ActTestTargets.linear()), .act(ActTestTargets.linear()),
                                             .conversation(ActChat.scope())]
        for purpose in purposes {
            #expect(ActRecipe.settings(purpose)["autoMemoryEnabled"] == false, "\(purpose.kind)")
        }
        #expect(ActRecipe.environment(from: [:])["CLAUDE_CODE_DISABLE_AUTO_MEMORY"] == "1")
    }

    /// Claude Code 2.1.323 loads built-in plugins under this recipe too, and
    /// only `enabledPlugins` turns them off (ENGINES §4f): every purpose's
    /// settings set the measured three false, and whatever a spawn was given
    /// beside them — a learned built-in — as a key of that map alone. A
    /// source that fails the strict check never reaches the file.
    @Test func everyPurposeTurnsTheBuiltInPluginsOff() {
        let measured: JSONValue = [
            "cc-plugin-agents-md@builtin": false,
            "cc-plugin-plugin-authoring@builtin": false,
            "cc-plugin-privacy@builtin": false,
        ]
        let purposes: [ActRecipe.Purpose] = [.discovery, .act(ActTestTargets.linear()),
                                             .learn(ActTestTargets.linear()), .conversation(ActChat.scope())]
        for purpose in purposes {
            #expect(ActRecipe.settings(purpose)["enabledPlugins"] == measured, "\(purpose.kind)")
        }
        let learned = ActRecipe.settings(.discovery, disabledPlugins: ClaudeBuiltInPlugins.measured
            + ["cc-plugin-new@builtin", "a-mod@market", "--settings@builtin"])
        #expect(learned["enabledPlugins"]?.objectValue?.keys.sorted()
            == ["cc-plugin-agents-md@builtin", "cc-plugin-new@builtin", "cc-plugin-plugin-authoring@builtin",
                "cc-plugin-privacy@builtin"])
        #expect(learned["enabledPlugins"]?.objectValue?.values.allSatisfy { $0 == false } == true)
    }

    // MARK: An act conversation (the owner's block of 2026-11-12)

    /// The build spec §2's argv, flag for flag: streamed words, the
    /// conversation's model and effort whatever the session's own model,
    /// twelve model calls a message, the Never tools by exact name.
    @Test func aConversationsArgvIsTheRecipe() throws {
        let scope = ActChat.scope()
        let arguments = ActRecipe.arguments(.conversation(scope), paths: Self.paths, model: "haiku")
        #expect(arguments == [
            "-p", "--input-format", "stream-json", "--output-format", "stream-json", "--verbose",
            "--include-partial-messages",
            "--model", "sonnet", "--effort", "low", "--no-session-persistence",
            "--tools", "", "--setting-sources", "", "--restricted",
            "--permission-mode", "default", "--permission-prompt-tool", "stdio", "--no-chrome",
            "--max-turns", "12",
            "--disallowedTools", ActChat.deleteIssue,
            "--settings", Self.paths.settingsFile.path,
            "--system-prompt-file", Self.paths.systemPromptFile.path,
        ])
        #expect(ActRecipe.conversationModel == "sonnet")
        #expect(ActRecipe.conversationMaxTurns == 12)
        #expect(ActRecipe.model(for: .conversation(scope), configured: "opus") == "sonnet")
        #expect(ActRecipe.model(for: .act(ActTestTargets.linear()), configured: "opus") == "opus")
        // The one respawn's names follow the Never ones; with neither, the
        // variadic flag is not written at all.
        let refreshed = try #require(scope.refreshed(otherServers: [], otherTools: ["ListMcpResourcesTool"]))
        #expect(Array(ActRecipe.arguments(.conversation(refreshed), paths: Self.paths)
                .drop { $0 != "--disallowedTools" }.prefix(3))
            == ["--disallowedTools", ActChat.deleteIssue, "ListMcpResourcesTool"])
        #expect(!ActRecipe.arguments(.conversation(ActChat.scope(never: [])), paths: Self.paths)
            .contains("--disallowedTools"))
        // A bound act keeps its own: one turn, no streamed words.
        let bound = ActRecipe.arguments(.act(ActTestTargets.linear()), paths: Self.paths)
        #expect(!bound.contains("--include-partial-messages"))
        #expect(Array(bound.drop { $0 != "--max-turns" }.prefix(2)) == ["--max-turns", "1"])
    }

    /// Reads by exact name in `permissions.allow`, everything else not Never
    /// in `permissions.ask`, hooks off, every other server and the browser's
    /// denied by name.
    @Test func aConversationsSettingsAllowOnlyReads() {
        let settings = ActRecipe.settings(.conversation(ActChat.scope()))
        #expect(settings["permissions"] == [
            "allow": [.string(ActChat.listIssues), .string(ActChat.listTeams)],
            "ask": [.string(ActChat.saveIssue)],
        ])
        #expect(settings["disableAllHooks"] == true)
        #expect(settings["deniedMcpServers"] == [["serverName": "claude.ai Notion"], ["serverName": "claude.ai Slack"],
                                                 ["serverName": "claude.ai Gmail"], ["serverName": "claude-in-chrome"]])
        #expect(settings.objectValue?.keys.sorted()
            == ["allowedMcpServers", "autoMemoryEnabled", "deniedMcpServers", "disableAllHooks", "enabledPlugins",
                "permissions"])
        // Every name in allow is a read by its name: the rule the settings
        // file is held to, whatever lists a caller made.
        for entry in settings["permissions"]?["allow"]?.arrayValue ?? [] {
            let tool = entry.stringValue ?? ""
            #expect(ActToolRules.kind(toolName: tool, serverName: ActChat.linear) != .write, "\(tool)")
        }
    }

    /// **`permissions.allow` never holds a write.** A write the user set to
    /// Always allow stays in `ask`, which Glint answers itself with the
    /// sanitised input (the spec's §0.3) — and a scope that puts one in allow
    /// cannot be made.
    @Test func anAlwaysAllowedWriteStaysInAsk() throws {
        let connection = ActConnection(name: ActChat.linear, status: "connected",
                                       tools: [ActChat.listTeams, ActChat.saveIssue, ActChat.deleteIssue])
        let lists = ActToolLists.make(connections: [connection], overrides: [ActChat.saveIssue: .allow],
                                      webReadsUnasked: false)
        let scope = try ActConversationScope.make(connections: [connection], lists: lists, otherServers: [])
        let settings = ActRecipe.settings(.conversation(scope))
        #expect(settings["permissions"]?["allow"] == [.string(ActChat.listTeams)])
        #expect(settings["permissions"]?["ask"] == [.string(ActChat.deleteIssue), .string(ActChat.saveIssue)])
        #expect(throws: ActScopeProblem.writeAllowed) {
            try ActConversationScope(servers: [ActChat.linear], allowed: [ActChat.listTeams, ActChat.saveIssue],
                                     asked: [], never: [], otherServers: [])
        }
        #expect(throws: ActScopeProblem.writeAllowed) {
            try ActConversationScope(servers: [ActChat.linear], allowed: [ActChat.deleteIssue], asked: [],
                                     never: [], otherServers: [])
        }
    }

    /// Never is `--disallowedTools` by exact name — never a glob, never in
    /// the settings' lists.
    @Test func neverToolsAreDisallowedByExactName() {
        let scope = ActChat.scope()
        let arguments = ActRecipe.arguments(.conversation(scope), paths: Self.paths)
        #expect(arguments.filter { $0 == ActChat.deleteIssue }.count == 1)
        #expect(!arguments.contains { $0.contains("*") })
        let settings = ActRecipe.settings(.conversation(scope))
        let listed = (settings["permissions"]?["allow"]?.arrayValue ?? [])
            + (settings["permissions"]?["ask"]?.arrayValue ?? [])
        #expect(!listed.contains(.string(ActChat.deleteIssue)))
        #expect(!listed.contains { $0.stringValue?.contains("*") == true })
    }

    /// Every connection a known vendor's: their measured patterns, sorted.
    /// Any other among them: the wildcard alone, its URL-only entry still
    /// keeping every stdio server out (S1).
    @Test func knownVendorsUseTheirPatternsOtherwiseTheWildcard() throws {
        let both = try ActConversationScope(servers: [ActChat.slack, ActChat.linear], allowed: [ActChat.listTeams],
                                            asked: [ActChat.sendMessage], never: [], otherServers: [])
        #expect(ActRecipe.settings(.conversation(both))["allowedMcpServers"]
            == [["serverUrl": "https://mcp.linear.app/*"], ["serverUrl": "https://mcp.slack.com/*"]])
        #expect(!ActRecipe.allowsAnyRemoteServer(.conversation(both)))
        #expect(ActRecipe.settings(.conversation(ActChat.scope()))["allowedMcpServers"]
            == [["serverUrl": "https://mcp.linear.app/*"]])
        let mixed = try ActConversationScope(servers: [ActChat.linear, "claude.ai Asana"],
                                             allowed: [ActChat.listTeams],
                                             asked: ["mcp__claude_ai_Asana__create_task"], never: [],
                                             otherServers: [])
        #expect(ActRecipe.settings(.conversation(mixed))["allowedMcpServers"] == [["serverUrl": "https://*/*"]])
        #expect(ActRecipe.allowsAnyRemoteServer(.conversation(mixed)))
    }

    /// The review's T29 and S1 rules hold for the conversation as for every
    /// purpose: no flag that loads what the recipe keeps out or
    /// pre-approves a call, `--allowedTools` among them — allow lives only in
    /// the settings file — and the act's own system prompt file.
    @Test func neverFlagsHoldForTheConversation() throws {
        let arguments = ActRecipe.arguments(.conversation(ActChat.scope()), paths: Self.paths)
        for flag in ActRecipe.neverFlags {
            #expect(!arguments.contains(flag), "\(flag) in the conversation's argv")
        }
        #expect(ActRecipe.neverFlags.contains("--allowedTools"))
        #expect(!arguments.contains { $0.hasPrefix("--debug") })
        let allowed = try #require(ActRecipe.settings(.conversation(ActChat.scope()))["allowedMcpServers"]?
            .arrayValue)
        for entry in allowed {
            #expect(entry.objectValue?.keys.sorted() == ["serverUrl"])
        }
        #expect(ActMessage.systemPrompt(for: .conversation(ActChat.scope())) == ActMessage.conversationSystemPrompt)
        #expect(ActRecipe.Purpose.conversation(ActChat.scope()).permissionMode == "default")
    }

    // MARK: The environment (S2, P13)

    static let captured: [String: String] = ReadModeEnvironmentTests.captured.merging([
        "ENABLE_BETA_TRACING_DETAILED": "1", "BETA_TRACING_ENDPOINT": "https://trace.invalid",
        "CLAUDE_AUTO_BACKGROUND_TASKS": "1", "MAX_MCP_OUTPUT_TOKENS": "500000",
        "MCP_CONNECTION_NONBLOCKING": "true", "MCP_DISCOVERY_CACHE": "1", "MCP_CONNECT_TIMEOUT_MS": "9000",
        "CLAUDE_CODE_DISABLE_BACKGROUND_TASKS": "0", "CLAUDE_CODE_SKIP_PROMPT_HISTORY": "0",
        "ENABLE_CLAUDEAI_MCP_SERVERS": "true", "ENABLE_TOOL_SEARCH": "1",
    ]) { _, new in new }

    @Test func envStripsDebugTelemetryPluginDirs() {
        let environment = ActRecipe.environment(from: Self.captured)
        for name in ["DEBUG", "CLAUDE_CODE_PLUGIN_DIRS", "ENABLE_BETA_TRACING_DETAILED", "BETA_TRACING_ENDPOINT",
                     "CLAUDE_AUTO_BACKGROUND_TASKS", "MAX_MCP_OUTPUT_TOKENS", "ANTHROPIC_API_KEY",
                     "ANTHROPIC_AUTH_TOKEN"]
        {
            #expect(environment[name] == nil, "\(name) survived")
        }
        #expect(environment.keys.filter { $0.hasPrefix("CLAUDE_CODE_DEBUG_") || $0.hasPrefix("OTEL_LOG_") }.isEmpty)
    }

    @Test func envPinsMemoryBackgroundHistoryOff() {
        for captured in [Self.captured, ["PATH": "/bin"]] {
            let environment = ActRecipe.environment(from: captured)
            #expect(environment["MCP_CONNECTION_NONBLOCKING"] == "0")
            #expect(environment["MCP_DISCOVERY_CACHE"] == "0")
            #expect(environment["CLAUDE_CODE_DISABLE_AUTO_MEMORY"] == "1")
            #expect(environment["CLAUDE_CODE_DISABLE_BACKGROUND_TASKS"] == "1")
            #expect(environment["CLAUDE_CODE_SKIP_PROMPT_HISTORY"] == "1")
            #expect(environment["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] == "1")
        }
    }

    /// What Read mode keeps on purpose, the act keeps too.
    @Test func envKeepsWhatTheShellIsInheritedFor() {
        let environment = ActRecipe.environment(from: Self.captured)
        #expect(environment["CLAUDE_CONFIG_DIR"] == "/Users/tester/.claude-work")
        #expect(environment["HTTPS_PROXY"] == "http://proxy.invalid:3128")
        #expect(environment["MCP_CONNECT_TIMEOUT_MS"] == "9000")
    }

    /// Names, never values, and only the ones that bear on what connects.
    @Test func inheritedConnectorVariablesAreLoggedByNameOnly() {
        #expect(ActRecipe.namesToLog(in: Self.captured)
            == ["ENABLE_CLAUDEAI_MCP_SERVERS", "ENABLE_TOOL_SEARCH", "MCP_CONNECT_TIMEOUT_MS"])
    }

    // MARK: Where it runs (S17)

    /// S17 and the review's PROCESS-2: the act's folders are a small fixed
    /// pool under the temporary folder — no username, never a fresh name per
    /// process, so the CLI's per-folder entries in `~/.claude.json` and its
    /// cache stay as few as the slots.
    @Test func theActFoldersAreAFixedPoolWithNoUsername() {
        let temporary = FileManager.default.temporaryDirectory
        let names = (0 ..< ActRecipe.poolSize).map {
            ActRecipe.Paths(temporary: temporary, slot: $0).workingDirectory.lastPathComponent
        }
        #expect(names == ["glint-act-0", "glint-act-1", "glint-act-2"])
        #expect(ActRecipe.Paths(temporary: temporary, slot: 0) == ActRecipe.Paths(temporary: temporary, slot: 0))
        let first = ActRecipe.Paths(temporary: temporary, slot: 0)
        #expect(!first.workingDirectory.path.contains(NSUserName()), "the username is in the act's cwd")
        #expect(!first.workingDirectory.path.contains("/Users/"))
        #expect(first.settingsFile.deletingLastPathComponent() == first.configFolder)
        #expect(!first.settingsFile.path.hasPrefix(first.workingDirectory.path + "/"),
                "the settings file must not be inside the working folder")
        #expect(first.lockFile.lastPathComponent == "glint-act-0.lock")
        #expect(names.allSatisfy(ActRecipe.isActFolderName))
        for other in ["glint-act-3", "glint-act-00000000-0000-4000-8000-000000000001", "glint-act-0-config",
                      "glint-act-0.lock", "glint-act-"]
        {
            #expect(!ActRecipe.isActFolderName(other), "\(other)")
        }
    }

    /// Owner-only folders and files, made fresh under the slot's lease: what
    /// an earlier run left there — Glint could not end it — is removed first,
    /// a link unlinked and never followed, and the working folder is empty
    /// before the CLI sees it.
    @Test func prepareWritesOwnerOnlyAndClearsWhatAnEarlierRunLeft() throws {
        let temporary = try RealProcess.temporaryFolder("act-prepare")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let lease = try #require(ActRecipe.leaseSlot(temporary: temporary))
        defer { lease.release() }
        let paths = lease.paths
        #expect(try !ActRecipe.prepare(paths, purpose: .act(ActTestTargets.linear()), systemPrompt: "prompt"))
        let settings = try Data(contentsOf: paths.settingsFile)
        #expect(JSONValue(parsing: settings) == ActRecipe.settings(.act(ActTestTargets.linear())))
        let mode = try FileManager.default.attributesOfItem(atPath: paths.settingsFile.path)[.posixPermissions]
        #expect((mode as? NSNumber)?.intValue == 0o600)
        let folderMode = try FileManager.default.attributesOfItem(atPath: paths.workingDirectory.path)[.posixPermissions]
        #expect((folderMode as? NSNumber)?.intValue == 0o700)
        #expect(ActRecipe.workingDirectoryIsEmpty(paths))

        // What a crash leaves: a file in the working folder, and the config
        // folder a link to somewhere that must survive.
        try Data("x".utf8).write(to: paths.workingDirectory.appendingPathComponent("stray"))
        let elsewhere = temporary.appendingPathComponent("elsewhere", isDirectory: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try Data("theirs".utf8).write(to: elsewhere.appendingPathComponent("file"))
        try FileManager.default.removeItem(at: paths.configFolder)
        try FileManager.default.createSymbolicLink(at: paths.configFolder, withDestinationURL: elsewhere)
        #expect(try ActRecipe.prepare(paths, purpose: .discovery, systemPrompt: "prompt"))
        #expect(ActRecipe.workingDirectoryIsEmpty(paths))
        #expect(ActRecipe.kind(of: paths.configFolder.path) == .folder, "the planted link was reused")
        #expect(ActRules.pathExists(elsewhere.appendingPathComponent("file").path), "the link was followed")
        ActRecipe.cleanUp(paths)
        #expect(!FileManager.default.fileExists(atPath: paths.workingDirectory.path))
        #expect(!FileManager.default.fileExists(atPath: paths.configFolder.path))
    }

    /// A planted link at the working folder's name is removed as a link —
    /// never resolved into a folder elsewhere for the CLI to run in.
    @Test func aWorkingFolderPlantedAsALinkIsNeverRunIn() throws {
        let temporary = try RealProcess.temporaryFolder("act-planted")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let lease = try #require(ActRecipe.leaseSlot(temporary: temporary))
        defer { lease.release() }
        let home = temporary.appendingPathComponent("home", isDirectory: true)
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: home.appendingPathComponent(".mcp.json"))
        try FileManager.default.createSymbolicLink(at: lease.paths.workingDirectory, withDestinationURL: home)
        try ActRecipe.prepare(lease.paths, purpose: .discovery, systemPrompt: "prompt")
        #expect(ActRecipe.kind(of: lease.paths.workingDirectory.path) == .folder)
        #expect(ActRecipe.realPath(lease.paths.workingDirectory).hasSuffix("/glint-act-0"))
        #expect(ActRules.pathExists(home.appendingPathComponent(".mcp.json").path))
        ActRecipe.cleanUp(lease.paths)
    }

    /// One slot, one act at a time — across sessions and processes, by an
    /// exclusive `flock` the kernel drops with its holder: the next act gets
    /// the next slot, a slot let go is taken again, and with every slot held
    /// there is none.
    @Test func aSlotIsHeldByOneActAtATime() throws {
        let temporary = try RealProcess.temporaryFolder("act-lease")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let first = try #require(ActRecipe.leaseSlot(temporary: temporary))
        #expect(first.paths.slot == 0)
        let second = try #require(ActRecipe.leaseSlot(temporary: temporary))
        #expect(second.paths.slot == 1)
        let third = try #require(ActRecipe.leaseSlot(temporary: temporary))
        #expect(ActRecipe.leaseSlot(temporary: temporary) == nil, "a slot was given twice")
        first.release()
        first.release()
        #expect(!first.isHeld)
        let again = try #require(ActRecipe.leaseSlot(temporary: temporary))
        #expect(again.paths.slot == 0)
        let mode = try FileManager.default.attributesOfItem(atPath: again.paths.lockFile.path)[.posixPermissions]
        #expect((mode as? NSNumber)?.intValue == 0o600)
        for lease in [second, third, again] { lease.release() }
    }

    /// The lock file is never followed and must be a plain file: a link or a
    /// folder planted at its name makes the slot unusable, never a lock on
    /// something else.
    @Test func aLockPlantedAsALinkIsNeverFollowed() throws {
        let temporary = try RealProcess.temporaryFolder("act-lock-link")
        defer { try? FileManager.default.removeItem(at: temporary) }
        let target = temporary.appendingPathComponent("theirs")
        try Data("theirs".utf8).write(to: target)
        let zero = ActRecipe.Paths(temporary: temporary, slot: 0)
        try FileManager.default.createSymbolicLink(at: zero.lockFile, withDestinationURL: target)
        try FileManager.default.createDirectory(at: ActRecipe.Paths(temporary: temporary, slot: 1).lockFile,
                                                withIntermediateDirectories: true)
        let lease = try #require(ActRecipe.leaseSlot(temporary: temporary))
        #expect(lease.paths.slot == 2)
        #expect(try String(contentsOf: target, encoding: .utf8) == "theirs")
        lease.release()
    }

    // MARK: Spills (§0.7)

    /// The CLI's own folder naming, as the permission probe's `memory_paths`
    /// showed it: the resolved path, every non-alphanumeric character a dash.
    @Test func theProjectFolderIsTheCLIsOwnName() {
        let folder = ActRecipe.projectFolder(
            configDirectory: URL(fileURLWithPath: "/Users/tester/.claude", isDirectory: true),
            workingDirectory: URL(fileURLWithPath: "/private/var/folders/xx/x/T/glint-act-ab_c.1", isDirectory: true)
        )
        #expect(folder.path == "/Users/tester/.claude/projects/-private-var-folders-xx-x-T-glint-act-ab-c-1")
        #expect(ActRecipe.configDirectory(captured: ["CLAUDE_CONFIG_DIR": "/x/cfg", "HOME": "/Users/tester"])?.path
            == "/x/cfg")
        #expect(ActRecipe.configDirectory(captured: ["HOME": "/Users/tester"])?.path == "/Users/tester/.claude")
    }

    /// One act's folders on disk: a config folder of the test's own, the act's
    /// cwd under a temporary folder, and the project folder the CLI would
    /// write for that cwd (L4a).
    struct SpillRig {
        let base: URL
        let config: URL
        let cwd: URL
        let folder: URL

        init(cwdName: String = "glint-act-0", subfolders: [String] = []) throws {
            base = try RealProcess.temporaryFolder("act-spill")
            config = base.appendingPathComponent("config", isDirectory: true)
            cwd = subfolders.reduce(base.appendingPathComponent("T", isDirectory: true)) {
                $0.appendingPathComponent($1, isDirectory: true)
            }.appendingPathComponent(cwdName, isDirectory: true)
            try FileManager.default.createDirectory(at: config, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: cwd, withIntermediateDirectories: true)
            folder = ActRecipe.projectFolder(configDirectory: config, workingDirectory: cwd)
        }

        var projects: URL { config.appendingPathComponent("projects", isDirectory: true) }

        /// What L4a found: `<folder>/<session>/tool-results/<tool use>.json`.
        func spill() throws {
            let results = folder.appendingPathComponent("44444444-4444-4444-8444-444444444444/tool-results")
            try FileManager.default.createDirectory(at: results, withIntermediateDirectories: true)
            try Data("never read".utf8).write(to: results.appendingPathComponent("toolu_glint_fixture_1.json"))
        }

        func remove() -> ActRecipe.ProjectFolderRemoval {
            ActRecipe.removeProjectFolder(configDirectory: config, workingDirectory: cwd)
        }

        func exists(_ url: URL) -> Bool { ActRules.pathExists(url.path) }
    }

    /// L4a: a result over 50,000 characters was saved under the act cwd's
    /// project folder. After every act that folder — the act's own, by its
    /// `glint-act-<slot>` name — is removed, and nothing else.
    @Test func theActsOwnProjectFolderIsRemoved() throws {
        let rig = try SpillRig()
        defer { try? FileManager.default.removeItem(at: rig.base) }
        #expect(rig.remove() == .absent, "nothing written, nothing removed")
        try rig.spill()
        // Another project's folder beside it, and the config folder's own files.
        let other = rig.projects.appendingPathComponent("-private-tmp-another-project", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try Data("kept".utf8).write(to: other.appendingPathComponent("session.jsonl"))
        try Data("kept".utf8).write(to: rig.config.appendingPathComponent("settings.json"))
        #expect(rig.remove() == .removed)
        #expect(!rig.exists(rig.folder))
        #expect(rig.exists(other.appendingPathComponent("session.jsonl")), "another project's folder was touched")
        #expect(rig.exists(rig.config.appendingPathComponent("settings.json")))
        #expect(rig.exists(rig.projects))
        #expect(rig.exists(rig.cwd), "the working folder is cleanUp's, not this")
        #expect(rig.remove() == .absent)
    }

    /// Never following a link: a project folder that is a link is left in
    /// place — and so is whatever it points at.
    @Test func aLinkedProjectFolderIsNeverFollowed() throws {
        let rig = try SpillRig()
        defer { try? FileManager.default.removeItem(at: rig.base) }
        let elsewhere = rig.base.appendingPathComponent("elsewhere", isDirectory: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try Data("theirs".utf8).write(to: elsewhere.appendingPathComponent("file"))
        try FileManager.default.createDirectory(at: rig.projects, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: rig.folder, withDestinationURL: elsewhere)
        guard case .kept = rig.remove() else {
            Issue.record("a linked project folder was not kept")
            return
        }
        #expect(rig.exists(elsewhere.appendingPathComponent("file")))
        #expect(rig.exists(rig.folder))
    }

    /// A `projects` folder that is a link is not walked through either.
    @Test func aLinkedProjectsFolderIsNeverFollowed() throws {
        let rig = try SpillRig()
        defer { try? FileManager.default.removeItem(at: rig.base) }
        let elsewhere = rig.base.appendingPathComponent("elsewhere-projects", isDirectory: true)
        let inside = elsewhere.appendingPathComponent(rig.folder.lastPathComponent, isDirectory: true)
        try FileManager.default.createDirectory(at: inside, withIntermediateDirectories: true)
        try Data("theirs".utf8).write(to: inside.appendingPathComponent("file"))
        try FileManager.default.createSymbolicLink(at: rig.projects, withDestinationURL: elsewhere)
        guard case .kept = rig.remove() else {
            Issue.record("a project folder reached through a linked projects folder was not kept")
            return
        }
        #expect(rig.exists(inside.appendingPathComponent("file")))
    }

    /// Inside the act's own folder, a link is removed as a link: what it
    /// points at, a file or a folder, stays.
    @Test func aLinkInsideIsRemovedNotFollowed() throws {
        let rig = try SpillRig()
        defer { try? FileManager.default.removeItem(at: rig.base) }
        try rig.spill()
        let outsideFile = rig.base.appendingPathComponent("outside-file")
        let outsideFolder = rig.base.appendingPathComponent("outside-folder", isDirectory: true)
        try Data("theirs".utf8).write(to: outsideFile)
        try FileManager.default.createDirectory(at: outsideFolder, withIntermediateDirectories: true)
        try Data("theirs".utf8).write(to: outsideFolder.appendingPathComponent("file"))
        try FileManager.default.createSymbolicLink(at: rig.folder.appendingPathComponent("to-file"),
                                                   withDestinationURL: outsideFile)
        try FileManager.default.createSymbolicLink(at: rig.folder.appendingPathComponent("to-folder"),
                                                   withDestinationURL: outsideFolder)
        #expect(rig.remove() == .removed)
        #expect(!rig.exists(rig.folder))
        #expect(rig.exists(outsideFile))
        #expect(rig.exists(outsideFolder.appendingPathComponent("file")))
    }

    /// Only an act's own folder: a working folder that is not one of the
    /// pool's names no project folder Glint may remove, and a configuration
    /// folder given as a relative path names none Glint can find.
    @Test func onlyAnActsOwnFolderIsEverRemoved() throws {
        for name in ["glint-act-notauuid", "project", "glint-act-3", "glint-act-00000000-0000-4000-8000-000000000001"] {
            let rig = try SpillRig(cwdName: name)
            defer { try? FileManager.default.removeItem(at: rig.base) }
            try rig.spill()
            guard case .kept = rig.remove() else {
                Issue.record("\(name): another folder's project folder was not kept")
                continue
            }
            #expect(rig.exists(rig.folder))
        }
        // A CLAUDE_CONFIG_DIR that is not an absolute path names no folder
        // Glint can be sure is the CLI's.
        for configured in ["config", "~/.claude-work", "./x"] {
            #expect(ActRecipe.configDirectory(captured: ["CLAUDE_CONFIG_DIR": configured, "HOME": "/Users/t"]) == nil)
        }
        let rig = try SpillRig()
        defer { try? FileManager.default.removeItem(at: rig.base) }
        try rig.spill()
        guard case .kept = ActRecipe.removeProjectFolder(configDirectory: nil, workingDirectory: rig.cwd) else {
            Issue.record("no configuration folder, and yet not kept")
            return
        }
        #expect(rig.exists(rig.folder))
    }

    /// A working folder that is a link resolves to another folder's name:
    /// that folder's project folder is not the act's, and is left.
    @Test func aWorkingFolderThatIsALinkIsKept() throws {
        let rig = try SpillRig()
        defer { try? FileManager.default.removeItem(at: rig.base) }
        let other = rig.base.appendingPathComponent("another-project", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try FileManager.default.removeItem(at: rig.cwd)
        try FileManager.default.createSymbolicLink(at: rig.cwd, withDestinationURL: other)
        let theirs = ActRecipe.projectFolder(configDirectory: rig.config, workingDirectory: other)
        try FileManager.default.createDirectory(at: theirs, withIntermediateDirectories: true)
        try Data("theirs".utf8).write(to: theirs.appendingPathComponent("session.jsonl"))
        guard case .kept = rig.remove() else {
            Issue.record("a linked working folder's target project folder was not kept")
            return
        }
        #expect(rig.exists(theirs.appendingPathComponent("session.jsonl")))
    }

    /// Past 200 characters the CLI shortens a project folder's name: Glint
    /// cannot name the folder it wrote, so it never says it is gone.
    @Test func aPathTooLongToNameIsKept() throws {
        let deep = String(repeating: "d", count: 90)
        let rig = try SpillRig(subfolders: [deep, deep])
        defer { try? FileManager.default.removeItem(at: rig.base) }
        #expect(rig.folder.lastPathComponent.count > 200)
        guard case .kept = rig.remove() else {
            Issue.record("a name past the CLI's limit was taken as absent")
            return
        }
    }

    /// The act keeps the user's own configuration — its login — and so the
    /// folder removed is under `CLAUDE_CONFIG_DIR` when the shell sets one,
    /// else `~/.claude` (L4a's).
    @Test func theRemovedFolderIsUnderTheUsersOwnConfig() {
        let environment = ActRecipe.environment(from: ["CLAUDE_CONFIG_DIR": "/Users/tester/.claude-work",
                                                       "HOME": "/Users/tester"])
        #expect(environment["CLAUDE_CONFIG_DIR"] == "/Users/tester/.claude-work")
        let cwd = URL(fileURLWithPath: "/private/var/folders/xx/x/T/glint-act-00000000-0000-4000-8000-000000000001")
        let config = ActRecipe.configDirectory(captured: environment)
        #expect(config.map { ActRecipe.projectFolder(configDirectory: $0, workingDirectory: cwd).path }
            == "/Users/tester/.claude-work/projects/-private-var-folders-xx-x-T-glint-act-00000000-0000-4000-8000-000000000001")
        #expect(ActRecipe.configDirectory(captured: ["HOME": "/Users/tester"])?.path == "/Users/tester/.claude")
    }

    // MARK: The CLI's cache (the review's CROSSCUT-1)

    /// 2.1.278 keeps a log folder per working folder in its cache —
    /// `<HOME>/Library/Caches/claude-cli-nodejs/<the folder, as projects
    /// names it>/mcp-logs-<server>/<time>.jsonl` — read from the binary.
    @Test func theCacheFolderIsTheCLIsOwnName() {
        #expect(ActRecipe.cacheDirectory(captured: ["HOME": "/Users/tester"]).path
            == "/Users/tester/Library/Caches/claude-cli-nodejs")
        #expect(ActRecipe.cacheDirectory(captured: ["HOME": "relative"]).path
            == URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Caches/claude-cli-nodejs").path)
        let cwd = URL(fileURLWithPath: "/private/var/folders/xx/x/T/glint-act-0", isDirectory: true)
        let cache = URL(fileURLWithPath: "/Users/tester/Library/Caches/claude-cli-nodejs", isDirectory: true)
        #expect(ActRecipe.cacheFolder(cacheDirectory: cache, workingDirectory: cwd).lastPathComponent
            == ActRecipe.projectFolder(configDirectory: cache, workingDirectory: cwd).lastPathComponent)
        #expect(ActRecipe.cacheFolder(cacheDirectory: cache, workingDirectory: cwd).path
            == "/Users/tester/Library/Caches/claude-cli-nodejs/-private-var-folders-xx-x-T-glint-act-0")
    }

    /// The act's log folder goes after every run, under the project folder's
    /// rules: its own name only, never through a link, never following one,
    /// another folder's logs untouched.
    @Test func theActsOwnLogFolderIsRemoved() throws {
        let rig = try SpillRig()
        defer { try? FileManager.default.removeItem(at: rig.base) }
        let cache = rig.base.appendingPathComponent("Caches/claude-cli-nodejs", isDirectory: true)
        let own = ActRecipe.cacheFolder(cacheDirectory: cache, workingDirectory: rig.cwd)
        let logs = own.appendingPathComponent("mcp-logs-claude-ai-Linear", isDirectory: true)
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        try Data("never read".utf8).write(to: logs.appendingPathComponent("2026-10-29T09-00-00-000Z.jsonl"))
        let other = cache.appendingPathComponent("-Users-tester-Documents-project", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        try Data("kept".utf8).write(to: other.appendingPathComponent("log.jsonl"))
        #expect(ActRecipe.removeCacheFolder(cacheDirectory: cache, workingDirectory: rig.cwd) == .removed)
        #expect(!rig.exists(own))
        #expect(rig.exists(other.appendingPathComponent("log.jsonl")), "another folder's logs were touched")
        #expect(ActRecipe.removeCacheFolder(cacheDirectory: cache, workingDirectory: rig.cwd) == .absent)

        let elsewhere = rig.base.appendingPathComponent("elsewhere", isDirectory: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try Data("theirs".utf8).write(to: elsewhere.appendingPathComponent("file"))
        try FileManager.default.createSymbolicLink(at: own, withDestinationURL: elsewhere)
        guard case .kept = ActRecipe.removeCacheFolder(cacheDirectory: cache, workingDirectory: rig.cwd) else {
            Issue.record("a linked log folder was not kept")
            return
        }
        #expect(rig.exists(elsewhere.appendingPathComponent("file")))
        let stranger = try SpillRig(cwdName: "project")
        defer { try? FileManager.default.removeItem(at: stranger.base) }
        guard case .kept = ActRecipe.removeCacheFolder(cacheDirectory: cache, workingDirectory: stranger.cwd) else {
            Issue.record("another folder's logs were not kept")
            return
        }
    }

    // MARK: What a crash left (the review's PROCESS-6, CROSSCUT-6)

    /// One crash's leftovers in slot 0 and a live act in slot 1: the sweep
    /// removes slot 0's folders, its spill and its logs — nothing opened, no
    /// link followed — and leaves slot 1, held, alone, as it leaves every
    /// name that is not a slot's.
    @Test func theSweepRemovesWhatACrashLeftAndNothingElse() throws {
        let base = try RealProcess.temporaryFolder("act-sweep")
        defer { try? FileManager.default.removeItem(at: base) }
        let temporary = base.appendingPathComponent("T", isDirectory: true)
        let config = base.appendingPathComponent("config", isDirectory: true)
        let cache = base.appendingPathComponent("Caches/claude-cli-nodejs", isDirectory: true)
        for folder in [temporary, config.appendingPathComponent("projects"), cache] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        #expect(!ActRecipe.hasLeftovers(temporary: temporary))
        #expect(ActRecipe.sweep(temporary: temporary, configDirectory: config, cacheDirectory: cache) == .none)
        // The crash: slot 0's folders, its spill and its logs.
        let crashed = ActRecipe.Paths(temporary: temporary, slot: 0)
        try ActRecipe.prepare(crashed, purpose: .discovery, systemPrompt: "prompt")
        let spill = ActRecipe.projectFolder(configDirectory: config, workingDirectory: crashed.workingDirectory)
            .appendingPathComponent("44444444-4444-4444-8444-444444444444/tool-results", isDirectory: true)
        try FileManager.default.createDirectory(at: spill, withIntermediateDirectories: true)
        try Data("never read".utf8).write(to: spill.appendingPathComponent("toolu_1.json"))
        let logs = ActRecipe.cacheFolder(cacheDirectory: cache, workingDirectory: crashed.workingDirectory)
            .appendingPathComponent("mcp-logs-claude-ai-Linear", isDirectory: true)
        try FileManager.default.createDirectory(at: logs, withIntermediateDirectories: true)
        try Data("never read".utf8).write(to: logs.appendingPathComponent("log.jsonl"))
        // A live act in slot 1, in this Glint or another: held.
        let live = try #require(ActRecipe.leaseSlot(1, temporary: temporary))
        defer { live.release() }
        try ActRecipe.prepare(live.paths, purpose: .discovery, systemPrompt: "prompt")
        let liveSpill = ActRecipe.projectFolder(configDirectory: config, workingDirectory: live.paths.workingDirectory)
        try FileManager.default.createDirectory(at: liveSpill, withIntermediateDirectories: true)
        // Another project's folder, and a stray name in the temporary folder.
        let other = config.appendingPathComponent("projects/-Users-tester-project", isDirectory: true)
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        let stray = temporary.appendingPathComponent("glint-act-00000000-0000-4000-8000-000000000001",
                                                     isDirectory: true)
        try FileManager.default.createDirectory(at: stray, withIntermediateDirectories: true)

        #expect(ActRecipe.hasLeftovers(temporary: temporary))
        #expect(ActRecipe.sweep(temporary: temporary, configDirectory: config, cacheDirectory: cache) == .removed)
        for gone in [crashed.workingDirectory, crashed.configFolder,
                     ActRecipe.projectFolder(configDirectory: config, workingDirectory: crashed.workingDirectory),
                     ActRecipe.cacheFolder(cacheDirectory: cache, workingDirectory: crashed.workingDirectory)]
        {
            #expect(!ActRules.pathExists(gone.path), "\(gone.lastPathComponent) was left")
        }
        for kept in [live.paths.workingDirectory, live.paths.configFolder, liveSpill, other, stray] {
            #expect(ActRules.pathExists(kept.path), "\(kept.lastPathComponent) was swept")
        }
        // A spill behind a link is left, and said.
        live.release()
        ActRecipe.cleanUp(live.paths)
        try FileManager.default.removeItem(at: liveSpill)
        try ActRecipe.prepare(crashed, purpose: .discovery, systemPrompt: "prompt")
        let elsewhere = base.appendingPathComponent("elsewhere", isDirectory: true)
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        try Data("theirs".utf8).write(to: elsewhere.appendingPathComponent("file"))
        try FileManager.default.createSymbolicLink(
            at: ActRecipe.projectFolder(configDirectory: config, workingDirectory: crashed.workingDirectory),
            withDestinationURL: elsewhere
        )
        #expect(ActRecipe.sweep(temporary: temporary, configDirectory: config, cacheDirectory: cache) == .kept)
        #expect(ActRules.pathExists(elsewhere.appendingPathComponent("file").path), "the link was followed")
        #expect(!ActRecipe.hasLeftovers(temporary: temporary))
    }

    // MARK: The first answer's budget (the review's PROCESS-3)

    /// The first `/clear` waits for the CLI's start-up and its blocking MCP
    /// connect — `MCP_CONNECT_TIMEOUT_MS`, else 5 s (2.1.278) —
    /// so its budget is that deadline plus a margin, between a later
    /// `/clear`'s and two minutes.
    @Test func theFirstAnswersBudgetCoversTheConnectDeadline() {
        #expect(ActRecipe.connectDeadline(captured: [:]) == .seconds(5))
        #expect(ActRecipe.connectDeadline(captured: ["MCP_CONNECT_TIMEOUT_MS": "15000"]) == .seconds(15))
        #expect(ActRecipe.connectDeadline(captured: ["MCP_CONNECT_TIMEOUT_MS": " 9000 "]) == .seconds(9))
        for junk in ["", "0", "-5", "abc", "9000ms", "nan", "inf"] {
            #expect(ActRecipe.connectDeadline(captured: ["MCP_CONNECT_TIMEOUT_MS": junk]) == .seconds(5), "\(junk)")
        }
        #expect(ActRecipe.connectDeadline(captured: ["MCP_CONNECT_TIMEOUT_MS": "99999999"]) == .seconds(120))
        let floor = Duration.seconds(10)
        #expect(ActRecipe.firstAnswerBudget(captured: [:], floor: floor) == .seconds(30))
        #expect(ActRecipe.firstAnswerBudget(captured: ["MCP_CONNECT_TIMEOUT_MS": "15000"], floor: floor) == .seconds(40))
        #expect(ActRecipe.firstAnswerBudget(captured: ["MCP_CONNECT_TIMEOUT_MS": "99999999"], floor: floor)
            == ActRecipe.firstAnswerCap)
        #expect(ActRecipe.firstAnswerBudget(captured: [:], margin: .zero, floor: .seconds(60)) == .seconds(60))
        // F7x's 7.45 s, with room.
        #expect(ActRecipe.firstAnswerBudget(captured: [:], floor: floor) > .milliseconds(7450) * 3)
        #expect(ClaudeActSession.Configuration().firstAnswerMargin == ActRecipe.firstAnswerMargin)
    }

    /// The capability set the recipe was measured against: 2.1.278's.
    @Test func theMeasuredCapabilitiesAreTheCapturedOnes() throws {
        let event = try #require(parseAll(ActWireFixtures.actInit).inits.first)
        #expect(Set(event.capabilities) == ActRecipe.measuredCapabilities)
    }
}

/// The review's T29 source scan: nothing in the engines asks for a
/// connector's url or id — no `mcp_status` request, no `claude mcp list` or
/// `get`, ever.
@Suite("Act mode never asks for a connector's url or id")
struct ActProtocolScanTests {
    static var sources: URL {
        LocalCaptures.repositoryRoot.appending(path: "Packages/GlintEngines/Sources/GlintEngines")
    }

    @Test func neverSendsMcpStatus() throws {
        let files = try #require(FileManager.default.enumerator(at: Self.sources, includingPropertiesForKeys: nil))
        var scanned = 0
        for case let url as URL in files where url.pathExtension == "swift" {
            scanned += 1
            let text = try String(contentsOf: url, encoding: .utf8)
            let code = text.split(separator: "\n").filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                .joined(separator: "\n")
            #expect(!code.contains("\"mcp_status\""), "\(url.lastPathComponent) names mcp_status")
            #expect(!code.contains("\"mcp_call\""), "\(url.lastPathComponent) names mcp_call")
            #expect(code.range(of: #""mcp",\s*"(list|get)""#, options: .regularExpression) == nil,
                    "\(url.lastPathComponent) runs claude mcp list or get")
            #expect(!code.contains("updatedPermissions"), "\(url.lastPathComponent) can send updatedPermissions")
        }
        #expect(scanned > 40)
    }

    /// F7m (2026-10-26) measured the host-initiated `mcp_call` control
    /// request on the spike's echo server: it never met `can_use_tool`, and it
    /// ran the tool past `--disallowedTools` and past a `permissions.deny`
    /// rule. Rejected — so no product code anywhere (every package, the app,
    /// the practice helper) sends one, nor `mcp_status`: neither may appear
    /// in code, only in comments.
    @Test func noProductCodeSendsMcpCall() throws {
        let root = LocalCaptures.repositoryRoot
        let folders = ["Packages/GlintCore/Sources", "Packages/GlintEngines/Sources", "Packages/GlintAccess/Sources",
                       "Packages/GlintUI/Sources", "App", "Practice"]
        var scanned: [String: Int] = [:]
        for folder in folders {
            let url = root.appending(path: folder)
            let files = try #require(FileManager.default.enumerator(at: url, includingPropertiesForKeys: nil),
                                     "\(folder) is not there")
            for case let file as URL in files where file.pathExtension == "swift" {
                scanned[folder, default: 0] += 1
                let text = try String(contentsOf: file, encoding: .utf8)
                let code = text.replacingOccurrences(of: #"/\*[\s\S]*?\*/"#, with: "", options: .regularExpression)
                    .split(separator: "\n", omittingEmptySubsequences: false)
                    .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//") }
                    .joined(separator: "\n")
                for request in ["mcp_call", "mcp_status"] {
                    #expect(!code.contains(request), "\(folder)/\(file.lastPathComponent) names \(request) in code")
                }
            }
        }
        for folder in folders {
            #expect(scanned[folder, default: 0] > 0, "nothing scanned in \(folder)")
        }
        #expect(scanned.values.reduce(0, +) > 300)
    }
}
