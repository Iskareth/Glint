//  TaskSleepTests.swift — the sleep behind every injectable timer's real
//  value (M6b, C2).
//
//  Why `TaskSleep` exists is in its header: an async closure literal given as
//  a default argument aborted debug processes when its sleep was cancelled,
//  and the timers now build their real value from this enum in `init`'s
//  body. What these tests pin is the contract the callers depend on: the
//  throwing entry throws `CancellationError` as `Task.sleep(for:)` does
//  (CLILocator's timeout race, FakeEngine's sleeper, EngineStatusPoller's
//  loop and `Clock.sleep` all end on that throw), the non-throwing one
//  returns early instead, and both sleep as long as asked — and no longer
//  than `TaskSleep.longest`, so a duration too long to represent sleeps on
//  instead of trapping (the M6b review, finding 6). The non-throwing entry's
//  zero guard and both clamps are held through a clock that records what it
//  is asked to sleep (finding 7). Which clock the entries sleep on is read
//  from the source (`TaskSleepGrepTests`).

import Foundation
@testable import GlintCore
import Testing

// MARK: - The seam: a clock that records what it is asked to sleep

/// Every sleep a `RecordingClock` was asked for, in order.
private final class SleepLog: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Duration] = []

    func append(_ duration: Duration) { lock.withLock { recorded.append(duration) } }
    var sleeps: [Duration] { lock.withLock { recorded } }
}

/// A clock whose time stands still and whose sleeps return at once,
/// throwing only for a cancelled task, as `Task.sleep` does. It records how
/// long each sleep was asked to be: `Task.sleep(for:clock:)` asks it to
/// sleep until `now` plus that.
private struct RecordingClock: Clock {
    typealias Duration = Swift.Duration
    typealias Instant = ContinuousClock.Instant

    let log = SleepLog()
    let now = ContinuousClock.now
    var minimumResolution: Duration { .nanoseconds(1) }
    var sleeps: [Duration] { log.sleeps }

    func sleep(until deadline: Instant, tolerance _: Duration?) async throws {
        log.append(deadline - now)
        try Task.checkCancellation()
    }
}

/// The zero guard, deterministically (the M6b review, finding 7): the
/// non-throwing sleep never asks the clock to sleep for no time, or for a
/// negative one. Timed on the real clock, the guard's test passed without
/// the guard; asked of a clock, the guard's absence is a recorded sleep.
@Test func theNonThrowingSleepNeverAsksTheClockToSleepForNoTime() async {
    let clock = RecordingClock()
    for none in [Duration.zero, .seconds(-3), .milliseconds(-1), .seconds(Int64.min)] {
        await TaskSleep.sleep(for: none, on: clock)
    }
    #expect(clock.sleeps.isEmpty, "the clock was asked to sleep for no time: \(clock.sleeps)")
    // The premise: a sleep that is asked for reaches the clock.
    await TaskSleep.sleep(for: .milliseconds(5), on: clock)
    #expect(clock.sleeps == [.milliseconds(5)])
}

/// The clamp, deterministically (finding 6): neither entry asks its clock
/// for more than `longest`, and a duration within it is asked for as it is.
/// `aSleepTooLongToRepresentSleepsUntilCancelledInsteadOfTrapping` below
/// shows the real clock with that clamp sleeps on rather than trapping.
@Test func bothEntriesAskTheirClockForNoMoreThanTheLongest() async throws {
    let clock = RecordingClock()
    await TaskSleep.sleep(for: .seconds(Int64.max), on: clock)
    try await TaskSleep.sleepThrowing(for: .seconds(Int64.max), on: clock)
    await TaskSleep.sleep(for: TaskSleep.longest, on: clock)
    try await TaskSleep.sleepThrowing(for: .seconds(2), on: clock)
    #expect(clock.sleeps == [TaskSleep.longest, TaskSleep.longest, TaskSleep.longest, .seconds(2)])
    #expect(TaskSleep.longest == .nanoseconds(Int64.max / 2), "the measured bound (TaskSleep.swift's header)")
}

@Test func bothEntriesSleepAsLongAsAsked() async throws {
    let clock = ContinuousClock()
    var start = clock.now
    await TaskSleep.sleep(for: .milliseconds(80))
    #expect(clock.now - start >= .milliseconds(75), "the non-throwing sleep came back early")

    start = clock.now
    try await TaskSleep.sleepThrowing(for: .milliseconds(80))
    #expect(clock.now - start >= .milliseconds(75), "the throwing sleep came back early")
}

