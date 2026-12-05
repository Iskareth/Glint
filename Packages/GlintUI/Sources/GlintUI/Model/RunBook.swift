//  RunBook.swift — every turn Glint is running, and the order each engine
//  takes them in (M5 lane C).
//
//  Until M5 a turn lived and died with its popover. Now **close never stops;
//  only stop stops**: a click elsewhere lets an answer already handed to the
//  engine finish in the background, into recall (DESIGN decisions 66, 67).
//  So a turn can outlive its session, a new popover can open while one is
//  still running, and two turns can want the same engine — whose CLI runs one
//  turn at a time (G12) and must have the old conversation cleared before
//  the next begins (G7). Every rule about who goes when is here, as a value
//  driven by events that answers with effects; `Coordinator` [App] does each
//  effect, in order, and decides nothing (CLAUDE.md pattern 2).
//
//  **Runs.** A run is requested by the popover session open now — the
//  *attached* session. It is queued until its engine is free, then begun;
//  once its request is on its way to the engine it is handed over, and live.
//  A close detaches a live run (it finishes in the background) and ends a
//  run not yet handed over (L5: nothing may reach a provider after the
//  popover is gone without having been handed over while it was open).
//
//  **Lanes.** Each engine has one lane: one job active at a time — a run, a
//  reset (`endSession()`, G7) or exclusive work (the self-test) — and a FIFO
//  of jobs waiting. A run on another engine never waits. The reset of a
//  session that ended goes before anything queued behind it, so a queued run
//  never begins inside the previous session's conversation; and it never
//  goes while a run is live there, because an engine's reset interrupts a
//  live turn after a second (ENGINES §3.6) — a background answer it would
//  cut off.
//
//  **Quiescence.** An engine is quiescent with no run on it — live, detached
//  or queued — and nothing active or waiting in its lane. `quiescent(E)` is
//  emitted when that becomes true; App adds "no session open" for what
//  waits on it (retiring an engine, the self-test).
//
//  **Drafts (M9 lane M).** ⌘S's draft is a run of its own kind
//  (`requestedDraft`): it waits its turn in its engine's lane like any run,
//  but it is **never recorded** and never written if pinned — not into
//  recall, not into a pinned file — and it **never detaches**: a close, like
//  Esc, interrupts it and drops it, and the session's conversation is then
//  reset behind it as if no run were live. Nor does its hand-over move the
//  conversation's hold. Once one that reached its engine ends, however it
//  ends, that conversation holds the draft request and the model's draft,
//  so it is reset in the lane and held by no one: the next turn starts a
//  fresh conversation. What it is not, it is not by this value: App's draft
//  never becomes the last turn, so ⌘R, Try again and the other engine have
//  nothing of it to repeat (`MemoryWiring`).
//
//  An act's values turn (M8) is a draft too, in a session that holds no
//  conversation — its first and only run. So a draft closed under it is
//  reset behind it on its own engine, whoever holds the session's
//  conversation: without that, nothing ended the values request and its
//  selection before the next popover's first turn went into them.

import Foundation
import GlintCore

/// One turn's identity in the book. App numbers them.
public struct RunID: Hashable, Sendable, Comparable, CustomStringConvertible {
    public let rawValue: Int

    public init(_ rawValue: Int) {
        self.rawValue = rawValue
    }

    public static func < (lhs: RunID, rhs: RunID) -> Bool { lhs.rawValue < rhs.rawValue }

    public var description: String { "run \(rawValue)" }
}

public struct RunBook: Sendable {
    public enum Event: Sendable, Equatable {
        /// The attached session asks for a turn on `engine`, in
        /// `conversation`. Opens the attached session when none is.
        case requested(RunID, engine: EngineID, conversation: UUID)
        /// The attached session asks `engine` — the one holding its
        /// conversation — for ⌘S's draft (M9): a run never recorded, never
        /// persisted, never detached (file header).
        case requestedDraft(RunID, engine: EngineID, conversation: UUID)
        /// The run's request is on its way to the engine: from here a close
        /// lets it finish.
        case handedOver(RunID)
        /// The run's stream ended, however it ended.
        case ended(RunID, TurnOutcome)
        /// The popover closed. `nil` is a session that ended by applying its
        /// answer — copied, inserted, replaced — which is not a close
        /// (`DismissReason`) but ends the session all the same.
        case closed(DismissReason?)
        /// A new popover is about to clear the result store.
        case opening
        /// `endSession()` on `engine` returned.
        case resetFinished(EngineID)
        /// Esc, the Stop control, or Forget on a row whose answer is still
        /// running (L6).
        case stopRequested(RunID)
        /// The Mac is going to sleep: every engine process is about to end.
        case enginesWillStop
        /// The attached session's conversation on `from` is over: its next
        /// first turn goes to another engine — a menu switch, then ⌘R
        /// (`SessionRules.engineToEnd`, G7) — or the conversation was
        /// forgotten (`ConversationSession.forgot`). Reset in `from`'s lane.
        case conversationMoved(from: EngineID)
        /// Exclusive work on `engine` — the self-test — is to run in its
        /// lane, once whatever is ahead of it there is done.
        case exclusiveRequested(EngineID)
        /// That work finished.
        case exclusiveFinished(EngineID)
    }

