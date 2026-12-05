//  ActInitTests.swift — the act invariant on every init and status (M8 §0.2),
//  and the name rules a binding must pass (S8, S18, P6).
//
//  Each case is the act fixture's init with one thing changed, so a test
//  fails for the one reason it names.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("The act invariant")
struct ActInitTests {
    static let cwd = ActWireFixtures.cwdPlaceholder

    static func expectation(_ purpose: ActRecipe.Purpose = .act(ActTestTargets.linear(otherServers: [],
                                                                                        otherTools: [])))
        -> ActInvariant.Expectation
    {
        ActInvariant.Expectation(purpose: purpose, workingDirectory: cwd, model: "haiku")
    }

    /// The act fixture's init, with `edit` applied to its JSON.
    static func initEvent(_ edit: ((inout [String: Any]) -> Void)? = nil) -> InitEvent? {
        guard var object = try? JSONSerialization.jsonObject(with: Data(ActWireFixtures.actInit[0].utf8))
            as? [String: Any]
        else { return nil }
        edit?(&object)
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let line = String(data: data, encoding: .utf8)
        else { return nil }
        return parseAll([line]).inits.first
    }

    static func verdict(_ edit: ((inout [String: Any]) -> Void)? = nil,
                        _ expectation: ActInvariant.Expectation = expectation()) -> ActInvariant.Verdict?
    {
        initEvent(edit).map { ActInvariant.check($0, expectation) }
    }

    static var linear: [String: Any] { ["name": "claude.ai Linear", "status": "connected", "source": "claudeai"] }

    @Test func theFixturesInitPasses() {
        #expect(Self.verdict() == .pass)
    }

    // MARK: Refused at once

