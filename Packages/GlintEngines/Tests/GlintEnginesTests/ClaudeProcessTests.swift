//  ClaudeProcessTests.swift — ClaudeCodeEngine through a real child process.
//
//  `ClaudeCodeEngineTests` proves the engine's logic against a process that
//  lives in memory: nothing there has a pipe, a pid or a signal. These run the
//  same engine on the real `FoundationProcessHost` against
//  `Tools/fake-claude.sh --protocol` — a child process that answers like the
//  CLI from committed, scrubbed data — so what lies between the two runs for
//  real: kernel-sized reads reassembled into lines, a write racing an exit,
//  the quit sequence's signals, a line longer than a pipe buffer.
//
//  What they do not prove is anything about the real CLI: the fake's answers
//  are the M0 shapes frozen in `WireFixtures` (ENGINES §4a, and the note on
//  the fake there). Zero quota: the real `claude` is never located
//  (`ClaudeProcessTestbed`).
//
//  Serialized because each test starts Python, measured at 0.15–0.22 s on
//  the dev Mac on 2026-10-04; a dozen at once stretch that towards the
//  command timeouts these tests set.

import Darwin
import Foundation
import GlintCore
import Testing
@testable import GlintEngines

@Suite("ClaudeCodeEngine against a real child process", .serialized)
struct ClaudeProcessTests {
    /// Warm, a streamed turn, a follow-up on the same process, then a quit that
    /// waits for the child: stdin closes, the CLI exits 0 (ENGINES §4a L4), and
    /// by the time `shutdown()` returns the process is gone — reaped, not only
    /// dead.
    @Test(.timeLimit(.minutes(3)))
    func aWarmProcessStreamsATurnAndQuitsCleanly() async throws {
        let rig = try ClaudeProcessTestbed.rig(["answer"])
        await rig.engine.warm()
        let process = try #require(rig.host.processes.first, "warm() spawned nothing")
        let pid = process.processIdentifier
        // G4: warming sends the two fixed commands and nothing else — the
        // pre-flight `/clear`, then the thinking setting.
        #expect(rig.cli.received(by: pid) == [.user(ClaudeRecipe.clear), .user(ClaudeRecipe.thinkingOff)])

        // The system prompt warm() spawned with, so the turn runs in the warm
        // conversation; a different one would be a `/clear` first (ENGINES §3.6).
        let request = ClaudeTestbed.request(system: PromptBuilder.systemPrompt())
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(request)),
                                  "the turn did not end")
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(events.last?.isDone == true)

        let followUp = PromptBuilder.followUp(prompt: "shorter")
        let more = try #require(await ClaudeProcessTestbed.collect(await rig.engine.followUp(followUp)),
                                "the follow-up did not end")
        #expect(ClaudeTestbed.text(more) == WireFixtures.rewriteAnswer)
        #expect(more.last?.isDone == true)
        #expect(rig.host.processes.count == 1, "the turns must run on the warm process")
        #expect(rig.cli.userTexts(by: pid)
            == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, request.user, followUp.user])

        await rig.engine.shutdown()
        #expect(!RealProcess.exists(pid), "shutdown() returned with the child still there")
        #expect(await RealProcess.within(.seconds(5)) { await process.exitStatus() } == 0)
    }

    /// G1 against a real process: an `init` reporting a tool is caught on the
    /// start-up check, before anything of the user's is written; the stream's
    /// only event is the refusal; the process is ended; and the next turn is
    /// refused the same way (ARCHITECTURE §3.5 steps 4–5).
    @Test(.timeLimit(.minutes(3)))
    func anInitReportingAToolIsRefusedBeforeTheUsersTextIsSent() async throws {
        let rig = try ClaudeProcessTestbed.rig(["tool-in-init"])
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(events.count == 1)
        #expect(events.first?.errorKind == .invariantFailed)

        let again = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(again.count == 1)
        #expect(again.first?.errorKind == .invariantFailed)

        #expect(!rig.host.processes.isEmpty)
        for process in rig.host.processes {
            let pid = process.processIdentifier
            #expect(rig.cli.userTexts(by: pid) == [ClaudeRecipe.clear],
                    "something besides the pre-flight was written to a process whose init failed")
            #expect(await RealProcess.isGone(pid), "a process whose init failed was left running")
        }
    }

    /// The measured interrupt against a real process: a control request, its
    /// receipt, an error `result` with no text — the turn ends `.done`, the
    /// process is kept (ENGINES §4a L6), and the conversation can still be
    /// reset on it.
    @Test(.timeLimit(.minutes(3)))
    func anInterruptIsAControlRequestAndKeepsTheProcess() async throws {
        let rig = try ClaudeProcessTestbed.rig(["hold"])
        let stream = await rig.engine.start(ClaudeTestbed.request())
        let engine = rig.engine
        let collected = await RealProcess.within(RealProcess.turnBound) { () -> [EngineEvent] in
            var events: [EngineEvent] = []
            do {
                for try await event in stream {
                    events.append(event)
                    if case .textDelta = event { await engine.interrupt() }
                }
            } catch {
                events.append(.error(EngineError(kind: .processDied, message: "threw \(error)")))
            }
            return events
        }
        let events = try #require(collected, "the interrupted turn did not end")
        // The held turn's one delta (`WireFixtures.interruptTurn[4]`).
        #expect(ClaudeTestbed.text(events) == "The plan has three parts")
        #expect(events.last?.isDone == true)

        let process = try #require(rig.host.processes.first)
        let pid = process.processIdentifier
        #expect(process.isRunning, "an interrupt with a receipt must not cost the warm process")
        #expect(rig.cli.received(by: pid).last == .control(subtype: "interrupt"))

        await rig.engine.endSession()
        #expect(rig.cli.userTexts(by: pid).suffix(2) == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff])
        #expect(process.isRunning, "a confirmed /clear must not cost the process")
        #expect(rig.host.processes.count == 1)
        await rig.engine.shutdown()
    }

    /// G7 after a finished turn: `/clear`, then the thinking setting again, on
    /// the same process.
    @Test(.timeLimit(.minutes(3)))
    func endingASessionClearsAfterTheTurn() async throws {
        let rig = try ClaudeProcessTestbed.rig(["answer"])
        let request = ClaudeTestbed.request()
        _ = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(request)))
        await rig.engine.endSession()

        let process = try #require(rig.host.processes.first)
        #expect(rig.cli.userTexts(by: process.processIdentifier)
            == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, request.user, ClaudeRecipe.clear,
                ClaudeRecipe.thinkingOff])
        #expect(process.isRunning)
        #expect(rig.host.processes.count == 1)
        await rig.engine.shutdown()
    }

    /// G7 into a live turn, with a real process's timing: the turn is
    /// interrupted and ended first, and only then is `/clear` written.
    @Test(.timeLimit(.minutes(3)))
    func endingASessionMidTurnInterruptsBeforeClearing() async throws {
        let rig = try ClaudeProcessTestbed.rig(["hold"])
        let request = ClaudeTestbed.request()
        let stream = await rig.engine.start(request)
        let consumer = Task { await ClaudeTestbed.collect(stream) }
        let process = try #require(await rig.host.first())
        let pid = process.processIdentifier
        // The user's own message has reached the fake — after the pre-flight's
        // two lines, `/clear` and the thinking setting. Counting lines once
        // stopped one short, at the pre-flight, and left the turn unwritten.
        #expect(await rig.cli.waitForUserText(request.user, by: pid))

        await rig.engine.endSession()
        let events = try #require(await RealProcess.within(.seconds(10)) { await consumer.value },
                                  "the turn did not end")
        #expect(events.last?.isDone == true)

        let written = rig.cli.received(by: pid)
        guard let interrupt = written.firstIndex(of: .control(subtype: "interrupt")),
              // The last `/clear`: the first is the spawn's pre-flight.
              let clear = written.lastIndex(of: .user(ClaudeRecipe.clear))
        else {
            Issue.record("expected an interrupt and a /clear, got \(written)")
            return
        }
        #expect(interrupt < clear)
        #expect(process.isRunning)
        await rig.engine.shutdown()
    }

    /// The process dies mid-turn (exit 1 after four deltas): the stream ends
    /// `.processDied` after the text that did arrive, the dead process is
    /// reaped, and the next turn starts a fresh one.
    @Test(.timeLimit(.minutes(3)))
    func aProcessThatDiesMidTurnIsReportedAndReplaced() async throws {
        let rig = try ClaudeProcessTestbed.rig(["die-mid-turn", "answer"])
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(events.last?.errorKind == .processDied)
        let partial = ClaudeTestbed.text(events)
        #expect(!partial.isEmpty && partial != WireFixtures.rewriteAnswer
            && WireFixtures.rewriteAnswer.hasPrefix(partial))

        let dead = try #require(rig.host.processes.first)
        #expect(await RealProcess.within(.seconds(5)) { await dead.exitStatus() } == 1)
        #expect(await RealProcess.isGone(dead.processIdentifier))

        let next = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(ClaudeTestbed.text(next) == WireFixtures.rewriteAnswer)
        #expect(next.last?.isDone == true)
        #expect(rig.host.processes.count == 2)
        await rig.engine.shutdown()
    }

    /// A start-up check that is never answered is an error, not a hang, and the
    /// silent process is ended rather than left to answer late into the user's
    /// turn.
    /// Five seconds, not one: under a loaded parallel run (2026-10-26) the
    /// fake CLI had not yet recorded the `/clear` it was sent when a 1 s
    /// timeout ended it, so `received` came back empty.
    @Test(.timeLimit(.minutes(3)))
    func anUnansweredStartUpCheckEndsTheProcess() async throws {
        let rig = try ClaudeProcessTestbed.rig(["silent"], commandTimeout: .seconds(5))
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(events.last?.errorKind == .processDied)
        #expect(ClaudeTestbed.text(events).isEmpty)

        let process = try #require(rig.host.processes.first)
        #expect(rig.cli.received(by: process.processIdentifier) == [.user(ClaudeRecipe.clear)])
        #expect(await RealProcess.isGone(process.processIdentifier))
    }

    /// The whole quit ladder against a process that outlives every step but
    /// the last: the interrupt control request, SIGINT, stdin closing and
    /// SIGTERM (ENGINES §3.7–§3.8), each seen to arrive, in that order. The
    /// stream still ends (G5) and SIGKILL ends the process. Seen, because a
    /// process that ignores a signal cannot otherwise show it was sent:
    /// before the fake noted them, dropping SIGINT or SIGTERM from the engine
    /// left every test green.
    @Test(.timeLimit(.minutes(3)))
    func shutdownKillsAProcessThatIgnoresEverythingElse() async throws {
        let rig = try ClaudeProcessTestbed.rig(["wedged"], receiptTimeout: .milliseconds(300),
                                               quitGrace: .milliseconds(300))
        let request = ClaudeTestbed.request()
        let stream = await rig.engine.start(request)
        let consumer = Task { await ClaudeTestbed.collect(stream) }
        let process = try #require(await rig.host.first())
        let pid = process.processIdentifier
        // The user's own message, not a count of lines: the pre-flight is two
        // (`/clear`, then the thinking setting), and waiting for two called
        // `shutdown()` with the turn unwritten — no interrupt to see, about one
        // run in four.
        #expect(await rig.cli.waitForUserText(request.user, by: pid), "the turn never reached the fake")

        // About 2 s by the configuration: two receipt waits, the grace, one
        // second after SIGTERM. Not bounded, `shutdown()` waits for the fake's
        // own 60 s alarm — which is how the unbounded wait was found.
        let engine = rig.engine
        let quit: Void? = await RealProcess.within(RealProcess.firstAnswerBound) { await engine.shutdown() }
        #expect(quit != nil, "shutdown() did not return: the quit sequence never escalated")
        let events = try #require(await RealProcess.within(RealProcess.firstAnswerBound) { await consumer.value },
                                  "the stream of a wedged process never ended")
        #expect(events.last?.isDone == true)

        let gone = await RealProcess.isGone(pid)
        #expect(gone, "the wedged process survived shutdown()")
        if gone {
            #expect(await process.exitStatus() == SIGKILL)
        }
        // Read once the process is gone, so every note it made is in.
        let ladder = Array(rig.cli.log(by: pid).drop { $0 != .line(.control(subtype: "interrupt")) })
        #expect(ladder == [.line(.control(subtype: "interrupt")), .event("SIGINT"),
                           .event("stdin closed"), .event("SIGTERM")])
    }

    /// One turn of about 143 KB of text whose `assistant` and `result` lines
    /// are each longer than a 64 KB pipe buffer, after 128 KB on stderr: no
    /// pipe fills, no line is cut, nothing is lost.
    @Test(.timeLimit(.minutes(3)))
    func aTurnLargerThanAPipeBufferArrivesWhole() async throws {
        // `LARGE_REPEAT` in Tools/fake-claude.sh.
        let expected = String(repeating: WireFixtures.rewriteAnswer, count: 1000)
        #expect(expected.utf8.count > 2 * 65536, "the turn must be larger than a pipe buffer to test anything")

        let rig = try ClaudeProcessTestbed.rig(["large"])
        let events = try #require(
            await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request()), within: .seconds(60)),
            "the large turn did not end"
        )
        let text = ClaudeTestbed.text(events)
        let matches = text == expected
        #expect(matches, "\(text.utf8.count) bytes of text arrived, \(expected.utf8.count) were sent")
        #expect(events.last?.isDone == true)
        await rig.engine.shutdown()
    }

    /// The fallback of `changeSystemPrompt`: a `/clear` that is not answered
    /// ends the process, and the respawn keeps the request's model. It took
    /// `defaultSettings` until c6cd77b — it read `session?.settings` after
    /// `shutdownSession()` had cleared `session` — and this test, run against
    /// a real process before that fix, saw it happen.
    @Test(.timeLimit(.minutes(3)))
    func anUnconfirmedClearRespawnsWithTheRequestsModel() async throws {
        // Long enough for both start-up checks to be answered on a loaded
        // machine; the unanswered /clear costs all of it once.
        let rig = try ClaudeProcessTestbed.rig(["clear-unanswered"], defaultSettings: .init(model: "sonnet"),
                                               commandTimeout: .seconds(5))
        let first = try #require(await ClaudeProcessTestbed.collect(
            await rig.engine.start(ClaudeTestbed.request(system: "System A", model: "opus"))
        ))
        #expect(first.last?.isDone == true)
        let second = try #require(await ClaudeProcessTestbed.collect(
            await rig.engine.start(ClaudeTestbed.request(system: "System B", model: "opus"))
        ))
        #expect(ClaudeTestbed.text(second) == WireFixtures.rewriteAnswer)

        let specs = rig.host.specs
        #expect(specs.count == 2, "an unconfirmed /clear must end the process and start another")
        func model(_ spec: SpawnSpec?) -> String? {
            guard let arguments = spec?.arguments, let index = arguments.firstIndex(of: "--model"),
                  index + 1 < arguments.count
            else { return nil }
            return arguments[index + 1]
        }
        #expect(model(specs.first) == "opus")
        #expect(model(specs.last) == "opus", "the respawn after an unconfirmed /clear lost the request's model")
        await rig.engine.shutdown()
    }
}

