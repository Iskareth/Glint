//  UsageMeter.swift — the usage meter's newest snapshot per engine, kept by
//  one consumer per engine (PLAN §7 M4: "usage meter visible").
//
//  Each engine reports its plan usage as it arrives (`Engine.usageUpdates`
//  [Engines], handed in here as a closure so this package never imports an
//  engine). This keeps the newest snapshot per engine for the menu bar's rows
//  and the Choose-your-AI card (`UsageCopy` phrases it). It lives here rather
//  than in the App for the reason `DeviceCodeSignIn` does: App has no test
//  target, and the rules below are the kind a tidy-up undoes.
//
//  **One consumer per engine, and only the current one may write.** Every
//  read of `usageUpdates` is a stream of its own that opens with the newest
//  snapshot (`UsageBroadcaster` [Engines]), so a consumer can be started
//  again at any time and loses nothing. Restarting cancels the old consumer —
//  but cancellation is cooperative, and the old one can still have a snapshot
//  in hand when the new one has already written a newer one. Without the
//  token that late, older figure would overwrite the newer, and the meter
//  would show the past until the next report (CLAUDE.md pattern 5,
//  reproduced in `UsageMeterTests`).
//
//  **Nothing restarts by itself.** A stream that ends — an engine with no
//  meter ends its at once (`Engine` default), an engine that went away ends
//  its for good — leaves its engine with no consumer until the next
//  `listen`, which the App calls on activation. Restarting from inside the
//  ending would spin for ever on an engine with no meter. The snapshot it
//  last delivered stays: `UsageCopy` dates a figure that is not fresh.

import Foundation
import GlintCore
import Observation

@MainActor
@Observable
public final class UsageMeter {
    public typealias Updates = @MainActor () -> AsyncStream<UsageSnapshot>

    /// The newest snapshot each engine reported. An engine that reported
    /// nothing has no entry: "No usage reported yet" (`UsageCopy`).
    public private(set) var snapshots: [EngineID: UsageSnapshot] = [:]

    private struct Consumer {
        let token: Int
        let task: Task<Void, Never>
    }

    @ObservationIgnored private var consumers: [EngineID: Consumer] = [:]
    @ObservationIgnored private var lastToken = 0

    public init() {}

    /// Starts `engine`'s consumer unless one is running; with `restart`, the
    /// running one is replaced. Safe to call as often as the App likes — on
    /// launch, on every activation — because a running consumer is left
    /// alone and a replaced one can no longer write.
    public func listen(_ engine: EngineID, restart: Bool = false, updates: @escaping Updates) {
        if consumers[engine] != nil {
            guard restart else { return }
            stop(engine)
        }
        lastToken += 1
        let token = lastToken
        let task = Task { [weak self] in
            let stream = updates()
            for await snapshot in stream {
                guard let self, self.isCurrent(token, for: engine) else { return }
                self.snapshots[engine] = snapshot
            }
            guard let self, self.isCurrent(token, for: engine) else { return }
            self.consumers[engine] = nil
        }
        consumers[engine] = Consumer(token: token, task: task)
    }

    /// Ends `engine`'s consumer, if any. Its snapshot stays.
    public func stop(_ engine: EngineID) {
        consumers[engine]?.task.cancel()
        consumers[engine] = nil
    }

    /// Whether a consumer is running for `engine`.
    public func isListening(_ engine: EngineID) -> Bool {
        consumers[engine] != nil
    }

    private func isCurrent(_ token: Int, for engine: EngineID) -> Bool {
        consumers[engine]?.token == token
    }

    // MARK: - For tests

    /// The running consumer's task, so a test can wait for it to end.
    func currentConsumer(for engine: EngineID) -> Task<Void, Never>? {
        consumers[engine]?.task
    }
}
