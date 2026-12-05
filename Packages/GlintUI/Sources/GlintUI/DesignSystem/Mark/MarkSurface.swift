//  MarkSurface.swift — every place the mark is drawn, and how big.

import CoreGraphics

/// Every surface Glint draws its mark on: the canvas it sits on, the share of
/// that canvas's width its ink box takes, and how much of it is drawn.
///
/// The mark is 1.65 times as wide as it is tall (`MarkGeometry.inkBox`), so on
/// every square canvas its **width** is the limiting side: `inkFraction` is the
/// ink box's width over the canvas's, and the box sits centred.
///
/// `canvas` and `inkFraction` read the tokens the drawing code reads —
/// `SparkIcon.markFraction`, `SparkIcon.menuBarMarkFraction`,
/// `Tokens.Shape.sparkDiameter`, `Tokens.Metric.capsuleSparkGlyphSize`,
/// `AppIconSpec` — rather than copying them, and `MenuBarIcon`, `HeroBadge` and
/// `AppIconArtwork` place the mark through `markRect`, so those columns cannot
/// drift from what is drawn. `detail` is held to the drawing by measurement
/// (`theDrawnSurfacesFollowTheirRows`) where a surface draws it, and is a
/// description for the favicon, which nothing in the app draws.
public enum MarkSurface: CaseIterable, Sendable {
    /// The status item: an 18 pt template canvas, the silhouette 17 pt wide.
    case menuBar
    /// The spark: `SparkGlyph` at `markFraction` of the 24 pt glass plate.
    case spark
    /// The prompt capsule's trailing glyph: the mark fills its 16 pt frame's
    /// width.
    case capsule
    /// A 16 px favicon, for the project's web page (M7); nothing in the app
    /// draws it.
    case favicon
    /// The Welcome badge: the app icon's mark on a 96 pt badge (`HeroBadge`).
    case hero
    /// The app icon: the mark across 76 % of the tile (`AppIconArtwork`).
    case appIcon

    /// The side of the square the mark is placed on — points, or pixels for
    /// the favicon and the app icon's 824 px tile.
    public var canvas: CGFloat {
        switch self {
        case .menuBar: MenuBarIcon.glyphSize
        case .spark: Tokens.Shape.sparkDiameter
        case .capsule: Tokens.Metric.capsuleSparkGlyphSize
        case .favicon: 16
        case .hero: 96
        case .appIcon: AppIconSpec.body
        }
    }

    /// The mark's ink box's width as a fraction of `canvas`.
    public var inkFraction: CGFloat {
        switch self {
        case .menuBar: SparkIcon.menuBarMarkFraction
        case .spark: SparkIcon.markFraction
        case .capsule: 1
        case .favicon: 1
        case .hero, .appIcon: AppIconSpec.markFraction
        }
    }

    /// How much of the mark the surface draws.
    public var detail: MarkDetail {
        switch self {
        case .menuBar: .silhouette
        case .spark, .capsule, .favicon: .flat
        case .hero, .appIcon: .lit
        }
    }

    /// Only the menu bar is a template image: the system tints it.
    public var isTemplate: Bool { self == .menuBar }

    /// The mark's width on a canvas of `side` (default: this surface's own).
    public func markWidth(on side: CGFloat? = nil) -> CGFloat {
        (side ?? canvas) * inkFraction
    }

    /// The mark's ink box, centred on a canvas of `side` whose top-leading
    /// corner is the origin: `markWidth` wide, as tall as the mark's
    /// proportions make it.
    public func markRect(on side: CGFloat? = nil) -> CGRect {
        let canvasSide = side ?? canvas
        let width = markWidth(on: canvasSide)
        let box = MarkGeometry.inkBox
        let height = box.width > 0 ? width * box.height / box.width : 0
        return CGRect(x: (canvasSide - width) / 2, y: (canvasSide - height) / 2, width: width, height: height)
    }
}
