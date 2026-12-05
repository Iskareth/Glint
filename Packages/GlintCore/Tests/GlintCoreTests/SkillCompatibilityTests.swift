//  SkillCompatibilityTests.swift — skills Claude Code accepts and M5 refused
//  (M9 lane S, PLAN §3.5, groundwork-skills §2): a skill with no `name`, or
//  with no frontmatter at all, takes its folder's name, written into the
//  frontmatter Glint adds and shown in the preview — so what an import writes
//  is still exactly what the preview showed (T15). Synthetic text only.

import CryptoKit
import Foundation
import Testing
@testable import GlintCore

private func data(_ text: String) -> Data { Data(text.utf8) }
private func text(_ data: Data) -> String { String(decoding: data, as: UTF8.self) }

/// No frontmatter: Glint adds one holding only the folder's name, before the
/// file's own bytes, which follow unchanged.
@Test func aSkillWithNoFrontmatterTakesItsFoldersName() throws {
    let source = data("Write plainly.\nNo greetings.\n")
    let added = VoiceDocument.addingName("plain-writing", to: source)
    #expect(added.addedName == "plain-writing")
    #expect(text(added.data) == "---\nname: \"plain-writing\"\n---\n\nWrite plainly.\nNo greetings.\n")
    #expect(added.data.suffix(source.count) == source, "the file's own bytes follow, unchanged")
    let parsed = try VoiceDocument.parse(added.data).get()
    #expect(parsed.name == "plain-writing")
    #expect(parsed.guide == "Write plainly.\nNo greetings.")
    #expect(VoiceDocument.parse(source) == .failure(.noFrontmatter), "the store itself still wants a name")
}

/// Frontmatter with no `name` key: one line is added after the opening fence
/// and nothing else moves.
@Test func aSkillWithNoNameKeyTakesItsFoldersName() throws {
    let source = data("---\ndescription: For mail\nallowed-tools: Read\n---\nBe brief.\n")
    let added = VoiceDocument.addingName("mail", to: source)
    #expect(added.addedName == "mail")
    #expect(text(added.data) == "---\nname: \"mail\"\ndescription: For mail\nallowed-tools: Read\n---\nBe brief.\n")
    let parsed = try VoiceDocument.parse(added.data).get()
    #expect(parsed.name == "mail")
    #expect(parsed.summary == "For mail")
    #expect(parsed.asksForTools)
}

/// A byte-order mark stays first, and CRLF line endings parse as before.
@Test func theAddedNameKeepsAByteOrderMarkFirstAndReadsCRLF() throws {
    let bom = Data([0xEF, 0xBB, 0xBF])
    let bare = VoiceDocument.addingName("a", to: bom + data("Body\r\n"))
    #expect(bare.data.starts(with: bom + data("---\nname: \"a\"\n---\n\nBody")))
    #expect(try VoiceDocument.parse(bare.data).get().guide == "Body")

    let crlf = VoiceDocument.addingName("b", to: bom + data("---\r\ndescription: D\r\n---\r\nBody\r\n"))
    #expect(crlf.data.starts(with: bom + data("---\r\nname: \"b\"\ndescription: D")))
    let parsed = try VoiceDocument.parse(crlf.data).get()
    #expect(parsed.name == "b")
    #expect(parsed.summary == "D")
}

/// Nothing is added to a skill that names itself, or one refused for
/// anything else — an empty `name:` included, which is not a missing one.
@Test func nothingIsAddedUnlessTheNameIsMissing() {
    let cases = ["---\nname: Mine\n---\nBody\n", "---\nname:\n---\nBody\n", "---\nname: \"  \"\n---\nBody\n",
                 "---\ndescription: never closed\nBody\n", "---\nname: A\nname: B\n---\nBody\n"]
    for source in cases {
        let added = VoiceDocument.addingName("folder", to: data(source))
        #expect(added.addedName == nil, "\(source.debugDescription)")
        #expect(added.data == data(source), "\(source.debugDescription)")
    }
}

/// The folder's name goes through every check a written name does: a
/// hidden character in it is refused, never cleaned, and a quote or a colon
/// is escaped, so it reads back as itself.
@Test func theFoldersNameIsCheckedLikeAnyName() throws {
    let hidden = VoiceDocument.addingName("we\u{200B}ird", to: data("Body\n"))
    #expect(VoiceDocument.parse(hidden.data) == .failure(.hiddenCharacters(.name, count: 1)))
    let odd = VoiceDocument.addingName("a: \"b\" # c", to: data("Body\n"))
    #expect(try VoiceDocument.parse(odd.data).get().name == "a: \"b\" # c")
    let long = VoiceDocument.addingName(String(repeating: "n", count: 65), to: data("Body\n"))
    #expect(VoiceDocument.parse(long.data) == .failure(.nameTooLong(characters: 65)))
}

/// A scanned skill keeps both: the bytes read from its folder — what its
/// digest is of — and the bytes the preview shows and an import writes,
/// which carry the name Glint added. The listed folder names it, not where
/// a link led.
@Test func aSkillFileShowsTheAddedNameAndDigestsTheSource() throws {
    let source = data("Sign off with 'Best'.\n")
    let file = SkillFile(path: "/Users/u/.agents/skills/sign-off-target/SKILL.md", bytes: source, otherEntries: 0,
                         folderName: "sign-off")
    #expect(file.sourceBytes == source)
    #expect(file.addedName == "sign-off")
    #expect(text(file.bytes).hasPrefix("---\nname: \"sign-off\"\n---\n"))
    #expect(try file.parsed.get().name == "sign-off")
    let digest = SHA256.hash(data: source).map { String(format: "%02x", $0) }.joined()
    #expect(file.sourceDigest == digest)
    #expect(file.sourceDigest.count == 64)

    let named = SkillFile(path: "/Users/u/.claude/skills/mine/SKILL.md", bytes: data("---\nname: Mine\n---\nB\n"),
                          otherEntries: 0)
    #expect(named.addedName == nil)
    #expect(named.bytes == named.sourceBytes)
}
