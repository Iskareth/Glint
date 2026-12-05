//  MarkGeometry.swift — Glint's mark as literal data (M10a, "G3·2b lit").
//
//  The owner chose G3·2b lit on 2026-11-17 (`docs/handoff/design/logo/mark3.js`,
//  the MARKS entry of that code): an orbit drawn as a G — a ring in space,
//  tipped back 56°, turned 12°, rolled −6°, seen in perspective — one brush
//  stroke whose width follows depth (the far side light, the near side heavy),
//  running round from a tapered top terminal, through a tight corner, into a
//  bar 9 units below the centre that reaches 73 % in; and a four-point star,
//  in front, where the G ends.
//
//  The sketch built the stroke as a polyline of its projection (377 points a
//  side). The mark here is **drawn**: each side of the stroke is a handful of
//  cubic Béziers fitted to that construction to within 0.1 unit of the 200-unit
//  box (a quarter of a pixel on the 1024 px icon), with nodes where the
//  construction changes — the taper's end, the ring's join to the corner, the
//  corner's join to the bar — and written down once, here, as literal data.
//  Two things the polyline did are **tuned out** (DESIGN decision 341):
//
//    1. **The bar's 0.9 weight stepped in at the corner** — a 0.64-unit notch
//       on both edges, visible on the 1024 px icon. It eases in over the bar's
//       first quarter instead (smoothstep).
//    2. **The bar ran 5 units past the star's centre**, and its square end
//       showed above the star's left arm as a nub. It ends under the star's
//       centre, where the star's vertical arm covers the end at every size.
//
//  Everything else is the pick's, number for number: `MarkReference` is the
//  sketch's own construction ported to Swift, and `MarkGeometryTests` holds this
//  outline to it.
//
//  Everything that draws the mark reads it from here: `GlintMark` (the flat
//  one-colour mark: the spark, the capsule, the menu bar's template, the
//  companion's rail), `LitMark` (the app icon and the Welcome badge) and the
//  `.icon`'s layers. Each fits the **ink box** to the rectangle it is given.

import CoreGraphics
import Foundation
import SwiftUI

/// Which of the mark's shapes to draw.
public enum MarkPart: Sendable, CaseIterable {
    /// The whole silhouette in one ink: the orbit with its gap, and the star.
    case ink
    /// The G — ring, corner and bar — with the gap cut where the star comes
    /// close: what the lit treatment fills with the light.
    case orbit
    /// The four-point star alone.
    case star
}

/// The mark in its canonical 200 × 200 box, y down — the sketch's own `viewBox`.
public enum MarkGeometry {
    /// The side of the box the data is written in.
    public static let canonicalSide: CGFloat = 200

    // MARK: The G

