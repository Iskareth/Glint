//  LibraryKit.swift — what the Library's views share (M6a lane L): Settings ›
//  Voice's screens, onboarding's Your skills and Settings › Actions.
//
//  Built from K1's kit and tokens only — its type, inks, wells and focus ring
//  — so the panes read as the rest of the companion window: a paragraph and
//  a quiet line, the `‹` link back, a panel row that opens something, a
//  one-line field and the well a text view sits in. Nothing here is wider
//  than the column it is given.

import SwiftUI

/// The Library's type and spacing, from K1's tokens.
enum LibraryLayout {
    /// Between the blocks of a screen: K1's section spacing.
    static let blockSpacing = Tokens.Obsidian.Section.spacing
    /// Between a paragraph's lines of one block.
    static let lineSpacing: CGFloat = 6
    /// The guide field's fixed height; it scrolls inside itself (D27).
    static let guideHeight: CGFloat = 180
    /// The preview's fixed height; it scrolls inside itself (D27).
    static let previewHeight: CGFloat = 200
    /// A text field's width in a panel row.
    static let fieldWidth: CGFloat = 300
    /// Between buttons in a row.
    static let buttonGap: CGFloat = 8
}

/// A paragraph on the base: 13/17 at the strong ink.
struct LibraryParagraph: View {
    let text: String

    var body: some View {
        DesignContextBox { design in
            Text(text)
                .obsidianType(Tokens.Obsidian.Panel.titleSize, lineHeight: Tokens.Obsidian.Panel.titleLineHeight)
                .foregroundStyle(ObsidianSurface.ink(.strong, on: .base, design: design))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// A quiet line on `layer`: 11/15 at the detail ink (D40).
struct LibraryQuietLine: View {
    let text: String
    var layer: ObsidianLayer = .base

    var body: some View {
        DesignContextBox { design in
            Text(text)
                .obsidianType(Tokens.Obsidian.WarningLine.size, lineHeight: Tokens.Obsidian.WarningLine.lineHeight)
                .foregroundStyle(ObsidianSurface.ink(.detail, on: layer, design: design))
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// `‹ Voices`, `‹ Skills`: the kit's link with a leading chevron.
struct LibraryBackLink: View {
    let title: String
    let action: @MainActor () -> Void

    var body: some View {
        Button { action() } label: {
            HStack(spacing: 3) {
                Image(systemName: "chevron.left")
                    .font(.system(size: Tokens.Obsidian.WarningLine.linkSize - 1, weight: .semibold))
                    .accessibilityHidden(true)
                Text(title)
            }
        }
        .buttonStyle(ObsidianButtonStyle(.link, on: .base))
        .accessibilityLabel(title)
        .fixedSize()
    }
}

/// A panel row that opens something — a voice's editor, a skill's preview:
/// the whole row is the button, it dims while pressed, and it draws the
/// companion's focus ring (DESIGN §13.3).
struct LibraryRowButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        LibraryRowButtonBody(label: configuration.label, isPressed: configuration.isPressed)
    }
}

private struct LibraryRowButtonBody<Label: View>: View {
    let label: Label
    let isPressed: Bool
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Obsidian.Panel.radius, style: .continuous)
        label
            .contentShape(Rectangle())
            .background { if isPressed { Rectangle().fill(Tokens.Obsidian.Panel.fill.color) } }
            .focusEffectDisabled()
            .obsidianFocusRing(shape.inset(by: Tokens.Obsidian.Focus.outset),
                               isFocused: isFocused)
    }
}

/// The chevron at a row's trailing edge: the row opens something.
struct LibraryRowChevron: View {
    var body: some View {
        DesignContextBox { design in
            Image(systemName: "chevron.right")
                .font(.system(size: Tokens.Obsidian.Picker.chevronSize, weight: .semibold))
                .foregroundStyle(ObsidianSurface.ink(.chevron, on: .panel, design: design))
                .accessibilityHidden(true)
        }
    }
}

/// A one-line text field in a panel row, in the picker's well.
struct LibraryTextField: View {
    let label: String
    @Binding var text: String
    @FocusState private var focused: Bool

    var body: some View {
        DesignContextBox { design in
            let tokens = Tokens.Obsidian.Picker.self
            let shape = RoundedRectangle(cornerRadius: tokens.radius, style: .continuous)
            TextField(label, text: $text)
                .textFieldStyle(.plain)
                .labelsHidden()
                .obsidianType(Tokens.Obsidian.Panel.titleSize)
                .foregroundStyle(ObsidianSurface.ink(.row, on: .control, design: design))
                .padding(.horizontal, tokens.trailingPadding)
                .frame(height: tokens.height)
                .background { shape.fill(design.opaqueChrome ? Tokens.Obsidian.Opaque.root.color : tokens.fill.color) }
                .overlay {
                    shape.strokeBorder(design.opaqueChrome ? Tokens.Obsidian.Opaque.hairline.color : tokens.border.color,
                                       lineWidth: ObsidianSurface.hairlineWidth(design))
                }
                .focused($focused)
                .focusEffectDisabled()
                .obsidianFocusRing(shape, isFocused: focused)
                .accessibilityLabel(label)
        }
    }
}

/// The well a text view sits in — the guide field, the preview: the
/// picker's fill and border, at a fixed height.
struct LibraryTextWell<Content: View>: View {
    let height: CGFloat
    @ViewBuilder let content: () -> Content

    var body: some View {
        DesignContextBox { design in
            let tokens = Tokens.Obsidian.Picker.self
            let shape = RoundedRectangle(cornerRadius: tokens.radius, style: .continuous)
            content()
                .frame(maxWidth: .infinity)
                .frame(height: height)
                .clipShape(shape)
                .background { shape.fill(design.opaqueChrome ? Tokens.Obsidian.Opaque.root.color : tokens.fill.color) }
                .overlay {
                    shape.strokeBorder(design.opaqueChrome ? Tokens.Obsidian.Opaque.hairline.color : tokens.border.color,
                                       lineWidth: ObsidianSurface.hairlineWidth(design))
                }
        }
    }
}
