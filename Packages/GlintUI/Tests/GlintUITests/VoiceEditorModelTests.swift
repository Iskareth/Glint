//  VoiceEditorModelTests.swift — the voice editor, judged by the parser it
//  writes for (lane B), and the rules Settings › Voice keeps for unsaved
//  changes (M5's Voices window, in the companion window since M6a, D27).

import AppKit
import Foundation
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

private func voice(_ id: String, _ name: String, guide: String = "Short sentences.") -> Voice {
    let data = Data(VoiceDocument.render(name: name, summary: "For mail", guide: guide).utf8)
    guard case let .success(parsed) = VoiceDocument.parse(data), let id = VoiceID(id) else {
        fatalError("test voice does not parse")
    }
    return parsed.makeVoice(id: id)
}

private let family = "👨‍👩‍👧‍👦"

/// The counter reads 20,001 exactly when the parser refuses: one count, on
/// the same normalisation, and an emoji of seven scalars counts seven.
@MainActor
@Test func counterAgreesWithParser() {
    let editor = VoiceEditorModel()
    editor.name = "Boundary"

    editor.guide = "\n\n" + String(repeating: "a", count: 19_993) + family + "\n\n  "
    #expect(editor.guideLength == 20_000)
    #expect(editor.counter == "20,000 / 20,000")
    #expect(!editor.isOverCap)
    #expect(editor.canSave)

    editor.guide = String(repeating: "a", count: 19_994) + family
    #expect(editor.guideLength == 20_001)
    #expect(editor.counter == "20,001 / 20,000")
    #expect(editor.isOverCap)
    #expect(editor.validation == .failure(.guideTooLong(scalars: 20_001)))
    #expect(!editor.canSave)
}

/// **Safety rule** (owner, 2026-10-23): the editor of a skill that is on
/// says, before Save is pressed, when its new text would put the skills on
/// over 30,000 together — and the pane offers no Save then. A skill off is
/// held only to its own cap. Mutation: judge the editor's skill as off.
@MainActor
@Test func theEditorOfASkillOnSaysWhenTheBudgetWouldBreak() {
    let big = voice("big", "Big", guide: String(repeating: "b", count: 20_000))
    let small = voice("small", "Small", guide: "Short.")
    let state = VoicesWindowState()
    state.show(VoiceCatalog(voices: [big, small]), enabled: [big.id, small.id])
    let editor = VoiceEditorModel(voice: small)
    editor.guide = String(repeating: "s", count: 10_000)
    #expect(state.budgetProblem(for: editor) == nil, "30,000 together, exactly")
    editor.guide += "s"
    #expect(state.budgetProblem(for: editor) == Copy.Skills.saveRefused(.tooLongTogether(scalars: 30_001,
                                                                                         limit: 30_000)))
    #expect(editor.canSave, "the parser has nothing against it: the budget is what stops it")
    state.show(VoiceCatalog(voices: [big, small]), enabled: [big.id])
    #expect(state.budgetProblem(for: editor) == nil, "off, it is held only to its own cap")
}

@MainActor
@Test func theStarterHasPLANsHeadingsAndCanBeSaved() {
    let editor = VoiceEditorModel()
    for heading in ["## Tone", "## Greetings and sign-offs", "## Sentence length", "## Vocabulary",
                    "## Context", "## Do and don't", "## Examples"]
    {
        #expect(editor.guide.contains(heading), "\(heading)")
    }
    #expect(editor.voiceID == nil)
    #expect(editor.isDirty, "a new voice is unsaved")
    #expect(editor.canSave)
}

@MainActor
@Test func anExistingVoiceIsCleanUntilEdited() {
    let editor = VoiceEditorModel(voice: voice("work", "Work"))
    #expect(!editor.isDirty)
    #expect(!editor.canSave, "nothing to save")
    editor.guide += " And warm."
    #expect(editor.isDirty)
    #expect(editor.canSave)
    let saved = voice("work", "Work", guide: editor.guide)
    editor.didSave(saved)
    #expect(!editor.isDirty)
    #expect(editor.voiceID == VoiceID("work"))
}

