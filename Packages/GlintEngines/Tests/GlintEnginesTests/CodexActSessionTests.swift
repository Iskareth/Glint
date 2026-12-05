//  CodexActSessionTests.swift — acting with ChatGPT through the session, in
//  memory (the ChatGPT act build plan's §4 tests; THREAT-MODEL T41–T46).
//
//  A scripted `codex app-server` (`FakeCodexActHost`) answers the act
//  pre-flight from the committed fixture and each turn as the test says. The
//  names THREAT-MODEL gives these tests are the functions' own.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("codex act session: the conversation")
struct CodexActSessionTests {
    typealias Lines = CodexActLines
    typealias Testbed = CodexActTestbed

    /// A write that asks: started, then its question.
    static func asksForAWrite(_ process: FakeCodexProcess, turn: String, item: String = "call-1",
                              request: String = "q1")
    {
        process.emit(Lines.started(Lines.call(item), turn: turn))
        process.emit(Lines.question(request, itemID: item, turn: turn))
    }

    /// Codex's end of an answered write: Allow runs it, Cancel fails it.
    static func ends(_ process: FakeCodexProcess, item: JSONValue, label: String?, turn: String) {
        if label == "Allow" {
            process.emit(Lines.progress(item.text("id") ?? "", turn: turn))
            process.emit(Lines.completed(Lines.ran(item), turn: turn))
        } else {
            process.emit(Lines.completed(Lines.failed(item), turn: turn))
        }
        process.emit(Lines.delta("Done.", turn: turn))
        process.emit(Lines.turnCompleted(turn))
    }

    // MARK: - The whole path

