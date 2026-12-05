//  ObsidianSection.swift — a section of a Settings pane: an uppercase label
//  over its panel (DESIGN §13).
//
//  The label is 10 pt semibold, tracking .8, uppercase by rendering (D4), at
//  white 66 % on the base (D40: the mockup's .58 measured under 4.5:1 at the
//  glass's bright end), 8 pt above the panel. Sections stack 20 pt apart:
//  `VStack(spacing: Tokens.Obsidian.Section.spacing)`.

import SwiftUI

public struct ObsidianSection<Content: View>: View {
    private let title: String
    private let content: Content

    public init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    public var body: some View {
        DesignContextBox { design in
            VStack(alignment: .leading, spacing: Tokens.Obsidian.Section.labelToPanel) {
                Text(title)
                    .obsidianType(Tokens.Obsidian.Section.labelSize, .semibold,
                                  tracking: Tokens.Obsidian.Section.labelTracking, uppercase: true)
                    .foregroundStyle(ObsidianSurface.ink(.readout, on: .base, design: design))
                    .padding(.leading, Tokens.Obsidian.Section.labelInset)
                    .accessibilityAddTraits(.isHeader)
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
