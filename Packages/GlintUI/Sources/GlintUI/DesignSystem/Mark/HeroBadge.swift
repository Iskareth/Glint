//  HeroBadge.swift — the Welcome screen's badge (D6), monochrome.
//
//  The app icon, small, on the Welcome screen and in About: the lit G3·2b on a
//  black tile (`LitMark`, the same view the app icon draws), with the Obsidian
//  badge's edges — an outer ring of black, a top line and an inner ring of
//  white. **No hue anywhere** (D6, and M10a's strictly monochrome): the light's
//  greys are within 0.047 of neutral (`#80828C`, its darkest), and
//  `HeroBadgeTests.heroIsMonochrome` measures the drawn pixels.

import SwiftUI

/// The Welcome badge: the lit mark on a black tile.
public struct HeroBadge: View {
    /// 96 pt on Welcome; any side scales every measure with it.
    public let side: CGFloat
    /// Forces a design context for this badge alone, as `SparkGlyph(design:)`
    /// does. Nil in the app.
    public let design: DesignContext?

    public init(side: CGFloat = 96, design: DesignContext? = nil) {
        self.side = side
        self.design = design
    }

    /// The Obsidian mockup's 96 pt badge, in its own units; every measure is a
    /// fraction of it.
    private static let mockupSide: CGFloat = 96

    public var body: some View {
        DesignContextBox { live in
            let design = self.design ?? live
            let unit = side / Self.mockupSide
            let tile = RoundedRectangle(cornerRadius: 17 * unit, style: .continuous)
            let mark = MarkSurface.hero.markRect(on: side)
            ZStack {
                // The outer ring, black .6, 1 pt outside the tile: a 2 pt stroke
                // centred on the edge, its inner half covered by the tile.
                tile.stroke(Color.black.opacity(0.6), lineWidth: 2 * unit)
                tile.fill(Color.black)
                    .shadow(color: .black.opacity(0.55), radius: 20 * unit, x: 0, y: 18 * unit)
                // The inner top line, white .22: the 1 pt crescent between the
                // tile and the tile moved down a point.
                Self.topLine(side: side, cornerRadius: 17 * unit, thickness: unit)
                    .fill(Color.white.opacity(0.22))
                // The inner ring, white .12.
                tile.strokeBorder(Color.white.opacity(0.12), lineWidth: unit)
                // The star's glow is off under Increase Contrast and Reduce
                // Transparency, where the Obsidian window has no glow.
                LitMark(glow: !design.opaqueChrome)
                    .frame(width: mark.width, height: mark.height)
            }
            .frame(width: side, height: side)
            .accessibilityHidden(true)
        }
    }

    /// The crescent an inset `0 1px 0` shadow draws: the tile minus the tile
    /// moved down by `thickness`.
    private static func topLine(side: CGFloat, cornerRadius: CGFloat, thickness: CGFloat) -> Path {
        let rect = CGRect(x: 0, y: 0, width: side, height: side)
        let tile = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous).path(in: rect)
        let lowered = tile.offsetBy(dx: 0, dy: thickness)
        return Path(tile.cgPath.subtracting(lowered.cgPath))
    }
}
