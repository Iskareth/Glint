//  VoicesPaneController.swift — what Settings › Skills and onboarding's Your
//  skills do (M5 lane B's Voices window, brought into the companion window in
//  M6a, D27; M9 lane S's skills; DESIGN decision L16).
//
//  No window of its own: the pane and the step are drawn by the companion
//  window (`LibrarySettings` hands them `state` and this controller), and
//  every question about unsaved changes or a removal is asked inside it
//  (`VoiceLeaveRules`, D32). It runs what the user asks for against
//  `VoiceLibrary` and `SkillScanner` [Core] and puts the result in
//  `LibraryState` [UI]; the views and the rules are GlintUI's.
//
//  The importer scans when it opens and on Rescan — there is no watcher —
//  off the main thread, and only `~/.claude` and `~/.agents`
//  (`SkillScanner`). What it imports is the bytes its preview showed; what a
//  rescan says of a skill imported before — unchanged, or changed upstream —
//  is `SkillUpstream`'s, and an update is written only on `Update`, from the
//  preview on screen. Nothing follows a source on its own.

import Foundation
import GlintCore
import GlintUI
import os

@MainActor
final class VoicesPaneController: VoicePaneActions {
    private let log = Logger(subsystem: "com.iskareth.glint", category: "voices")
    private let library: VoiceLibrary
    /// What the pane and the step show.
    let state = LibraryState()
    private var scanTask: Task<Void, Never>?
    private let scanner = SkillScanner(home: FileManager.default.homeDirectoryForCurrentUser)

    init(library: VoiceLibrary) {
        self.library = library
    }

    // MARK: - The section's

    /// The catalogue as Glint last read it, and the skills on — which a
    /// switch in the popover may have changed since the pane last showed it.
    func refresh() {
        state.voices.show(library.catalog, enabled: library.enabledIDs)
    }

    /// Onboarding's `Import a skill…` or `Write one…`: the importer or a new
    /// skill, asking first over unsaved changes, as `New` does.
    func start(_ start: VoicesWindowState.Start) {
        refresh()
        if case let .run(choice) = state.voices.opening(start) { choice.run(on: self) }
    }

    /// The skills left the screen: the scan stops, and the next visit starts
    /// at the list (`LibraryVisit`).
    func reset() {
        stopScan()
        state.reset()
    }

    /// The window's question was answered with its discard.
    func discardChanges() {
        state.discardChanges()
    }

    // MARK: - VoicePaneActions

    func newVoice() {
        closeImporter()
        state.voices.message = nil
        state.voices.selectedID = nil
        state.voices.editor = VoiceEditorModel()
    }

    func select(_ id: VoiceID) {
        guard let voice = library.catalog.voice(id) else { return }
        closeImporter()
        state.voices.message = nil
        state.voices.selectedID = id
        state.voices.editor = VoiceEditorModel(voice: voice)
    }

    func save(in place: LibraryPlace) {
        guard let editor = state.voices.editor, editor.canSave else { return }
        do {
            let id = try library.save(name: editor.name, summary: editor.summary, guide: editor.guide,
                                      as: editor.voiceID)
            refresh()
            if let saved = library.catalog.voice(id) { editor.didSave(saved) }
            state.voices.selectedID = id
            state.voices.message = nil
            made(id, in: place)
        } catch let refused as SkillBudgetRefused {
            state.voices.message = Copy.Skills.saveRefused(refused.refusal)
            log.notice("skill not saved: over the budget")
        } catch let error as VoiceStoreError {
            state.voices.message = Copy.Voices.storeError(error)
            log.error("skill not saved: \(String(describing: error), privacy: .private)")
        } catch {
            state.voices.message = Copy.Voices.storeError(.file(.system(path: "", call: "save", errno: 0)))
        }
    }

    /// A skill's switch: on, refused over the budget with a sentence under
    /// the list, or off.
    func setOn(_ id: VoiceID, _ on: Bool) {
        let pick = library.switchSkill?(id, on) ?? .unchanged
        refresh()
        if case let .overBudget(refusal) = pick {
            state.voices.message = Copy.Skills.paneRefused(refusal)
        } else {
            state.voices.message = nil
        }
    }

    func move(_ id: VoiceID, by offset: Int) {
        library.moveSkill?(id, offset)
        state.voices.message = nil
        refresh()
    }

    func remove(_ id: VoiceID) {
        do {
            try library.remove(id)
            if state.voices.selectedID == id {
                state.voices.selectedID = nil
                state.voices.editor = nil
            }
            state.voices.message = nil
        } catch let error as VoiceStoreError {
            state.voices.message = Copy.Voices.storeError(error)
            log.error("skill not removed: \(String(describing: error), privacy: .private)")
        } catch {
            state.voices.message = Copy.Voices.storeError(.trashFailed(""))
        }
        refresh()
    }

    /// Reads the folder again — the one way a change made in another editor
    /// reaches Glint (`VoicesWindowState.showReloaded`).
    func reload() {
        library.reload()
        state.voices.showReloaded(library.catalog, enabled: library.enabledIDs)
    }

