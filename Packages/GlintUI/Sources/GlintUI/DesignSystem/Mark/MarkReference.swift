//  MarkReference.swift — the pick's own construction, as the yardstick.
//
//  `docs/handoff/design/logo/mark3.js` builds G3·2b lit as polylines of its
//  projection: the stroke's centre line sampled (300 points round the ring, 16
//  through the corner, 60 along the bar), each point offset by half the
//  depth-weighted width, the star as four cubics, the gap a 7.04-unit stroke
//  round the star in the background's colour, the bar drawn again over it. This
//  is that construction ported line for line, for one job: the drawn mark
//  (`MarkGeometry`) is held to it by `MarkGeometryTests`, and the renders put
//  it beside the icon (`GlintUIDemo --render`). Nothing in the app draws it.

import CoreGraphics
import Foundation
import SwiftUI

/// G3·2b lit as the sketch builds it, in the same 200-unit box.
public enum MarkReference {
    /// The sketch's numbers for G3·2b lit (`MARKS`, code `G3·2b lit`).
    static let cx = 100.0, cy = 103.0, r = 84.0, w = 14.0, a0 = -56.0, corner = 16.0
    static let depth = 230.0, k = 1.7, minDepth = 0.4, ax = 56.0, ay = 12.0, az = -6.0
    static let barY = 9.0, barLength = 0.73, barWeight = 0.9, taperSpan = 0.3
    static let rv = 32.0, wide = 0.7, waist = 0.19, gapFraction = 0.22, dx = 5.0, dy = 4.0

    private static func radians(_ degrees: Double) -> Double { degrees * .pi / 180 }

    /// A point of the ring's plane, turned in space and seen in perspective:
    /// the screen point and the perspective scale (`project`).
    static func project(_ x: Double, _ y: Double) -> (point: CGPoint, scale: Double) {
        let (tx, ty, tz) = (radians(ax), radians(ay), radians(az))
        let x1 = x, y1 = y * cos(tx), z1 = y * sin(tx)
        let x2 = x1 * cos(ty) + z1 * sin(ty)
        let z2 = -x1 * sin(ty) + z1 * cos(ty)
        let x3 = x2 * cos(tz) - y1 * sin(tz)
        let y3 = x2 * sin(tz) + y1 * cos(tz)
        let s = depth / (depth - z2)
        return (CGPoint(x: cx + s * x3, y: cy + s * y3), s)
    }

    enum Part { case ring, corner, bar }
    struct Sample { let x: Double; let y: Double; let part: Part; let t: Double }

    /// The centre line in the ring's plane (`centreLine`).
    static var centreLine: [Sample] {
        var samples: [Sample] = []
        let aEnd = -360 + asin((barY + corner) / r) * 180 / .pi
        for i in 0 ... 300 {
            let t = Double(i) / 300, th = radians(a0 + (aEnd - a0) * t)
            samples.append(Sample(x: r * cos(th), y: r * sin(th), part: .ring, t: t))
        }
        let thE = radians(aEnd)
        let (ex, ey) = (r * cos(thE), r * sin(thE))
        let (dirX, dirY) = (sin(thE), -cos(thE))
        let u = (ey - barY) / -dirY
        let (kx, ky) = (ex + dirX * u, barY)
        let length = hypot(kx - ex, ky - ey)
        let (bx, by) = (kx - length, barY)
        for i in 1 ... 16 {
            let t = Double(i) / 16, a = (1 - t) * (1 - t), b = 2 * (1 - t) * t, d = t * t
            samples.append(Sample(x: a * ex + b * kx + d * bx, y: a * ey + b * ky + d * by, part: .corner, t: t))
        }
        let tipX = r * (1 - barLength)
        for i in 1 ... 60 {
            let t = Double(i) / 60
            samples.append(Sample(x: bx + (tipX - bx) * t, y: barY, part: .bar, t: t))
        }
        return samples
    }

    /// The depth-weighted width at a sample (`widthAt`).
    static func width(_ sample: Sample, scale: Double) -> Double {
        var value = w * max(minDepth, pow(scale, k))
        if sample.part == .ring, sample.t < taperSpan {
            value *= pow(sin(.pi / 2 * (sample.t / taperSpan)), 0.85)
        }
        if sample.part == .bar { value *= barWeight }
        return value
    }

