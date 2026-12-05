//  MarkGeometryTests.swift — G3·2b as data (M10a).
//
//  The mark's two sides are literal cubic Béziers (`MarkGeometry`), fitted to
//  the pick's own construction (`docs/handoff/design/logo/mark3.js`, ported as
//  `MarkReference`) with two stated tunings. These tests hold the curves to the
//  pick — point for point where nothing was tuned, and the two tunings to what
//  they say they fix — and to what the small sizes actually draw.
//
//  It also carries the pixel helpers the other mark tests share
//  (`MarkRaster`, `markRaster`), named so they cannot collide with another
//  file's private ones.

import AppKit
import SwiftUI
import Testing
@testable import GlintUI

// MARK: - Shared pixel helpers (MarkSurfaceTests, HeroBadgeTests, AppIconSpecTests)

/// One rasterised surface, y-down, straight (un-premultiplied) sRGB.
struct MarkRaster {
    let width: Int
    let height: Int
    let scale: CGFloat
    let alpha: [Double]
    let colours: [(red: Double, green: Double, blue: Double)]

    func index(_ x: Int, _ y: Int) -> Int { y * width + x }

    /// How far a pixel is from grey, 0…1: max − min of its sRGB channels.
    func chroma(_ x: Int, _ y: Int) -> Double {
        let colour = colours[index(x, y)]
        return max(colour.red, colour.green, colour.blue) - min(colour.red, colour.green, colour.blue)
    }

    /// WCAG relative luminance of a pixel's straight colour.
    func luminance(_ x: Int, _ y: Int) -> Double {
        let colour = colours[index(x, y)]
        return markLuminance(red: colour.red, green: colour.green, blue: colour.blue)
    }

    /// Every pixel centre with alpha above `minAlpha`, in points, y-down.
    func inkPoints(minAlpha: Double = 0.5) -> [CGPoint] {
        var points: [CGPoint] = []
        for y in 0 ..< height {
            for x in 0 ..< width where alpha[index(x, y)] > minAlpha {
                points.append(CGPoint(x: (Double(x) + 0.5) / scale, y: (Double(y) + 0.5) / scale))
            }
        }
        return points
    }

    /// The inked area in square points.
    func inkArea(minAlpha: Double = 0.5) -> Double {
        Double(alpha.count { $0 > minAlpha }) / Double(scale * scale)
    }
}

func markLuminance(red: Double, green: Double, blue: Double) -> Double {
    func linear(_ channel: Double) -> Double {
        channel <= 0.040_45 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
}

/// A `CGImage` read back as a `MarkRaster`, whatever its sample order.
func markRaster(_ cgImage: CGImage, scale: CGFloat) -> MarkRaster? {
    let rep = NSBitmapImageRep(cgImage: cgImage)
    guard let srgb = rep.converting(to: .sRGB, renderingIntent: .default) else { return nil }
    let alphaFirst = srgb.bitmapFormat.contains(.alphaFirst)
    let premultiplied = !srgb.bitmapFormat.contains(.alphaNonpremultiplied)
    let first = alphaFirst ? 1 : 0
    let alphaIndex = alphaFirst ? 0 : 3
    var alphas: [Double] = []
    var colours: [(red: Double, green: Double, blue: Double)] = []
    var pixel = [Int](repeating: 0, count: 5)
    for y in 0 ..< srgb.pixelsHigh {
        for x in 0 ..< srgb.pixelsWide {
            srgb.getPixel(&pixel, atX: x, y: y)
            let alpha = srgb.hasAlpha ? Double(pixel[alphaIndex]) / 255 : 1
            let divisor = premultiplied && alpha > 0 ? alpha : 1
            alphas.append(alpha)
            colours.append((min(Double(pixel[first]) / 255 / divisor, 1),
                            min(Double(pixel[first + 1]) / 255 / divisor, 1),
                            min(Double(pixel[first + 2]) / 255 / divisor, 1)))
        }
    }
    return MarkRaster(width: srgb.pixelsWide, height: srgb.pixelsHigh, scale: scale,
                      alpha: alphas, colours: colours)
}

/// A y-down `CGPath` filled black on a transparent canvas.
func markRaster(path: CGPath, canvas: CGSize, scale: CGFloat, offset: CGPoint = .zero) -> MarkRaster? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: Int((canvas.width * scale).rounded()),
                                  height: Int((canvas.height * scale).rounded()),
                                  bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.scaleBy(x: scale, y: scale)
    context.translateBy(x: 0, y: canvas.height)
    context.scaleBy(x: 1, y: -1)
    context.translateBy(x: offset.x, y: offset.y)
    context.addPath(path)
    context.setFillColor(gray: 0, alpha: 1)
    context.fillPath()
    guard let image = context.makeImage() else { return nil }
    return markRaster(image, scale: scale)
}

