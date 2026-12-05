//  MarkOptics.swift — the mark's per-size optical corrections (M10a).
//
//  Drawn at 626 px wide on the 1024 px icon, the G's thinnest stroke — the far
//  side where the taper ends, 11.5 units of the 200-unit box — is 37 px. On the
//  16 px icon the mark is 10 px wide and the same stroke is 0.6 of a pixel: the
//  far side greys into the black, the gap round the star closes, and the G, its
//  bar and the star run together. So below the master size the stroke thickens,
//  the gap widens to 1.75 px and goes all the way round the star, and the glow
//  goes — by a rule stated in device pixels and delivered at the scale the
//  mark is drawn at (DESIGN decision 342).

import CoreGraphics

/// How the mark is drawn at one size: how far every edge moves out and how
/// much clear space the gap keeps round the star, in canonical units of the
/// 200-unit box; whether the gap goes through the bar too; whether the star
/// glows.
public struct MarkOptics: Sendable, Hashable, CustomStringConvertible {
    /// How far every edge of the G and the star moves out (a round dilation).
    public let growth: CGFloat
    /// The clear space kept between the star and the ring, beyond the star's
    /// own (grown) edge.
    public let gap: CGFloat
    /// **The star stands free**: the gap goes all the way round it, through
    /// the bar as well. At the master size the bar runs into the star's
    /// trailing arm — the star sits where the G ends — but below it the arm and
    /// the bar merge into one line and the star reads as a blob on the end of
    /// a stroke; cut free, it reads as a star in front of the G.
    public let starStandsFree: Bool
    /// The lit treatment's glow round the star (`LitMark`). Below the 64 px
    /// icon's size it is a blur that runs the star into the bar and the ring.
    public let glow: Bool

    public init(growth: CGFloat, gap: CGFloat, starStandsFree: Bool = false, glow: Bool = true) {
        self.growth = growth
        self.gap = gap
        self.starStandsFree = starStandsFree
        self.glow = glow
    }

    /// The mark as the pick draws it, which every size from the 128 px icon up
    /// uses: no growth, the sketch's gap of 3.52, the bar running into the
    /// star, and the glow.
    public static let master = MarkOptics(growth: 0, gap: MarkGeometry.gap)

    public var description: String {
        "MarkOptics(growth: \(growth), gap: \(gap), starStandsFree: \(starStandsFree), glow: \(glow))"
    }

    // MARK: The rule

    /// **The growth, in device pixels, at the app icon's sizes** — the rule's
    /// anchors (DESIGN decision 342). Each edge moves out this far at the mark
    /// the icon of that size draws: **0.5 px at 16, 0.35 px at 32, 0.2 px at
    /// 64, none from 128**. Between anchors the growth follows the mark's width
    /// on a log scale, so the menu bar and the spark, whose marks fall between
    /// the icon's sizes, get the size they are rather than the nearest one.
    ///
    /// What it buys, measured on the icons as they draw it (`MarkOpticsTests`):
    /// the far side inks 1.00 px at 16, 1.53 at 32 and 2.13 at 64 down the
    /// column through its thin stretch, where the master inks 0.38, 0.83 and
    /// 1.73.
    public static let growthAnchors: [(iconPixels: Int, growthPixels: CGFloat)] = [
        (16, 0.5), (32, 0.35), (64, 0.2), (128, 0),
    ]

    /// **The clear space round the star, in device pixels, at the least: 1.75.**
    /// A gap of one pixel is not a dark pixel: antialiasing spreads each edge
    /// over the pixel it crosses, so a 1 px gap at the wrong phase is two
    /// half-inked pixels, and on the 16 px icon the star and the ring read as
    /// one blob (the review measured 0.51 ink at the darkest point between
    /// them). At 1.75 px the darkest pixel on any path from the star to the
    /// ring is under 0.08 ink side to side, and under 0.25 through diagonal
    /// corners, on every surface below the master size and at every quarter-
    /// pixel phase (`MarkOpticsTests.theStarStandsFreeWhereItShips`); at 1.5
    /// the diagonal reading is 0.37 on the 64 px icon, at 2 the gap cuts
    /// deeper into the near side for no reading the eye needs. From the 128 px
    /// icon up the master's 3.52 units stand (1.43 px at 128, where the bar
    /// runs into the star by design and the ring is 3 px and more away from
    /// it); below it the gap is 1.75 px.
    public static let minimumGapPixels: CGFloat = 1.75

    /// **The smallest icon that draws the glow: 64 px.** Below it the glow is
    /// a couple of pixels of grey haze joining the star to everything near it.
    public static let smallestGlowingIcon = 64

    /// The anchors as mark widths: where each icon size draws its mark.
    static var widthAnchors: [(markPixels: CGFloat, growthPixels: CGFloat)] {
        growthAnchors.map { (AppIconSpec.markWidth(pixels: $0.iconPixels), $0.growthPixels) }
    }

