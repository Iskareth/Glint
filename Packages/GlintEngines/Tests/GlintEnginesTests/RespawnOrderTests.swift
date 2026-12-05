//  RespawnOrderTests.swift — the order lane C's conversations run in, on the
//  real `FoundationProcessHost` against `Tools/fake-claude.sh --protocol`.
//
//  A run finished in the background ends its session only after its `.done`,
//  and the next run may ask for another model — a per-action override, a
//  pinned conversation's. The engine must then reset the old conversation
//  before it respawns for the new model, and never be `.busy` for the next
//  turn. And a session ended under a live turn — the popover dismissed
//  mid-answer — must interrupt that turn after `receiptTimeout`, then reset.
//  Both are G7 (ARCHITECTURE §3.4) through real pipes and real timing.

import Foundation
@testable import GlintCore
@testable import GlintEngines
import Testing

@Suite("the order a respawn and a reset run in", .serialized, .timeLimit(.minutes(3)))
struct RespawnOrderTests {
    /// The turn streams for about 600 ms — longer than the 200 ms receipt
    /// timeout — and is consumed to `.done`; then `endSession()`, then a turn
    /// on Opus. The first process reads the user's message, then `/clear`,
    /// then ends; a new process is spawned with `--model opus`; the first
    /// turn's text is the fixture's whole answer; the second turn is not
    /// `.busy`.
    @Test func respawnFollowsTheResetAfterAFinishedTurn() async throws {
        // 128-byte pieces 10 ms apart: the model turn's 58 gaps are about
        // 600 ms (`Tools/fake-claude.sh --chunk-bytes/--chunk-delay-ms`).
        let rig = try ClaudeProcessTestbed.rig(["answer"], defaultSettings: .init(model: "sonnet"),
                                               receiptTimeout: .milliseconds(200),
                                               extraArguments: ["--chunk-bytes", "128", "--chunk-delay-ms", "10"])
        let first = ClaudeTestbed.request(system: PromptBuilder.systemPrompt(), model: "sonnet")
        let clock = ContinuousClock()
        let started = clock.now
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(first)))
        let streaming = clock.now - started
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(events.last?.isDone == true)
        #expect(streaming > .milliseconds(400), "the turn took \(streaming): no longer than the receipt timeout")

        await rig.engine.endSession()
        let second = ClaudeTestbed.request(system: PromptBuilder.systemPrompt(), model: "opus")
        let more = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(second)))
        #expect(more.first?.errorKind != .busy)
        #expect(more.last?.isDone == true)

        let specs = rig.host.specs
        #expect(specs.count == 2, "the model change did not respawn")
        #expect(specs.last.map(Self.model) == "opus")
        let firstProcess = try #require(rig.host.processes.first)
        let pid = firstProcess.processIdentifier
        #expect(await RealProcess.isGone(pid), "the first process outlived the respawn")
        let written = rig.cli.userTexts(by: pid)
        guard let message = written.firstIndex(of: first.user),
              let clear = written.lastIndex(of: ClaudeRecipe.clear)
        else {
            Issue.record("expected the user's message and a /clear on the first process, got \(written)")
            return
        }
        #expect(message < clear, "the reset did not follow the finished turn on its process")
        await rig.engine.shutdown()
    }

    /// `endSession()` while a turn is live and never ends on its own: the
    /// interrupt is written after about `receiptTimeout`, then `/clear`, and
    /// `endSession()` returns; the stream ends `.done` (G5, G7). The dismiss
    /// path relies on it.
    @Test func endSessionDuringALiveTurnInterruptsAfterReceiptTimeout() async throws {
        let receiptTimeout = Duration.milliseconds(500)
        let rig = try ClaudeProcessTestbed.rig(["hold"], receiptTimeout: receiptTimeout)
        let request = ClaudeTestbed.request()
        let stream = await rig.engine.start(request)
        let consumer = Task { await ClaudeTestbed.collect(stream) }
        let process = try #require(await rig.host.first())
        let pid = process.processIdentifier
        #expect(await rig.cli.waitForUserText(request.user, by: pid), "the turn never reached the fake")

        let clock = ContinuousClock()
        let asked = clock.now
        let engine = rig.engine
        let ending = Task { await engine.endSession() }
        let interruptSeen = await ClaudeTestbed.until(.seconds(20)) {
            rig.cli.received(by: pid).contains(.control(subtype: "interrupt"))
        }
        let after = clock.now - asked
        #expect(interruptSeen, "no interrupt was written")
        #expect(after >= receiptTimeout - .milliseconds(50),
                "the interrupt came after \(after), before the turn's wait")

        let ended: Void? = await RealProcess.within(.seconds(30)) { await ending.value }
        #expect(ended != nil, "endSession() did not return")
        let events = await RealProcess.within(.seconds(30)) { await consumer.value }
        #expect(events?.last?.isDone == true)

        let written = rig.cli.received(by: pid)
        guard let interrupt = written.firstIndex(of: .control(subtype: "interrupt")),
              let clear = written.lastIndex(of: .user(ClaudeRecipe.clear))
        else {
            Issue.record("expected an interrupt and then a /clear, got \(written)")
            return
        }
        #expect(interrupt < clear, "/clear went in before the interrupt")
        await rig.engine.shutdown()
    }

    private static func model(_ spec: SpawnSpec) -> String? {
        guard let index = spec.arguments.firstIndex(of: "--model"), index + 1 < spec.arguments.count else { return nil }
        return spec.arguments[index + 1]
    }
}