    @Test func memoryPathsRefuse() {
        #expect(Self.verdict { $0["memory_paths"] = ["auto": "/Users/tester/.claude/projects/x/memory/"] }
            == .refuse(.invariant("memory_paths is not empty")))
    }

    @Test func anotherWorkingFolderRefuses() {
        #expect(Self.verdict { $0["cwd"] = "/Users/tester/project" }
            == .refuse(.invariant("the working folder is not the act's own")))
        #expect(Self.verdict { $0.removeValue(forKey: "cwd") }
            == .refuse(.invariant("the working folder is not the act's own")))
    }

    /// A model of another family refuses, as before; a model id in a form
    /// Glint does not read is reported, never refused (CA-4).
    @Test func anotherModelRefusesAndAnUnreadFormIsReported() throws {
        #expect(Self.verdict { $0["model"] = "claude-opus-5" } == .refuse(.invariant("the model is not the one asked for")))
        #expect(Self.verdict { $0["model"] = "claude-sonnet-5" } == .refuse(.invariant("the model is not the one asked for")))
        for unread in ["claude-haikuish-1", "anthropic.claude-haiku-4-5-v1:0", "haiku-4.5", "claude-4-5-haiku", "gpt-x"] {
            #expect(Self.verdict { $0["model"] = unread } == .pass, "\(unread)")
            let event = try #require(Self.initEvent { $0["model"] = unread })
            #expect(ActInvariant.warnings(event, Self.expectation()).modelUnread, "\(unread)")
        }
        #expect(Self.verdict { $0.removeValue(forKey: "model") } == .pass)
        // The CLI's own id, as measured: nothing to report.
        let measured = try #require(Self.initEvent())
        #expect(ActInvariant.warnings(measured, Self.expectation()) == ActInvariant.Warnings())
    }

    /// Discovery sends no model message, so its model is never checked or
    /// reported (CA-4).
    @Test func discoveryChecksNoModel() throws {
        let discovery = Self.expectation(.discovery)
        #expect(Self.verdict({ $0["model"] = "claude-opus-5" }, discovery) == .pass)
        let event = try #require(Self.initEvent { $0["model"] = "weird" })
        #expect(!ActInvariant.warnings(event, discovery).modelUnread)
    }

    /// The CLI-capability re-check, since the owner's O3 (2026-11-26): a
    /// capability the recipe was measured with that is gone is reported,
    /// never refused — act mode relies on none of them — and ones a newer CLI
    /// adds are allowed, as since 2026-11-17 (CA-1).
    @Test func aMissingCapabilityIsReportedNotRefused() throws {
        let edits: [(([String: Any]) -> [String: Any], [String])] = [
            ({ var o = $0; o["capabilities"] = ["interrupt_receipt_v1", "interrupt_cancel_queued_v1", "msg_lifecycle_v1",
                                                 "host_tool_call_v1"]; return o }, []),
            ({ var o = $0; o["capabilities"] = ["interrupt_receipt_v1", "interrupt_cancel_queued_v1"]; return o },
             ["msg_lifecycle_v1"]),
            ({ var o = $0; o["capabilities"] = ["interrupt_receipt_v1"]; return o },
             ["interrupt_cancel_queued_v1", "msg_lifecycle_v1"]),
            ({ var o = $0; o.removeValue(forKey: "capabilities"); return o },
             ["interrupt_cancel_queued_v1", "interrupt_receipt_v1", "msg_lifecycle_v1"]),
            ({ var o = $0; o["capabilities"] = ["interrupt_receipt_v1", "interrupt_cancel_queued_v1", "msg_lifecycle_v2"]
                return o }, ["msg_lifecycle_v1"]),
        ]
        for (edit, missing) in edits {
            #expect(Self.verdict { $0 = edit($0) } == .pass, "\(missing)")
            let event = try #require(Self.initEvent { $0 = edit($0) })
            #expect(ActInvariant.warnings(event, Self.expectation()).missingCapabilities == missing)
            #expect(ActInvariant.warnings(event, Self.expectation()).isEmpty == missing.isEmpty)
        }
    }

    @Test func needsAuthRefusesAtOnce() {
        for status in ["needs-auth", "failed", "disabled"] {
            var entry = Self.linear
            entry["status"] = status
            #expect(Self.verdict { $0["mcp_servers"] = [entry] }
                == .refuse(.reconnect(server: "claude.ai Linear", status: status)))
        }
    }

    /// A status word Glint does not know — or none — is read as `pending`
    /// (CA-6): waited for, never called, and named for what a wait that runs
    /// out says.
    @Test func anUnknownStatusIsReadAsPending() throws {
        for edit: (inout [String: Any]) -> Void in [{ $0["status"] = "warming" }, { $0.removeValue(forKey: "status") }] {
            var entry = Self.linear
            edit(&entry)
            #expect(Self.verdict { $0["mcp_servers"] = [entry] } == .waitForConnector)
            let event = try #require(Self.initEvent { $0["mcp_servers"] = [entry] })
            #expect(ActInvariant.hasUnknownStatus(event, servers: ["claude.ai Linear"]))
            #expect(ActInvariant.warnings(event, Self.expectation()).unknownStatuses == 1)
        }
        for known in ["connected", "pending"] {
            var entry = Self.linear
            entry["status"] = known
            let event = try #require(Self.initEvent { $0["mcp_servers"] = [entry] })
            #expect(!ActInvariant.hasUnknownStatus(event, servers: ["claude.ai Linear"]), "\(known)")
            #expect(ActInvariant.warnings(event, Self.expectation()).unknownStatuses == 0, "\(known)")
        }
        #expect(!ActInvariant.hasUnknownStatus(nil, servers: ["claude.ai Linear"]))
    }

    /// Trust rests on `source`, never on a name a user's own server could
    /// share (research §2.4 rule 2). When the whole `init` names no account
    /// connector's source and the bound one is named as the CLI names those
    /// (`claude.ai …`), or no entry carries a source at all, it is Claude Code
    /// that changed the word (CA-5): refused in the changed words. Beside an
    /// account connector, a same-name server of another source is what it
    /// was.
    @Test func aSameNameServerOfAnotherSourceRefuses() {
        var entry = Self.linear
        entry["source"] = "user"
        #expect(Self.verdict { $0["mcp_servers"] = [entry] }
            == .refuse(.cliShape(ActInvariant.sourceChanged)))
        entry.removeValue(forKey: "source")
        #expect(Self.verdict { $0["mcp_servers"] = [entry] }
            == .refuse(.cliShape(ActInvariant.sourceChanged)))
        let notion: [String: Any] = ["name": "claude.ai Notion", "status": "connected", "source": "claudeai"]
        entry["source"] = "user"
        #expect(Self.verdict { $0["mcp_servers"] = [entry, notion] }
            == .refuse(.notAnAccountConnector(server: "claude.ai Linear")))
    }

    /// The bound connector connected, its tool gone, and tools listed under a
    /// prefix no server owns: the CLI names tools another way now (CA-5) —
    /// Claude Code changed, never "the tool is gone". Pending, it waits.
    @Test func aChangedToolPrefixIsClaudeCodeChanging() {
        let renamed = ["mcp__claude-ai-Linear__save_issue"]
        #expect(Self.verdict { $0["tools"] = renamed } == .refuse(.cliShape(ActInvariant.prefixChanged)))
        var pending = Self.linear
        pending["status"] = "pending"
        #expect(Self.verdict { $0["tools"] = renamed
            $0["mcp_servers"] = [pending] } != .refuse(.cliShape(ActInvariant.prefixChanged)))
        // No server tool at all: the tool is gone, as before.
        #expect(Self.verdict { $0["tools"] = [] as [String] } == .refuse(.toolMissing(tool: ActWireFixtures.toolName)))
    }

    /// `EndConversation`, exactly, is accepted beside the bound tool and
    /// reported (O7, CA-9); any other built-in still spends the respawn.
    @Test func endConversationIsAcceptedAndReported() throws {
        #expect(Self.verdict { $0["tools"] = [ActWireFixtures.toolName, "EndConversation"] } == .pass)
        #expect(Self.verdict { $0["tools"] = ["EndConversation", ActWireFixtures.toolName] } == .pass)
        let event = try #require(Self.initEvent { $0["tools"] = [ActWireFixtures.toolName, "EndConversation"] })
        #expect(ActInvariant.warnings(event, Self.expectation()).acceptedBuiltIns == ["EndConversation"])
        #expect(Self.verdict { $0["tools"] = [ActWireFixtures.toolName, "EndConversations"] }
            == .respawn(otherServers: [], otherTools: ["EndConversations"], reason: "other tools"))
        #expect(Self.verdict { $0["tools"] = [ActWireFixtures.toolName, "endconversation"] }
            == .respawn(otherServers: [], otherTools: ["endconversation"], reason: "other tools"))
        // Never instead of the bound tool.
        #expect(Self.verdict { $0["tools"] = ["EndConversation"] } == .refuse(.toolMissing(tool: ActWireFixtures.toolName)))
    }

    /// P6: a second workspace's connector gets ` (2)`; which is which is not
    /// known to be stable, so both refuse.
    @Test func collisionSuffixRefuses() {
        let second: [String: Any] = ["name": "claude.ai Linear (2)", "status": "connected", "source": "claudeai"]
        #expect(Self.verdict { $0["mcp_servers"] = [Self.linear, second] }
            == .refuse(.collision(server: "claude.ai Linear (2)")))
    }

    /// P6, the review's round 2: `mcp_servers` is exactly one entry with the
    /// bound name. A second entry with the very same name — of another source
    /// or of the same — is a list Glint cannot tell apart, whatever `tools`
    /// and the gate's source check would make of it.
    @Test func anExactDuplicateOfTheBoundNameRefuses() {
        var user = Self.linear
        user["source"] = "user"
        for second in [user, Self.linear] {
            #expect(Self.verdict { $0["mcp_servers"] = [Self.linear, second] }
                == .refuse(.collision(server: "claude.ai Linear")))
            #expect(Self.verdict { $0["mcp_servers"] = [second, Self.linear] }
                == .refuse(.collision(server: "claude.ai Linear")))
        }
    }

    @Test func sharedBaseNameRefuses() {
        let bound = ActInvariant.Expectation(
            purpose: .act(try! ActTarget(serverName: "claude.ai Slack", toolName: "mcp__claude_ai_Slack__slack_send_message_draft",
                                         constantInput: ["message": "message"], modelFilled: [ActFieldPath(key: "message")])),
            workingDirectory: Self.cwd, model: "haiku"
        )
        let first: [String: Any] = ["name": "claude.ai Slack", "status": "connected", "source": "claudeai"]
        let second: [String: Any] = ["name": "claude.ai Slack (3)", "status": "connected", "source": "claudeai"]
        #expect(Self.verdict({ $0["mcp_servers"] = [second, first]
            $0["tools"] = ["mcp__claude_ai_Slack__slack_send_message_draft"] }, bound)
            == .refuse(.collision(server: "claude.ai Slack (3)")))
    }

    @Test func theBoundToolMissingRefuses() {
        #expect(Self.verdict { $0["tools"] = [] as [String] } == .refuse(.toolMissing(tool: ActWireFixtures.toolName)))
    }

    /// `tools` is exactly the bound tool: listed twice is not that.
    @Test func theToolListIsTheBoundToolAlone() {
        #expect(Self.verdict { $0["tools"] = [ActWireFixtures.toolName, ActWireFixtures.toolName] }
            == .refuse(.unexpectedSetup("the tool list is not the bound tool alone")))
    }

    // MARK: Waited for (P4)

    @Test func pendingWaits() {
        var entry = Self.linear
        entry["status"] = "pending"
        #expect(Self.verdict { $0["mcp_servers"] = [entry] } == .waitForConnector)
        #expect(Self.verdict { $0["mcp_servers"] = [] as [Any]
            $0["tools"] = [] as [String] } == .waitForConnector)
    }

    // MARK: One free respawn (P5)

    @Test func extraServerRespawnsWithItDenied() {
        let notion: [String: Any] = ["name": "claude.ai Notion", "status": "connected", "source": "claudeai"]
        #expect(Self.verdict { $0["mcp_servers"] = [Self.linear, notion]
            $0["tools"] = [ActWireFixtures.toolName, "mcp__claude_ai_Notion__notion-search"] }
            == .respawn(otherServers: ["claude.ai Notion"], otherTools: [], reason: "1 other server(s)"))
    }

    /// A user's own remote server under the wildcard is a server like any
    /// other: denied by name on the respawn.
    @Test func aRemoteUserServerRespawnsWithItDenied() {
        let mine: [String: Any] = ["name": "my-remote", "status": "connected", "source": "user"]
        guard case let .respawn(servers, _, _) = Self.verdict({ $0["mcp_servers"] = [Self.linear, mine] }) else {
            Issue.record("not a respawn")
            return
        }
        #expect(servers == ["my-remote"])
    }

    @Test func extraToolRefusesAfterARespawn() {
        #expect(Self.verdict { $0["tools"] = [ActWireFixtures.toolName, "mcp__claude_ai_Linear__save_comment",
                                               "ListMcpResourcesTool"] }
            == .respawn(otherServers: [], otherTools: ["ListMcpResourcesTool", "mcp__claude_ai_Linear__save_comment"],
                        reason: "other tools"))
    }

    @Test func aToolWithAHostileNameRefusesAtOnce() {
        #expect(Self.verdict { $0["tools"] = [ActWireFixtures.toolName, "--dangerously-skip-permissions"] }
            == .refuse(.unexpectedSetup("a tool with a name Glint will not pass on")))
    }

    @Test func autoModeRespawns() {
        #expect(Self.verdict { $0["permissionMode"] = "auto" }
            == .respawn(otherServers: [], otherTools: [], reason: "permission mode"))
        #expect(Self.verdict { $0.removeValue(forKey: "permissionMode") }
            == .respawn(otherServers: [], otherTools: [], reason: "permission mode"))
    }

    /// Built-in plugins — 2.1.323's shape, every one `path: builtin` and a
    /// `<name>@builtin` source — spend the one free respawn, which turns them
    /// off (ENGINES §4f).
    @Test func builtInPluginsRespawn() {
        #expect(Self.verdict { $0["plugins"] = [Self.builtIn("cc-plugin-new@builtin")] }
            == .respawn(otherServers: [], otherTools: [], reason: "built-in plugins"))
        #expect(Self.verdict { $0["plugins"] = ClaudeBuiltInPlugins.measured.map(Self.builtIn) }
            == .respawn(otherServers: [], otherTools: [], reason: "built-in plugins"))
    }

    /// **A plugin that is not a built-in is never learned**: refused at once,
    /// no respawn — the 2.1.278 string shape, an installed plugin, a built-in
    /// path with a source that fails the strict check, one with no source
    /// whose name would not make a built-in's, or one among built-ins.
    @Test func aPluginThatIsNotBuiltInRefusesAtOnce() {
        let notBuiltIn: [[Any]] = [
            ["a-mod"],
            [["name": "a-mod", "path": "/Users/tester/.claude/plugins/a-mod", "source": "a-mod@market"]],
            [["name": "a-mod", "path": "builtin", "source": "a-mod@market"]],
            [["name": "x", "path": "builtin", "source": "--settings@builtin"]],
            [["name": "x", "path": "/plugins/x", "source": "x@builtin"]],
            [["name": "x", "path": "/plugins/x"]],
            [["name": "X", "path": "builtin"]],
            [["name": "--settings", "path": "builtin"]],
            [["path": "builtin"]],
            [["name": "x", "path": "builtin", "source": 7]],
            [Self.builtIn("cc-plugin-new@builtin"), ["name": "a-mod", "path": "/p", "source": "a-mod@market"]],
            [Self.builtIn("cc-plugin-new@builtin"), "a-mod"],
        ]
        for plugins in notBuiltIn {
            #expect(Self.verdict { $0["plugins"] = plugins } == .refuse(.unexpectedSetup("plugins")), "\(plugins)")
        }
    }

    /// A built-in listed with no `source` (CR-4, lane A's fix round) is tried
    /// as `<name>@builtin`: the act's one respawn turns it off, as it would a
    /// listed source — alone or beside built-ins that list theirs. Until that
    /// fix the first row refused at once, `unexpectedSetup("plugins")`.
    @Test func aBuiltInWithNoSourceSpendsTheOneRespawn() {
        let sourceless: [[Any]] = [
            [["name": "x", "path": "builtin"]],
            [["name": "cc-plugin-new", "path": "builtin", "source": NSNull()]],
            [Self.builtIn("cc-plugin-a@builtin"), ["name": "cc-plugin-new", "path": "builtin"]],
        ]
        for plugins in sourceless {
            #expect(Self.verdict { $0["plugins"] = plugins }
                == .respawn(otherServers: [], otherTools: [], reason: "built-in plugins"), "\(plugins)")
        }
    }

    /// A built-in, as 2.1.323 lists one.
    static func builtIn(_ source: String) -> [String: Any] {
        ["name": String(source.dropLast("@builtin".count)), "path": "builtin", "source": source]
    }

    // MARK: Status lines (S9)

    @Test func statusModeChangeRefuses() {
        let expectation = Self.expectation()
        #expect(ActInvariant.check(StatusEvent(status: nil, permissionMode: "acceptEdits"), expectation)
            == .refuse(.modeChanged))
        #expect(ActInvariant.check(StatusEvent(status: nil, permissionMode: "bypassPermissions"), expectation)
            == .refuse(.modeChanged))
        #expect(ActInvariant.check(StatusEvent(status: "requesting", permissionMode: nil), expectation) == .pass)
        #expect(ActInvariant.check(StatusEvent(status: nil, permissionMode: "default"), expectation) == .pass)
    }

    // MARK: Learn and discovery

    @Test func learnAssertsDontAsk() {
        let learn = Self.expectation(.learn(ActTestTargets.linear(otherServers: [], otherTools: [])))
        #expect(Self.verdict({ $0["permissionMode"] = "dontAsk" }, learn) == .pass)
        #expect(Self.verdict({ _ in }, learn) == .respawn(otherServers: [], otherTools: [], reason: "permission mode"))
        #expect(ActInvariant.check(StatusEvent(status: nil, permissionMode: "default"), learn) == .refuse(.modeChanged))
    }

    @Test func discoveryChecksTheCommonInvariant() throws {
        let discovery = Self.expectation(.discovery)
        let event = try #require(parseAll(ActWireFixtures.discoveryInit).inits.first)
        #expect(ActInvariant.check(event, discovery) == .pass)
        #expect(Self.verdict({ $0["plugins"] = ["a-mod"] }, discovery) == .refuse(.unexpectedSetup("plugins")))
        // Built-ins are discovery's one respawn, with no lists to refresh.
        #expect(Self.verdict({ $0["plugins"] = [Self.builtIn("cc-plugin-new@builtin")] }, discovery)
            == .respawn(otherServers: [], otherTools: [], reason: "built-in plugins"))
        #expect(Self.verdict({ $0["permissionMode"] = "auto" }, discovery) == .refuse(.modeChanged))
        #expect(Self.verdict({ $0["memory_paths"] = ["auto": "/m"] }, discovery)
            == .refuse(.invariant("memory_paths is not empty")))
    }

    /// The discovery fixture's connectors: three bindable, one that needs
    /// signing in again, each with its own tools by prefix.
    @Test func discoveryListsAccountConnectorsWithTheirTools() throws {
        let event = try #require(parseAll(ActWireFixtures.discoveryInit).inits.first)
        guard case let .servers(servers, others) = ClaudeActSession.discovered(event) else {
            Issue.record("no servers")
            return
        }
        #expect(others.isEmpty)
        #expect(servers.map(\.name) == ["claude.ai Linear", "claude.ai Notion", "claude.ai Slack", "claude.ai Gmail"])
        #expect(servers.map(\.bindable) == [true, true, true, false])
        #expect(servers[0].tools == ["mcp__claude_ai_Linear__list_issues", "mcp__claude_ai_Linear__save_comment",
                                     "mcp__claude_ai_Linear__save_issue"])
        #expect(servers[3].tools.isEmpty)
    }

    /// P6: a connector whose name another server's entry repeats exactly is
    /// never offered — of another source or of the same.
    @Test func aDuplicatedNameIsNotBindable() {
        for source in ["user", "claudeai"] {
            let event = InitEvent(sessionID: nil, model: nil, cliVersion: nil, apiKeySource: nil,
                                  tools: ["mcp__claude_ai_Linear__save_issue"],
                                  mcpServers: ["claude.ai Linear", "claude.ai Linear"],
                                  plugins: [], capabilities: [],
                                  servers: [MCPServerEntry(name: "claude.ai Linear", status: "connected",
                                                           source: "claudeai"),
                                            MCPServerEntry(name: "claude.ai Linear", status: "connected",
                                                           source: source)])
            guard case let .servers(servers, _) = ClaudeActSession.discovered(event) else {
                Issue.record("no servers")
                return
            }
            #expect(!servers.isEmpty)
            #expect(servers.allSatisfy { !$0.bindable }, "a duplicated name was offered (\(source))")
        }
    }

    /// A server whose tool fails the name rule is never offered (S18).
    @Test func aServerWithAnOddToolNameIsNotBindable() {
        let event = InitEvent(sessionID: nil, model: nil, cliVersion: nil, apiKeySource: nil,
                              tools: ["mcp__claude_ai_Linear__save issue"], mcpServers: ["claude.ai Linear"],
                              plugins: [], capabilities: [],
                              servers: [MCPServerEntry(name: "claude.ai Linear", status: "connected", source: "claudeai")])
        guard case let .servers(servers, _) = ClaudeActSession.discovered(event) else {
            Issue.record("no servers")
            return
        }
        #expect(servers.first?.bindable == false)
    }
}