@MainActor
@Test func problemsAreTheParsersAndBlockTheSave() {
    let editor = VoiceEditorModel(voice: voice("work", "Work"))
    editor.name = "  "
    #expect(editor.problems == ["The skill has no name."])
    #expect(!editor.canSave)
    editor.name = "Work"
    editor.guide = "Looks fine\u{200B} but is not"
    #expect(editor.problems == ["The instructions hold a hidden character — text you can't see that a model would read."])
    #expect(!editor.canSave)
    editor.guide = "Fine."
    #expect(editor.problems.isEmpty)
}

@MainActor
@Test func whatSaveWritesIsWhatTheParserReads() {
    let editor = VoiceEditorModel()
    editor.name = "a: b # c"
    editor.summary = "Shown only here"
    editor.guide = "Say \"hi\".\n---\nThen stop."
    guard case let .success(parsed) = editor.validation else {
        Issue.record("refused")
        return
    }
    #expect(parsed.name == "a: b # c")
    #expect(parsed.guide == "Say \"hi\".\n---\nThen stop.")
}

// MARK: - The pane draws

@MainActor
private final class NoActions: VoicePaneActions {
    func newVoice() {}
    func select(_: VoiceID) {}
    func save(in _: LibraryPlace) {}
    func setOn(_: VoiceID, _: Bool) {}
    func move(_: VoiceID, by _: Int) {}
    func updateSelected() {}
    func remove(_: VoiceID) {}
    func reload() {}
    func openImporter() {}
    func rescan() {}
    func readOutside(_: String) {}
    func importSelected(in _: LibraryPlace) {}
    func closeImporter() {}
    func closeEditor() {}
}

/// Settings › Voice hosts its list and a voice's editor in the companion
/// window's 504 pt column (D27), where the Voices window was 720 wide.
@MainActor
@Test func theVoicePaneDrawsItsListAndEditor() {
    let state = VoicesWindowState()
    let work = voice("work", "Work")
    state.show(VoiceCatalog(voices: [work], problems: [VoiceProblem(fileName: "bad.md", reason: .badFileName)]),
               enabled: [work.id])
    let library = LibraryState(voices: state)
    for editing in [false, true] {
        if editing {
            state.selectedID = work.id
            state.editor = VoiceEditorModel(voice: work)
        }
        let host = NSHostingView(rootView: VoicePane(state: library, actions: NoActions()))
        host.frame = CGRect(x: 0, y: 0, width: Tokens.Obsidian.Content.width, height: 480)
        host.layoutSubtreeIfNeeded()
        // Drawn at all; that it fits the column it is offered is
        // `LibraryRenderTests.theVoicePaneFitsTheContentColumn`'s.
        #expect(host.fittingSize.width > 0, "editing: \(editing)")
    }
    #expect(library.mode == .editor(work.id))

    // A selected voice that a reload no longer finds leaves the editor.
    state.show(.empty, enabled: [])
    #expect(state.editor == nil && state.selectedID == nil)
}

// MARK: - The window's rules for unsaved changes

private let work = voice("work", "Work")
private let casual = voice("casual", "Casual")

/// A window with `work` in the editor, edited or not.
@MainActor
private func window(editing voice: Voice, dirty: Bool) -> VoicesWindowState {
    let state = VoicesWindowState()
    state.show(VoiceCatalog(voices: [voice, casual]), enabled: [])
    state.selectedID = voice.id
    state.editor = VoiceEditorModel(voice: voice)
    if dirty { state.editor?.guide += " And one more line." }
    return state
}

@MainActor
@Test func aChoiceWithUnsavedChangesWaitsForTheUser() {
    let clean = window(editing: work, dirty: false)
    #expect(clean.choose(.voice(casual.id)) == .voice(casual.id))
    #expect(clean.choose(.newVoice) == .newVoice)
    #expect(clean.pendingChoice == nil)

    let dirty = window(editing: work, dirty: true)
    #expect(dirty.choose(.voice(casual.id)) == nil, "nothing runs before the user answers")
    #expect(dirty.pendingChoice == .voice(casual.id))
    // Discard: the choice that waited runs, once.
    #expect(dirty.discardConfirmed() == .voice(casual.id))
    #expect(dirty.pendingChoice == nil)
    #expect(dirty.discardConfirmed() == nil)
    // New asks the same way.
    #expect(dirty.choose(.newVoice) == nil)
    #expect(dirty.pendingChoice == .newVoice)
}

