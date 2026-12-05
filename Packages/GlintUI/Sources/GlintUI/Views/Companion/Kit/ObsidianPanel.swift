//  ObsidianPanel.swift — a rounded slab of rows (DESIGN §13).
//
//  Radius 10, white 4 % over the base, a white 10 % inset border and a white
//  14 % rim along its top edge. Under Increase Contrast or Reduce
//  Transparency, opaque `#1E1E1E` with a 1 pt white 32 % hairline and no rim
//  (`ObsidianSurface.fill(.panel, _:)`).
//
//  A panel stacks its rows with no spacing; a row draws its own separator
//  (`ObsidianRow(separatorAbove:)`), as the mockup does.

import SwiftUI

public struct ObsidianPanel<Content: View>: View {
    private let content: Content

    public init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    public var body: some View {
        DesignContextBox { design in
            let fill = ObsidianSurface.fill(.panel, design)
            let shape = RoundedRectangle(cornerRadius: Tokens.Obsidian.Panel.radius, style: .continuous)
            VStack(alignment: .leading, spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if let paint = fill.paint { shape.fill(paint.color) }
            }
            .obsidianLayerGlass(shape, design: design)
            .overlay {
                if let border = fill.border {
                    shape.strokeBorder(border.color, lineWidth: ObsidianSurface.hairlineWidth(design))
                }
            }
            .overlay {
                if let rim = fill.rim {
                    ObsidianRim(shape: shape, colour: rim, width: design.hairline,
                                fade: Tokens.Obsidian.Panel.radius)
                }
            }
        }
    }
}

/// A 1 px highlight along the top edge of a rounded shape, fading into its
/// corners — CSS's `inset 0 1px 0`, drawn as the shape's own stroke kept only
/// near the top.
struct ObsidianRim<S: InsettableShape>: View {
    let shape: S
    let colour: ObsidianRGBA
    let width: CGFloat
    /// How far down the sides the rim runs before it is gone — the corner's
    /// radius, so the straight top edge is full strength and the arcs fade.
    let fade: CGFloat

    var body: some View {
        shape
            .strokeBorder(colour.color, lineWidth: width)
            .mask(alignment: .top) {
                LinearGradient(
                    stops: [
                        .init(color: .white, location: 0),
                        .init(color: .white, location: 0.1),
                        .init(color: .clear, location: 1),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(height: fade)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .accessibilityHidden(true)
    }
}
