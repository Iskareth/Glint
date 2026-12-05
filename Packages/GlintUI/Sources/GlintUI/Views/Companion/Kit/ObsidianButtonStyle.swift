//  ObsidianButtonStyle.swift — the companion's four buttons (DESIGN §13).
//
//  · `.primary` — a rounded rectangle, 168×32 at least, a luminance-only
//    vertical fill from white 96 % to `#E4E4EA` at 92 % (D42: no hue anywhere in
//    the window's chrome), ink-dark 13 pt semibold, a white inner top line, a
//    black 40 % outer ring, a soft white glow and a drop shadow, and a trailing
//    return glyph at 55 % — the primary action is the one ⏎ runs.
//  · `.secondary` — not in the mockup: keycap material at the picker's height,
//    with the primary's corner (`ButtonShape`), so the two read as one family.
//  · `.link` — 11 pt semibold at white 92 %, underlined at white 30 %.
//  · `.record` — the shortcut recorder's control: a dashed white 26 % border,
//    10 pt semibold uppercase at the panel's quiet ink (D40: .70 inside a
//    panel), with a record glyph.
//
//  Press scales by `motion.pressScale` on `motion.press`, and Reduce Motion
//  keeps only the change of fill (DESIGN §7.1's chip press). A focused button
//  draws the companion's luminance ring, not the accent (`ObsidianFocusRing`).

import SwiftUI

public struct ObsidianButtonStyle: ButtonStyle {
    public enum Kind: Sendable, Equatable {
        case primary, secondary, link, record
    }

    private let kind: Kind
    private let layer: ObsidianLayer
    private let returnGlyph: Bool

    /// `layer` is the surface the button sits on, which sets its quiet ink;
    /// `returnGlyph` draws the primary button's trailing ⏎.
    public init(_ kind: Kind, on layer: ObsidianLayer = .panel, returnGlyph: Bool = true) {
        self.kind = kind
        self.layer = layer
        self.returnGlyph = returnGlyph
    }

    public func makeBody(configuration: Configuration) -> some View {
        ObsidianButtonBody(
            kind: kind,
            layer: layer,
            returnGlyph: returnGlyph,
            label: configuration.label,
            isPressed: configuration.isPressed
        )
    }
}

struct ObsidianButtonBody<Label: View>: View {
    let kind: ObsidianButtonStyle.Kind
    let layer: ObsidianLayer
    let returnGlyph: Bool
    let label: Label
    let isPressed: Bool

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        DesignContextBox { design in
            styled(design)
                .scaleEffect(isPressed
                    ? Tokens.Motion.scale(Tokens.Motion.pressScale, reduceMotion: design.reduceMotion)
                    : 1)
                .animation(Tokens.Motion.press(reduceMotion: design.reduceMotion), value: isPressed)
                .focusEffectDisabled()
        }
    }

    @ViewBuilder
    private func styled(_ design: DesignContext) -> some View {
        switch kind {
        case .primary: primary(design)
        case .secondary: secondary(design)
        case .link: link(design)
        case .record: record(design)
        }
    }

    private func primary(_ design: DesignContext) -> some View {
        let tokens = Tokens.Obsidian.PrimaryButton.self
        let shape = RoundedRectangle(cornerRadius: tokens.radius, style: .continuous)
        return HStack(spacing: tokens.glyphGap) {
            label
            if returnGlyph {
                Image(systemName: "return")
                    .font(.system(size: tokens.returnGlyphSize))
                    .opacity(tokens.returnGlyphOpacity)
                    .accessibilityHidden(true)
            }
        }
        .obsidianType(tokens.labelSize, .semibold)
        .foregroundStyle(tokens.ink.color)
        .padding(.horizontal, tokens.padding)
        .frame(minWidth: tokens.size.width, minHeight: tokens.size.height, maxHeight: tokens.size.height)
        .background {
            shape
                .fill(LinearGradient(colors: [tokens.fillTop.color, tokens.fillBottom.color],
                                     startPoint: .top, endPoint: .bottom))
                .opacity(isPressed ? 0.92 : 1)
                .shadow(color: design.opaqueChrome ? .clear : tokens.glow.color, radius: tokens.glowRadius / 2)
                .shadow(color: tokens.shadow.color, radius: tokens.shadowBlur / 2, x: 0, y: tokens.shadowY)
        }
        .overlay {
            ObsidianRim(shape: shape, colour: tokens.innerTop, width: design.hairline, fade: tokens.radius)
        }
        .overlay {
            shape.inset(by: -0.5).stroke(tokens.outerRing.color, lineWidth: 1)
        }
        .opacity(isEnabled ? 1 : Tokens.Obsidian.Ink.disabledControl)
        .obsidianFocusRing(shape, isFocused: isFocused)
    }

    private func secondary(_ design: DesignContext) -> some View {
        let tokens = Tokens.Obsidian.SecondaryButton.self
        let shape = RoundedRectangle(cornerRadius: tokens.radius, style: .continuous)
        return label
            .obsidianType(tokens.labelSize, .medium)
            .foregroundStyle(ObsidianSurface.ink(isEnabled ? .row : .disabled, on: layer, design: design))
            .padding(.horizontal, tokens.padding)
            .frame(minHeight: tokens.height, maxHeight: tokens.height)
            .background { shape.fill((isPressed ? tokens.fillPressed : tokens.fill).color) }
            .overlay {
                shape.strokeBorder(
                    design.opaqueChrome ? Tokens.Obsidian.Opaque.hairline.color : tokens.border.color,
                    lineWidth: ObsidianSurface.hairlineWidth(design)
                )
            }
            .obsidianFocusRing(shape, isFocused: isFocused)
    }

    private func link(_ design: DesignContext) -> some View {
        let tokens = Tokens.Obsidian.WarningLine.self
        return label
            .obsidianType(tokens.linkSize, .semibold)
            .foregroundStyle(isEnabled ? tokens.linkInk.whiteColor
                : ObsidianSurface.ink(.disabled, on: layer, design: design))
            .underline(true, color: tokens.underline.color)
            .obsidianFocusRing(RoundedRectangle(cornerRadius: 3, style: .continuous), isFocused: isFocused)
    }

    private func record(_ design: DesignContext) -> some View {
        let tokens = Tokens.Obsidian.Record.self
        let shape = RoundedRectangle(cornerRadius: tokens.radius, style: .continuous)
        return HStack(spacing: tokens.glyphGap) {
            Image(systemName: "record.circle")
                .font(.system(size: tokens.glyphSize))
                .accessibilityHidden(true)
            label
        }
        .obsidianType(tokens.labelSize, .semibold, tracking: tokens.labelTracking, uppercase: true)
        .foregroundStyle(ObsidianSurface.ink(isEnabled ? .control : .disabled, on: layer, design: design))
        .padding(.horizontal, tokens.padding)
        .frame(minHeight: tokens.height, maxHeight: tokens.height)
        .overlay {
            shape.strokeBorder(
                design.opaqueChrome ? Tokens.Obsidian.Opaque.hairline.color : tokens.border.color,
                style: StrokeStyle(lineWidth: ObsidianSurface.hairlineWidth(design), dash: tokens.dash)
            )
        }
        .contentShape(shape)
        .obsidianFocusRing(shape, isFocused: isFocused)
    }
}
