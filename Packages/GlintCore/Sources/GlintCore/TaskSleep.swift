//  TaskSleep.swift — the one sleep behind every injectable timer's real value.
//
//  Measured, not a style rule. An **async closure literal given as a default
//  argument** — `sleeper: Sleeper = { try await Task.sleep(for: $0) }` — on
//  an actor's public `init`, cancelled mid-sleep, aborts a debug process as
//  the sleep returns: `freed pointer was not the last allocation`, or a
//  SIGSEGV / SIGBUS in the frame that awaited it. First in
//  `JSONRPCConnection`'s call timer (2026-10-07/08, its `sleep(for:)` keeps
//  that history). Re-measured on 2026-10-18 on this Mac (Swift 6.2.4,
//  macOS 15.7, debug `swift test`, one run each):
//
//    · `FakeEngine`'s default sleeper, that shape, aborted on the first
//      interrupt — what Esc does to a `Tools/run.sh --simulated` answer
//      (`DefaultSleeperTests` in GlintEngines).
//    · Calling this enum from the same default position aborted too, and so
//      did `JSONRPCConnection`'s default once its `sleep(for:)` forwarded
//      here: the form of the sleep is not the cause.
//    · The same closures built in `init`'s **body** — `sleeper ?? { … }` —
//      ran clean, `Task.sleep(for:)` included.
//
//  The cause was not found. A public function's default argument is
//  compiled as inlinable code — the compiler refused an internal helper
//  there — which is the likeliest place to look. So:
//  an injectable timer's parameter is an optional, `init` builds the real
//  one from this enum, and `TaskSleepGrepTests` holds both — no async
//  closure literal as a default argument anywhere in the product, and no
//  closure default or stored timer calling `Task.sleep(for:)`. Direct
//  `Task.sleep(for:)` calls in a `Task { … }` body are neither and stay.
//
//  **The clock is the continuous one** (`clock: .continuous`, spelled out):
//  time the Mac spends asleep counts, as it does for `SystemClock.now()`,
//  for the engines' direct sleeps (idle teardown, respawn backoff), and for
//  `Task.sleep(for:)`, which five of these timers called before M6b. The
//  first M6b version slept with `Task.sleep(nanoseconds:)`, which is on the
//  **uptime** clock — the runtime enqueues it with
//  `dispatch_time(DISPATCH_TIME_NOW, …)`, `mach_absolute_time`, which stops
//  while the Mac sleeps (the M6b review, from this Mac's
//  `libswift_Concurrency.dylib`) — and so moved those five onto another
//  clock unannounced. The sixth, `JSONRPCConnection`'s call timer, had been
//  on that form since 2026-10-07 for the abort above, which the form turned
//  out not to cause; it is back on the continuous clock it started on. The
//  sleep here is `Task.sleep(for:clock:)` inside a function body — never a
//  closure default — and `DefaultSleeperTests` and `JSONRPCRealPipeTests`
//  run clean on it (2026-10-19). `TaskSleepGrepTests` holds the clock: the
//  two differ only across a system sleep, which no test can cause.
//
//  **A duration too long to represent sleeps as long as it can** (the M6b
//  review, finding 6). `JSONRPCConnection.sleep(for:)` clamped one until it
//  forwarded here, and `Task.sleep(for: .seconds(Int64.max), clock:
//  .continuous)` traps: the clock reads its deadline back as whole `Int64`
//  seconds, and now plus that does not fit. Not any clamp will do —
//  measured on this Mac (Swift 6.2.4, macOS 15.7, 2026-10-19), a sleep of
//  `.seconds(Int64.max / 2)` (the review's suggestion) or of
//  `.nanoseconds(UInt64.max)` comes back at once, because the runtime turns
//  the deadline into nanoseconds and they wrap, while `.nanoseconds(Int64
//  .max)` and `Int64.max / 2` sleep until cancelled. Both entries clamp to
//  `longest`, the second of those, which leaves the clock's own reading
//  room; `TaskSleepTests` sleeps longer durations and cancels them still
//  asleep.
//
//  **The zero guard is held by a clock, not a stopwatch** (the M6b review,
//  finding 7). A zero or negative `Task.sleep` comes back within a
//  millisecond on a Mac with threads to spare, so a test that timed the
//  guard passed without it. Each entry sleeps through a generic twin on
//  the continuous clock — `sleep(for:on:)`, `sleepThrowing(for:on:)` — and
//  `TaskSleepTests` hands the twins a clock that records every sleep it is
//  asked for; `TaskSleepGrepTests` holds the entries to the continuous one.

import Foundation

public enum TaskSleep {
    /// The longest either entry sleeps, about 146 years: a longer duration
    /// sleeps this long instead of trapping or coming back at once (header).
    public static let longest: Duration = .nanoseconds(Int64.max / 2)

    /// Sleeps for `duration` on the continuous clock, ending early — without
    /// throwing — when the task is cancelled. No time, or a negative one,
    /// returns at once without suspending: `JSONRPCConnection`'s call timer
    /// always did, and a zero `Task.sleep` waits for a free thread — measured
    /// at 190–260 ms while the engines' tests ran in parallel, where the
    /// timer's test allows 50.
    public static func sleep(for duration: Duration) async {
        await sleep(for: duration, on: .continuous)
    }

    /// Sleeps for `duration` on the continuous clock, throwing
    /// `CancellationError` when the task is cancelled — before the sleep or
    /// during it, for any duration — exactly as `Task.sleep(for:)` does. The
    /// callers end on that throw: CLILocator's timeout race, `FakeEngine`'s
    /// sleeper, `EngineStatusPoller`'s loop and GlintAccess's `Clock.sleep`.
    public static func sleepThrowing(for duration: Duration) async throws {
        try await sleepThrowing(for: duration, on: .continuous)
    }

    /// `sleep(for:)` on `clock`: the guard and the clamp, where a test can
    /// see whether the clock was asked to sleep at all.
    static func sleep<C: Clock>(for duration: Duration, on clock: C) async where C.Duration == Duration {
        guard duration > .zero else { return }
        try? await Task.sleep(for: min(duration, longest), clock: clock)
    }

    /// `sleepThrowing(for:)` on `clock`: the clamp. No guard — a cancelled
    /// task's sleep throws for no time too, as `Task.sleep` does.
    static func sleepThrowing<C: Clock>(for duration: Duration, on clock: C) async throws
        where C.Duration == Duration
    {
        try await Task.sleep(for: min(duration, longest), clock: clock)
    }
}