@Test func theThrowingSleepThrowsCancellationWhenCancelledMidSleep() async {
    let sleeper = Task { () -> String in
        do {
            try await TaskSleep.sleepThrowing(for: .seconds(60))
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

@Test func theThrowingSleepThrowsWhenAlreadyCancelledEvenForNoTime() async {
    // `Task.sleep(for:)` throws for a task cancelled before it starts, for
    // any duration — `Clock.sleep`'s contract — and so does this.
    for duration in [Duration.seconds(60), .zero, .seconds(-3)] {
        let sleeper = Task { () -> String in
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                try await TaskSleep.sleepThrowing(for: duration)
                return "slept"
            } catch is CancellationError {
                return "cancelled"
            } catch {
                return "threw \(error)"
            }
        }
        #expect(await sleeper.value == "cancelled", "a cancelled task slept \(duration)")
    }
}

@Test func theNonThrowingSleepEndsEarlyOnCancelAndSaysNothing() async {
    let clock = ContinuousClock()
    let sleeper = Task { () -> Bool in
        await TaskSleep.sleep(for: .seconds(60))
        return Task.isCancelled
    }
    try? await Task.sleep(nanoseconds: 20_000_000)
    let cancelledAt = clock.now
    sleeper.cancel()
    #expect(await sleeper.value, "the sleep returned before it was cancelled")
    #expect(clock.now - cancelledAt < .seconds(5), "a cancelled sleep slept on")
}

@Test func theNonThrowingSleepDoesNotSleepForNoTime() async {
    // JSONRPCConnection's call timer, as it always was, on the real clock.
    // This cannot hold the guard by itself: an unguarded zero `Task.sleep`
    // also comes back within the 50 ms, filtered, and at a load average of
    // 190 (the M6b review, finding 7), and it fails only when the tests
    // beside it in the same process hold every thread.
    // `theNonThrowingSleepNeverAsksTheClockToSleepForNoTime` holds it.
    let clock = ContinuousClock()
    for none in [Duration.zero, .seconds(-3), .milliseconds(-1)] {
        let began = clock.now
        await TaskSleep.sleep(for: none)
        #expect(clock.now - began < .milliseconds(50))
    }
}

// MARK: - A duration too long to represent (the M6b review, finding 6)
//
// `JSONRPCConnection.sleep(for:)` clamped a duration too large to represent
// until it forwarded here; `TaskSleep` had no clamp, and
// `Task.sleep(for: .seconds(Int64.max), clock: .continuous)` traps — the
// clock reads its deadline back as whole `Int64` seconds, and now plus that
// does not fit ("Not enough bits to represent the passed value", measured
// on this Mac, Swift 6.2.4). A clamp that merely avoids the trap is not
// enough either: `.seconds(Int64.max / 2)`, the review's first suggestion,
// comes straight back — the runtime turns the deadline into nanoseconds and
// wraps — so these check the sleep is still asleep when it is cancelled.

/// Starts `body` in a task, waits until it has begun and a further 300 ms,
/// then cancels it. Returns whether it had come back before the cancel, and
/// what it returned.
private func cancelledWhileAsleep<T: Sendable>(
    _ body: @escaping @Sendable () async -> T
) async -> (cameBackEarly: Bool, value: T) {
    let (begun, signal) = AsyncStream.makeStream(of: Void.self)
    let sleeper = Task { () -> (ContinuousClock.Instant, T) in
        signal.yield()
        let value = await body()
        return (ContinuousClock.now, value)
    }
    for await _ in begun { break }
    try? await Task.sleep(nanoseconds: 300_000_000)
    let cancelledAt = ContinuousClock.now
    sleeper.cancel()
    let (returnedAt, value) = await sleeper.value
    return (returnedAt < cancelledAt, value)
}

@Test func aSleepTooLongToRepresentSleepsUntilCancelledInsteadOfTrapping() async {
    for tooLong in [Duration.seconds(Int64.max), .seconds(Int64.max / 2), .nanoseconds(UInt64.max)] {
        let run = await cancelledWhileAsleep { () -> Bool in
            await TaskSleep.sleep(for: tooLong)
            return Task.isCancelled
        }
        #expect(!run.cameBackEarly, "a sleep of \(tooLong) came back before it was cancelled")
        #expect(run.value, "a sleep of \(tooLong) ended without being cancelled")
    }
}

@Test func aThrowingSleepTooLongToRepresentThrowsOnCancelInsteadOfTrapping() async {
    for tooLong in [Duration.seconds(Int64.max), .seconds(Int64.max / 2), .nanoseconds(UInt64.max)] {
        let run = await cancelledWhileAsleep { () -> String in
            do {
                try await TaskSleep.sleepThrowing(for: tooLong)
                return "slept"
            } catch is CancellationError {
                return "cancelled"
            } catch {
                return "threw \(error)"
            }
        }
        #expect(!run.cameBackEarly, "a throwing sleep of \(tooLong) came back before it was cancelled")
        #expect(run.value == "cancelled", "a throwing sleep of \(tooLong): \(run.value)")
    }
}