    /// The importer in the editor's place: `choose` has asked about any
    /// unsaved changes already, so the editor goes.
    func openImporter() {
        state.voices.editor = nil
        state.voices.selectedID = nil
        state.voices.message = nil
        state.voices.importer = VoiceImportState()
        scan()
    }

    func rescan() {
        state.voices.importer?.isScanning = true
        state.voices.importer?.message = nil
        scan()
    }

    /// Reads a skill the scan left outside the skill folders, because the
    /// user asked for it.
    func readOutside(_ candidateID: String) {
        guard let importer = state.voices.importer,
              let candidate = importer.candidates.first(where: { $0.id == candidateID }),
              case let .outside(path) = candidate.state
        else { return }
        let scanner = scanner
        let library = library
        let folderName = candidate.folderName
        Task {
            let result = await Task.detached { scanner.readOutside(path, folderName: folderName) }.value
            var read = candidate
            switch result {
            case let .success(file): read.state = .inside(file)
            case let .failure(reason): read.state = .unreadable(reason)
            }
            importer.replace(read, upstream: SkillUpstream.of(read, sources: library.sources,
                                                              catalog: library.catalog, scanner: scanner))
        }
    }

    func importSelected(in place: LibraryPlace) {
        guard let importer = state.voices.importer, let skill = importer.importable else { return }
        let source = importer.selected.flatMap { SkillSource(candidate: $0, scanner: scanner) }
        do {
            let id = try library.importSkill(skill, from: source)
            closeImporter()
            refresh()
            made(id, in: place)
        } catch let error as VoiceStoreError {
            importer.message = Copy.Voices.storeError(error)
            log.error("skill not imported: \(String(describing: error), privacy: .private)")
        } catch {
            importer.message = Copy.Voices.storeError(.file(.system(path: "", call: "import", errno: 0)))
        }
    }

    /// `Update`: the previewed new bytes over Glint's copy — refused over the
    /// budget when the skill is on — then the importer scans again, so the
    /// skill reads as imported.
    func updateSelected() {
        guard let importer = state.voices.importer, let update = importer.updatable else { return }
        let source = importer.selected.flatMap { SkillSource(candidate: $0, scanner: scanner) }
        do {
            try library.update(update.replacing, with: update.file, from: source)
            importer.closePreview()
            refresh()
            rescan()
        } catch let refused as SkillBudgetRefused {
            importer.message = Copy.Skills.saveRefused(refused.refusal)
            log.notice("skill not updated: over the budget")
        } catch let error as VoiceStoreError {
            importer.message = Copy.Voices.storeError(error)
            log.error("skill not updated: \(String(describing: error), privacy: .private)")
        } catch {
            importer.message = Copy.Voices.storeError(.file(.system(path: "", call: "update", errno: 0)))
        }
    }

    func closeImporter() {
        stopScan()
        state.voices.importer = nil
    }

    func closeEditor() {
        state.voices.editor = nil
        state.voices.selectedID = nil
        state.voices.message = nil
    }

    // MARK: - Plumbing

    /// What follows a Save or an Import (`LibraryPlace.afterMaking`): the
    /// pane shows the skill's editor; onboarding's step turns it on — or
    /// says why the budget would not — and goes back to its buttons, which
    /// say so.
    private func made(_ id: VoiceID, in place: LibraryPlace) {
        switch place.afterMaking(id) {
        case let .editor(id):
            if state.voices.editor?.voiceID != id { select(id) }
        case let .useAndReturn(id):
            let pick = library.activate?(id) ?? .unchanged
            closeEditor()
            refresh()
            if case let .overBudget(refusal) = pick { state.voices.message = Copy.Skills.paneRefused(refusal) }
        }
    }

    private func stopScan() {
        scanTask?.cancel()
        scanTask = nil
    }

    /// One scan at a time, off the main thread; a newer one replaces an
    /// older one's result. What it says of each skill against what Glint has
    /// imported is worked out here, on the main actor, from the record and
    /// the catalogue — reading nothing.
    private func scan() {
        scanTask?.cancel()
        let scanner = scanner
        scanTask = Task { [weak self] in
            let started = ContinuousClock.now
            let scan = await Task.detached { scanner.scan() }.value
            guard !Task.isCancelled, let self, let importer = state.voices.importer else { return }
            let sources = library.sources
            let catalog = library.catalog
            var upstream: [String: SkillUpstream] = [:]
            for candidate in scan.candidates {
                let status = SkillUpstream.of(candidate, sources: sources, catalog: catalog, scanner: scanner)
                if status != .new { upstream[candidate.id] = status }
            }
            importer.show(scan.candidates, skippedRoots: scan.skippedRoots.map(scanner.displayPath),
                          upstream: upstream)
            log.notice("""
            skills scanned: \(scan.candidates.count, privacy: .public) found, \
            \(upstream.count, privacy: .public) imported before, \
            \(scan.skippedRoots.count, privacy: .public) roots skipped, in \
            \(String(describing: ContinuousClock.now - started), privacy: .public)
            """)
        }
    }
}
