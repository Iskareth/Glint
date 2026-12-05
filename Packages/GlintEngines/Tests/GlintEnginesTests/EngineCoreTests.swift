//  EngineCoreTests.swift — the shared core's rules M3's suite could not see.
//
//  When the chain, the turn ledger and the process lifecycle moved into
//  `ChainedProcessEngine`, a mutation sample checked that the existing tests
//  still reach them. Two rules survived every test: the respawn backoff's
//  death count and the idle teardown after a turn. Every engine in the suite
//  is built with `respawnBackoff: [.zero]` and the 30-minute idle default,
//  so neither rule could show. These pin both, through `ClaudeCodeEngine`,
//  before a second engine is built on them — and three more the review of
//  2026-10-05 found every test leaving green when broken. What the core
//  promises with no provider in it is `ChainedProcessEngineTests`'.

import Foundation
import GlintCore
@testable import GlintEngines
import Testing

/// `ClaudeTestbed.engine`, with the two timings it fixes left to the test.
private func engine(_ host: FakeClaudeHost, idleTeardown: Duration = .seconds(30 * 60),
                    respawnBackoff: [Duration] = [.zero]) -> ClaudeCodeEngine
{
    ClaudeCodeEngine(
        host: host,
        locator: CLILocator(fileProbe: CLILocator.FileProbe { $0.hasSuffix("/.local/bin/claude") }),
        shell: LoginShell(host: FakeShellHost()),
        configuration: ClaudeCodeEngine.Configuration(
            paths: ClaudeTestbed.paths(),
            commandTimeout: .seconds(2),
            settingTimeout: .milliseconds(300),
            receiptTimeout: .milliseconds(300),
            quitGrace: .milliseconds(200),
            statusTimeout: .seconds(2),
            idleTeardown: idleTeardown,
            respawnBackoff: respawnBackoff
        )
    )
}

/// ENGINES §3.3: "re-spawn on exit with exponential backoff". A process that
/// died on its own counts, so the next spawn waits the next step. Only a
/// lower bound is asserted: a sleep never ends early, so this cannot flake.
@Test(.timeLimit(.minutes(1))) func aRespawnAfterADeathWaitsItsBackoff() async {
    var behaviour = ClaudeBehaviour.standard
    behaviour.emitFirst = 8
    behaviour.dieMidTurn = true
    let host = FakeClaudeHost(behaviour)
    let engine = engine(host, respawnBackoff: [.zero, .milliseconds(400)])
    let died = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(died.last?.errorKind == .processDied)

    host.behaviour = .standard
    let clock = ContinuousClock()
    let asked = clock.now
    let next = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))

    #expect(ClaudeTestbed.text(next) == WireFixtures.rewriteAnswer)
    #expect(host.launches.count == 2)
    #expect(asked.duration(to: clock.now) >= .milliseconds(400), "the death was not counted towards the backoff")
}

/// A process Glint ended itself did not die: the next spawn does not wait.
/// The bound is a third of the backoff it would otherwise wait, far from any
/// scheduler's noise.
@Test(.timeLimit(.minutes(1))) func aRespawnAfterAShutdownDoesNotWait() async {
    let host = FakeClaudeHost()
    let engine = engine(host, respawnBackoff: [.zero, .seconds(30)])
    await engine.warm()
    await engine.shutdown()

    let clock = ContinuousClock()
    let asked = clock.now
    let next = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(ClaudeTestbed.text(next) == WireFixtures.rewriteAnswer)
    #expect(host.launches.count == 2)
    #expect(asked.duration(to: clock.now) < .seconds(10), "a shutdown was counted as a death")
}

/// ENGINES §3.8: a warm process is torn down after the idle timeout, and the
/// clock starts again when a turn ends — a turn cancels the one `warm()`
/// started, so without the restart a process used once would live forever.
@Test(.timeLimit(.minutes(1))) func theIdleTeardownRestartsWhenATurnEnds() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.emitFirst = 6   // streaming, until the test ends it
    let host = FakeClaudeHost(behaviour)
    let engine = engine(host, idleTeardown: .milliseconds(200))
    await engine.warm()
    // The warm process's own system prompt, so the turn is written straight
    // into it: `/clear`, `/config`, then the message.
    let stream = await engine.start(ClaudeTestbed.request(system: PromptBuilder.systemPrompt()))
    let consumer = Task { await ClaudeTestbed.collect(stream) }
    #expect(await ClaudeTestbed.until { host.last?.userTexts.count == 3 })
    let process = try #require(host.last)

    process.emit(Array(WireFixtures.rewriteTurn.dropFirst(6)))   // the turn ends
    #expect(ClaudeTestbed.text(await consumer.value) == WireFixtures.rewriteAnswer)

    #expect(await ClaudeTestbed.until(.seconds(5)) { !process.isRunning }, "the idle process was never torn down")
    #expect(host.launches.count == 1)
}