/// Claude Code 2.1.323 through a real child process (ENGINES §3.4, §4f):
/// `fake-claude.sh --protocol cli-2.1.323` answers `/clear` with 2.1.323's
/// lines and lists, as objects, every built-in the spawn's inline `--settings`
/// does not turn off — the same JSON the real CLI was probed with.
@Suite("Claude Code 2.1.323's built-in plugins, against a real child process", .serialized)
struct BuiltInPluginProcessTests {
    static let new = "cc-plugin-new@builtin"

    /// The measured three are off from the first spawn: one process, and the
    /// turn answers on it.
    @Test(.timeLimit(.minutes(3)))
    func theMeasuredBuiltInsAreOffFromTheFirstSpawn() async throws {
        let rig = try ClaudeProcessTestbed.rig(["cli-2.1.323"])
        let request = ClaudeTestbed.request()
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(request)))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(events.last?.isDone == true)
        #expect(rig.host.processes.count == 1)
        let pid = try #require(rig.host.processes.first).processIdentifier
        #expect(rig.cli.userTexts(by: pid) == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, request.user])
        await rig.engine.shutdown()
    }

    /// A built-in the recipe did not know costs one respawn: the first
    /// process got `/clear` alone and is gone, the turn went to the second.
    @Test(.timeLimit(.minutes(3)))
    func aNewBuiltInCostsOneRespawnAndNoUserText() async throws {
        let rig = try ClaudeProcessTestbed.rig(
            ["cli-2.1.323"],
            extraArguments: ["--builtin-plugins", (ClaudeBuiltInPlugins.measured + [Self.new]).joined(separator: ",")]
        )
        let request = ClaudeTestbed.request()
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(request)))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(rig.host.processes.count == 2, "one respawn, and only one")
        let first = try #require(rig.host.processes.first).processIdentifier
        let second = try #require(rig.host.processes.last).processIdentifier
        #expect(rig.cli.userTexts(by: first) == [ClaudeRecipe.clear],
                "something besides the pre-flight went to the process whose init listed a plugin")
        #expect(await RealProcess.isGone(first))
        #expect(rig.cli.userTexts(by: second) == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, request.user])
        let settings = rig.host.specs.last.flatMap { spec in
            spec.arguments.firstIndex(of: "--settings").map { spec.arguments[$0 + 1] }
        }
        #expect(settings?.contains(Self.new) == true)
        await rig.engine.shutdown()
    }

    /// Built-ins listed with no `source` (CR-4, lane A's fix round): the
    /// measured three are off from the first spawn by their `<name>@builtin`
    /// keys, and the new one, tried as its name, costs the same one respawn.
    @Test(.timeLimit(.minutes(3)))
    func aNewBuiltInWithNoSourceCostsOneRespawn() async throws {
        let rig = try ClaudeProcessTestbed.rig(
            ["cli-2.1.323"],
            extraArguments: ["--builtin-plugins", (ClaudeBuiltInPlugins.measured + [Self.new]).joined(separator: ","),
                             "--sourceless-builtins"]
        )
        let request = ClaudeTestbed.request()
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(request)))
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(rig.host.processes.count == 2, "one respawn, and only one")
        let first = try #require(rig.host.processes.first).processIdentifier
        let second = try #require(rig.host.processes.last).processIdentifier
        #expect(rig.cli.userTexts(by: first) == [ClaudeRecipe.clear])
        #expect(await RealProcess.isGone(first))
        #expect(rig.cli.userTexts(by: second) == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, request.user])
        let settings = rig.host.specs.last.flatMap { spec in
            spec.arguments.firstIndex(of: "--settings").map { spec.arguments[$0 + 1] }
        }
        #expect(settings?.contains(Self.new) == true)
        await rig.engine.shutdown()
    }

    /// A CLI the setting does not reach: the measured three it was told to
    /// turn off are still listed, so it is refused at once (§5.1 d, lane A) —
    /// one process, sent `/clear` alone and ended.
    @Test(.timeLimit(.minutes(3)))
    func aBuiltInTheSettingCannotTurnOffIsRefusedAtOnce() async throws {
        let rig = try ClaudeProcessTestbed.rig(
            ["cli-2.1.323"],
            extraArguments: ["--builtin-plugins", (ClaudeBuiltInPlugins.measured + [Self.new]).joined(separator: ","),
                             "--sticky-plugins"]
        )
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(events.count == 1)
        #expect(events.first?.errorKind == .invariantFailed)
        #expect(rig.host.processes.count == 1)
        for process in rig.host.processes {
            let pid = process.processIdentifier
            #expect(rig.cli.userTexts(by: pid) == [ClaudeRecipe.clear])
            #expect(await RealProcess.isGone(pid))
        }
    }

    /// An installed plugin is never learned: one process, refused.
    @Test(.timeLimit(.minutes(3)))
    func anInstalledPluginIsRefusedWithoutARespawn() async throws {
        let rig = try ClaudeProcessTestbed.rig(["cli-2.1.323"], extraArguments: ["--installed-plugin", "a-mod@market"])
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(ClaudeTestbed.request())))
        #expect(events.count == 1)
        #expect(events.first?.errorKind == .invariantFailed)
        #expect(rig.host.processes.count == 1)
        let pid = try #require(rig.host.processes.first).processIdentifier
        #expect(rig.cli.userTexts(by: pid) == [ClaudeRecipe.clear])
        #expect(await RealProcess.isGone(pid))
    }
}

