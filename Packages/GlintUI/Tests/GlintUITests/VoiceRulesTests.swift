//  VoiceRulesTests.swift — what switching a skill does, and does not do
//  (DESIGN decisions L7 and 68; M5 lane B's voice pick, M9 lane S's skills).
//
//  The budget's rules here are safety rules — they decide what is sent to an
//  engine — and each is mutation-tested: switching on over 30,000 together
//  is refused, a save or an update of a skill on is held to it, and the
//  migration of M5's one voice is too.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

/// A skill as only the parser can make one.
private func voice(_ id: String, _ name: String, guide: String = "Short sentences.") -> Voice {
    let data = Data(VoiceDocument.render(name: name, summary: "", guide: guide).utf8)
    guard case let .success(parsed) = VoiceDocument.parse(data), let id = VoiceID(id) else {
        fatalError("test voice does not parse")
    }
    return parsed.makeVoice(id: id)
}

/// Every call a change to the skills makes outside the popover, in order.
@MainActor
private final class RecordingHost: VoiceRulesHost {
    var calls: [String] = []

    func persistEnabledSkills(_ ids: [VoiceID]) {
        calls.append("persist " + (ids.isEmpty ? "none" : ids.map(\.rawValue).joined(separator: ",")))
    }

    func conversationSettingsChanged() { calls.append("conversationSettingsChanged") }
    func preferWarmPrompt(for skills: [Skill]) {
        calls.append("prefer " + (skills.isEmpty ? "none" : skills.map(\.id.rawValue).joined(separator: ",")))
    }

    func refreshDisclosure() { calls.append("refreshDisclosure") }
}

/// The popover's own intents, recorded: a re-run would be one of these.
@MainActor
private final class RecordingIntents {
    var calls: [String] = []

    var callbacks: PopoverCallbacks {
        PopoverCallbacks(
            send: { [self] _ in calls.append("send") },
            sendFollowUp: { [self] _ in calls.append("sendFollowUp") },
            runChip: { [self] _, _ in calls.append("runChip") },
            primaryAction: { [self] in calls.append("primaryAction") },
            insert: { [self] in calls.append("insert") },
            copy: { [self] in calls.append("copy") },
            regenerate: { [self] in calls.append("regenerate") },
            interrupt: { [self] in calls.append("interrupt") },
            runErrorAction: { [self] _ in calls.append("runErrorAction") }
        )
    }
}

private let work = voice("work", "Work")
private let casual = voice("casual", "Casual")
private let team = voice("team", "Team")

private func selection(_ on: [Voice], of voices: [Voice] = [work, casual, team],
                       budget: SkillBudget = .standard) -> SkillSelection
{
    SkillSelection(catalog: VoiceCatalog(voices: voices), enabledIDs: on.map(\.id), budget: budget)
}

/// A popover in Result, with `on` named in its context line.
@MainActor
private func resultSession(on: [Voice], intents: RecordingIntents) -> SessionModel {
    let session = SessionModel(callbacks: intents.callbacks)
    session.beginPrompt(
        mode: .edit,
        summary: SelectionSummary.counting(text: "Dear team, here is the plan.", appName: "TextEdit",
                                           windowTitle: nil, wasTruncated: false),
        chips: [],
        skillNames: on.map(\.name),
        insertAvailable: true,
        voicesExist: true
    )
    session.beginStreaming(sentPrompt: "Polish")
    session.appendDelta("The polished answer.")
    session.finishTurn()
    return session
}

// MARK: - Switching, in the list

/// A row switches its skill — on, last in the order — and the list stays
/// open on that row, redrawn with it checked; the conversation ends and the
/// warm prompt follows; nothing is re-run (decision 68).
@MainActor
@Test func aSwitchOnKeepsTheListOpenAndRerunsNothing() {
    let intents = RecordingIntents()
    let session = resultSession(on: [work], intents: intents)
    let host = RecordingHost()
    let before = selection([work])
    #expect(VoiceRules.openList(session: session, selection: before))
    #expect(session.list?.kind == .skills)
    let answer = session.result.copyableText()

    let outcome = VoiceRules.pick(rowID: "casual", session: session, selection: before, host: host)

    #expect(outcome == .changed(to: [work.id, casual.id]))
    #expect(host.calls == ["persist work,casual", "conversationSettingsChanged", "prefer work,casual",
                           "refreshDisclosure"])
    #expect(session.skillNames == ["Work", "Casual"])
    #expect(session.skillsControlTitle == "2 skills")
    #expect(session.list?.kind == .skills, "the list stays open")
    #expect(session.list?.focusedRow?.id == "casual", "on the row just switched")
    #expect(session.list?.rows.filter(\.isChecked).map(\.id) == ["casual", "work"])
    // Nothing is sent, repeated or applied: the answer on screen stays.
    #expect(intents.calls.isEmpty)
    #expect(session.state == .result)
    #expect(session.result.copyableText() == answer)
}