/// A SwiftUI view rendered at `scale`.
@MainActor
func markRaster(view: some View, scale: CGFloat) -> MarkRaster? {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    guard let image = renderer.cgImage else { return nil }
    return markRaster(image, scale: scale)
}

/// The furthest inked point within a cone about a direction from `centre`.
func markReach(_ ink: [CGPoint], from centre: CGPoint, dx: Double, dy: Double,
               withinCosine cosine: Double = 0.951) -> Double {
    let length = (dx * dx + dy * dy).squareRoot()
    var best = 0.0
    for point in ink {
        let vx = point.x - centre.x
        let vy = point.y - centre.y
        let radius = (vx * vx + vy * vy).squareRoot()
        guard radius > 0 else { continue }
        if (vx * dx + vy * dy) / (radius * length) > cosine, radius > best { best = radius }
    }
    return best
}


/// A path flattened to points no more than `step` canonical units apart along
/// each segment.
func markFlattened(_ path: CGPath, step: CGFloat = 0.05) -> [CGPoint] {
    var points: [CGPoint] = []
    var current = CGPoint.zero
    var start = CGPoint.zero
    func line(to end: CGPoint) {
        let count = max(1, Int((hypot(end.x - current.x, end.y - current.y) / step).rounded(.up)))
        for index in 1 ... count {
            let t = CGFloat(index) / CGFloat(count)
            points.append(CGPoint(x: current.x + (end.x - current.x) * t, y: current.y + (end.y - current.y) * t))
        }
    }
    path.applyWithBlock { element in
        let p = element.pointee.points
        switch element.pointee.type {
        case .moveToPoint:
            current = p[0]
            start = p[0]
            points.append(current)
        case .addLineToPoint:
            line(to: p[0])
            current = p[0]
        case .addQuadCurveToPoint:
            let (c, e) = (p[0], p[1])
            for index in 1 ... 400 {
                let t = CGFloat(index) / 400
                let m: CGFloat = 1 - t
                let (a, b, d) = (m * m, 2 * m * t, t * t)
                let x: CGFloat = a * current.x + b * c.x + d * e.x
                let y: CGFloat = a * current.y + b * c.y + d * e.y
                points.append(CGPoint(x: x, y: y))
            }
            current = e
        case .addCurveToPoint:
            let (c1, c2, e) = (p[0], p[1], p[2])
            for index in 1 ... 800 {
                let t = CGFloat(index) / 800
                let m: CGFloat = 1 - t
                let (a, b, c, d) = (m * m * m, 3 * m * m * t, 3 * m * t * t, t * t * t)
                let x: CGFloat = a * current.x + b * c1.x + c * c2.x + d * e.x
                let y: CGFloat = a * current.y + b * c1.y + c * c2.y + d * e.y
                points.append(CGPoint(x: x, y: y))
            }
            current = e
        case .closeSubpath:
            line(to: start)
            current = start
        @unknown default:
            break
        }
    }
    return points
}

/// The distance from `point` to the nearest of `points`.
func markDistance(_ point: CGPoint, to points: [CGPoint]) -> CGFloat {
    var best = CGFloat.infinity
    for other in points {
        let distance = hypot(other.x - point.x, other.y - point.y)
        if distance < best { best = distance }
    }
    return best
}

/// Where a side crosses the vertical line `x`: the y of the flattened point
/// nearest to it.
private func crossing(_ side: [CGPoint], x: CGFloat) -> CGFloat? {
    side.min { abs($0.x - x) < abs($1.x - x) }.map(\.y)
}

/// A spline written `[start, c1, c2, end, …]` as a path.
private func spline(_ points: [CGPoint]) -> CGPath {
    let path = CGMutablePath()
    guard let first = points.first else { return path }
    path.move(to: first)
    var index = 1
    while index + 2 < points.count {
        path.addCurve(to: points[index + 2], control1: points[index], control2: points[index + 1])
        index += 3
    }
    return path
}

