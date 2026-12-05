//  EngineTile.swift — one engine on Choose your AI: "Claude Code CLI" or
//  "Codex CLI" (PLAN §3.7, O10), with its installation as a readout (M6a lane
//  I, D26; DESIGN §13). From 2026-11-24 the name has Glint's own glyph for
//  the engine beside it — never a provider's logo (`EngineGlyph`, decision
//  355) — and the picked mark moved to the tile's trailing end.
//
//  Picking a tile is the setting: it selects the engine and opens its card
//  below (`AIActions.pick`). The readout is the filesystem's answer alone
//  (`EngineSetup.installationReadout`), so showing a tile starts nothing. The
//  picked tile carries a filled mark and a brighter edge, so the choice never
//  rests on brightness alone (DESIGN §10), and VoiceOver hears it selected.

import SwiftUI

public struct EngineTile: View {
    private let tile: EngineTileState
    private let pick: () -> Void

    public init(_ tile: EngineTileState, pick: @escaping () -> Void) {
        self.tile = tile
        self.pick = pick
    }

    public var body: some View {
        Button(action: pick) {
            EngineTileFace(tile: tile)
        }
        .buttonStyle(EngineTileButtonStyle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.accessibilityLabel(tile))
        .accessibilityAddTraits(tile.isSelected ? [.isButton, .isSelected] : .isButton)
    }

    /// What VoiceOver reads: the CLI's name, what it found, and — on the
    /// picked tile — that it is selected.
    static func accessibilityLabel(_ tile: EngineTileState) -> String {
        ([tile.title, tile.readout.text] + (tile.isSelected ? [Copy.AI.selected] : []))
            .joined(separator: ", ")
    }
}

/// The tile's button: the companion's focus ring on the tile, and the
/// system's own focus effect off, so there is one ring (DESIGN §13.5). The
/// plain style it replaced kept the system's accent ring, 2.13:1 over the
/// bright end of the glass — under the 3:1 floor (DESIGN §10, §13.3; M6a
/// review, finding 17).
struct EngineTileButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        EngineTileButtonBody(label: configuration.label)
    }
}

private struct EngineTileButtonBody<Label: View>: View {
    let label: Label
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        EngineTileFocus(isFocused: isFocused) { label }
    }
}

/// What focus does to a tile, apart from the environment so a render test
/// can draw it focused (`AIRenderTests.aFocusedTilesRingDrawsInsideTheColumn`).
///
/// The ring stands **inside** the tile's edge, `Focus.gap` clear of the
/// picked tile's edge (`EngineTileLayout.focusInset`). The kit's ring around the
/// outside once lost the first tile's leading side and the second's trailing one,
/// when the column clipped at its edges (M6a review, second round); inside, it
/// also cannot crowd the tile beside it. Drawn over the edge instead, as a library
/// row's is, it would only brighten the picked tile's white 66 % edge to 92 %.
struct EngineTileFocus<Content: View>: View {
    let isFocused: Bool
    @ViewBuilder let content: Content

    var body: some View {
        content
            .focusEffectDisabled()
            .obsidianFocusRing(RoundedRectangle(cornerRadius: Tokens.Obsidian.Panel.radius, style: .continuous)
                .inset(by: EngineTileLayout.focusInset), isFocused: isFocused)
    }
}

/// The tile as drawn, without its button: pure SwiftUI, so it is
/// render-tested.
struct EngineTileFace: View {
    let tile: EngineTileState

    var body: some View {
        DesignContextBox { design in
            let picked = tile.isSelected
            let shape = RoundedRectangle(cornerRadius: Tokens.Obsidian.Panel.radius, style: .continuous)
            let fill = ObsidianSurface.fill(.panel, design)
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .center, spacing: Tokens.Obsidian.EngineGlyph.gap) {
                    // The engine's glyph beside its name — Glint's own, never
                    // a provider's logo; hidden from VoiceOver, which reads
                    // the name (decision 355).
                    EngineGlyph(tile.engine, size: Tokens.Obsidian.EngineGlyph.tileSize,
                                ink: ObsidianSurface.ink(.row, on: .panel, design: design))
                    Text(tile.title)
                        .obsidianType(Tokens.Obsidian.Panel.titleSize, .semibold,
                                      lineHeight: Tokens.Obsidian.Panel.titleLineHeight)
                        .foregroundStyle(ObsidianSurface.ink(.row, on: .panel, design: design))
                    Spacer(minLength: 0)
                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: EngineTileLayout.markSize, weight: .medium))
                        .foregroundStyle(ObsidianSurface.ink(picked ? .primary : .ring, on: .panel, design: design))
                        // The tile's label says `selected` (`EngineTile`).
                        .accessibilityHidden(true)
                }
                Text(tile.detail)
                    .obsidianType(Tokens.Obsidian.Panel.detailSize, lineHeight: Tokens.Obsidian.Panel.detailLineHeight)
                    .foregroundStyle(ObsidianSurface.ink(.detail, on: .panel, design: design))
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                StatusReadout(tile.readout.state, text: tile.readout.text, on: .panel)
            }
            .padding(Tokens.Obsidian.Panel.padding)
            .frame(maxWidth: .infinity, minHeight: EngineTileLayout.minHeight, alignment: .topLeading)
            .background {
                if let paint = fill.paint { shape.fill(paint.color) }
                if picked, !design.opaqueChrome {
                    shape.fill(EngineTileLayout.selectedLift.color)
                }
            }
            .overlay {
                shape.strokeBorder(EngineTileLayout.edge(selected: picked, design: design).color,
                                   lineWidth: EngineTileLayout.edgeWidth(selected: picked, design: design))
            }
            .contentShape(shape)
        }
    }
}

/// The tile's measures. The picked tile's edge is the `.ring` ink — the
/// readout ring's, which `ObsidianContrastTests` holds at 3:1 or better on a
/// panel, the non-text floor (DESIGN §10) — over a lift of white 4 %; the
/// other's is the panel's own border. Under opaque chrome the edge is the
/// opaque hairline, twice as thick on the picked tile.
enum EngineTileLayout {
    static let minHeight: CGFloat = 96
    static let markSize: CGFloat = 13
    static let selectedLift = ObsidianRGBA.white(0.04)
    /// The picked tile's edge, in either context: twice the 1 pt hairline.
    static let pickedEdgeWidth: CGFloat = 2
    /// How far inside the tile's shape its focus ring's shape lies, so that
    /// the kit's ring — which reaches `Focus.outset` outside the shape it is
    /// given — sits within the tile, `Focus.gap` clear of the widest edge a
    /// tile draws (`EngineTileFocus`).
    static let focusInset = Tokens.Obsidian.Focus.outset + pickedEdgeWidth + Tokens.Obsidian.Focus.gap

    static func edge(selected: Bool, design: DesignContext) -> ObsidianRGBA {
        if design.opaqueChrome { return Tokens.Obsidian.Opaque.hairline }
        return selected ? ObsidianSurface.inkLevel(.ring, on: .panel, design: design) : Tokens.Obsidian.Panel.border
    }

    static func edgeWidth(selected: Bool, design: DesignContext) -> CGFloat {
        selected ? pickedEdgeWidth : ObsidianSurface.hairlineWidth(design)
    }
}
