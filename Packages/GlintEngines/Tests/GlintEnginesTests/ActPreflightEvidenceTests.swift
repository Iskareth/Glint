//  ActPreflightEvidenceTests.swift — a call that ran during the pre-flight
//  (the safety-core review's ACT-3, 2026-11-29).
//
//  A Claude Code whose `/clear` reaches the model (CA-2) can have the model
//  call a tool before any message of Glint's is written; something else's
//  approval (P9) can let it run. The pre-flight used to end such a process
//  with its grace, drop what it wrote meanwhile, and say "…Nothing was
//  sent." Now the process is ended at once (SIGTERM, as read mode does), and
//  every call and result the pre-flight read or the process wrote while
//  being ended is judged by the flow's own rule (`ActRules.preflightEvidence`):
//  a result Glint never allowed is "may have happened", and trips the
//  breaker.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

/// A `claude` whose every `/clear` is answered with an `init` and then
/// `answer` — the model answering it, in a test's words.
final class PreflightCallHost: ProcessHost, @unchecked Sendable {
    let lines: @Sendable (String) -> [String]
    let conversation: Bool
    private let lock = NSLock()
    private var made: [FakeClaudeProcess] = []
    init(conversation: Bool = false, _ answer: [String]) {
        self.conversation = conversation
        lines = { [$0] + answer }
    }

    /// Every `/clear` answered with `lines` of the process's own `init`.
    init(lines: @escaping @Sendable (String) -> [String]) {
        conversation = false
        self.lines = lines
    }

    var processes: [FakeClaudeProcess] { lock.withLock { made } }

    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        let process = FakeClaudeProcess()
        process.exitsWhenInputCloses = false
        lock.withLock { made.append(process) }
        let cwd = spec.workingDirectory.resolvingSymlinksInPath().path
        let initLine = conversation ? ChatHost.initLine(cwd: cwd, disallowed: ChatHost.disallowed(in: spec.arguments))
            : ActWireFixtures.actInit[0].replacingOccurrences(of: ActWireFixtures.cwdPlaceholder, with: cwd)
        let lines = lines
        process.onWrite = { process, written in
            guard case let .user(text) = written, text == ClaudeRecipe.clear else { return }
            process.answer(lines(initLine))
        }
        return process
    }
}

@Suite("ACT-3: a call that ran during the pre-flight", .timeLimit(.minutes(1)))
struct ActPreflightEvidenceTests {
    static let success = ActChat.okResult(toolUse: ActWireFixtures.toolUseID)

