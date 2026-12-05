//  ConversationLedger.swift — what happens to a conversation, and what that
//  means on disk (PLAN §3.10, M5 lane C).
//
//  The one rule this exists to hold: **an unpinned conversation never
//  produces a write.** "Never store prompts or results on disk … except a
//  conversation the user has explicitly pinned: opt-in per conversation,
//  visible, owner-only permissions, deleted at once on Forget" (CLAUDE.md).
//  So every event a conversation goes through comes here as a value and the
//  ledger answers with the disk effects it allows — `.write` only for a
//  pinned conversation, `.unlink` at once on Forget — which `ConversationBook`
//  [App] hands to `PinnedConversationStore`, in order.
//
//  It holds the recent conversations (`RecallList`, memory only), the pinned
//  ones loaded from disk, the pinned files this Glint could not read, and a
//  tombstone for every conversation forgotten in this run: a turn that
//  finishes after its conversation was forgotten — a background answer
//  stopped by the Forget — must not bring it back.
//
//  Never recorded: a refused turn (`.invariantFailed`, whose streamed text
//  came from a turn an engine stopped for a tool or an approval, THREAT-MODEL
//  T19 — `SessionRules.discardsStreamedText` [UI] names the same kind) and a
//  turn with no answer.

import Foundation

public struct ConversationLedger: Sendable {
    public enum Event: Sendable, Equatable {
        /// The pinned store was read at launch: the conversations it could
        /// read, and the ids of files it could not.
        case loaded([Conversation], unreadable: [UUID])
        /// A turn of `conversation` started — before anything is known of
        /// its answer. A conversation not yet known starts here, titled
        /// `title`.
        case turnStarted(UUID, title: String, at: Date)
        /// A turn of `conversation` ended. `nil` when it ended with nothing
        /// to keep — queued and never handed over.
        case turnFinished(UUID, ConversationTurn?, at: Date)
        /// The user pinned `conversation`.
        case pinned(UUID)
        /// The user unpinned `conversation` — which is Forget (DESIGN
        /// decision 71).
        case unpinned(UUID)
        /// The user forgot `conversation`.
        case forgotten(UUID)
        /// The menu bar's `Forget recent answers`: every conversation not
        /// pinned.
        case forgetAllRecent
        /// A finished background answer's conversation, before its engine is
        /// reset: written if pinned and anything of it is unwritten.
        case persist(UUID)
        /// Recent conversations unused for a day go.
        case expire(now: Date)
        /// `conversation` was opened from the history.
        case used(UUID, at: Date)
    }

    public enum Effect: Sendable, Equatable {
        /// Write the pinned conversation's file.
        case write(Conversation)
        /// Unlink the pinned conversation's file, at once.
        case unlink(UUID)
    }

    public private(set) var recall: RecallList
    /// Pinned conversations, by id.
    private var pinnedByID: [UUID: Conversation] = [:]
    /// Pinned files this Glint could not read: listed, offered Forget only,
    /// never removed without it.
    public private(set) var unreadable: [UUID] = []
    /// Conversations forgotten in this run. Nothing brings one back.
    private var tombstones: Set<UUID> = []
    /// Turns in flight, by conversation.
    private var inFlight: [UUID: Int] = [:]
    /// Pinned conversations changed since they were last written.
    private var unwritten: Set<UUID> = []

    public init(recall: RecallList = RecallList()) {
        self.recall = recall
    }

    // MARK: - Reading

    /// Pinned conversations, most recently updated first — each with a turn,
    /// or one still running. One pinned before its first turn, which then
    /// kept nothing, stays pinned for the session's next turn but is listed
    /// nowhere: its row would open nothing. It was never written (`writing`),
    /// and the store reads no file without a turn.
    public var pinned: [Conversation] {
        pinnedByID.values
            .filter { !$0.turns.isEmpty || isInFlight($0.id) }
            .sorted { ($0.updatedAt, $0.id.uuidString) > ($1.updatedAt, $1.id.uuidString) }
    }

    /// Recent conversations, newest activity first; never a pinned one.
    public var recent: [Conversation] {
        recall.conversations.filter { pinnedByID[$0.id] == nil }
    }

    public var hasPinned: Bool { !pinned.isEmpty || !unreadable.isEmpty }

    public func conversation(_ id: UUID) -> Conversation? {
        pinnedByID[id] ?? recall.conversation(id)
    }

    public func isPinned(_ id: UUID) -> Bool { pinnedByID[id] != nil }

    public func isInFlight(_ id: UUID) -> Bool { (inFlight[id] ?? 0) > 0 }

