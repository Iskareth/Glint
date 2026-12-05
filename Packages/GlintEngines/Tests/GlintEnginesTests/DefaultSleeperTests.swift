//  DefaultSleeperTests.swift — the engines' default sleepers, cancelled as
//  they are in use (M6b, C2).
//
//  Measured on 2026-10-18 (Swift 6.2.4, macOS 15.7, debug `swift test`):
//  with `FakeEngine`'s default sleeper still the closure literal
//  `{ try await Task.sleep(for: $0) }`, the first test below aborted the
//  whole test process on its first interrupt — `freed pointer was not the
//  last allocation`, signal 6 — the abort `JSONRPCConnection.sleep(for:)`'s
//  comment records. `FakeEngine` is an actor with static stored properties,
//  its sleeper is cancelled by every interrupt, and it is what
//  `Tools/run.sh --simulated` runs: Esc on a simulated answer mid-stream.
//  The real sleeper is now built in `init`'s body and calls `TaskSleep`
//  (`TaskSleep.swift`; on the continuous clock since 2026-10-19, re-run
//  five times then), and the test runs twenty interrupts green — each waits out the capture's first real delay,
//  about 0.7 s, hence the generous limit on a loaded machine. A failure here
//  is a crash, not a red tick: the run stops at this test with a signal.
//
//  The locator's timer is cancelled whenever the lookup answers first; it
//  did not abort before the move and is held here so it stays that way.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

@Test(.timeLimit(.minutes(3))) func aFakeTurnInterruptedOnTheDefaultSleeperEndsCleanly() async throws {
    for round in 0 ..< 20 {
        // The default sleeper: no `sleeper:` argument.
        let engine = FakeEngine(script: .always(.stream(.longAnswer)))
        let stream = await engine.start(Fixture.request())
        var iterator = stream.makeAsyncIterator()
        // The first event arrives after the capture's first real delay; the
        // next sleep is the one the interrupt cancels.
        let first = try await iterator.next()
        #expect(first != nil, "round \(round): the turn produced nothing")
        await engine.interrupt()
        while try await iterator.next() != nil {}
        #expect(await engine.interruptCount == 1, "round \(round)")
    }
}

@Test(.timeLimit(.minutes(1))) func theLocatorsDefaultTimerIsCancelledByItsAnswer() async {
    for _ in 0 ..< 20 {
        // On no known path, so the login shell is asked — under the timer —
        // and answers at once.
        let shellPath = "/opt/elsewhere/bin/claude"
        let locator = CLILocator(
            fileProbe: CLILocator.FileProbe { $0 == shellPath },
            loginShell: { _ in URL(fileURLWithPath: shellPath) },
            loginShellTimeout: .seconds(30)
        )
        let clock = ContinuousClock()
        let start = clock.now
        let found = await locator.locate(.claude)
        #expect((try? found.get())?.url.path == shellPath)
        #expect((try? found.get())?.source == .loginShell)
        #expect(clock.now - start < .seconds(5), "the answer waited out the timer")
    }
}