    /// A run of samples outlined as a filled polygon (`outline`), and the
    /// screen point of its last sample.
    static func outline(_ samples: [Sample]) -> (path: CGPath, end: CGPoint) {
        let screen = samples.map { project($0.x, $0.y) }
        var left: [CGPoint] = []
        var right: [CGPoint] = []
        for index in screen.indices {
            let a = screen[max(0, index - 1)].point
            let b = screen[min(screen.count - 1, index + 1)].point
            var (tx, ty) = (b.x - a.x, b.y - a.y)
            let n = hypot(tx, ty) == 0 ? 1 : hypot(tx, ty)
            tx /= n
            ty /= n
            let h = width(samples[index], scale: screen[index].scale) / 2
            let p = screen[index].point
            left.append(CGPoint(x: p.x - ty * h, y: p.y + tx * h))
            right.append(CGPoint(x: p.x + ty * h, y: p.y - tx * h))
        }
        let path = CGMutablePath()
        path.addLines(between: left + right.reversed())
        path.closeSubpath()
        return (path, screen.last?.point ?? .zero)
    }

    /// The whole stroke, the bar alone, the star, the star's centre and the
    /// gap's stroke width.
    public static let layers: (whole: Path, bar: Path, star: Path, starCentre: CGPoint, gapWidth: CGFloat) = {
        let samples = centreLine
        let whole = outline(samples)
        let bar = outline(samples.filter { $0.part == .bar })
        let centre = CGPoint(x: whole.end.x + dx, y: whole.end.y + dy)
        let (rh, a, b) = (rv * wide, waist * rv * wide, waist * rv)
        let star = CGMutablePath()
        let (x, y) = (centre.x, centre.y)
        star.move(to: CGPoint(x: x, y: y - rv))
        star.addCurve(to: CGPoint(x: x + rh, y: y), control1: CGPoint(x: x + a, y: y - b), control2: CGPoint(x: x + a, y: y - b))
        star.addCurve(to: CGPoint(x: x, y: y + rv), control1: CGPoint(x: x + a, y: y + b), control2: CGPoint(x: x + a, y: y + b))
        star.addCurve(to: CGPoint(x: x - rh, y: y), control1: CGPoint(x: x - a, y: y + b), control2: CGPoint(x: x - a, y: y + b))
        star.addCurve(to: CGPoint(x: x, y: y - rv), control1: CGPoint(x: x - a, y: y - b), control2: CGPoint(x: x - a, y: y - b))
        star.closeSubpath()
        return (Path(whole.path), Path(bar.path), Path(star), centre, rv * gapFraction)
    }()

    /// The sketch's silhouette in one ink: the stroke less the gap (the star
    /// filled and stroked 7.04 wide with round joins), the bar again, the star.
    public static let ink: Path = {
        let (whole, bar, star, _, gap) = layers
        let starPath = star.cgPath
        let cut = starPath.union(starPath.copy(strokingWithWidth: gap, lineCap: .butt, lineJoin: .round, miterLimit: 10))
        return Path(whole.cgPath.subtracting(cut).union(bar.cgPath).union(starPath))
    }()

    /// The ring's top and bottom on screen (`ringBounds`), every 5°.
    public static let ringBounds: (top: CGFloat, bottom: CGFloat) = {
        var top = CGFloat.infinity
        var bottom = -CGFloat.infinity
        for step in 0 ..< 72 {
            let point = project(r * cos(radians(Double(step * 5))), r * sin(radians(Double(step * 5)))).point
            top = min(top, point.y)
            bottom = max(bottom, point.y)
        }
        return (top, bottom)
    }()
}

/// The sketch's G3·2b lit drawn the sketch's way — the stroke lit, the gap cut
/// in black, the bar again, the glow, the star — in its 200-unit box fitted to
/// the frame by the drawn mark's ink box, so the two can be laid side by side.
public struct MarkReferenceView: View {
    public init() {}

    public var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            guard let fit = MarkGeometry.fitting(rect) else { return }
            func fitted(_ path: Path) -> Path { path.applying(fit) }
            let (whole, bar, star, centre, gap) = MarkReference.layers
            let bounds = MarkReference.ringBounds
            let light = GraphicsContext.Shading.linearGradient(
                Gradient(stops: MarkLight.stops),
                startPoint: CGPoint(x: 0, y: bounds.top).applying(fit),
                endPoint: CGPoint(x: 0, y: bounds.bottom).applying(fit)
            )
            context.fill(Path(rect), with: .color(.black))
            context.fill(fitted(whole), with: light)
            context.fill(fitted(star), with: .color(.black))
            context.stroke(fitted(star), with: .color(.black),
                           style: StrokeStyle(lineWidth: gap * fit.a, lineJoin: .round))
            context.fill(fitted(bar), with: light)
            let middle = centre.applying(fit)
            let radius = MarkLight.glowRadius * fit.a
            context.fill(Path(ellipseIn: CGRect(x: middle.x - radius, y: middle.y - radius,
                                                width: 2 * radius, height: 2 * radius)),
                         with: .radialGradient(Gradient(colors: [Color.white.opacity(MarkLight.glowOpacity),
                                                                 Color.white.opacity(0)]),
                                               center: middle, startRadius: 0, endRadius: radius))
            context.fill(fitted(star), with: .color(.white))
        }
        .accessibilityHidden(true)
    }
}
