//  SkillSourceTests.swift — where an imported skill came from, and what a
//  rescan says of it (M9 lane S, PLAN §3.5's lead default; THREAT-MODEL T15).
//
//  Switching a skill on imports a verbatim copy, as M5's voices did; the
//  import records the root it was listed under, its path there and the
//  SHA-256 of the bytes read — `skills.sources`, paths and a digest, never
//  the text. A rescan compares the digest and **says** "changed upstream";
//  it never follows the source, and nothing is re-read at request time.

import CryptoKit
import Foundation
import Testing
@testable import GlintCore

private let home = URL(fileURLWithPath: "/Users/u", isDirectory: true)
private let scanner = SkillScanner(home: home)

private func file(_ path: String, _ text: String) -> SkillFile {
    SkillFile(path: path, bytes: Data(text.utf8), otherEntries: 0)
}

private func candidate(_ root: SkillScanner.Root, _ relative: String, text: String) -> SkillCandidate {
    let listed = scanner.path(of: root) + "/" + relative
    let folder = String(relative.split(separator: "/").dropLast().last ?? "")
    return SkillCandidate(folderName: folder, listedPath: listed, root: root, state: .inside(file(listed, text)))
}

private func digest(_ text: String) -> String {
    SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
}

private let mailText = "---\nname: Mail\n---\nBe brief.\n"

private func catalog(_ voices: [(id: String, name: String, guide: String)]) -> VoiceCatalog {
    VoiceCatalog(voices: voices.map {
        Voice(id: VoiceID($0.id)!, name: $0.name, summary: "", guide: $0.guide, asksForTools: false)
    })
}

/// The source of a scanned skill is its root, its path under that root as
/// listed — a synced bucket's two levels too — and the digest of what was
/// read there.
@Test func aCandidatesSourceIsItsRootPathAndDigest() throws {
    let personal = try #require(SkillSource(candidate: candidate(.claudeSkills, "mail/SKILL.md", text: mailText),
                                            scanner: scanner))
    #expect(personal == SkillSource(root: .claudeSkills, relativePath: "mail/SKILL.md", digest: digest(mailText)))
    let synced = try #require(SkillSource(candidate: candidate(.claudeSynced, "b1/pdf/SKILL.md", text: mailText),
                                          scanner: scanner))
    #expect(synced.relativePath == "b1/pdf/SKILL.md")
    #expect(synced.root == .claudeSynced)

    let unread = SkillCandidate(folderName: "x", listedPath: scanner.path(of: .claudeSkills) + "/x/SKILL.md",
                                root: .claudeSkills, state: .unreadable(.tooLarge))
    #expect(SkillSource(candidate: unread, scanner: scanner) == nil, "nothing read, nothing to record")
}

/// `skills.sources` is a property list of strings — the id, the root's raw
/// value, the relative path and the digest — and reads back as itself; an
/// entry that is not one (an id that is not an id, an unknown root, a digest
/// that is not 64 hex digits, a path that climbs) is dropped, never trusted.
@Test func theSourcesRoundTripAsAPropertyListAndBadEntriesAreDropped() throws {
    let source = SkillSource(root: .agentsSkills, relativePath: "find-skills/SKILL.md", digest: digest("x"))
    let id = try #require(VoiceID("find-skills"))
    let plist = SkillSources.encode([id: source])
    #expect(plist == ["find-skills": ["root": "agentsSkills", "path": "find-skills/SKILL.md", "sha256": digest("x")]])
    #expect(SkillSources.decode(plist) == [id: source])

    var broken = plist
    broken["Not An Id"] = plist["find-skills"]
    broken["bad-root"] = ["root": "desktop", "path": "a/SKILL.md", "sha256": digest("x")]
    broken["bad-digest"] = ["root": "claudeSkills", "path": "a/SKILL.md", "sha256": "abc"]
    broken["climbs"] = ["root": "claudeSkills", "path": "../../.ssh/SKILL.md", "sha256": digest("x")]
    #expect(SkillSources.decode(broken) == [id: source])
    #expect(SkillSources.decode(nil).isEmpty)
    #expect(SkillSources.decode("not a dictionary").isEmpty)
}

/// A rescan says, of each skill it lists: new; already imported, with the
/// bytes it had then — shown once, not offered twice; or changed since —
/// "review to update". A record whose skill was removed says nothing.
@Test func aRescanSaysNewImportedOrChanged() throws {
    let mail = candidate(.claudeSkills, "mail/SKILL.md", text: mailText)
    let id = try #require(VoiceID("mail"))
    let imported = try #require(SkillSource(candidate: mail, scanner: scanner))
    let present = catalog([("mail", "Mail", "Be brief.")])

    #expect(SkillUpstream.of(mail, sources: [:], catalog: .empty, scanner: scanner) == .new)
    #expect(SkillUpstream.of(mail, sources: [id: imported], catalog: present, scanner: scanner) == .imported(id))

    let edited = candidate(.claudeSkills, "mail/SKILL.md", text: mailText + "And warm.\n")
    #expect(SkillUpstream.of(edited, sources: [id: imported], catalog: present, scanner: scanner) == .changed(id))

    // The skill it was imported as is gone: the record says nothing.
    #expect(SkillUpstream.of(edited, sources: [id: imported], catalog: .empty, scanner: scanner) == .new)
    // Another root, the same folder name: another skill.
    let other = candidate(.agentsSkills, "mail/SKILL.md", text: mailText + "Other.\n")
    #expect(SkillUpstream.of(other, sources: [id: imported], catalog: present, scanner: scanner) == .new)
}

/// A voice imported before M9 has no record. One whose name, description and
/// guide are the candidate's is that skill, imported: listed once, not
/// offered for a second copy. A change upstream cannot be told then — the
/// record that would tell it was never written — so it reads as new.
@Test func aVoiceImportedBeforeM9IsKnownByWhatItSays() throws {
    let mail = candidate(.claudeSkills, "mail/SKILL.md", text: mailText)
    let id = try #require(VoiceID("mail-2"))
    #expect(SkillUpstream.of(mail, sources: [:], catalog: catalog([("mail-2", "Mail", "Be brief.")]),
                             scanner: scanner) == .imported(id))
    #expect(SkillUpstream.of(mail, sources: [:], catalog: catalog([("mail-2", "Mail", "Be warm.")]),
                             scanner: scanner) == .new)
}

/// A skill outside the folders, read on request, is not followed either:
/// unread, it is new; and nothing about a rescan reads its source again.
@Test func anUnreadCandidateIsNew() {
    let outside = SkillCandidate(folderName: "x", listedPath: scanner.path(of: .claudeSkills) + "/x/SKILL.md",
                                 root: .claudeSkills, state: .outside(path: "/Users/u/dotfiles/x/SKILL.md"))
    #expect(SkillUpstream.of(outside, sources: [:], catalog: .empty, scanner: scanner) == .new)
}
