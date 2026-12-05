//  VoiceLeaveRulesTests.swift — unsaved changes in Settings › Voice and on
//  onboarding's Your voice are never dropped without asking, and the asking
//  is inside the window (M6a lane L; D27, D32; DESIGN decision 98).
//
//  The window's departures — another pane, another step, the close button —
//  are run here through S2's real `CompanionRootModel.request`, asking
//  `LibraryState.confirmationBeforeLeaving()` directly; that App's
//  `LibrarySettings.confirmationBeforeLeaving` returns that question, and its
//  other hooks run the rules below, is read from the App files by
//  `NoVoiceAlertGrepTests.theWindowsHooksRunTheVoicesRules` (App has no test
//  target). The pane's own departures — `‹ Voices`, the step's choices,
//  `Remove` — run through `LibraryState`. Also here: which screen is on
//  show, what the section does when the route changes (`LibraryVisit`), and
//  what follows a Save or an Import (`LibraryPlace`).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private func voice(_ id: String, _ name: String) -> Voice {
    let data = Data(VoiceDocument.render(name: name, summary: "For mail", guide: "Short sentences.").utf8)
    guard case let .success(parsed) = VoiceDocument.parse(data), let id = VoiceID(id) else {
        fatalError("test voice does not parse")
    }
    return parsed.makeVoice(id: id)
}

private let work = voice("work", "Work")
private let casual = voice("casual", "Casual")

/// The voices with `work` in the editor, edited or not.
@MainActor
private func library(editing voice: Voice = work, dirty: Bool) -> LibraryState {
    let state = VoicesWindowState()
    state.show(VoiceCatalog(voices: [voice, casual]), enabled: [casual.id])
    state.selectedID = voice.id
    state.editor = VoiceEditorModel(voice: voice)
    if dirty { state.editor?.guide += " And one more line." }
    return LibraryState(voices: state)
}

private let discardWork = LeaveConfirmation(sentence: "Discard your changes to 'Work'?",
                                            keepTitle: "Keep editing", discardTitle: "Discard")

/// Every way the window leaves a voices route, as the window asks it.
private let windowDepartures: [(from: CompanionRoute, to: CompanionDestination, name: String)] = [
    (.settings(.skills), .route(.settings(.actions)), "a pane switch"),
    (.settings(.skills), .route(.onboarding(.welcome)), "Finish setting up…"),
    (.settings(.skills), .close, "closing the window"),
    (.onboarding(.voice), .route(.onboarding(.tryIt)), "Continue"),
    (.onboarding(.voice), .route(.onboarding(.hotkey)), "Back"),
    (.onboarding(.voice), .close, "closing the window from the step"),
]

/// What leaves the voices — the window's departures and the pane's
/// `‹ Voices` — asks before discarding unsaved changes, in the window, with
/// M5's words. Mutation: `VoiceLeaveRules.confirmation` never asks.
@MainActor
@Test func dirtyEditorAsksBeforeLeaving() {
    for departure in windowDepartures {
        let voices = library(dirty: true)
        let root = CompanionRootModel(route: departure.from)
        let went = root.request(departure.to, confirmation: { voices.confirmationBeforeLeaving() })
        #expect(went == nil, "\(departure.name) left without asking")
        #expect(root.pendingConfirmation == discardWork, "\(departure.name)")
        #expect(root.pendingDestination == departure.to, "\(departure.name)")
        #expect(voices.voices.editor?.isDirty == true, "\(departure.name) dropped the changes before the answer")
    }

    // ‹ Voices: the pane asks over itself, and stays on the editor meanwhile.
    let voices = library(dirty: true)
    #expect(voices.back() == nil, "‹ Voices left without asking")
    #expect(voices.question == discardWork)
    #expect(voices.mode == .editor(work.id))

    // The step's choices over the compact editor ask the same.
    let step = library(dirty: true)
    #expect(step.voices.opening(.importer) == .nothing)
    #expect(step.question == discardWork)
    step.keep()
    #expect(step.voices.opening(.newVoice) == .nothing)
    #expect(step.question == discardWork)

    // A new voice is unsaved until it is saved, whatever its text.
    let fresh = LibraryState()
    fresh.voices.editor = VoiceEditorModel()
    #expect(fresh.confirmationBeforeLeaving()?.sentence == "Discard your changes to 'My style'?")
}

