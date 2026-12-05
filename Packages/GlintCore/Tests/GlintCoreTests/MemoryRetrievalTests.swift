//  MemoryRetrievalTests.swift — which memories a first turn carries, on
//  synthetic notes only (M9 lane M, THREAT-MODEL T30, T33). What is sent to
//  an engine and its budget: mutation-tested. No claim about quality beyond
//  these rules — that is OWNER-CHECKS item 481 — and the timing printed here
//  is this Mac's, for the record, not a bound the product promises. The
//  relevance rule on realistic notes and everyday texts is
//  `MemoryRelevanceTests` (the M9 review, finding M9R-1).

import Foundation
import Testing
@testable import GlintCore

/// A made-up word for note `index`, variant `variant`: letters only, so the
/// word breaker keeps it whole, and no two notes share one.
private func word(_ index: Int, _ variant: Int) -> String {
    var letters = ""
    var value = index
    repeat {
        letters.append(Character(UnicodeScalar(UInt8(97 + value % 26))))
        value /= 26
    } while value > 0
    return "q" + letters + ["xov", "yel", "zun"][variant]
}

/// Note `index`'s person: its first word as a name.
private func person(_ index: Int) -> String { word(index, 0).capitalized }

/// A note about its own person (`person`) — only a person or a project the
/// text names makes a note relevant (`MemoryRelevance`) — whose title is its
/// two own words and whose summary holds a third, and the words every note
/// shares.
private func memory(_ index: Int, title: String? = nil, body: String? = nil, people: [String]? = nil,
                    projects: [String] = [], day: Int = 0) -> StoredMemory
{
    let title = title ?? "\(word(index, 0)) \(word(index, 1))"
    let words = body ?? "We met about the budget and the plan for the quarter. \(word(index, 2))."
    return StoredMemory(id: UUID(), fileName: "2026-10-23 \(title).md",
                        created: Date(timeIntervalSince1970: TimeInterval(1_792_000_000 + day * 86_400)),
                        body: words, links: MemoryLinks(people: people ?? [person(index)], projects: projects,
                                                        topics: []))
}

/// `count` ordinary notes, their words from `offset` on — so a test's own
/// notes, numbered from 0, share none with them — the first one about Ada
/// too.
private func corpus(_ count: Int, offset: Int = 10_000) -> [StoredMemory] {
    (0 ..< count).map { index in
        memory(offset + index, people: index == 0 ? ["Ada Lovelace", person(offset)] : nil)
    }
}

@Test(arguments: [1, 2, 3, 10, 30, 3_000])
func relevanceHoldsFromOneNoteTo3000(_ count: Int) {
    let notes = corpus(count, offset: 0)
    let index = MemoryIndex(notes)
    let target = count - 1

    // A note's person, named, and a word of its title: that note, first.
    let own = index.pick(for: "Notes for \(person(target)) on \(word(target, 1)).")
    #expect(own.first?.memory.id == notes[target].id, "\(count) notes")
    // …or a word of its summary.
    let summary = index.pick(for: "\(person(target)) and \(word(target, 2))")
    #expect(summary.first?.memory.id == notes[target].id, "\(count) notes")

    // A link's name, as a phrase: its note, though no other word matches.
    let entity = index.pick(for: "A reply to Ada Lovelace.")
    #expect(entity.map(\.memory.id) == [notes[0].id], "\(count) notes")

    // Words every note has prove nothing: nothing is attached.
    #expect(index.pick(for: "the budget and the plan for the quarter").isEmpty, "\(count) notes")
    // A person named, and nothing more of the note, is not enough…
    #expect(index.pick(for: "Only \(person(target)) here.").isEmpty, "\(count) notes")
    // …nor the whole of its title and summary, with no one named.
    #expect(index.pick(for: "\(word(target, 0)), \(word(target, 1)) and \(word(target, 2))").isEmpty,
            "\(count) notes")
}

/// Once a note is named, a word of it counts however many notes share it:
/// "budget" is in every note here, and a note's person with it picks that
/// note, from a vault of 2 as of 3,000 — the name is what tells the notes
/// apart, and ranking prefers the rarer words (the M9 review's re-review
/// found the old share limit, a word in at most ⌊0.1·N⌋ notes, looser as
/// the vault grew). Mutation: the share limit back.
@Test(arguments: [2, 30, 3_000])
func aWordEveryNoteHasStillCountsOnceTheNoteIsNamed(_ count: Int) {
    let notes = corpus(count, offset: 0)
    let target = count - 1
    let picks = MemoryIndex(notes).pick(for: "\(person(target)), the budget?")
    #expect(picks.map(\.memory.id) == [notes[target].id], "\(count) notes")
}

/// **Safety rule**'s other side: the named person's name always counts,
/// however many notes are about them — the other word is what picks among
/// them. Mutation: a name many notes share not counting.
@Test func aNamedPersonCountsHoweverManyNotesAreAboutThem() {
    let notes = (0 ..< 10).map { index in memory(index, people: index < 4 ? ["Marlinsk"] : nil) }
    let picks = MemoryIndex(notes).pick(for: "Marlinsk, about \(word(2, 1))?")
    // The match is note 2; another note about Marlinsk may come as linked.
    #expect(picks.filter { $0.linkedFrom == nil }.map(\.memory.id) == [notes[2].id])
}

