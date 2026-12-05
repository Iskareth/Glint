//  ActionsWiring.swift — the chips and the actions behind them (M5 lane A1,
//  PLAN §3.4).
//
//  Holds `actions.json`'s store [Core]: loaded at launch and on `Reload
//  actions`, never watched, and keeping the last good set when a file is
//  refused (DESIGN decision L17). The popover's chips are made here from the
//  actions a mode offers (`ActionAvailability` [Core]), each saying where its
//  answer goes when it narrows the mode's own and which engine it runs on
//  when that is not the selected one (DESIGN §5, decision L23).
//
//  The actions a popover's chips were made from are kept for that session,
//  so a chip runs the action it showed — a Reload while the popover is open
//  changes the next popover, not a chip on screen — and ⌘R or `Try again`
//  repeats a chip on the pin it had. (M5's `+ context` refiltered the set;
//  it went with D1 in M10a, and an action naming `{context}` is never
//  offered.)
//
//  Every rule is a value in a package (`ActionsFile`, `ActionAvailability`,
//  `SessionRules.firstTurnRoute`, `EngineChoice.requestModel`,
//  `Copy.Actions`); this file runs them.

import AppKit
import Foundation
import GlintCore
import GlintUI
import Observation
import os

@MainActor
final class ActionsWiring {
    weak var host: Coordinator?

    private let store: ActionStore
    /// What Settings › Actions and the Inspector show of the actions; this
    /// holder is its only writer.
    let board = ActionsBoard()
    /// The popover's mode, and every action the file lists for it, in the
    /// file's order: the set this popover's chips are made from, whether or
    /// not the text around the selection goes with the turn.
    private var sessionMode: Mode = .read
    private var sessionActions: [Action] = []
    /// The same actions by id — a chip's, and the action a repeated turn ran.
    private var offered: [String: Action] = [:]
    private let log = Logger(subsystem: "com.iskareth.glint", category: "actions")

    init(store: ActionStore = ActionStore()) {
        self.store = store
        board.show(store.report)
    }

    /// Loads the actions at launch (`AppDelegate`).
    func launch() {
        reload()
    }

    /// `Reload actions`: the file again, or the set in effect kept with the
    /// file's problems named in the Inspector.
    func reload() {
        let report = store.load()
        board.show(report)
        // The auto opt-ins of actions no longer in effect go (M8).
        host?.act.actionsLoaded(Set(store.actions.map(\.id)))
        log.notice("""
        actions loaded: \(report.source.rawValue, privacy: .public), \(report.loaded, privacy: .public) in effect, \
        \(report.errors.count, privacy: .public) errors, \(report.warnings.count, privacy: .public) warnings
        """)
    }

    /// `Reveal actions file`: the file in Finder, written first — the
    /// defaults — when there is none. Opening Finder is the user's own
    /// request from Settings › Actions.
    func reveal() {
        do {
            let file = try store.reveal()
            board.show(store.report)
            NSWorkspace.shared.activateFileViewerSelecting([file])
        } catch {
            // A sentence with no path in it (`Copy.Actions.revealFailed`).
            let reason = Copy.Actions.revealFailed(error)
            board.revealFailed(reason)
            log.error("\(reason, privacy: .public)")
        }
    }

