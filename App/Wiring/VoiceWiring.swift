//  VoiceWiring.swift — the user's skills in the popover and the engines
//  (M5 lane B's voices; M9 lane S's skills, PLAN §3.5).
//
//  The holder `Coordinator` reaches the skills through: the snapshot a turn
//  carries, the names and the `No skills` the context line shows, the
//  in-panel skills list, and Settings › Skills. The skills themselves are
//  `VoiceLibrary`'s; what a switch, a move or a reload does is `VoiceRules`
//  [UI], which this runs as its host.
//
//  **The skills a turn carries are the request's own.**
//  `activeSkillsSnapshot()` is read once, when `Coordinator+Request`
//  assembles the turn's inputs, and `PromptBuilder` builds the turn's system
//  prompt from that snapshot alone. What the engines are told to *warm* with
//  (`preferSystemPrompt`) is a latency matter only: each engine runs a turn
//  on its request's system prompt and changes a warm process or thread that
//  has another — a rewritten `system.md` and `/clear` on Claude
//  (`aNewSystemPromptClearsWithoutRespawning`), a new thread on Codex
//  (`sessionLevelFields`). So a preference that lands after a warm costs the
//  first turn that change, and never puts the wrong skills into a turn
//  (`aTurnCarriesTheVoiceItWasAssembledWith` [Core],
//  `aLatePreferenceStillRunsTheTurnOnItsOwnSystemPrompt` [Engines]).
//
//  The preference is stored synchronously in the registry, which hands it to
//  the engine right before each warm (`EngineRegistry.warmCurrent`): the
//  launch's preference, set here before `AppDelegate` asks for the first
//  warm, is that warm process's, and after two quick switches the next warm
//  carries the second. The type and the file keep M5's name.

import Foundation
import GlintCore
import GlintUI
import os

@MainActor
final class VoiceWiring: VoiceRulesHost {
    weak var host: Coordinator?

    /// The skills, owned here; Settings › Skills is handed it
    /// (`LibrarySettings`).
    let library = VoiceLibrary()
    private let log = Logger(subsystem: "com.iskareth.glint", category: "voices")

    /// Loads the skills at launch (`AppDelegate`, before the first warm):
    /// the catalogue, the skills on — M5's voice migrated into them once —
    /// the warm system prompt — without app hints, since the warm process
    /// knows no app — and whether the context line has a skills control.
    func launch() {
        library.reload()
        library.onChange = { [weak self] transition in self?.catalogChanged(transition) }
        library.activate = { [weak self] id in self?.setFromWindow(id, on: true) ?? .unchanged }
        library.switchSkill = { [weak self] id, on in self?.setFromWindow(id, on: on) ?? .unchanged }
        library.moveSkill = { [weak self] id, offset in self?.moveFromWindow(id, by: offset) }
        preferWarmPrompt(for: library.enabledSkills)
        host?.session.voicesExist = library.skillsExist
    }

    /// The skills on, in the user's order, taken once when a turn is
    /// assembled and never read again after an `await` (DESIGN decision L7).
    /// A value: the turn keeps the skills it was assembled with whatever is
    /// switched after.
    func activeSkillsSnapshot() -> [Skill] {
        library.enabledSkills
    }

    /// What the skills control says: the names of the skills on, in order.
    var activeSkillNames: [String] { activeSkillsSnapshot().map(\.name) }

    /// The files of skills on that no longer load — which a first turn is
    /// refused for, never sent without (`SessionRules.refusal`).
    var unloadableSkillFiles: [String] { library.selection.unloadable.map(\.fileName) }

    /// Whether any skill exists, so the control shows `No skills`.
    var voicesExist: Bool { library.skillsExist }

    /// The skills control was activated — or an error row's `Choose
    /// skills`: the skills list, drawn in the panel — not while a turn
    /// streams (`VoiceRules.mayOpenList`).
    func openList() {
        guard let session = host?.session else { return }
        VoiceRules.openList(session: session, selection: library.selection)
    }

    /// A skill's row was chosen in the list, by id: it switches, and the
    /// list stays open.
    func pick(_ id: String) {
        guard let session = host?.session else { return }
        VoiceRules.pick(rowID: id, session: session, selection: library.selection, host: self)
    }

    // MARK: - Settings' changes

    /// A switch in Settings › Skills, or a skill made on onboarding's Your
    /// skills: the same change as a switch in the list — refused over the
    /// budget, said in the pane (`VoicesPaneController`).
    @discardableResult
    func setFromWindow(_ id: VoiceID, on: Bool) -> VoiceRules.Pick {
        guard let session = host?.session else { return .unchanged }
        return VoiceRules.set(id, on: on, selection: library.selection, session: session, host: self)
    }

    /// `↑` / `↓` in Settings › Skills: the order is what turns carry.
    func moveFromWindow(_ id: VoiceID, by offset: Int) {
        guard let session = host?.session else { return }
        VoiceRules.move(id, by: offset, selection: library.selection, session: session, host: self)
    }

    /// The folder was read again after a save, an import, an update, a
    /// removal or a Reload.
    private func catalogChanged(_ transition: SkillTransition) {
        guard let session = host?.session else { return }
        VoiceRules.catalogChanged(previous: transition.previous, now: transition.now,
                                  skillsExist: library.skillsExist, session: session, host: self)
    }

    // MARK: - VoiceRulesHost

    func persistEnabledSkills(_ ids: [VoiceID]) {
        library.setEnabled(ids)
    }

    func conversationSettingsChanged() {
        host?.conversationSettingsChanged()
    }

    func preferWarmPrompt(for skills: [Skill]) {
        guard let registry = host?.registry else { return }
        registry.preferSystemPrompt(PromptBuilder.systemPrompt(skills: skills))
        // Read against the registry's `warming …` line and the engine's own
        // `spawned …` line (OWNER-CHECKS item 71).
        log.notice("warm system prompt preferred: skills \(skills.count, privacy: .public)")
    }

    /// What's sent names the skills; recomputed only while a popover session
    /// is open — the next one computes its own when it opens.
    func refreshDisclosure() {
        guard let host, !host.isIdle else { return }
        host.refreshDisclosure()
    }
}
