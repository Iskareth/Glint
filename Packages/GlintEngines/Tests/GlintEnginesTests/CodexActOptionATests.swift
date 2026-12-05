//  CodexActOptionATests.swift — option A through the session (PLAN §3.9's
//  paragraph of 2026-12-01; the ChatGPT act build plan's M7): Codex's own
//  resource tools reaching ChatGPT's apps end the act and are never
//  evidence; the same tools on another server trip; with an allowed call
//  still running, the end says "may have happened" first (I5). Claude's
//  breaker is untouched in every one.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("codex act session: option A")
struct CodexActOptionATests {
    typealias Lines = CodexActLines
    typealias Testbed = CodexActTestbed

    static func resource(_ id: String = "res-1", tool: String = "list_mcp_resources", server: String = "codex_apps",
                         named: JSONValue? = nil) -> JSONValue
    {
        var item: [String: JSONValue] = ["id": .string(id), "type": "mcpToolCall", "server": .string(server),
                                         "tool": .string(tool), "status": "inProgress", "appContext": .null,
                                         "result": .null, "error": .null]
        item["arguments"] = named.map { ["server": $0] } ?? [:]
        return .object(item)
    }

    static func withResult(_ item: JSONValue) -> JSONValue {
        item.editingMembers {
            $0["status"] = "completed"
            $0["result"] = ["content": [["type": "text", "text": "{}"]]]
        }
    }

    /// A host whose first turn shows `item`, its progress and its result.
    static func showing(_ item: JSONValue) -> FakeCodexActHost {
        FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard {
                process.emit(Lines.started(item, turn: turn))
                process.emit(Lines.progress(item.text("id") ?? "", turn: turn))
                process.emit(Lines.completed(Self.withResult(item), turn: turn))
            }
        }
    }

    static func run(_ host: FakeCodexActHost) async -> (ActConversationEnd?, InMemoryActBreakerStore,
                                                         InMemoryCodexLearnStore)
    {
        let breakers = InMemoryActBreakerStore()
        let store = InMemoryCodexLearnStore()
        let log = ConversationLog(await Testbed.session(host, learnStore: store, breakers: breakers)
            .startConversation(Testbed.request()))
        _ = await log.end()
        return (log.last, breakers, store)
    }

    @Test("each resource tool on codex_apps, naming it or nothing, ends the act and never trips")
    func onTheAppsServerItEnds() async {
        for tool in CodexActWire.Resources.tools.sorted() {
            for named in [nil, JSONValue.string("codex_apps")] {
                let (last, breakers, store) = await Self.run(Self.showing(Self.resource(tool: tool, named: named)))
                #expect(last == .endedOnResourceRead(nil), "\(tool) \(String(describing: named))")
                #expect(breakers.trip(for: .chatgpt) == nil && breakers.trip(for: .claude) == nil)
                #expect(store.actPause() == nil)
            }
        }
    }

    @Test("the same tools on another server trip ChatGPT's breaker, never Claude's")
    func onAnotherServerItTrips() async {
        for tool in CodexActWire.Resources.tools.sorted() {
            let item = Self.resource(tool: tool, server: "notion", named: "notion")
            let (last, breakers, _) = await Self.run(Self.showing(item))
            #expect(last == .mayHaveHappened(.ranWithoutApproval), "\(tool)")
            #expect(breakers.trip(for: .chatgpt)?.reason == .ranWithoutApproval)
            #expect(breakers.trip(for: .claude) == nil)
        }
    }

    @Test("a list on codex naming no server, or the apps, ends; naming another server trips")
    func aListOnCodex() async {
        for tool in CodexActWire.Resources.listTools.sorted() {
            for named in [nil, JSONValue.string("codex_apps")] {
                let (last, breakers, _) = await Self.run(Self.showing(Self.resource(tool: tool, server: "codex",
                                                                                   named: named)))
                #expect(last == .endedOnResourceRead(nil), "\(tool) \(String(describing: named))")
                #expect(breakers.trip(for: .chatgpt) == nil && breakers.trip(for: .claude) == nil)
            }
            let (other, breakers, _) = await Self.run(Self.showing(Self.resource(tool: tool, server: "codex",
                                                                                named: "notion")))
            #expect(other == .mayHaveHappened(.ranWithoutApproval), "\(tool)")
            #expect(breakers.trip(for: .chatgpt) != nil && breakers.trip(for: .claude) == nil)
        }
        // A read on codex is never a list across the apps.
        let (read, breakers, _) = await Self.run(Self.showing(Self.resource(tool: "read_mcp_resource",
                                                                           server: "codex")))
        #expect(read == .mayHaveHappened(.ranWithoutApproval))
        #expect(breakers.trip(for: .claude) == nil)
    }

    @Test("anAllowedCallStillRunningIsMayHaveHappenedFirst: a resource end with an allowed call open says so (I5)")
    func anAllowedCallStillRunningIsMayHaveHappenedFirst() async throws {
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
            case .answer("q1", _):
                // Allowed, its progress, and then — before it ends — a
                // resource tool on the apps.
                process.emit(Lines.progress("call-1", turn: "turn-1"))
                let item = Self.resource()
                process.emit(Lines.started(item, turn: "turn-1"))
                process.emit(Lines.completed(Self.withResult(item), turn: "turn-1"))
            default:
                break
            }
        }
        let breakers = InMemoryActBreakerStore()
        let session = Testbed.session(host, breakers: breakers)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let ready = try #require(await log.hold())
        let decision = try #require(Testbed.allow(ready, values: ["team": "Engineering",
                                                                  "title": "Login fails on Safari"]))
        #expect(await session.decide(decision) == .written)
        #expect(await log.end().last == .ended(.endedOnResourceRead(.endedAfterAllow("resourceRead"))))
        #expect(breakers.trip(for: .chatgpt) == nil && breakers.trip(for: .claude) == nil)
    }

    @Test("a resource end with no allowed call open is the plain resource end")
    func aResourceEndWithNothingOpen() async throws {
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
            case .answer("q1", _):
                process.emit(Lines.completed(Lines.ran(Lines.call("call-1")), turn: "turn-1"))
                let item = Self.resource()
                process.emit(Lines.started(item, turn: "turn-1"))
            default:
                break
            }
        }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let ready = try #require(await log.hold())
        let decision = try #require(Testbed.allow(ready, values: ["team": "Engineering",
                                                                  "title": "Login fails on Safari"]))
        #expect(await session.decide(decision) == .written)
        #expect(await log.end().last == .ended(.endedOnResourceRead(nil)))
    }

    @Test("I5 holds for every end: an allowed call open turns each into may have happened, evidence stands")
    func openAllowedFirstForEveryEnd() {
        let open = CodexActSession.openAllowedFirst
        #expect(open(.closed, true) == .mayHaveHappened(.endedAfterAllow("closed")))
        #expect(open(.idle, true) == .mayHaveHappened(.endedAfterAllow("idle")))
        #expect(open(.refused(.cancelled), true) == .mayHaveHappened(.endedAfterAllow(ActRefusal.cancelled.label)))
        #expect(open(.refused(.protocolDrift("unknownItem")), true)
            == .mayHaveHappened(.endedAfterAllow("unknownItem")))
        #expect(open(.endedOnResourceRead(nil), true) == .endedOnResourceRead(.endedAfterAllow("resourceRead")))
        #expect(open(.mayHaveHappened(.ranWithoutApproval), true) == .mayHaveHappened(.ranWithoutApproval))
        for word in [ActConversationEnd.closed, .idle, .refused(.cancelled), .endedOnResourceRead(nil)] {
            #expect(open(word, false) == word)
        }
    }
}
