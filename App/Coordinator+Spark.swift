//  Coordinator+Spark.swift — the passive spark: a gesture, its guarded
//  AX-only read, the spark, and the click that opens the popover
//  (PLAN §4.6 step 4). Split out of Coordinator.swift unchanged (M5).
//
//  M6a: both guards ask one gate, `SparkGate` [UI] (D20, LD5) — the pause,
//  the grant, an engine at all, and the selected engine not installed or not
//  signed in. A gesture the engine's state dropped asks the registry for a
//  re-check, at most once per interval, so a sign-in done in Terminal brings
//  the spark back without the user reopening Glint.

import AppKit
import Foundation
import GlintAccess
import GlintCore
import GlintEngines
import GlintUI
import os

extension Coordinator {
    // MARK: - The passive spark (PLAN §4.6 step 4)
    //
    // M1 wires this because the M1 sign-off gate judges the spark's dwell, its
    // auto-fade and the spark→popover morph (DESIGN §11 step 5). What M1 does
    // **not** claim is the per-app matrix: which apps report bounds, where the
    // spark lands in each, and whether the 80 ms budget is right. That is M2's
    // acceptance criterion and docs/APP-COMPAT.md is where it is recorded.

    func gestureDetected(_ target: SelectionTarget) {
        // A new selection ends a notice and gets its spark. The mouse-down
        // that began it usually ended the notice already (`activityElsewhere`);
        // a keyboard selection's key-up arrives in the same handler as this.
        if phase == .notice { dismiss(.noticeEnded) }
        // "A new selection while in `Spark` re-anchors instead of stacking a
        // second spark" (ARCHITECTURE §4).
        guard phase == .idle || phase == .spark, sparkAllowed() else { return }
        if let until = sparkSuppressedUntil, ContinuousClock.now < until { return }
        Task { await considerSpark(for: target) }
    }

    /// The gate both guards ask (D20). A gesture it drops for the engine's own
    /// state — not installed, not signed in — asks for a re-check of the
    /// selected engine; the registry keeps it to once per interval
    /// (`SparkGate.recheckDue`).
    private func sparkAllowed() -> Bool {
        let verdict = SparkGate.verdict(paused: sparkPaused, trusted: access.isTrusted(),
                                        engineRegistered: registry.current != nil,
                                        engineStatus: registry.currentStatus)
        if SparkGate.asksForRecheck(verdict) { registry.recheckAfterDroppedGesture() }
        return verdict == .allowed
    }

    private func considerSpark(for target: SelectionTarget) async {
        let profile = access.profiles.profile(forBundleID: target.bundleID)
        await access.reader.prepareIfNeeded(target)

        // The guard belongs here, covering **both** branches. `prepareIfNeeded`
        // hops onto the reader actor and performs a blocking
        // `AXUIElementSetAttributeValue` under a 0.3 s messaging timeout, so
        // the suspension is real; in a `gestureOnlySpark` app (the Chromium
        // default, PLAN §4.6 step 4) the user can drag and then press the
        // hotkey inside it. Resuming into `showSpark` would overwrite the live
        // session's `selection` with an empty one and move `phase` back to
        // `.spark` while the popover is open and streaming — after which ⏎ and
        // ⌘⏎ apply nothing, because `apply()` requires `.panel`. The gate is
        // asked again for the same reason: the pause, the grant or the
        // engine's status may have changed across the suspension.
        guard phase == .idle || phase == .spark, sparkAllowed() else { return }

        // Gesture-only profiles show the spark on the gesture alone and read on
        // click, so no read is taken at all (PLAN §4.6 step 4).
        //
        // The read is deferred; the **guards are not**. They used to be: this
        // branch went straight to `showSpark`, so in a `gestureOnlySpark`
        // profile a drag inside a password field while secure input was on drew
        // a spark directly over it. Nothing would have been read — clicking it
        // runs the explicit chain, whose guard refuses — but PLAN §4.6 step 5
        // says "no spark (silent)", and a spark over a password field is Glint
        // visibly reacting to a password field. `beforeAnyRead` needs no
        // accessibility call to answer, so this costs nothing.
        let outcome: PassiveReadOutcome?
        if profile.gestureOnlySpark {
            let refusal = access.guardRail.beforeAnyRead(target: target, profile: profile,
                                                         isTrusted: access.isTrusted())
            outcome = refusal.map { .blocked($0, target.emptySelection()) }
        } else {
            outcome = await access.reader.passiveRead(target)
        }
        guard phase == .idle || phase == .spark else { return }

        // The rule itself is `SparkDecision.decide` [Access], not this method: `App/`
        // has no test target, and while this was a `switch` here, replacing its
        // `.budgetExceeded` arm with `break` — no spark in any cold app — left
        // the whole repository green.
        switch SparkDecision.decide(profile: profile, target: target, outcome: outcome) {
        case let .show(selection):
            showSpark(for: target, selection: selection)
        case let .hide(refusal):
            // Silent, always (PLAN §4.6 step 5). The reason is structure, not
            // content, and the Inspector will want it.
            log.debug("no spark: \(String(describing: refusal), privacy: .public)")
        }
    }

    private func showSpark(for target: SelectionTarget, selection: Selection) {
        self.target = target
        self.selection = selection
        phase = .spark
        let anchor = anchorRect(for: selection, target: target)
        logAnchor(anchor, selection: selection, what: "spark")
        spark.show(anchor: anchor)
        onTryItEvent?(.sparkShown(bundleID: target.bundleID))
        // ARCHITECTURE §3.6: warm on the first spark of a session, so a cold
        // engine has the time the user spends reaching for the spark and
        // typing. Idempotent and invisible (G4) — free once this CLI
        // version's thinking verdict is known (ENGINES §3.3); the engine's
        // chain makes a turn wait for it rather than write into it. A spark
        // warms even with keep-warm off: it is the user reaching for an
        // answer (`WarmPolicy`, D24).
        Task { await registry.warmCurrent(because: .spark) }
    }

    func sparkClicked() {
        guard phase == .spark, let target else { return }
        let sparkFrame = spark.frame
        // 120 ms, not the 160 ms dismissal: the two windows start and end on the
        // same frames so the morph reads as one object (DESIGN §7.1).
        spark.dismissForMorph()
        // Promoted to an explicit invocation, which is what lets the reader use
        // the clipboard strategies at all (PLAN §4.6 step 3).
        //
        // Through `promotedToExplicit()`, never by rebuilding the literal: this
        // used to list the fields by hand and left `pointerEvidence` behind, so
        // a drag whose endpoint was known arrived at the explicit read as an
        // anonymous point and paid for a probe the gesture had already done.
        let explicit = target.promotedToExplicit()
        // Synchronous, before the `await` in `open()`: the spark window keeps
        // `ignoresMouseEvents = false` through the 120 ms morph fade, so a
        // second click lands on it and the `phase == .spark` guard above is
        // what has to have moved already.
        phase = .opening
        Task { await open(target: explicit, morphingFromSpark: true, sparkFrame: sparkFrame) }
    }

    func sparkFaded() {
        guard phase == .spark else { return }
        phase = .idle
        selection = nil
        target = nil
    }
}