@MainActor
@Test func aSwitchOffIsAChangeToo() {
    let host = RecordingHost()
    let session = resultSession(on: [work, casual], intents: RecordingIntents())
    #expect(VoiceRules.pick(rowID: "work", session: session, selection: selection([work, casual]), host: host)
        == .changed(to: [casual.id]))
    #expect(host.calls == ["persist casual", "conversationSettingsChanged", "prefer casual", "refreshDisclosure"])
    #expect(session.skillNames == ["Casual"])
    #expect(VoiceRules.pick(rowID: "casual", session: session, selection: selection([casual]), host: host)
        == .changed(to: []))
    #expect(session.skillsControlTitle == "No skills", "skills exist, so the control says No skills")
}

/// **Safety rule** (owner, 2026-10-23): switching on is refused when the
/// skills on with it would be over 30,000 together — with a sentence in the
/// list, nothing persisted, nothing dropped to make room, the conversation
/// kept. Mutations: let a refused switch through; persist the refused set.
@MainActor
@Test func aSwitchOnOverTheBudgetIsRefusedWithASentence() {
    let big = voice("big", "Big", guide: String(repeating: "b", count: 20_000))
    let large = voice("large", "Large", guide: String(repeating: "l", count: 10_000))
    let one = voice("one", "One", guide: "x")
    let voices = [big, large, one]
    let session = resultSession(on: [big, large], intents: RecordingIntents())
    let host = RecordingHost()
    let before = selection([big, large], of: voices)
    VoiceRules.openList(session: session, selection: before)

    let outcome = VoiceRules.pick(rowID: "one", session: session, selection: before, host: host)

    #expect(outcome == .overBudget(.tooLongTogether(scalars: 30_001, limit: 30_000)))
    #expect(host.calls.isEmpty, "nothing persisted, no conversation ended")
    #expect(session.skillNames == ["Big", "Large"], "nothing dropped to make room")
    #expect(session.list?.title == "Together that's 30,001 characters, over 30,000. Turn one off first.")
    #expect(session.list?.rows.first { $0.id == "one" }?.isChecked == false)
    #expect(session.list?.focusedRow?.id == "one")
    // Exactly at the total, it goes.
    let ten = voice("ten", "Ten", guide: String(repeating: "t", count: 10_000))
    var exact = SkillSelection(catalog: VoiceCatalog(voices: [big, ten]), enabledIDs: [big.id])
    #expect(exact.set(ten.id, on: true) == .on, "30,000 together is inclusive")
    #expect(exact.enabledIDs == [big.id, ten.id], "last in the order")
}

/// Switching off is never refused, even over the budget — it is the way out.
@MainActor
@Test func aSwitchOffIsNeverRefused() {
    var over = selection([work, casual], budget: SkillBudget(perSkill: 100, total: 5))
    #expect(over.refusal != nil)
    #expect(over.set(work.id, on: false) == .off)
    #expect(over.enabledIDs == [casual.id])
}

@MainActor
@Test func theListIsInertWhileStreaming() {
    let session = SessionModel(callbacks: RecordingIntents().callbacks)
    session.beginPrompt(mode: .edit,
                        summary: SelectionSummary.counting(text: "Hello", appName: "Notes", windowTitle: nil,
                                                           wasTruncated: false),
                        chips: [], skillNames: ["Work"], insertAvailable: true, voicesExist: true)
    session.beginStreaming(sentPrompt: "Polish")
    let host = RecordingHost()

    #expect(!VoiceRules.mayOpenList(session))
    #expect(!VoiceRules.openList(session: session, selection: selection([work])))
    #expect(session.list == nil)
    #expect(VoiceRules.pick(rowID: "casual", session: session, selection: selection([work]), host: host)
        == .refused)
    #expect(host.calls.isEmpty)
    #expect(session.skillNames == ["Work"])
}

@MainActor
@Test func theListOpensInPromptAndErrorAndOnlyWithAControl() {
    let session = SessionModel()
    let summary = SelectionSummary.counting(text: "Hello", appName: "Notes", windowTitle: nil, wasTruncated: false)
    session.beginPrompt(mode: .edit, summary: summary, chips: [], skillNames: [],
                        insertAvailable: true, voicesExist: false)
    #expect(!VoiceRules.mayOpenList(session), "no skills, no control, no list")
    session.beginPrompt(mode: .edit, summary: summary, chips: [], skillNames: [],
                        insertAvailable: true, voicesExist: true)
    #expect(VoiceRules.mayOpenList(session))
    session.showError(.selectionChanged)
    #expect(session.state == .error)
    #expect(VoiceRules.mayOpenList(session))
}

