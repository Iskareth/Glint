//  RecallListTests.swift — twenty conversations in memory, until a day of
//  disuse (the lead's default, M5 lane C).

import Foundation
import Testing
@testable import GlintCore

private let t0 = ConversationFixture.t0

private func conversation(_ number: Int) -> Conversation {
    ConversationFixture.conversation(id: UUID(uuidString: String(format: "00000000-0000-0000-0000-%012d", number))!,
                                     title: "c\(number)")
}

@Test func theDefaultsAreTwentyAndADay() {
    #expect(RecallList.defaultCapacity == 20)
    #expect(RecallList.defaultMaxAge == 86_400)
}

@Test func newestActivityComesFirst() {
    var list = RecallList()
    list.upsert(conversation(1), usedAt: t0)
    list.upsert(conversation(2), usedAt: t0 + 1)
    list.upsert(conversation(3), usedAt: t0 + 2)
    #expect(list.conversations.map(\.title) == ["c3", "c2", "c1"])
    list.touch(conversation(1).id, at: t0 + 3)
    #expect(list.conversations.map(\.title) == ["c1", "c3", "c2"])
}

/// Past twenty the least recently used goes — but one with a turn still in
/// flight goes last, or its answer would have nowhere to land.
@Test func theTwentyFirstEvictsTheOldestNotInFlight() {
    var list = RecallList()
    for number in 1 ... 20 {
        // The three oldest are finishing in the background.
        list.upsert(conversation(number), usedAt: t0 + Double(number), inFlight: number <= 3)
    }
    let evicted = list.upsert(conversation(21), usedAt: t0 + 21)
    #expect(evicted == [conversation(4).id], "the oldest not in flight")
    #expect(list.count == 20)
    for number in 1 ... 3 {
        #expect(list.contains(conversation(number).id), "c\(number) is in flight and stays")
    }
}

@Test func inFlightEntriesGoOnlyWhenNothingElseCan() {
    var list = RecallList(capacity: 2)
    list.upsert(conversation(1), usedAt: t0, inFlight: true)
    list.upsert(conversation(2), usedAt: t0 + 1, inFlight: true)
    let evicted = list.upsert(conversation(3), usedAt: t0 + 2, inFlight: true)
    #expect(evicted == [conversation(1).id])
}

@Test func replacingAnEntryKeepsItsFlight() {
    var list = RecallList()
    list.upsert(conversation(1), usedAt: t0, inFlight: true)
    var changed = conversation(1)
    changed.title = "renamed"
    list.upsert(changed, usedAt: t0 + 1)
    #expect(list.isInFlight(changed.id))
    #expect(list.conversation(changed.id)?.title == "renamed")
    #expect(list.count == 1)
}

@Test func forgetAndForgetAll() {
    var list = RecallList()
    list.upsert(conversation(1), usedAt: t0)
    list.upsert(conversation(2), usedAt: t0)
    #expect(list.forget(conversation(1).id)?.title == "c1")
    #expect(!list.contains(conversation(1).id))
    #expect(list.forget(conversation(1).id) == nil)
    #expect(list.forgetAll() == [conversation(2).id])
    #expect(list.isEmpty)
}

/// No entry is held past 24 h of disuse: kept a second before, gone a second
/// after.
@Test func anEntryExpiresAtADayOfDisuse() {
    var list = RecallList()
    list.upsert(conversation(1), usedAt: t0)
    #expect(list.nextExpiry() == t0 + 86_400)
    #expect(list.expire(now: t0 + 86_400 - 1).isEmpty)
    #expect(list.contains(conversation(1).id))
    #expect(list.expire(now: t0 + 86_400 + 1) == [conversation(1).id])
    #expect(list.isEmpty)
    #expect(list.nextExpiry() == nil)
}

@Test func useRestartsTheDay() {
    var list = RecallList()
    list.upsert(conversation(1), usedAt: t0)
    list.touch(conversation(1).id, at: t0 + 3_600)
    #expect(list.expire(now: t0 + 86_400 + 1).isEmpty)
    #expect(list.nextExpiry() == t0 + 3_600 + 86_400)
}

@Test func anEntryInFlightIsInUseAndDoesNotExpire() {
    var list = RecallList()
    list.upsert(conversation(1), usedAt: t0, inFlight: true)
    list.upsert(conversation(2), usedAt: t0 + 10)
    #expect(list.nextExpiry() == t0 + 10 + 86_400, "the timer waits for the entry that can expire")
    #expect(list.expire(now: t0 + 200_000) == [conversation(2).id])
    #expect(list.contains(conversation(1).id))
    list.setInFlight(conversation(1).id, false)
    #expect(list.expire(now: t0 + 200_000) == [conversation(1).id])
}