@Suite("Binding names")
struct ActTargetTests {
    @Test func toolNamesFollowTheCLIsRule() {
        #expect(ActNames.isToolName("mcp__claude_ai_Linear__save_issue"))
        #expect(ActNames.isToolName("mcp__claude_ai_Notion__notion-create-pages"))
        #expect(!ActNames.isToolName("Bash"))
        #expect(!ActNames.isToolName("mcp__claude_ai_Linear__save issue"))
        #expect(!ActNames.isToolName("mcp__claude_ai_Linear__" + String(repeating: "x", count: 65)))
        #expect(!ActNames.isToolName("mcp__claude_ai_Linear__save_issue\n--debug"))
    }

    @Test func serverNamesNormaliseAsTheCLIDoes() {
        #expect(ActNames.normalised("claude.ai Linear") == "claude_ai_Linear")
        #expect(ActNames.prefix(of: "claude.ai Linear") == "mcp__claude_ai_Linear__")
        #expect(ActNames.normalised("claude.ai Slack (2)") == "claude_ai_Slack__2_")
        #expect(ActNames.base("claude.ai Slack (2)") == "claude.ai Slack")
        #expect(ActNames.base("claude.ai Slack") == "claude.ai Slack")
    }

    @Test func ambiguousNamesRefuseToBind() {
        for name in ["claude.ai Slack (2)", "my__server", "trailing_", ""] {
            #expect(ActNames.isAmbiguous(name), "\(name)")
            #expect(throws: ActTargetProblem.ambiguousServerName) {
                try ActTarget(serverName: name, toolName: "mcp__x__y", constantInput: [:], modelFilled: [])
            }
        }
        #expect(!ActNames.isAmbiguous("claude.ai Linear"))
    }

    @Test func aTargetIsCheckedWhenMade() {
        #expect(throws: ActTargetProblem.badToolName) {
            try ActTarget(serverName: "claude.ai Linear", toolName: "save_issue", constantInput: [:], modelFilled: [])
        }
        #expect(throws: ActTargetProblem.toolNotOfServer) {
            try ActTarget(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Notion__notion-search",
                          constantInput: [:], modelFilled: [])
        }
        #expect(throws: ActTargetProblem.inputNotAnObject) {
            try ActTarget(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                          constantInput: ["a"], modelFilled: [])
        }
        #expect(throws: ActTargetProblem.placeholderMissing("title")) {
            try ActTarget(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                          constantInput: ["title": "Ship it"], modelFilled: [ActFieldPath(key: "title")])
        }
        #expect(throws: ActTargetProblem.badModelFilledPath("title")) {
            try ActTarget(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                          constantInput: ["title": "title"],
                          modelFilled: [ActFieldPath(key: "title"), ActFieldPath(key: "title")])
        }
        #expect(throws: ActTargetProblem.badOtherTool) {
            try ActTarget(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                          constantInput: [:], modelFilled: [], otherTools: ["--debug"])
        }
        #expect(throws: ActTargetProblem.badOtherTool) {
            try ActTarget(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                          constantInput: [:], modelFilled: [], otherTools: ["mcp__claude_ai_Linear__save_issue"])
        }
    }

    /// A nested model-filled field, as Notion's page title is: its
    /// placeholder is its own name, and a path that ends in an index has none.
    @Test func nestedPathsCarryTheirOwnNameAsPlaceholder() throws {
        let path = ActFieldPath([.key("pages"), .index(0), .key("properties"), .key("title")])
        #expect(path.placeholder == "title")
        #expect(path.description == "pages.[0].properties.title")
        let target = try ActTarget(serverName: "claude.ai Notion", toolName: "mcp__claude_ai_Notion__notion-create-pages",
                                   constantInput: ["pages": [["properties": ["title": "title"]]]],
                                   modelFilled: [path])
        #expect(target.modelFilled == [path])
        #expect(ActFieldPath([.key("pages"), .index(0)]).placeholder == nil)
    }

    /// The bound server's tools are found by its prefix — and not at all when
    /// another listed server's prefix overlaps it (P6).
    @Test func toolsOfAServerAreItsPrefixOnlyAndRefusedWhenAmbiguous() {
        let tools = ["mcp__claude_ai_Linear__save_issue", "mcp__claude_ai_Notion__notion-search", "EndConversation"]
        #expect(ActNames.tools(of: "claude.ai Linear", in: tools, servers: ["claude.ai Linear", "claude.ai Notion"])
            == ["mcp__claude_ai_Linear__save_issue"])
        #expect(ActNames.tools(of: "claude.ai Linear", in: tools, servers: ["claude.ai Linear", "claude.ai Linear__x"])
            == nil)
    }
}