    public enum Effect: Sendable, Equatable {
        /// Hand the run's turn to its engine (`start` or `followUp`).
        case begin(RunID)
        /// The run waits for its engine: the status line says so.
        case showWaiting(RunID)
        /// The run finishes in the background: it no longer touches the
        /// popover.
        case detach(RunID)
        /// The run ends without ever reaching its engine.
        case endQueued(RunID)
        /// Interrupt the run (G6).
        case interrupt(RunID)
        /// Keep the run's turn in its conversation.
        case record(RunID)
        /// Write the run's conversation if it is pinned and anything of it
        /// is unwritten — before its engine is reset.
        case persistIfPinned(RunID)
        /// `endSession()` on the engine; answer with `resetFinished`.
        case endSession(EngineID)
        /// The new popover may clear the result store now. Always the last
        /// effect of `opening`.
        case mayClear
        /// Nothing runs or waits on the engine any more.
        case quiescent(EngineID)
        /// End the run now, as `incomplete(.processDied)`: the engines are
        /// stopping for sleep.
        case endForSleep(RunID)
        /// Run the exclusive work requested on the engine; answer with
        /// `exclusiveFinished`.
        case beginExclusive(EngineID)
    }

    /// Where a run is.
    public enum RunState: Sendable, Equatable {
        /// In its engine's lane, waiting.
        case queued
        /// Begun, its turn not yet handed to the engine.
        case begun
        /// Handed over: the engine has it.
        case live
    }

    struct Run: Sendable, Equatable {
        let engine: EngineID
        let conversation: UUID
        var state: RunState
        var attached: Bool
        /// ⌘S's draft (`requestedDraft`).
        var isDraft = false
    }

    enum Job: Sendable, Equatable {
        case run(RunID)
        case reset
        case exclusive
    }

    struct Lane: Sendable, Equatable {
        var active: Job?
        var queue: [Job] = []
        var isIdle: Bool { active == nil && queue.isEmpty }
    }

    struct Session: Sendable, Equatable {
        /// The engine holding this session's conversation: the one its last
        /// handed-over run went to, until that conversation is reset.
        var heldEngine: EngineID?
        var runs: [RunID] = []
    }

    private(set) var runs: [RunID: Run] = [:]
    private(set) var lanes: [EngineID: Lane] = [:]
    private(set) var session: Session?

    public init() {}

    // MARK: - Reading

    /// No run on `engine` — live, detached or queued — and nothing active
    /// or waiting in its lane.
    public func isQuiescent(_ engine: EngineID) -> Bool {
        (lanes[engine] ?? Lane()).isIdle && !runs.values.contains { $0.engine == engine }
    }

    /// Whether the book still knows `run`.
    public func knows(_ run: RunID) -> Bool { runs[run] != nil }

    public func state(of run: RunID) -> RunState? { runs[run]?.state }

    public func isAttached(_ run: RunID) -> Bool { runs[run]?.attached ?? false }

    /// Whether `run` is ⌘S's draft.
    public func isDraft(_ run: RunID) -> Bool { runs[run]?.isDraft ?? false }

    /// A popover session is open and has asked for a turn.
    public var hasAttachedSession: Bool { session != nil }

    /// The engine holding the attached session's conversation — what the
    /// engine-switch rule compares the next turn's engine with.
    public var attachedEngine: EngineID? { session?.heldEngine }

    /// The runs of `conversation`, in request order.
    public func runs(of conversation: UUID) -> [RunID] {
        runs.filter { $0.value.conversation == conversation }.keys.sorted()
    }

    /// Runs finishing in the background.
    public var detachedRuns: [RunID] {
        runs.filter { !$0.value.attached }.keys.sorted()
    }

    // MARK: - Events