/// An editor with nothing unsaved, the list and the importer leave quietly.
@MainActor
@Test func cleanEditorLeavesQuietly() {
    for departure in windowDepartures {
        let voices = library(dirty: false)
        let root = CompanionRootModel(route: departure.from)
        #expect(root.request(departure.to, confirmation: { voices.confirmationBeforeLeaving() }) == departure.to,
                "\(departure.name)")
        #expect(root.pendingConfirmation == nil, "\(departure.name)")
    }
    let clean = library(dirty: false)
    #expect(clean.back() == .list)
    #expect(clean.question == nil)

    let list = LibraryState()
    #expect(list.confirmationBeforeLeaving() == nil)
    list.voices.importer = VoiceImportState()
    #expect(list.confirmationBeforeLeaving() == nil, "the importer holds nothing unsaved")
    #expect(list.back() == .list)
}

/// The window's discard drops the edit and anything the pane was asking, so
/// the window can leave. Mutation: keep the editor.
@MainActor
@Test func theWindowsDiscardDropsTheEdit() {
    let voices = library(dirty: true)
    #expect(voices.back() == nil)
    voices.discardChanges()
    #expect(voices.voices.editor == nil)
    #expect(voices.mode == .list)
    #expect(voices.question == nil)
    #expect(voices.confirmationBeforeLeaving() == nil)
}

/// The pane's question: keep changes nothing; discard runs the choice that
/// waited, once. Mutation: `‹ Voices` runs without closing the importer.
@MainActor
@Test func thePanesDiscardRunsTheChoiceThatWaited() {
    let voices = library(dirty: true)
    #expect(voices.back() == nil)
    voices.keep()
    #expect(voices.question == nil)
    #expect(voices.mode == .editor(work.id), "keep stays")

    #expect(voices.back() == nil)
    let command = voices.discard()
    #expect(command == .run(.list))
    #expect(voices.question == nil)
    #expect(voices.discard() == nil, "once")

    let actions = RecordingActions()
    command?.run(on: actions)
    #expect(actions.calls == ["closeEditor", "closeImporter"])

    let others = RecordingActions()
    for choice in [VoicesWindowState.PendingChoice.voice(casual.id), .newVoice, .importer] {
        LibraryCommand.run(choice).run(on: others)
    }
    #expect(others.calls == ["select casual", "newVoice", "openImporter"])
}

/// `Remove` asks every time, edited or not, with M5's sentence and answers;
/// Cancel is the primary answer a stray ⏎ or Esc gives. Mutation: the
/// discard forgets the removal.
@MainActor
@Test func removeAsksEveryTimeWithTheTrashSentence() {
    let voices = library(dirty: false)
    voices.askToRemove()
    #expect(voices.question == LeaveConfirmation(
        sentence: "Move 'Work' to the Trash? Glint stops using it. You can put it back from the Trash.",
        keepTitle: "Cancel", discardTitle: "Move to Trash"
    ))
    voices.keep()
    #expect(voices.question == nil)
    #expect(voices.voices.editor != nil, "Cancel keeps the voice and its editor")

    voices.askToRemove()
    let command = voices.discard()
    #expect(command == .remove(work.id))
    #expect(voices.question == nil)
    let actions = RecordingActions()
    command?.run(on: actions)
    #expect(actions.calls == ["remove work"])

    let unsaved = LibraryState()
    unsaved.voices.editor = VoiceEditorModel()
    unsaved.askToRemove()
    #expect(unsaved.question == nil, "a voice never saved has nothing to remove")
}

/// The screen on show follows what is open: the importer over everything,
/// a skill's preview in the skills' place, then the editor, else the list.
/// Mutation: read the editor before the importer.
@MainActor
@Test func theScreenFollowsWhatIsOpen() {
    let voices = library(dirty: false)
    #expect(voices.mode == .editor(work.id))
    voices.voices.editor = VoiceEditorModel()
    #expect(voices.mode == .editor(nil))
    let importer = VoiceImportState()
    importer.show([SkillCandidate(folderName: "mail", listedPath: "/s/mail", root: .claudeSkills,
                                  state: .outside(path: "/elsewhere/mail"))],
                  skippedRoots: [])
    voices.voices.importer = importer
    #expect(voices.mode == .importer)
    importer.choose("/s/mail")
    #expect(voices.mode == .preview("/s/mail"))
    importer.previewedID = "/s/mail"
    voices.backToSkills()
    #expect(voices.mode == .importer)
    #expect(importer.previewedID == nil, "nothing is importable until a preview shows again")
    importer.choose("/nowhere")
    #expect(voices.mode == .importer, "a skill the scan did not find is no choice")
    voices.voices.importer = nil
    voices.voices.editor = nil
    #expect(voices.mode == .list)
}

