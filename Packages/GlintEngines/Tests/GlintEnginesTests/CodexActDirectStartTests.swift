//  CodexActDirectStartTests.swift — an act's start as decision A has it
//  (the owner, 2026-12-04): discovery, then one Codex restart listing every
//  one of the user's own apps as direct tools; Codex's built-in apps always
//  left out. In memory, on `FakeCodexActHost`; each spawn's argv and every
//  line written to it are read back.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("codex act session: the direct start")
struct CodexActDirectStartTests {
    typealias Lines = CodexActLines
    typealias Testbed = CodexActTestbed

    static let own = ["mcp__codex_apps__linear", "mcp__codex_apps__notion", "mcp__codex_apps__slack"]

    /// A host whose every turn ends at once with a word.
    static func host() -> FakeCodexActHost {
        FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard {
                process.emit(Lines.delta("Done.", turn: turn))
                process.emit(Lines.turnCompleted(turn))
            }
        }
    }

    /// Whether anything of the user's — the typed words, the selection or
    /// a turn — reached `process`.
    static func heardTheUser(_ process: FakeCodexProcess) -> Bool {
        process.request("turn/start") != nil || process.methods.contains("turn/steer")
            || process.written.contains { line in
                [Testbed.typed, ActChat.selection].contains { !$0.isEmpty && line.contains($0) }
            }
    }

    /// The `codex_apps` listing with `edit` applied to its tools, on the
    /// processes `when` picks by their number (1 for discovery).
    static func editingTools(_ host: FakeCodexActHost, when: @escaping @Sendable (Int) -> Bool,
                             _ edit: @escaping @Sendable ([String: JSONValue]) -> [String: JSONValue])
        -> FakeCodexActHost.Edit
    {
        { [weak host] entries in
            guard when(host?.processes.count ?? 0) else { return entries }
            return .array((entries.arrayValue ?? []).map { server in
                server.editing(["tools"]) { .object(edit($0.objectValue ?? [:])) }
            })
        }
    }

    /// A tool of a user's app named `name`, with a link of its own.
    static func ownTool(_ template: JSONValue, name: String, index: Int) -> JSONValue {
        template.editing(["_meta"]) {
            $0.with(CodexActWire.AppMeta.connectorID, .string("connector_fixture\(index)"))
                .with(CodexActWire.AppMeta.connectorName, .string(name))
                .with(CodexActWire.AppMeta.linkID, .string("link-fixture-\(index)"))
        }
    }

    // MARK: - The path

    @Test("the normal start is two processes: discovery hears nothing of the user's, the second lists the own apps")
    func theNormalPathIsTwoProcesses() async throws {
        let host = Self.host()
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        await log.turnEnded()
        try #require(host.processes.count == 2)
        let launches = host.launches
        #expect(FakeCodexActHost.namespaces(in: launches[0]) == nil)
        #expect(FakeCodexActHost.namespaces(in: launches[1]) == Self.own)
        // Built-ins (Search Service's implicit link, a synthetic one) never listed.
        for launch in launches {
            #expect(!launch.arguments.contains { $0.contains("search_service") || $0.contains("pets") })
            #expect(launch.arguments.filter { $0 == "features.code_mode.enabled=false" }.count == 1)
        }
        let discovery = try #require(host.processes.first)
        #expect(!Self.heardTheUser(discovery))
        #expect(discovery.isRunning == false)
        #expect(host.processes[1].request("turn/start") != nil)
        #expect(Self.heardTheUser(host.processes[1]), "the check sees the user's words where they went")
        await session.cancel()
        _ = await log.end()
    }

    @Test("a learn on the process that takes the turns refuses: no third process, no turn")
    func aLearnOnTheDirectProcessRefuses() async throws {
        let store = InMemoryCodexLearnStore()
        let host = Self.host()
        host.edits["experimentalFeature/list"] = { [weak host] entries in
            let direct = (host?.processes.count ?? 0) >= 2
            return .array((entries.arrayValue ?? []) + [CodexActPreflightFixture.feature("cli_daybreak", enabled: direct)])
        }
        let session = Testbed.session(host, learnStore: store)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.refused(.cliChanged)))
        try #require(host.processes.count == 2)
        #expect(host.processes.allSatisfy { !Self.heardTheUser($0) })
        #expect(store.learned(forCLIVersion: "0.172.0").features.isEmpty)
    }

    @Test("apps that differ after the restart refuse before any turn")
    func theRestartMustMatch() async throws {
        // A tool more on Linear: the same list, another signature.
        let more = Self.host()
        more.edits["mcpServerStatus/list"] = Self.editingTools(more, when: { $0 >= 2 }) { tools in
            var tools = tools
            tools["linear_archive_issue"] = tools["linear_search_issues"]
            return tools
        }
        let first = ConversationLog(await Testbed.session(more).startConversation(Testbed.request()))
        #expect(await first.end().last
            == .ended(.refused(.unexpectedSetup("ChatGPT's apps changed while the act started"))))
        #expect(more.processes.count == 2)
        #expect(more.processes.allSatisfy { !Self.heardTheUser($0) })

        // Slack gone: another list.
        let fewer = Self.host()
        fewer.edits["mcpServerStatus/list"] = Self.editingTools(fewer, when: { $0 >= 2 }) { tools in
            tools.filter { !$0.key.hasPrefix("slack") }
        }
        let second = ConversationLog(await Testbed.session(fewer).startConversation(Testbed.request()))
        #expect(await second.end().last
            == .ended(.refused(.unexpectedSetup("ChatGPT's apps changed while the act started"))))
        #expect(fewer.processes.allSatisfy { !Self.heardTheUser($0) })
    }

    @Test("a restart whose config/read lost the list refuses before any turn")
    func aDroppedListRefuses() async throws {
        let host = Self.host()
        host.edits["config/read"] = { [weak host] config in
            guard (host?.processes.count ?? 0) >= 2 else { return config }
            let key = "direct_only_tool_namespaces"
            return CodexActPreflightFixture.editingSession(config) {
                $0.editing(["features", "code_mode"]) { $0.with(key, nil) }
            }.editing(["config", "features", "code_mode"]) { $0.with(key, nil) }
        }
        let log = ConversationLog(await Testbed.session(host).startConversation(Testbed.request()))
        guard case .ended(.refused)? = await log.end().last else {
            Issue.record("a dropped list did not refuse: \(String(describing: log.last))")
            return
        }
        try #require(host.processes.count == 2)
        #expect(host.processes.allSatisfy { !Self.heardTheUser($0) })
    }

    @Test("no app of the user's, or words naming one not offered: not connected, and no restart")
    func noOwnAppIsNotConnected() async throws {
        let builtIns = Self.host()
        builtIns.edits["mcpServerStatus/list"] = Self.editingTools(builtIns, when: { _ in true }) { tools in
            tools.filter { $0.key == "web_run" || $0.key == "pets_adopt" }
        }
        let first = ConversationLog(await Testbed.session(builtIns).startConversation(Testbed.request()))
        #expect(await first.end().last == .ended(.refused(.connectorNotReady(server: "Linear"))))
        #expect(builtIns.processes.count == 1)
        #expect(!Self.heardTheUser(try #require(builtIns.processes.first)))

        // Words naming a built-in, or an app not connected.
        for named in ["Search Service", "Pets", "Jira"] {
            let host = Self.host()
            let log = ConversationLog(await Testbed.session(host).startConversation(
                Testbed.request(Testbed.scope([named]))))
            #expect(await log.end().last == .ended(.refused(.connectorNotReady(server: named))), "\(named)")
            #expect(host.processes.count == 1, "\(named)")
        }
    }

    @Test("an own app sharing a built-in's namespace is left out; the act goes on without it")
    func aCollisionIsLeftOut() async throws {
        let edit: @Sendable ([String: JSONValue]) -> [String: JSONValue] = { tools in
            var tools = tools
            if let template = tools["linear_search_issues"] {
                tools["sservice_lookup"] = Self.ownTool(template, name: "Search-Service", index: 1)
            }
            return tools
        }
        let host = Self.host()
        host.edits["mcpServerStatus/list"] = Self.editingTools(host, when: { _ in true }, edit)
        let log = ConversationLog(await Testbed.session(host).startConversation(Testbed.request()))
        await log.turnEnded()
        try #require(host.processes.count == 2)
        #expect(FakeCodexActHost.namespaces(in: host.launches[1]) == Self.own)
        _ = await log.end(within: .milliseconds(10))

        // Named by the words: not connected, before the restart.
        let named = Self.host()
        named.edits["mcpServerStatus/list"] = Self.editingTools(named, when: { _ in true }, edit)
        let second = ConversationLog(await Testbed.session(named).startConversation(
            Testbed.request(Testbed.scope(["Search-Service"]))))
        #expect(await second.end().last == .ended(.refused(.connectorNotReady(server: "Search-Service"))))
        #expect(named.processes.count == 1)
    }

    @Test("more own apps than one list holds refuses in its own words, before the restart")
    func tooManyApps() async throws {
        let host = Self.host()
        host.edits["mcpServerStatus/list"] = Self.editingTools(host, when: { _ in true }) { tools in
            var tools = tools
            guard let template = tools["linear_search_issues"] else { return tools }
            for index in 1 ... CodexDirectNamespaces.maxCount {
                tools["extra\(index)_search"] = Self.ownTool(template, name: "Extra \(index)", index: index)
            }
            return tools
        }
        let log = ConversationLog(await Testbed.session(host).startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.refused(.unexpectedSetup(
            "more of your apps are connected to ChatGPT than Glint can offer at once"))))
        #expect(host.processes.count == 1)
    }

    @Test("acting turned off between the two processes spawns nothing more")
    func actingOffBetweenTheProcesses() async throws {
        let experimental = TestSwitch(true)
        let host = Self.host()
        host.edits["mcpServerStatus/list"] = { entries in
            // Discovery's last pre-flight answer: acting goes off after it.
            experimental.value = false
            return entries
        }
        let log = ConversationLog(await Testbed.session(host, experimental: experimental)
            .startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.refused(.actingOff)))
        #expect(host.processes.count == 1)
        #expect(!Self.heardTheUser(try #require(host.processes.first)))
    }

    @Test("discovery is one process and lists only the user's own apps")
    func discoveryListsOnlyOwnApps() async throws {
        let host = Self.host()
        let outcome = await Testbed.session(host).discover()
        guard case let .servers(servers, _) = outcome else {
            Issue.record("\(outcome)")
            return
        }
        #expect(servers.map(\.name) == ["Linear", "Notion", "Slack"])
        #expect(!servers.contains { $0.name == "Search Service" || $0.name == "Pets" })
        #expect(servers.flatMap(\.tools).allSatisfy { $0 != "web_run" && $0 != "pets_adopt" })
        #expect(host.processes.count == 1)
        #expect(FakeCodexActHost.namespaces(in: try #require(host.launches.first)) == nil)
    }

    // MARK: - The turns

    @Test("a call to a left-out app's tool ends the act at gate 0c, Cancel first, never allowed, no trip")
    func aLeftOutToolEndsAtTheCatalogue() async throws {
        for (tool, app) in [("web_run", "Search Service"), ("pets_adopt", "Pets")] {
            let item = CodexActGatesSessionTests.read(arguments: ["q": "x"], app: app, tool: tool)
            let host = CodexActGatesSessionTests.asking([item])
            let breakers = InMemoryActBreakerStore()
            let session = Testbed.session(host, breakers: breakers)
            let log = ConversationLog(await session.startConversation(
                Testbed.request(Testbed.scope(rules: Testbed.rules(.allow, tool: tool, connection: app)))))
            #expect(await log.end().last == .ended(.refused(.unexpectedSetup("a tool the act's start did not list"))),
                    "\(tool)")
            #expect(CodexActGatesSessionTests.refused(log, host, item: "call-r").1 == ["Cancel"], "\(tool)")
            #expect(await session.allowsWritten.isEmpty)
            #expect(breakers.trip(for: .chatgpt) == nil)
        }
    }

    static let codeModeWarning = CodexActWire.Notices.codeModeUnavailablePrefix
        + " the code mode host is disabled. Code mode will fail closed."

    @Test("Codex's code-mode warning at the first turn neither ends, trips nor counts; the turn completes")
    func theCodeModeWarningIsBenign() async throws {
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(1, _, turn) = heard {
                process.emit(Lines.notification("warning", ["threadId": .string(Lines.thread),
                                                            "message": .string(Self.codeModeWarning)]))
                process.emit(Lines.notification("warning", ["threadId": .null, "message": "Something else."]))
                process.emit(Lines.delta("Done.", turn: turn))
                process.emit(Lines.turnCompleted(turn))
            }
        }
        let breakers = InMemoryActBreakerStore()
        let session = Testbed.session(host, breakers: breakers)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let events = await log.turnEnded()
        #expect(events.contains(.text("Done.")))
        #expect(log.last == nil)
        #expect(breakers.trip(for: .chatgpt) == nil)
        #expect(await session.allowsWritten.isEmpty)
        await session.cancel()
        _ = await log.end()
    }

    @Test("the same warning before any turn is nothing to the pre-flight")
    func theWarningBeforeAnyTurn() async throws {
        #expect(CodexActNotice.classify("warning", params: ["message": .string(Self.codeModeWarning)],
                                        catalogueFrozen: false) == .readModes)
        #expect(!CodexProtocol.isTripwire("warning", profile: .act))
        let host = Self.host()
        host.preflightNotices = [("warning", ["threadId": .string(Lines.thread),
                                              "message": .string(Self.codeModeWarning)])]
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        await log.turnEnded()
        #expect(log.last == nil)
        try #require(host.processes.count == 2)
        await session.cancel()
        _ = await log.end()
    }
}