@MainActor
@Test func anUnknownRowChangesNothing() {
    let host = RecordingHost()
    let session = resultSession(on: [work], intents: RecordingIntents())
    #expect(VoiceRules.pick(rowID: "gone", session: session, selection: selection([work]), host: host) == .unchanged)
    #expect(VoiceRules.pick(rowID: "", session: session, selection: selection([work]), host: host) == .unchanged)
    #expect(host.calls.isEmpty)
}

/// Settings › Skills' switch makes the same change, with no popover open to
/// gate it; the same switch twice changes nothing.
@MainActor
@Test func aSwitchFromTheWindowIsTheSameChange() {
    let host = RecordingHost()
    let idle = SessionModel()
    #expect(VoiceRules.set(casual.id, on: true, selection: selection([work]), session: idle, host: host)
        == .changed(to: [work.id, casual.id]))
    #expect(host.calls == ["persist work,casual", "conversationSettingsChanged", "prefer work,casual",
                           "refreshDisclosure"])
    host.calls = []
    #expect(VoiceRules.set(casual.id, on: true, selection: selection([work, casual]), session: idle, host: host)
        == .unchanged)
    #expect(host.calls.isEmpty)
}

/// The order is what a turn carries — the first wins — so a move is a
/// change like a switch; a move past either end is none.
@MainActor
@Test func aMoveIsAChangeToWhatTurnsCarry() {
    let host = RecordingHost()
    let idle = SessionModel()
    #expect(VoiceRules.move(casual.id, by: -1, selection: selection([work, casual]), session: idle, host: host)
        == .changed(to: [casual.id, work.id]))
    #expect(host.calls == ["persist casual,work", "conversationSettingsChanged", "prefer casual,work",
                           "refreshDisclosure"])
    host.calls = []
    #expect(VoiceRules.move(work.id, by: -1, selection: selection([work, casual]), session: idle, host: host)
        == .unchanged)
    #expect(VoiceRules.move(team.id, by: 1, selection: selection([work, casual]), session: idle, host: host)
        == .unchanged, "a skill off has no place to move from")
    #expect(host.calls.isEmpty)
}

// MARK: - The catalogue read again

@MainActor
@Test func editingASkillOnIsAChange() {
    let host = RecordingHost()
    let session = resultSession(on: [work], intents: RecordingIntents())
    let edited = voice("work", "Work", guide: "Longer sentences now.")
    VoiceRules.catalogChanged(previous: [work], now: [edited], skillsExist: true, session: session, host: host)
    #expect(host.calls == ["conversationSettingsChanged", "prefer work", "refreshDisclosure"])
}

@MainActor
@Test func anotherSkillChangingLeavesTheConversation() {
    let host = RecordingHost()
    let session = resultSession(on: [work], intents: RecordingIntents())
    VoiceRules.catalogChanged(previous: [work], now: [work], skillsExist: true, session: session, host: host)
    #expect(host.calls == ["refreshDisclosure"])
    #expect(session.skillNames == ["Work"])
}

@MainActor
@Test func theLastSkillRemovedIsNoSkills() {
    let host = RecordingHost()
    let session = resultSession(on: [work], intents: RecordingIntents())
    VoiceRules.catalogChanged(previous: [work], now: [], skillsExist: false, session: session, host: host)
    #expect(host.calls == ["conversationSettingsChanged", "prefer none", "refreshDisclosure"])
    #expect(session.skillNames.isEmpty)
    #expect(!session.showsSkillsControl)
}

// MARK: - The selection across reads and removals

@MainActor
@Test func removingASkillOnEndsTheConversation() {
    var choice = SkillSelection(enabledIDs: [work.id, casual.id])
    #expect(choice.read(VoiceCatalog(voices: [work, casual])) == SkillTransition(previous: [], now: [work, casual]))
    // A skill on is the one removed: what turns carried until now was both,
    // whatever the selection says once it is gone.
    let transition = choice.removed(work.id, thenRead: VoiceCatalog(voices: [casual]))
    #expect(transition == SkillTransition(previous: [work, casual], now: [casual]))
    #expect(choice.enabledIDs == [casual.id])
}

