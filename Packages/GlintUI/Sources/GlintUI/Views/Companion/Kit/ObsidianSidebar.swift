//  ObsidianSidebar.swift — Settings' rail (DESIGN §13).
//
//  208 pt wide, the full height of the window, black 20 % over the glass with
//  a white 10 % hairline down its trailing edge. An uppercase label at
//  (24, 48); rows from y 68, x 12–196, 30 pt tall and 2 apart: a 14 pt glyph,
//  10 pt, then a 13 pt label at white 70 %. The selected row is white 100 %
//  and medium, on white 6 % with a fade from white 8 % to nothing by 85 % of
//  its width, and a 2×16 light bar with a glow at its leading edge. A rule
//  goes above any item that asks for one (Advanced); a readout sits at the
//  bottom.
//
//  One focus stop, as a source list is: ↑ and ↓ move the selection while it
//  has focus, the selected row carries the ring, and VoiceOver reads each
//  row as a button, selected or not. The items are plain values, so the
//  shells' mapping from S1's panes is tested where it lives (S2).

import SwiftUI

/// A rail row's glyph: an SF Symbol, or Glint's own mark (the AI pane).
public enum SidebarSymbol: Sendable, Equatable {
    case system(String)
    case mark
}

/// One row of the rail.
public struct ObsidianSidebarItem<ID: Hashable & Sendable>: Identifiable, Sendable, Equatable {
    public let id: ID
    public let title: String
    public let symbol: SidebarSymbol
    /// Draws the rail's separator above this row.
    public let separatedAbove: Bool

    public init(id: ID, title: String, symbol: SidebarSymbol, separatedAbove: Bool = false) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.separatedAbove = separatedAbove
    }
}

public struct ObsidianSidebar<ID: Hashable & Sendable>: View {
    private let title: String
    private let items: [ObsidianSidebarItem<ID>]
    @Binding private var selection: ID
    /// The screen's scale, so the rail's mark draws its optical size.
    @Environment(\.displayScale) private var displayScale
    private let footer: String
    /// The settings light over the rail's title, and over the selected row
    /// (decision 354), when a pass is under way there.
    private let titleLight: CompanionGlint.Pass?
    private let rowLight: CompanionGlint.Pass?
    @FocusState private var focused: Bool

    /// `title` is the rail's label (`Settings`), and VoiceOver's name for the
    /// rail; `footer` its bottom readout (the version). Both are drawn
    /// uppercase. The title is required, so no rail goes unnamed.
    public init(title: String, items: [ObsidianSidebarItem<ID>], selection: Binding<ID>, footer: String,
                titleLight: CompanionGlint.Pass? = nil, rowLight: CompanionGlint.Pass? = nil)
    {
        self.title = title
        self.items = items
        _selection = selection
        self.footer = footer
        self.titleLight = titleLight
        self.rowLight = rowLight
    }

    public var body: some View {
        DesignContextBox { design in
            let rail = Tokens.Obsidian.Rail.self
            let fill = ObsidianSurface.fill(.rail, design)
            VStack(alignment: .leading, spacing: 0) {
                Text(title)
                    .obsidianType(rail.titleSize, .semibold, tracking: rail.titleTracking, uppercase: true)
                    .foregroundStyle(ObsidianSurface.ink(.readout, on: .rail, design: design))
                    .settingsLightSheen(titleLight)
                    .frame(height: rail.titleLineHeight, alignment: .leading)
                    .padding(.leading, rail.titleOrigin.x)
                    .padding(.top, rail.titleOrigin.y)
                    .accessibilityAddTraits(.isHeader)
                VStack(spacing: rail.rowGap) {
                    ForEach(items) { item in
                        if item.separatedAbove {
                            // The stack's own gap is part of each margin, so
                            // the rule sits `separatorMargin` from both rows.
                            Rectangle()
                                .fill(ObsidianSurface.separator(on: .rail, design: design).color)
                                .frame(height: ObsidianSurface.hairlineWidth(design))
                                .padding(.horizontal, rail.separatorInset)
                                .padding(.vertical, rail.separatorMargin - rail.rowGap)
                                .accessibilityHidden(true)
                        }
                        row(item, design: design)
                    }
                }
                .padding(.horizontal, rail.rowInset)
                .padding(.top, rail.rowsTop - rail.titleOrigin.y - rail.titleLineHeight)
                Spacer(minLength: 0)
                Text(footer)
                    .obsidianType(rail.titleSize, .semibold, tracking: rail.titleTracking,
                                  uppercase: true, tabular: true)
                    .foregroundStyle(ObsidianSurface.ink(.readout, on: .rail, design: design))
                    .padding(.leading, rail.footerLeading)
                    .padding(.bottom, rail.footerBottom)
            }
            .frame(width: rail.width, alignment: .leading)
            .frame(maxHeight: .infinity, alignment: .top)
            .background {
                if let paint = fill.paint { Rectangle().fill(paint.color) }
            }
            .obsidianLayerGlass(Rectangle(), design: design)
            .overlay(alignment: .trailing) {
                if let border = fill.border {
                    Rectangle()
                        .fill(border.color)
                        .frame(width: ObsidianSurface.hairlineWidth(design))
                        .accessibilityHidden(true)
                }
            }
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .onMoveCommand { direction in
                switch direction {
                case .up: move(by: -1)
                case .down: move(by: 1)
                default: break
                }
            }
            .accessibilityElement(children: .contain)
            .accessibilityLabel(title)
        }
    }

