//  TurnRunLifecycle.swift — one run's stream, from hand-over to its end, and
//  what each event means for the popover and for the book (M5 lane C).
//
//  `Coordinator` [App] owns the stream and the clock; this value owns every
//  decision about them. M4 made them inline, against the popover's own
//  state: the 20 s no-delta deadline fired only while the popover said
//  Streaming (Coordinator.swift:1156–1157, as was). With background answers
//  a run can be live with no popover at all, and a deadline tied to the
//  popover would never fire for it — a stalled background answer would hold
//  its engine's lane for good. So the deadline is the run's own, attached or
//  detached, and the popover is only one of the places a run reports to.
//
//  **A detached run never touches the popover.** After `.detached` no event
//  yields `.append`, `.finish` or `.fail`: the next popover's result store
//  belongs to the next session, and a stray delta in it would be text from
//  another conversation under the user's ⏎. What arrives is still kept, for
//  recall (`answer`).

import Foundation
import GlintCore

public struct TurnRunLifecycle: Sendable, Equatable {
    /// DESIGN §4.2: no delta within 20 s of the hand-over, or of the last one.
    public static let noDeltaDeadline: Duration = .seconds(20)

    public enum Event: Sendable, Equatable {
        /// The run's turn went to the engine: the deadline starts.
        case handedOver(at: ContinuousClock.Instant)
        case delta(String, at: ContinuousClock.Instant)
        case done
        /// The stream finished without `.done` — G5 allows it after an
        /// interrupt.
        case streamEnded
        /// The stream's task was cancelled. Stop and a passed deadline
        /// cancel a live run on purpose, and each is asked for first
        /// (`.stopRequested`, `.tick`); a cancellation nothing asked for —
        /// the app quitting — cut the answer off.
        case cancelled
        case error(EngineError)
        /// The stream threw something other than an engine error.
        case failedToStream
        /// The watchdog's second.
        case tick(ContinuousClock.Instant)
        /// The popover closed; the run finishes in the background.
        case detached
        /// Esc, the Stop control, or Forget on its row.
        case stopRequested
        /// It ended before it was ever handed over: Esc on a queued turn,
        /// or a close.
        case endedBeforeHandOver
        /// The engines are stopping for sleep.
        case enginesStopped
    }

    public enum Action: Sendable, Equatable {
        /// Append the delta to the popover's answer.
        case append(String)
        /// The popover's turn ended with an answer: Result.
        case finish
        /// The popover's turn ended in an error row.
        case fail(EngineError)
        /// The deadline passed: interrupt the turn (ARCHITECTURE §3.2).
        case interruptForTimeout
        /// The run is over, as `outcome`, for the book.
        case finished(TurnOutcome)
    }

    public enum Phase: Sendable, Equatable {
        case waiting
        case live
        case stopping
        case timingOut
        case finished(TurnOutcome)
    }

    public private(set) var phase: Phase = .waiting
    /// Whether the run may still touch the popover.
    public private(set) var isAttached = true
    /// Everything that arrived, attached or not — what recall keeps.
    public private(set) var answer = ""
    private var lastActivity: ContinuousClock.Instant?

    public init() {}

    public var isFinished: Bool {
        if case .finished = phase { return true }
        return false
    }

    public var outcome: TurnOutcome? {
        if case let .finished(outcome) = phase { return outcome }
        return nil
    }

    public var wasHandedOver: Bool { lastActivity != nil }

    public mutating func handle(_ event: Event) -> [Action] {
        if case .detached = event {
            isAttached = false
            return []
        }
        guard !isFinished else { return [] }
        switch event {
        case let .handedOver(now):
            guard phase == .waiting else { return [] }
            phase = .live
            lastActivity = now
            return []

        case let .delta(text, now):
            lastActivity = now
            answer += text
            return isAttached ? [.append(text)] : []

        case .done, .streamEnded:
            return end()

        case .cancelled:
            switch phase {
            case .stopping, .timingOut:
                return end()
            default:
                // Nothing asked for it, so it is not a stop: the answer was
                // cut off, as sleep cuts it off.
                let error = EngineError(kind: .processDied, message: "The turn was cut off.")
                return finish(.incomplete(.processDied), showing: .fail(error))
            }

        case let .error(error):
            // A refused turn's text is never kept, applied or followed up on
            // — not even when the user pressed Stop as the refusal arrived.
            if SessionRules.discardsStreamedText(error) {
                answer = ""
                return finish(.incomplete(error.kind), showing: .fail(error))
            }
            switch phase {
            case .timingOut: return end()
            case .stopping: return end()
            default: return finish(.incomplete(error.kind), showing: .fail(error))
            }

        case .failedToStream:
            let error = EngineError(kind: .processDied, message: "The stream failed.")
            return finish(.incomplete(.processDied), showing: .fail(error))

        case let .tick(now):
            guard phase == .live, let lastActivity, now - lastActivity >= Self.noDeltaDeadline else { return [] }
            phase = .timingOut
            return [.interruptForTimeout]

        case .stopRequested:
            guard phase == .live else { return [] }
            phase = .stopping
            return []

        case .endedBeforeHandOver:
            // M4's Esc on a queued turn: nothing arrived, so the row says so.
            let error = EngineError(kind: .emptyResult, message: "The turn ended before it was handed over.")
            return finish(.stopped, showing: .fail(error))

        case .enginesStopped:
            let error = EngineError(kind: .processDied, message: "The engine stopped for sleep.")
            return finish(.incomplete(.processDied), showing: .fail(error))

        case .detached:
            return []
        }
    }

    /// The stream's end, read by what was asked of it.
    private mutating func end() -> [Action] {
        switch phase {
        case .timingOut:
            let error = EngineError(kind: .timedOut,
                                    message: "No delta within \(Self.noDeltaDeadline) of the last activity.")
            return finish(.incomplete(.timedOut), showing: .fail(error))
        case .stopping:
            return finishWithAnswer(.stopped)
        default:
            return finishWithAnswer(.complete)
        }
    }

    /// A turn that ends with no non-whitespace text — completed or stopped
    /// before the first delta — goes to Error, not Result (DESIGN §4.2).
    private mutating func finishWithAnswer(_ outcome: TurnOutcome) -> [Action] {
        guard answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return finish(outcome, showing: .finish)
        }
        let error = EngineError(kind: .emptyResult, message: "The turn ended with no non-whitespace text.")
        return finish(outcome == .complete ? .incomplete(.emptyResult) : outcome, showing: .fail(error))
    }

    private mutating func finish(_ outcome: TurnOutcome, showing action: Action) -> [Action] {
        phase = .finished(outcome)
        return isAttached ? [action, .finished(outcome)] : [.finished(outcome)]
    }
}