@MainActor
@Test func removingASkillOffKeepsTheOrder() {
    var choice = SkillSelection(catalog: VoiceCatalog(voices: [work, casual, team]), enabledIDs: [casual.id, work.id])
    #expect(choice.removed(team.id, thenRead: VoiceCatalog(voices: [work, casual]))
        == SkillTransition(previous: [casual, work], now: [casual, work]))
    #expect(choice.enabledIDs == [casual.id, work.id])
}

/// A skill on whose file breaks sends nothing until it is fixed, and is on
/// again then, in its place: its id is kept.
@MainActor
@Test func aSkillWhoseFileBreaksIsOffUntilItIsFixed() {
    var choice = SkillSelection(catalog: VoiceCatalog(voices: [work, casual]), enabledIDs: [work.id, casual.id])
    #expect(choice.read(VoiceCatalog(voices: [casual])).now == [casual])
    #expect(choice.enabledIDs == [work.id, casual.id], "kept, so the fixed file is on again")
    #expect(choice.read(VoiceCatalog(voices: [work, casual])).now == [work, casual])
}

/// **Safety rule**: a skill on whose file is still there but no longer
/// loads — edited in another editor past its cap, say — is not dropped in
/// silence: the selection names it (`unloadable`), the skills list shows it
/// checked as `Can't be loaded`, and it can be turned off from there; until
/// then a first turn is refused (`SessionRules.refusal`). A file that is
/// gone is not one: it was removed. Mutations: report none; refuse to turn
/// it off.
@MainActor
@Test func aSkillOnThatNoLongerLoadsIsSaidAndCanBeTurnedOff() {
    let broken = VoiceProblem(fileName: "work.md", reason: .rejected(.guideTooLong(scalars: 20_001)))
    let catalog = VoiceCatalog(voices: [casual], problems: [broken])
    var choice = SkillSelection(catalog: catalog, enabledIDs: [work.id, casual.id, team.id])
    #expect(choice.unloadable == [broken], "team's file is gone, not broken")
    #expect(choice.enabled == [casual])

    let rows = VoiceMenu.rows(selection: choice)
    let row = rows.first { $0.id == "work" }
    #expect(row?.title == "work.md")
    #expect(row?.detail == "Can't be loaded")
    #expect(row?.isChecked == true)

    let session = resultSession(on: [casual], intents: RecordingIntents())
    let host = RecordingHost()
    #expect(VoiceRules.pick(rowID: "work", session: session, selection: choice, host: host)
        == .changed(to: [casual.id, team.id]))
    #expect(choice.set(work.id, on: false) == .off)
    #expect(choice.unloadable.isEmpty)
    #expect(choice.set(work.id, on: true) == .unchanged, "a file that does not load cannot be turned on")
}

@MainActor
@Test func aRepeatedIDCountsOnce() {
    let choice = SkillSelection(catalog: VoiceCatalog(voices: [work]), enabledIDs: [work.id, work.id])
    #expect(choice.enabledIDs == [work.id])
}

// MARK: - The budget at every write (safety rules)

/// **Safety rule**: a save of a skill that is on is held to the budget with
/// its new text in its old text's place; a skill off, or a new one, only to
/// its own cap. Mutation: count the old text, not the new.
@Test func aSaveOfASkillOnIsHeldToTheBudget() {
    let big = voice("big", "Big", guide: String(repeating: "b", count: 20_000))
    let small = voice("small", "Small", guide: String(repeating: "s", count: 5_000))
    let on = SkillSelection(catalog: VoiceCatalog(voices: [big, small]), enabledIDs: [big.id, small.id])
    #expect(on.refusalForSave(of: small.id, name: "Small", scalars: 10_000) == nil, "exactly 30,000")
    #expect(on.refusalForSave(of: small.id, name: "Small", scalars: 10_001)
        == .tooLongTogether(scalars: 30_001, limit: 30_000))
    let off = SkillSelection(catalog: VoiceCatalog(voices: [big, small]), enabledIDs: [big.id])
    #expect(off.refusalForSave(of: small.id, name: "Small", scalars: 19_000) == nil, "off: only its own cap")
    #expect(off.refusalForSave(of: nil, name: "New", scalars: 20_000) == nil, "a new skill starts off")
    #expect(off.refusalForSave(of: nil, name: "New", scalars: 20_001)
        == .skillTooLong(name: "New", scalars: 20_001, limit: 20_000))
}

