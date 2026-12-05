//  ShortcutField.swift — what the shortcut recorder looks like (M6a, D14;
//  DESIGN §13).
//
//  The recorder itself is App's (`ShortcutRecorder`, an `NSView` that takes
//  first responder and a local key monitor), which `ImageRenderer` cannot
//  draw; this is its face, pure SwiftUI, so it is render-tested and the App
//  view only hosts it. Three faces:
//
//    · empty — K1's `Record` control: a dashed border, a record glyph and
//      `RECORD SHORTCUT` at the panel's quiet ink;
//    · a chord — its keycaps, as macOS menus write it (`ChordLabel`);
//    · recording — the dashed border lit, a filled record glyph and `TYPE A
//      SHORTCUT`, so the user sees every key now goes here.
//
//  It draws no button of its own: a click anywhere on it is the recorder's.
//  Focus is passed in, because the first responder is the `NSView`'s, and
//  the companion's luminance ring drawn around whichever face is showing.

import GlintCore
import SwiftUI

public struct ShortcutField: View {
    private let chord: ChordLabel?
    private let isRecording: Bool
    private let isFocused: Bool

    @Environment(\.isEnabled) private var isEnabled

    public init(chord: ChordLabel?, isRecording: Bool, isFocused: Bool = false) {
        self.chord = chord
        self.isRecording = isRecording
        self.isFocused = isFocused
    }

    public var body: some View {
        DesignContextBox { design in
            let tokens = Tokens.Obsidian.Record.self
            let shape = RoundedRectangle(cornerRadius: tokens.radius, style: .continuous)
            face(design)
                .frame(minHeight: tokens.height, maxHeight: tokens.height)
                .contentShape(shape)
                .opacity(isEnabled ? 1 : Tokens.Obsidian.Ink.disabledControl)
                .obsidianFocusRing(shape, isFocused: isFocused && isEnabled)
                .fixedSize()
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(accessibilityText)
                .accessibilityAddTraits(.isButton)
        }
    }

    @ViewBuilder
    private func face(_ design: DesignContext) -> some View {
        if isRecording {
            recordStyle(design, glyph: "record.circle.fill", title: Copy.General.typeShortcut, lit: true)
        } else if let chord {
            Keycaps(chord.keycaps)
        } else {
            recordStyle(design, glyph: "record.circle", title: Copy.General.recordShortcut, lit: false)
        }
    }

    /// K1's `Record` look, its border lit while recording.
    private func recordStyle(_ design: DesignContext, glyph: String, title: String, lit: Bool) -> some View {
        let tokens = Tokens.Obsidian.Record.self
        let shape = RoundedRectangle(cornerRadius: tokens.radius, style: .continuous)
        let ink = ObsidianSurface.ink(lit ? .selected : (isEnabled ? .control : .disabled), on: .panel, design: design)
        let border: Color = if design.opaqueChrome {
            Tokens.Obsidian.Opaque.hairline.color
        } else if lit {
            Tokens.Obsidian.Ink.selected.whiteColor
        } else {
            tokens.border.color
        }
        return HStack(spacing: tokens.glyphGap) {
            Image(systemName: glyph)
                .font(.system(size: tokens.glyphSize))
                .accessibilityHidden(true)
            Text(title)
        }
        .obsidianType(tokens.labelSize, .semibold, tracking: tokens.labelTracking, uppercase: true)
        .foregroundStyle(ink)
        .padding(.horizontal, tokens.padding)
        .frame(minHeight: tokens.height, maxHeight: tokens.height)
        .overlay {
            shape.strokeBorder(border, style: StrokeStyle(lineWidth: ObsidianSurface.hairlineWidth(design),
                                                          dash: tokens.dash))
        }
    }

    private var accessibilityText: String {
        if isRecording { return Copy.General.typeShortcut }
        return chord?.text ?? Copy.General.recordShortcut
    }
}
