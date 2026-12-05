//  MarkOpticsTests.swift — the mark's per-size optical corrections (M10a,
//  DESIGN decision 342).
//
//  The rule is values — growth in device pixels at the app icon's 16, 32 and
//  64 px, 1.75 px of gap round the star, the star standing free and the glow
//  gone below 128 and 64 — and these tests hold both the values and what they
//  buy, **measured on what ships**: the values on the transform each surface
//  actually fits its real rectangle with (the review found the rule stated in
//  pixels and delivered at the pre-fit scale, up to 15 % short), and the
//  star's separation on the committed icon PNGs, the menu bar's image and the
//  spark's and capsule's glyphs as they render, at their real positions — not
//  on a raster of the parts placed where it is convenient.

import AppKit
import ImageIO
import SwiftUI
import Testing
@testable import GlintUI

/// The repository root, from this file's own path.
private let repositoryRoot: URL = {
    var url = URL(fileURLWithPath: #filePath)
    for _ in 0 ..< 5 { url.deleteLastPathComponent() }
    return url
}()

/// **Where a surface really draws its mark**, in device pixels: the canvas
/// it is drawn on, the rectangle the mark is fitted to inside it, and the
/// optics the surface's own code picks for it.
private struct Placement {
    let name: String
    let canvas: CGSize
    let rect: CGRect
    let optics: MarkOptics
}

/// The app icon at `pixels`, as `AppIconArtwork` lays it out: the tile
/// centred on the canvas, the mark's rectangle centred on the tile
/// (`MarkSurface.appIcon`), its optics `forAppIcon`.
private func iconPlacement(_ pixels: Int) -> Placement {
    let side = CGFloat(pixels)
    let tile = side * AppIconSpec.body / AppIconSpec.canvas
    let rect = MarkSurface.appIcon.markRect(on: tile).offsetBy(dx: (side - tile) / 2, dy: (side - tile) / 2)
    return Placement(name: "the \(pixels) px icon", canvas: CGSize(width: side, height: side), rect: rect,
                     optics: .forAppIcon(pixels: pixels))
}

/// The far side's ink, in pixels, down the column through canonical x
/// `column` on the icon at `pixels`, drawn where the icon draws it with
/// `optics` — the far side's thin stretch out of the terminal's taper.
private func farSide(icon pixels: Int, optics: MarkOptics, column: CGFloat = farSideColumn) -> Double? {
    let placement = iconPlacement(pixels)
    guard let fit = MarkGeometry.fitting(placement.rect, optics: optics),
          let sheet = markRaster(path: MarkGeometry.path(.ink, in: placement.rect, optics: optics).cgPath,
                                 canvas: placement.canvas, scale: 1)
    else { return nil }
    let x = Int(CGPoint(x: column, y: 0).applying(fit).x)
    let top = Int(CGPoint(x: 0, y: 50).applying(fit).y)
    let bottom = Int(CGPoint(x: 0, y: 85).applying(fit).y)
    return (max(top, 0) ... min(bottom, sheet.height - 1)).reduce(0.0) { $0 + sheet.alpha[sheet.index(x, $1)] }
}

/// The column the far side is measured down: canonical x 60, where the far
/// side is out of the terminal's taper and still the thinnest of the ring,
/// and which the gap round the star leaves alone at every size (at 16 px the
/// gap reaches x 75 on the far side).
private let farSideColumn: CGFloat = 60

/// The menu bar's image at a scale: `MenuBarIcon.markRect` on the 18 pt
/// canvas, its optics picked as the drawing handler picks them.
@MainActor
private func menuBarPlacement(_ scale: CGFloat) -> Placement {
    let rect = MenuBarIcon.markRect
    let side = MenuBarIcon.glyphSize * scale
    return Placement(name: "the menu bar at \(Int(scale))x", canvas: CGSize(width: side, height: side),
                     rect: CGRect(x: rect.minX * scale, y: rect.minY * scale,
                                  width: rect.width * scale, height: rect.height * scale),
                     optics: .forMark(in: rect, scale: scale))
}

/// A `SparkGlyph` of `side` points at a scale: the mark fitted to the
/// glyph's square frame, its optics `GlintMark(displayScale:)`'s.
private func glyphPlacement(_ name: String, side: CGFloat, scale: CGFloat) -> Placement {
    let frame = CGRect(x: 0, y: 0, width: side, height: side)
    return Placement(name: "\(name) at \(Int(scale))x", canvas: CGSize(width: side * scale, height: side * scale),
                     rect: CGRect(x: 0, y: 0, width: side * scale, height: side * scale),
                     optics: GlintMark(displayScale: scale).optics(in: frame))
}

/// Every placement below the master size: the icon at 16, 32 and 64 px, the
/// menu bar, the spark and the capsule at 1x and 2x.
@MainActor
private func shippedPlacements() -> [Placement] {
    var placements = [16, 32, 64].map(iconPlacement)
    for scale in [CGFloat(1), 2] {
        placements.append(menuBarPlacement(scale))
        placements.append(glyphPlacement("the spark", side: MarkSurface.spark.markWidth(), scale: scale))
        placements.append(glyphPlacement("the capsule", side: MarkSurface.capsule.markWidth(), scale: scale))
    }
    return placements
}

/// **The brightest path from the star to the ring**: over every path of
/// pixels from one only the star inks to one only the G inks, the darkest
/// pixel's `value` — the highest the path can keep it. Side to side
/// (4-connected) or through corners too (8-connected). Under a visible
/// threshold, there is a dark pixel between the star and the G on every
/// path; over it, they touch.
///
/// Found by adding the pixels brightest first and joining each to the added
/// neighbours it touches: the value at which a star pixel and a G pixel first
/// share a region is the answer.
private func brightestPath(_ value: [Double], width: Int, height: Int,
                           from: [Bool], to: [Bool], diagonals: Bool) -> Double {
    var parent = Array(0 ..< value.count)
    var hasStar = from
    var hasRing = to
    var added = [Bool](repeating: false, count: value.count)
    func root(_ index: Int) -> Int {
        var index = index
        while parent[index] != index {
            parent[index] = parent[parent[index]]
            index = parent[index]
        }
        return index
    }
    for index in value.indices.sorted(by: { value[$0] > value[$1] }) {
        added[index] = true
        let (x, y) = (index % width, index / width)
        for dy in -1 ... 1 {
            for dx in -1 ... 1 where (dx != 0 || dy != 0) && (diagonals || dx == 0 || dy == 0) {
                let (nx, ny) = (x + dx, y + dy)
                guard nx >= 0, ny >= 0, nx < width, ny < height, added[ny * width + nx] else { continue }
                let (one, other) = (root(index), root(ny * width + nx))
                guard one != other else { continue }
                parent[other] = one
                hasStar[one] = hasStar[one] || hasStar[other]
                hasRing[one] = hasRing[one] || hasRing[other]
            }
        }
        let joined = root(index)
        if hasStar[joined], hasRing[joined] { return value[index] }
    }
    return -1
}

/// The pixels only the star inks and only the G inks, at a placement, from
/// the two parts rasterised there.
private func starAndRing(_ placement: Placement) -> (star: [Bool], ring: [Bool])? {
    guard let star = markRaster(path: MarkGeometry.path(.star, in: placement.rect, optics: placement.optics).cgPath,
                                canvas: placement.canvas, scale: 1),
          let ring = markRaster(path: MarkGeometry.path(.orbit, in: placement.rect, optics: placement.optics).cgPath,
                                canvas: placement.canvas, scale: 1)
    else { return nil }
    return (star.alpha.indices.map { star.alpha[$0] > 0.5 && ring.alpha[$0] < 0.25 },
            ring.alpha.indices.map { ring.alpha[$0] > 0.5 && star.alpha[$0] < 0.25 })
}

/// The separation measured on a drawn raster's `value` at a placement:
/// side to side, and through corners.
private func separation(_ value: [Double], _ sheet: MarkRaster, at placement: Placement) -> (side: Double, corner: Double)? {
    guard let (star, ring) = starAndRing(placement),
          star.count == value.count, star.contains(true), ring.contains(true) else { return nil }
    return (brightestPath(value, width: sheet.width, height: sheet.height, from: star, to: ring, diagonals: false),
            brightestPath(value, width: sheet.width, height: sheet.height, from: star, to: ring, diagonals: true))
}

/// An `NSImage` drawn into a bitmap at `scale`, as AppKit draws a menu-bar
/// representation.
@MainActor
private func bitmap(_ image: NSImage, scale: Int) -> MarkRaster? {
    let size = image.size
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { return nil }
    rep.size = size
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    image.draw(in: CGRect(origin: .zero, size: size))
    NSGraphicsContext.restoreGraphicsState()
    return rep.cgImage.flatMap { markRaster($0, scale: CGFloat(scale)) }
}

/// A committed icon PNG, read back.
private func committedIcon(_ filename: String) -> MarkRaster? {
    let url = repositoryRoot.appendingPathComponent("App/Assets.xcassets/AppIcon.appiconset/\(filename)")
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
    return markRaster(image, scale: 1)
}

// MARK: - The rule, as values

@Test func theRuleAsValues() {
    #expect(MarkOptics.growthAnchors.map(\.iconPixels) == [16, 32, 64, 128])
    #expect(MarkOptics.growthAnchors.map(\.growthPixels) == [0.5, 0.35, 0.2, 0])
    #expect(MarkOptics.minimumGapPixels == 1.75)
    #expect(MarkOptics.smallestGlowingIcon == 64)
    #expect(MarkOptics.master == MarkOptics(growth: 0, gap: 3.52, starStandsFree: false, glow: true))

    // From the 128 px icon up: the master, exactly.
    for pixels in [128, 256, 512, 1024] {
        #expect(MarkOptics.forAppIcon(pixels: pixels) == .master, "the \(pixels) px icon is not the master")
    }
    // Below it: the star free, and the glow at 64 alone.
    for pixels in [16, 32, 64] {
        let optics = MarkOptics.forAppIcon(pixels: pixels)
        #expect(optics.starStandsFree, "\(pixels) px: the star does not stand free")
        #expect(optics.glow == (pixels >= 64), "\(pixels) px: glow \(optics.glow)")
    }
    // A mark of no width, or of none at all, is drawn as the master.
    #expect(MarkOptics.forMark(pixelsWide: 0) == .master)
    #expect(MarkOptics.forMark(pixelsWide: .nan) == .master)
}

@MainActor
@Test func theRuleIsDeliveredAtTheScaleDrawn() throws {
    // **The values are pixels on the screen, not pixels of a width the mark
    // is not drawn at.** For every surface below the master size, on the
    // transform its real rectangle is fitted with (`MarkGeometry.fitting`,
    // which grows the ink box by the growth first and so draws the mark
    // smaller than the master would be): each edge moves out by exactly the
    // anchors' growth for the mark's width — 0.5, 0.35 and 0.2 px on the
    // icon at 16, 32 and 64 — and the gap round the star is 1.75 px.
    //
    // The review's finding: the optics divided by the width before the fit,
    // so the 16 px icon got 0.43 px of growth and 0.86 px of gap, and the
    // test that checked the rule divided by the same width and could not see
    // it. Measured since: growth to the thousandth of a pixel, gap 1.750.
    for placement in shippedPlacements() {
        let fit = try #require(MarkGeometry.fitting(placement.rect, optics: placement.optics))
        let nominal = MarkGeometry.fittedWidth(in: placement.rect)
        let growth = placement.optics.growth * fit.a
        let wanted = MarkOptics.growthPixels(forMarkPixelsWide: nominal)
        #expect(abs(growth - wanted) < 0.002, "\(placement.name): growth \(growth) px, the rule \(wanted)")
        let gap = placement.optics.gap * fit.a
        #expect(abs(gap - MarkOptics.minimumGapPixels) < 0.002, "\(placement.name): gap \(gap) px")
        // The grown ink fills its rectangle and never leaves it.
        let ink = MarkGeometry.path(.ink, in: placement.rect, optics: placement.optics).boundingRect
        #expect(placement.rect.insetBy(dx: -0.01, dy: -0.01).contains(ink),
                "\(placement.name): the ink \(ink) leaves its rectangle \(placement.rect)")
    }
    for (pixels, growth) in [(16, 0.5), (32, 0.35), (64, 0.2)] {
        let placement = iconPlacement(pixels)
        let fit = try #require(MarkGeometry.fitting(placement.rect, optics: placement.optics))
        #expect(abs(placement.optics.growth * fit.a - growth) < 0.002,
                "the \(pixels) px icon grows \(placement.optics.growth * fit.a) px, not \(growth)")
    }
}