/// Leaving the voices starts the next visit at the list; arriving shows the
/// catalogue as last read. Mutation: never reset.
@MainActor
@Test func leavingTheVoicesStartsTheNextVisitAtTheList() {
    typealias Change = LibraryVisit.Change
    let cases: [(CompanionRoute?, CompanionRoute?, Change)] = [
        (.settings(.skills), .settings(.actions), Change(resets: true, refreshes: false)),
        (.settings(.skills), nil, Change(resets: true, refreshes: false)),
        (.onboarding(.voice), .onboarding(.tryIt), Change(resets: true, refreshes: false)),
        (.settings(.general), .settings(.skills), Change(resets: false, refreshes: true)),
        (nil, .settings(.skills), Change(resets: false, refreshes: true)),
        (nil, .onboarding(.voice), Change(resets: false, refreshes: true)),
        (.onboarding(.voice), .settings(.skills), Change(resets: true, refreshes: true)),
        (.settings(.skills), .settings(.skills), Change(resets: false, refreshes: false)),
        (.settings(.actions), .settings(.apps), Change(resets: false, refreshes: false)),
        (nil, nil, Change(resets: false, refreshes: false)),
    ]
    for (from, to, expected) in cases {
        #expect(LibraryVisit.change(from: from, to: to) == expected, "\(String(describing: from)) → \(String(describing: to))")
    }
    #expect(CompanionRoute.all.filter(LibraryState.holdsVoices) == [.onboarding(.voice), .settings(.skills)])

    let voices = library(dirty: false)
    voices.voices.importer = VoiceImportState()
    voices.voices.message = "Glint couldn't write the voice."
    voices.askToRemove()
    voices.reset()
    #expect(voices.mode == .list)
    #expect(voices.question == nil)
    #expect(voices.voices.message == nil)
    #expect(voices.voices.voices.count == 2, "the catalogue stays")
}

/// What follows a Save or an Import: the pane opens the voice's editor; the
/// step makes it the one in use and says so. Mutation: the step opens the
/// editor.
@MainActor
@Test func whatFollowsMakingAVoice() {
    #expect(LibraryPlace.pane.afterMaking(work.id) == .editor(work.id))
    #expect(LibraryPlace.step.afterMaking(work.id) == .useAndReturn(work.id))
    #expect(!LibraryPlace.pane.isCompact)
    #expect(LibraryPlace.step.isCompact)

    let voices = library(dirty: false)
    #expect(voices.usingNames == ["Casual"])
    voices.voices.enabledIDs = []
    #expect(voices.usingNames.isEmpty)
}

@MainActor
private final class RecordingActions: VoicePaneActions {
    var calls: [String] = []
    func newVoice() { calls.append("newVoice") }
    func select(_ id: VoiceID) { calls.append("select \(id.rawValue)") }
    func save(in _: LibraryPlace) { calls.append("save") }
    func setOn(_ id: VoiceID, _ on: Bool) { calls.append("setOn \(id.rawValue) \(on)") }
    func move(_ id: VoiceID, by offset: Int) { calls.append("move \(id.rawValue) \(offset)") }
    func updateSelected() { calls.append("updateSelected") }
    func remove(_ id: VoiceID) { calls.append("remove \(id.rawValue)") }
    func reload() { calls.append("reload") }
    func openImporter() { calls.append("openImporter") }
    func rescan() { calls.append("rescan") }
    func readOutside(_: String) { calls.append("readOutside") }
    func importSelected(in _: LibraryPlace) { calls.append("importSelected") }
    func closeImporter() { calls.append("closeImporter") }
    func closeEditor() { calls.append("closeEditor") }
}
