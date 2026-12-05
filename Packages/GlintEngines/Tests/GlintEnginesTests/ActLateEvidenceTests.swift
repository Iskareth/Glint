//  ActLateEvidenceTests.swift — the breaker's evidence is read whatever the
//  word already said (the safety-core review's ACT-2, 2026-11-29).
//
//  A result for a call Glint never allowed that arrives while Glint is
//  ending the process — or later in the same `user` line as a result that
//  ended the conversation without tripping — was dropped whenever the word
//  already said "Sent", a vendor's error, or a "may have happened" that does
//  not trip. Learn's `afterEnd` read late evidence whatever had been
//  decided; a bound act and a conversation now do too: a late result that
//  trips replaces the word, the allowed call's own late result and the CLI's
//  measured denials never do, and a word that already trips stands.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("ACT-2: late evidence, as values")
struct ActLateEvidenceValueTests {
    static func call(_ id: String) -> StreamJSONMessage {
        .assistantMessage(AssistantMessage(model: nil, text: "",
                                           toolUses: [ToolUse(id: id, name: ActWireFixtures.toolName, input: [:])]))
    }

    static func success(_ id: String) -> StreamJSONMessage {
        .user(UserLine(toolResults: [ToolResult(toolUseID: id, isError: nil, text: "Created.")]))
    }

    static func denial(_ id: String) -> StreamJSONMessage {
        .user(UserLine(toolResults: [ToolResult(toolUseID: id, isError: true, text: ActRules.measuredDenialText)]))
    }

    /// A bound act: whatever the word, a late result for a call other than
    /// the allowed one that is not the CLI's own denial trips — "another
    /// call" after an allow, "a result without an allow" before one.
    @Test func aBoundActReadsLateEvidenceWhateverTheWord() {
        let sent = ActEvent.sent(ActSent(reply: "Created.", tooLongToShow: false, sentInput: [:]))
        let afterAllow: [ActEvent] = [sent, .vendorError(reply: "x"), .mayHaveHappened(.endedAfterAllow("closed")),
                                      .mayHaveHappened(.secondCallAfterAllow), .mayHaveHappened(.noResultAfterAllow),
                                      .mayHaveHappened(.withdrawnAfterAllow)]
        let calls = ActRules.CallWatch()
        for word in afterAllow {
            #expect(ActRules.lastWord(after: word, calls: calls, allowed: "t-1", late: [Self.call("t-2"),
                                                                                         Self.success("t-2")])
                == .mayHaveHappened(.foreignResult), "\(word)")
            // The allowed call's own result, late, says nothing new.
            #expect(ActRules.lastWord(after: word, calls: calls, allowed: "t-1", late: [Self.success("t-1")]) == word)
            // Nor does the CLI's denial of a second call Glint denied.
            #expect(ActRules.lastWord(after: word, calls: calls, allowed: "t-1",
                                      late: [Self.call("t-2"), Self.denial("t-2")]) == word)
        }
        // Before any allow.
        for word in [ActEvent.mayHaveHappened(.unansweredCall), .mayHaveHappened(.withdrawnUnresolved)] {
            #expect(ActRules.lastWord(after: word, calls: calls, late: [Self.success("t-2")])
                == .mayHaveHappened(.resultWithoutAllow), "\(word)")
        }
        // A word that already trips stands.
        #expect(ActRules.lastWord(after: .mayHaveHappened(.foreignResult), calls: calls, late: [Self.success("t-2")])
            == .mayHaveHappened(.foreignResult))
    }

    /// A conversation: the same, by the ledger's judgement — a late result
    /// for an asked call nobody asked Glint about trips even after a
    /// "may have happened" that does not; the allowed call's own result, a
    /// read's, and a word that already trips stand.
    @Test func aConversationReadsLateEvidenceWhateverTheWord() {
        var allowed = CallLedger(scope: ActChat.scope())
        _ = allowed.held(PermissionRequest(requestID: "r1", toolName: ActChat.saveIssue, toolUseID: "t1",
                                           serverName: ActChat.linear, serverSource: "claudeai", input: [:],
                                           keys: ActRules.measuredRequestKeys))
        allowed.allowed(ActRules.AllowedCall(requestID: "r1", toolUseID: "t1", sent: [:]))
        let unasked = ActChat.write(toolUse: "t9", request: "r9", input: ["title": "t", "team": "ENG"])
        var parser = StreamJSONParser()
        let late = parser.feed(Data(([unasked.call, ActChat.okResult(toolUse: "t9")].joined(separator: "\n") + "\n")
                .utf8))
        #expect(late.count == 2)
        let words: [ActConversationEnd] = [.mayHaveHappened(.endedAfterAllow("closed")),
                                           .mayHaveHappened(.unansweredCall), .mayHaveHappened(.withdrawnAfterAllow),
                                           .mayHaveHappened(.noResultAfterAllow)]
        for word in words {
            #expect(ActRules.lastWord(after: word, ledger: allowed, late: late) == .mayHaveHappened(.resultWithoutAllow),
                    "\(word)")
            let own = parser.feed(Data((ActChat.okResult(toolUse: "t1") + "\n").utf8))
            #expect(ActRules.lastWord(after: word, ledger: allowed, late: own) == word)
            let read = parser.feed(Data(((ActWireFixtures.chatReadToolUse + ActWireFixtures.chatReadResult)
                    .joined(separator: "\n") + "\n").utf8))
            #expect(ActRules.lastWord(after: word, ledger: allowed, late: read) == word)
        }
        #expect(ActRules.lastWord(after: .mayHaveHappened(.foreignResult), ledger: allowed, late: late)
            == .mayHaveHappened(.foreignResult))
        // One late line: a non-tripping end first, a tripping one after it.
        var withdrawn = allowed
        #expect(withdrawn.withdrew(requestID: "r1") == .allowed)
        let line = StreamJSONMessage.user(UserLine(toolResults: [
            ToolResult(toolUseID: "t1", isError: nil, text: "Created."),
            ToolResult(toolUseID: "t-unseen", isError: nil, text: "Created."),
        ]))
        #expect(ActRules.lastWord(after: .refused(.cancelled), ledger: withdrawn, late: [line])
            == .mayHaveHappened(.foreignResult))
    }
}

