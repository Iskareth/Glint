//  ActBreakerTests.swift — acting with Claude turned off after a call Glint
//  never allowed ran, and kept off across relaunches and Claude Code
//  updates until a Glint build raises the breaker generation (the resilience
//  design's §5.5 and CA-14; lane W).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

private let heldWrite = ActChat.turnStart + ActWireFixtures.chatWriteToolUse + ActWireFixtures.chatPermissionRequest

private func startChat(_ session: ClaudeActSession) async -> ConversationLog {
    ConversationLog(await session.startConversation(ActChat.request()))
}

/// A conversation whose declined write ran anyway: the CLI answers Glint's
/// deny with the vendor's success.
private func ranAnywayHost() -> ChatHost {
    ChatHost { process, heard in
        switch heard {
        case .message: process.answer(heldWrite)
        case .answer: process.answer(ActWireFixtures.chatWriteResult)
        default: break
        }
    }
}

private let since = Date(timeIntervalSince1970: 1_800_000_000)

@Suite("The act breaker: what trips it")
struct ActBreakerRuleTests {
    /// Every "may have happened", and whether it is evidence that a call ran
    /// that Glint never allowed. A case added later fails here until it is
    /// decided.
    @Test("only a result for a call Glint never allowed trips")
    func evidence() {
        let table: [(ActViolation, ActBreaker.Reason?)] = [
            (.resultWithoutAllow, .resultWithoutAllow),
            (.foreignResult, .foreignResult),
            // Lane A's CA-13, decided at the merge: an unknown kind feeds the breaker.
            (.unknownNonExecutionKind, .unknownNonExecutionKind),
            (.secondCallAfterAllow, nil),
            (.withdrawnUnresolved, nil),
            (.withdrawnAfterAllow, nil),
            (.endedAfterAllow("closed"), nil),
            (.noResultAfterAllow, nil),
            (.unansweredCall, nil),
        ]
        for (violation, reason) in table {
            #expect(violation.breakerReason == reason, "\(violation.label)")
            #expect(violation.tripsBreaker == (reason != nil), "\(violation.label)")
        }
    }

    @Test("the guard records a trip with the generation, the version, the build and the date, nothing else")
    func guardRecords() throws {
        let store = InMemoryActBreakerStore()
        let breaker = ActBreakerGuard(engine: .claude, store: store, generation: 1, glintBuild: "1.0 (7)",
                                      date: { since })
        #expect(breaker.refusal() == nil)
        #expect(!breaker.observe(.unansweredCall, cliVersion: "2.1.330"))
        #expect(store.trip(for: .claude) == nil)
        #expect(breaker.observe(.resultWithoutAllow, cliVersion: "2.1.330"))
        let trip = try #require(store.trip(for: .claude))
        #expect(trip == ActBreaker.Trip(generation: 1, cliVersion: "2.1.330", glintBuild: "1.0 (7)", since: since,
                                        reason: .resultWithoutAllow))
        #expect(store.trip(for: .chatgpt) == nil, "one engine's breaker is not the other's")
        #expect(breaker.refusal() == .breakerTripped)
    }

    @Test("a raised generation lifts the trip and removes it; the same generation never does")
    func guardLifts() {
        let store = InMemoryActBreakerStore()
        store.record(ActBreaker.Trip(generation: 1, cliVersion: "2.1.330", glintBuild: "1.0 (7)", since: since,
                                     reason: .resultWithoutAllow), for: .claude)
        let sameGeneration = ActBreakerGuard(engine: .claude, store: store, generation: 1, glintBuild: "1.1 (9)",
                                             date: { since })
        #expect(sameGeneration.refusal() == .breakerTripped, "a new build at the same generation still blocks")
        #expect(store.trip(for: .claude) != nil)
        let raised = ActBreakerGuard(engine: .claude, store: store, generation: 2, glintBuild: "1.1 (9)",
                                     date: { since })
        #expect(raised.refusal() == nil)
        #expect(store.trip(for: .claude) == nil, "a lifted trip is removed, so the next records afresh")
    }
}

