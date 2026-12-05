//  Coordinator+Apply.swift — ⏎, ⌘⏎ and ⌘C: the one place App writes into the
//  user's document (PLAN §4.7, DESIGN §4.2). Split out of Coordinator.swift
//  unchanged (M5).

import AppKit
import Foundation
import GlintAccess
import GlintCore
import GlintEngines
import GlintUI
import os

extension Coordinator {
    // MARK: - Applying (PLAN §4.7, DESIGN §4.2)

    /// ⏎ on a finished answer: the write its destination names — the mode's
    /// own, or the narrower one an action asked for (`SessionModel
    /// .destination`, lane A1). `show` writes nothing: the popover closes and
    /// that is all (`Done`).
    func runPrimaryAction() {
        switch session.destination.primaryAction {
        case .copy:
            copyAndClose()
        case .replace:
            apply(action: .replace, insertBelow: false)
        case .insertAtCaret:
            apply(action: .insertAtCaret, insertBelow: false)
        case nil:
            guard phase == .panel, session.state == .result else { return }
            dismiss(.applied)
        }
    }

    func runInsert() {
        // Insert-below prefixes a newline when the answer is going somewhere
        // other than a selection the user made (ARCHITECTURE §7).
        apply(action: .insertAtCaret, insertBelow: mode == .read)
    }

    /// ⌘C is a copy **within** a state: it writes the pasteboard, announces, and
    /// leaves Streaming or Result exactly as it was (DESIGN §4.2, decision 42).
    func copyWithinState() {
        let text = session.result.copyableText()
        guard !text.isEmpty else { return }
        Task { [access, session] in
            _ = await access.inserter.copyToClipboard(text)
            session.announceApplied(.copy)
        }
    }

    /// ⏎ in Read and Ask modes, and the `Copy instead` action. One plain write
    /// to `NSPasteboard.general` — **not** through `Applying`, which would
    /// restore the previous clipboard over it 200 ms later (DESIGN §4.1, §4.2).
    func copyAndClose() {
        let text = resultText
        guard !text.isEmpty else { return }
        Task { [access, session] in
            _ = await access.inserter.copyToClipboard(text)
            session.announceApplied(.copy)
        }
        panel.hide()
        endSessionAndIdle()
    }

    /// The single entry point to the pasteboard pipeline — the one function in
    /// `App` that writes into the user's document.
    ///
    /// The `session.state` half of the guard is load-bearing. `result.text` is
    /// non-empty from the **first delta** and `phase` is `.panel` for the whole
    /// of Streaming, so without it any route that reaches `primaryAction()`
    /// mid-stream pastes a half-finished answer over the selection. The only
    /// thing standing in the way today lives in another module —
    /// `KeyMap.streamingAction` returns `.inert` for ⏎/⌘⏎ — and GlintUI is
    /// explicitly the module that must **not** own this invariant
    /// (ARCHITECTURE §2.1 rule 4, PLAN §4.10: "nothing is applied
    /// automatically"). The rule is a value (`SessionRules.mayApply`), but it
    /// is this function that asks it, on every route. `.error` is in it only
    /// as the manual `Paste` recovery: until M4 any Error carrying text
    /// passed, and with Codex streaming before a refusal that text can be a
    /// refused turn's (THREAT-MODEL T19).
    func apply(action: PrimaryAction, insertBelow: Bool) {
        guard phase == .panel,
              SessionRules.mayApply(state: session.state, errorAction: session.error?.action,
                                    hasResultText: !resultText.isEmpty,
                                    resultIsApplicable: session.resultIsApplicable),
              let selection
        else {
            // Logged rather than silently dropped: a refusal here is the
            // difference between "the key did nothing" and "the key was routed
            // wrongly", and a capture has to be able to tell them apart.
            log.debug("""
            apply refused — phase \(String(describing: self.phase), privacy: .public) \
            state \(String(describing: self.session.state), privacy: .public)
            """)
            return
        }
        let text = resultText
        // What was attempted, remembered before anything can fail, so the
        // `Paste` recovery repeats this write and not a different one.
        pendingApply = (action: action, insertBelow: insertBelow)
        phase = .applying
        // The panel is deliberately ordered out below; the session must survive
        // to re-show it on a failed verification (ARCHITECTURE §8).
        panel.suppressesResignKeyDismissal = true

        Task { @MainActor [weak self] in
            guard let self else { return }

            // The pre-insertion re-read runs **before the fade**, so a changed
            // selection inserts an error row into a panel that never moved
            // (DESIGN §4.2). `TextInserter` repeats this check inside its own
            // actor; that one is the backstop, this one is the one the user
            // sees.
            if let target, access.profiles.profile(forBundleID: selection.bundleID).reReadBeforeApply,
               selection.hasText
            {
                let recheck = await access.reader.axOnlyRead(target)
                if case let .text(current) = recheck, current.text != selection.text {
                    phase = .panel
                    panel.suppressesResignKeyDismissal = false
                    session.showError(.selectionChanged)
                    return
                }
            }

            recordedRect = panel.currentVisibleRect
            recordedEdge = panel.currentEdge
            panel.hide()

            let controller = panel
            let outcome = await access.inserter.apply(
                text, to: selection, action: action, insertBelow: insertBelow,
                handoff: PanelFocusHandoff(panelIsKey: { controller.panel.isKeyWindow })
            )
            settle(outcome, action: action)
        }
    }