// MARK: - Rules the review found unpinned (2026-10-05)

/// What `/clear` is answered with, given by the test when it chooses.
private let clearAnswer = [WireFixtures.clearResponse[0], WireFixtures.rewriteTurn[0], WireFixtures.clearResponse[1]]

/// G7: a second `endSession()` joins a reset only while nothing has been asked
/// for since it. Here a turn was: the first popover's reset is still waiting
/// for its `/clear`, the next popover's turn waits behind it, and that popover
/// is dismissed before its turn was written. The turn ends there and then,
/// and a reset of its own follows — joined to the first instead, the second
/// dismissal would return having ended nothing, and the turn would be written
/// after it into a conversation nobody is looking at.
@Test(.timeLimit(.minutes(1))) func aResetAskedForAfterANewTurnIsANewReset() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.clearsAnswered = 1   // each reset's `/clear` waits for the test
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    _ = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    let process = try #require(host.last)
    let clears = { process.userTexts.filter { $0 == ClaudeRecipe.clear }.count }

    let first = Task { await engine.endSession() }
    #expect(await ClaudeTestbed.until { clears() == 2 })   // the pre-flight's, then the reset's
    let request = ClaudeTestbed.request(user: "Second turn.\n\n<selection>x</selection>")
    let next = await engine.start(request)
    let consumer = Task { await ClaudeTestbed.collect(next) }
    #expect(await ClaudeTestbed.until { await engine.chainDepth == 2 })
    let second = Task { await engine.endSession() }
    #expect(await ClaudeTestbed.until(.seconds(2)) { await engine.hasTurnInFlight == false },
            "the second reset joined the first and left the new turn live")

    process.emit(clearAnswer)
    await first.value
    #expect(await ClaudeTestbed.until(.seconds(2)) { clears() == 3 }, "no reset followed the new turn")
    process.emit(clearAnswer)
    await second.value

    #expect(await consumer.value.map(\.isDone) == [true])
    #expect(!process.userTexts.contains(request.user))
    #expect(await engine.joinedResets == 0)
}

/// A process's last line may come with no newline after it. The reader hands
/// it over when stdout closes — here the turn's `result`, without which a turn
/// that finished would be reported as a process that died.
@Test(.timeLimit(.minutes(1))) func aLastLineWithNoNewlineIsReadWhenTheProcessExits() async throws {
    var behaviour = ClaudeBehaviour.standard
    behaviour.emitFirst = WireFixtures.rewriteTurn.count - 1   // all but the `result`
    let host = FakeClaudeHost(behaviour)
    let engine = ClaudeTestbed.engine(host)
    let stream = await engine.start(ClaudeTestbed.request())
    let consumer = Task { await ClaudeTestbed.collect(stream) }
    #expect(await ClaudeTestbed.until { host.last?.userTexts.count == 3 })   // `/clear`, `/config`, the turn
    let process = try #require(host.last)

    process.emitUnterminated(try #require(WireFixtures.rewriteTurn.last))
    process.exit(0)
    let events = await consumer.value

    #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
    #expect(events.last?.isDone == true, "\(events)")
}

/// ARCHITECTURE §3.5: once G1 has failed, every turn is refused until a
/// respawned process *passes* the checks — not merely until one is spawned.
/// Here the respawn's pre-flight is answered locally but brings no `init`, so
/// nothing has passed: the turn is refused, and nothing of the user's is
/// written to the new process. Since the fix round's READ-2b that pre-flight
/// is a stop of its own, in the changed words (`.noInit`).
@Test(.timeLimit(.minutes(1))) func aRefusalOutlivesARespawnWhosePreFlightBringsNoInit() async {
    var failing = ClaudeBehaviour.standard
    // A server's tool: never learned, so one spawn and no respawn (CR-1).
    failing.initLine = ClaudeBehaviour.initWithAServerTool
    let host = FakeClaudeHost(failing)
    let engine = ClaudeTestbed.engine(host)
    let refused = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
    #expect(refused.last?.errorKind == .invariantFailed)

    var silent = ClaudeBehaviour.standard
    silent.clearAnswer = WireFixtures.clearResponse      // no `init`
    silent.configAnswer = WireFixtures.slashModelProbe   // no `init`
    host.behaviour = silent
    let request = ClaudeTestbed.request(user: "Second turn.\n\n<selection>x</selection>")
    let events = await ClaudeTestbed.collect(await engine.start(request))

    #expect(host.launches.count == 2)
    #expect(events.count == 1 && events.first?.errorKind == .cliChanged, "\(events)")
    #expect(host.last?.userTexts.contains(request.user) == false, "the user's text was sent while G1 had not passed")
}
