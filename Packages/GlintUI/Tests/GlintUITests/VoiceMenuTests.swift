//  VoiceMenuTests.swift — the in-panel skills list and the importer's order
//  (lane B's voice list; M9 lane S's switches).

import AppKit
import Foundation
import GlintCore
import Testing
@testable import GlintUI

private func voice(_ id: String, _ name: String, guide: String = "G") -> Voice {
    let data = Data(VoiceDocument.render(name: name, summary: "", guide: guide).utf8)
    guard case let .success(parsed) = VoiceDocument.parse(data), let id = VoiceID(id) else {
        fatalError("test voice does not parse")
    }
    return parsed.makeVoice(id: id)
}

private func selection(_ voices: [Voice], on: [String], budget: SkillBudget = .standard) -> SkillSelection {
    SkillSelection(catalog: VoiceCatalog(voices: voices), enabledIDs: on.compactMap(VoiceID.init), budget: budget)
}

/// Every skill by name, a switch each — the ones on checked, several at
/// once — and no `No voice` row: all off is every row unchecked (M9).
/// Mutations: check only the first skill on; bring back `No voice`.
@Test func everySkillIsASwitchByName() {
    let voices = [voice("b", "beta"), voice("a2", "Alpha"), voice("a1", "alpha"), voice("z", "Zulu")]
    let rows = VoiceMenu.rows(selection: selection(voices, on: ["z", "a2"]))
    #expect(rows.map(\.title) == ["alpha", "Alpha", "beta", "Zulu"])
    #expect(rows.map(\.id) == ["a1", "a2", "b", "z"], "one name, two skills: by id")
    #expect(rows.filter(\.isChecked).map(\.id) == ["a2", "z"])
    #expect(rows.allSatisfy { $0.isEnabled && !$0.isDeletable }, "a skill is removed in Settings (L16)")
    #expect(VoiceMenu.rows(selection: selection(voices, on: [])).allSatisfy { !$0.isChecked })
}

@Test func theListOpensOnTheFirstSkillOnAndStaysOnARedrawnRow() {
    let voices = [voice("a", "A"), voice("b", "B"), voice("c", "C")]
    let list = VoiceMenu.list(selection: selection(voices, on: ["c", "b"]))
    #expect(list.kind == .skills)
    #expect(list.focusedRow?.id == "b", "the first checked row, by the list's order")
    #expect(list.title == nil)
    #expect(VoiceMenu.list(selection: selection(voices, on: [])).focusedIndex == 0)
    #expect(VoiceMenu.list(selection: selection(voices, on: ["c"]), focusedRowID: "a").focusedRow?.id == "a",
            "redrawn after a switch, the keyboard stays where it was")
}

/// A switch-on the budget refused: the list's title says why, with the
/// count, and the refused row says `Over the limit` — VoiceOver's value for
/// it — with nothing checked that was not. Mutation: no title.
@Test func aRefusedSwitchIsSaidInTheList() {
    let voices = [voice("a", "A"), voice("b", "B")]
    let refused = SkillBudgetRefusal.tooLongTogether(scalars: 31_204, limit: 30_000)
    let list = VoiceMenu.list(selection: selection(voices, on: ["a"]), refusal: refused, focusedRowID: "b")
    #expect(list.title == "Together that's 31,204 characters, over 30,000. Turn one off first.")
    #expect(list.rows.first { $0.id == "b" }?.status == "Over the limit")
    #expect(list.rows.first { $0.id == "b" }?.isChecked == false)
    #expect(list.rows.first { $0.id == "a" }?.status == nil)
    #expect(list.focusedRow?.id == "b")
}

/// The skills on already over the budget — one edited in another editor —
/// and the list says one must go off. Mutation: drop the title.
@Test func skillsAlreadyOverTheBudgetAreSaidInTheList() {
    let voices = [voice("a", "A", guide: String(repeating: "a", count: 8)), voice("b", "B", guide: "bbbb")]
    let over = selection(voices, on: ["a", "b"], budget: SkillBudget(perSkill: 100, total: 10))
    #expect(VoiceMenu.list(selection: over).title == "These are 12 characters, over 10. Turn one off.")
}

/// The list's title is one line at its size (`GroupLabel`, `type.context`)
/// at the widest counts a refusal can have: a switch-on is refused at most
/// at 50,000 — 30,000 on, and one skill of 20,000 — and skills already over
/// the budget are said at six figures.
@MainActor
@Test func theSkillsSentencesFitTheirLines() {
    let font = NSFont.preferredFont(forTextStyle: .caption2)
    let widest = VoiceLimits.maxEnabledScalars + VoiceLimits.maxGuideScalars
    for sentence in [Copy.Skills.switchRefused(.tooLongTogether(scalars: widest, limit: 30_000)),
                     Copy.Skills.switchRefused(.skillTooLong(name: "x", scalars: 99_999, limit: 20_000)),
                     Copy.Skills.overBudgetNow(.tooLongTogether(scalars: 999_999, limit: 30_000))]
    {
        let width = (sentence as NSString).size(withAttributes: [.font: font]).width
        #expect(width <= Tokens.Metric.contentWidth, "cut at its tail: \(sentence)")
    }
}