    /// The growth, in device pixels, for a mark whose master fit is
    /// `pixelsWide` wide: the anchors, log-interpolated by the mark's width.
    static func growthPixels(forMarkPixelsWide pixelsWide: CGFloat) -> CGFloat {
        let anchors = widthAnchors
        guard let smallest = anchors.first, let largest = anchors.last else { return 0 }
        if pixelsWide >= largest.markPixels { return largest.growthPixels }
        if pixelsWide <= smallest.markPixels { return smallest.growthPixels }
        var value = smallest.growthPixels
        for (low, high) in zip(anchors, anchors.dropFirst())
            where pixelsWide >= low.markPixels && pixelsWide <= high.markPixels
        {
            let span = log2(high.markPixels) - log2(low.markPixels)
            let along = span > 0 ? (log2(pixelsWide) - log2(low.markPixels)) / span : 0
            value = low.growthPixels + (high.growthPixels - low.growthPixels) * along
        }
        return value
    }

    /// The optics for a mark drawn `pixelsWide` device pixels wide in a
    /// rectangle of its own proportions — the app icon's, the Welcome
    /// badge's and the menu bar's (`MarkSurface.markRect`).
    public static func forMark(pixelsWide: CGFloat) -> MarkOptics {
        guard pixelsWide.isFinite, pixelsWide > 0 else { return .master }
        let box = MarkGeometry.inkBox
        return forMark(nominalPixelsWide: pixelsWide,
                       frame: CGSize(width: pixelsWide, height: pixelsWide * box.height / box.width))
    }

    /// The optics for a mark fitted to `rect` (in points) on a screen of
    /// `scale` device pixels a point.
    public static func forMark(in rect: CGRect, scale: CGFloat) -> MarkOptics {
        let scale = max(scale, 0)
        return forMark(nominalPixelsWide: MarkGeometry.fittedWidth(in: rect) * scale,
                       frame: CGSize(width: rect.width * scale, height: rect.height * scale))
    }

    /// The optics for the app icon at a rendered size, in pixels.
    public static func forAppIcon(pixels: Int) -> MarkOptics {
        forMark(pixelsWide: AppIconSpec.markWidth(pixels: pixels))
    }

    /// **The rule, stated in device pixels, delivered in device pixels.**
    /// `nominalPixelsWide` is the width the master would be drawn at in the
    /// frame — what picks the growth, the glow and the master from the
    /// anchors — and `frame` the rectangle the mark is fitted to, in device
    /// pixels.
    ///
    /// The fit grows the ink box by the growth on every side before fitting it
    /// (`MarkGeometry.fitting`), so a grown mark is drawn at a smaller scale
    /// than the master would be — 17 % smaller on the 16 px icon, whose frame
    /// has the master's proportions and so is limited by its height. Every
    /// value stated in pixels is converted at **the scale actually drawn**: a
    /// growth of `gp` pixels is `gp × u` units, where `u` is the units a pixel
    /// once the box has grown by `gp × u` on every side and been fitted —
    /// `u = max(W / (w − 2gp), H / (h − 2gp))` for an ink box W × H in a
    /// frame w × h, which is the fit's own `min` solved for `u` (the review's
    /// finding: the pre-fit width under-delivered every rule by up to 15 %).
    /// `MarkOpticsTests.theRuleIsDeliveredAtTheScaleDrawn` measures it on the
    /// fitted transform of every surface's real rectangle.
    static func forMark(nominalPixelsWide: CGFloat, frame: CGSize) -> MarkOptics {
        guard nominalPixelsWide.isFinite, nominalPixelsWide > 0,
              frame.width.isFinite, frame.height.isFinite else { return .master }
        guard let largest = widthAnchors.last, nominalPixelsWide < largest.markPixels else { return .master }
        let growthPixels = growthPixels(forMarkPixelsWide: nominalPixelsWide)
        let box = MarkGeometry.inkBox
        let width = frame.width - 2 * growthPixels
        let height = frame.height - 2 * growthPixels
        guard width > 0, height > 0 else { return .master }
        let unitsPerPixel = max(box.width / width, box.height / height)
        let growth = rounded(growthPixels * unitsPerPixel)
        let gap = max(MarkGeometry.gap, rounded(minimumGapPixels * unitsPerPixel))
        let glows = nominalPixelsWide >= AppIconSpec.markWidth(pixels: smallestGlowingIcon)
        return MarkOptics(growth: growth, gap: gap, starStandsFree: true, glow: glows)
    }

    /// Hundredths of a unit: a thousandth of a pixel on the largest mark, and
    /// what keeps two draws of one size the same key in the parts' cache.
    private static func rounded(_ value: CGFloat) -> CGFloat {
        (value * 100).rounded() / 100
    }
}
