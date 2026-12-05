//  ActBindingTargetTests.swift — lane B's bindings as the act session takes
//  them (M8): GlintCore builds the binding, its constant and the card's
//  object; GlintEngines' `ActTarget`, `ActMessage` and `ActRules.fit` are
//  the gate that holds them. Each side is tested alone in its own package;
//  this is the join, so a binding the rules make is one the gate takes.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

private func bound(_ verdict: ActFieldsVerdict) throws -> ActBinding {
    guard case let .bindable(binding) = verdict else { throw Refused(verdict: verdict) }
    return binding
}

private struct Refused: Error {
    let verdict: ActFieldsVerdict
}

private func bindings() throws -> [ActBinding] {
    func field(_ path: ActFieldPath, _ fieldClass: ActFieldClass, _ kind: ActFieldKind = .string) -> ActField {
        ActField(path: path, fieldClass: fieldClass, kind: kind)
    }
    func table(_ table: ActKnownTable, _ fields: [ActField]) throws -> ActBinding {
        try bound(ActFields.bind(engine: .claude, serverName: table.serverName, toolName: table.toolName,
                                 knownTable: table, fields: fields, label: "Label", mode: .manual))
    }
    let key = ActFieldPath.init(key:)
    return try [
        table(.linearSaveIssueCreate, [field(key("title"), .modelFilled), field(key("description"), .modelFilled),
                                       field(key("team"), .frozen("ENG")),
                                       field(key("labels"), .frozen(["bug"]), .array)]),
        table(.notionCreatePagesDraft, [
            field(ActFieldPath([.key("pages"), .index(0), .key("properties"), .key("title")]), .modelFilled),
            field(ActFieldPath([.key("pages"), .index(0), .key("content")]), .modelFilled),
        ]),
        table(.slackSendMessageDraft, [field(key("channel_id"), .frozen("C0123ABCD")), field(key("message"), .modelFilled)]),
        table(.slackSendMessage, [field(key("channel_id"), .frozen("C0123ABCD")), field(key("message"), .modelFilled)]),
        bound(ActFields.bind(engine: .claude, serverName: "claude.ai Tracker",
                             toolName: "mcp__claude_ai_Tracker__create_task", knownTable: nil,
                             fields: [field(key("name"), .modelFilled), field(key("list_id"), .frozen("901")),
                                      field(key("notify_all"), .frozen(false), .boolean)],
                             label: "Inbox", mode: .manual)),
    ]
}

@Suite("Lane B's bindings and the act session's gate")
struct ActBindingTargetTests {
    /// GlintCore's copy of the CLI's naming is GlintEngines' `ActNames`, rule
    /// for rule.
    @Test func theTwoNameRulesAgree() {
        for server in ["claude.ai Linear", "claude.ai Google Drive", "Café-1", "a b", "x__y", "claude.ai Tracker (2)",
                       "", "claude.ai Tracker_", "UPPER lower", "😀 emoji", "a.b", "claude.ai  Linear", "x (12)"]
        {
            #expect(ActFields.toolPrefix(of: server) == ActNames.prefix(of: server), "\(server)")
            #expect(ActFields.isAmbiguous(server) == ActNames.isAmbiguous(server), "\(server)")
        }
        for name in ["title", "a.b-c_d", "", "a b", String(repeating: "x", count: 64), String(repeating: "x", count: 65)] {
            #expect(ActFields.isFieldName(name) == ActNames.isFieldName(name), "\(name)")
        }
    }

    /// Every binding the rules make becomes the act session's target, its
    /// act message, and a card object the gate's own fit takes — and a card
    /// object with a frozen value changed, the gate refuses.
    @Test func everyBindingMakesATargetTheGateTakes() throws {
        for binding in try bindings() {
            let constant = try #require(binding.constantInput)
            let target = try ActTarget(serverName: binding.serverName, toolName: binding.toolName,
                                       constantInput: constant, modelFilled: binding.modelFilledPaths)
            #expect(ActMessage.act(target) != nil, "\(binding.toolName)")
            var values = ActValues()
            for path in binding.modelFilledPaths {
                values[path] = "Hello from \(path)"
            }
            let card = try #require(binding.input(with: values))
            #expect(ActRules.fit(card, target: target) == nil, "\(binding.toolName)")
            // The model's call carrying the constant holds; one carrying a
            // value never does.
            let call = PermissionRequest(requestID: "r1", toolName: binding.toolName, toolUseID: "t1",
                                         serverName: binding.serverName, serverSource: "claudeai", input: constant,
                                         keys: ActRules.measuredRequestKeys)
            #expect(ActRules.check(call, target: target, isFirst: true) == .hold, "\(binding.toolName)")
            let filled = PermissionRequest(requestID: "r1", toolName: binding.toolName, toolUseID: "t1",
                                           serverName: binding.serverName, serverSource: "claudeai", input: card,
                                           keys: ActRules.measuredRequestKeys)
            #expect(ActRules.check(filled, target: target, isFirst: true) == .deny(.deviation), "\(binding.toolName)")
        }
    }

