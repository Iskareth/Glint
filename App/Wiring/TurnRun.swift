//  TurnRun.swift — one turn Glint is running: its stream's task, its
//  watchdog, its engine and the conversation it belongs to (M5 lane C).
//
//  `Coordinator` keeps one per run in `runs`, keyed by the `RunBook`'s id.
//  Every decision about it is a value's — when it begins (`RunBook`), what
//  each stream event means (`TurnRunLifecycle`) — and this object only holds
//  what those decisions act on.

import Foundation
import GlintCore
import GlintEngines
import GlintUI

@MainActor
final class TurnRun {
    let id: RunID
    let prepared: PreparedTurn
    /// The conversation its turn is recorded in (`ConversationBook`) — for
    /// ⌘S's draft, the conversation it asks about, which records nothing.
    let conversationID: UUID
    /// ⌘S's draft (M9): its words reach the card, never the popover's answer,
    /// recall or a pinned file (`RunBook.requestedDraft`).
    let isDraft: Bool
    /// Every rule about the stream: the deadline, what reaches the popover,
    /// how it ended, the answer kept for recall.
    var lifecycle = TurnRunLifecycle()
    /// The task that hands the turn over and consumes its stream.
    var task: Task<Void, Never>?
    /// The 20 s deadline's second-by-second check.
    var watchdog: Task<Void, Never>?
    /// The interrupt a passed deadline asked for. The run's end waits for it,
    /// so its engine's lane is not handed on while an interrupt that does not
    /// name its turn could still land on the next one.
    var timeoutInterrupt: Task<Void, Never>?
    /// The end the lifecycle reached while that interrupt still ran.
    var heldOutcome: TurnOutcome?

    init(id: RunID, prepared: PreparedTurn, conversationID: UUID, isDraft: Bool = false) {
        self.id = id
        self.prepared = prepared
        self.conversationID = conversationID
        self.isDraft = isDraft
    }

    var engine: any Engine { prepared.engine }
    var engineID: EngineID { prepared.engine.id }

    /// Whether it may still touch the popover.
    var isOnScreen: Bool { lifecycle.isAttached }

    /// Nothing of it may touch the popover from here on.
    func leaveScreen() {
        _ = lifecycle.handle(.detached)
    }

    /// Cancels its tasks. Cancelling the stream's task is what reaches the
    /// engine's `interrupt(turnID:)` for this turn and no other (G6).
    func cancelTasks() {
        task?.cancel()
        watchdog?.cancel()
        watchdog = nil
    }
}