@Suite("ACT-2: late evidence in a session", .timeLimit(.minutes(1)))
struct ActLateEvidenceSessionTests {
    /// A bound act whose allowed call came back Sent, then a result for a
    /// call Glint never allowed (a parallel call something else approved),
    /// read while Glint ends the process: "another call" ran, and the
    /// breaker trips. Mutation: the late scan skipped for "Sent" — Sent, no
    /// trip.
    @Test func aBoundActsLateForeignResultAfterSentTrips() async throws {
        let store = InMemoryActBreakerStore()
        let second = ActChat.okResult(toolUse: "toolu_glint_fixture_2", text: "Created issue ENG-2 (fixture).")
        let host = ScriptedActHost(.init(afterAllow: ActWireFixtures.toolResult + [second]
                + ActWireFixtures.maxTurnsResult))
        let session = ActSessionTestbed.session(host, breakers: store)
        let stream = await session.start(ActSessionTests.request)
        var iterator = stream.makeAsyncIterator()
        var ready: ActReady?
        while let event = await iterator.next() {
            if case let .ready(value) = event {
                ready = value
                break
            }
        }
        let held = try #require(ready)
        let values = ActProcessTestbed.values
        let token = try #require(ActRules.token(for: held, values: values))
        #expect(await session.commit(token, values: values) == .allowed)
        var rest: [ActEvent] = []
        while let event = await iterator.next() { rest.append(event) }
        #expect(rest.last == .mayHaveHappened(.foreignResult))
        #expect(store.trip(for: .claude)?.reason == .foreignResult)
    }

