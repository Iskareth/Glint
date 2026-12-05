//  SystemClockTests.swift — the real clock keeps `Clock`'s contract (M6b, C2).
//
//  Every seam here defaults to `SystemClock()`, and its sleep now goes
//  through GlintCore's `TaskSleep`. The pipeline's waits end on the throw:
//  a new gesture cancels the dwell, a read receipt the restore deadline. So
//  what `Clock.sleep` promises — "throws on cancellation, like
//  `Task.sleep`" — is pinned on the real clock, as is that it sleeps as long
//  as asked and that its `now` moves forward.

import Foundation
import Testing
@testable import GlintAccess

@Test func theSystemClockSleepsAsLongAsAsked() async throws {
    let clock = SystemClock()
    let start = clock.now()
    try await clock.sleep(for: .milliseconds(60))
    #expect(clock.now() - start >= .milliseconds(55))
}

@Test func theSystemClocksSleepThrowsCancellationWhenCancelled() async {
    let sleeper = Task { () -> String in
        do {
            try await SystemClock().sleep(for: .seconds(60))
            return "slept"
        } catch is CancellationError {
            return "cancelled"
        } catch {
            return "threw \(error)"
        }
    }
    try? await Task.sleep(nanoseconds: 20_000_000)
    let cancelledAt = ContinuousClock.now
    sleeper.cancel()
    #expect(await sleeper.value == "cancelled")
    #expect(ContinuousClock.now - cancelledAt < .seconds(5), "a cancelled sleep slept on")
}

@Test func theSystemClocksSleepThrowsForATaskAlreadyCancelled() async {
    // For no time too, as `Task.sleep(for: .zero)` does: a settle delay of
    // zero in a gesture already superseded still ends the gesture.
    for duration in [Duration.zero, .milliseconds(5)] {
        let sleeper = Task { () -> Bool in
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                try await SystemClock().sleep(for: duration)
                return false
            } catch {
                return error is CancellationError
            }
        }
        #expect(await sleeper.value, "a cancelled task slept \(duration)")
    }
}