// MARK: - Drawn curves, not a polyline

@Test func theOutlineIsDrawnCurves() {
    // Two sides of cubic segments — 11 outside, 12 inside — where the sketch
    // drew 377 straight segments a side.
    #expect((MarkGeometry.outerSide.count - 1) % 3 == 0 && (MarkGeometry.innerSide.count - 1) % 3 == 0)
    #expect((MarkGeometry.outerSide.count - 1) / 3 == 11)
    #expect((MarkGeometry.innerSide.count - 1) / 3 == 12)
    // Both sides start and end at the terminal: the stroke tapers to a point.
    #expect(MarkGeometry.outerSide.first == MarkGeometry.innerSide.last)
    #expect(MarkGeometry.terminal == CGPoint(x: 123.05, y: 70.18))

    // The closed outline: one subpath, the 23 curves and the bar's square end.
    var moves = 0, curves = 0, lines = 0, closes = 0
    MarkGeometry.orbitOutline.cgPath.applyWithBlock { element in
        switch element.pointee.type {
        case .moveToPoint: moves += 1
        case .addCurveToPoint: curves += 1
        case .addLineToPoint: lines += 1
        case .closeSubpath: closes += 1
        default: break
        }
    }
    #expect(moves == 1 && closes == 1)
    #expect(curves == 23, "the G has \(curves) curves")
    #expect(lines == 1, "the G has \(lines) straight segments: only the bar's end is straight")
}

@Test func theOutlineIsSmoothBetweenItsThreeCorners() {
    // G1 at every node of each side: the control points either side of a node
    // are on one line through it. The stroke's only corners are the
    // terminal's point and the bar's square end, both outside these sides.
    for (name, side) in [("outer", MarkGeometry.outerSide), ("inner", MarkGeometry.innerSide)] {
        var index = 3
        while index + 1 < side.count {
            let node = side[index]
            let before = CGPoint(x: node.x - side[index - 1].x, y: node.y - side[index - 1].y)
            let after = CGPoint(x: side[index + 1].x - node.x, y: side[index + 1].y - node.y)
            let angle = abs(atan2(before.x * after.y - before.y * after.x, before.x * after.x + before.y * after.y))
            #expect(angle < 0.6 * .pi / 180, "the \(name) side turns \(angle * 180 / .pi)° at \(node)")
            index += 3
        }
    }
}

// MARK: - The pick, held

@Test func theStarAndTheLightAreTheSketchs() {
    // The star's centre, reach and waist, and the light's span: the sketch's
    // numbers, recomputed by `MarkReference`.
    let reference = MarkReference.layers
    #expect(abs(MarkGeometry.starCentre.x - reference.starCentre.x) < 0.005)
    #expect(abs(MarkGeometry.starCentre.y - reference.starCentre.y) < 0.005)
    let star = MarkGeometry.starOutline.cgPath.boundingBoxOfPath
    let sketchStar = reference.star.cgPath.boundingBoxOfPath
    for (one, other) in [(star.minX, sketchStar.minX), (star.maxX, sketchStar.maxX),
                         (star.minY, sketchStar.minY), (star.maxY, sketchStar.maxY)] {
        #expect(abs(one - other) < 0.01, "the star's edge is at \(one), the sketch's at \(other)")
    }
    #expect(abs(star.height - 64) < 0.01 && abs(star.width - 44.8) < 0.01)
    #expect(abs(MarkGeometry.gap * 2 - reference.gapWidth) < 1e-9)
    // The light spans the sketch's own ring bounds, sampled every 5°.
    #expect(abs(MarkGeometry.ringBounds.top - MarkReference.ringBounds.top) < 0.01)
    #expect(abs(MarkGeometry.ringBounds.bottom - MarkReference.ringBounds.bottom) < 0.01)
}

