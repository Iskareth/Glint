//  VoicesWindowState.swift — what Settings › Skills and onboarding's Your skills
//  show of the voices (M5 lane B's Voices window, brought into the companion
//  window in M6a, D27; DESIGN decision L16).
//
//  Data only: the App's pane controller (`VoicesPaneController`) reads the
//  voices folder and the skill folders (`VoiceStore`, `SkillScanner` [Core])
//  and puts what it found here; the views draw it and report what the user
//  did through `VoicePaneActions`. The rules are values, so a test holds them
//  and the App and the views only apply them (CLAUDE.md pattern 2): unsaved
//  changes asked about before a choice — another voice, New, the importer,
//  `‹ Voices`, onboarding's start (`choose`, through `VoiceLeaveRules`) — and
//  an editor with none following the file on Reload, here; which of the
//  pane's screens is on show and the questions over it (`LibraryState`), the
//  editor's (`VoiceEditorModel`), the list order and the importer's order
//  (`VoiceMenu`) and what an Import may write (`VoiceRules.importable`) —
//  elsewhere. The name is M5's: `AppModel.openVoices` [App] names `Start`.

import Foundation
import GlintCore
import Observation

/// What the user did in Settings › Skills or onboarding's Your skills. The
/// App's pane controller does it.
@MainActor
public protocol VoicePaneActions: AnyObject {
    func newVoice()
    func select(_ id: VoiceID)
    /// `Save`; `place` says what follows it (`LibraryPlace.afterMaking`).
    func save(in place: LibraryPlace)
    /// A skill's switch (M9): on — last in the order, refused over the
    /// budget with a sentence — or off.
    func setOn(_ id: VoiceID, _ on: Bool)
    /// A skill on, one place earlier (−1) or later (+1) in the order.
    func move(_ id: VoiceID, by offset: Int)
    func remove(_ id: VoiceID)
    func reload()
    func openImporter()
    func rescan()
    /// The user asked for a skill outside the skill folders to be read.
    func readOutside(_ candidateID: String)
    /// `Import`; `place` says what follows it (`LibraryPlace.afterMaking`).
    func importSelected(in place: LibraryPlace)
    /// `Update` on a skill changed upstream (M9): its new bytes, as the
    /// preview shows them, over Glint's copy.
    func updateSelected()
    func closeImporter()
    /// `‹ Your skills` from the editor, once nothing unsaved is left in it.
    func closeEditor()
}

@MainActor
@Observable
public final class VoicesWindowState {
    /// The skills, by name (`VoiceMenu.sorted`).
    public private(set) var voices: [Voice] = []
    public private(set) var problems: [VoiceProblem] = []
    public private(set) var folderProblem: OwnerOnlyFileError?
    /// The skills on, in the user's order (M9). An id may name a skill the
    /// folder no longer holds: kept, and shown nowhere.
    public var enabledIDs: [VoiceID] = []
    /// The voice the editor holds; `nil` with an editor is a new voice.
    public var selectedID: VoiceID?
    public var editor: VoiceEditorModel?
    /// The last thing that did not happen — a save, an import, a removal —
    /// in one sentence; cleared by the next action.
    public var message: String?
    /// What the user chose — another voice, New, the importer or `‹ Voices`
    /// — while the editor held unsaved changes: the pane asks before
    /// discarding them.
    public var pendingChoice: PendingChoice?

    public enum PendingChoice: Equatable, Sendable {
        /// Another voice's editor.
        case voice(VoiceID)
        /// A new voice's editor.
        case newVoice
        /// The importer, in place of the editor.
        case importer
        /// `‹ Voices`: back to the list, the editor and the importer closed.
        case list
    }

    /// Where onboarding's buttons open the voices: `Import from a skill…` on
    /// the importer, `Write one…` on a new voice. Settings › Skills opened
    /// from anywhere else — the popover's voice list, the rail — names none.
    public enum Start: Equatable, Sendable {
        case importer, newVoice
    }

    /// What opening the voices does first.
    public enum Opening: Equatable, Sendable {
        case run(PendingChoice)
        /// Nothing — the pane stays as it is, or asks before discarding the
        /// editor's changes (`pendingChoice`).
        case nothing
    }