@MainActor
@Test func theVoiceInTheEditorIsNoChoice() {
    let dirty = window(editing: work, dirty: true)
    #expect(dirty.choose(.voice(work.id)) == nil)
    #expect(dirty.pendingChoice == nil, "choosing the row already shown does not ask")
    let clean = window(editing: work, dirty: false)
    #expect(clean.choose(.voice(work.id)) == nil, "nor reloads the editor")
}

@MainActor
@Test func closingAsksOnlyWithUnsavedChanges() {
    #expect(!VoicesWindowState().closeNeedsConfirmation)
    #expect(!window(editing: work, dirty: false).closeNeedsConfirmation)
    #expect(window(editing: work, dirty: true).closeNeedsConfirmation)
    let fresh = VoicesWindowState()
    fresh.editor = VoiceEditorModel()
    #expect(fresh.closeNeedsConfirmation, "a new voice is unsaved until it is saved")
}

@MainActor
@Test func reloadMovesACleanEditorToTheFileAndKeepsUnsavedChanges() {
    let edited = voice("work", "Work", guide: "Edited in another app.")
    let clean = window(editing: work, dirty: false)
    clean.showReloaded(VoiceCatalog(voices: [edited, casual]), enabled: [])
    #expect(clean.editor?.guide == "Edited in another app.")
    #expect(clean.editor?.isDirty == false)

    let dirty = window(editing: work, dirty: true)
    let typed = dirty.editor?.guide
    dirty.showReloaded(VoiceCatalog(voices: [edited, casual]), enabled: [])
    #expect(dirty.editor?.guide == typed)
    #expect(dirty.editor?.voiceID == work.id)
    #expect(dirty.editor?.isDirty == true)
}

@MainActor
@Test func aVanishedFileKeepsUnsavedChangesAsANewVoice() {
    let dirty = window(editing: work, dirty: true)
    let typed = dirty.editor?.guide
    dirty.showReloaded(VoiceCatalog(voices: [casual]), enabled: [])
    #expect(dirty.editor?.guide == typed)
    #expect(dirty.editor?.voiceID == nil, "a Save writes a new file")
    #expect(dirty.editor?.isDirty == true)
    #expect(dirty.selectedID == nil)

    let clean = window(editing: work, dirty: false)
    clean.showReloaded(VoiceCatalog(voices: [casual]), enabled: [])
    #expect(clean.editor == nil && clean.selectedID == nil)
}

/// Onboarding's two buttons open the importer or a new voice; opened from
/// anywhere else, Settings › Voice shows what it showed — the list, not the
/// first voice's editor as the Voices window did.
@MainActor
@Test func openingFollowsOnboardingsStart() {
    let empty = VoicesWindowState()
    empty.show(VoiceCatalog(voices: [work]), enabled: [])
    #expect(empty.opening(nil) == .nothing, "the list, not the first voice")
    #expect(empty.opening(.importer) == .run(.importer))
    #expect(empty.opening(.newVoice) == .run(.newVoice))
    #expect(VoicesWindowState().opening(nil) == .nothing, "no voice to show")

    let clean = window(editing: work, dirty: false)
    #expect(clean.opening(nil) == .nothing, "the editor stays as it is")
    #expect(clean.opening(.newVoice) == .run(.newVoice))
    #expect(clean.opening(.importer) == .run(.importer))

    let dirty = window(editing: work, dirty: true)
    #expect(dirty.opening(.newVoice) == .nothing)
    #expect(dirty.pendingChoice == .newVoice, "Write one… asks like New")
    #expect(dirty.editor?.isDirty == true)
}

/// The importer takes the editor's place (D27) — no longer a sheet over it —
/// so opening it over unsaved changes asks first, as New does. Mutation:
/// open the importer without asking.
@MainActor
@Test func theImporterAsksOverUnsavedChanges() {
    let dirty = window(editing: work, dirty: true)
    #expect(dirty.opening(.importer) == .nothing)
    #expect(dirty.pendingChoice == .importer)
    #expect(dirty.discardConfirmed() == .importer, "the discard opens it")
    #expect(dirty.choose(.importer) == nil, "the pane's Import… asks the same")
}

/// Back in the list, the voice that was in the editor is a choice again.
@MainActor
@Test func theVoiceLastEditedOpensAgainFromTheList() {
    let clean = window(editing: work, dirty: false)
    clean.editor = nil
    #expect(clean.choose(.voice(work.id)) == .voice(work.id))
}