    /// The allowed call's own result after Sent changes nothing: Sent, no
    /// trip (the fixture's script, unchanged).
    @Test func aBoundActsSentStandsWithNothingLate() async throws {
        let store = InMemoryActBreakerStore()
        let host = ScriptedActHost()
        let session = ActSessionTestbed.session(host, breakers: store)
        let stream = await session.start(ActSessionTests.request)
        let ready = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream,
                                                                                     ActSessionTestbed.isReady)))
        let values = ActProcessTestbed.values
        let token = try #require(ActRules.token(for: ready, values: values))
        #expect(await session.commit(token, values: values) == .allowed)
        let rest = await ActSessionTestbed.until(stream)
        #expect(rest.contains { if case .sent = $0 { true } else { false } })
        #expect(store.trip(for: .claude) == nil)
    }

    /// A conversation closed (Esc) while an allowed call is out, whose late
    /// lines carry a call nobody asked Glint about and its success: the word
    /// was `endedAfterAllow`, which does not trip; the late result does.
    /// Mutation: the early return on "may have happened" — no trip.
    @Test func aConversationsLateEvidenceAfterMayHaveHappenedTrips() async throws {
        let store = InMemoryActBreakerStore()
        let unasked = ActChat.write(toolUse: "toolu_late_9", request: "cccccccc-0000-4000-8000-000000000099",
                                    input: ["title": "t", "team": "ENG", "description": "d"])
        let host = ChatHost(outlivesInput: true) { process, heard in
            switch heard {
            case .message:
                process.answer(ActChat.turnStart + ActWireFixtures.chatWriteToolUse
                    + ActWireFixtures.chatPermissionRequest)
            case .control:
                // Esc's interrupt, the allowed call still out: another call
                // shows and its result comes, approved by something else,
                // while Glint is ending the process.
                process.answer([unasked.call, ActChat.okResult(toolUse: "toolu_late_9")])
            default:
                break
            }
        }
        let session = ActChatTestbed.session(host, breakers: store)
        let log = ConversationLog(await session.startConversation(ActChat.request()))
        let ready = try #require(await log.hold())
        let values = try #require(ActChat.values(of: ready))
        let token = try #require(ActRules.token(for: ready, values: values))
        #expect(await session.decide(.allow(token, values: values)) == .written)
        await session.cancel()
        let events = await log.end()
        #expect(events.last == .ended(.mayHaveHappened(.resultWithoutAllow)))
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
    }

    /// One `user` line: the allowed call's result after the CLI withdrew it
    /// (`withdrawnAfterAllow`, which does not trip), then a result for a call
    /// Glint never saw (`foreignResult`, which does). Every result of the
    /// line is judged, and the tripping one ends it. Mutation: the loop
    /// ending at the first `.end` — `withdrawnAfterAllow`, no trip.
    @Test func aConversationJudgesEveryResultOfALine() async throws {
        let store = InMemoryActBreakerStore()
        let cancel = ActWireFixtures.cancel[0].replacingOccurrences(of: ActWireFixtures.requestID,
                                                                    with: "cccccccc-0000-4000-8000-000000000004")
        let line = ActChat.edited(ActWireFixtures.chatWriteResult[0]) { object in
            object["message"] = ["role": "user", "content": [
                ["tool_use_id": "toolu_glint_fixture_3", "type": "tool_result",
                 "content": [["type": "text", "text": "Created issue ENG-123 (fixture)."]]],
                ["tool_use_id": "toolu_never_seen", "type": "tool_result",
                 "content": [["type": "text", "text": "Created issue ENG-124 (fixture)."]]],
            ]]
        }
        let host = ChatHost { process, heard in
            switch heard {
            case .message:
                process.answer(ActChat.turnStart + ActWireFixtures.chatWriteToolUse
                    + ActWireFixtures.chatPermissionRequest)
            case .answer:
                process.answer([cancel, line])
            default:
                break
            }
        }
        let session = ActChatTestbed.session(host, breakers: store)
        let log = ConversationLog(await session.startConversation(ActChat.request()))
        let ready = try #require(await log.hold())
        let values = try #require(ActChat.values(of: ready))
        let token = try #require(ActRules.token(for: ready, values: values))
        #expect(await session.decide(.allow(token, values: values)) == .written)
        let events = await log.end()
        #expect(events.last == .ended(.mayHaveHappened(.foreignResult)))
        #expect(store.trip(for: .claude)?.reason == .foreignResult)
    }
}
