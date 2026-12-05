//  Keycaps.swift — keys drawn as keys (DESIGN §13).
//
//  22 pt tall, at least 22 wide, radius 5: white 6 % with a white 14 % border
//  and a white 10 % rim, the glyph 12 pt medium in white. They take glyph
//  strings ("⌃", "⇧", "K") rather than a shortcut type: GlintUI imports only
//  GlintCore (ARCHITECTURE §2.1 rule 4), so it cannot name KeyboardShortcuts;
//  the App turns a shortcut into its glyphs.

import SwiftUI

public struct Keycaps: View {
    private let glyphs: [String]

    public init(_ glyphs: [String]) {
        self.glyphs = glyphs
    }

    public var body: some View {
        DesignContextBox { design in
            HStack(spacing: Tokens.Obsidian.Picker.keycapGap) {
                ForEach(Array(glyphs.enumerated()), id: \.offset) { _, glyph in
                    Keycap(glyph: glyph, design: design)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(glyphs.joined(separator: " "))
        }
    }
}

/// One key.
struct Keycap: View {
    let glyph: String
    let design: DesignContext

    var body: some View {
        let tokens = Tokens.Obsidian.Keycap.self
        let shape = RoundedRectangle(cornerRadius: tokens.radius, style: .continuous)
        Text(glyph)
            .obsidianType(tokens.size, .medium)
            .foregroundStyle(tokens.ink.color)
            .padding(.horizontal, tokens.padding)
            .frame(minWidth: tokens.minWidth, minHeight: tokens.height, maxHeight: tokens.height)
            .background { shape.fill(tokens.fill.color) }
            .overlay {
                shape.strokeBorder(
                    design.opaqueChrome ? Tokens.Obsidian.Opaque.hairline.color : tokens.border.color,
                    lineWidth: ObsidianSurface.hairlineWidth(design)
                )
            }
            .overlay {
                if !design.opaqueChrome {
                    ObsidianRim(shape: shape, colour: tokens.innerTop, width: design.hairline, fade: tokens.radius)
                }
            }
    }
}
