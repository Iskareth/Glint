//  AppearancePane.swift — Settings › Appearance in the companion's Obsidian
//  kit (M10a lane P2; DESIGN decisions 306, 307, 328).
//
//  The glass's clearness as three segments, and the text size as `A−`, the
//  size in percent and `A+`, with the sentence that the popover's ⌘− / ⌘+ /
//  ⌘0 do the same. Under Reduce Transparency or Increase Contrast the glass
//  is solid whatever is chosen, and the pane says so.

import GlintCore
import SwiftUI

public struct AppearancePane: View {
    private let state: AppearanceState

    public init(state: AppearanceState) {
        self.state = state
    }

    private typealias Words = Copy.Appearance

    public var body: some View {
        DesignContextBox { design in
            VStack(alignment: .leading, spacing: Tokens.Obsidian.Section.spacing) {
                ObsidianSection(title: Words.glassHeading) {
                    ObsidianPanel {
                        ObsidianRow(title: Words.glassHeading, detail: Words.glassDetail) {
                            ObsidianSegmented(
                                selection: Binding(get: { state.clearness }, set: { state.choose($0) }),
                                options: GlassClearness.allCases.map { .init($0, title: Words.clearness($0)) },
                                label: Words.glassHeading
                            )
                        }
                    }
                    if design.opaqueChrome { AppearanceSentence(Words.glassSolid) }
                }
                ObsidianSection(title: Words.textSizeHeading) {
                    ObsidianPanel {
                        ObsidianRow(title: Words.textSizeHeading, detail: Words.textSizeDetail) {
                            HStack(spacing: 8) {
                                Button(Words.smaller) { state.change(.smaller) }
                                    .buttonStyle(ObsidianButtonStyle(.secondary))
                                    .disabled(!state.canShrink)
                                    .accessibilityLabel(Words.smallerLabel)
                                Text(verbatim: Words.percent(state.textScale))
                                    .obsidianType(13, .medium)
                                    .monospacedDigit()
                                    .frame(minWidth: 48)
                                    .accessibilityLabel(Words.textSizeHeading)
                                    .accessibilityValue(Words.percent(state.textScale))
                                Button(Words.larger) { state.change(.larger) }
                                    .buttonStyle(ObsidianButtonStyle(.secondary))
                                    .disabled(!state.canGrow)
                                    .accessibilityLabel(Words.largerLabel)
                            }
                            .fixedSize()
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A sentence under a section's panel.
private struct AppearanceSentence: View {
    private let text: String

    init(_ text: String) {
        self.text = text
    }

    var body: some View {
        DesignContextBox { design in
            let tokens = Tokens.Obsidian.WarningLine.self
            Text(text)
                .obsidianType(tokens.size, lineHeight: tokens.lineHeight)
                .foregroundStyle(ObsidianSurface.ink(.detail, on: .base, design: design))
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, Tokens.Obsidian.Section.labelInset)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
