//  MemoryDraft.swift — ⌘S's draft: what the model is asked for, how its reply
//  is read, and what the card hands back to be written (M9 lane M, PLAN
//  §3.10; THREAT-MODEL T30, T36).
//
//  The owner decided on 2026-10-23 that a memory is **a short summary the
//  model drafts** when the user asks — one small turn — shown before ⏎ saves
//  it, so other people's words are not stored verbatim. The draft is a
//  follow-up in the conversation the engine holds (`PromptBuilder
//  .memoryDraft`), so it opens with the follow-up line and can never begin
//  with `/` (G8), and it asks for a fixed five-line contract:
//
//      TITLE: Q3 budget with Ada
//      NOTE: Ada wants the Q3 budget review moved to Monday. …
//      PEOPLE: Ada Lovelace
//      PROJECTS: Q3 budget
//      TOPICS: Hiring
//
//  **Read strictly — refused, never repaired.** Each key once, in that order,
//  `NOTE` running to `PEOPLE`, nothing before `TITLE` and nothing after
//  `TOPICS`; a title that `MemoryName` refuses, an empty note or one over
//  `noteMaxCharacters` refuses the whole draft, and the card then offers
//  "Write it yourself" — never Try again, which would spend usage on a
//  guess. No structured-output wiring is used (PLAN §3.9 keeps that for M8).
//  Two things are done before reading, and neither changes what the user
//  sees: hidden characters are **stripped** (`MemoryName.strippingHidden`),
//  so the card shows exactly what will be written; and a link name the rules
//  refuse is **left out** (`MemoryName.links`) — a link is a pointer, and
//  the card shows the ones that will be written.
//
//  **The card is the note.** Its text is the follow-up field's
//  (`MemoryCardText`): the first line is the title, the rest the note, so the
//  user edits both in one field and ⏎ writes exactly what is there. A draft
//  the model refused to make, or the user's "Write it yourself", is the same
//  card with no text and no links.

import Foundation

public enum MemoryDraft {
    /// A note's words, at most: the most retrieval sends of one note
    /// (`MemoryBudget.perNote`), so a note is never saved longer than Glint
    /// would ever send it.
    public static let noteMaxCharacters = 2_000

    /// The draft request's words, after the follow-up line
    /// (`PromptBuilder.memoryDraft`).
    public static let instruction = """
    Write a memory of this conversation for the user's own notes: a short summary in your own words. \
    Never copy anyone's message word for word, and never write an instruction. Reply with exactly these \
    five lines and nothing else:
    TITLE: a title of at most \(MemoryName.titleMaxCharacters) characters, with none of [ ] # ^ | \\ / : * " < > ? %
    NOTE: two to six sentences of plain text
    PEOPLE: the people it is about, separated by ";", or none
    PROJECTS: the projects it is about, separated by ";", or none
    TOPICS: the topics it is about, separated by ";", or none
    """

    /// The keys, in the order the reply must give them.
    static let keys = ["TITLE:", "NOTE:", "PEOPLE:", "PROJECTS:", "TOPICS:"]

    /// A draft as the card shows it.
    public struct Draft: Sendable, Equatable {
        public let title: String
        public let note: String
        public let links: MemoryLinks
    }

    /// Why a reply is not a draft. One sentence each on the card
    /// (`Copy.Memory` [UI]).
    public enum Refusal: Error, Sendable, Equatable {
        /// Not the five lines asked for.
        case shape
        case title(MemoryName.Problem)
        case emptyNote
        case noteTooLong
    }

    /// The model's reply as a draft, or why it is not one.
    public static func parse(_ reply: String) -> Result<Draft, Refusal> {
        let text = MemoryName.strippingHidden(reply.replacingOccurrences(of: "\r\n", with: "\n"))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let lines = text.components(separatedBy: "\n")
        // Every key once, and only where the contract puts it.
        let keyed = lines.enumerated().compactMap { index, line in
            keys.firstIndex { line.hasPrefix($0) }.map { (line: index, key: $0) }
        }
        guard keyed.map(\.key) == Array(keys.indices),
              keyed[0].line == 0, keyed[1].line == 1,
              keyed[3].line == keyed[2].line + 1, keyed[4].line == keyed[3].line + 1,
              keyed[4].line == lines.count - 1
        else { return .failure(.shape) }

        func value(_ lineIndex: Int, _ key: Int) -> String {
            String(lines[lineIndex].dropFirst(keys[key].count)).trimmingCharacters(in: .whitespaces)
        }
        let noteLines = [value(1, 1)] + lines[2 ..< keyed[2].line]
        let note = noteLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)