    /// The voice the pane is asking to move to the Trash.
    public var confirmingRemoval: Voice?
    /// The importer, while it is open: in place of the list in Settings ›
    /// Voice, under the buttons on onboarding's step.
    public var importer: VoiceImportState?

    public init() {}

    /// The catalogue as last read. A selected voice whose file is gone
    /// leaves the editor — unless it holds unsaved changes, which stay as a
    /// new voice (`VoiceEditorModel.detach`): nothing the user typed is
    /// dropped without asking.
    public func show(_ catalog: VoiceCatalog, enabled: [VoiceID]) {
        voices = VoiceMenu.sorted(catalog.voices)
        problems = catalog.problems
        folderProblem = catalog.folderProblem
        enabledIDs = enabled
        if let selectedID, catalog.voice(selectedID) == nil {
            self.selectedID = nil
            if let editor, editor.isDirty {
                editor.detach()
            } else {
                editor = nil
            }
        }
    }

    /// The catalogue read again on Reload, the one way a change made in
    /// another editor reaches Glint: an editor with no unsaved changes
    /// follows its file; one with changes keeps them, and a Save writes them
    /// over the file.
    public func showReloaded(_ catalog: VoiceCatalog, enabled: [VoiceID]) {
        show(catalog, enabled: enabled)
        guard let current = editor, !current.isDirty, let id = current.voiceID,
              let voice = catalog.voice(id) else { return }
        editor = VoiceEditorModel(voice: voice)
    }

    // MARK: - Unsaved changes

    /// Another voice, New, the importer or `‹ Voices`: returned to run now —
    /// or, while the editor holds unsaved changes, kept in `pendingChoice`
    /// for the pane to ask about (`VoiceLeaveRules`), and `nil` returned.
    /// The voice already in the editor is no choice at all.
    public func choose(_ choice: PendingChoice) -> PendingChoice? {
        if case let .voice(id) = choice, id == selectedID, editor != nil { return nil }
        guard leavingAsks == nil else {
            pendingChoice = choice
            return nil
        }
        return choice
    }

    /// The user agreed to discard the changes: the choice that waited, to
    /// run now.
    public func discardConfirmed() -> PendingChoice? {
        defer { pendingChoice = nil }
        return pendingChoice
    }

    /// Whether leaving the editor — for another pane or step, closing the
    /// window, or any choice above — must ask first.
    public var closeNeedsConfirmation: Bool { editor?.isDirty == true }

    /// What leaving the editor asks now, or nil (`VoiceLeaveRules`).
    public var leavingAsks: LeaveConfirmation? {
        VoiceLeaveRules.confirmation(isDirty: closeNeedsConfirmation, name: editor?.name ?? "")
    }

    /// What opening the voices does: onboarding's start — the importer, or
    /// `Write one…`, each asking first like New — or, opened from anywhere
    /// else, nothing: Settings › Skills shows what it showed.
    public func opening(_ start: Start?) -> Opening {
        switch start {
        case .importer:
            choose(.importer).map(Opening.run) ?? .nothing
        case .newVoice:
            choose(.newVoice).map(Opening.run) ?? .nothing
        case nil:
            .nothing
        }
    }

    public var selectedVoice: Voice? {
        selectedID.flatMap { id in voices.first { $0.id == id } }
    }

    /// The catalogue and the skills on, as the budget rules read them.
    public var selection: SkillSelection {
        SkillSelection(catalog: VoiceCatalog(voices: voices), enabledIDs: enabledIDs)
    }

    /// The skills on that the folder holds, in the user's order.
    public var enabledVoices: [Voice] { selection.enabled }

    /// The skills off, by name.
    public var offVoices: [Voice] { voices.filter { !enabledIDs.contains($0.id) } }

    /// The skills on whose file no longer loads, shown under the skills on
    /// with their switch, to be turned off (`SkillSelection.unloadable`).
    public var unloadable: [VoiceProblem] {
        SkillSelection(catalog: VoiceCatalog(voices: voices, problems: problems), enabledIDs: enabledIDs).unloadable
    }

    public func isOn(_ id: VoiceID) -> Bool { enabledIDs.contains(id) }

