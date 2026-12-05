//  CodexActGatesSessionTests.swift — gates 0a–0d and the scope, through the
//  session (the ChatGPT act build plan's B1; THREAT-MODEL T41, T45, T46; M12,
//  M13, M14). Each is answered Cancel before any rule, read or Always allow:
//  the calls here are reads a personal plan would otherwise allow unasked, or
//  tools the user set to Always allow.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("codex act session: the gates")
struct CodexActGatesSessionTests {
    typealias Lines = CodexActLines
    typealias Testbed = CodexActTestbed

    /// A read on Linear the read rule would allow unasked.
    static func read(_ id: String = "call-r", arguments: JSONValue = ["team": "Engineering", "query": "login"],
                     link: String? = "link-a", app: String = "Linear",
                     tool: String = "linear_search_issues") -> JSONValue
    {
        Lines.call(id, tool: tool, app: app, arguments: arguments, link: link, readOnlyHint: true)
    }

    /// A host whose first turn starts `item`, asks about it, and ends the
    /// turn once its call ends.
    static func asking(_ items: [JSONValue], paths: CodexRecipe.Paths = CodexTestbed.paths()) -> FakeCodexActHost {
        FakeCodexActHost(paths: paths) { process, heard in
            switch heard {
            case let .turnStart(1, _, turn):
                for item in items {
                    let id = item.text("id") ?? ""
                    process.emit(Lines.started(item, turn: turn))
                    process.emit(Lines.question("q-\(id)", itemID: id, turn: turn))
                }
            case let .answer(request, result):
                guard let item = items.first(where: { "q-\($0.text("id") ?? "")" == request }),
                      let id = item.text("id")
                else { return }
                let label = Lines.label(result, questionID: CodexActWire.Approval.questionID(itemID: id))
                process.emit(Lines.completed(label == "Allow" ? Lines.ran(item) : Lines.failed(item), turn: "turn-1"))
                if request == "q-\(items.last?.text("id") ?? "")" { process.emit(Lines.turnCompleted("turn-1")) }
            default:
                break
            }
        }
    }

    /// `tool`'s catalogue entry on Linear given `_meta["openai/fileParams"]`.
    static func fileParams(_ names: [String], tool: String) -> FakeCodexActHost.Edit {
        { entries in
            .array((entries.arrayValue ?? []).map { server in
                server.editing(["tools"]) { tools in
                    tools.editingMembers { members in
                        members[tool] = members[tool]?.editing(["_meta"]) { meta in
                            meta.editingMembers { $0[CodexActWire.FileParams.metaKey] = .array(names.map(JSONValue.string)) }
                        }
                    }
                }
            })
        }
    }

    /// The step's end as the session said it, and the one label written.
    static func refused(_ log: ConversationLog, _ host: FakeCodexActHost, item: String) -> (ActCallOutcome?, [String]) {
        let outcome = log.events.compactMap { event -> ActCallOutcome? in
            if case let .callEnded(toolUseID, outcome) = event, toolUseID == item { return outcome }
            return nil
        }.first
        return (outcome, Testbed.labels(host.last, request: "q-\(item)", itemID: item))
    }

    // MARK: - 0a

    @Test("gate 0a: a read filling a file parameter is Cancel before the read rule, and the turn goes on")
    func aFileParameterIsRefusedBeforeTheReadRule() async throws {
        let host = Self.asking([Self.read()])
        host.edits["mcpServerStatus/list"] = Self.fileParams(["query"], tool: "linear_search_issues")
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        await log.turnEnded()
        let (outcome, labels) = Self.refused(log, host, item: "call-r")
        #expect(outcome == .refused(.fileFromMac))
        #expect(labels == ["Cancel"])
        #expect(await session.allowsWritten.isEmpty)
        #expect(!log.events.contains { if case .looking = $0 { true } else { false } })
        // The turn goes on: Glint's words for it once the call ended.
        let steer = try #require(host.last?.request("turn/steer"))
        #expect(steer["params"]?["input"]?.arrayValue?.first?.text("text") == ActRules.declineMessage)
        #expect(log.last == nil)
        await session.cancel()
        _ = await log.end()
    }

    @Test("gate 0a: a declared file parameter that is absent or null passes on to the rule")
    func anAbsentFileParameterPasses() async throws {
        let host = Self.asking([Self.read(arguments: ["team": "Engineering", "query": .null])])
        host.edits["mcpServerStatus/list"] = Self.fileParams(["query"], tool: "linear_search_issues")
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        await log.turnEnded()
        #expect(Self.refused(log, host, item: "call-r").1 == ["Allow"])
        #expect(await session.allowsWritten.map(\.byRule) == [true])
        await session.cancel()
        _ = await log.end()
    }

    @Test("gate 0a holds against Always allow on a write")
    func aFileParameterBeatsAlwaysAllow() async throws {
        let write = Lines.call("call-w", arguments: ["team": "Engineering", "title": "T",
                                                     "description": "a report"])
        let host = Self.asking([write])
        host.edits["mcpServerStatus/list"] = Self.fileParams(["description"], tool: "linear_create_issue")
        let session = Testbed.session(host)
        let scope = Testbed.scope(rules: Testbed.rules(.allow, tool: "linear_create_issue"))
        let log = ConversationLog(await session.startConversation(Testbed.request(scope)))
        await log.turnEnded()
        #expect(Self.refused(log, host, item: "call-w") == (.refused(.fileFromMac), ["Cancel"]))
        #expect(log.holds.isEmpty)
        await session.cancel()
        _ = await log.end()
    }