// MARK: - An act conversation (the owner's block of 2026-11-12)

/// `ActInvariant.checkConversation` on the conversation fixture's init with
/// one thing changed — the one its pre-flight `/clear` brings, and the one
/// after every message (M1 c).
@Suite("The act invariant for a conversation")
struct ActConversationInitTests {
    static let loaded = [ActChat.listIssues, ActChat.listTeams, ActChat.saveIssue]

    static func expectation(_ scope: ActConversationScope = ActChat.scope(), model: String = "sonnet")
        -> ActInvariant.Expectation
    {
        ActInvariant.Expectation(purpose: .conversation(scope), workingDirectory: ActInitTests.cwd, model: model)
    }

    /// The conversation fixture's init as the recipe leaves it — the Never
    /// tool gone — with `edit` applied.
    static func verdict(_ edit: ((inout [String: Any]) -> Void)? = nil,
                        _ expectation: ActInvariant.Expectation = expectation()) -> ActInvariant.Verdict?
    {
        let line = ActChat.edited(ActWireFixtures.chatInit[0]) { object in
            object["tools"] = loaded
            edit?(&object)
        }
        return parseAll([line]).inits.first.map { ActInvariant.check($0, expectation) }
    }

    static var linear: [String: Any] { ["name": ActChat.linear, "status": "connected", "source": "claudeai"] }