    /// The skills on, together, as the budget counts them: Settings ›
    /// Skills' readout.
    public var budgetLength: Int { SkillBudget.length(of: enabledVoices) }

    public var isOverBudget: Bool { budgetLength > SkillBudget.standard.total }

    /// What Save would break, said before it is pressed: the editor's skill
    /// is on, and with its new text the skills on would be over the budget
    /// (`SkillSelection.refusalForSave`). Nil when nothing would.
    public func budgetProblem(for editor: VoiceEditorModel) -> String? {
        selection.refusalForSave(of: editor.voiceID, name: editor.name, scalars: editor.guideLength)
            .map(Copy.Skills.saveRefused)
    }
}

extension VoicesWindowState.PendingChoice {
    /// Runs the choice: the editor of a voice or of a new one, the importer,
    /// or back to the list.
    @MainActor
    public func run(on actions: any VoicePaneActions) {
        switch self {
        case let .voice(id): actions.select(id)
        case .newVoice: actions.newVoice()
        case .importer: actions.openImporter()
        case .list:
            actions.closeEditor()
            actions.closeImporter()
        }
    }
}

/// The importer: the skills a scan found, then one skill's preview.
@MainActor
@Observable
public final class VoiceImportState: Identifiable {
    public nonisolated let id = UUID()
    public var isScanning = true
    /// In `VoiceMenu.importOrder`.
    public private(set) var candidates: [SkillCandidate] = []
    /// Roots not listed into, as `~/…` paths.
    public private(set) var skippedRoots: [String] = []
    /// The skill whose preview is on show, in place of the list.
    public var selectedID: String?
    /// The candidate whose full preview is on screen — set by the preview
    /// itself when it appears, and the only one an Import may write
    /// (`VoiceRules.importable`).
    public var previewedID: String?
    public var message: String?
    /// What the scan says of each candidate, by id (M9): imported already,
    /// changed upstream, or — absent — new. Said, never acted on.
    public private(set) var upstream: [String: SkillUpstream] = [:]

    public init() {}

    public func show(_ candidates: [SkillCandidate], skippedRoots: [String],
                     upstream: [String: SkillUpstream] = [:])
    {
        self.candidates = VoiceMenu.importOrder(candidates)
        self.skippedRoots = skippedRoots
        self.upstream = upstream
        isScanning = false
        if let selectedID, !self.candidates.contains(where: { $0.id == selectedID }) {
            self.selectedID = nil
            previewedID = nil
        }
    }

    /// An outside candidate the user had read, and what that read says of
    /// it against what Glint has imported.
    public func replace(_ candidate: SkillCandidate, upstream status: SkillUpstream = .new) {
        guard let index = candidates.firstIndex(where: { $0.id == candidate.id }) else { return }
        candidates[index] = candidate
        upstream[candidate.id] = status == .new ? nil : status
    }

    /// What the scan says of the candidate `id`.
    public func upstream(of id: String) -> SkillUpstream { upstream[id] ?? .new }

    /// A skill chosen from the list: its preview, in the list's place. What
    /// Import may write waits until that preview has been shown.
    public func choose(_ candidateID: String) {
        guard candidates.contains(where: { $0.id == candidateID }) else { return }
        selectedID = candidateID
        previewedID = nil
        message = nil
    }

    /// `‹ Skills`: back to the list; nothing is importable until a preview
    /// is shown again.
    public func closePreview() {
        selectedID = nil
        previewedID = nil
        message = nil
    }

    public var selected: SkillCandidate? {
        selectedID.flatMap { id in candidates.first { $0.id == id } }
    }

    /// What Import would write now: a new skill's previewed bytes — never a
    /// second copy of one imported already.
    public var importable: SkillFile? {
        VoiceRules.importable(selected, previewedID: previewedID, upstream: selectedUpstream)
    }

    /// What Update would write now, and over which skill: a skill changed
    /// upstream, once its new bytes are the preview on screen.
    public var updatable: (file: SkillFile, replacing: VoiceID)? {
        VoiceRules.updatable(selected, previewedID: previewedID, upstream: selectedUpstream)
    }

    /// What the scan says of the skill on show.
    public var selectedUpstream: SkillUpstream {
        selectedID.map(upstream(of:)) ?? .new
    }
}