    public func isForgotten(_ id: UUID) -> Bool { tombstones.contains(id) }

    /// Whether a finished turn is kept: never a refused one — a safety
    /// refusal, or a CLI that changed in a way this Glint does not know, whose
    /// streamed text the popover throws away (`SessionRules
    /// .discardsStreamedText` [UI]) — and never one with no answer.
    public static func records(_ turn: ConversationTurn) -> Bool {
        if case .incomplete(.invariantFailed) = turn.outcome { return false }
        if case .incomplete(.cliChanged) = turn.outcome { return false }
        // A tool used in a plain answer (2026-11-26): refused, like a safety
        // refusal.
        if case .incomplete(.toolInAnswer) = turn.outcome { return false }
        // A managed Codex found mid-turn, after text streamed (2026-11-29):
        // a safety stop, like the others.
        if case .incomplete(.managed) = turn.outcome { return false }
        return !turn.answer.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    // MARK: - Events

    public mutating func handle(_ event: Event) -> [Effect] {
        switch event {
        case let .loaded(conversations, unreadable):
            for var conversation in conversations where !tombstones.contains(conversation.id) {
                conversation.isPinned = true
                pinnedByID[conversation.id] = conversation
                recall.forget(conversation.id)
            }
            self.unreadable = Array(Set(self.unreadable + unreadable).subtracting(tombstones))
                .sorted { $0.uuidString < $1.uuidString }
            return []

        case let .turnStarted(id, title, now):
            guard !tombstones.contains(id) else { return [] }
            inFlight[id, default: 0] += 1
            if pinnedByID[id] != nil { return [] }
            if recall.contains(id) {
                recall.touch(id, at: now)
                recall.setInFlight(id, true)
            } else {
                let fresh = Conversation(id: id, title: title, createdAt: now, updatedAt: now)
                recall.upsert(fresh, usedAt: now, inFlight: true)
            }
            return []

        case let .turnFinished(id, turn, now):
            endFlight(id)
            guard !tombstones.contains(id) else { return [] }
            guard let turn, Self.records(turn) else {
                dropIfEmpty(id)
                return []
            }
            if var conversation = pinnedByID[id] {
                conversation.turns.append(turn)
                conversation.updatedAt = turn.time
                pinnedByID[id] = conversation
                return writing(id)
            }
            guard var conversation = recall.conversation(id) else { return [] }
            conversation.turns.append(turn)
            conversation.updatedAt = turn.time
            recall.upsert(conversation, usedAt: now)
            return []

        case let .pinned(id):
            guard !tombstones.contains(id), pinnedByID[id] == nil, var conversation = recall.forget(id) else {
                return []
            }
            conversation.isPinned = true
            pinnedByID[id] = conversation
            return writing(id)

        case let .unpinned(id), let .forgotten(id):
            let wasOnDisk = pinnedByID.removeValue(forKey: id) != nil || unreadable.contains(id)
            unreadable.removeAll { $0 == id }
            recall.forget(id)
            inFlight[id] = nil
            unwritten.remove(id)
            tombstones.insert(id)
            return wasOnDisk ? [.unlink(id)] : []

        case .forgetAllRecent:
            for conversation in recent {
                tombstones.insert(conversation.id)
                inFlight[conversation.id] = nil
                recall.forget(conversation.id)
            }
            return []

        case let .persist(id):
            guard pinnedByID[id] != nil, unwritten.contains(id) else { return [] }
            return writing(id)

        case let .expire(now):
            recall.expire(now: now)
            return []

        case let .used(id, now):
            recall.touch(id, at: now)
            return []
        }
    }

    // MARK: - Helpers

    /// A pinned conversation's write — once it has a turn to keep. One
    /// pinned before its first answer was recorded is written with it.
    private mutating func writing(_ id: UUID) -> [Effect] {
        guard let conversation = pinnedByID[id] else { return [] }
        guard !conversation.turns.isEmpty else {
            unwritten.insert(id)
            return []
        }
        unwritten.remove(id)
        return [.write(conversation)]
    }

    private mutating func endFlight(_ id: UUID) {
        let remaining = (inFlight[id] ?? 0) - 1
        inFlight[id] = remaining > 0 ? remaining : nil
        if remaining <= 0 { recall.setInFlight(id, false) }
    }

    /// A conversation whose first turn kept nothing is not a conversation:
    /// it leaves the recall list rather than show as an empty row.
    private mutating func dropIfEmpty(_ id: UUID) {
        guard !isInFlight(id), pinnedByID[id] == nil, recall.conversation(id)?.turns.isEmpty == true else { return }
        recall.forget(id)
    }
}