@Suite("The act breaker on Claude's act session", .timeLimit(.minutes(1)))
struct ClaudeActBreakerTests {
    /// The bound act: a result for a call Glint never allowed trips the
    /// breaker; the next act, the next conversation and learn are refused
    /// before anything spawns.
    @Test("a result without an allow trips, and nothing spawns after it")
    func boundActTrips() async throws {
        let store = InMemoryActBreakerStore()
        let host = ScriptedActHost(.init(answer: ActWireFixtures.toolUse + ActWireFixtures.vendorError))
        let session = ActSessionTestbed.session(host, breakers: store)
        let events = await ActSessionTestbed.until(await session.start(ActSessionTests.request))
        #expect(events.last == .mayHaveHappened(.resultWithoutAllow))
        let trip = try #require(store.trip(for: .claude))
        #expect(trip.generation == 1 && trip.reason == .resultWithoutAllow)
        #expect(trip.cliVersion == "2.1.278", "the act's own init named it")
        #expect(trip.glintBuild == "1.0 (7)")

        let spawned = host.processes.count
        #expect(await ActSessionTestbed.until(await session.start(ActSessionTests.request)) == [.refused(.breakerTripped)])
        #expect(await session.learnFields(ActSessionTests.request.target) == .refused(.breakerTripped))
        let chat = ConversationLog(await session.startConversation(ActChat.request()))
        #expect(await chat.end() == [.ended(.refused(.breakerTripped))])
        #expect(host.processes.count == spawned, "nothing spawned while the breaker holds")
    }

    /// The conversation: a declined call that ran trips it too.
    @Test("a conversation's call that ran without an allow trips")
    func conversationTrips() async throws {
        let store = InMemoryActBreakerStore()
        let host = ranAnywayHost()
        let session = ActChatTestbed.session(host, breakers: store)
        let log = await startChat(session)
        let ready = try #require(await log.hold())
        _ = await session.decide(.decline(requestID: ready.requestID))
        #expect(await log.end().last == .ended(.mayHaveHappened(.resultWithoutAllow)))
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
        let launches = host.launches.count
        #expect(await startChat(session).end() == [.ended(.refused(.breakerTripped))])
        #expect(host.launches.count == launches)
    }

