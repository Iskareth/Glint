//  MemoryNoteTests.swift — a memory as the file it is in the user's folder
//  (M9 lane M, THREAT-MODEL T32, T34, T35). Synthetic content only.

import Foundation
import Testing
@testable import GlintCore

private let stockholm = TimeZone(identifier: "Europe/Stockholm") ?? .current
private let noteID = UUID(uuidString: "0E3F5C2A-6B1D-4F7A-9C2E-1A2B3C4D5E6F") ?? UUID()
/// 2026-10-23 14:05:00 in Stockholm (CEST, +2).
private let created = Date(timeIntervalSince1970: 1_792_757_100)

private func note(title: String = "Q3 budget with Ada",
                  body: String = "Ada wants the Q3 budget review moved to Monday. Hiring stays at two roles.",
                  links: MemoryLinks = MemoryLinks(people: ["Ada Lovelace"], projects: ["Q3 budget"],
                                                   topics: ["Hiring"]),
                  source: String? = "Mail") throws -> MemoryNote
{
    try MemoryCardText.note(title + "\n" + body, links: links, source: source, id: noteID, at: created).get()
}

private func text(_ note: MemoryNote) -> String {
    String(decoding: note.rendered(timeZone: stockholm), as: UTF8.self)
}

@Test func aNoteIsWrittenInTheShapeObsidianReads() throws {
    #expect(text(try note()) == """
    ---
    glint-id: "0E3F5C2A-6B1D-4F7A-9C2E-1A2B3C4D5E6F"
    created: 2026-10-23T14:05:00
    source: "Mail"
    people:
      - "[[Ada Lovelace]]"
    projects:
      - "[[Q3 budget]]"
    topics:
      - "[[Hiring]]"
    tags:
      - glint/memory
    ---
    Ada wants the Q3 budget review moved to Monday. Hiring stays at two roles.

    People: [[Ada Lovelace]] · Projects: [[Q3 budget]] · Topics: [[Hiring]]

    """)
}

@Test func aNoteWithNoLinksHasEmptyListsAndNoLinksLine() throws {
    #expect(text(try note(links: .none, source: nil)) == """
    ---
    glint-id: "0E3F5C2A-6B1D-4F7A-9C2E-1A2B3C4D5E6F"
    created: 2026-10-23T14:05:00
    people: []
    projects: []
    topics: []
    tags:
      - glint/memory
    ---
    Ada wants the Q3 budget review moved to Monday. Hiring stays at two roles.

    """)
}

/// The body is escaped in the file, and only there: what is read back — and
/// so what is sent — is the words the card showed.
@Test func theBodyIsEscapedInTheFileAndReadBackAsItWas() throws {
    let body = "See ![x](https://evil.example/p.png) and [[Planted]] #tag %%c%% <b>bold</b> &#x202E;"
    let written = text(try note(body: body))
    #expect(!written.contains("![x]"))
    #expect(!written.contains("[[Planted]]"))
    #expect(!written.contains("<b>"))
    #expect(!written.contains("&#x202E;"))
    let read = try MemoryNote.parse(Data(written.utf8)).get()
    #expect(read.body == body)
    #expect(read.id == noteID)
    #expect(read.people == ["Ada Lovelace"] && read.projects == ["Q3 budget"] && read.topics == ["Hiring"])
    #expect(read.source == "Mail")
}

@Test func aSourceThatIsNotOneCleanLineIsLeftOut() throws {
    #expect(try note(source: "Ma\nil").source == nil)
    #expect(try note(source: "Mail\u{202E}").source == nil)
    // A variation selector after a letter is no control character, and is
    // still hidden.
    #expect(try note(source: "Mail\u{FE0F}").source == nil)
    #expect(try note(source: String(repeating: "M", count: 81)).source == nil)
    #expect(try note(source: String(repeating: "M", count: 80)).source != nil)
    #expect(try note(source: "Say \"hi\"").source == "Say \"hi\"")
    #expect(text(try note(source: "Say \"hi\"")).contains(#"source: "Say \"hi\"""#))
}

@Test func aFileWithAHiddenCharacterAnywhereIsRefusedNotCleaned() throws {
    let clean = text(try note())
    #expect(MemoryNote.parse(Data(clean.replacingOccurrences(of: "Monday", with: "Mon\u{200B}day").utf8))
        == .failure(.hiddenCharacters))
    #expect(MemoryNote.parse(Data(clean.replacingOccurrences(of: "Mail", with: "Ma\u{E0041}il").utf8))
        == .failure(.hiddenCharacters))
    #expect(MemoryNote.parse(Data(clean.replacingOccurrences(of: "\n", with: "\r").utf8)) == .failure(.hiddenCharacters))
    // CRLF line endings — a Git checkout's — are line endings.
    #expect(MemoryNote.parse(Data(clean.replacingOccurrences(of: "\n", with: "\r\n").utf8)).isSuccess)
}

@Test func aFileWithoutAGlintIDIsNotAGlintNote() {
    #expect(MemoryNote.parse(Data("Just a note.\n".utf8)) == .failure(.noProperties))
    #expect(MemoryNote.parse(Data("---\ntitle: x\n---\nBody\n".utf8)) == .failure(.noGlintID))
    #expect(MemoryNote.parse(Data("---\nglint-id: \"not-a-uuid\"\n---\nBody\n".utf8)) == .failure(.noGlintID))
    #expect(MemoryNote.parse(Data([0xFF, 0xFE, 0x00])) == .failure(.notText))
}

/// Obsidian's property editor may rewrite the YAML, and the user may add
/// their own: Glint's keys are still found, theirs ignored, and a link that
/// no longer passes the rules dropped.
@Test func aNoteTheUserEditedInObsidianStillReads() throws {
    let edited = """
    ---
    glint-id: 0E3F5C2A-6B1D-4F7A-9C2E-1A2B3C4D5E6F
    created: 2026-10-23
    people: ["[[Ada Lovelace]]", "[[Bad|Alias]]"]
    projects:
    - "[[Q3 budget]]"
    rating: 5
    tags:
      - glint/memory
      - mine
    ---
    I added this sentence in Obsidian.
    """
    let read = try MemoryNote.parse(Data(edited.utf8)).get()
    #expect(read.id == noteID)
    #expect(read.people == ["Ada Lovelace"])
    #expect(read.projects == ["Q3 budget"])
    #expect(read.topics.isEmpty)
    #expect(read.body == "I added this sentence in Obsidian.")
    #expect(read.created != nil)
}

@Test func theFileNameIsTheDateAndTheTitleThenANumber() throws {
    let names = MemoryFileName.candidates(title: "Q3 budget with Ada", created: created, timeZone: stockholm)
    #expect(names.count == MemoryFileName.maxAttempts)
    #expect(names[0] == "2026-10-23 Q3 budget with Ada.md")
    #expect(names[1] == "2026-10-23 Q3 budget with Ada 2.md")
    #expect(names.last == "2026-10-23 Q3 budget with Ada 99.md")
    #expect(MemoryFileName.title(of: "2026-10-23 Q3 budget with Ada.md") == "Q3 budget with Ada")
    #expect(MemoryFileName.title(of: "Notes from me.md") == "Notes from me")
}

/// The longest title that passes, in the widest script, with the largest
/// suffix, is inside APFS's 255 bytes — and so is the fresh name a write
/// goes through, which holds nothing of the title.
@Test func everyNameAWriteMakesFitsAPFS() throws {
    let widest = String(repeating: "å", count: 75) // 150 bytes, the cap
    let title = try MemoryName.title(widest).get()
    for name in MemoryFileName.candidates(title: title, created: created, timeZone: stockholm) {
        #expect(name.utf8.count <= 255)
        #expect(PosixVaultFileSystem.isPlainName(name))
    }
    let fresh = PosixVaultFileSystem.temporaryName()
    #expect(fresh.utf8.count < 64 && !fresh.contains("å"))
    #expect(PosixVaultFileSystem.isTemporaryName(fresh))
}