@Test func theCorrectionsOnlyGrowAsTheMarkShrinks() throws {
    // Over every width from 4 px to 120, in tenths, in a rectangle of the
    // mark's own proportions and in a square one: the growth **as drawn**
    // never falls as the mark gets smaller, the gap as drawn is 1.75 px
    // below the master size, and the master's gap is never cut.
    let box = MarkGeometry.inkBox
    for square in [false, true] {
        var previous = -1.0
        var width: CGFloat = 120
        while width >= 4 {
            let rect = CGRect(x: 0, y: 0, width: width, height: square ? width : width * box.height / box.width)
            let optics = MarkOptics.forMark(in: rect, scale: 1)
            let fit = try #require(MarkGeometry.fitting(rect, optics: optics))
            let growth = Double(optics.growth * fit.a)
            #expect(growth >= previous - 0.002, "at \(width) px (square: \(square)) the growth shrinks to \(growth)")
            if optics != .master {
                #expect(abs(optics.gap * fit.a - MarkOptics.minimumGapPixels) < 0.002,
                        "at \(width) px (square: \(square)) the gap is \(optics.gap * fit.a) px")
            }
            #expect(optics.gap >= MarkGeometry.gap)
            previous = growth
            width -= 0.1
        }
    }
}

// MARK: - What it buys, measured