    private func settle(_ outcome: InsertionOutcome, action: PrimaryAction) {
        panel.suppressesResignKeyDismissal = false
        sparkSuppressedUntil = ContinuousClock.now.advanced(by: .milliseconds(800))

        switch outcome {
        case .verified:
            session.announceApplied(action)
            // Try it's last item (D30): the bundle id and the verdict only.
            if let target { onTryItEvent?(.applied(bundleID: target.bundleID, verified: true)) }
            endSessionAndIdle()
        case .copied:
            session.announceApplied(.copy)
            endSessionAndIdle()
        case .unverifiable:
            // The read-back ran and did not find the text. Not a reason to have
            // withheld the write — but it is not `Applied` either, so the user
            // gets the manual path (ARCHITECTURE §7 step 7).
            reshowError(.pasteUnverified)
        case .uncheckable:
            showPasteNotice()
        case let .refused(refusal):
            reshowError(Self.situation(for: refusal, appName: appName))
        }
    }

    private static func situation(for refusal: InsertionRefusal, appName: String) -> ErrorSituation {
        switch refusal {
        case .selectionChanged:
            .selectionChanged
        case .appSwitched, .panelKeptFocus:
            .sourceAppDidNotReturn(appName: appName)
        case .notTrusted:
            .accessibilityPermissionMissing
        case .caretUnavailable:
            // Explicitly, not through `default`: the default sentence is
            // "Glint couldn't confirm the text was pasted", and `InsertionRefusal`
            // says in as many words that no refusal may be reported that way,
            // "because that sentence says their document may have changed when
            // it did not". This refusal happens before the first write.
            .insertNeedsACaret
        default:
            // Nothing was confirmed, so "couldn't confirm" is the honest
            // sentence and `Paste` is the only offer — never an auto-retry
            // (PLAN §4.7, §11). The specific refusal is in the log, and in the
            // Inspector from M2.
            .pasteUnverified
        }
    }

    /// Re-shown at the rectangle recorded when `Applying` began, re-clamped
    /// against the current `visibleFrame`; it takes key again because it now
    /// carries a button (DESIGN §4.2).
    private func reshowError(_ situation: ErrorSituation) {
        phase = .panel
        session.showError(situation)
        if let recordedRect {
            panel.reshow(atRecorded: recordedRect, edge: recordedEdge ?? .below)
        } else if let selection {
            panel.show(anchor: anchorRect(for: selection, target: target).rect)
        }
    }
}


/// The one thing `GlintAccess` cannot observe for itself: whether Glint's own
/// panel has given focus back (ARCHITECTURE §7 step 2a). It is a **proxy** for
/// "the source app's key window is back", and it is written as one — the other
/// side is not observable at all.
private struct PanelFocusHandoff: FocusHandoff {
    let panelIsKey: @MainActor @Sendable () -> Bool

    func waitForPanelHandoff(timeout: Duration) async -> Bool {
        let deadline = ContinuousClock.now.advanced(by: timeout)
        while ContinuousClock.now < deadline {
            if await panelIsKey() == false { return true }
            try? await Task.sleep(for: .milliseconds(10))
        }
        return await panelIsKey() == false
    }
}
