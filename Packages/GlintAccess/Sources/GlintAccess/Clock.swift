//  Clock.swift — the time seam.
//
//  Every wait in this module goes through it: the 80 ms read budget, the 120 ms
//  gesture debounce, the 300 ms pointer dwell, the settle delay before a paste,
//  the app-switch poll and the receipt-based clipboard restore. A test that
//  waited for real time would be slow and flaky, and the restore deadlines are
//  exactly the behaviour worth pinning.

import Foundation
import GlintCore

extension Duration {
    /// Whole milliseconds, for a log line. Timings are structure, never
    /// content. Deliberately internal: it is a logging helper, not an addition
    /// to `Duration` for everything that imports this module.
    var milliseconds: Int64 { components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000 }
}

/// Named `Clock` because CLAUDE.md names the seam that; it shadows
/// `Swift.Clock` inside this module, which is why nothing here refers to that
/// protocol and sleeps go through `TaskSleep` (GlintCore).
public protocol Clock: Sendable {
    func now() -> ContinuousClock.Instant
    /// Throws on cancellation, like `Task.sleep`.
    func sleep(for duration: Duration) async throws
}

public struct SystemClock: Clock {
    public init() {}
    public func now() -> ContinuousClock.Instant { ContinuousClock.now }
    /// Through `TaskSleep`: this clock is every seam's default instance, and
    /// its sleep is cancelled by each new gesture (`TaskSleep.swift`).
    public func sleep(for duration: Duration) async throws { try await TaskSleep.sleepThrowing(for: duration) }
}
