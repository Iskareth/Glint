//  SettingsShell.swift — the frame around every Settings pane (M6a, D2;
//  DESIGN §13).
//
//  K1's rail on the left — PLAN §3.7's panes, then Advanced below a separator
//  (`SettingsPane.sidebar`), each with its SF Symbol or, for AI, Glint's own
//  mark, and the version at its foot — and beside it the content column: the
//  pane's title at y 34, then the pane, scrolling from y 76 to the window's foot
//  (`Tokens.Obsidian.Content`, `ObsidianScrollColumn`), in a scroll view that
//  runs to the window's trailing edge so a scroller stands beside the column.
//  The pane is its lane's; the shell draws none of it.
//
//  The settings light (M10a, decision 354) passes once over the rail's title,
//  the chosen row or the pane's title — whichever `CompanionGlint` names —
//  when the window's model starts a pass; the shell only says which.
//
//  Choosing a row does not switch the pane here: it asks, through
//  `selection`'s setter, and the window decides — the pane on screen may have
//  something unsaved to ask about first (D32).

import SwiftUI

public struct SettingsShell<Content: View>: View {
    @Binding private var selection: SettingsPane
    private let version: String
    /// The settings light's pass under way, if any (decision 354): over the
    /// rail's title, the chosen row or the pane's title, as it names.
    private let light: CompanionGlint.Pass?
    private let content: Content

    /// `version` is the rail's footer readout (`Copy.Shell.railFooter`).
    public init(selection: Binding<SettingsPane>, version: String, light: CompanionGlint.Pass? = nil,
                @ViewBuilder content: () -> Content)
    {
        _selection = selection
        self.version = version
        self.light = light
        self.content = content()
    }

    /// The pass when it lights `target`, else nil.
    private func pass(over target: CompanionGlint.Target) -> CompanionGlint.Pass? {
        light?.target == target ? light : nil
    }

    /// The rail's rows: every pane in the sidebar's order, its title and its
    /// symbol — the SF Symbol, or the mark where a pane has none (AI) — and
    /// the separator above Advanced.
    public nonisolated static func sidebarItems() -> [ObsidianSidebarItem<SettingsPane>] {
        SettingsPane.sidebar.map { pane in
            ObsidianSidebarItem(id: pane, title: pane.title,
                                symbol: pane.systemImage.map(SidebarSymbol.system) ?? .mark,
                                separatedAbove: pane.separatedAbove)
        }
    }

    public var body: some View {
        DesignContextBox { design in
            let window = Tokens.Obsidian.Window.size
            let column = Tokens.Obsidian.Content.self
            let bodyHeight = window.height - column.bodyTop
            let inset = column.x - Tokens.Obsidian.Rail.width
            HStack(alignment: .top, spacing: 0) {
                ObsidianSidebar(title: Copy.Shell.settingsTitle, items: Self.sidebarItems(),
                                selection: $selection, footer: version,
                                titleLight: pass(over: .railTitle), rowLight: pass(over: .row(selection)))
                VStack(alignment: .leading, spacing: 0) {
                    Text(selection.title)
                        .obsidianType(column.titleSize, .semibold, tracking: column.titleTracking)
                        .foregroundStyle(ObsidianSurface.ink(.primary, on: .base, design: design))
                        // The light over the title's line, as over glass:
                        // its words are near white already, and a sheen
                        // through them would not show (decision 354).
                        .padding(.horizontal, SettingsShellLayout.titleLightBleed)
                        .settingsLightWash(pass(over: .paneTitle(selection)),
                                           in: RoundedRectangle(cornerRadius: Tokens.Obsidian.Rail.rowRadius,
                                                                style: .continuous))
                        .padding(.horizontal, -SettingsShellLayout.titleLightBleed)
                        .frame(height: column.titleLineHeight, alignment: .leading)
                        .accessibilityAddTraits(.isHeader)
                        .padding(.leading, inset)
                        .padding(.top, column.titleTop)
                        .padding(.bottom, column.bodyTop - column.titleTop - column.titleLineHeight)
                    ObsidianScrollColumn(width: column.width, leading: inset, height: bodyHeight,
                                         bottomInset: SettingsShellLayout.bottomInset) {
                        content
                    }
                }
                .frame(width: window.width - Tokens.Obsidian.Rail.width, alignment: .topLeading)
            }
            .frame(width: window.width, height: window.height, alignment: .topLeading)
        }
    }

}

enum SettingsShellLayout {
    /// Under a pane, so its last row never touches the window's foot.
    static let bottomInset: CGFloat = 24
    /// How far the settings light over a pane's title reaches past its words
    /// on either side (candidate c, decision 354).
    static let titleLightBleed: CGFloat = 10
}