/// The fake's data is `WireFixtures`, byte for byte: a test that passes
/// against the fake passes against the same measured shapes as the in-memory
/// tests, and a re-scrub of one cannot quietly leave the other behind.
@Test func theProtocolFixtureIsWireFixtures() throws {
    let text = try String(contentsOf: FakeClaudeCLI.fixture, encoding: .utf8)
    var sections: [String: [String]] = [:]
    var current: String?
    for line in text.split(separator: "\n") where !line.isEmpty {
        let object = try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
        if object?["fake_claude_protocol"] != nil { continue }
        if let name = object?["fake_claude_section"] as? String {
            current = name
            sections[name] = []
            continue
        }
        let name = try #require(current, "a fixture line comes before any section header")
        sections[name, default: []].append(String(line))
    }
    #expect(sections.keys.sorted() == ["clear", "clear_2_1_323", "interrupted_turn", "local_command", "model_turn"])
    #expect(sections["model_turn"] == WireFixtures.rewriteTurn)
    #expect(sections["local_command"] == WireFixtures.slashModelProbe)
    #expect(sections["clear"] == WireFixtures.clearResponse)
    #expect(sections["interrupted_turn"] == WireFixtures.interruptTurn)
    #expect(sections["clear_2_1_323"] == WireFixtures.clear2_1_323)
}