@MainActor
@Test func theFarSideKeepsItsStroke() throws {
    // The far side's ink down a column through its thin stretch, on the icon
    // at 16, 32 and 64 px as the icon draws it: a pixel and more with the
    // optics, where the master leaves it under half a pixel at 16.
    //
    // Measured at canonical x 60: 16 px 1.00 (master 0.38), 32 px 1.53
    // (master 0.83), 64 px 2.13 (master 1.73).
    for pixels in [16, 32, 64] {
        let corrected = try #require(farSide(icon: pixels, optics: .forAppIcon(pixels: pixels)))
        let master = try #require(farSide(icon: pixels, optics: .master))
        #expect(corrected >= 0.98, "the \(pixels) px icon's far side inks \(corrected) px")
        #expect(corrected > master + 0.3, "the \(pixels) px icon's correction adds \(corrected - master) px")
    }
    let master = try #require(farSide(icon: 16, optics: .master))
    #expect(master < 0.5, "the master's far side at 16 px inks \(master) px: the correction is not needed")
}

@MainActor
@Test func theStarStandsFreeWhereItShips() throws {
    // **Below the master size the star, the G and its bar are three things on
    // the pixels that ship**: on every path of pixels from one only the star
    // inks to one only the G inks, some pixel is dark — under 0.15 side to
    // side, and under 0.3 through corners. Measured on the committed icon
    // PNGs (the brightest channel, on the black tile), on the menu bar's
    // image as AppKit draws each representation, and on the spark's and the
    // capsule's glyphs as they render, each at its real position; the star's
    // and the G's own pixels from the two parts rasterised at that position.
    //
    // The review's finding: the shipped 16 px icon ran 0.51 ink from the
    // star into the ring, and the test it replaced passed by placing the
    // parts at a convenient origin and thresholding them apart. Measured
    // since, with the 1.75 px gap: side to side 0.00–0.07, through corners
    // 0.08–0.25 (the spark at 2x the highest); with a 1.5 px gap the 64 px
    // icon's corner path is 0.37, with the old 1 px every surface's side path
    // is 0.19–0.37.
    var drawn: [(Placement, MarkRaster, [Double])] = []
    for (pixels, filename) in [(16, "icon_16x16.png"), (32, "icon_16x16@2x.png")] {
        let sheet = try #require(committedIcon(filename), "\(filename) could not be read")
        drawn.append((iconPlacement(pixels), sheet, sheet.colours.map { max($0.red, $0.green, $0.blue) }))
    }
    for scale in [1, 2] {
        let image = try #require(MenuBarIcon.image(.normal))
        let sheet = try #require(bitmap(image, scale: scale))
        drawn.append((menuBarPlacement(CGFloat(scale)), sheet, sheet.alpha))
        for (name, side, chrome) in [("the spark", MarkSurface.spark.markWidth(), SparkIcon.Chrome.sparkPlate),
                                     ("the capsule", MarkSurface.capsule.markWidth(), .popover)] {
            let glyph = try #require(markRaster(
                view: SparkGlyph(size: side, design: DesignContext(reduceMotion: true, opaqueChrome: false, dark: true),
                                 on: chrome).frame(width: side, height: side),
                scale: CGFloat(scale)
            ))
            drawn.append((glyphPlacement(name, side: side, scale: CGFloat(scale)), glyph, glyph.alpha))
        }
    }
    // The 64 px icon draws the glow, a halo that is meant to fill the space
    // round the star; its separation is the ink's, measured on the mark as
    // the icon places it.
    let sixtyFour = iconPlacement(64)
    let ink = try #require(markRaster(path: MarkGeometry.path(.ink, in: sixtyFour.rect, optics: sixtyFour.optics).cgPath,
                                      canvas: sixtyFour.canvas, scale: 1))
    drawn.append((sixtyFour, ink, ink.alpha))
    #expect(drawn.count == 9)
    for (placement, sheet, value) in drawn {
        try #require(sheet.width == Int(placement.canvas.width) && sheet.height == Int(placement.canvas.height),
                     "\(placement.name) rendered \(sheet.width) × \(sheet.height)")
        let measured = try #require(separation(value, sheet, at: placement), "\(placement.name): no star or no ring")
        #expect(measured.side < 0.15, "\(placement.name): the star runs into the G at \(measured.side) side to side")
        #expect(measured.corner < 0.3, "\(placement.name): the star runs into the G at \(measured.corner) through corners")
    }
    // …and with the glow, the 64 px icon's cut still reads: the halo lifts
    // its darkest point to 0.31 of white, against the star's white and the
    // ring's near-white (`icon_32x32@2x.png`).
    let committed = try #require(committedIcon("icon_32x32@2x.png"))
    let glowing = try #require(separation(committed.colours.map { max($0.red, $0.green, $0.blue) }, committed, at: sixtyFour))
    #expect(glowing.side < 0.35, "the 64 px icon's glow runs the star into the G at \(glowing.side)")

    // At the master the bar runs into the star, by design: a path of full
    // ink joins them (on the 128 px icon, the smallest that draws it).
    let master = iconPlacement(128)
    let masterInk = try #require(markRaster(path: MarkGeometry.path(.ink, in: master.rect, optics: .master).cgPath,
                                            canvas: master.canvas, scale: 1))
    let joined = try #require(separation(masterInk.alpha, masterInk, at: master))
    #expect(joined.side > 0.99, "at the master the star stands apart from the bar (\(joined.side))")

    // And the rule holds off the pixel grid too: at every quarter-pixel phase
    // the flat surfaces could be drawn at, side to side.
    for placement in shippedPlacements() where !placement.name.contains("icon") {
        for phase in [CGFloat(0.25), 0.5, 0.75] {
            let shifted = Placement(name: placement.name,
                                    canvas: CGSize(width: placement.canvas.width + 1, height: placement.canvas.height + 1),
                                    rect: placement.rect.offsetBy(dx: phase, dy: phase), optics: placement.optics)
            let sheet = try #require(markRaster(path: MarkGeometry.path(.ink, in: shifted.rect, optics: shifted.optics).cgPath,
                                                canvas: shifted.canvas, scale: 1))
            let measured = try #require(separation(sheet.alpha, sheet, at: shifted))
            #expect(measured.side < 0.15, "\(placement.name) at a \(phase) px phase: \(measured.side) side to side")
        }
    }
}

