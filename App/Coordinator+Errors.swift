//  Coordinator+Errors.swift — what an error row's one button does, and the
//  per-session engine switch (DESIGN §9.4, ARCHITECTURE §3.6). Split out of
//  Coordinator.swift in M5. Lane A1 owns this file in stage 2. Since M6a a
//  row's way to setup goes where `CompanionRouting` [UI] says (D22).

import AppKit
import Foundation
import GlintAccess
import GlintCore
import GlintEngines
import GlintUI
import os

extension Coordinator {
    // MARK: - Error actions

    func runErrorAction(_ action: ErrorAction) {
        // The actions that go to a window leave the popover first; the others
        // stay in it, where an unsent screenshot and a draft survive them.
        // Which is which is a tested value (`ErrorAction.closesPopover`).
        if action.closesPopover { dismiss(.errorAction) }
        switch action {
        case .tryAgain:
            // With the skills on now, and on the action's pin again
            // (`replay`).
            guard let lastTurn else { return }
            replay(lastTurn, inputs: lastTurn.inputs, followUp: lastTurn.isFollowUp)
        case .copyInstead:
            copyAndClose()
        case .paste:
            // Manual, user-initiated, and therefore not the auto-retry the hard
            // rule forbids: the user pressed a key after seeing what happened
            // (PLAN §4.7, §11).
            //
            // It repeats the write that was attempted. Re-deriving one from
            // `mode` turned a failed **Insert** into a **Replace** — in Edit
            // mode ⌘⏎ inserts beside a selection `TextInserter` deliberately
            // collapses rather than overwrites, and an unverifiable paste is
            // the normal outcome wherever the app allows no read-back
            // (ARCHITECTURE §7 step 7), so the one button offered would have
            // pasted over the live selection the user chose to keep. It also
            // coerced `.copy` into `.insertAtCaret`, which would paste into
            // `.ask` — a mode defined by having no editable focus.
            guard let pending = pendingApply else {
                // Unreachable: the `Paste` action is only ever offered by an
                // error raised from `settle`, which runs after `apply` has set
                // this. Logged rather than assumed, because the alternative to
                // knowing is guessing at a write.
                log.error("Paste pressed with no write to repeat; doing nothing")
                return
            }
            apply(action: pending.action, insertBelow: pending.insertBelow)
        case let .useOtherEngine(id):
            switchEngine(to: id)
        case .openSetup, .connect, .showInstallHelp:
            // Settings › AI once onboarding is completed, Choose your AI
            // before (`CompanionRouting`, D22).
            openCompanion(.setup)
        case .openSystemSettings:
            // The user pressed `Open Settings` on the error row, so the window
            // is not a surprise and needs no explanation of itself.
            openPermissions(.none)
        case let .runSelfTest(engine):
            runSelfTest(engine)
        case .howToUpdate:
            // "How to update" arrives with the CLI version notes in M4; until
            // then it is routed to setup rather than silently swallowed.
            openCompanion(.setup)
        case .checkForUpdates:
            // The row of a CLI that changed in a way this Glint does not
            // know, in a build whose updater runs (`Copy.error`): Sparkle's
            // window, as the menu's `Check for updates…` opens it — asked
            // for, never unasked (M7). The popover has closed above.
            updateActions?.checkForUpdates()
        case .sendWithoutScreenshot:
            // The model cannot read images (DESIGN decision L12): the last
            // turn again, with its screenshot left out
            // (`ErrorAction.turnWithoutScreenshot`).
            guard let lastTurn else { return }
            guard let inputs = ErrorAction.turnWithoutScreenshot(lastTurn.inputs) else {
                // Unreachable: a turn whose screenshot was the whole question
                // gets a row that offers the other engine or setup instead
                // (`SessionRules.errorSituation`, `Copy.error`). Logged, and
                // nothing is sent — a turn with nothing to ask.
                log.error("send without screenshot on a turn that was only a screenshot; nothing sent")
                return
            }
            replay(lastTurn, inputs: inputs, followUp: lastTurn.isFollowUp)
        case .openScreenshotSetup:
            capture.openSetup()
        case .close:
            // The row of a turn whose conversation was forgotten (DESIGN
            // decision 99): the popover has closed above, as Esc closes it,
            // and nothing is sent.
            break
        case .chooseSkills:
            // A turn refused because the skills on are over the budget (M9):
            // the skills list, in the panel, where one can be turned off.
            // Nothing is sent; the words are back in the field.
            voices.openList()
        }
    }

    /// `Use ChatGPT instead` (and back): the last turn again, on the other
    /// engine, **for this session** — "The switch is per-session unless the
    /// user changes the setting" (ARCHITECTURE §3.6). The selection, its
    /// stored preference and the selected engine's warm process are left
    /// alone; a usage limit resets, and the next popover goes to the engine
    /// the user chose (`SessionRules.fallback`).
    ///
    /// The request is **rebuilt** for the new engine by `beginTurn` — the
    /// model is per engine (`EngineRegistry.model(for:)`), so handing the old
    /// value over would fail exactly the one-click fallback this path exists
    /// for — and the old engine's conversation is ended by `beginTurn` too,
    /// before the new turn is handed over (`SessionRules.engineToEnd`, G7).
    /// Synchronous, with nothing awaited first: it used to await the old
    /// engine's reset and then judge whether a turn had begun meanwhile by
    /// engine — and a turn typed during that wait went to the old engine,
    /// so its conversation was never ended (the 2026-10-06 review).
    ///
    /// The switch is compared with the engine the failed turn ran on, not the
    /// selected one (`SessionRules.fallback(to:failedTurn:selected:)`): with
    /// an action pinned to another engine those differ, and compared with the
    /// selected engine the user's switch was dropped as "no switch" (F7).
    private func switchEngine(to id: EngineID) {
        fallback = SessionRules.fallback(to: id, failedTurn: lastTurn?.route.engine, selected: registry.selected)
        // The new engine has no conversation, so whatever the last turn was,
        // it starts over as a first turn — the fallback outranking the
        // action's pin (`SessionRules.firstTurnRoute`), and an action's pinned
        // model left behind with its engine (`EngineChoice.requestModel`).
        conversationEngine = nil
        guard let lastTurn else { return }
        replay(lastTurn, inputs: lastTurn.inputs, followUp: false)
    }

    /// The user picked an engine in the menu: that is changing the setting,
    /// and it ends a switch this session made from an error row, so the next
    /// first turn — ⌘R after the pick — goes where the menu now says.
    func engineChosenInMenu() {
        fallback = nil
    }
}