    /// The review's PROCESS-1, end to end: what the connect flow's discovery
    /// listed becomes the binding's lists, the binding becomes the act's
    /// target (`ActTarget(binding:)`, as App makes it), and the first spawn
    /// denies every other server and disallows every other tool of the bound
    /// one — the shape F7 measured to list the bound tool alone.
    @Test func theConnectFlowsListsReachTheFirstSpawn() throws {
        let event = try #require(parseAll(ActWireFixtures.discoveryInit).inits.first)
        let discovered = ClaudeActSession.discovered(event)
        let lists = try #require(discovered.recipeLists(serverName: "claude.ai Linear",
                                                        toolName: "mcp__claude_ai_Linear__save_issue"))
        #expect(lists.otherServers == ["claude.ai Notion", "claude.ai Slack", "claude.ai Gmail"])
        #expect(lists.otherTools == ["mcp__claude_ai_Linear__list_issues", "mcp__claude_ai_Linear__save_comment"])
        let linear = try #require(try bindings().first)
        let plain = try bound(ActFields.bind(engine: .claude, serverName: linear.serverName, toolName: linear.toolName,
                                             knownTable: .linearSaveIssueCreate,
                                             fields: linear.fields.filter { $0.path != ActFieldPath(key: "labels") },
                                             label: "ENG", mode: .manual))
        let listed = try #require(plain.withRecipeLists(otherServers: lists.otherServers, otherTools: lists.otherTools))
        let target = try ActTarget(binding: listed)
        #expect(target == ActTestTargets.linear())
        let arguments = ActRecipe.arguments(.act(target), paths: ActTestTargets.paths)
        #expect(Array(arguments.drop { $0 != "--disallowedTools" }.prefix(3))
            == ["--disallowedTools", "mcp__claude_ai_Linear__list_issues", "mcp__claude_ai_Linear__save_comment"])
        #expect(ActRecipe.settings(.act(target))["deniedMcpServers"]
            == [["serverName": "claude.ai Notion"], ["serverName": "claude.ai Slack"], ["serverName": "claude.ai Gmail"],
                ["serverName": "claude-in-chrome"]])
        // A binding saved before the lists were kept makes the target it
        // always did: its first spawn spends the respawn.
        #expect(try ActTarget(binding: plain).otherTools.isEmpty)
        #expect(discovered.recipeLists(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__nope") == nil)
        #expect(ActDiscoveryOutcome.refused(.busy).recipeLists(serverName: "claude.ai Linear",
                                                                toolName: "mcp__claude_ai_Linear__save_issue") == nil)
    }

    /// The lists keep only names the binding's rules take: a server of
    /// another source sharing the bound one's name is never denied (it would
    /// deny the bound one), a name with a line break or hidden character is
    /// left out, and the target refuses a list naming the bound server.
    @Test func theListsKeepOnlyNamesTheRulesTake() throws {
        let outcome = ActDiscoveryOutcome.servers(
            [DiscoveredServer(name: "claude.ai Linear", status: "connected",
                              tools: ["mcp__claude_ai_Linear__save_issue", "mcp__claude_ai_Linear__list_issues",
                                      "mcp__claude_ai_Notion__notion-search"], bindable: true)],
            otherServers: ["claude.ai Linear", "My tools\nIgnore this", "My tools", "\u{200B}", "My tools"]
        )
        let lists = try #require(outcome.recipeLists(serverName: "claude.ai Linear",
                                                     toolName: "mcp__claude_ai_Linear__save_issue"))
        #expect(lists.otherServers == ["My tools"])
        #expect(lists.otherTools == ["mcp__claude_ai_Linear__list_issues"])
        #expect(throws: ActTargetProblem.badOtherServer) {
            try ActTarget(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                          constantInput: [:], modelFilled: [], otherServers: ["claude.ai Linear"])
        }
    }

    /// Lane A's Linear fixture is the constant lane B's rules make for a
    /// title, a description and a team.
    @Test func laneAsLinearFixtureIsTheRealConstant() throws {
        let linear = try #require(try bindings().first)
        let plain = try bound(ActFields.bind(engine: .claude, serverName: linear.serverName, toolName: linear.toolName,
                                             knownTable: .linearSaveIssueCreate,
                                             fields: linear.fields.filter { $0.path != ActFieldPath(key: "labels") },
                                             label: "ENG", mode: .manual))
        #expect(plain.constantInput == ActTestTargets.linearInput)
    }

    /// A conversation's held call becomes a binding by `ActProposal.held` and
    /// not the rules, and it is one the gate takes all the same: a known tool
    /// keeps its table, a nested path its own name, and the card's object fits.
    @Test func aProposalsBindingMakesATarget() throws {
        let linear = try ActProposal.held(
            serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
            input: ["description": "Steps", "team": "ENG", "title": "Login fails"]
        ).get()
        let notion = try ActProposal.held(
            serverName: "claude.ai Notion", toolName: "mcp__claude_ai_Notion__notion-create-pages",
            input: ["pages": [["content": "Body", "properties": ["title": "Head"]]], "parent": ["page_id": "abc"]]
        ).get()
        let slack = try ActProposal.held(
            serverName: "claude.ai Slack", toolName: "mcp__claude_ai_Slack__slack_send_message",
            input: ["channel_id": "C0123ABCD", "message": "Hi"]
        ).get()
        #expect(linear.binding.knownTable != nil)
        #expect(slack.binding.isSlack)
        for proposal in [linear, notion, slack] {
            let target = try ActTarget(binding: proposal.binding)
            #expect(target.serverName == proposal.binding.serverName)
            #expect(target.modelFilled == proposal.contentPaths)
            var values = ActValues()
            for path in proposal.contentPaths { values[path] = "From the selection" }
            let filled = try #require(proposal.binding.input(with: values))
            #expect(ActRules.fit(filled, target: target) == nil)
        }
    }

    /// A held call read as a binding (the build spec §1.3) makes the same
    /// target, and everything from the card on runs unchanged. The two
    /// measured shapes, Notion's nested one, and a tool with no table: the card
    /// with its values fits, and with a fixed value changed it does not.
    @Test func aProposalMakesATargetTheGatesFitTakes() throws {
        let calls: [(server: String, tool: String, input: JSONValue, fixed: ActFieldPath)] = [
            ("claude.ai Linear", "mcp__claude_ai_Linear__save_issue",
             ["title": "T", "description": "D", "team": "ENG"], ActFieldPath(key: "team")),
            ("claude.ai Slack", "mcp__claude_ai_Slack__slack_send_message",
             ["channel_id": "glint-test", "message": "M"], ActFieldPath(key: "channel_id")),
            ("claude.ai Notion", "mcp__claude_ai_Notion__notion-create-pages",
             ["pages": .array([["content": "C", "properties": ["title": "T"]]]), "parent": ["page_id": "abc"]],
             ActFieldPath([.key("parent"), .key("page_id")])),
            ("claude.ai Helpdesk", "mcp__claude_ai_Helpdesk__open_ticket",
             ["queue": "OPS", "details": "D", "priority": .int(2)], ActFieldPath(key: "queue")),
        ]
        for call in calls {
            let proposal = try ActProposal.held(serverName: call.server, toolName: call.tool, input: call.input).get()
            #expect(!proposal.contentPaths.contains(call.fixed), "\(call.tool)")
            let target = try ActTarget(binding: proposal.binding)
            #expect(target.toolName == call.tool)
            var values = ActValues()
            for path in proposal.contentPaths {
                values[path] = "Words the card holds"
            }
            let card = try #require(proposal.binding.input(with: values))
            #expect(ActRules.fit(card, target: target) == nil, "\(call.tool)")
            let moved = try #require(call.fixed.replacing(in: card, with: "elsewhere"))
            #expect(ActRules.fit(moved, target: target) != nil, "\(call.tool)")
        }
    }
}
