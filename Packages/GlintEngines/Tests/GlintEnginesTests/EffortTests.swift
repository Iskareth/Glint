//  EffortTests.swift — the user's effort (M10a's seam; ENGINES §3.3's
//  effort note): `Engine.preferEffort`, like `preferModel`.
//
//  A warm process starts with the remembered effort, so a first turn that
//  carries it never cold-respawns; another effort applies from the next
//  conversation — Claude respawns on its chain before that first turn, never
//  under a follow-up; Codex sends effort only on a thread's first turn
//  (`CodexEngineTests.effortMapping`). Acts are untouched: `ActRecipe` fixes
//  Sonnet at low effort (`ActRecipeTests`).

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

private func effortArgument(_ spec: SpawnSpec?) -> String? {
    spec.flatMap { spec in spec.arguments.firstIndex(of: "--effort").map { spec.arguments[$0 + 1] } }
}

private func request(_ effort: Effort, system: String = "System A") -> Request {
    Request(profile: .readOnly, system: system, user: "Rewrite the text inside <selection>.\n\n<selection>hi</selection>",
            model: "sonnet", effort: effort)
}

@Suite("The user's effort")
struct EffortTests {
    /// The warm process is spawned with the preferred effort, and a first
    /// turn carrying it runs there — one launch. Mutation: `preferEffort`
    /// left a no-op on Claude.
    @Test(.timeLimit(.minutes(1)))
    func claudeWarmsWithThePreferredEffortAndTheFirstTurnRunsThere() async {
        let host = FakeClaudeHost()
        let engine = ClaudeTestbed.engine(host)
        await engine.preferEffort(.high)
        await engine.warm()
        #expect(effortArgument(host.launches.first) == "high")
        let events = await ClaudeTestbed.collect(await engine.start(request(.high)))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(host.launches.count == 1, "the remembered effort cost a cold respawn")
    }

    /// A change mid-conversation applies from the next one: the follow-up
    /// runs in the same process, and the next first turn, carrying the new
    /// effort, respawns before anything of it is sent. Mutation: respawn on
    /// `preferEffort`.
    @Test(.timeLimit(.minutes(1)))
    func aChangeAppliesFromTheNextConversation() async {
        let host = FakeClaudeHost()
        let engine = ClaudeTestbed.engine(host)
        await engine.warm()
        #expect(effortArgument(host.launches.first) == "low", "Low until chosen")
        _ = await ClaudeTestbed.collect(await engine.start(request(.low)))
        await engine.preferEffort(.medium)
        let more = await ClaudeTestbed.collect(await engine.followUp(PromptBuilder.followUp(prompt: "shorter")))
        #expect(ClaudeTestbed.text(more) == WireFixtures.rewriteAnswer)
        #expect(host.launches.count == 1, "a follow-up respawned for the new effort, mid-conversation")
        _ = await ClaudeTestbed.collect(await engine.start(request(.medium)))
        #expect(host.launches.count == 2)
        #expect(effortArgument(host.launches.last) == "medium")
    }

    /// `warm(model:effort:system:)` hands the effort over before the warm.
    @Test func theFakeWarmsWithTheHandedEffort() async {
        let engine = FakeEngine(script: .always(.stream(.rewrite)), sleeper: { _ in })
        await engine.warm(model: Request.engineDefaultModel, effort: .high, system: nil)
        #expect(await engine.effortAtWarm == [.high])
        #expect(await engine.preferredEffort == .high)
        _ = await ClaudeTestbed.collect(await engine.start(request(.high)))
        #expect(await engine.firstTurnEfforts == [.high])
    }
}

/// The same through a real child process (`fake-claude.sh --protocol`).
@Suite("The user's effort, against a real child process", .serialized)
struct EffortProcessTests {
    @Test(.timeLimit(.minutes(3)))
    func aWarmProcessSpawnedWithTheEffortTakesTheTurn() async throws {
        let rig = try ClaudeProcessTestbed.rig(["answer"])
        await rig.engine.preferEffort(.medium)
        await rig.engine.warm()
        let events = try #require(await ClaudeProcessTestbed.collect(
            await rig.engine.start(request(.medium, system: PromptBuilder.systemPrompt()))
        ), "the turn did not end")
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(rig.host.processes.count == 1, "the remembered effort cost a respawn")
        #expect(effortArgument(rig.host.specs.first) == "medium")
        await rig.engine.shutdown()
    }
}