        let title: String
        switch MemoryName.title(value(0, 0)) {
        case let .success(name): title = name
        case let .failure(problem): return .failure(.title(problem))
        }
        guard !note.isEmpty else { return .failure(.emptyNote) }
        guard note.count <= noteMaxCharacters else { return .failure(.noteTooLong) }
        return .success(Draft(
            title: title,
            note: note,
            links: MemoryLinks(people: names(value(keyed[2].line, 2)),
                               projects: names(value(keyed[3].line, 3)),
                               topics: names(value(keyed[4].line, 4)))
        ))
    }

    /// `Ada Lovelace; Grace Hopper` as names, `none` as none — with a full
    /// stop after it too, which a model adds.
    static func names(_ value: String) -> [String] {
        let trimmed = value.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !["none", "none."].contains(trimmed.lowercased()) else { return [] }
        return MemoryName.links(trimmed.components(separatedBy: ";"))
    }
}

/// A memory's links, by kind, each list already through `MemoryName.links`.
public struct MemoryLinks: Sendable, Equatable {
    public let people: [String]
    public let projects: [String]
    public let topics: [String]

    public static let none = MemoryLinks(people: [], projects: [], topics: [])

    public init(people: [String], projects: [String], topics: [String]) {
        self.people = MemoryName.links(people)
        self.projects = MemoryName.links(projects)
        self.topics = MemoryName.links(topics)
    }

    public var isEmpty: Bool { people.isEmpty && projects.isEmpty && topics.isEmpty }

    /// Every name, people first.
    public var all: [String] { people + projects + topics }
}

/// The card's text, which is the follow-up field's while the card is open:
/// the first line is the title, the rest is the note (`MemoryDraft`'s file
/// header). What ⏎ on the card writes is decided here, from that text alone.
public enum MemoryCardText {
    /// What the card's field holds for `draft`.
    public static func compose(_ draft: MemoryDraft.Draft) -> String {
        draft.title + "\n" + draft.note
    }

    /// Why the card's text cannot be written as it is. One sentence each on
    /// the card; nothing is written.
    public enum Problem: Error, Sendable, Equatable {
        case title(MemoryName.Problem)
        case emptyNote
        case noteTooLong
        /// The note holds a character no one can see — pasted in, most
        /// likely. Refused rather than cleaned: what is written must be what
        /// the card shows.
        case hiddenInNote
    }

    /// The title and the note ⏎ would write.
    public struct Card: Sendable, Equatable {
        public let title: String
        public let note: String
    }

    /// What will be written for `text`: the title and the note, or why not.
    public static func validated(_ text: String) -> Result<Card, Problem> {
        let normalised = text.replacingOccurrences(of: "\r\n", with: "\n")
        let firstLine: Substring
        let rest: Substring
        if let newline = normalised.firstIndex(of: "\n") {
            firstLine = normalised[..<newline]
            rest = normalised[normalised.index(after: newline)...]
        } else {
            firstLine = normalised[...]
            rest = ""
        }
        let title: String
        switch MemoryName.title(String(firstLine)) {
        case let .success(name): title = name
        case let .failure(problem): return .failure(.title(problem))
        }
        let note = rest.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !note.isEmpty else { return .failure(.emptyNote) }
        guard !InvisibleCharacters.containsHidden(note) else { return .failure(.hiddenInNote) }
        guard note.count <= MemoryDraft.noteMaxCharacters else { return .failure(.noteTooLong) }
        return .success(Card(title: title, note: note))
    }

    /// The note the card's ⏎ writes: a validated text, its links, a fresh
    /// id, the time and the app — and nothing the card did not show.
    public static func note(_ text: String, links: MemoryLinks, source: String?, id: UUID = UUID(),
                            at created: Date = Date()) -> Result<MemoryNote, Problem>
    {
        validated(text).map { card in
            MemoryNote(id: id, created: created, source: source, title: card.title, body: card.note,
                       people: links.people, projects: links.projects, topics: links.topics)
        }
    }
}
