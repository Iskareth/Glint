//  EdgeLightView.swift — Glint's light along the edge of the bar and the card
//  (M10a lane P1; the plan's §1 steps 1 and 4; DESIGN decisions 308, 315).
//
//  One thin faint line with no blur — never a glow: a brief sweep when the
//  popover opens, a turn every 2.2 s while Claude works, a still faint line
//  under Reduce Motion, and nothing while the panel is hidden
//  (`EdgeLightPhase`, a tested value). It is the popover's one moving
//  indicator while Claude works, so the status line under it is plain text.
//
//  The open's sweep is **one finite animation** of the head's angle. The turn
//  is the one per-frame clock this file owns, `TimelineView(.animation)`,
//  paused whenever the light does not turn — Reduce Motion, idle, hidden —
//  and admitted by name in `MotionBudgetGrepTests` (M6b: no clock in a
//  hidden window).

import SwiftUI

/// The light's look: the glass probe's, made monochrome.
enum EdgeLightLook {
    /// The head: transparent for most of the turn, then a faint tail and a
    /// white head (the study's conic gradient).
    static var stops: [Gradient.Stop] {
        [
            .init(color: .clear, location: 0),
            .init(color: .clear, location: 290.0 / 360),
            .init(color: .white.opacity(0.15), location: 310.0 / 360),
            .init(color: .white, location: 342.0 / 360),
            .init(color: .clear, location: 1),
        ]
    }

    /// Where the sweep's head starts and ends, as CSS measures a conic
    /// gradient: from twelve o'clock, clockwise.
    static let sweepFrom: Double = -30
    static let sweepTo: Double = 330

    /// The sweep's keyframes — in by 12 %, 0.9 at 80 %, out at the end —
    /// read off how far the head has travelled.
    static func sweepOpacity(_ progress: Double) -> Double {
        if progress < 0.12 { return progress / 0.12 }
        if progress < 0.8 { return 1 - 0.1 * (progress - 0.12) / 0.68 }
        return max(0, 0.9 * (1 - (progress - 0.8) / 0.2))
    }

    /// The turning head's angle at `seconds`, one turn a period.
    static func turnDegrees(at seconds: TimeInterval) -> Double {
        let period = Tokens.Motion.Spotlight.edgeLightPeriod
        return (seconds.truncatingRemainder(dividingBy: period) / period) * 360
    }
}

struct EdgeLightView: View {
    let phase: EdgeLightPhase
    let cornerRadius: CGFloat

    @State private var sweepDegrees = EdgeLightLook.sweepFrom

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        Group {
            switch phase {
            case .off:
                Color.clear
            case .still:
                shape.strokeBorder(Color.white.opacity(EdgeLight.stillOpacity), lineWidth: EdgeLight.width)
            case .sweep:
                EdgeArc(degrees: sweepDegrees, fadesAlongSweep: true, cornerRadius: cornerRadius)
                    .task {
                        // Drawn at its start first, then moved once.
                        sweepDegrees = EdgeLightLook.sweepFrom
                        try? await Task.sleep(for: .milliseconds(16))
                        withAnimation(.timingCurve(0.45, 0.05, 0.35, 1,
                                                   duration: Tokens.Motion.Spotlight.edgeSweepDuration)) {
                            sweepDegrees = EdgeLightLook.sweepTo
                        }
                    }
            case .turning:
                let isMoving = phase.isMoving
                TimelineView(.animation(minimumInterval: nil, paused: !isMoving)) { context in
                    EdgeArc(degrees: EdgeLightLook.turnDegrees(at: context.date.timeIntervalSinceReferenceDate),
                            fadesAlongSweep: false, cornerRadius: cornerRadius)
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The light's head at `degrees`. `Animatable`, so the open's one animation
/// is interpolated frame by frame for its 500 ms and then stops.
struct EdgeArc: View, Animatable {
    var degrees: Double
    let fadesAlongSweep: Bool
    let cornerRadius: CGFloat

    nonisolated var animatableData: Double {
        get { degrees }
        set { degrees = newValue }
    }

    var body: some View {
        let span = EdgeLightLook.sweepTo - EdgeLightLook.sweepFrom
        let progress = min(1, max(0, (degrees - EdgeLightLook.sweepFrom) / span))
        let opacity = fadesAlongSweep
            ? EdgeLight.sweepPeak * EdgeLightLook.sweepOpacity(progress)
            : EdgeLight.streamOpacity
        // SwiftUI measures from three o'clock; the study from twelve.
        let gradient = AngularGradient(stops: EdgeLightLook.stops, center: .center,
                                       startAngle: .degrees(degrees - 90), endAngle: .degrees(degrees + 270))
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .strokeBorder(gradient, lineWidth: EdgeLight.width)
            .opacity(opacity)
    }
}