    public mutating func handle(_ event: Event) -> [Effect] {
        switch event {
        case let .requested(id, engine, conversation):
            return request(id, engine: engine, conversation: conversation, isDraft: false)
        case let .requestedDraft(id, engine, conversation):
            return request(id, engine: engine, conversation: conversation, isDraft: true)
        case let .handedOver(id):
            guard var run = runs[id], run.state == .begun else { return [] }
            run.state = .live
            runs[id] = run
            // A draft continues the conversation already held; it moves
            // nothing.
            if run.attached, !run.isDraft { session?.heldEngine = run.engine }
            return []
        case let .ended(id, _):
            return end(id)
        case .closed:
            return closeSession()
        case .opening:
            return closeSession() + [.mayClear]
        case let .resetFinished(engine):
            guard lanes[engine]?.active == .reset else { return [] }
            lanes[engine]?.active = nil
            return advance(engine)
        case let .stopRequested(id):
            return stop(id)
        case .enginesWillStop:
            return stopForSleep()
        case let .conversationMoved(engine):
            guard session != nil, session?.heldEngine == engine else { return [] }
            session?.heldEngine = nil
            return enqueue(.reset, on: engine)
        case let .exclusiveRequested(engine):
            return enqueue(.exclusive, on: engine)
        case let .exclusiveFinished(engine):
            guard lanes[engine]?.active == .exclusive else { return [] }
            lanes[engine]?.active = nil
            return advance(engine)
        }
    }

    // MARK: - Rules

    /// Rule 1: a run begins when its engine's lane is free; otherwise it
    /// waits its turn, and says so.
    private mutating func request(_ id: RunID, engine: EngineID, conversation: UUID, isDraft: Bool) -> [Effect] {
        guard runs[id] == nil else { return [] }
        if session == nil { session = Session() }
        session?.runs.append(id)
        runs[id] = Run(engine: engine, conversation: conversation, state: .queued, attached: true, isDraft: isDraft)
        var lane = lanes[engine] ?? Lane()
        guard lane.isIdle else {
            lane.queue.append(.run(id))
            lanes[engine] = lane
            return [.showWaiting(id)]
        }
        lane.active = .run(id)
        lanes[engine] = lane
        runs[id]?.state = .begun
        return [.begin(id)]
    }

    /// Rules 4 and 5: an attached run's end is recorded and the session goes
    /// on; a detached one's is recorded, written if pinned, and its
    /// session's conversation ended — in that order, the reset holding the
    /// lane until it is done.
    private mutating func end(_ id: RunID) -> [Effect] {
        guard let run = runs[id], run.state != .queued else { return [] }
        runs[id] = nil
        session?.runs.removeAll { $0 == id }
        if lanes[run.engine]?.active == .run(id) { lanes[run.engine]?.active = nil }
        if run.isDraft {
            // A draft is never kept: nothing to record or write. One that
            // reached its engine left the draft request and the model's draft
            // in the session's conversation, which is therefore over: reset
            // before anything queued, and held by no one, so the next turn —
            // ⌘R's too — starts afresh, as What's sent says (lane M's review,
            // finding 2). Closed under it, its session's reset already waits
            // in the lane (`closeSession`); stopped before it was handed over,
            // it wrote nothing.
            guard run.attached, run.state == .live else { return advance(run.engine) }
            if session?.heldEngine == run.engine { session?.heldEngine = nil }
            return resetFirst(on: run.engine)
        }
        if run.attached {
            return [.record(id)] + advance(run.engine)
        }
        return [.record(id), .persistIfPinned(id)] + resetFirst(on: run.engine)
    }

    /// The reset goes before anything queued: a run waiting behind the one
    /// that ended must not begin inside its conversation.
    private mutating func resetFirst(on engine: EngineID) -> [Effect] {
        var lane = lanes[engine] ?? Lane()
        guard lane.active == nil else {
            lane.queue.insert(.reset, at: 0)
            lanes[engine] = lane
            return []
        }
        lanes[engine] = lane
        return start(.reset, on: engine)
    }

    /// Rules 2 and 3: a live run finishes in the background (detached first);
    /// one not yet handed over ends with the popover; a session with no live
    /// run ends its conversation now, as M4's dismiss did.
    private mutating func closeSession() -> [Effect] {
        guard let session else { return [] }
        self.session = nil
        var detached: [Effect] = []
        var ended: [Effect] = []
        var touched: [EngineID] = []
        var drafted: [EngineID] = []
        for id in session.runs {
            guard let run = runs[id] else { continue }
            switch run.state {
            case .live where run.isDraft:
                // A draft never finishes in the background: it is stopped,
                // and the session's conversation is reset behind it.
                runs[id]?.attached = false
                ended.append(.interrupt(id))
                drafted.append(run.engine)
            case .live:
                runs[id]?.attached = false
                detached.append(.detach(id))
            case .begun:
                runs[id] = nil
                if lanes[run.engine]?.active == .run(id) { lanes[run.engine]?.active = nil }
                touched.append(run.engine)
                ended.append(.endQueued(id))
            case .queued:
                runs[id] = nil
                lanes[run.engine]?.queue.removeAll { $0 == .run(id) }
                touched.append(run.engine)
                ended.append(.endQueued(id))
            }
        }
        var effects = detached + ended
        // A detached run's end resets its conversation (rule 4); with none,
        // the session's conversation is reset now.
        var resets: [EngineID] = []
        if detached.isEmpty, let held = session.heldEngine { resets.append(held) }
        // A live draft wrote into its engine's conversation whoever holds
        // it — an act's values turn runs in a session that holds none (M8,
        // `Coordinator.beginActValues`) — so that engine is reset behind it
        // too, once its stream ends; nothing else would end that
        // conversation before the next popover's first turn.
        for engine in Self.unique(drafted) where !resets.contains(engine) {
            resets.append(engine)
        }
        for engine in resets {
            effects += enqueue(.reset, on: engine)
        }
        for engine in Self.unique(touched) {
            effects += advance(engine)
        }
        return effects
    }

