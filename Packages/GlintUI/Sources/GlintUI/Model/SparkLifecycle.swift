//  SparkLifecycle.swift — when the spark goes.
//
//  PLAN §3.2 as a value, for the same reason as `NoticeLifecycle`: the rules
//  live where they can be tested, and `SparkWindowController` only runs the
//  timer it is told to.

import CoreGraphics

/// The lifetime of one spark: gone **3 s** after it appears unless the user
/// reaches for it, and at once when they act anywhere else.
///
/// **What the owner saw (2026-10-04):** the spark "could be there for a long,
/// long time … I can unhighlight the text and it's still there." Two causes,
/// and both were rules rather than bugs. Nothing but the timer could end a
/// spark — a click elsewhere, typing and a cleared selection were all ignored.
/// And the timer paused while the pointer was over the spark, which it usually
/// *is*: the spark appears just past where the drag ended, so a pointer that
/// simply stopped there held it open for as long as the mouse stayed still.
///
/// So **resting is not reaching**. Hover holds the spark only once the pointer
/// has moved since it appeared; and attention elsewhere — a key or a click in
/// another app, or a scroll — ends it whatever the pointer is doing.
public struct SparkLifecycle: Sendable, Equatable {
    public enum Event: Sendable, Equatable {
        case shown(pointer: CGPoint)
        case hoverBegan(pointer: CGPoint)
        case hoverEnded
        /// `hovering` and `pointer` as they are at the moment the timer fires:
        /// a pointer that moved within the spark after arriving under it
        /// produces no new hover event, and is still reaching for it.
        case timerFired(hovering: Bool, pointer: CGPoint)
        /// A key, a click or a scroll in another app. Glint's global monitors
        /// see only other apps' events, so a click on the spark never arrives
        /// here.
        case attentionElsewhere
        /// The active Space changed — a swipe between desktops, a full-screen
        /// app entered or left, Mission Control. The spark belongs to a
        /// selection on the Space the user just left, and the window joins
        /// every Space (`.canJoinAllSpaces`), so it would otherwise follow the
        /// user onto one where nothing is selected (M6b).
        case spaceChanged
        /// The spark was clicked; the popover takes over from here.
        case activated
    }

    public enum Action: Sendable, Equatable {
        case startTimer
        case cancelTimer
        case dismiss
        case nothing
    }

    private var showing = false
    private var held = false
    private var pointerAtShow = CGPoint.zero

    public init() {}

    public var isShowing: Bool { showing }

    public mutating func handle(_ event: Event) -> Action {
        switch event {
        case let .shown(pointer):
            showing = true
            held = false
            pointerAtShow = pointer
            return .startTimer
        case let .hoverBegan(pointer):
            // A spark that arrives under a still pointer gets a hover the user
            // never made (SwiftUI reports one when the window is ordered in).
            guard showing, hasMoved(to: pointer) else { return .nothing }
            held = true
            return .cancelTimer
        case .hoverEnded:
            guard showing, held else { return .nothing }
            held = false
            return .startTimer
        case let .timerFired(hovering, pointer):
            guard showing else { return .nothing }
            if hovering, hasMoved(to: pointer) {
                // Reaching for it: wait for the pointer to leave, which starts
                // the timer again.
                held = true
                return .nothing
            }
            end()
            return .dismiss
        case .attentionElsewhere, .spaceChanged:
            guard showing else { return .nothing }
            end()
            return .dismiss
        case .activated:
            guard showing else { return .nothing }
            end()
            return .cancelTimer
        }
    }

    /// The spark went some other way — a new selection replaced it, or the
    /// session it belonged to ended. Nothing that arrives afterwards may act.
    public mutating func end() {
        showing = false
        held = false
    }

    /// Further than the dwell tolerance from where the pointer was when the
    /// spark appeared — the same 2 pt that decides whether the pointer has
    /// "rested" before a spark is offered at all (`motion.sparkDwellTolerance`).
    private func hasMoved(to pointer: CGPoint) -> Bool {
        let dx = pointer.x - pointerAtShow.x
        let dy = pointer.y - pointerAtShow.y
        return (dx * dx + dy * dy).squareRoot() > Tokens.Motion.sparkDwellTolerance
    }
}