    /// One point of the literal data.
    private static func P(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    /// **The stroke's outer side**, from the top terminal round the far side,
    /// down the left, along the near side, up the right, through the corner and
    /// along the bar's top edge to its end: 11 cubic segments, written as their
    /// 34 points (the start, then each segment's two controls and its end).
    static let outerSide: [CGPoint] = [
        P(123.05, 70.18),
        P(116.15, 67.68), P(105.04, 66.25), P(97.65, 65.69),
        P(74.76, 63.96), P(48.80, 67.40), P(28.88, 79.44),
        P(23.13, 82.91), P(17.77, 87.11), P(13.37, 92.20),
        P(10.43, 95.60), P(7.93, 99.39), P(6.12, 103.51),
        P(-4.90, 128.52), P(12.84, 151.68), P(33.55, 164.38),
        P(68.48, 185.80), P(120.88, 188.04), P(157.90, 170.86),
        P(178.74, 161.20), P(199.72, 141.81), P(195.37, 116.59),
        P(194.70, 112.74), P(193.43, 109.02), P(191.70, 105.52),
        P(186.66, 95.26), P(176.36, 93.26), P(165.90, 94.29),
        P(162.69, 94.61), P(159.56, 95.52), P(156.35, 95.91),
        P(147.17, 97.03), P(137.92, 97.75), P(128.71, 98.67),
    ]

    /// **The stroke's inner side**, from the bar's end back along its lower
    /// edge, round the inside of the corner and the ring, to the terminal:
    /// 12 cubic segments, 37 points. The bar's square end joins the two sides,
    /// under the star.
    static let innerSide: [CGPoint] = [
        P(130.10, 111.34),
        P(139.29, 110.23), P(148.48, 108.92), P(157.69, 108.02),
        P(160.90, 107.71), P(164.14, 107.91), P(167.34, 107.53),
        P(170.12, 107.19), P(175.27, 106.71), P(177.43, 109.06),
        P(177.98, 109.65), P(178.25, 110.40), P(178.48, 111.16),
        P(184.73, 132.15), P(161.79, 144.75), P(145.21, 150.13),
        P(114.76, 160.00), P(72.80, 158.08), P(44.09, 143.46),
        P(30.33, 136.46), P(14.33, 123.10), P(21.10, 105.84),
        P(22.20, 103.03), P(23.79, 100.43), P(25.65, 98.06),
        P(28.36, 94.60), P(31.66, 91.62), P(35.20, 89.04),
        P(53.52, 75.73), P(78.52, 70.46), P(100.79, 69.67),
        P(105.71, 69.49), P(110.65, 69.54), P(115.57, 69.77),
        P(118.06, 69.88), P(120.56, 70.14), P(123.05, 70.18),
    ]

    /// The top terminal, where the stroke tapers to a point: both sides start
    /// and end here.
    public static var terminal: CGPoint { outerSide[0] }

    /// The G as one closed outline: the outer side, the bar's square end, the
    /// inner side back to the terminal.
    public static let orbitOutline: Path = {
        let path = CGMutablePath()
        addSpline(outerSide, to: path, moving: true)
        // The bar's square end: a line from the outer side to the inner.
        addSpline(innerSide, to: path, moving: false)
        path.closeSubpath()
        return Path(path)
    }()

    /// Appends a cubic spline written as `[start, c1, c2, end, c1, c2, end, …]`.
    private static func addSpline(_ points: [CGPoint], to path: CGMutablePath, moving: Bool) {
        guard let first = points.first else { return }
        if moving { path.move(to: first) } else { path.addLine(to: first) }
        var index = 1
        while index + 2 < points.count {
            path.addCurve(to: points[index + 2], control1: points[index], control2: points[index + 1])
            index += 3
        }
    }

    // MARK: The star

    /// The star's centre: the bar's end in the sketch, 5 units on and 4 down
    /// (`dx: 5, dy: 4`) — exactly the sketch's (129.41, 109.55).
    public static let starCentre = CGPoint(x: 129.41, y: 109.55)

    /// The star's reach: 32 up and down (`rv`), 0.7 of that across (`wide`).
    public static let starRadius = (vertical: CGFloat(32), horizontal: CGFloat(22.4))

    /// How far in the star's four curves are pulled: its waist (`waist: 0.19`).
    public static let starWaist: CGFloat = 0.19

    /// The four-point star — fine points, a slim waist, taller than wide — as
    /// the sketch's `sparkle()` writes it: four cubics, each with both controls
    /// at the same point.
    public static let starOutline: Path = {
        let (x, y) = (starCentre.x, starCentre.y)
        let (rv, rh) = (starRadius.vertical, starRadius.horizontal)
        let (a, b) = (starWaist * rh, starWaist * rv)
        let path = CGMutablePath()
        path.move(to: CGPoint(x: x, y: y - rv))
        path.addCurve(to: CGPoint(x: x + rh, y: y), control1: CGPoint(x: x + a, y: y - b), control2: CGPoint(x: x + a, y: y - b))
        path.addCurve(to: CGPoint(x: x, y: y + rv), control1: CGPoint(x: x + a, y: y + b), control2: CGPoint(x: x + a, y: y + b))
        path.addCurve(to: CGPoint(x: x - rh, y: y), control1: CGPoint(x: x - a, y: y + b), control2: CGPoint(x: x - a, y: y + b))
        path.addCurve(to: CGPoint(x: x, y: y - rv), control1: CGPoint(x: x - a, y: y - b), control2: CGPoint(x: x - a, y: y - b))
        path.closeSubpath()
        return Path(path)
    }()

    // MARK: The gap

    /// **The clear space kept round the star where it comes close to the ring**,
    /// at the master size: the sketch's `gap: 0.22` of the star's 32, a 7.04-unit
    /// stroke centred on the star's edge, so 3.52 units beyond it.
    ///
    /// At the master size the star crosses nothing but the bar, so the gap
    /// cuts nothing you can see: the star's top point clears the terminal by
    /// about 8 units and its bottom point the near side by 12. It is there for
    /// the small sizes, where the stroke thickens and the clear space has to be
    /// carved (`MarkOptics`).
    public static let gap: CGFloat = 3.52

    /// **Where the bar is**, so the gap does not cut it at the master size: the
    /// bar runs into the star by design (the star sits where the G ends). Below
    /// it the star stands free and the gap goes through the bar too
    /// (`MarkOptics.starStandsFree`). A quadrilateral along
    /// the bar from just left of its end to just past the corner's join, 15
    /// units either side of its centre line — wide enough to hold the bar at
    /// the heaviest optical size, and clear of the ring's far side (above
    /// y ≈ 75), its near side (below y ≈ 145) and its right side (x > 177).
    public static let barZone: [CGPoint] = [
        P(121, 90.4), P(171, 84.9), P(171, 114.9), P(121, 120.4),
    ]

    // MARK: The light

    /// **The ring's own top and bottom** on screen, the far side's and the near
    /// side's extremes — what the lit treatment's gradient spans: the sketch's
    /// `ringBounds`, which samples the ring every 5° (its `linearGradient`'s
    /// `y1` and `y2`). The true bottom is 0.05 lower; the light is the
    /// sketch's.
    public static let ringBounds = (top: CGFloat(67.74), bottom: CGFloat(169.18))

    // MARK: Building the parts

    /// One part in the canonical box, at an optical size.
    ///
    /// - The G is grown by `optics.growth` on every edge (a round dilation, so
    ///   the terminal's point becomes a small round end), then the **cutter** —
    ///   the star grown by `growth + gap`, less the bar's zone unless the star
    ///   stands free at this size (`MarkOptics.starStandsFree`) — is taken out
    ///   of it.
    /// - The star is grown by `optics.growth` too.
    /// - The ink is the two together.
    public static func canonicalPath(_ part: MarkPart, optics: MarkOptics = .master) -> Path {
        Path(canonicalCGPath(part, optics: optics))
    }

    static func canonicalCGPath(_ part: MarkPart, optics: MarkOptics) -> CGPath {
        PartCache.shared.parts(for: optics)[part]
    }

    /// Every part at one optical size, built once.
    struct Parts: @unchecked Sendable {
        let orbit: CGPath
        let star: CGPath
        let ink: CGPath

        subscript(part: MarkPart) -> CGPath {
            switch part {
            case .ink: ink
            case .orbit: orbit
            case .star: star
            }
        }

        init(optics: MarkOptics) {
            let grownG = MarkGeometry.grown(orbitOutline.cgPath, by: optics.growth)
            let grownStar = MarkGeometry.grown(starOutline.cgPath, by: optics.growth)
            let zone = CGMutablePath()
            zone.addLines(between: barZone)
            zone.closeSubpath()
            let around = MarkGeometry.grown(starOutline.cgPath, by: optics.growth + optics.gap)
            let cutter = optics.starStandsFree ? around : around.subtracting(zone)
            orbit = grownG.subtracting(cutter)
            star = grownStar
            ink = orbit.union(grownStar)
        }
    }

    /// A closed path with every edge moved out by `distance`, rounding the
    /// corners: the path, unioned with its own outline stroked twice as wide.
    static func grown(_ path: CGPath, by distance: CGFloat) -> CGPath {
        guard distance > 0 else { return path }
        let rim = path.copy(strokingWithWidth: 2 * distance, lineCap: .round, lineJoin: .round, miterLimit: 10)
        return path.union(rim)
    }

    /// The parts built at each optical size asked for, kept: the boolean
    /// operations run once per size, not once per layout.
    final class PartCache: @unchecked Sendable {
        static let shared = PartCache()
        private let lock = NSLock()
        private var built: [MarkOptics: Parts] = [:]

        func parts(for optics: MarkOptics) -> Parts {
            lock.lock()
            defer { lock.unlock() }
            if let parts = built[optics] { return parts }
            let parts = Parts(optics: optics)
            built[optics] = parts
            return parts
        }
    }

    // MARK: Fitting

    /// **The ink box**: the master ink's own bounds, (2.74, 65.27) to
    /// (195.95, 182.28) — 193.2 × 117.0, a mark 1.65 times as wide as it is
    /// tall. Every surface fits this box to its rectangle.
    public static let inkBox: CGRect = Parts(optics: .master).ink.boundingBoxOfPath

    /// The transform that fits the ink box to `rect` — scaled to the limiting
    /// side and centred — or nil for a rectangle with no area. With `optics`
    /// that grow the mark, the box is grown by as much first, so the grown ink
    /// fills the rectangle and never leaves it.
    public static func fitting(_ rect: CGRect, optics: MarkOptics = .master) -> CGAffineTransform? {
        let box = inkBox.insetBy(dx: -optics.growth, dy: -optics.growth)
        guard box.width > 0, box.height > 0, rect.width > 0, rect.height > 0 else { return nil }
        let scale = min(rect.width / box.width, rect.height / box.height)
        return CGAffineTransform.identity
            .translatedBy(x: rect.midX, y: rect.midY)
            .scaledBy(x: scale, y: scale)
            .translatedBy(x: -box.midX, y: -box.midY)
    }

    /// The width the mark is drawn at in `rect`, in the rectangle's units.
    public static func fittedWidth(in rect: CGRect) -> CGFloat {
        guard let transform = fitting(rect) else { return 0 }
        return inkBox.width * transform.a
    }

    /// One part fitted to `rect` by the ink box. The empty path for a
    /// rectangle with no area.
    public static func path(_ part: MarkPart, in rect: CGRect, optics: MarkOptics = .master) -> Path {
        guard let transform = fitting(rect, optics: optics) else { return Path() }
        var matrix = transform
        guard let fitted = canonicalCGPath(part, optics: optics).copy(using: &matrix) else { return Path() }
        return Path(fitted)
    }

    /// A canonical point as a `UnitPoint` of the mark's own frame (its ink box).
    public static func unitPoint(_ canonical: CGPoint) -> UnitPoint {
        let box = inkBox
        return UnitPoint(x: (canonical.x - box.minX) / box.width,
                         y: (canonical.y - box.minY) / box.height)
    }

    /// The direction a sweep travels across the mark (the thinking shimmer,
    /// `MarkShimmer`): leading to trailing, the way the eye reads the G and the
    /// way the light runs along the popover's edge in M10a.
    public static let sweep = (start: UnitPoint.leading, end: UnitPoint.trailing)

    /// Where the menu bar's attention dot goes (`MenuBarIcon.dotRect`): the
    /// top-trailing corner, over the G's open mouth — the one corner of the
    /// canvas the ring does not reach toward.
    public static let attentionCorner = UnitPoint.topTrailing
}
