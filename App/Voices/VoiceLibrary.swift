//  VoiceLibrary.swift — the skills as this run of Glint knows them (M5 lane
//  B's voices; M9 lane S's skills).
//
//  One catalogue and the skills on, in order, shared by the popover's holder
//  (`VoiceWiring`), which owns it, and Settings › Skills with onboarding's
//  Your skills (`VoicesPaneController`), which `LibrarySettings` hands it. One
//  per process because there is one skills folder.
//
//  Nothing here decides anything — the rules are GlintUI's (`SkillSelection`,
//  `SkillMigration`, `VoiceRules`) and the file handling GlintCore's
//  (`VoiceStore`, `SkillSource`). The catalogue is read at launch, after each
//  of Glint's own writes and on Settings › Skills' Reload, and at no other
//  time: there is no watcher (PLAN §3.5, the owner's decision of 2026-10-07).
//
//  **The budget holds at every write** (owner, 2026-10-23): a save or an
//  update of a skill that is on is asked of `SkillSelection` before the
//  store writes anything, and refused with a sentence when the skills on
//  would be over 30,000 together (`refusalForSave`, `refusalForUpdate`); a
//  switch on is asked by `VoiceRules.set`; the migration by
//  `SkillMigration`; the turn by `PromptBuilder.skillsRefusal`.

import Foundation
import GlintCore
import GlintUI
import os

/// A write the skills' budget refused before anything was written.
struct SkillBudgetRefused: Error {
    let refusal: SkillBudgetRefusal
}

@MainActor
final class VoiceLibrary {
    private let store: VoiceStore
    private let preferences: VoicePreferences
    private let log = Logger(subsystem: "com.iskareth.glint", category: "voices")

    /// The folder as last read, and the skills on.
    private(set) var selection: SkillSelection

    /// Told after every read of the folder what became of the skills on
    /// (`VoiceWiring`, which runs `VoiceRules.catalogChanged`).
    var onChange: ((SkillTransition) -> Void)?
    /// Settings › Skills' switches and onboarding's Your skills: the same
    /// rule as a switch in the popover (`VoiceWiring`). `activate` turns one
    /// on, as the step does for a skill it made.
    var activate: ((VoiceID) -> VoiceRules.Pick)?
    var switchSkill: ((VoiceID, Bool) -> VoiceRules.Pick)?
    var moveSkill: ((VoiceID, Int) -> Void)?

    init() {
        // Simulated mode remembers no choice, as with the engine preferences
        // (`EnginePreferences.writes`); the skills themselves are the user's
        // files, written either way.
        let simulated = UserDefaults.standard.bool(forKey: EngineRegistry.simulatedEnginesKey)
        store = VoiceStore()
        preferences = VoicePreferences(writes: !simulated)
        selection = SkillSelection(enabledIDs: preferences.storedEnabled ?? [])
    }

    var catalog: VoiceCatalog { selection.catalog }
    /// The skills a turn snapshots now, in order.
    var enabledSkills: [Skill] { selection.enabled }
    var enabledIDs: [VoiceID] { selection.enabledIDs }
    var skillsExist: Bool { selection.skillsExist }
    /// Where each imported skill came from (`skills.sources`).
    var sources: [SkillID: SkillSource] { preferences.sources }

    /// Reads the folder again and says what became of the skills on. The
    /// first read of a launch with `skills.enabled` absent migrates M5's one
    /// voice into it, once (`SkillMigration`).
    func reload() {
        let fresh = store.load()
        if !migrated {
            // Once per process: in simulated mode nothing is written, and a
            // second migration would undo the switches made since.
            migrated = true
            let migration = SkillMigration.enabled(stored: preferences.storedEnabled,
                                                    legacyActive: preferences.storedActive, catalog: fresh)
            if migration.needsWrite {
                preferences.setEnabled(migration.ids)
                selection = SkillSelection(catalog: selection.catalog, enabledIDs: migration.ids)
                log.notice("skills migrated from the active voice: \(migration.ids.count, privacy: .public) on")
            }
        }
        report(selection.read(fresh))
    }

    /// The migration has run in this process.
    private var migrated = false

    /// Remembers the skills on, in order (`VoiceRulesHost.persistEnabledSkills`).
    func setEnabled(_ ids: [VoiceID]) {
        selection = SkillSelection(catalog: selection.catalog, enabledIDs: ids)
        preferences.setEnabled(ids)
    }

    /// Saves the editor's fields — refused, writing nothing, when the skill
    /// is on and its new text would put the skills on over the budget.
    @discardableResult
    func save(name: String, summary: String, guide: String, as id: VoiceID?) throws -> VoiceID {
        let length = VoiceLimits.guideLength(VoiceDocument.normalizedGuide(guide))
        if let refusal = selection.refusalForSave(of: id, name: name, scalars: length) {
            throw SkillBudgetRefused(refusal: refusal)
        }
        let saved = try store.save(name: name, summary: summary, guide: guide, as: id)
        reload()
        return saved
    }

    /// Imports the skill the user previewed — its bytes, verbatim — and
    /// records where it came from, so a rescan can say when it changes
    /// upstream. A new skill starts off.
    @discardableResult
    func importSkill(_ skill: SkillFile, from source: SkillSource?) throws -> VoiceID {
        let imported = try store.importSkill(skill)
        if let source {
            var sources = preferences.sources
            sources[imported] = source
            preferences.setSources(sources)
        }
        reload()
        return imported
    }

    /// "Review to update": the source's new bytes, as previewed, over the
    /// copy of `id` — refused, writing nothing, when the skill is on and the
    /// new version would put the skills on over the budget — and the
    /// source's new digest recorded.
    func update(_ id: VoiceID, with skill: SkillFile, from source: SkillSource?) throws {
        if case let .success(parsed) = skill.parsed, let refusal = selection.refusalForUpdate(of: id, to: parsed) {
            throw SkillBudgetRefused(refusal: refusal)
        }
        try store.replaceVerbatim(skill.bytes, of: id)
        if let source {
            var sources = preferences.sources
            sources[id] = source
            preferences.setSources(sources)
        }
        reload()
    }

    /// Moves the skill to the Trash; it is off, and its source forgotten.
    func remove(_ id: VoiceID) throws {
        try store.remove(id)
        let wasOn = selection.isOn(id)
        report(selection.removed(id, thenRead: store.load()))
        if wasOn { preferences.setEnabled(selection.enabledIDs) }
        var sources = preferences.sources
        if sources.removeValue(forKey: id) != nil { preferences.setSources(sources) }
    }

    private func report(_ transition: SkillTransition) {
        log.notice("""
        skills read: \(self.catalog.voices.count, privacy: .public) loaded, \
        \(self.catalog.problems.count, privacy: .public) not, folder refused: \
        \(self.catalog.folderProblem != nil, privacy: .public), on: \
        \(self.selection.enabled.count, privacy: .public), changed: \
        \(transition.previous != transition.now, privacy: .public)
        """)
        onChange?(transition)
    }
}