/// **Safety rule**: "review to update" is held to the same rule — the new
/// version of a skill on, in its place. Mutation: skip the check for an
/// update.
@Test func anUpdateOfASkillOnIsHeldToTheBudget() throws {
    let big = voice("big", "Big", guide: String(repeating: "b", count: 20_000))
    let small = voice("small", "Small", guide: "s")
    let on = SkillSelection(catalog: VoiceCatalog(voices: [big, small]), enabledIDs: [big.id, small.id])
    let newer = try VoiceDocument.parse(Data(VoiceDocument.render(
        name: "Small", summary: "", guide: String(repeating: "n", count: 10_001)
    ).utf8)).get()
    #expect(on.refusalForUpdate(of: small.id, to: newer) == .tooLongTogether(scalars: 30_001, limit: 30_000))
    let off = SkillSelection(catalog: VoiceCatalog(voices: [big, small]), enabledIDs: [big.id])
    #expect(off.refusalForUpdate(of: small.id, to: newer) == nil)
}

/// **Safety rule**: the migration of M5's one voice (`voice.active`) into
/// `skills.enabled` happens once — the key absent — and holds the voice to
/// the budget like any switch on. Mutations: migrate when the key is
/// present; skip the budget.
@Test func theVoiceMigratesOnceAndIsHeldToTheBudget() {
    let catalog = VoiceCatalog(voices: [work, casual])
    // Absent: the active voice is the first and only skill on.
    #expect(SkillMigration.enabled(stored: nil, legacyActive: work.id, catalog: catalog) == ([work.id], true))
    // `No voice`: none on, and the key written as `[]`.
    #expect(SkillMigration.enabled(stored: nil, legacyActive: nil, catalog: catalog) == ([], true))
    // Present — `[]` included — it is the user's, and nothing migrates.
    #expect(SkillMigration.enabled(stored: [], legacyActive: work.id, catalog: catalog) == ([], false))
    #expect(SkillMigration.enabled(stored: [casual.id], legacyActive: work.id, catalog: catalog)
        == ([casual.id], false))
    // A voice whose file is missing is carried over, off until it is back.
    #expect(SkillMigration.enabled(stored: nil, legacyActive: team.id, catalog: catalog) == ([team.id], true))
    // Held to the budget: one the caps refuse stays off.
    #expect(SkillMigration.enabled(stored: nil, legacyActive: work.id, catalog: catalog,
                                   budget: SkillBudget(perSkill: 5, total: 100)) == ([], true))
}

// MARK: - The importer's gate

private func candidate(_ name: String, text: String) -> SkillCandidate {
    let file = SkillFile(path: "/h/.agents/skills/\(name)/SKILL.md", bytes: Data(text.utf8), otherEntries: 0)
    return SkillCandidate(folderName: name, listedPath: file.path, root: .agentsSkills, state: .inside(file))
}

@MainActor
@Test func onlyThePreviewedSkillCanBeImported() throws {
    let good = candidate("good", text: "---\nname: Good\n---\nWrite well.\n")
    #expect(VoiceRules.importable(good, previewedID: nil) == nil, "not previewed yet")
    #expect(VoiceRules.importable(good, previewedID: "/elsewhere") == nil, "another one is on screen")
    #expect(VoiceRules.importable(good, previewedID: good.id) != nil)
    let bad = candidate("bad", text: "---\nname: [bad]\n---\nBody\n")
    #expect(VoiceRules.importable(bad, previewedID: bad.id) == nil, "it does not parse")
    let outside = SkillCandidate(folderName: "o", listedPath: "/h/.claude/skills/o/SKILL.md", root: .claudeSkills,
                                 state: .outside(path: "/x/o/SKILL.md"))
    #expect(VoiceRules.importable(outside, previewedID: outside.id) == nil, "never read")
    // Shown once: a skill imported already, or changed upstream, is never
    // imported a second time — the change is an update.
    let id = try #require(VoiceID("good"))
    #expect(VoiceRules.importable(good, previewedID: good.id, upstream: .imported(id)) == nil)
    #expect(VoiceRules.importable(good, previewedID: good.id, upstream: .changed(id)) == nil)
}

/// Update writes only a skill changed upstream, only once its new bytes are
/// the preview on screen — never followed on its own. Mutation: let Update
/// write an unpreviewed candidate.
@MainActor
@Test func onlyAPreviewedChangeCanBeUpdated() throws {
    let changed = candidate("mail", text: "---\nname: Mail\n---\nNow warmer.\n")
    let id = try #require(VoiceID("mail"))
    #expect(VoiceRules.updatable(changed, previewedID: nil, upstream: .changed(id)) == nil, "not previewed")
    #expect(VoiceRules.updatable(changed, previewedID: changed.id, upstream: .imported(id)) == nil, "unchanged")
    #expect(VoiceRules.updatable(changed, previewedID: changed.id, upstream: .new) == nil, "never imported")
    #expect(VoiceRules.updatable(changed, previewedID: changed.id, upstream: .changed(id))?.replacing == id)
}
