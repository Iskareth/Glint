//  ClaudeResilienceProcessTests.swift — read mode on a Claude Code Glint has
//  not seen, through a real child process (lane A, 2026-11-27).
//
//  `ClaudeResilienceTests` holds the rules on the in-memory `claude`; these
//  run `ClaudeCodeEngine` on the real `FoundationProcessHost` against
//  `Tools/fake-claude.sh --protocol`'s resilience modes, each the fixture's
//  own lines edited in place (`theProtocolFixtureIsWireFixtures`): real
//  pipes, a real pid, real stderr. What they prove is the process plumbing —
//  that a respawn really ends the process that taught it, that stderr is read
//  at start-up and only then — never anything about the real CLI.

import Darwin
import Foundation
import GlintCore
import Testing
@testable import GlintEngines

@Suite("Claude read mode on an unseen Claude Code, against a real child process", .serialized)
struct ClaudeResilienceProcessTests {
    /// What `pid` was sent, as user texts.
    static func texts(_ rig: ClaudeProcessTestbed.Rig, _ index: Int) -> [String] {
        let processes = rig.host.processes
        guard index < processes.count else { return [] }
        return rig.cli.userTexts(by: processes[index].processIdentifier)
    }

    /// CR-1: `EndConversation` left by `--tools ""` is learned off the
    /// pre-flight, one respawn denies it, and the turn answers there.
    @Test(.timeLimit(.minutes(3)))
    func aLeftoverToolCostsOneRespawnAndNoUserText() async throws {
        let learn = InMemoryClaudeLearnStore()
        let rig = try ClaudeProcessTestbed.rig(["leftover-tool"], learnStore: learn)
        let request = ClaudeTestbed.request()
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(request)))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(rig.host.processes.count == 2, "one respawn, and only one")
        #expect(Self.texts(rig, 0) == [ClaudeRecipe.clear])
        #expect(Self.texts(rig, 1) == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, request.user])
        #expect(await RealProcess.isGone(try #require(rig.host.processes.first).processIdentifier))
        #expect(learn.learned(forCLIVersion: "2.1.278").tools == ["EndConversation"])
        await rig.engine.shutdown()
    }

    /// The same, where the deny rule does not reach: refused after the one
    /// respawn, and the next turn refused by one spawn (§5.1 d).
    @Test(.timeLimit(.minutes(3)))
    func aLeftoverToolTheDenyCannotRemoveIsRefused() async throws {
        let rig = try ClaudeProcessTestbed.rig(["leftover-tool"], extraArguments: ["--sticky-tools"])
        let first = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(first.count == 1 && first.first?.errorKind == .invariantFailed, "\(first)")
        #expect(rig.host.processes.count == 2)
        let second = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(second.count == 1 && second.first?.errorKind == .invariantFailed, "\(second)")
        #expect(rig.host.processes.count == 3, "a spawn on a marked version respawned")
        for index in 0 ..< 3 {
            #expect(Self.texts(rig, index) == [ClaudeRecipe.clear])
        }
    }

    /// §5.1 a: a built-in plugin with its own server and tool — learned in
    /// one respawn, which lists neither.
    @Test(.timeLimit(.minutes(3)))
    func aPluginWithItsOwnToolGoesInOneRespawn() async throws {
        let rig = try ClaudeProcessTestbed.rig(["plugin-with-tool"],
                                               extraArguments: ["--builtin-plugins", "cc-plugin-new@builtin"])
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(rig.host.processes.count == 2)
        #expect(Self.texts(rig, 0) == [ClaudeRecipe.clear])
        await rig.engine.shutdown()
    }

    /// CR-8: stray lines before every answer are skipped; the turn answers.
    @Test(.timeLimit(.minutes(3)))
    func strayLinesAreSkipped() async throws {
        let rig = try ClaudeProcessTestbed.rig(["stray-lines"])
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(events.last?.isDone == true)
        #expect(await rig.engine.toleratedLines >= 3)
        await rig.engine.shutdown()
    }

    /// CR-16: a tool's block pauses Claude answers for the version; the next
    /// turn's passing pre-flight is refused before the user's text.
    @Test(.timeLimit(.minutes(3)), arguments: ["tool-use-block", "server-tool-use-block"])
    func aToolBlockPausesClaudeAnswers(mode: String) async throws {
        let learn = InMemoryClaudeLearnStore()
        let rig = try ClaudeProcessTestbed.rig([mode, "answer"], learnStore: learn)
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(ClaudeTestbed.text(events).isEmpty)
        #expect(events.last?.errorKind == .toolInAnswer, "\(events)")
        #expect(learn.pause()?.cliVersion == "2.1.278")
        let first = try #require(rig.host.processes.first).processIdentifier
        #expect(await RealProcess.isGone(first))

        let again = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(again.count == 1 && again.first?.errorKind == .toolInAnswer, "\(again)")
        #expect(Self.texts(rig, 1) == [ClaudeRecipe.clear], "the user's text reached a paused Claude Code")
    }

    /// CR-16: an unknown block refuses that turn only.
    @Test(.timeLimit(.minutes(3)))
    func anUnknownBlockRefusesOneTurn() async throws {
        let learn = InMemoryClaudeLearnStore()
        let rig = try ClaudeProcessTestbed.rig(["unknown-block", "answer"], learnStore: learn)
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(events.last?.errorKind == .cliChanged, "\(events)")
        #expect(learn.pause() == nil)
        let again = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(ClaudeTestbed.text(again) == WireFixtures.rewriteAnswer)
        await rig.engine.shutdown()
    }

    /// CR-17: a hook's line on the pre-flight, no managed settings: refused
    /// before the user's text.
    @Test(.timeLimit(.minutes(3)))
    func aHookLineIsRefused() async throws {
        let rig = try ClaudeProcessTestbed.rig(["hook-line"])
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(events.count == 1 && events.first?.errorKind == .invariantFailed, "\(events)")
        #expect(Self.texts(rig, 0) == [ClaudeRecipe.clear])
    }

    /// CR-6: `/clear` answered by the model — the changed words, the
    /// process ended, nothing of the model's answer shown.
    @Test(.timeLimit(.minutes(3)))
    func aClearTheModelAnswersStops() async throws {
        let learn = InMemoryClaudeLearnStore()
        let rig = try ClaudeProcessTestbed.rig(["clear-model-turn"], learnStore: learn)
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(events.count == 1 && events.first?.errorKind == .cliChanged, "\(events)")
        #expect(learn.learned(forCLIVersion: "2.1.278").marks.contains(.clearNotLocal))
        let pid = try #require(rig.host.processes.first).processIdentifier
        #expect(rig.cli.userTexts(by: pid) == [ClaudeRecipe.clear])
        #expect(await RealProcess.isGone(pid))
    }

    /// CR-12b: a comfort flag refused at start-up, on real stderr: one spawn
    /// without it, and the version keeps it off.
    @Test(.timeLimit(.minutes(3)))
    func aRefusedComfortFlagIsDropped() async throws {
        let learn = InMemoryClaudeLearnStore()
        let rig = try ClaudeProcessTestbed.rig(["reject-flag"], extraArguments: ["--reject-flag", "--effort"],
                                               learnStore: learn)
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer, "\(events)")
        let specs = rig.host.specs.filter { $0.arguments.contains("--safe-mode") }
        #expect(specs.count == 2)
        #expect(specs.last?.arguments.contains("--effort") == false)
        #expect(learn.comforts(forCLIVersion: "2.1.278") == .noEffort)
        await rig.engine.shutdown()
    }

    /// CR-12a: a safety flag refused at start-up: the changed words, worded
    /// by `claude --version` (the fake's recorded 2.1.278, a verified one),
    /// one spawn of the recipe.
    @Test(.timeLimit(.minutes(3)))
    func aRefusedSafetyFlagStops() async throws {
        let rig = try ClaudeProcessTestbed.rig(["reject-flag"], extraArguments: ["--reject-flag", "--safe-mode"])
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(events.count == 1 && events.first?.errorKind == .cliChanged, "\(events)")
        #expect(rig.host.specs.filter { $0.arguments.contains("--safe-mode") }.count == 1)
        #expect(rig.host.specs.contains { $0.arguments == ["--version"] })
    }

    /// A start-up death that names nothing of Glint's — the fake's
    /// `die-at-start` — is the plain stop it always was: one spawn.
    @Test(.timeLimit(.minutes(3)))
    func aDeathNamingNothingIsAPlainStop() async throws {
        let rig = try ClaudeProcessTestbed.rig(["die-at-start"])
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(events.count == 1 && events.first?.errorKind == .processDied, "\(events)")
        #expect(rig.host.specs.filter { $0.arguments.contains("--safe-mode") }.count == 1)
        #expect(!rig.host.specs.contains { $0.arguments == ["--version"] })
    }
}