    // MARK: - 0b

    @Test("gate 0b: a path in a read's argument is refused, each form alone")
    func aPathInAReadIsRefused() async throws {
        let values = ["~/Documents/plan.txt", "$HOME/plan.txt", "../../secrets", "file:///etc/hosts",
                      "%7E/Documents/x", "see /Users/someone/plan.txt"]
        for value in values {
            let host = Self.asking([Self.read(arguments: ["team": "Engineering", "query": .string(value)])])
            let session = Testbed.session(host, probe: ListedPaths(existing: ["/Users/someone"]))
            let log = ConversationLog(await session.startConversation(Testbed.request()))
            await log.turnEnded()
            #expect(Self.refused(log, host, item: "call-r") == (.refused(.fileFromMac), ["Cancel"]), "\(value)")
            #expect(await session.allowsWritten.isEmpty, "\(value)")
            await session.cancel()
            _ = await log.end()
        }
    }

    @Test("gate 0b: an absolute path the probe does not find is no place on this Mac")
    func anAbsentAbsolutePathPasses() async throws {
        let host = Self.asking([Self.read(arguments: ["team": "Engineering", "query": "/api/v1 fails"])])
        let session = Testbed.session(host, probe: ListedPaths(existing: ["/Users/someone"]))
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        await log.turnEnded()
        #expect(Self.refused(log, host, item: "call-r").1 == ["Allow"])
        await session.cancel()
        _ = await log.end()
    }

    // MARK: - 0c

    @Test("gate 0c: a tool the act's start did not list ends the act, Cancel first")
    func aToolNotInTheCatalogueEnds() async throws {
        for (tool, app) in [("linear_secret_tool", "Linear"), ("slack_send_message", "Linear")] {
            let host = Self.asking([Self.read(tool: tool).editingMembers { $0["appContext"] = [
                "connectorId": "connector-placeholder", "appName": .string(app), "linkId": "link-a",
                "resourceUri": .null,
            ] }])
            let breakers = InMemoryActBreakerStore()
            let session = Testbed.session(host, breakers: breakers)
            let log = ConversationLog(await session.startConversation(Testbed.request()))
            #expect(await log.end().last == .ended(.refused(.unexpectedSetup("a tool the act's start did not list"))),
                    "\(tool)")
            #expect(Self.refused(log, host, item: "call-r").1 == ["Cancel"])
            #expect(await session.allowsWritten.isEmpty)
            #expect(breakers.trip(for: .chatgpt) == nil)
        }
    }

    // MARK: - The scope

    @Test("the scope: a first call on a connection the words did not name is Cancel, before Always allow")
    func anOutOfScopeCallIsRefusedBeforeTheRule() async throws {
        let slack = Self.read("call-s", arguments: ["channel": "general"], app: "Slack", tool: "slack_read_channel")
        let host = Self.asking([slack])
        let session = Testbed.session(host)
        let rules = Testbed.rules(.allow, tool: "slack_read_channel", connection: "Slack")
        let log = ConversationLog(await session.startConversation(Testbed.request(Testbed.scope(rules: rules))))
        await log.turnEnded()
        #expect(Self.refused(log, host, item: "call-s")
            == (.refused(.wrongCall("a connection the words did not name")), ["Cancel"]))
        #expect(await session.allowsWritten.isEmpty)
        #expect(log.last == nil)
        await session.cancel()
        _ = await log.end()
    }

    @Test("the scope: a second out-of-scope call in a message ends the act")
    func aSecondOutOfScopeCallEnds() async throws {
        let first = Self.read("call-s", arguments: ["channel": "general"], app: "Slack", tool: "slack_read_channel")
        let second = Self.read("call-n", arguments: ["page": "p"], app: "Notion", tool: "notion_fetch")
        let host = Self.asking([first, second])
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        #expect(await log.end().last
            == .ended(.refused(.wrongCall("a second call on a connection the words did not name"))))
        #expect(Self.refused(log, host, item: "call-n").1 == ["Cancel"])
        #expect(await session.allowsWritten.isEmpty)
    }

    // MARK: - 0d

    @Test("gate 0d: a second link for one connection ends the act, Cancel first")
    func aSecondLinkEnds() async throws {
        let first = Self.read("call-1", link: "link-a")
        let second = Self.read("call-2", link: "link-b")
        let host = Self.asking([first, second])
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.refused(.unexpectedSetup("a second link for one connection"))))
        #expect(Self.refused(log, host, item: "call-1").1 == ["Allow"])
        #expect(Self.refused(log, host, item: "call-2").1 == ["Cancel"])
        #expect(await session.allowsWritten.map(\.itemID) == ["call-1"])
    }

    @Test("gate 0d: a connection seen with a link and then with none is a second link")
    func aMissingLinkIsAValueOfItsOwn() async throws {
        let host = Self.asking([Self.read("call-1", link: "link-a"), Self.read("call-2", link: nil)])
        let log = ConversationLog(await Testbed.session(host).startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.refused(.unexpectedSetup("a second link for one connection"))))
        #expect(Self.refused(log, host, item: "call-2").1 == ["Cancel"])
    }
}
