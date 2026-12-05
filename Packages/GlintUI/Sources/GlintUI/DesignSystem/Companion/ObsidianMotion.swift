//  ObsidianMotion.swift — how the companion window moves (DESIGN §13, D8).
//
//  One movement, made of DESIGN §7's own pieces: a step or a pane changes with
//  a cross-fade and an 8 pt rise on `motion.spring`. Under Reduce Motion the
//  rise goes and the cross-fade stays, as §7.1's substitutes do everywhere
//  (a fade is not motion).
//
//  What is deliberately not here: the research's one-shot "edge light" — in
//  neither mockup (D8) — and anything that loops. Nothing in the companion
//  runs between interactions (DESIGN §7: "nothing loops except the thinking
//  shimmer"; idle CPU, PLAN M6b); `MotionBudgetGrepTests` holds the line.

import SwiftUI

public enum ObsidianMotion {
    /// How far new content rises into place.
    public static let stepRise: CGFloat = 8

    /// A step or pane change, as values — what the transition is built from,
    /// and what a test can read.
    public struct StepChange: Sendable, Equatable {
        /// How far the incoming content rises; 0 is no movement at all.
        public let rise: CGFloat
        /// Whether the outgoing and incoming content cross-fade.
        public let crossFades: Bool
        /// Whether it runs on `motion.spring` (else `motion.quick`).
        public let springs: Bool
    }

    /// The change for this Reduce Motion setting: rise, fade and spring, or
    /// the fade alone.
    public static func stepChange(reduceMotion: Bool) -> StepChange {
        reduceMotion
            ? StepChange(rise: 0, crossFades: true, springs: false)
            : StepChange(rise: stepRise, crossFades: true, springs: true)
    }

    /// The animation that drives a step change.
    public static func stepAnimation(reduceMotion: Bool) -> Animation {
        stepChange(reduceMotion: reduceMotion).springs ? Tokens.Motion.spring : Tokens.Motion.quick
    }

    /// The transition for a step's or a pane's content: the incoming view
    /// fades in as it rises `stepRise` into place, the outgoing one fades out
    /// where it is. Under Reduce Motion, a cross-fade only. A value, so a
    /// test reads the rise the window will draw (`ObsidianMotionTests`).
    public static func stepTransition(reduceMotion: Bool) -> StepTransition {
        StepTransition(rise: stepChange(reduceMotion: reduceMotion).rise)
    }
}

/// A step change's transition (DESIGN §13.6): opacity in and out, and a rise
/// on the way in only. `Transition` (macOS 14) rather than `AnyTransition`,
/// so the rise it carries is readable, and the phases' offset and opacity
/// are the functions its body draws.
public struct StepTransition: Transition {
    /// How far the incoming content rises into place; 0 under Reduce Motion.
    public let rise: CGFloat

    public nonisolated init(rise: CGFloat) {
        self.rise = rise
    }

    /// Where the content sits in `phase`: `rise` below its place while it
    /// appears, in place otherwise — the outgoing content does not move.
    public nonisolated func offset(in phase: TransitionPhase) -> CGFloat {
        phase == .willAppear ? rise : 0
    }

    /// How opaque the content is in `phase`: a cross-fade either way.
    public nonisolated func opacity(in phase: TransitionPhase) -> Double {
        phase.isIdentity ? 1 : 0
    }

    public func body(content: Content, phase: TransitionPhase) -> some View {
        content
            .opacity(opacity(in: phase))
            .offset(y: offset(in: phase))
    }
}