@Test func theOutlineFollowsThePickWhereNothingWasTuned() {
    // Every vertex of the sketch's polygon is within 0.2 units of the drawn
    // outline — 0.6 px on the 1024 px icon, where a unit is 3.2 px — except
    // where a tuning moved it: the bar's first quarter, where its weight now
    // eases in, and the 5 units of bar past the star's centre, which now end
    // under it. And every point of the drawn outline is within 0.2 of the
    // sketch's polygon, but for those same two stretches of the bar.
    let samples = MarkReference.centreLine
    let drawn = markFlattened(MarkGeometry.orbitOutline.cgPath)
    let sketch = markFlattened(MarkReference.layers.whole.cgPath)
    var vertices: [CGPoint] = []
    MarkReference.layers.whole.cgPath.applyWithBlock { element in
        if element.pointee.type != .closeSubpath { vertices.append(element.pointee.points[0]) }
    }
    #expect(vertices.count == 2 * samples.count)
    let starX = MarkGeometry.starCentre.x
    var compared = 0
    var worst: CGFloat = 0
    for (index, vertex) in vertices.enumerated() {
        let sample = samples[index < samples.count ? index : 2 * samples.count - 1 - index]
        if sample.part == .bar, sample.t <= 0.25 || vertex.x < starX + 1 { continue }
        compared += 1
        let distance = markDistance(vertex, to: drawn)
        worst = max(worst, distance)
        #expect(distance < 0.2, "the sketch's \(sample.part) vertex \(vertex) is \(distance) from the drawn outline")
    }
    #expect(compared > 650, "only \(compared) vertices compared")

    // The other way. The bar runs from the corner's join (x 166.6) to the
    // star; its first quarter is x 156.1 to 166.6.
    func tuned(_ point: CGPoint) -> Bool {
        guard point.y > 90, point.y < 116 else { return false }
        return point.x < starX + 1 || (point.x > 155.5 && point.x < 167.5)
    }
    var drawnWorst: CGFloat = 0
    // Every eighth point: about a fifth of a unit apart along the outline.
    for (index, point) in drawn.enumerated() where index % 8 == 0 && !tuned(point) {
        drawnWorst = max(drawnWorst, markDistance(point, to: sketch))
    }
    #expect(drawnWorst < 0.2, "a point of the drawn outline is \(drawnWorst) from the sketch's polygon")
}

@Test func theBarEndsUnderTheStar() {
    // **Tuning 2.** The sketch ran the bar 5 units past the star's centre and
    // its square end showed above the star's leading arm, a nub of grey at the
    // 1024 px size. The drawn bar ends at the star's centre: both corners of
    // its end inside the star, where the sketch's top corner is outside it.
    let top = MarkGeometry.outerSide[MarkGeometry.outerSide.count - 1]
    let bottom = MarkGeometry.innerSide[0]
    #expect(abs((top.x + bottom.x) / 2 - MarkGeometry.starCentre.x) < 0.05,
            "the bar's end is centred at x \((top.x + bottom.x) / 2), the star's centre at \(MarkGeometry.starCentre.x)")
    let star = MarkGeometry.starOutline.cgPath
    #expect(star.contains(top) && star.contains(bottom), "the bar's end shows outside the star")

    var corners: [CGPoint] = []
    MarkReference.layers.bar.cgPath.applyWithBlock { element in
        if element.pointee.type != .closeSubpath { corners.append(element.pointee.points[0]) }
    }
    let half = corners.count / 2
    let sketchTop = corners[half - 1]
    #expect(!MarkReference.layers.star.cgPath.contains(sketchTop),
            "the sketch's bar end \(sketchTop) is inside its star: the tuning fixes nothing")
}