@Suite("codex act session: what the direct start never logs")
struct CodexActDirectStartLogTests {
    static let folder = LocalCaptures.repositoryRoot.appending(path: "Packages/GlintEngines/Sources/GlintEngines/Codex")

    static func text(_ name: String) throws -> String {
        CodexActGrepTests.code(try String(contentsOf: folder.appending(path: name), encoding: .utf8))
    }

    /// Every string interpolation in `code`, one level of parentheses deep.
    static func interpolations(_ code: String) -> [String] {
        let pattern = #"\\\((?:[^()]|\([^()]*\))*\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let range = NSRange(code.startIndex..., in: code)
        return regex.matches(in: code, range: range).compactMap { Range($0.range, in: code).map { String(code[$0]) } }
    }

    @Test("the classifier and the namespace plan log nothing at all")
    func theRulesLogNothing() throws {
        for name in ["CodexActApps.swift", "CodexDirectNamespaces.swift"] {
            let code = try Self.text(name)
            for word in ["EngineLog", "Logger", "print(", "NSLog", "os_log"] {
                #expect(!code.contains(word), "\(name) names \(word)")
            }
        }
    }

    @Test("an app's name, namespace or link is never interpolated: counts only")
    func countsOnly() throws {
        let files = try CodexActGrepTests.sessionFiles().map(\.name) + ["CodexPreflight.swift"]
        var seen = 0
        for name in files {
            for piece in Self.interpolations(try Self.text(name)) {
                for word in ["offeredConnections", "offeredName", "candidates", "connectionOf", "overrideUnread",
                             "linkID", "connectorID"]
                {
                    #expect(!piece.contains(word), "\(name): \(piece)")
                }
                if piece.contains("namespaces") {
                    seen += 1
                    #expect(piece.contains(".count"), "\(name): \(piece)")
                }
            }
        }
        #expect(seen >= 2, "the count lines are where the test looks")
    }

    @Test("the warning is logged by its label: its text never")
    func theWarningsTextIsNeverLogged() throws {
        let code = try Self.text("CodexActSession+Conversation.swift")
        let start = try #require(code.range(of: "case \"warning\":"))
        let end = try #require(code.range(of: "return nil", range: start.upperBound ..< code.endIndex))
        let block = String(code[start.lowerBound ..< end.upperBound])
        #expect(block.contains("codeModeUnavailableLabel"))
        for piece in Self.interpolations(block) {
            #expect(!piece.contains("params") && !piece.contains("message"), "\(piece)")
        }
    }
}
