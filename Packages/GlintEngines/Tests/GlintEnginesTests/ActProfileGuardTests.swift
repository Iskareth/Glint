//  ActProfileGuardTests.swift — a Read-mode engine never runs the act profile.
//
//  `EngineProfile.act` exists from M8 (PLAN §3.9 decision 2), and only the act
//  session runs it (`ClaudeActSession`). A `Request` naming it is a Glint bug,
//  and every Read-mode engine refuses it before anything is spawned or
//  written — `.invariantFailed`, like G8 — and G1 fails any `init` for it, so
//  even a path that slipped past the refusal could not pass on its account
//  (M8's act-mode threat-model review, P10).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("A Read-mode engine refuses the act profile")
struct ActProfileGuardTests {
    static func actRequest() -> Request {
        Request(profile: .act, system: "System A",
                user: "Rewrite the text inside <selection>.\n\n<selection>hi</selection>",
                model: "haiku", effort: .low)
    }

    @Test func claudeRefusesAnActRequestBeforeAnythingIsSpawned() async {
        let host = FakeClaudeHost()
        let engine = ClaudeTestbed.engine(host)
        let events = await ClaudeTestbed.collect(await engine.start(Self.actRequest()))
        #expect(events.count == 1)
        #expect(events.first?.errorKind == .invariantFailed)
        #expect(host.launches.isEmpty, "an act request spawned a Read-mode claude")
        #expect(await !engine.hasTurnInFlight)
    }

    /// Refused on a warm process too: nothing of it is written there.
    @Test func claudeRefusesAnActRequestOnAWarmProcess() async {
        let host = FakeClaudeHost()
        let engine = ClaudeTestbed.engine(host)
        await engine.warm()
        let before = host.last?.userTexts ?? []
        let events = await ClaudeTestbed.collect(await engine.start(Self.actRequest()))
        #expect(events.first?.errorKind == .invariantFailed)
        #expect(host.last?.userTexts == before, "something of an act request reached the warm process")
        #expect(host.launches.count == 1)
    }

    /// The review's round 2: `prepare(for:)` is refused too — the warm
    /// Read-mode process is left running and nothing is spawned for it.
    @Test func claudePreparesNothingForAnActRequest() async {
        let host = FakeClaudeHost()
        let engine = ClaudeTestbed.engine(host)
        await engine.prepare(for: Self.actRequest())
        #expect(host.launches.isEmpty, "prepare(for:) spawned a Read-mode claude for an act request")
        await engine.warm()
        let before = host.last?.userTexts ?? []
        await engine.prepare(for: Self.actRequest())
        #expect(host.launches.count == 1, "prepare(for:) respawned the warm process for an act request")
        #expect(host.processes.first?.isRunning == true, "the warm process was torn down")
        #expect(host.last?.userTexts == before, "something of an act request reached the warm process")
    }

    @Test func codexPreparesNothingForAnActRequest() async {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let request = Request(profile: .act, system: "System A",
                              user: "Rewrite the text inside <selection>.\n\n<selection>hi</selection>",
                              model: Request.engineDefaultModel, effort: .low)
        await engine.prepare(for: request)
        #expect(host.launches.isEmpty, "prepare(for:) spawned codex for an act request")
    }

    @Test func codexRefusesAnActRequestBeforeAnythingIsSpawned() async {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let request = Request(profile: .act, system: "System A",
                              user: "Rewrite the text inside <selection>.\n\n<selection>hi</selection>",
                              model: Request.engineDefaultModel, effort: .low)
        let events = await ClaudeTestbed.collect(await engine.start(request))
        #expect(events.count == 1)
        #expect(events.first?.errorKind == .invariantFailed)
        #expect(host.launches.isEmpty, "an act request spawned codex")
    }

    @Test func theFakeEngineRefusesAnActRequest() async {
        let engine = FakeEngine()
        let events = await ClaudeTestbed.collect(await engine.start(Self.actRequest()))
        #expect(events.count == 1)
        #expect(events.first?.errorKind == .invariantFailed)
        #expect(await engine.turnsStarted == 0)
    }

    /// G1 for `.act` fails every `init`, a clean Read-mode one included: only
    /// the act invariant can pass an act process.
    @Test func g1FailsEveryInitForTheActProfile() throws {
        var parser = StreamJSONParser()
        let messages = parser.feed(WireFixtures.rewriteTurn[0] + "\n")
        guard case let .initialized(event) = messages.first else {
            Issue.record("the fixture's init did not decode")
            return
        }
        #expect(event.invariantFailure(for: .readOnly) == nil)
        let failure = try #require(event.invariantFailure(for: .act))
        #expect(failure.contains("act invariant"))
    }
}
