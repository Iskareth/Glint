//  Coordinator+Notices.swift — the notice surface and its lifecycle
//  (DESIGN §3, §9.4). Split out of Coordinator.swift unchanged (M5).

import AppKit
import Foundation
import GlintAccess
import GlintCore
import GlintEngines
import GlintUI
import os

extension Coordinator {
    /// A blocking guard refused before any read happened. Silent on a gesture,
    /// one line on the hotkey (DESIGN §4.2, §9.4).
    func present(refusal: ReadRefusal, target: SelectionTarget) {
        guard target.trigger == .explicit else { return }
        switch refusal {
        case .notTrusted:
            openCompanion(.hotkeyUntrusted)
        case .ownWindow:
            break
        case .secureInput, .secureField:
            showNoticeSurface(.secureInput(appName: target.appName), near: target)
        case let .excludedApp(_, appName):
            showNoticeSurface(.excludedApp(appName: appName), near: target)
        }
    }

    private func showNoticeSurface(_ kind: NoticeKind, near target: SelectionTarget) {
        phase = .notice
        selection = target.emptySelection()
        self.target = target
        session.showNotice(kind)
        // DESIGN §4.2 gives the notice surface no focus at all: a notice is
        // shown because nothing can proceed, so it must not take keystrokes it
        // cannot use. Press the hotkey with secure input on in Terminal and the
        // next 2.5 s of typing must still reach Terminal.
        panel.show(anchor: anchorRect(for: target.emptySelection(), target: target).rect,
                   takesKey: false)

        // "Any state that cannot proceed ends as a notice surface that removes
        // itself after 2.5 s" (DESIGN §3).
        run(noticeLife.handle(.shown(kind)))
    }

    /// PLAN §4.7, decided 2026-09-24: the paste went into an app that offers
    /// nothing to read back, so there is nothing to confirm and the answer most
    /// likely landed. A notice says so and a Paste button does not appear —
    /// there it would paste a second copy.
    ///
    /// Placed at the selection like every notice, not re-shown at the
    /// rectangle recorded when `Applying` began: that rectangle is the
    /// result's, several times the notice's 40 pt, and `show` sizes the panel
    /// from the rows it is about to draw. The popover was anchored at the same
    /// selection, so the notice appears where it was.
    ///
    /// Never key, like every notice (DESIGN §4.2): the user has just put text
    /// into the source app and their next keystroke belongs there.
    func showPasteNotice() {
        guard let selection else {
            endSessionAndIdle()
            return
        }
        let kind = NoticeKind.pasteUnchecked(appName: appName)
        // Where nothing can be read back, the notice is the apply's end: Try
        // it counts it, unverified (D30). The bundle id only.
        if let target { onTryItEvent?(.applied(bundleID: target.bundleID, verified: false)) }
        phase = .notice
        session.showNotice(kind)
        panel.show(anchor: anchorRect(for: selection, target: target).rect, takesKey: false)
        run(noticeLife.handle(.shown(kind)))
    }

    func noticeHoverChanged(_ hovering: Bool) {
        // Phase first: a hover exit can arrive after the notice has gone, and
        // `SessionModel.state` still says `.notice` then — nothing resets it
        // until the next session draws something.
        guard phase == .notice else { return }
        run(noticeLife.handle(hovering ? .hoverBegan : .hoverEnded))
    }

    /// A key, a click or a scroll in another app (`SelectionObserver`). It ends
    /// a spark (PLAN §3.2 — the owner, 2026-10-04: "I can unhighlight the text
    /// and it's still there") and a notice alike; when each goes is their
    /// lifecycles' decision, in GlintUI.
    func activityElsewhere() {
        // An act's invocation is no longer live once anything happens
        // elsewhere: auto does not go after it (M8 §0.6).
        act.activityElsewhere()
        switch phase {
        case .spark: spark.attentionMovedAway()
        case .notice: run(noticeLife.handle(.activityElsewhere))
        default: break
        }
    }

    /// Does what `NoticeLifecycle` decided. One timer for whichever notice is
    /// up: a second notice inside 2.5 s of a first used to be dismissed by the
    /// first one's timer, which checked only that *a* notice was showing.
    private func run(_ action: NoticeLifecycle.Action) {
        switch action {
        case .startTimer:
            noticeDismissal?.cancel()
            noticeDismissal = Task { [weak self] in
                try? await Task.sleep(for: .seconds(Tokens.Motion.noticeAutoDismiss))
                guard !Task.isCancelled, let self, phase == .notice else { return }
                run(noticeLife.handle(.timerFired))
            }
        case .cancelTimer:
            noticeDismissal?.cancel()
            noticeDismissal = nil
        case .dismiss:
            dismiss(.noticeEnded)
        case .nothing:
            break
        }
    }
}
