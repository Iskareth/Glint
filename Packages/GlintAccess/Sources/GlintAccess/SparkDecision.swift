//  SparkDecision.swift — whether a spark appears, as a value.
//
//  M2 is accepted on four clauses, and the first of them is "spark appears …
//  in the priority matrix" (PLAN §7). Until this file existed, **nothing in the
//  repository made a spark appear**: the decision lived as a `switch` inside
//  `Coordinator.considerSpark` [App], and `App/` has no test target. Replacing
//  the `.budgetExceeded` arm with `break` — no spark in any cold app, which is
//  Notes at its measured 183 ms and 304 ms first touch (APP-COMPAT §8) — left
//  every one of the repository's tests green.
//
//  So the rule moves here, where it is a pure function of three values and
//  answers without a screen, a gesture or a running app. `Coordinator` keeps
//  what only it can do: the phase guards, and putting a window on screen.
//
//  It is deliberately total. Every arm of `PassiveReadOutcome` is named, so a
//  new one cannot be added and silently fall through to "no spark" — the
//  failure that is invisible in a build and obvious to a user.

import Foundation
import GlintCore

/// Why no spark. Every one of these is **silent** on the gesture path
/// (PLAN §4.6 step 5): a spark that is not shown is not an error the user has
/// to see, it is Glint staying out of the way.
public enum SparkRefusal: Sendable, Equatable {
    /// The read answered inside its budget and found nothing worth acting on.
    /// "The case that keeps the spark honest" (PLAN §4.6 step 4) — and the
    /// common one, in a warm app.
    case readAnsweredEmpty
    /// A guard refused before any read happened: secure input, a secure field,
    /// an excluded app, or Glint's own window (ARCHITECTURE §6 step 5a).
    case blocked(ReadRefusal)
    /// The app's profile says no spark here — `editableOnly` over read-only
    /// text, or `off` (PLAN §3.2).
    case profileDisallows
}

public enum SparkDecision: Sendable, Equatable {
    /// Show it, carrying this selection into the session.
    case show(Selection)
    case hide(SparkRefusal)

    public var selection: Selection? {
        if case let .show(selection) = self { return selection }
        return nil
    }
}

public extension SparkDecision {
    /// - Parameter outcome: the passive read's answer, or `nil` for a profile
    ///   whose spark is shown on the gesture alone and read on click
    ///   (`gestureOnlySpark`, PLAN §4.6 step 4). `nil` means *no read was
    ///   taken*, which is not the same as a read that found nothing — the first
    ///   shows a spark, the second is the case that keeps the spark honest.
    static func decide(
        profile: AppProfile,
        target: SelectionTarget,
        outcome: PassiveReadOutcome?
    ) -> SparkDecision {
        let selection: Selection
        switch outcome {
        case .none:
            selection = target.emptySelection()
        case let .text(found):
            selection = found
        case let .budgetExceeded(found):
            // The budget expired, so nothing is known about the content yet.
            // The spark still shows — PLAN §4.6 step 4's whole point is that a
            // slow app gets an instant spark and an explicit read on click —
            // and §3.1 principle 2 is what it buys.
            selection = found
        case .empty:
            return .hide(.readAnsweredEmpty)
        case let .blocked(refusal, _):
            return .hide(.blocked(refusal))
        }

        guard profile.allowsSpark(isEditable: selection.isEditable) else {
            return .hide(.profileDisallows)
        }
        return .show(selection)
    }
}