@Test func theBarsWeightEasesIn() {
    // **Tuning 1.** The sketch drew the corner at full weight and the bar at
    // 0.9 of it, so the stroke stepped 1.3 units thinner where they met — a
    // notch in both edges. Measured as the stroke's width along the bar's top
    // edge, from the corner's join to the star. The drawn width eases from
    // 13.32 to 12.14 over the bar's first quarter, steepest at 0.09 a half
    // unit; the sketch's jumps 0.68 between two samples 0.7 units apart.
    let inner = markFlattened(spline(MarkGeometry.innerSide)).filter { $0.y > 100 && $0.y < 115 }
    let outer = markFlattened(spline(MarkGeometry.outerSide)).filter { $0.y > 92 && $0.y < 101 }
    var widths: [CGFloat] = []
    var x: CGFloat = 170
    while x > MarkGeometry.starCentre.x + 2 {
        if let top = outer.min(by: { abs($0.x - x) < abs($1.x - x) }) {
            widths.append(markDistance(top, to: inner))
        }
        x -= 0.5
    }
    #expect(widths.count > 70)
    let drawnStep = zip(widths, widths.dropFirst()).map { abs($1 - $0) }.max() ?? 1
    #expect(drawnStep < 0.1, "the drawn bar's width changes \(drawnStep) in half a unit")
    #expect((widths.max() ?? 0) - (widths.min() ?? 0) > 1, "the bar's weight does not ease from the corner's")

    // The sketch's polygon: its left side is the outer edge, sample for
    // sample; its right side the inner.
    var vertices: [CGPoint] = []
    MarkReference.layers.whole.cgPath.applyWithBlock { element in
        if element.pointee.type != .closeSubpath { vertices.append(element.pointee.points[0]) }
    }
    let count = vertices.count / 2
    let sketchInner = markFlattened({
        let path = CGMutablePath()
        path.addLines(between: Array(vertices[count...]))
        return path
    }())
    let sketchWidths = vertices[..<count].filter { $0.x > MarkGeometry.starCentre.x + 2 && $0.x < 170 && $0.y < 101 && $0.y > 92 }
        .map { markDistance($0, to: sketchInner) }
    let sketchStep = zip(sketchWidths, sketchWidths.dropFirst()).map { abs($1 - $0) }.max() ?? 0
    #expect(sketchStep > 0.5, "the sketch's notch measures \(sketchStep): the tuning fixes nothing")
}

@MainActor
@Test func theSilhouetteIsThePicks() throws {
    // The master ink and the sketch's ink, rasterised at 4 px a unit. They
    // differ along the bar, where the tunings are, and by a pixel's edge all
    // round the ring, where the sketch's 300 chords cut inside the curve they
    // sample (its leftmost point is 0.1 unit in from the construction's).
    // Measured: 0.7 % of the ink in all, 0.32 % away from the bar.
    let box = CGSize(width: 200, height: 200)
    let drawn = try #require(markRaster(path: MarkGeometry.canonicalPath(.ink).cgPath, canvas: box, scale: 4))
    let sketch = try #require(markRaster(path: MarkReference.ink.cgPath, canvas: box, scale: 4))
    var inked = 0
    var differing = 0
    var outsideTunings = 0
    for y in 0 ..< drawn.height {
        for x in 0 ..< drawn.width {
            let one = drawn.alpha[drawn.index(x, y)] > 0.5
            let other = sketch.alpha[sketch.index(x, y)] > 0.5
            if other { inked += 1 }
            guard one != other else { continue }
            differing += 1
            let point = CGPoint(x: (Double(x) + 0.5) / 4, y: (Double(y) + 0.5) / 4)
            // The tunings live along the bar, between the star and the corner.
            if !(point.x > 118 && point.x < 172 && point.y > 90 && point.y < 116) { outsideTunings += 1 }
        }
    }
    #expect(inked > 0)
    #expect(Double(differing) / Double(inked) < 0.01, "\(differing) of \(inked) pixels differ from the pick")
    #expect(Double(outsideTunings) / Double(inked) < 0.005,
            "\(outsideTunings) pixels differ from the pick away from the bar")
}

// MARK: - The ink box and fitting

@Test func theInkBox() {
    let box = MarkGeometry.inkBox
    #expect(abs(box.minX - 2.74) < 0.01 && abs(box.minY - 65.27) < 0.01, "the ink box starts at \(box.origin)")
    #expect(abs(box.width - 193.20) < 0.01 && abs(box.height - 117.01) < 0.01, "the ink box is \(box.size)")
    // The sketch's polygon reaches within a tenth of a unit of it.
    let sketch = MarkReference.ink.cgPath.boundingBoxOfPath
    #expect(abs(sketch.minX - box.minX) < 0.11 && abs(sketch.maxX - box.maxX) < 0.11)
    #expect(abs(sketch.minY - box.minY) < 0.11 && abs(sketch.maxY - box.maxY) < 0.11)
    #expect(abs(box.width / box.height - 1.65) < 0.01)
}

