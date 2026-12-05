//  ObsidianPickerLabel.swift — what a picker looks like, closed (DESIGN §13).
//
//  A 28 pt well, radius 7, black 25 % with a white 12 % border: the current
//  choice's keycaps, its name as a 12 pt medium label at white 86 %, and
//  up-down chevrons at white 62 %. Pure SwiftUI, so it is render-tested;
//  `ObsidianPickerButton` wraps it in the `Menu` that opens the choices, which
//  is AppKit-backed and is judged on screen.

import SwiftUI

public struct ObsidianPickerLabel: View {
    private let keycaps: [String]
    private let label: String

    public init(keycaps: [String], label: String) {
        self.keycaps = keycaps
        self.label = label
    }

    /// The well's shape — also what the picker's focus ring follows
    /// (`ObsidianPickerButton`).
    static var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Tokens.Obsidian.Picker.radius, style: .continuous)
    }

    public var body: some View {
        DesignContextBox { design in
            let fill = ObsidianSurface.fill(.control, design)
            let tokens = Tokens.Obsidian.Picker.self
            let shape = Self.shape
            HStack(spacing: 0) {
                if !keycaps.isEmpty {
                    Keycaps(keycaps)
                        .padding(.trailing, tokens.labelGap)
                }
                Text(label)
                    .obsidianType(tokens.labelSize, .medium, tabular: true)
                    .foregroundStyle(ObsidianSurface.ink(.strong, on: .control, design: design))
                    .lineLimit(1)
                Image(systemName: "chevron.up.chevron.down")
                    .font(.system(size: tokens.chevronSize, weight: .semibold))
                    .foregroundStyle(ObsidianSurface.ink(.chevron, on: .control, design: design))
                    .padding(.leading, tokens.chevronGap)
                    .accessibilityHidden(true)
            }
            .padding(.leading, keycaps.isEmpty ? tokens.trailingPadding : tokens.leadingPadding)
            .padding(.trailing, tokens.trailingPadding)
            .frame(height: tokens.height)
            .background {
                if let paint = fill.paint { shape.fill(paint.color) }
            }
            .overlay {
                if let border = fill.border {
                    shape.strokeBorder(border.color, lineWidth: ObsidianSurface.hairlineWidth(design))
                }
            }
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
        }
    }
}
