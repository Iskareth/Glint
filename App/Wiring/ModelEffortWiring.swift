//  ModelEffortWiring.swift — the model & effort list behind the sliders icon
//  (M10a lane P2; DESIGN decisions 320, 321).
//
//  The list is `ModelEffortList` [UI]: its first line says what a typed ⏎
//  sends, as the popover says it (`SessionModel.sendDisclosure`), then the
//  selected engine's models, its effort and the skills. This holder only
//  fills it from the registry and the skills, and runs what a pick means:
//  a model or an effort goes to the registry — remembered, and applied from
//  the next conversation (`EngineRegistry.chooseEffort`, `Engine
//  .preferEffort`) — a skill switches as the skills list's rows did
//  (`VoiceRules`), and `What's sent` opens the full list in its place.

import Foundation
import GlintCore
import GlintUI
import os

@MainActor
final class ModelEffortWiring {
    weak var host: Coordinator?

    private let log = Logger(subsystem: "com.iskareth.glint", category: "model-effort")

    /// The sliders icon was pressed: the list, in the panel — where the
    /// icons are drawn and a turn can be asked for, never over one
    /// streaming, whose effort and skills are already sent.
    ///
    /// `focusingSkills`: an error row's `Choose skills` — the skills control's
    /// job before M10a — opens it on the Skills section's first row.
    func openList(focusingSkills: Bool = false) {
        guard let host, Self.mayOpen(host.session.state) else { return }
        var list = ModelEffortList.list(inputs())
        if focusingSkills, let first = ModelEffortList.firstSkillRow(in: list) { list.focus(index: first) }
        host.session.openList(list)
        // The models load lazily (`EngineChoice.loadsModels`): the list
        // shows the offer once it is known, on the row it was on.
        let selected = host.registry.selected
        guard host.registry.availableModels[selected] == nil else { return }
        Task { @MainActor [weak self] in
            await self?.host?.registry.loadModels(for: selected)
            self?.redraw()
        }
    }

    /// A row of the list was chosen, by id (`ModelEffortList.pick`).
    func pick(_ rowID: String) {
        guard let host, let list = host.session.list, list.kind == .modelEffort else { return }
        let registry = host.registry
        switch ModelEffortList.pick(rowID: rowID) {
        case let .model(model):
            registry.chooseModel(model, for: registry.selected)
            log.notice("model chosen in the list")
            redraw(focusing: rowID)
            host.refreshDisclosure()
        case let .effort(effort):
            registry.chooseEffort(effort, for: registry.selected)
            log.notice("effort chosen in the list: \(effort.rawValue, privacy: .public)")
            redraw(focusing: rowID)
        case let .skill(id):
            // Redrawn in place by the skills' own rules (`VoiceRules`).
            host.voices.pick(id)
        case .whatsSent:
            host.context.showWhatsSent()
        case .nothing:
            break
        }
    }

    /// The open list again, as things are now, the keyboard where it was.
    private func redraw(focusing rowID: String? = nil) {
        guard let session = host?.session, let open = session.list, open.kind == .modelEffort else { return }
        session.list = ModelEffortList.list(inputs(), focusedRowID: rowID ?? open.focusedRow?.id)
    }

    private func inputs() -> ModelEffortList.Inputs {
        guard let host else {
            return .init(disclosure: nil, models: [], checkedModel: nil, effort: .low, skills: nil)
        }
        let registry = host.registry
        let selected = registry.selected
        return ModelEffortList.Inputs(
            disclosure: host.session.sendDisclosure,
            models: registry.availableModels[selected] ?? [],
            checkedModel: registry.checkedModel(for: selected),
            effort: registry.effort(for: selected),
            skills: host.voices.voicesExist || !host.voices.unloadableSkillFiles.isEmpty
                ? host.voices.library.selection : nil
        )
    }

    /// Where the list may open: where the icons are drawn (`SessionModel
    /// .icons`).
    static func mayOpen(_ state: PopoverState) -> Bool {
        state == .prompt || state == .result || state == .error
    }
}
