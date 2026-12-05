//  SettingsLight.swift — the settings light, drawn (DESIGN decision 354).
//
//  One pass of Glint's light over one place, at one moment, then nothing:
//  `CompanionGlint` says where and when; this draws it. Two ways, by what the
//  place is:
//
//    · `settingsLightSheen` — over words drawn well below full white: the
//      band, white, through their glyphs only (`Tokens.Obsidian.SettingsLight
//      .sheen`). The rail's `SETTINGS`.
//    · `settingsLightWash` — over glass: the band at
//      `Tokens.Obsidian.SettingsLight.wash`, inside the place's own shape.
//      The chosen row, and a pane's title's line — words already near white,
//      which a sheen through them would not show.
//
//  The band is the thinking shimmer's (`SparkGlyph.sweepStops`), leading to
//  trailing. **The per-frame clock exists only during a pass**: from the
//  moment until `CompanionGlint.length` has gone, while the light moves
//  (`CompanionGlint.isMoving` — never under Reduce Motion, never off screen);
//  otherwise nothing is drawn and nothing ticks (`MotionBudgetGrepTests`).

import SwiftUI

/// A phase to draw the light at instead of running its clock: the renders and
/// the tests, which cannot wait for a pass. Nil — always, in the app — runs
/// the clock.
public struct SettingsLightFrozenPhaseKey: EnvironmentKey {
    public static let defaultValue: Double? = nil
}

public extension EnvironmentValues {
    var settingsLightFrozenPhase: Double? {
        get { self[SettingsLightFrozenPhaseKey.self] }
        set { self[SettingsLightFrozenPhaseKey.self] = newValue }
    }
}

extension View {
    /// The light through this view's own glyphs, when `pass` is one.
    func settingsLightSheen(_ pass: CompanionGlint.Pass?) -> some View {
        overlay {
            SettingsLightClock(pass: pass) { phase in
                SettingsLightBand.gradient(phase: phase, ink: Tokens.Obsidian.SettingsLight.sheen)
                    .mask { self }
            }
        }
    }

    /// The light over `shape`, behind this view, when `pass` is one.
    func settingsLightWash(_ pass: CompanionGlint.Pass?, in shape: some Shape) -> some View {
        background {
            SettingsLightClock(pass: pass) { phase in
                shape.fill(SettingsLightBand.gradient(phase: phase, ink: Tokens.Obsidian.SettingsLight.wash))
            }
        }
    }
}

/// The band at a phase, in one ink: clear, the ink, clear.
enum SettingsLightBand {
    static func gradient(phase: Double, ink: ObsidianRGBA) -> LinearGradient {
        LinearGradient(
            // The shimmer's three stops — clear, the light, clear — in this
            // ink: the middle one is the light.
            stops: SparkGlyph.sweepStops(phase: phase).enumerated().map { index, stop in
                Gradient.Stop(color: (index == 1 ? ink : ink.with(alpha: 0)).color, location: stop.location)
            },
            startPoint: MarkGeometry.sweep.start,
            endPoint: MarkGeometry.sweep.end
        )
    }
}

/// The clock of one pass: the band at each frame's phase while the pass
/// runs, nothing before and after.
struct SettingsLightClock<Band: View>: View {
    let pass: CompanionGlint.Pass?
    @ViewBuilder let band: (Double) -> Band

    @Environment(\.glintOnScreen) private var onScreen
    @Environment(\.settingsLightFrozenPhase) private var frozenPhase
    /// When this pass's moment came; nil when no pass is under way here.
    @State private var startedAt: Date?

    var body: some View {
        DesignContextBox { design in
            let moving = CompanionGlint.isMoving(reduceMotion: design.reduceMotion, onScreen: onScreen)
            Group {
                if let frozenPhase, pass != nil, moving {
                    band(frozenPhase)
                } else if let startedAt, moving {
                    TimelineView(.animation(minimumInterval: nil, paused: !moving)) { context in
                        if let phase = CompanionGlint.phase(elapsed: context.date.timeIntervalSince(startedAt)) {
                            band(phase)
                        }
                    }
                }
            }
            .allowsHitTesting(false)
            .accessibilityHidden(true)
            .task(id: pass?.id) {
                // A new pass, or none: the last one's clock goes either way.
                startedAt = nil
                guard pass != nil else { return }
                startedAt = Date()
                do {
                    try await Task.sleep(for: .seconds(CompanionGlint.length))
                } catch {
                    return // A newer pass replaced this one; its own task runs it.
                }
                startedAt = nil
            }
        }
    }
}