    private func row(_ item: ObsidianSidebarItem<ID>, design: DesignContext) -> some View {
        let rail = Tokens.Obsidian.Rail.self
        let selected = item.id == selection
        let shape = RoundedRectangle(cornerRadius: rail.rowRadius, style: .continuous)
        let ink = ObsidianSurface.ink(selected ? .selected : .sidebar, on: .rail, design: design)
        return HStack(spacing: rail.glyphGap) {
            symbol(item.symbol, ink: ink)
                .frame(width: rail.glyphSize, height: rail.glyphSize)
            Text(item.title)
                .obsidianType(rail.labelSize, selected ? .medium : .regular)
                .lineLimit(1)
        }
        .foregroundStyle(ink)
        .padding(.horizontal, rail.rowPadding)
        .frame(maxWidth: .infinity, minHeight: rail.rowHeight, maxHeight: rail.rowHeight, alignment: .leading)
        // The settings light over the chosen row's glass, under its words.
        .settingsLightWash(selected ? rowLight : nil, in: shape)
        .background {
            if selected {
                shape
                    .fill(rail.selectedFill.color)
                    .overlay {
                        shape.fill(LinearGradient(
                            stops: [
                                .init(color: rail.selectedFade.color, location: 0),
                                .init(color: rail.selectedFade.with(alpha: 0).color, location: rail.selectedFadeEnd),
                            ],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                    }
            }
        }
        .overlay(alignment: .topLeading) {
            if selected {
                RoundedRectangle(cornerRadius: rail.lightBarSize.width / 2)
                    .fill(rail.lightBar.color)
                    .frame(width: rail.lightBarSize.width, height: rail.lightBarSize.height)
                    .shadow(color: design.opaqueChrome ? .clear : rail.lightBarGlow.color,
                            radius: rail.lightBarGlowRadius / 2)
                    .padding(.top, rail.lightBarTop)
                    .accessibilityHidden(true)
            }
        }
        .obsidianFocusRing(shape, isFocused: selected && focused)
        .contentShape(shape)
        .onTapGesture { selection = item.id }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(item.title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { selection = item.id }
    }

    @ViewBuilder
    private func symbol(_ symbol: SidebarSymbol, ink: Color) -> some View {
        switch symbol {
        case let .system(name):
            Image(systemName: name)
                .font(.system(size: Tokens.Obsidian.Rail.glyphSize))
                .accessibilityHidden(true)
        case .mark:
            GlintMark(displayScale: displayScale)
                .fill(ink)
                .accessibilityHidden(true)
        }
    }

    private func move(by step: Int) {
        if let next = Self.neighbour(of: selection, in: items.map(\.id), step: step) {
            selection = next
        }
    }

    /// The item `step` rows from `current`, stopping at either end; nil when
    /// there is nowhere to go.
    public static func neighbour(of current: ID, in ids: [ID], step: Int) -> ID? {
        guard let index = ids.firstIndex(of: current) else { return ids.first }
        let target = index + step
        guard ids.indices.contains(target) else { return nil }
        return ids[target]
    }
}
