//  Coordinator+Open.swift — opening the popover: the explicit read, the
//  refusals, and the mode it routes to (PLAN §3.3, §4.6). Split out of
//  Coordinator.swift in M5; what it opens is `presentPrompt`, in
//  Coordinator+Present.swift. Lane A2 owns this file in stage 2.

import AppKit
import Foundation
import GlintAccess
import GlintCore
import GlintEngines
import GlintUI
import os

extension Coordinator {
    // MARK: - Opening the popover

    func open(target: SelectionTarget, morphingFromSpark: Bool, sparkFrame: CGRect? = nil) async {
        // For the owner's timing checks (OWNER-CHECKS item 64).
        let openStarted = ContinuousClock.now

        // A spark that is not becoming this popover has to go now. Pressing the
        // hotkey while a spark is up used to leave it hovering over the user's
        // content beside the popover for the rest of its 6 s fade — two Glint
        // surfaces at once, which DESIGN §3 forbids — because `open()` moves
        // `phase` to `.panel` and both `sparkClicked()` and `sparkFaded()` then
        // bail on their `phase == .spark` guards. Drag to select, then reach
        // for the hotkey rather than the mouse: it is a routine sequence.
        if !morphingFromSpark { spark.dismiss() }

        await access.reader.prepareIfNeeded(target)

        // Reuse the passive read when it already found text for *this* target.
        //
        // Measured 2026-09-20, from the owner's log in Slack: the passive read
        // answered `textMarkerRange chars=116 bounds=selectionBounds` — exactly
        // right — and then clicking the spark ran a second, explicit read whose
        // copy strategies returned nothing, so the popover opened in Ask mode
        // saying "no text selected". Glint had the user's text and threw it
        // away. Re-reading is not free and not neutral: the explicit chain is
        // the one allowed to post ⌘C into the document (PLAN §4.6 step 3), and
        // between the gesture and the click the app may have dropped the
        // selection, scrolled it away, or lost it to the spark being clicked.
        //
        // So the read that succeeded wins. The explicit chain stays for the
        // cases it was written for: the hotkey path, where no passive read ever
        // ran; a gesture-only profile; and a passive read that answered with
        // nothing. `sparkSelection` is only set with text from this same
        // target (`showSpark`), so this cannot serve a stale one.
        let reusable: Selection? = {
            // `self.selection` explicitly: a later `let selection` in this
            // function shadows the property for the whole scope.
            guard morphingFromSpark,
                  let held = self.selection, held.hasText,
                  held.pid == target.pid
            else { return nil }
            return held
        }()

        let outcome: PassiveReadOutcome
        if let reusable {
            // Counts and strategy names, never the text itself (CLAUDE.md).
            log.debug("""
            reusing the passive read for \(reusable.bundleID, privacy: .public): \
            \(String(describing: reusable.strategyUsed), privacy: .public) \
            chars=\(reusable.text.utf16.count, privacy: .public) — no second read
            """)
            outcome = .text(reusable)
        } else {
            outcome = await access.reader.explicitRead(target)
        }

        switch outcome {
        case let .blocked(refusal, _):
            // Leave `.opening` before presenting: `showNoticeSurface` sets
            // `.notice` for itself, and the refusals that show nothing at all
            // must not strand the phase.
            if phase == .opening { phase = .idle }
            present(refusal: refusal, target: target)
            return
        case .text, .empty, .budgetExceeded:
            break
        }

        let selection = outcome.selection
        let editableFocus = await access.reader.editableFocusAvailable(pid: target.pid)

        // PLAN §3.3: the mode is the selection's editability plus whether there
        // is a selection at all — and how the popover was asked for, which is
        // this path, never `target.trigger`: every spark click is promoted to
        // `.explicit` before it gets here (`sparkClicked`). A spark click that
        // read nothing opens Ask saying the selection could not be read, never
        // Compose over it (F2). The rule is `ModeRouting` [Access], tested
        // there; this only runs it.
        let source: InvocationSource = morphingFromSpark ? .sparkClick : .hotkey
        let routed = ModeRouting.decide(source: source, target: target, selection: selection,
                                        editableFocus: editableFocus)
        let mode = routed.mode
        // 5b is a routing decision, not a refusal (ARCHITECTURE §6): the
        // popover opens, with one line saying why it has no context.
        let notice = routed.empty.map(Self.notice(for:))

        // No text around the selection or caret is read (M10a, D1; THREAT-MODEL
        // T12): what travels with a question is the selection, the app's name
        // and the window title.

        // A status that failed — the login shell did not answer, the status
        // command timed out — may have healed since: the login shell's capture
        // retries behind its fallback, and nothing is told when it succeeds
        // (ENGINES §3.2). So before the card below says the engine cannot
        // answer, it is asked once more (`claude auth status`, no quota). Not
        // installed and not signed in are left to setup, which re-checks them.
        // Within a budget: `claude auth status` can take its whole 10 s
        // timeout, and nothing is on screen meanwhile. The check itself is
        // the registry's and finishes in the background either way; a status
        // that heals later is right on the next open.
        if case .error = registry.currentStatus {
            await registry.refreshStatus(of: registry.selected, within: .seconds(1))
        }

        // The session this read belongs to may have been ended while the read
        // was in flight. Everything below mutates the whole session state, so
        // it runs only while this invocation is still the live one.
        guard phase == .opening else {
            log.debug("""
            open abandoned — phase moved to \(String(describing: self.phase), privacy: .public) \
            while the read was in flight
            """)
            return
        }

        // The one line that answers "why did it say it had no selection?" from
        // a capture, without asking the owner to reproduce it: which app, what
        // the read produced and which mode that routed to. The reader logs the
        // strategy and the character count on its own side; this is the
        // routing decision App makes from them. Structure and counts, never
        // content (CLAUDE.md).
        log.debug("""
        popover in \(target.bundleID, privacy: .public): mode=\(mode.rawValue, privacy: .public) \
        source=\(source.rawValue, privacy: .public) \
        empty=\(routed.empty?.rawValue ?? "none", privacy: .public) \
        hasText=\(selection.hasText, privacy: .public) \
        editable=\(selection.isEditable, privacy: .public) \
        editableFocus=\(editableFocus, privacy: .public) \
        strategy=\(String(describing: selection.strategyUsed), privacy: .public)
        """)

        // From `open()` to presenting, for the owner's timing checks.
        // Durations, never content.
        log.info("""
        opening in \(target.bundleID, privacy: .public): mode=\(mode.rawValue, privacy: .public) \
        presenting \(Self.milliseconds(ContinuousClock.now - openStarted), privacy: .public) ms after open began
        """)

        await presentPrompt(
            target: target, selection: selection, mode: mode, notice: notice,
            editableFocus: editableFocus,
            anchor: anchorRect(for: selection, target: target),
            morphingFrom: morphingFromSpark ? sparkFrame : nil
        )
    }

    /// The line Ask opens with for each reason it has no selected text
    /// (DESIGN §9.4).
    private static func notice(for reason: EmptyReason) -> NoticeKind {
        switch reason {
        case .unreadable: .unreadableSelection
        case .noSelection: .noSelection
        }
    }

    /// Whole milliseconds, for a log line.
    private static func milliseconds(_ duration: Duration) -> Int64 {
        duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000
    }
}