    /// The conversation fixture's init as `verdict` reads it, parsed.
    static func initEvent(_ edit: ((inout [String: Any]) -> Void)? = nil) -> InitEvent? {
        let line = ActChat.edited(ActWireFixtures.chatInit[0]) { object in
            object["tools"] = loaded
            edit?(&object)
        }
        return parseAll([line]).inits.first
    }

    /// Every loaded tool, or fewer — a vendor may have dropped one since
    /// discovery — passes.
    @Test func passWithWhatTheProcessLoaded() {
        #expect(Self.verdict() == .pass)
        #expect(Self.verdict { $0["tools"] = [ActChat.saveIssue] } == .pass)
        #expect(Self.verdict { $0["tools"] = [ActChat.listTeams] } == .pass)
    }

    @Test func pendingWaitsAndAbsentWaits() {
        var entry = Self.linear
        entry["status"] = "pending"
        #expect(Self.verdict { $0["mcp_servers"] = [entry] } == .waitForConnector)
        #expect(Self.verdict { $0["mcp_servers"] = [] as [Any]
            $0["tools"] = [] as [String] } == .waitForConnector)
    }

    /// Every connection must be connected: two named, one pending, waits —
    /// and the wait's end names the one that is not.
    @Test func everyNamedConnectionIsWaitedFor() throws {
        let both = try ActConversationScope(servers: [ActChat.linear, ActChat.slack], allowed: [ActChat.listTeams],
                                            asked: [ActChat.sendMessage], never: [], otherServers: [])
        let slack: [String: Any] = ["name": ActChat.slack, "status": "pending", "source": "claudeai"]
        #expect(Self.verdict({ $0["mcp_servers"] = [Self.linear, slack]
            $0["tools"] = [ActChat.listTeams] }, Self.expectation(both)) == .waitForConnector)
        let event = try #require(parseAll([ActChat.edited(ActWireFixtures.chatInit[0]) {
            $0["mcp_servers"] = [Self.linear, slack]
        }]).inits.first)
        #expect(ActInvariant.firstNotConnected(event, scope: both) == ActChat.slack)
        #expect(ActInvariant.firstNotConnected(nil, scope: both) == ActChat.linear)
        var connected = slack
        connected["status"] = "connected"
        #expect(Self.verdict({ $0["mcp_servers"] = [Self.linear, connected]
            $0["tools"] = [ActChat.listTeams, ActChat.sendMessage] }, Self.expectation(both)) == .pass)
    }

    @Test func reconnectStatusesRefuse() {
        for status in ["needs-auth", "failed", "disabled"] {
            var entry = Self.linear
            entry["status"] = status
            #expect(Self.verdict { $0["mcp_servers"] = [entry] }
                == .refuse(.reconnect(server: ActChat.linear, status: status)))
        }
        // A word Glint does not know is read as `pending` (CA-6).
        var odd = Self.linear
        odd["status"] = "rebooting"
        #expect(Self.verdict { $0["mcp_servers"] = [odd] } == .waitForConnector)
        // The connection, named as the CLI names account connectors, with no
        // account connector's source anywhere: the word changed (CA-5).
        var local = Self.linear
        local["source"] = "dynamic"
        #expect(Self.verdict { $0["mcp_servers"] = [local] } == .refuse(.cliShape(ActInvariant.sourceChanged)))
        var renamed = local
        renamed["name"] = "my Linear"
        #expect(Self.verdict { $0["mcp_servers"] = [Self.linear, renamed] }
            != .refuse(.cliShape(ActInvariant.sourceChanged)))
    }

    /// A connection connected with none of its tools listed, beside tools no
    /// server owns: the prefix changed (CA-5).
    @Test func aChangedToolPrefixIsClaudeCodeChanging() {
        #expect(Self.verdict { $0["tools"] = Self.loaded.map { $0.replacingOccurrences(of: "claude_ai", with: "claude-ai") } }
            == .refuse(.cliShape(ActInvariant.prefixChanged)))
    }

    /// `EndConversation` beside the connection's tools passes (O7, CA-9);
    /// another built-in still respawns disallowed.
    @Test func endConversationIsAccepted() {
        #expect(Self.verdict { $0["tools"] = Self.loaded + ["EndConversation"] } == .pass)
        #expect(Self.verdict { $0["tools"] = Self.loaded + ["ListMcpResourcesTool", "EndConversation"] }
            == .respawn(otherServers: ["claude.ai Gmail", "claude.ai Notion", "claude.ai Slack"],
                        otherTools: ["ListMcpResourcesTool"], reason: "other tools"))
    }

    /// After a message (M1 c, CA-15): a tool of a connection already checked,
    /// new since the pre-flight, joins the scope; a new server, a new mode, a
    /// Never tool or a tool of no connection still ends it.
    @Test func aLateToolJoinsAndAnythingElseEnds() throws {
        let late = "mcp__claude_ai_Linear__save_project"
        func checkLate(_ edit: @escaping (inout [String: Any]) -> Void) throws -> ActInvariant.LateVerdict {
            let event = try #require(Self.initEvent(edit))
            return ActInvariant.checkLate(event, scope: ActChat.scope(), Self.expectation())
        }
        #expect(try checkLate { _ in } == .pass(joined: []))
        #expect(try checkLate { $0["tools"] = Self.loaded + [late] } == .pass(joined: [late]))
        let widened = try #require(ActChat.scope().joining([late]))
        #expect(widened.loaded.contains(late) && !widened.asked.contains(late) && !widened.allowed.contains(late))
        #expect(ActRecipe.settings(.conversation(widened)) == ActRecipe.settings(.conversation(ActChat.scope())))
        // A Never tool listed, a new server, a new mode, a built-in: ended.
        #expect(try checkLate { $0["tools"] = Self.loaded + [ActChat.deleteIssue] }
            == .refuse(.unexpectedSetup("a disallowed tool is listed")))
        let asana: [String: Any] = ["name": "claude.ai Asana", "status": "connected", "source": "claudeai"]
        #expect(try checkLate { $0["mcp_servers"] = [Self.linear, asana] } == .refuse(.unexpectedSetup("an init after the message")))
        #expect(try checkLate { $0["permissionMode"] = "acceptEdits" } == .refuse(.unexpectedSetup("an init after the message")))
        #expect(try checkLate { $0["tools"] = Self.loaded + ["ListMcpResourcesTool"] }
            == .refuse(.unexpectedSetup("an init after the message")))
        #expect(try checkLate { $0["tools"] = Self.loaded + ["--x"] }
            == .refuse(.unexpectedSetup("a tool with a name Glint will not pass on")))
        // A late tool whose name the scope will not take: ended.
        #expect(try checkLate { $0["tools"] = Self.loaded + ["mcp__claude_ai_Linear__" + String(repeating: "x", count: 65)] }
            == .refuse(.unexpectedSetup("a tool Glint will not hold")))
    }

    /// An extra server: one free respawn with it denied by name.
    @Test func anExtraServerRespawns() {
        let asana: [String: Any] = ["name": "claude.ai Asana", "status": "connected", "source": "claudeai"]
        #expect(Self.verdict { $0["mcp_servers"] = [Self.linear, asana]
            $0["tools"] = Self.loaded + ["mcp__claude_ai_Asana__create_task"] }
            == .respawn(otherServers: ["claude.ai Asana", "claude.ai Gmail", "claude.ai Notion", "claude.ai Slack"],
                        otherTools: [], reason: "1 other server(s)"))
    }

    /// **A tool new since discovery is disallowed, never adopted**; one no
    /// server owns likewise.
    @Test func aNewToolOrAnUnattributedOneRespawnsDisallowed() {
        #expect(Self.verdict { $0["tools"] = Self.loaded + ["mcp__claude_ai_Linear__save_project"] }
            == .respawn(otherServers: ["claude.ai Gmail", "claude.ai Notion", "claude.ai Slack"],
                        otherTools: ["mcp__claude_ai_Linear__save_project"], reason: "other tools"))
        #expect(Self.verdict { $0["tools"] = Self.loaded + ["ListMcpResourcesTool"] }
            == .respawn(otherServers: ["claude.ai Gmail", "claude.ai Notion", "claude.ai Slack"],
                        otherTools: ["ListMcpResourcesTool"], reason: "other tools"))
        // After the respawn the scope disallows it: listed all the same, the
        // CLI did not take it out, and no second respawn will.
        let refreshed = ActChat.scope().refreshed(otherServers: [], otherTools: ["mcp__claude_ai_Linear__save_project"])
        #expect(refreshed.map { Self.verdict({ $0["tools"] = Self.loaded + ["mcp__claude_ai_Linear__save_project"] },
                                             Self.expectation($0)) }
            == .refuse(.unexpectedSetup("a disallowed tool is listed")))
    }

    /// A Never tool the CLI lists all the same refuses at once.
    @Test func aListedNeverToolRefuses() {
        #expect(Self.verdict { $0["tools"] = Self.loaded + [ActChat.deleteIssue] }
            == .refuse(.unexpectedSetup("a disallowed tool is listed")))
    }

    @Test func aHostileNameRefuses() {
        #expect(Self.verdict { $0["tools"] = Self.loaded + ["--dangerously-skip-permissions"] }
            == .refuse(.unexpectedSetup("a tool with a name Glint will not pass on")))
    }

    @Test func aCollisionRefuses() {
        let twin: [String: Any] = ["name": "claude.ai Linear (2)", "status": "connected", "source": "claudeai"]
        #expect(Self.verdict { $0["mcp_servers"] = [Self.linear, twin] }
            == .refuse(.collision(server: "claude.ai Linear (2)")))
        #expect(Self.verdict { $0["mcp_servers"] = [Self.linear, Self.linear] }
            == .refuse(.collision(server: ActChat.linear)))
        let overlapping: [String: Any] = ["name": "claude.ai Linear__x", "status": "connected", "source": "claudeai"]
        #expect(Self.verdict { $0["mcp_servers"] = [Self.linear, overlapping] }
            == .refuse(.collision(server: ActChat.linear)))
    }

    /// The model is the conversation's: haiku's init refuses a sonnet
    /// expectation, and the CLI's own full id passes.
    @Test func theWrongModelRefuses() {
        #expect(Self.verdict { $0["model"] = "claude-haiku-4-5-20251001" }
            == .refuse(.invariant("the model is not the one asked for")))
        #expect(Self.verdict { $0["model"] = "claude-sonnet-5" } == .pass)
    }

    @Test func aListedTwiceOrNothingListedRefuses() {
        #expect(Self.verdict { $0["tools"] = [ActChat.saveIssue, ActChat.saveIssue] }
            == .refuse(.unexpectedSetup("a tool is listed twice")))
        #expect(Self.verdict { $0["tools"] = [] as [String] } == .refuse(.toolMissing(tool: ActChat.listIssues)))
    }

    @Test func theModeAndPluginsRespawn() {
        #expect(Self.verdict { $0["permissionMode"] = "acceptEdits" }
            == .respawn(otherServers: ["claude.ai Gmail", "claude.ai Notion", "claude.ai Slack"], otherTools: [],
                        reason: "permission mode"))
        #expect(Self.verdict { $0["plugins"] = [ActInitTests.builtIn("cc-plugin-new@builtin")] }
            == .respawn(otherServers: ["claude.ai Gmail", "claude.ai Notion", "claude.ai Slack"], otherTools: [],
                        reason: "built-in plugins"))
        // Not a built-in: never learned, refused at once.
        #expect(Self.verdict { $0["plugins"] = ["a-mod"] } == .refuse(.unexpectedSetup("plugins")))
        #expect(ActInvariant.check(StatusEvent(status: nil, permissionMode: "acceptEdits"), Self.expectation())
            == .refuse(.modeChanged))
    }

    /// The shared checks hold for a conversation too.
    @Test func theCommonInvariantHolds() {
        #expect(Self.verdict { $0["memory_paths"] = ["auto": "/x"] } == .refuse(.invariant("memory_paths is not empty")))
        // A capability gone is reported, not refused (O3, CA-1).
        #expect(Self.verdict { $0["capabilities"] = ["interrupt_receipt_v1"] } == .pass)
        #expect(Self.verdict { $0["cwd"] = "/tmp/elsewhere" }
            == .refuse(.invariant("the working folder is not the act's own")))
    }
}