    @Test("a held write runs only after ⌘⏎, with the item's own arguments, and the act goes on")
    func aHeldWriteRunsOnlyAfterThePress() async throws {
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                Self.asksForAWrite(process, turn: turn)
            case let .answer("q1", result):
                Self.ends(process, item: Lines.call("call-1"),
                          label: Lines.label(result, questionID: "mcp_tool_call_approval_call-1"), turn: "turn-1")
            default:
                break
            }
        }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let ready = try #require(await log.hold())
        #expect(ready.toolUseID == "call-1" && ready.requestID == Testbed.id("q1"))
        #expect(ready.askedByGlint && !ready.approvalWithheld)
        // D5, the fit: 708's exact keys on a personal plan are measured, so
        // the card offers Always allow.
        #expect(ready.requestShape == .measured)
        let proposal = try #require(ready.proposal)
        #expect(proposal.editing == .none)
        // Nothing answered before the press.
        #expect(host.last?.answers(to: "q1").isEmpty == true)
        let values: JSONValue = ["team": "Engineering", "title": "Login fails on Safari"]
        let decision = try #require(Testbed.allow(ready, values: values))
        #expect(await session.decide(decision) == .written)
        await log.turnEnded()
        #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Allow"])
        let events = log.events
        #expect(events.contains(.callEnded(toolUseID: "call-1", .sent(ActSent(
            reply: "Created ENG-1 (fixture).", tooLongToShow: false, sentInput: values
        )))))
        #expect(events.contains(.turnEnded(.answered)))
        #expect(events.first == .connecting && events.dropFirst().first == .connected)
        #expect(await session.allowsWritten.map(\.byRule) == [false])
        await session.cancel()
        #expect(await log.end().last == .ended(.closed))
    }

    @Test("Esc with a card up answers Cancel before anything else ends it, and nothing ran")
    func cancelAnswersCancel() async throws {
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard { Self.asksForAWrite(process, turn: turn) }
        }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        _ = try #require(await log.hold())
        await session.cancel()
        #expect(await log.end().last == .ended(.refused(.cancelled)))
        #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Cancel"])
        // Cancel before the interrupt (the plan's step 7).
        let process = try #require(host.last)
        let order = process.values.compactMap { value -> String? in
            if value["id"]?.stringValue == "q1" { return "answer" }
            return value["method"]?.stringValue == "turn/interrupt" ? "interrupt" : nil
        }
        #expect(order == ["answer", "interrupt"])
        #expect(await session.allowsWritten.isEmpty)
    }

    // MARK: - THREAT-MODEL's names

    @Test("refusesBeforeAnyTurnStart: a pre-flight that fails writes no turn")
    func refusesBeforeAnyTurnStart() async throws {
        let host = FakeCodexActHost()
        host.edits["account/read"] = { _ in ["account": .null, "requiresOpenaiAuth": true] }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let last = await log.end().last
        guard case .ended(.refused(.unexpectedSetup)) = last else {
            Issue.record("\(String(describing: last))")
            return
        }
        #expect(host.last?.request("turn/start") == nil)
        #expect(host.last?.isRunning == false)

        // A managed policy refuses as well.
        let managed = FakeCodexActHost()
        managed.edits["configRequirements/read"] = { _ in ["requirements": ["allowedApprovalPolicies": ["never"]]] }
        let second = ConversationLog(await Testbed.session(managed).startConversation(Testbed.request()))
        guard case .ended(.refused) = await second.end().last else {
            Issue.record("a managed policy did not refuse")
            return
        }
        #expect(managed.last?.request("turn/start") == nil)
    }

    @Test("learnsOnceAndChecksAgain: a flag the lists predate is learnt off for the version, once")
    func learnsOnceAndChecksAgain() async throws {
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard { process.emit(Lines.turnCompleted(turn)) }
        }
        host.edits["experimentalFeature/list"] = { [weak host] entries in
            // The first process reports it on; after the learn, off.
            let on = (host?.processes.count ?? 0) <= 1
            return .array((entries.arrayValue ?? []) + [CodexActPreflightFixture.feature("cli_daybreak", enabled: on)])
        }
        let session = Testbed.session(host, learnStore: store)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        await log.turnEnded()
        // Discovery, its one learned respawn, then the direct process: three.
        #expect(host.processes.count == 3)
        #expect(store.learned(forCLIVersion: "0.172.0").features == ["cli_daybreak"])
        #expect(host.processes.first?.request("turn/start") == nil)
        #expect(host.processes.last?.request("turn/start") != nil)
        await session.cancel()
        _ = await log.end()

        // Still on after the one respawn: refused, never learnt again.
        let stubborn = FakeCodexActHost()
        stubborn.edits["experimentalFeature/list"] = { entries in
            .array((entries.arrayValue ?? []) + [CodexActPreflightFixture.feature("cli_dusk", enabled: true)])
        }
        let again = ConversationLog(await Testbed.session(stubborn).startConversation(Testbed.request()))
        #expect(await again.end().last == .ended(.refused(.cliChanged)))
        #expect(stubborn.processes.count == 2)
        #expect(stubborn.processes.allSatisfy { $0.request("turn/start") == nil })
    }

    @Test("anUnknownItemPausesActsForThatVersion: the act ends, and the next is refused before a thread")
    func anUnknownItemPausesActsForThatVersion() async throws {
        let store = InMemoryCodexLearnStore()
        let host = FakeCodexActHost { process, heard in
            // The first act's process that takes the turns (the second
            // spawned) only: the version's next act passes once lifted.
            if case let .turnStart(_, _, turn) = heard, process.processIdentifier == 7001 {
                process.emit(Lines.started(["id": "x-1", "type": "brandNewThing"], turn: turn))
            }
        }
        let breakers = InMemoryActBreakerStore()
        let session = Testbed.session(host, learnStore: store, breakers: breakers)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.refused(.protocolDrift("unknownItem"))))
        let pause = try #require(store.actPause())
        #expect(pause.reason == .unknownItem && pause.cliVersion == "0.172.0" && pause.glintBuild == "0.4.0 (1)")
        #expect(store.pause() == nil)
        #expect(breakers.trip(for: .chatgpt) == nil)

        let next = ConversationLog(await session.startConversation(Testbed.request()))
        #expect(await next.end().last == .ended(.refused(.cliChanged)))
        #expect(host.last?.methods == ["initialize"])
        // Another Codex version lifts it.
        store.setActPause(CodexActPause(reason: .unknownItem, cliVersion: "0.171.0", glintBuild: "0.4.0 (1)",
                                        since: Date()))
        let lifted = ConversationLog(await session.startConversation(Testbed.request()))
        _ = await lifted.wait { $0.contains(.connected) }
        #expect(store.actPause() == nil)
        await session.cancel()
        _ = await lifted.end()
    }

    @Test("progressBeforeAllowIsMayHaveHappened: progress on a call never allowed trips ChatGPT's breaker only")
    func progressBeforeAllowIsMayHaveHappened() async throws {
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard {
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.progress("call-1", turn: turn))
            }
        }
        let breakers = InMemoryActBreakerStore()
        let log = ConversationLog(await Testbed.session(host, breakers: breakers)
            .startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.mayHaveHappened(.progressWithoutAllow)))
        #expect(breakers.trip(for: .chatgpt)?.reason == .progressWithoutAllow)
        #expect(breakers.trip(for: .claude) == nil)
    }

    @Test("completionUnaskedIsMayHaveHappened: a result for a call nobody asked about trips")
    func completionUnaskedIsMayHaveHappened() async throws {
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard {
                let call = Lines.call("call-1")
                process.emit(Lines.started(call, turn: turn))
                process.emit(Lines.completed(Lines.ran(call), turn: turn))
            }
        }
        let breakers = InMemoryActBreakerStore()
        let log = ConversationLog(await Testbed.session(host, breakers: breakers)
            .startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.mayHaveHappened(.ranWithoutApproval)))
        #expect(breakers.trip(for: .chatgpt)?.reason == .ranWithoutApproval)
        #expect(breakers.trip(for: .claude) == nil)
    }

    @Test("aResourceToolItemEndsTheActAndSaysSo: never evidence, even with progress and a result after it")
    func aResourceToolItemEndsTheActAndSaysSo() async throws {
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard {
                let item: JSONValue = ["id": "res-1", "type": "mcpToolCall", "server": "codex_apps",
                                       "tool": "list_mcp_resources", "status": "inProgress",
                                       "arguments": ["server": "codex_apps"], "appContext": .null]
                process.emit(Lines.started(item, turn: turn))
                process.emit(Lines.progress("res-1", turn: turn))
                process.emit(Lines.completed(item.editingMembers {
                    $0["status"] = "completed"
                    $0["result"] = ["content": [["type": "text", "text": "{}"]]]
                }, turn: turn))
            }
        }
        let breakers = InMemoryActBreakerStore()
        let store = InMemoryCodexLearnStore()
        let log = ConversationLog(await Testbed.session(host, learnStore: store, breakers: breakers)
            .startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.endedOnResourceRead(nil)))
        #expect(breakers.trip(for: .chatgpt) == nil)
        #expect(store.actPause() == nil)
    }

    @Test("aNullAppContextEndsTheAct: Cancel-free end, the version paused, never a trip")
    func aNullAppContextEndsTheAct() async throws {
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard {
                process.emit(Lines.started(Lines.call("call-1", appContext: false), turn: turn))
            }
        }
        let store = InMemoryCodexLearnStore()
        let breakers = InMemoryActBreakerStore()
        let log = ConversationLog(await Testbed.session(host, learnStore: store, breakers: breakers)
            .startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.refused(.cliChanged)))
        #expect(store.actPause()?.reason == .noAppContext)
        #expect(breakers.trip(for: .chatgpt) == nil)
    }

    @Test("aConnectorlessToolPausesActsForThatVersion: refused at the pre-flight, no thread turn")
    func aConnectorlessToolPausesActsForThatVersion() async throws {
        let host = FakeCodexActHost()
        host.edits["mcpServerStatus/list"] = { entries in
            .array((entries.arrayValue ?? []).map { server in
                server.editing(["tools"]) { tools in
                    tools.editingMembers { members in
                        let first = members.keys.sorted()[0]
                        members[first] = members[first]?.editing(["_meta"]) { meta in
                            meta.editingMembers { $0["connector_id"] = nil }
                        }
                    }
                }
            })
        }
        let store = InMemoryCodexLearnStore()
        let log = ConversationLog(await Testbed.session(host, learnStore: store).startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.refused(.cliChanged)))
        #expect(store.actPause()?.reason == .connectorlessTool)
        #expect(host.last?.request("turn/start") == nil)
    }

    @Test("configDigestAfterEveryAllow: a remembered approval in config.toml ends the act and pauses, no trip")
    func configDigestAfterEveryAllow() async throws {
        let paths = CodexTestbed.paths()
        let host = FakeCodexActHost(paths: paths) { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                Self.asksForAWrite(process, turn: turn)
            case .answer("q1", _):
                // Codex remembering the approval, as `persist-config` does.
                if let handle = try? FileHandle(forWritingTo: paths.configFile) {
                    _ = try? handle.seekToEnd()
                    try? handle.write(contentsOf: Data("\n[apps.x.tools.y]\napproval_mode = \"approve\"\n".utf8))
                    try? handle.close()
                }
                process.emit(Lines.completed(Lines.ran(Lines.call("call-1")), turn: "turn-1"))
            default:
                break
            }
        }
        let store = InMemoryCodexLearnStore()
        let breakers = InMemoryActBreakerStore()
        let session = Testbed.session(host, learnStore: store, breakers: breakers)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let ready = try #require(await log.hold())
        let decision = try #require(Testbed.allow(ready, values: ["team": "Engineering",
                                                                  "title": "Login fails on Safari"]))
        #expect(await session.decide(decision) == .written)
        let last = await log.end().last
        #expect(last == .ended(.mayHaveHappened(.endedAfterAllow("configChanged"))))
        #expect(store.actPause()?.reason == .configChanged)
        #expect(breakers.trip(for: .chatgpt) == nil)
    }

    @Test("aReadByRuleSaysLooking: a read on a personal plan runs by rule, shows its step, and no card")
    func aReadByRuleSaysLooking() async throws {
        let read = Lines.call("call-r", tool: "linear_search_issues",
                              arguments: ["team": "Engineering", "query": "see https://example.com/a"],
                              readOnlyHint: true)
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                process.emit(Lines.started(read, turn: turn))
                process.emit(Lines.question("q-r", itemID: "call-r", turn: turn))
            case .answer("q-r", _):
                process.emit(Lines.progress("call-r", turn: "turn-1"))
                process.emit(Lines.completed(Lines.ran(read), turn: "turn-1"))
                process.emit(Lines.turnCompleted("turn-1"))
            default:
                break
            }
        }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let events = await log.turnEnded()
        #expect(log.holds.isEmpty)
        #expect(events.contains(.looking(ActLookup(toolUseID: "call-r", serverName: "Linear",
                                                   toolName: "linear_search_issues",
                                                   addresses: ["https://example.com/a"]))))
        #expect(events.contains(.callEnded(toolUseID: "call-r", .lookedUp)))
        #expect(Testbed.labels(host.last, request: "q-r", itemID: "call-r") == ["Allow"])
        #expect(await session.allowsWritten.map(\.byRule) == [true])
        await session.cancel()
        _ = await log.end()
    }

    @Test("aWorkspacePlanHoldsReadsAndShapesManaged: on a workspace every step asks, shaped managed (I3)")
    func aWorkspacePlanHoldsReadsAndShapesManaged() async throws {
        let read = Lines.call("call-r", tool: "linear_search_issues", arguments: ["team": "Engineering"],
                              readOnlyHint: true)
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard {
                process.emit(Lines.started(read, turn: turn))
                process.emit(Lines.question("q-r", itemID: "call-r", turn: turn))
            }
        }
        host.edits["account/read"] = Testbed.workspace
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let ready = try #require(await log.hold())
        #expect(ready.requestShape == .managedPolicy(reason: nil))
        #expect(ready.autoVerdict == .managedPolicy(reason: nil))
        #expect(host.last?.answers(to: "q-r").isEmpty == true)
        #expect(await session.allowsWritten.isEmpty)
        await session.cancel()
        _ = await log.end()
    }

    @Test("aParallelAskQueues: a second question waits behind the card, and shows when the first is answered")
    func aParallelAskQueues() async throws {
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard {
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.started(Lines.call("call-2", arguments: ["team": "Engineering", "title": "Two"]),
                                           turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
                process.emit(Lines.question("q2", itemID: "call-2", turn: turn))
            }
        }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let first = try #require(await log.hold())
        #expect(first.requestID == Testbed.id("q1"))
        // Not a correlation failure, and not a second card yet.
        try await Task.sleep(for: .milliseconds(200))
        #expect(log.holds.count == 1)
        #expect(log.last == nil)
        #expect(await session.decide(.decline(requestID: Testbed.id("q2"))) == .notReady)
        #expect(await session.decide(.decline(requestID: Testbed.id("q1"))) == .written)
        let second = try #require(await log.hold(2))
        #expect(second.requestID == Testbed.id("q2"))
        #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Cancel"])
        await session.cancel()
        _ = await log.end()
        #expect(Testbed.labels(host.last, request: "q2", itemID: "call-2") == ["Cancel"])
    }

    @Test("aThirteenthCallEndsTheTurn: the 13th call of a message is never allowed, and the turn stops")
    func aThirteenthCallEndsTheTurn() async throws {
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                for index in 1 ... 13 {
                    process.emit(Lines.started(Lines.call("call-\(index)"), turn: turn))
                }
            case let .interrupt(turn):
                process.emit(Lines.question("q13", itemID: "call-13", turn: turn ?? ""))
                process.emit(Lines.turnCompleted(turn ?? "", status: "interrupted"))
            default:
                break
            }
        }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let events = await log.turnEnded()
        #expect(events.contains(.turnEnded(.maxTurns)))
        #expect(log.holds.isEmpty)
        #expect(Testbed.labels(host.last, request: "q13", itemID: "call-13") == ["Cancel"])
        #expect(host.last?.request("turn/interrupt") != nil)
        await session.cancel()
        _ = await log.end()
    }

    // MARK: - Follow-ups and steering

    @Test("a decline is steered once the call has ended; a turn that will not take it carries it to the next")
    func aDeclineIsSteered() async throws {
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(1, _, turn):
                Self.asksForAWrite(process, turn: turn)
            case .answer("q1", _):
                process.emit(Lines.completed(Lines.failed(Lines.call("call-1")), turn: "turn-1"))
            case .steer:
                process.emit(Lines.turnCompleted("turn-1"))
            case let .turnStart(_, _, turn):
                process.emit(Lines.turnCompleted(turn))
            default:
                break
            }
        }
        host.steerRefused = true
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        _ = try #require(await log.hold())
        #expect(await session.decide(.decline(requestID: Testbed.id("q1"))) == .written)
        await log.turnEnded()
        #expect(log.events.contains(.callEnded(toolUseID: "call-1", .declined)))
        let steer = try #require(host.last?.request("turn/steer"))
        #expect(steer["params"]?["input"]?.arrayValue?.first?.text("text") == ActRules.declineMessage)
        #expect(steer["params"]?.text("expectedTurnId") == "turn-1")
        // The steer was refused: the next turn carries it after the user's words.
        #expect(await session.send(PromptBuilder.actFollowUp(prompt: "try again")) == .sent)
        await log.turnEnded(2)
        let second = try #require(host.last?.request("turn/start", 1))
        let texts = second["params"]?["input"]?.arrayValue?.compactMap { $0.text("text") } ?? []
        #expect(texts.count == 2 && texts.last == ActRules.declineMessage)
        #expect(texts.first?.hasPrefix(PromptBuilder.followUpLine) == true)
        await session.cancel()
        _ = await log.end()
    }

    @Test("a follow-up while a turn runs is busy; one Glint would not build ends the act")
    func followUps() async throws {
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(index, _, turn) = heard, index > 1 { process.emit(Lines.turnCompleted(turn)) }
        }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        _ = await log.wait { $0.contains(.connected) }
        #expect(await session.send(PromptBuilder.actFollowUp(prompt: "more")) == .busy)
        host.last?.emit(Lines.turnCompleted("turn-1"))
        await log.turnEnded()
        #expect(await session.send(FollowUp(user: "/model opus", actWords: nil)) == .ended)
        #expect(await log.end().last == .ended(.refused(.invariant("a follow-up Glint will not send"))))
    }

    @Test("a Claude scope or a message Glint did not build spawns nothing")
    func wrongRequests() async throws {
        let host = FakeCodexActHost()
        let session = Testbed.session(host)
        let claude = ConversationLog(await session.startConversation(ActChat.request()))
        #expect(await claude.end().last == .ended(.refused(.invariant("a Claude act is never ChatGPT's"))))
        let slash = ActConversationRequest(scope: .chatgpt(Testbed.scope()), message: "/clear", sentSelection: "")
        let other = ConversationLog(await session.startConversation(slash))
        #expect(await other.end().last == .ended(.refused(.invariant("the act message could not be built"))))
        #expect(host.processes.isEmpty)
    }

    @Test("a second conversation while one runs is busy; discovery lists connections by name only")
    func busyAndDiscovery() async throws {
        let host = FakeCodexActHost()
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let second = ConversationLog(await session.startConversation(Testbed.request()))
        #expect(await second.end().last == .ended(.refused(.busy)))
        #expect(await session.discover() == .refused(.busy))
        await session.cancel()
        _ = await log.end()

        let outcome = await session.discover()
        guard case let .servers(servers, others) = outcome else {
            Issue.record("\(outcome)")
            return
        }
        #expect(servers.map(\.name) == ["Linear", "Notion", "Slack"])
        #expect(others.isEmpty && servers.allSatisfy { !$0.bindable && $0.status == "connected" })
        #expect(servers.first?.tools.contains("linear_create_issue") == true)
        #expect(host.last?.request("turn/start") == nil)
        #expect(host.last?.isRunning == false)
        #expect(await session.lastCLIVersion() == "0.172.0")
    }
}