    /// The model's call and its success, or the success alone, before any
    /// message of Glint's: "may have happened", the breaker tripped, and
    /// nothing spawns after. Mutation: the pre-flight's lines not judged —
    /// "Claude Code changed…", no trip.
    @Test("a bound act's pre-flight call trips", arguments: [false, true])
    func boundAct(resultFirst: Bool) async {
        let store = InMemoryActBreakerStore()
        let host = PreflightCallHost(resultFirst ? [Self.success] : [ActWireFixtures.toolUse[0], Self.success])
        let session = ActSessionTestbed.session(host, quitGrace: .milliseconds(300), breakers: store)
        let events = await ActSessionTestbed.until(await session.start(ActSessionTests.request))
        #expect(events.last == .mayHaveHappened(.resultWithoutAllow))
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
        #expect(store.trip(for: .claude)?.cliVersion == "2.1.278", "the version the pre-flight's init named")
        let spawned = host.processes.count
        #expect(await ConversationLog(await session.startConversation(ActChat.request())).end()
            == [.ended(.refused(.breakerTripped))])
        #expect(host.processes.count == spawned)
    }

    /// A `/clear` answered locally whose `init` lists a tool the one free
    /// respawn would turn off — and a call's success, read while Glint ends
    /// the process: the respawn never happens; "may have happened", tripped.
    /// Mutation: the respawn branch's lines not judged — a second spawn.
    @Test func aRespawnsPreflightCallTrips() async {
        let store = InMemoryActBreakerStore()
        let host = PreflightCallHost { initLine in
            let listed = initLine.replacingOccurrences(of: #""tools":["\#(ActWireFixtures.toolName)"]"#,
                                                       with: #""tools":["\#(ActWireFixtures.toolName)","mcp__claude_ai_Linear__get_issue"]"#)
            return [ActWireFixtures.clearAnswer[0], listed, ActWireFixtures.clearAnswer[1], Self.success]
        }
        let session = ActSessionTestbed.session(host, quitGrace: .milliseconds(300), breakers: store)
        let events = await ActSessionTestbed.until(await session.start(ActSessionTests.request))
        #expect(events.last == .mayHaveHappened(.resultWithoutAllow))
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
        #expect(host.processes.count == 1, "no respawn after a call ran")
    }

    /// A conversation's, partial messages on: the model's `message_start`,
    /// a write something else approved, its success — all while Glint ends
    /// the process. Mutation: as above.
    @Test func conversation() async {
        let store = InMemoryActBreakerStore()
        let host = PreflightCallHost(conversation: true, ActWireFixtures.chatMessageStart
            + ActWireFixtures.chatWriteToolUse + ActWireFixtures.chatWriteResult)
        let session = ActChatTestbed.session(host, quitGrace: .milliseconds(300), breakers: store)
        let words = await ConversationLog(await session.startConversation(ActChat.request())).end()
        #expect(words.last == .ended(.mayHaveHappened(.resultWithoutAllow)))
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
    }

    /// A conversation's read, which its rules let run unasked, is no
    /// evidence: the pre-flight refuses in the changed words, and nothing
    /// trips — the conversation's own ledger judges, not a bound act's. With
    /// no `message_start` first, the read's call is the line the pre-flight
    /// ends at, and is kept for the judgement. Mutation: a bound act's rule
    /// for a conversation, or the pre-flight's own lines not kept — a false
    /// trip.
    @Test("a conversation's read in the pre-flight is no evidence", arguments: [true, false])
    func aConversationsReadIsNoEvidence(messageStart: Bool) async {
        let store = InMemoryActBreakerStore()
        let host = PreflightCallHost(conversation: true, (messageStart ? ActWireFixtures.chatMessageStart : [])
            + ActWireFixtures.chatReadToolUse + ActWireFixtures.chatReadResult)
        let session = ActChatTestbed.session(host, quitGrace: .milliseconds(300), breakers: store)
        let words = await ConversationLog(await session.startConversation(ActChat.request())).end()
        #expect(words.last == .ended(.refused(.cliShape(ClaudeActSession.clearNotLocal))))
        #expect(store.trip(for: .claude) == nil)
    }

    /// A call Glint denied in the pre-flight, its measured denial read late:
    /// nothing ran, nothing trips.
    @Test func aDeniedCallIsNoEvidence() async {
        let store = InMemoryActBreakerStore()
        let host = PreflightCallHost(ActWireFixtures.toolUse + ActWireFixtures.permissionRequest
            + [ActWireFixtures.denied[0]])
        let session = ActSessionTestbed.session(host, quitGrace: .milliseconds(300), breakers: store)
        let events = await ActSessionTestbed.until(await session.start(ActSessionTests.request))
        #expect(events.last == .refused(.cliShape(ClaudeActSession.clearNotLocal)))
        #expect(store.trip(for: .claude) == nil)
    }

    /// Learn's pre-flight: the example turn has not begun, and a call's
    /// success is the violation with the breaker's evidence.
    @Test func learn() async {
        let store = InMemoryActBreakerStore()
        let host = PreflightCallHost([ActWireFixtures.learnToolUse[0], Self.success])
        let session = ActSessionTestbed.session(host, quitGrace: .milliseconds(300), breakers: store)
        let target = ActTestTargets.linear(otherServers: [], otherTools: [])
        #expect(await session.learnFields(target) == .violation(target.toolName, ranUnasked: true))
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
    }

    /// Discovery — `/clear` alone — is refused by the breaker it tripped.
    @Test func discovery() async {
        let store = InMemoryActBreakerStore()
        let host = PreflightCallHost([ActWireFixtures.toolUse[0], Self.success])
        let session = ActSessionTestbed.session(host, quitGrace: .milliseconds(300), breakers: store)
        #expect(await session.discover() == .refused(.breakerTripped))
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
    }

    /// A-3: a `/clear` the model answers ends the process at once — SIGTERM,
    /// as read mode does — never after its grace, in which the model would
    /// go on. A grace of three seconds that the process never takes by
    /// itself (it outlives its input): the whole run well inside it. The
    /// same for a tool's result before any message, and for the next act on
    /// a version marked `clearNotLocal`, ended at its `init`. Mutation: each
    /// path leaving the grace — the run takes it.
    @Test("a /clear the model answers ends the process at once", arguments: ["bound", "conversation", "result"])
    func endsAtOnce(path: String) async {
        let host = switch path {
        case "conversation": PreflightCallHost(conversation: true, ActWireFixtures.chatMessageStart)
        case "result": PreflightCallHost([Self.success])
        default: PreflightCallHost([ActWireFixtures.closingText[0]])
        }
        var started = ContinuousClock.now
        if path == "conversation" {
            let session = ActChatTestbed.session(host, quitGrace: .seconds(3))
            let words = await ConversationLog(await session.startConversation(ActChat.request())).end()
            #expect(words.last == .ended(.refused(.cliShape(ClaudeActSession.clearNotLocal))))
        } else {
            let session = ActSessionTestbed.session(host, quitGrace: .seconds(3))
            let events = await ActSessionTestbed.until(await session.start(ActSessionTests.request))
            #expect(events.last == (path == "result" ? .mayHaveHappened(.resultWithoutAllow)
                    : .refused(.cliShape(ClaudeActSession.clearNotLocal))))
            if path == "bound" {
                #expect(ContinuousClock.now - started < .milliseconds(2500), "the process was left its grace")
                // The version is marked: the next act ends at its `init`.
                started = ContinuousClock.now
                let next = await ActSessionTestbed.until(await session.start(ActSessionTests.request))
                #expect(next.last == .refused(.cliShape(ClaudeActSession.clearNotLocal)))
                #expect(host.processes.count == 2)
            }
        }
        #expect(ContinuousClock.now - started < .milliseconds(2500), "the process was left its grace")
        #expect(host.processes.allSatisfy { $0.signals.first == .terminate })
    }
}
