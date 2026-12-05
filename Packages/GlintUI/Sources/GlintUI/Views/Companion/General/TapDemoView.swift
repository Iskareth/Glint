//  TapDemoView.swift — the double tap, shown once (M6a; PLAN §3.7's "demo
//  animation", onboarding research §7.4).
//
//  Two large keycaps of the chosen modifier press one after the other, once,
//  when the step appears, and again on `Replay` — a new `replay` value. It
//  never loops: nothing in the companion does (DESIGN §7,
//  `MotionBudgetGrepTests`). Under Reduce Motion nothing moves: the two keys
//  stand as a storyboard, each captioned with what to do.

import GlintCore
import SwiftUI

public struct TapDemoView: View {
    private let modifier: DoubleTapModifier
    private let replay: Int

    /// The key down now, 0 or 1, or nil while both are up.
    @State private var pressed: Int?

    /// `replay` plays the demo again each time it changes.
    public init(modifier: DoubleTapModifier, replay: Int = 0) {
        self.modifier = modifier
        self.replay = replay
    }

    public var body: some View {
        DesignContextBox { design in
            HStack(alignment: .top, spacing: Self.gap) {
                ForEach(0 ..< 2, id: \.self) { index in
                    VStack(spacing: 6) {
                        key(index, design: design)
                        if design.reduceMotion {
                            Text(Self.captions[index])
                                .obsidianType(Tokens.Obsidian.WarningLine.size, .medium,
                                              tracking: Tokens.Obsidian.Section.labelTracking, uppercase: true)
                                .foregroundStyle(ObsidianSurface.ink(.readout, on: .base, design: design))
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Copy.General.demoLabel(modifier))
            .task(id: replay) {
                guard !design.reduceMotion else { return }
                await play()
            }
        }
    }

    /// One press of each key, then both up. Cancelled with the view.
    private func play() async {
        pressed = nil
        for index in 0 ..< 2 {
            try? await Task.sleep(for: index == 0 ? Self.lead : Self.between)
            guard !Task.isCancelled else { return }
            pressed = index
            try? await Task.sleep(for: Self.hold)
            guard !Task.isCancelled else { return }
            pressed = nil
        }
    }

    private func key(_ index: Int, design: DesignContext) -> some View {
        let shape = RoundedRectangle(cornerRadius: Self.radius, style: .continuous)
        let down = pressed == index
        return Text(modifier.symbol)
            .font(Tokens.Obsidian.font(Self.glyphSize, .medium))
            .foregroundStyle(Tokens.Obsidian.Keycap.ink.color)
            .frame(width: Self.side, height: Self.side)
            .background { shape.fill((down ? Self.downFill : Tokens.Obsidian.Keycap.fill).color) }
            .overlay {
                shape.strokeBorder(
                    design.opaqueChrome ? Tokens.Obsidian.Opaque.hairline.color
                        : (down ? Self.downBorder : Tokens.Obsidian.Keycap.border).color,
                    lineWidth: ObsidianSurface.hairlineWidth(design)
                )
            }
            .scaleEffect(down ? Tokens.Motion.scale(Self.downScale, reduceMotion: design.reduceMotion) : 1)
            .offset(y: down ? 1 : 0)
            .animation(Tokens.Motion.press(reduceMotion: design.reduceMotion), value: down)
    }

    // MARK: - Measures (not in the mockups)

    static let side: CGFloat = 52
    static let radius: CGFloat = 10
    static let glyphSize: CGFloat = 24
    static let gap: CGFloat = 12
    static let downScale: CGFloat = 0.92
    static let downFill = ObsidianRGBA.white(0.16)
    static let downBorder = ObsidianRGBA.white(0.40)
    /// Before the first press, so the eye has found the keys.
    static let lead: Duration = .milliseconds(450)
    static let hold: Duration = .milliseconds(140)
    /// Release to the second press: well inside the detector's 300 ms gap.
    static let between: Duration = .milliseconds(120)
    /// The storyboard's captions under Reduce Motion, drawn uppercase.
    static let captions = [Copy.General.tapOnce, Copy.General.tapAgain]
}