@MainActor
@Test func theGlowIsDrawnOnlyWhereTheOpticsSay() throws {
    // `LitMark` draws the glow when it is asked to and the optics have one:
    // the same mark with the glow's flag on and off differs around the star
    // only then.
    func drawn(_ optics: MarkOptics, glow: Bool) -> MarkRaster? {
        markRaster(view: LitMark(optics: optics, glow: glow).frame(width: 120, height: 73).background(Color.black),
                   scale: 1)
    }
    func differs(_ one: MarkRaster, _ other: MarkRaster) -> Bool {
        zip(one.colours, other.colours).contains { abs($0.red - $1.red) > 0.02 }
    }
    let with = try #require(drawn(.master, glow: true))
    let without = try #require(drawn(.master, glow: false))
    #expect(differs(with, without), "the master draws no glow")
    let small = MarkOptics.forAppIcon(pixels: 32)
    #expect(!small.glow)
    let smallWith = try #require(drawn(small, glow: true))
    let smallWithout = try #require(drawn(small, glow: false))
    #expect(!differs(smallWith, smallWithout), "the 32 px optics draw a glow")
}

// MARK: - The optics follow the screen

@MainActor
@Test func theOpticsFollowTheScreen() throws {
    // `GlintMark(displayScale:)` picks the optics for the width it is fitted
    // to on that screen; so does the menu bar's image, as AppKit draws it.
    let rect = CGRect(x: 0, y: 0, width: 18, height: 11)
    #expect(GlintMark(displayScale: 1).optics(in: rect) == .forMark(in: rect, scale: 1))
    #expect(GlintMark(displayScale: 2).optics(in: rect) == .forMark(in: rect, scale: 2))
    #expect(GlintMark(displayScale: 1).optics(in: rect) != GlintMark(displayScale: 2).optics(in: rect))
    #expect(GlintMark(displayScale: 8).optics(in: rect) == .master)
    #expect(GlintMark(optics: .master).optics(in: rect) == .master)
    #expect(GlintMark(displayScale: 1).optics(in: rect) != .master)
    // A rectangle of the mark's own proportions is what `forMark(pixelsWide:)`
    // assumes.
    let proportioned = CGRect(x: 0, y: 0, width: 18, height: 18 * MarkGeometry.inkBox.height / MarkGeometry.inkBox.width)
    #expect(MarkOptics.forMark(in: proportioned, scale: 2) == .forMark(pixelsWide: 36))

    // ImageRenderer passes its scale to the views it renders as their display
    // scale — what every render test of a glyph relies on.
    struct Probe: View {
        @Environment(\.displayScale) var displayScale
        var body: some View { Color(white: displayScale / 10).frame(width: 2, height: 2) }
    }
    for scale in [CGFloat(1), 2, 4] {
        let sheet = try #require(markRaster(view: Probe(), scale: scale))
        let grey = sheet.colours[0].red
        #expect(abs(grey - scale / 10) < 0.02, "ImageRenderer at \(scale)x reports a display scale of \(grey * 10)")
    }

    // The menu bar at 1x inks more of its canvas than at 2x: its stroke is
    // thicker there. Measured: 70.7 pt² against 64.4.
    let image = try #require(MenuBarIcon.image(.normal))
    func coverage(_ scale: Int) throws -> Double {
        let size = image.size
        let rep = try #require(NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ))
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        image.draw(in: CGRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let sheet = try #require(rep.cgImage.flatMap { markRaster($0, scale: CGFloat(scale)) })
        return sheet.alpha.reduce(0, +) / Double(scale * scale)
    }
    let oneX = try coverage(1)
    let twoX = try coverage(2)
    #expect(oneX > twoX * 1.05, "the menu bar inks \(oneX) pt² at 1x and \(twoX) at 2x")
}