@Test func theMarkFitsTheRectangleItIsAskedFor() {
    let rect = CGRect(x: 0, y: 0, width: 18, height: 18)
    let bounds = GlintMark().path(in: rect).cgPath.boundingBoxOfPath
    #expect(!bounds.isEmpty)
    // Fitted by width, centred.
    #expect(rect.insetBy(dx: -0.01, dy: -0.01).contains(bounds))
    #expect(abs(bounds.width - 18) < 0.01)
    #expect(abs(bounds.height - 18 * MarkGeometry.inkBox.height / MarkGeometry.inkBox.width) < 0.01)
    #expect(abs(bounds.midX - rect.midX) < 0.01 && abs(bounds.midY - rect.midY) < 0.01)
    #expect(abs(MarkGeometry.fittedWidth(in: rect) - 18) < 1e-9)
    // The parts are fitted by the ink's box, not their own.
    let star = GlintMark(.star).path(in: rect).cgPath.boundingBoxOfPath
    let orbit = GlintMark(.orbit).path(in: rect).cgPath.boundingBoxOfPath
    #expect(bounds.insetBy(dx: -0.01, dy: -0.01).contains(star))
    #expect(abs(orbit.union(star).width - bounds.width) < 0.01)
    // A degenerate rect is the empty path, not a crash or a stray dot.
    #expect(GlintMark().path(in: .zero).isEmpty)
    #expect(MarkGeometry.fitting(.zero) == nil)
}

// MARK: - What a 1x screen draws

@MainActor
@Test func theGReadsAtOneX() throws {
    // The menu bar's mark and the spark's, in rectangles 16.9 and 18 pt wide,
    // rasterised at exactly 1 px a point with the optics they draw there: the
    // ring's hole is open, the far side is there and the star's centre is ink.
    // That the star stands clear of the G — the terminal included — is
    // `MarkOpticsTests.theStarStandsFreeWhereItShips`'.
    let cases: [(name: String, width: CGFloat)] = [
        ("menu bar", MarkSurface.menuBar.markWidth()),
        ("spark", MarkSurface.spark.markWidth()),
    ]
    for item in cases {
        let optics = MarkOptics.forMark(pixelsWide: item.width)
        let height = item.width * MarkGeometry.inkBox.height / MarkGeometry.inkBox.width
        let rect = CGRect(x: 1, y: 1, width: item.width, height: height)
        let canvas = CGSize(width: item.width + 2, height: height + 2)
        let sheet = try #require(markRaster(path: GlintMark(.ink, optics: optics).path(in: rect).cgPath,
                                            canvas: canvas, scale: 1))
        let fit = try #require(MarkGeometry.fitting(rect, optics: optics))
        func alpha(_ canonical: CGPoint) -> Double {
            let point = canonical.applying(fit)
            let x = min(max(Int(point.x), 0), sheet.width - 1)
            let y = min(max(Int(point.y), 0), sheet.height - 1)
            return sheet.alpha[sheet.index(x, y)]
        }
        #expect(alpha(CGPoint(x: 62, y: 117)) < 0.2, "\(item.name): the ring's hole is filled")
        #expect(alpha(MarkGeometry.starCentre) > 0.8, "\(item.name): the star's centre is not ink")
        #expect(alpha(CGPoint(x: 100, y: 170)) > 0.8, "\(item.name): the near side is not ink")
        // The far side, on the column through its middle.
        let column = Int(CGPoint(x: 75, y: 0).applying(fit).x)
        let top = Int(CGPoint(x: 0, y: 60).applying(fit).y), bottom = Int(CGPoint(x: 0, y: 78).applying(fit).y)
        let farSide = (max(top, 0) ... min(bottom, sheet.height - 1)).map { sheet.alpha[sheet.index(column, $0)] }
        #expect(farSide.reduce(0, +) > 0.9, "\(item.name): the far side inks \(farSide.reduce(0, +)) px")
    }
}

@Test func onePathEveryPart() {
    // Every part is closed, and the ink holds the orbit and the star.
    for part in MarkPart.allCases {
        let path = MarkGeometry.canonicalPath(part).cgPath
        #expect(!path.isEmpty, "\(part) is empty")
    }
    let ink = MarkGeometry.canonicalPath(.ink).cgPath
    #expect(ink.contains(MarkGeometry.starCentre))
    #expect(ink.contains(CGPoint(x: 100, y: 170)))
    #expect(!ink.contains(CGPoint(x: 62, y: 117)))
}