    /// The chips for a new popover in `mode`, from the set in effect now,
    /// which this popover keeps.
    func chips(for mode: Mode) -> [ChipItem] {
        sessionMode = mode
        sessionActions = store.actions.filter { $0.modes.contains(mode) }
        offered = Dictionary(sessionActions.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        return chips()
    }

    /// This popover's chips again, from the set it opened with.
    func chips() -> [ChipItem] {
        // A chip bound to a tool is not offered in 1.0: an act begins with the
        // field's words (DESIGN decision 234). Its action stays in the file and
        // its code stays, for a later build.
        let actions = ActionAvailability.offered(sessionActions, in: sessionMode)
            .filter { $0.actBinding == nil }
        let selected = host?.registry.selected ?? .claude
        // M10a: the popover offers none (`PopoverChips`): typed requests are
        // the way, and the actions and this code stay for a later build.
        return PopoverChips.offered(actions.map { action in
            ChipItem(id: action.id, title: action.title, destination: action.output,
                     // A chip bound to a tool runs on its binding's engine
                     // whatever is selected, and says so (M8 review,
                     // BINDINGS-3).
                     engineName: Copy.Actions.chipEngineName(for: action, selected: selected),
                     // M8: a chip bound to a tool says where it writes, as
                     // the user, before it runs.
                     actLabel: action.actBinding?.label)
        })
    }

    /// Whether `action` is a chip of this popover as things stand.
    func isOffered(_ action: Action) -> Bool {
        ActionAvailability.offers(action, in: sessionMode)
    }

    /// The action behind one of this popover's chips, or the one a repeated
    /// turn ran.
    func action(id: String?) -> Action? {
        guard let id else { return nil }
        return offered[id]
    }

    /// The engine and model a turn of `actionID` is pinned to, if any.
    func pin(for actionID: String?) -> EnginePin? {
        action(id: actionID)?.pin
    }

    /// Where a turn of `actionID` sends its answer, when it narrows the
    /// mode's own.
    func output(for actionID: String?) -> Destination? {
        action(id: actionID)?.output
    }

    /// A binding `ActFields.bind` made, written into `actions.json` as a new
    /// action offered in Read and Edit (M8, Settings › Actions' "Connect an
    /// action to a tool"). The store writes only over a file that loaded
    /// without an error, and only what reads back with its binding whole
    /// (`ActionStore.addBound`); the chips follow on the next popover.
    func addBound(title: String, binding: ActBinding) -> Result<Action, BoundActionNotSaved> {
        do {
            let action = try store.addBound(title: title, binding: binding)
            board.show(store.report)
            // `addBound` loaded the file again: as after any load (M8).
            host?.act.actionsLoaded(Set(store.actions.map(\.id)))
            log.notice("an action bound to a tool was saved: \(self.store.report.loaded, privacy: .public) in effect")
            return .success(action)
        } catch {
            log.error("an action bound to a tool was not saved: \(String(describing: error), privacy: .public)")
            switch error {
            case .fileHasProblems: return .failure(BoundActionNotSaved(sentence: Copy.ActConnect.fileHasProblems))
            case .bindingNotKept, .couldNotWrite:
                return .failure(BoundActionNotSaved(sentence: Copy.ActConnect.couldNotSave))
            }
        }
    }

    /// An action's pinned model gave way to the engine's default
    /// (`EngineChoice.requestModel`): named in the Inspector, by path.
    func pinnedModelUnavailable(actionID: String, on engine: EngineID) {
        guard let index = store.actions.firstIndex(where: { $0.id == actionID }) else { return }
        board.note(ActionsIssue(severity: .warning, path: "$.actions[\(index)].model",
                                              problem: .modelNotOffered(engine)))
    }
}

/// Why a bound action was not written, as Settings › Actions says it.
struct BoundActionNotSaved: Error {
    let sentence: String
}

/// What Settings › Actions and the Inspector show of the actions: the last
/// load's report, what a run found since, and a Reveal that failed.
/// `ActionsWiring` owns it and is its only writer; Settings › Actions and the
/// Inspector are handed it.
@MainActor
@Observable
final class ActionsBoard {
    private(set) var report: ActionsLoadReport?
    /// Found while running — a pinned model that gave way — since the last
    /// load, each once.
    private(set) var runtimeIssues: [ActionsIssue] = []
    /// Why the last Reveal wrote nothing (`Copy.Actions.revealFailed`).
    private(set) var revealFailure: String?

    func show(_ report: ActionsLoadReport) {
        self.report = report
        runtimeIssues = []
        revealFailure = nil
    }

    func note(_ issue: ActionsIssue) {
        guard !runtimeIssues.contains(issue) else { return }
        runtimeIssues.append(issue)
    }

    func revealFailed(_ reason: String) {
        revealFailure = reason
    }

    /// The Inspector's section as lines, for its Export
    /// (`Copy.Actions.reportLines`).
    var exportLines: [String] {
        Copy.Actions.reportLines(report, runtimeIssues: runtimeIssues, revealFailure: revealFailure)
    }
}