@Test func atMostThreeNotesAndSixThousandCharactersGo() {
    let long = String(repeating: "Marlinsk fjordwick budget. ", count: 120) // 3,240 characters
    let notes = (0 ..< 5).map {
        memory($0, title: "Marlinsk fjordwick \($0)", body: long, people: ["Marlinsk"], day: $0)
    }
    // 65 notes: five are about Marlinsk and share the title's word.
    let picks = MemoryIndex(notes + corpus(60)).pick(for: "Marlinsk fjordwick")
    #expect(picks.count == MemoryBudget.default.notes)
    #expect(picks.allSatisfy { $0.text.count <= MemoryBudget.default.perNote && $0.shortened })
    #expect(picks.reduce(0) { $0 + $1.text.count } <= MemoryBudget.default.total)
    #expect(picks.first?.ref.shortened == true)
    // A tighter total is kept by shortening the last note, never by more.
    let tight = MemoryIndex(notes + corpus(60)).pick(for: "Marlinsk fjordwick",
                                                     budget: MemoryBudget(notes: 3, perNote: 2_000, total: 2_500))
    #expect(tight.map(\.text.count) == [2_000, 500])
}

/// Short notes leave the character budget room: the note cap is what stops
/// them, at three.
@Test func neverMoreThanThreeNotesHoweverShort() {
    let notes = (0 ..< 5).map {
        memory($0, title: "Marlinsk fjordwick \($0)", body: "Marlinsk fjordwick.", people: ["Marlinsk"], day: $0)
    }
    let picks = MemoryIndex(notes + corpus(60)).pick(for: "Marlinsk fjordwick")
    #expect(picks.count == 3)
    #expect(picks.reduce(0) { $0 + $1.text.count } < MemoryBudget.default.total, "the total did not stop them")
}

/// With a slot left, one note that shares a link with the best match comes
/// with it, as linked from it — at most one, the newest, and only one the
/// text names (**safety rule**: a note linked through a project the text
/// does not name, to a note about someone else, stays out). Mutation: any
/// linked note.
@Test func oneLinkedNoteFillsASlot() {
    let best = memory(0, people: ["Grace Hopper"], projects: ["Q3 budget"])
    let linked = memory(1, body: "Nothing in common with the query.", people: ["Grace Hopper"], day: 2)
    let alsoLinked = memory(2, body: "Older, also linked.", people: ["Grace Hopper"], day: 1)
    let throughTheProject = memory(3, body: "Newest, linked by its project only.", projects: ["Q3 budget"], day: 3)
    let unrelated = memory(4)
    let picks = MemoryIndex([best, linked, alsoLinked, throughTheProject, unrelated] + corpus(20))
        .pick(for: "Grace, \(word(0, 0)) \(word(0, 1))")
    #expect(picks.map(\.memory.id) == [best.id, linked.id])
    #expect(picks.dropFirst().first?.linkedFrom == best.id)
    #expect(picks.first.map { $0.linkedFrom == nil } == true)
}

/// A dropped memory never comes back, as a match or as a link.
@Test func aDroppedMemoryIsNeverPickedAgain() {
    let best = memory(0, people: ["Grace Hopper"])
    let linked = memory(1, body: "Nothing in common.", people: ["Grace Hopper"])
    let index = MemoryIndex([best, linked] + corpus(10))
    let query = "Grace, \(word(0, 0)) \(word(0, 1))"
    #expect(index.pick(for: query, excluding: [best.id]).isEmpty)
    #expect(index.pick(for: query, excluding: [linked.id]).map(\.memory.id) == [best.id])
}

@Test func nothingIsPickedFromNothing() {
    #expect(MemoryIndex([]).pick(for: "anything at all").isEmpty)
    #expect(MemoryIndex(corpus(5)).pick(for: "").isEmpty)
    #expect(MemoryIndex(corpus(5)).pick(for: "x", budget: MemoryBudget(notes: 0, perNote: 1, total: 1)).isEmpty)
}

/// Swedish words keep their letters: `mål` is not `mal`, and `Åsa` is a
/// name.
@Test func diacriticsMakeOtherWords() {
    let swedish = memory(0, title: "Mål för hösten", body: "Vårt mål är budgeten och planen.", people: ["Åsa Ek"])
    let picks = MemoryIndex([swedish] + corpus(10)).pick(for: "Åsa: mål?")
    #expect(picks.map(\.memory.id) == [swedish.id])
    #expect(MemoryIndex([swedish] + corpus(10)).pick(for: "Åsa: mal?").isEmpty)
}

@Test func theQueryIsWhatTheUserSees() {
    let long = String(repeating: "a", count: 5_000)
    let query = MemoryQuery.text(selection: long, windowTitle: "Re: Q3", typed: "Shorter")
    #expect(query == String(repeating: "a", count: MemoryQuery.selectionPrefix) + "\nRe: Q3\nShorter")
    #expect(MemoryQuery.text(selection: "", windowTitle: nil, typed: "") == "")
}

/// For the record only: building the index over 3,000 synthetic notes and
/// one query, timed on this Mac. The bound is generous on purpose — the
/// owner's check measures it for real.
@Test func threeThousandNotesIndexAndAnswerInReasonableTime() {
    let notes = corpus(3_000, offset: 0)
    let clock = ContinuousClock()
    var index = MemoryIndex([])
    let build = clock.measure { index = MemoryIndex(notes) }
    var picks: [MemoryPick] = []
    let query = clock.measure { picks = index.pick(for: "\(person(2_999)) \(word(2_999, 1))") }
    print("memory index: built 3,000 notes in \(build), one query in \(query)")
    #expect(picks.first?.memory.id == notes[2_999].id)
    #expect(build < .seconds(30) && query < .seconds(5))
}
