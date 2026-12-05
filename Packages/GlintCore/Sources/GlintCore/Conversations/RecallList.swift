//  RecallList.swift — the recent conversations Glint keeps in memory (PLAN
//  §3.10, M5 lane C).
//
//  The lead's default, for the owner to confirm: **20 conversations, in
//  memory only, each until quit or 24 h after its last use.** Nothing here is
//  ever written anywhere; the list dies with the process. A conversation the
//  user pins leaves this list for the pinned store, which is the only thing
//  that writes (`ConversationLedger`).
//
//  Newest activity first. Past the capacity the least recently used entry
//  goes, except that an entry with a turn still in flight — an answer
//  finishing in the background — goes last: evicting it would leave its
//  answer nowhere to land. `expire` runs on every access and on one
//  rescheduled timer (`nextExpiry`), so no entry is held past 24 h of disuse;
//  an entry in flight is in use, and is not expired.

import Foundation

public struct RecallList: Sendable, Equatable {
    /// The lead's default: twenty conversations.
    public static let defaultCapacity = 20
    /// The lead's default: 24 hours after the last use.
    public static let defaultMaxAge: TimeInterval = 24 * 60 * 60

    public struct Entry: Sendable, Equatable {
        public var conversation: Conversation
        public var lastUsed: Date
        public var inFlight: Bool
    }

    public let capacity: Int
    /// Newest activity first.
    public private(set) var entries: [Entry] = []

    public init(capacity: Int = defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    public var conversations: [Conversation] { entries.map(\.conversation) }
    public var isEmpty: Bool { entries.isEmpty }
    public var count: Int { entries.count }

    public func conversation(_ id: UUID) -> Conversation? {
        entries.first { $0.conversation.id == id }?.conversation
    }

    public func contains(_ id: UUID) -> Bool { index(of: id) != nil }

    public func isInFlight(_ id: UUID) -> Bool {
        entries.first { $0.conversation.id == id }?.inFlight ?? false
    }

    /// Adds `conversation`, or replaces the entry with its id, as used at
    /// `usedAt`: it moves to the front. Returns the ids evicted to keep the
    /// capacity.
    @discardableResult
    public mutating func upsert(_ conversation: Conversation, usedAt: Date, inFlight: Bool? = nil) -> [UUID] {
        let wasInFlight: Bool
        if let index = index(of: conversation.id) {
            wasInFlight = entries[index].inFlight
            entries.remove(at: index)
        } else {
            wasInFlight = false
        }
        entries.insert(Entry(conversation: conversation, lastUsed: usedAt, inFlight: inFlight ?? wasInFlight), at: 0)
        return evictOverCapacity()
    }

    /// Marks `id` used at `usedAt`: it moves to the front.
    public mutating func touch(_ id: UUID, at usedAt: Date) {
        guard let index = index(of: id) else { return }
        var entry = entries.remove(at: index)
        entry.lastUsed = usedAt
        entries.insert(entry, at: 0)
    }

    /// Whether a turn of `id` is still in flight.
    public mutating func setInFlight(_ id: UUID, _ inFlight: Bool) {
        guard let index = index(of: id) else { return }
        entries[index].inFlight = inFlight
    }

    /// Removes every entry unused for `maxAge` or longer, unless it is in
    /// flight, and returns their ids.
    @discardableResult
    public mutating func expire(now: Date, maxAge: TimeInterval = defaultMaxAge) -> [UUID] {
        let expired = entries.filter { !$0.inFlight && now.timeIntervalSince($0.lastUsed) >= maxAge }
        guard !expired.isEmpty else { return [] }
        let ids = Set(expired.map(\.conversation.id))
        entries.removeAll { ids.contains($0.conversation.id) }
        return expired.map(\.conversation.id)
    }

    /// When the next entry falls due, for the one timer that runs `expire`:
    /// the oldest last use of an entry not in flight, plus `maxAge`.
    public func nextExpiry(maxAge: TimeInterval = defaultMaxAge) -> Date? {
        entries.filter { !$0.inFlight }.map(\.lastUsed).min().map { $0.addingTimeInterval(maxAge) }
    }

    /// Removes `id`; returns what it held.
    @discardableResult
    public mutating func forget(_ id: UUID) -> Conversation? {
        guard let index = index(of: id) else { return nil }
        return entries.remove(at: index).conversation
    }

    /// Removes everything; returns the ids.
    @discardableResult
    public mutating func forgetAll() -> [UUID] {
        let ids = entries.map(\.conversation.id)
        entries = []
        return ids
    }

    private func index(of id: UUID) -> Int? {
        entries.firstIndex { $0.conversation.id == id }
    }

    /// The least recently used entry not in flight goes first; one in flight
    /// only when nothing else is left to evict.
    private mutating func evictOverCapacity() -> [UUID] {
        var evicted: [UUID] = []
        while entries.count > capacity {
            let victim = entries.lastIndex { !$0.inFlight } ?? entries.count - 1
            evicted.append(entries.remove(at: victim).conversation.id)
        }
        return evicted
    }
}
