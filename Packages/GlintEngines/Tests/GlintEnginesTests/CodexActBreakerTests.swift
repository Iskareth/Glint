//  CodexActBreakerTests.swift — what trips acting with ChatGPT's breaker
//  (XA-6; the ChatGPT act build plan's M8 and D8): a call that ran or showed
//  progress without Glint's Allow, a resource tool on another server, and a
//  command or other tool item that completed. Nothing else trips — D8's
//  differing arguments end the act with "may have happened" and leave acting
//  on (the owner's answer of 2026-12-02). Once tripped, nothing spawns; the
//  trip holds no word of the user's; read mode and Claude are untouched.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("codex act session: the breaker")
struct CodexActBreakerTests {
    typealias Lines = CodexActLines
    typealias Testbed = CodexActTestbed

    static let values: JSONValue = ["team": "Engineering", "title": "Login fails on Safari"]

    struct Run {
        let last: ActConversationEnd?
        let breakers: InMemoryActBreakerStore
        let store: InMemoryCodexLearnStore
        let host: FakeCodexActHost
    }

    /// A conversation whose first turn is `turn`, the held card (if any)
    /// pressed with its own values.
    static func run(press: Bool = false, _ script: @escaping FakeCodexActHost.Script) async -> Run {
        let host = FakeCodexActHost(script)
        let breakers = InMemoryActBreakerStore()
        let store = InMemoryCodexLearnStore()
        let session = Testbed.session(host, learnStore: store, breakers: breakers)
        let log = ConversationLog(await session.startConversation(Testbed.request(typed: "typed words xyzzy")))
        if press, let ready = await log.hold(), let decision = Testbed.allow(ready, values: values) {
            _ = await session.decide(decision)
        }
        await log.wait { events in
            events.contains { if case .ended = $0 { true } else { false } }
                || events.contains { if case .turnEnded = $0 { true } else { false } }
        }
        if log.last == nil { await session.cancel() }
        _ = await log.end()
        return Run(last: log.last, breakers: breakers, store: store, host: host)
    }

    // MARK: - What trips