    /// Learn (the fix round, CA-14): Settings › Actions › Learn its fields
    /// runs one turn under `dontAsk`, whose example call the CLI denies
    /// itself. A result that is no denial — a success, a vendor's error —
    /// means something other than Glint approved it: it trips the breaker,
    /// and nothing spawns after it. Mutation: `finish` not calling `observe`
    /// — no trip.
    @Test("a learn whose example call came back other than a denial trips", arguments: [
        ActWireFixtures.toolResult, ActWireFixtures.vendorError,
    ])
    func learnTrips(answer: [String]) async throws {
        let store = InMemoryActBreakerStore()
        let host = ScriptedActHost(.init(answer: ActWireFixtures.learnToolUse + answer))
        let session = ActSessionTestbed.session(host, breakers: store)
        let target = ActTestTargets.linear(otherServers: [], otherTools: [])
        #expect(await session.learnFields(target) == .violation(target.toolName, ranUnasked: true))
        let trip = try #require(store.trip(for: .claude))
        #expect(trip == ActBreaker.Trip(generation: 1, cliVersion: "2.1.278", glintBuild: "1.0 (7)",
                                        since: trip.since, reason: .resultWithoutAllow))

        let spawned = host.processes.count
        #expect(await session.learnFields(target) == .refused(.breakerTripped))
        #expect(await ActSessionTestbed.until(await session.start(ActSessionTests.request)) == [.refused(.breakerTripped)])
        #expect(await ConversationLog(await session.startConversation(ActChat.request())).end()
            == [.ended(.refused(.breakerTripped))])
        #expect(host.processes.count == spawned, "nothing spawned while the breaker holds")
    }

    /// A learn whose call never came back, came back a host's measured
    /// denial, or that Claude Code asked Glint about (`can_use_tool`, denied
    /// — the scripted CLI then writes that denial), may have run — the card
    /// says so — but nothing shows that anything ran: the breaker is left
    /// alone, and the next learn spawns. Mutation: `breakerEvidence` read
    /// off every violation, or a measured denial taken as evidence — these
    /// trip.
    @Test("a learn that ended with its call unanswered, denied, or asked about does not trip", arguments: [
        ActWireFixtures.maxTurnsResult, ActWireFixtures.denied, ActWireFixtures.permissionRequest,
    ])
    func learnWithoutEvidenceDoesNotTrip(answer: [String]) async throws {
        let store = InMemoryActBreakerStore()
        let host = ScriptedActHost(.init(answer: ActWireFixtures.learnToolUse + answer))
        let session = ActSessionTestbed.session(host, breakers: store)
        let target = ActTestTargets.linear(otherServers: [], otherTools: [])
        #expect(await session.learnFields(target) == .violation(target.toolName))
        #expect(store.trip(for: .claude) == nil)
        let spawned = host.processes.count
        _ = await session.learnFields(target)
        #expect(host.processes.count == spawned + 1, "the next learn was refused")
    }

    /// §5.5: tripped on version A still blocks on version B — the session
    /// never reads the version to decide — across a relaunch (a new session
    /// over the same store), and a new build at the same generation still
    /// blocks; a raised generation lifts it, and the act then spawns.
    @Test("off across relaunches and Claude Code updates, until a raised generation")
    func staysOff() async throws {
        let store = InMemoryActBreakerStore()
        store.record(ActBreaker.Trip(generation: 1, cliVersion: "2.1.1", glintBuild: "0.9 (1)", since: since,
                                     reason: .resultWithoutAllow), for: .claude)
        // The fixture's init says 2.1.278: another version, another build.
        let host = ScriptedActHost(.init())
        let relaunched = ActSessionTestbed.session(host, breakers: store)
        #expect(await ActSessionTestbed.until(await relaunched.start(ActSessionTests.request))
            == [.refused(.breakerTripped)])
        #expect(host.processes.isEmpty)

        let raised = ActSessionTestbed.session(host, breakers: store, breakerGeneration: 2)
        let stream = await raised.start(ActSessionTests.request)
        let ready = await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)
        #expect(ActProcessTestbed.ready(ready) != nil, "acting resumes on a raised generation: \(ready)")
        #expect(host.processes.count == 1)
        #expect(store.trip(for: .claude) == nil)
        await raised.cancel()
    }

    /// Discovery runs `/clear` alone — no model turn, nothing acted — and
    /// lists the connections whatever the breaker says. Plain answers never
    /// read the breaker at all: `ClaudeCodeEngine` has no store for it.
    @Test("listing the connections is not acting")
    func discoveryIsUntouched() async {
        let store = InMemoryActBreakerStore()
        store.record(ActBreaker.Trip(generation: 1, cliVersion: nil, glintBuild: "1.0 (7)", since: since,
                                     reason: nil), for: .claude)
        let session = ActSessionTestbed.session(ScriptedActHost(.init()), breakers: store)
        if case .refused(.breakerTripped) = await session.discover() {
            Issue.record("discovery was refused by the breaker")
        }
    }

    /// The record holds nothing of the user's: no connection, no tool, no
    /// value — only the generation, the version, the build, the date and the
    /// schema word.
    @Test("the kept trip holds nothing of the user's")
    func nothingOfTheUsers() async throws {
        try withScratchDefaults("actBreakerStore") { defaults in
            let store = UserDefaultsActBreakerStore(defaults: defaults)
            let breaker = ActBreakerGuard(engine: .claude, store: store, generation: 1, glintBuild: "1.0 (7)",
                                          date: { since })
            breaker.observe(.foreignResult, cliVersion: "2.1.330")
            let raw = try #require(defaults.dictionary(forKey: "engines.claude.actBreaker"))
            #expect(Set(raw.keys) == ["generation", "cliVersion", "glintBuild", "since", "reason"])
            let values = raw.values.map { "\($0)" }.joined(separator: " ")
            for name in ["Linear", "save_issue", "mcp__", "claude.ai", "Export"] {
                #expect(!values.contains(name), "\(name) in \(values)")
            }
        }
    }

    /// The simulated session holds the same rule, on a store that forgets
    /// with the process (D37).
    @Test("the fake session trips and refuses by the same rule")
    func fakeSession() async throws {
        let store = InMemoryActBreakerStore()
        let fake = FakeActSession(script: .mayHaveHappened(.resultWithoutAllow), readyAfter: .zero,
                                  breakers: store)
        guard case .fields = await fake.learnFields(ActSessionTests.request.target) else {
            Issue.record("the fake's learn was refused before any trip")
            return
        }
        let stream = await fake.start(ActSessionTests.request)
        let ready = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)))
        let values = ActSessionTests.values
        let token = try #require(ActRules.token(for: ready, values: values))
        #expect(await fake.commit(token, values: values) == .allowed)
        #expect(await ActSessionTestbed.until(stream) == [.mayHaveHappened(.resultWithoutAllow)])
        #expect(store.trip(for: .claude)?.reason == .resultWithoutAllow)
        #expect(await ActSessionTestbed.until(await fake.start(ActSessionTests.request)) == [.refused(.breakerTripped)])
        let chat = ConversationLog(await fake.startConversation(ActChat.request()))
        #expect(await chat.end() == [.ended(.refused(.breakerTripped))])
        #expect(await fake.learnFields(ActSessionTests.request.target) == .refused(.breakerTripped))
    }
}