// MARK: - The importer

private func inside(_ name: String, others: Int, tools: Bool = false, parses: Bool = true) -> SkillCandidate {
    let front = tools ? "allowed-tools: Bash\n" : ""
    let text = parses ? "---\nname: \(name)\n\(front)---\nGuide.\n" : "---\nname: [\(name)]\n---\nGuide.\n"
    let file = SkillFile(path: "/h/.agents/skills/\(name)/SKILL.md", bytes: Data(text.utf8), otherEntries: others)
    return SkillCandidate(folderName: name, listedPath: file.path, root: .agentsSkills, state: .inside(file))
}

private func outside(_ name: String) -> SkillCandidate {
    SkillCandidate(folderName: name, listedPath: "/h/.claude/skills/\(name)/SKILL.md", root: .claudeSkills,
                   state: .outside(path: "/elsewhere/\(name)/SKILL.md"))
}

private func unreadable(_ name: String) -> SkillCandidate {
    SkillCandidate(folderName: name, listedPath: "/h/.claude/skills/\(name)/SKILL.md", root: .claudeSkills,
                   state: .unreadable(.tooLarge))
}

@Test func textOnlySkillsAreListedFirst() {
    let candidates = [
        unreadable("u"), outside("o"), inside("scripted", others: 3), inside("Zed", others: 0),
        inside("tools", others: 0, tools: true), inside("broken", others: 0, parses: false), inside("alpha", others: 0),
    ]
    let ordered = VoiceMenu.importOrder(candidates).map(\.displayName)
    #expect(ordered == ["alpha", "Zed", "broken", "scripted", "tools", "o", "u"])
}

@Test func eachCandidateSaysWhatItIs() {
    #expect(VoiceMenu.markers(inside("a", others: 0)) == ["Text only"])
    #expect(VoiceMenu.markers(inside("a", others: 1)) == ["Includes 1 other file"])
    #expect(VoiceMenu.markers(inside("a", others: 2, tools: true))
        == ["Includes 2 other files", "Asks for tools — Glint never gives it any"])
    #expect(VoiceMenu.markers(outside("o")) == ["Outside the skill folders"])
    #expect(VoiceMenu.markers(unreadable("u")) == ["Can't be imported: The file is over 128 KB."])
    #expect(VoiceMenu.markers(inside("b", others: 0, parses: false))
        == ["Can't be imported: 'name' is written as a list. Write it as plain text."])
    // An outside skill the user had read: its folder was never listed.
    let read = SkillFile(path: "/elsewhere/o/SKILL.md", bytes: Data("---\nname: O\n---\nG\n".utf8), otherEntries: nil)
    let wasOutside = SkillCandidate(folderName: "o", listedPath: "/h/.claude/skills/o/SKILL.md", root: .claudeSkills,
                                    state: .inside(read))
    #expect(VoiceMenu.markers(wasOutside) == ["Outside the skill folders"])
}

/// A skill with no frontmatter is importable now, under its folder's name
/// (M9): listed with the text-only skills, by that name.
@Test func aNamelessSkillIsListedByItsFoldersName() {
    let file = SkillFile(path: "/h/.agents/skills/plain/SKILL.md", bytes: Data("Write plainly.\n".utf8),
                         otherEntries: 0)
    let plain = SkillCandidate(folderName: "plain", listedPath: file.path, root: .agentsSkills, state: .inside(file))
    #expect(plain.displayName == "plain")
    #expect(VoiceMenu.markers(plain) == ["Text only"])
}

/// What a rescan says comes first: a skill imported already shows once, as
/// imported; one changed at its source says where, and that it waits for a
/// review (M9). Mutation: drop the upstream marker.
@Test func aRescanSaysWhatItKnowsFirst() throws {
    let id = try #require(VoiceID("a"))
    #expect(VoiceMenu.markers(inside("a", others: 0), upstream: .imported(id)) == ["Imported", "Text only"])
    #expect(VoiceMenu.markers(inside("a", others: 1), upstream: .changed(id))
        == ["Changed in ~/.agents/skills — review to update", "Includes 1 other file"])
    #expect(Copy.Skills.changedUpstream(.claudeSynced) == "Changed in ~/.claude/skills/synced — review to update")
    #expect(Copy.Skills.changedUpstream(.claudeSkills) == "Changed in ~/.claude/skills — review to update")
}
