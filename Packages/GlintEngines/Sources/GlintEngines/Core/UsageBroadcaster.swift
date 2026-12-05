//  UsageBroadcaster.swift — the meter's fan-out (`Engine.usageUpdates`).
//
//  Each access to `usageUpdates` gets a stream of its own, starting with the
//  newest snapshot. One `AsyncStream` handed to every consumer ended for good
//  the moment its consumer's task was cancelled — `AsyncStream` terminates on
//  cancellation — so a meter restarted on an engine switch, or a view whose
//  task went away, heard nothing again, silently (lane A review, M4).
//
//  **A stream's seed and every publish are yielded under the lock**, so each
//  stream hears them in the order the lock gave them. The seed was once
//  yielded after the lock was let go: a publish in between delivered the
//  newer snapshot first, the older seed then landed on top of it in the
//  one-snapshot buffer, and the new consumer kept the older figure (the M4
//  review). Yielding cannot re-enter the lock — it only schedules a waiting
//  consumer, and never runs `onTermination`. Finishing does run it, and
//  `onTermination` takes the lock to remove its stream; `NSLock` is not
//  recursive, so `finish()` alone ends its streams after letting go.

import Foundation
import GlintCore

final class UsageBroadcaster: @unchecked Sendable {
    private let lock = NSLock()
    private var latest: UsageSnapshot?
    private var continuations: [Int: AsyncStream<UsageSnapshot>.Continuation] = [:]
    private var nextID = 0
    private var finished = false
    /// Runs once a new stream is registered and the lock let go — where a
    /// publish from another thread can land. A seam for the tests, which
    /// publish there; `nil` in the app.
    private let afterRegistering: (@Sendable (UsageBroadcaster) -> Void)?

    init(afterRegistering: (@Sendable (UsageBroadcaster) -> Void)? = nil) {
        self.afterRegistering = afterRegistering
    }

    /// A stream of its own, seeded with the newest snapshot, if any. Cancelling
    /// it ends this stream and no other.
    func stream() -> AsyncStream<UsageSnapshot> {
        let (stream, continuation) = AsyncStream.makeStream(of: UsageSnapshot.self,
                                                            bufferingPolicy: .bufferingNewest(1))
        let registered = lock.withLock { () -> Bool in
            guard !finished else { return false }
            nextID += 1
            let id = nextID
            continuations[id] = continuation
            continuation.onTermination = { [weak self] _ in self?.remove(id) }
            // Under the lock (file header): a publish that comes after this
            // replaces the seed, never the other way round.
            if let latest { continuation.yield(latest) }
            return true
        }
        afterRegistering?(self)
        if !registered { continuation.finish() }
        return stream
    }

    /// Gives `snapshot` to every stream, and keeps it for streams yet to come.
    func publish(_ snapshot: UsageSnapshot) {
        lock.withLock {
            guard !finished else { return }
            latest = snapshot
            for receiver in continuations.values { receiver.yield(snapshot) }
        }
    }

    /// Ends every stream, and every one asked for later: the engine has gone.
    func finish() {
        let receivers = lock.withLock { () -> [AsyncStream<UsageSnapshot>.Continuation] in
            finished = true
            defer { continuations = [:] }
            return Array(continuations.values)
        }
        for receiver in receivers { receiver.finish() }
    }

    var consumerCount: Int { lock.withLock { continuations.count } }

    private func remove(_ id: Int) {
        lock.withLock { _ = continuations.removeValue(forKey: id) }
    }
}
