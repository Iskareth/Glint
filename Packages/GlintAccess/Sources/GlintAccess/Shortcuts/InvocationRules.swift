//  InvocationRules.swift — Glint never ends up with no way in (M6a, D15,
//  D41; a chord no press of which has reached Glint since DESIGN decision
//  280).
//
//  Three things open the prompt: the double tap, the optional chord, and the
//  spark. No menu item does. A chord counts only once a press of it has
//  reached Glint (`KeyboardAccess` [Core]): with the same macOS setting,
//  macOS 15.7 took every ⌃Space press and macOS 27.2.1 let them through, so
//  nothing but a press that arrives says it works. So:
//
//  · **The user's own changes** (D15) — turning the double tap off,
//    clearing the chord, hiding the spark — are refused when they would leave
//    no keyboard way in and no spark. With the spark still on they go ahead,
//    and a sentence says the spark is now the only way in — or, with a chord
//    not yet received, to press it once.
//  · **A chord Glint clears at launch** (D41, `ShortcutRules.clearedAtLaunch`)
//    is not the user's choice, so it never leaves Glint without a keyboard
//    way in: when it removed the invoke chord and the double tap is off,
//    ⌃Space comes back — with the double tap of ⌃ beside it until a ⌃Space
//    press arrives — or, when ⌃Space itself was cleared, the double tap of ⌃
//    (decisions 255 and 280). The spark is deliberately not an input here —
//    the user never chose "spark only", and a paused spark may be turned on by
//    nothing but the user.

import GlintCore

public enum InvocationRules {
    /// The three ways in, as they would be after a change.
    public struct WaysIn: Sendable, Equatable {
        public var doubleTap: DoubleTapModifier?
        /// The invoke chord: none, unproven — which no rule counts as a way
        /// in — or working.
        public var chord: InvokeChordState
        public var sparkOn: Bool

        public init(doubleTap: DoubleTapModifier?, chord: InvokeChordState, sparkOn: Bool) {
            self.doubleTap = doubleTap
            self.chord = chord
            self.sparkOn = sparkOn
        }
    }

    /// Whether the user may make a change that leaves `ways` (D15).
    public static func mayChange(to ways: WaysIn) -> ShortcutAssessment {
        if KeyboardAccess.hasKeyboardWayIn(doubleTap: ways.doubleTap, chord: ways.chord) { return .accept }
        let unproven = ways.chord == .unproven
        if ways.sparkOn { return .warn(unproven ? .unprovenChordSparkIsTheOnlyWayIn : .sparkIsTheOnlyWayIn) }
        return .refuse(unproven ? .unprovenChordNoWayIn : .noWayIn)
    }

    /// Whether the menu bar's `Pause spark` may set the spark to `paused`
    /// (D15) — the one surface that offers the spark's switch with no
    /// sentence of its own to say why not, so it is unavailable instead.
    /// Pausing is `mayChange` with the spark off: refused while the spark is
    /// the last way in. Resuming adds a way in, so it is always allowed — a
    /// paused spark stays one click from coming back, whatever else is set.
    public static func maySetSparkPaused(_ paused: Bool, doubleTap: DoubleTapModifier?,
                                         chord: InvokeChordState) -> Bool
    {
        guard paused else { return true }
        return mayChange(to: WaysIn(doubleTap: doubleTap, chord: chord, sparkOn: false)).keeps
    }

    /// What the launch-time clear puts back so a keyboard way in remains
    /// (D41, DESIGN decisions 255 and 280).
    public enum Restore: Sendable, Equatable {
        /// ⌃Space, the way in, stored again.
        case controlSpace
        /// ⌃Space stored again, no press of it having reached Glint yet: the
        /// double tap of ⌃ on beside it, marked as Glint's (`StandInTap`
        /// [Core]) so the first ⌃Space press that arrives turns it off.
        case controlSpaceWithStandIn
        /// The double tap of this modifier, turned on and stored.
        case doubleTap(DoubleTapModifier)
    }

    /// The double tap that comes back when ⌃Space cannot, and the one beside
    /// a ⌃Space not yet received: ⌃ (`KeyboardAccess.fallbackTap`, owner,
    /// 2026-11-16; ⇧ until then, decision 246).
    public static let fallbackDoubleTap: DoubleTapModifier = KeyboardAccess.fallbackTap

    /// What comes back after the launch-time clear (D41): nothing unless the
    /// clear took the invoke chord, the stored tap is off and no invoke chord
    /// remains. Then ⌃Space — with the double tap of ⌃ beside it unless a
    /// ⌃Space press has already reached Glint — unless ⌃Space is what was
    /// cleared, or the rules would refuse it now (a layout that cannot be
    /// read), when the double tap of ⌃ comes back instead: a clear never puts
    /// back what it cleared.
    public static func restoreAfterLaunchClear(storedTap: DoubleTapModifier?, clearedInvokeChord: ChordInput?,
                                               invokeChordRemains: Bool, controlSpaceRefused: Bool,
                                               controlSpaceSeenWorking: Bool) -> Restore?
    {
        guard storedTap == nil, let cleared = clearedInvokeChord, !invokeChordRemains else { return nil }
        guard !cleared.isSameChord(as: ControlSpace.chord), !controlSpaceRefused else {
            return .doubleTap(fallbackDoubleTap)
        }
        let controlSpace = InvokeChordState(stored: true, seenWorking: controlSpaceSeenWorking)
        return KeyboardAccess.hasKeyboardWayIn(doubleTap: nil, chord: controlSpace) ? .controlSpace
            : .controlSpaceWithStandIn
    }
}