    /// Rule 7: a live run is interrupted, attached or detached; one that
    /// never reached its engine simply ends.
    private mutating func stop(_ id: RunID) -> [Effect] {
        guard let run = runs[id] else { return [] }
        switch run.state {
        case .live:
            return [.interrupt(id)]
        case .begun:
            runs[id] = nil
            session?.runs.removeAll { $0 == id }
            if lanes[run.engine]?.active == .run(id) { lanes[run.engine]?.active = nil }
            return [.endQueued(id)] + advance(run.engine)
        case .queued:
            runs[id] = nil
            session?.runs.removeAll { $0 == id }
            lanes[run.engine]?.queue.removeAll { $0 == .run(id) }
            return [.endQueued(id)]
        }
    }

    /// Rule 8: every run, live or queued, attached or detached, ends as
    /// cut off; what had arrived of a handed-over one is still recorded.
    /// The engines' processes — and their conversations — go with the
    /// sleep, so no reset follows. Resets and exclusive work already
    /// running finish on their own.
    private mutating func stopForSleep() -> [Effect] {
        var effects: [Effect] = []
        for id in runs.keys.sorted() {
            guard let run = runs[id] else { continue }
            effects.append(.endForSleep(id))
            if run.state == .live, !run.isDraft {
                effects.append(.record(id))
                if !run.attached { effects.append(.persistIfPinned(id)) }
            }
            if lanes[run.engine]?.active == .run(id) { lanes[run.engine]?.active = nil }
            lanes[run.engine]?.queue.removeAll { $0 == .run(id) }
        }
        runs = [:]
        session?.runs = []
        session?.heldEngine = nil
        for engine in lanes.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            effects += advance(engine)
        }
        return effects
    }

    // MARK: - Lanes

    /// Rule 6: a reset or exclusive work goes at once on a free lane, and
    /// otherwise waits behind what is there.
    private mutating func enqueue(_ job: Job, on engine: EngineID) -> [Effect] {
        var lane = lanes[engine] ?? Lane()
        guard lane.isIdle else {
            lane.queue.append(job)
            lanes[engine] = lane
            return []
        }
        lanes[engine] = lane
        return start(job, on: engine)
    }

    /// The next job on a free lane; `quiescent` when there is none and
    /// nothing runs there.
    private mutating func advance(_ engine: EngineID) -> [Effect] {
        guard var lane = lanes[engine], lane.active == nil else { return [] }
        guard !lane.queue.isEmpty else {
            return isQuiescent(engine) ? [.quiescent(engine)] : []
        }
        let job = lane.queue.removeFirst()
        lanes[engine] = lane
        return start(job, on: engine)
    }

    private mutating func start(_ job: Job, on engine: EngineID) -> [Effect] {
        lanes[engine, default: Lane()].active = job
        switch job {
        case let .run(id):
            runs[id]?.state = .begun
            return [.begin(id)]
        case .reset:
            return [.endSession(engine)]
        case .exclusive:
            return [.beginExclusive(engine)]
        }
    }

    private static func unique(_ engines: [EngineID]) -> [EngineID] {
        var seen: Set<EngineID> = []
        return engines.filter { seen.insert($0).inserted }
    }
}

// MARK: - When a popover session opens

extension RunBook {
    /// `Coordinator`'s phases [App], mirrored so the rule below is a tested
    /// value. App maps each of its own with an exhaustive switch, so a phase
    /// added there does not compile until it is placed here.
    public enum Surface: Sendable, CaseIterable {
        case idle, spark, opening, panel, notice, applying, capturing
    }

    /// Whether a change of phase opens a popover session, which sends
    /// `opening` before `beginPrompt` clears the result store (rule 3): into
    /// `.panel` from a phase with no session in it. Not from `.capturing` —
    /// the panel comes back from a screenshot to the session it left, and an
    /// opening there would close it — nor from `.applying`, whose failed
    /// write re-shows its own session.
    public static func opensSession(from old: Surface, to new: Surface) -> Bool {
        guard new == .panel else { return false }
        switch old {
        case .idle, .spark, .opening, .notice: return true
        case .panel, .applying, .capturing: return false
        }
    }
}
