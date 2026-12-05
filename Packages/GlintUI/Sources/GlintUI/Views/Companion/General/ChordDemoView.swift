//  ChordDemoView.swift — the shortcut, shown once (owner, 2026-11-12; DESIGN
//  decision 256): ⌃Space by default, or the chord the user recorded.
//
//  `TapDemoView`'s sibling. The chord's keys stand as keycaps — a modifier's
//  glyph on a square cap, a named key such as `Space` on a wide one — and are
//  pressed once as a hand presses them: the modifiers go down, then the key,
//  then all come up. Once when the step appears and again on `Replay` (a new
//  `replay` value); it never loops, as nothing in the companion does (DESIGN
//  §7, `MotionBudgetGrepTests`). Under Reduce Motion nothing moves: the keys
//  stand as a storyboard, a modifier captioned `Hold` and the key `Press`.

import GlintCore
import SwiftUI

public struct ChordDemoView: View {
    private let chord: ChordLabel
    private let replay: Int

    /// Whether the modifiers, and then the key, are down now.
    @State private var modifiersDown = false
    @State private var keyDown = false

    /// `replay` plays the demo again each time it changes.
    public init(chord: ChordLabel, replay: Int = 0) {
        self.chord = chord
        self.replay = replay
    }

    public var body: some View {
        DesignContextBox { design in
            HStack(alignment: .top, spacing: TapDemoView.gap) {
                ForEach(chord.keycaps.indices, id: \.self) { index in
                    let isKey = index == chord.keycaps.count - 1
                    VStack(spacing: 6) {
                        key(chord.keycaps[index], down: isKey ? keyDown : modifiersDown, design: design)
                        if design.reduceMotion {
                            Text(isKey ? Copy.General.pressKey : Copy.General.holdModifier)
                                .obsidianType(Tokens.Obsidian.WarningLine.size, .medium,
                                              tracking: Tokens.Obsidian.Section.labelTracking, uppercase: true)
                                .foregroundStyle(ObsidianSurface.ink(.readout, on: .base, design: design))
                        }
                    }
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Copy.General.demoLabel(chord))
            .task(id: replay) {
                guard !design.reduceMotion else { return }
                await play()
            }
        }
    }

    /// The modifiers down, the key down, then all up. Cancelled with the view.
    private func play() async {
        modifiersDown = false
        keyDown = false
        try? await Task.sleep(for: TapDemoView.lead)
        guard !Task.isCancelled else { return }
        modifiersDown = !chord.modifiers.isEmpty
        try? await Task.sleep(for: Self.beforeKey)
        guard !Task.isCancelled else { return }
        keyDown = true
        try? await Task.sleep(for: Self.hold)
        guard !Task.isCancelled else { return }
        keyDown = false
        modifiersDown = false
    }

    private func key(_ label: String, down: Bool, design: DesignContext) -> some View {
        let shape = RoundedRectangle(cornerRadius: TapDemoView.radius, style: .continuous)
        let named = Self.isNamed(label)
        return Text(label)
            .font(Tokens.Obsidian.font(named ? Self.namedSize : TapDemoView.glyphSize, .medium))
            .foregroundStyle(Tokens.Obsidian.Keycap.ink.color)
            .lineLimit(1)
            .frame(width: named ? Self.namedWidth : TapDemoView.side, height: TapDemoView.side)
            .background { shape.fill((down ? TapDemoView.downFill : Tokens.Obsidian.Keycap.fill).color) }
            .overlay {
                shape.strokeBorder(
                    design.opaqueChrome ? Tokens.Obsidian.Opaque.hairline.color
                        : (down ? TapDemoView.downBorder : Tokens.Obsidian.Keycap.border).color,
                    lineWidth: ObsidianSurface.hairlineWidth(design)
                )
            }
            .scaleEffect(down ? Tokens.Motion.scale(TapDemoView.downScale, reduceMotion: design.reduceMotion) : 1)
            .offset(y: down ? 1 : 0)
            .animation(Tokens.Motion.press(reduceMotion: design.reduceMotion), value: down)
    }

    /// A key named in a word — `Space`, `F5` — rather than drawn as a glyph.
    static func isNamed(_ label: String) -> Bool {
        label.count > 1
    }

    // MARK: - Measures (not in the mockups)

    /// A named key's cap: twice a square one, as a space bar is wider.
    static let namedWidth: CGFloat = TapDemoView.side * 2
    static let namedSize: CGFloat = 15
    /// The modifiers held before the key goes down.
    static let beforeKey: Duration = .milliseconds(160)
    /// Both down together.
    static let hold: Duration = .milliseconds(220)
}