    @Test("XA-6's evidence trips ChatGPT's breaker, each piece alone")
    func eachPieceOfEvidenceTrips() async {
        let cases: [(String, ActBreaker.Reason, FakeCodexActHost.Script)] = [
            ("progress before any Allow", .progressWithoutAllow, { process, heard in
                guard case let .turnStart(_, _, turn) = heard else { return }
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.progress("call-1", turn: turn))
            }),
            ("a result nobody asked about", .ranWithoutApproval, { process, heard in
                guard case let .turnStart(_, _, turn) = heard else { return }
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.completed(Lines.ran(Lines.call("call-1")), turn: turn))
            }),
            ("a completed command", .ranWithoutApproval, { process, heard in
                guard case let .turnStart(_, _, turn) = heard else { return }
                process.emit(Lines.completed(["id": "cmd-1", "type": "commandExecution", "status": "completed",
                                              "command": "ls"], turn: turn))
            }),
            ("a web search", .ranWithoutApproval, { process, heard in
                guard case let .turnStart(_, _, turn) = heard else { return }
                process.emit(Lines.completed(["id": "ws-1", "type": "webSearch", "query": "x"], turn: turn))
            }),
            ("a resource tool on another server", .ranWithoutApproval, { process, heard in
                guard case let .turnStart(_, _, turn) = heard else { return }
                process.emit(Lines.started(["id": "r-1", "type": "mcpToolCall", "server": "notion",
                                            "tool": "list_mcp_resources", "status": "inProgress",
                                            "arguments": ["server": "notion"]], turn: turn))
            }),
        ]
        for (name, reason, script) in cases {
            let host = FakeCodexActHost(script)
            let breakers = InMemoryActBreakerStore()
            let session = Testbed.session(host, breakers: breakers)
            let log = ConversationLog(await session.startConversation(Testbed.request()))
            _ = await log.end()
            #expect(breakers.trip(for: .chatgpt)?.reason == reason, "\(name): \(String(describing: log.last))")
            #expect(breakers.trip(for: .claude) == nil, "\(name)")
            guard case let .mayHaveHappened(violation)? = log.last else {
                Issue.record("\(name): \(String(describing: log.last))")
                continue
            }
            #expect(violation.tripsBreaker, "\(name)")
        }
    }

    // MARK: - What never trips

    @Test("D8: an allowed call completing with other arguments may have happened, and never trips")
    func differingArgumentsNeverTrip() async {
        let run = await Self.run(press: true) { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
            case .answer("q1", _):
                let other = Lines.call("call-1", arguments: ["team": "Engineering", "title": "Something else"])
                process.emit(Lines.progress("call-1", turn: "turn-1"))
                process.emit(Lines.completed(Lines.ran(other), turn: "turn-1"))
            default:
                break
            }
        }
        #expect(run.last == .mayHaveHappened(.endedAfterAllow("argumentsDiffer")))
        #expect(run.breakers.trip(for: .chatgpt) == nil && run.breakers.trip(for: .claude) == nil)
    }

    @Test("D8 compares by value: reordered members are the same arguments")
    func reorderedArgumentsAreTheSame() async {
        let run = await Self.run(press: true) { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
            case .answer("q1", _):
                let line = #"{"method":"item/completed","params":{"threadId":"thread-1","turnId":"turn-1","item":"#
                    + #"{"id":"call-1","type":"mcpToolCall","server":"codex_apps","tool":"linear_create_issue","#
                    + #""status":"completed","arguments":{"title":"Login fails on Safari","team":"Engineering"},"#
                    + #""appContext":{"connectorId":"c","appName":"Linear","linkId":"link-a","resourceUri":null},"#
                    + #""result":{"content":[{"type":"text","text":"ok"}]},"error":null}}}"#
                process.emit(Lines.progress("call-1", turn: "turn-1"))
                process.emit(line)
                process.emit(Lines.turnCompleted("turn-1"))
            default:
                break
            }
        }
        #expect(run.last == .closed)
        #expect(run.breakers.trip(for: .chatgpt) == nil)
    }

    @Test("absent completed arguments are no evidence: the call ends as sent")
    func absentArgumentsAreNoEvidence() async throws {
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
            case .answer("q1", _):
                process.emit(Lines.progress("call-1", turn: "turn-1"))
                process.emit(Lines.completed(Lines.ran(Lines.call("call-1", arguments: nil)), turn: "turn-1"))
                process.emit(Lines.turnCompleted("turn-1"))
            default:
                break
            }
        }
        let breakers = InMemoryActBreakerStore()
        let session = Testbed.session(host, breakers: breakers)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let ready = try #require(await log.hold())
        #expect(await session.decide(try #require(Testbed.allow(ready, values: Self.values))) == .written)
        await log.turnEnded()
        #expect(log.events.contains(.callEnded(toolUseID: "call-1", .sent(ActSent(
            reply: "Created ENG-1 (fixture).", tooLongToShow: false, sentInput: Self.values
        )))))
        #expect(breakers.trip(for: .chatgpt) == nil)
        await session.cancel()
        _ = await log.end()
    }

    @Test("an unanswered call that ended unclearly, a must-stop, a gate and a resource end never trip")
    func theRestNeverTrip() async {
        let cases: [(String, ActConversationEnd, FakeCodexActHost.Script)] = [
            ("an unanswered call ending unclearly", .mayHaveHappened(.unansweredCall), { process, heard in
                guard case let .turnStart(_, _, turn) = heard else { return }
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.completed(Lines.failed(Lines.call("call-1"), message: "network went away"),
                                             turn: turn))
            }),
            ("no app context", .refused(.cliChanged), { process, heard in
                guard case let .turnStart(_, _, turn) = heard else { return }
                process.emit(Lines.started(Lines.call("call-1", appContext: false), turn: turn))
            }),
            ("a second link", .refused(.unexpectedSetup("a second link for one connection")), { process, heard in
                guard case let .turnStart(_, _, turn) = heard else { return }
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.started(Lines.call("call-2", link: "link-b"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
                process.emit(Lines.question("q2", itemID: "call-2", turn: turn))
            }),
            ("a resource end", .endedOnResourceRead(nil), { process, heard in
                guard case let .turnStart(_, _, turn) = heard else { return }
                process.emit(Lines.started(["id": "r-1", "type": "mcpToolCall", "server": "codex_apps",
                                            "tool": "list_mcp_resources", "status": "inProgress",
                                            "arguments": [:]], turn: turn))
            }),
            ("a skipped call", .closed, { process, heard in
                guard case let .turnStart(_, _, turn) = heard else { return }
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                if let skipped = CodexActWire.Ended.preDispatchTexts.sorted().first {
                    process.emit(Lines.completed(Lines.failed(Lines.call("call-1"), message: skipped), turn: turn))
                }
                process.emit(Lines.turnCompleted(turn))
            }),
        ]
        for (name, expected, script) in cases {
            let run = await Self.run(script)
            #expect(run.last == expected, "\(name): \(String(describing: run.last))")
            #expect(run.breakers.trip(for: .chatgpt) == nil, "\(name)")
            #expect(run.breakers.trip(for: .claude) == nil, "\(name)")
        }
    }

    @Test("a Cancel that did not end cleanly, with no result, may have happened (T42 (3)), and never trips")
    func anUncleanCancelNeverTrips() async throws {
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
            case .answer("q1", _):
                process.emit(Lines.completed(Lines.failed(Lines.call("call-1"), message: "tool error"),
                                             turn: "turn-1"))
            default:
                break
            }
        }
        let breakers = InMemoryActBreakerStore()
        let session = Testbed.session(host, breakers: breakers)
        let rules = Testbed.rules(.never, tool: "linear_create_issue")
        let log = ConversationLog(await session.startConversation(Testbed.request(Testbed.scope(rules: rules))))
        #expect(await log.end().last == .ended(.mayHaveHappened(.endedAfterAllow("cancelledUnclean"))))
        #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Cancel"])
        #expect(log.events.contains(.callEnded(toolUseID: "call-1", .declined)))
        #expect(breakers.trip(for: .chatgpt) == nil && breakers.trip(for: .claude) == nil)
    }

    @Test("a call Glint answered Cancel that then runs trips ChatGPT's breaker, never Claude's (PLAN §3.9)")
    func aCallThatRunsAfterCancelTrips() async throws {
        // A Never rule's Cancel, then a result on a failed item; then a
        // completed status alone, with no progress first (a fast call).
        let endings: [(String, JSONValue)] = [
            ("a result on a failed item", Lines.ran(Lines.call("call-1")).editingMembers {
                $0["status"] = "failed"
                $0["error"] = ["message": "tool error"]
            }),
            ("a result", Lines.ran(Lines.call("call-1"))),
            ("completed, no result", Lines.call("call-1", status: "completed")),
        ]
        for (name, ending) in endings {
            let host = FakeCodexActHost { process, heard in
                switch heard {
                case let .turnStart(_, _, turn):
                    process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                    process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
                case .answer("q1", _):
                    process.emit(Lines.completed(ending, turn: "turn-1"))
                default:
                    break
                }
            }
            let breakers = InMemoryActBreakerStore()
            let session = Testbed.session(host, breakers: breakers)
            let rules = Testbed.rules(.never, tool: "linear_create_issue")
            let log = ConversationLog(await session.startConversation(Testbed.request(Testbed.scope(rules: rules))))
            #expect(await log.end().last == .ended(.mayHaveHappened(.ranWithoutApproval)), "\(name)")
            #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Cancel"], "\(name)")
            #expect(breakers.trip(for: .chatgpt)?.reason == .ranWithoutApproval, "\(name)")
            #expect(breakers.trip(for: .claude) == nil, "\(name)")
        }
    }

    @Test("a card the user turned down that then runs trips ChatGPT's breaker, never Claude's")
    func aTurnedDownCardThatRunsTrips() async throws {
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
            case .answer("q1", _):
                // A fast call: no progress, a result straight away.
                process.emit(Lines.completed(Lines.ran(Lines.call("call-1")), turn: "turn-1"))
            default:
                break
            }
        }
        let breakers = InMemoryActBreakerStore()
        let session = Testbed.session(host, breakers: breakers)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        _ = try #require(await log.hold())
        #expect(await session.decide(.decline(requestID: Testbed.id("q1"))) == .written)
        #expect(await log.end().last == .ended(.mayHaveHappened(.ranWithoutApproval)))
        #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Cancel"])
        #expect(breakers.trip(for: .chatgpt)?.reason == .ranWithoutApproval)
        #expect(breakers.trip(for: .claude) == nil)
    }

    @Test("a decline, a turned-down card and a Cancel that ended cleanly never trip")
    func aDeclineNeverTrips() async throws {
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
            case .answer("q1", _):
                process.emit(Lines.completed(Lines.failed(Lines.call("call-1")), turn: "turn-1"))
                process.emit(Lines.turnCompleted("turn-1"))
            default:
                break
            }
        }
        let breakers = InMemoryActBreakerStore()
        let session = Testbed.session(host, breakers: breakers)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        _ = try #require(await log.hold())
        #expect(await session.decide(.decline(requestID: Testbed.id("q1"))) == .written)
        await log.turnEnded()
        await session.cancel()
        #expect(await log.end().last == .ended(.closed))
        #expect(breakers.trip(for: .chatgpt) == nil)
    }

    // MARK: - Once tripped

    @Test("once tripped nothing spawns, the trip holds no word of the user's, and read mode is untouched")
    func onceTrippedNothingSpawns() async throws {
        let host = FakeCodexActHost { process, heard in
            guard case let .turnStart(_, _, turn) = heard else { return }
            process.emit(Lines.started(Lines.call("call-1"), turn: turn))
            process.emit(Lines.progress("call-1", turn: turn))
        }
        let breakers = InMemoryActBreakerStore()
        let store = InMemoryCodexLearnStore()
        let session = Testbed.session(host, learnStore: store, breakers: breakers)
        let typed = "please file this as xyzzy-secret-words"
        let log = ConversationLog(await session.startConversation(Testbed.request(typed: typed)))
        _ = await log.end()
        let trip = try #require(breakers.trip(for: .chatgpt))
        #expect(trip.reason == .progressWithoutAllow && trip.cliVersion == "0.172.0" && trip.glintBuild == "0.4.0 (1)")
        #expect(!String(describing: trip).contains("xyzzy"))
        #expect(!String(describing: trip).contains("Login fails"))
        let launched = host.processes.count
        // Discovery and the process that took the turn (decision A).
        #expect(launched == 2)

        let next = ConversationLog(await session.startConversation(Testbed.request()))
        #expect(await next.end().last == .ended(.refused(.breakerTripped)))
        #expect(host.processes.count == launched)
        #expect(await session.discover() == .refused(.breakerTripped))
        #expect(host.processes.count == launched)
        // Read mode's pause and learned flags, and Claude's breaker: untouched.
        #expect(store.pause() == nil)
        #expect(store.actPause() == nil)
        #expect(breakers.trip(for: .claude) == nil)
    }
}
