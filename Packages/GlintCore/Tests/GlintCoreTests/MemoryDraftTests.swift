//  MemoryDraftTests.swift — ⌘S's draft, read strictly, and the card's text,
//  which is what ⏎ writes (M9 lane M, THREAT-MODEL T30, T36). Both decide
//  what reaches the disk: mutation-tested.

import Foundation
import Testing
@testable import GlintCore

private let reply = """
TITLE: Q3 budget with Ada
NOTE: Ada wants the Q3 budget review moved to Monday.
Hiring stays at two roles.
PEOPLE: Ada Lovelace; Grace Hopper
PROJECTS: Q3 budget
TOPICS: none
"""

@Test func noneIsNoneWithItsFullStop() throws {
    let reply = "TITLE: Q3\nNOTE: Ada wants Monday.\nPEOPLE: None.\nPROJECTS: none\nTOPICS:  NONE "
    #expect(try MemoryDraft.parse(reply).get().links == .none)
}

@Test func aContractReplyIsADraft() throws {
    let draft = try MemoryDraft.parse(reply).get()
    #expect(draft.title == "Q3 budget with Ada")
    #expect(draft.note == "Ada wants the Q3 budget review moved to Monday.\nHiring stays at two roles.")
    #expect(draft.links == MemoryLinks(people: ["Ada Lovelace", "Grace Hopper"], projects: ["Q3 budget"], topics: []))
    #expect(MemoryCardText.compose(draft) == "Q3 budget with Ada\n" + draft.note)
}

@Test(arguments: [
    "Sure! Here is the memory:\n" + reply, // a preamble
    reply + "\nLet me know if you want changes.", // a trailer
    "```\n" + reply + "\n```", // a fence
    reply.replacingOccurrences(of: "PROJECTS: Q3 budget\n", with: ""), // a key missing
    reply.replacingOccurrences(of: "TOPICS: none", with: "TOPICS: none\nTOPICS: more"), // a key twice
    reply.replacingOccurrences(of: "PEOPLE:", with: "People:"), // a key's case
    "NOTE: x\nTITLE: y\nPEOPLE: none\nPROJECTS: none\nTOPICS: none", // out of order
    reply.replacingOccurrences(of: "Hiring stays", with: "TITLE: Hiring stays"), // a key inside the note
    "", "TITLE: only",
])
func anythingButTheContractIsRefusedNeverRepaired(_ text: String) {
    #expect(MemoryDraft.parse(text) == .failure(.shape))
}

@Test func aTitleTheRulesRefuseRefusesTheDraft() {
    let bad = reply.replacingOccurrences(of: "TITLE: Q3 budget with Ada", with: "TITLE: Notes/../../Library/x")
    #expect(MemoryDraft.parse(bad) == .failure(.title(.forbiddenCharacter)))
    let long = reply.replacingOccurrences(of: "Q3 budget with Ada", with: String(repeating: "b", count: 81))
    #expect(MemoryDraft.parse(long) == .failure(.title(.tooLong)))
}

@Test func anEmptyOrOverlongNoteRefusesTheDraft() {
    let empty = "TITLE: Q3\nNOTE:   \nPEOPLE: none\nPROJECTS: none\nTOPICS: none"
    #expect(MemoryDraft.parse(empty) == .failure(.emptyNote))
    let long = "TITLE: Q3\nNOTE: \(String(repeating: "x", count: 2_001))\nPEOPLE: none\nPROJECTS: none\nTOPICS: none"
    #expect(MemoryDraft.parse(long) == .failure(.noteTooLong))
}

/// The card shows what will be written: a hidden character in the model's
/// reply is stripped before anything is shown, and a link name the rules
/// refuse is left out — the rest of the draft stands.
@Test func hiddenCharactersAreStrippedAndBadLinksLeftOut() throws {
    let smuggled = reply
        .replacingOccurrences(of: "Monday", with: "Mon\u{200B}day\u{E0049}\u{E0047}")
        .replacingOccurrences(of: "Grace Hopper", with: "Grace Hopper; [[Evil]]; x|y; ada lovelace")
    let draft = try MemoryDraft.parse(smuggled).get()
    #expect(draft.note.contains("Monday"))
    #expect(!InvisibleCharacters.containsHidden(draft.note))
    #expect(draft.links.people == ["Ada Lovelace", "Grace Hopper"])
}

@Test func theDraftRequestIsAFollowUpThatCannotBeACommand() {
    let request = PromptBuilder.memoryDraft()
    #expect(request.user.hasPrefix(PromptBuilder.followUpLine))
    #expect(!request.user.hasPrefix("/"))
    #expect(request.user.hasSuffix(MemoryDraft.instruction))
    #expect(request.images.isEmpty)
    for key in MemoryDraft.keys { #expect(MemoryDraft.instruction.contains("\n" + key)) }
}

// MARK: - The card's text

@Test func theCardsFirstLineIsTheTitleAndTheRestTheNote() throws {
    let card = try MemoryCardText.validated("Q3 budget with Ada\nAda wants Monday.\n\nTwo roles.\n").get()
    #expect(card.title == "Q3 budget with Ada")
    #expect(card.note == "Ada wants Monday.\n\nTwo roles.")
}

@Test func theCardRefusesWhatItWouldNotWrite() {
    #expect(MemoryCardText.validated("") == .failure(.title(.empty)))
    #expect(MemoryCardText.validated("Q3 budget") == .failure(.emptyNote))
    #expect(MemoryCardText.validated("Q3/budget\nA note.") == .failure(.title(.forbiddenCharacter)))
    #expect(MemoryCardText.validated("Q3 budget\nA no\u{200B}te.") == .failure(.hiddenInNote))
    #expect(MemoryCardText.validated("Q3 budget\n" + String(repeating: "x", count: 2_001)) == .failure(.noteTooLong))
}

/// What ⏎ writes is the card's text and its links, and nothing else: a note
/// made from the text holds exactly those words, a fresh id and the app.
@Test func theNoteTheCardWritesIsTheCard() throws {
    let links = MemoryLinks(people: ["Ada Lovelace"], projects: [], topics: ["Hiring"])
    let first = try MemoryCardText.note("Q3 budget\nAda wants Monday.", links: links, source: "Mail").get()
    let second = try MemoryCardText.note("Q3 budget\nAda wants Monday.", links: links, source: "Mail").get()
    #expect(first.title == "Q3 budget" && first.body == "Ada wants Monday.")
    #expect(first.people == ["Ada Lovelace"] && first.projects.isEmpty && first.topics == ["Hiring"])
    #expect(first.source == "Mail")
    #expect(first.id != second.id, "each write is a new note")
}
