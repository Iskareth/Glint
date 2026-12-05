//  SparkIconTests.swift — the mark on the spark and in the capsule, the
//  plate's outline, and the menu-bar image.
//
//  These tests measure **drawn pixels**, not the numbers the drawing was
//  computed from. That is the point: every defect they were written for passed
//  a green suite. `theMenuBarImageExistsInAllThreeStates…` asserted `width > 0`
//  and would have passed against a blank image; nothing rendered `GlintMark` at
//  all, so a `path(in:)` returning the empty Path would have shipped; and a
//  mark drawn in the same colour as the surface under it is invisible while
//  every token in it is correct.
//
//  `theMarkSheetsCanBeRendered` is the other half of that argument and the
//  only test here that writes anything: with `GLINT_ICON_RENDERS=1` it writes
//  the spark at size, the capsule glyph, the menu bar, the Welcome badge and
//  the gallery, at 1x and 2x, into `Tools/build/icon-renders/` (gitignored), so
//  the owner can look at the thing rather than read about it.
//
//  The mark's own geometry is `MarkGeometryTests`' and its optical sizes
//  `MarkOpticsTests`'; the Welcome badge and the app icon are
//  `HeroBadgeTests`' and `AppIconSpecTests`'. M10a made the spark's mark
//  G3·2b, flat and white, and the Solitaire crystal's tests on chrome — its
//  body, specular core and dispersion — went with it; the spark window draws
//  and hit-tests the plate through `SparkIcon.plateShape`
//  (`theHitShapeIsThePlateShape`, M6b's K2).

import AppKit
import SwiftUI
import Testing
@testable import GlintUI

// MARK: - Reading pixels

/// One rasterised surface, sampled in the same **y-down** coordinates the mark
/// is written in.
private struct Raster {
    let width: Int
    let height: Int
    let scale: CGFloat
    /// Straight (un-premultiplied) RGBA, row 0 at the top.
    let samples: [(alpha: Double, luminance: Double)]
    /// The same pixels' straight sRGB components, for the one thing luminance
    /// cannot answer: whether a pixel carries a hue at all.
    let colours: [(red: Double, green: Double, blue: Double)]

    func at(x: Int, y: Int) -> (alpha: Double, luminance: Double) {
        samples[y * width + x]
    }

    /// How far a pixel is from grey, 0…1.
    func chroma(x: Int, y: Int) -> Double {
        let colour = colours[y * width + x]
        return max(colour.red, colour.green, colour.blue)
            - min(colour.red, colour.green, colour.blue)
    }

    /// The sample at a point in **points**, y-down from the top-left.
    func at(point: CGPoint) -> (alpha: Double, luminance: Double)? {
        let x = Int(point.x * scale)
        let y = Int(point.y * scale)
        guard x >= 0, y >= 0, x < width, y < height else { return nil }
        return at(x: x, y: y)
    }

    /// Every inked pixel's centre, in points, y-down from the top-left.
    func inkPoints(minAlpha: Double = 0.01) -> [CGPoint] {
        var points: [CGPoint] = []
        for y in 0 ..< height {
            for x in 0 ..< width where at(x: x, y: y).alpha > minAlpha {
                points.append(CGPoint(x: (Double(x) + 0.5) / scale,
                                      y: (Double(y) + 0.5) / scale))
            }
        }
        return points
    }

    func inkCount(minAlpha: Double = 0.5) -> Int {
        samples.count { $0.alpha > minAlpha }
    }

    /// The inked area in square points.
    func inkArea(minAlpha: Double = 0.5) -> Double {
        Double(inkCount(minAlpha: minAlpha)) / Double(scale * scale)
    }
}

private func raster(_ cgImage: CGImage, scale: CGFloat) -> Raster? {
    let rep = NSBitmapImageRep(cgImage: cgImage)
    guard let srgb = rep.converting(to: .sRGB, renderingIntent: .default) else { return nil }
    let width = srgb.pixelsWide
    let height = srgb.pixelsHigh
    var samples: [(alpha: Double, luminance: Double)] = []
    var colours: [(red: Double, green: Double, blue: Double)] = []
    samples.reserveCapacity(width * height)
    colours.reserveCapacity(width * height)
    var pixel = [Int](repeating: 0, count: 5)
    // The sample order is not a given: `NSImage(size:flipped:)` rasterises to
    // an **alpha-first** premultiplied bitmap, while a `CGContext` we build
    // ourselves is alpha-last. Reading index 3 as alpha regardless is how this
    // helper first reported that every menu-bar state "drew nothing".
    let alphaFirst = srgb.bitmapFormat.contains(.alphaFirst)
    let premultiplied = !srgb.bitmapFormat.contains(.alphaNonpremultiplied)
    let firstColour = alphaFirst ? 1 : 0
    let alphaIndex = alphaFirst ? 0 : 3
    // `getPixel(_:atX:y:)` is top-left origin, which is the convention the mark
    // and the menu-bar image are both drawn in.
    for y in 0 ..< height {
        for x in 0 ..< width {
            srgb.getPixel(&pixel, atX: x, y: y)
            let alpha = srgb.hasAlpha ? Double(pixel[alphaIndex]) / 255 : 1
            // Undo the premultiplication, so the mark's own colour is what is
            // measured at a partly covered edge pixel.
            let divisor = premultiplied && alpha > 0 ? alpha : 1
            let red = Double(pixel[firstColour]) / 255 / divisor
            let green = Double(pixel[firstColour + 1]) / 255 / divisor
            let blue = Double(pixel[firstColour + 2]) / 255 / divisor
            let clamped = (min(red, 1), min(green, 1), min(blue, 1))
            samples.append((alpha, luminance(red: clamped.0, green: clamped.1, blue: clamped.2)))
            colours.append((clamped.0, clamped.1, clamped.2))
        }
    }
    return Raster(width: width, height: height, scale: scale, samples: samples, colours: colours)
}

/// A `CGPath` written in y-down coordinates, drawn on a transparent canvas.
private func raster(path: CGPath, canvas: CGSize, scale: CGFloat) -> Raster? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(
              data: nil,
              width: Int(canvas.width * scale),
              height: Int(canvas.height * scale),
              bitsPerComponent: 8,
              bytesPerRow: 0,
              space: space,
              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
          )
    else { return nil }
    context.scaleBy(x: scale, y: scale)
    // Flip, so a y-down path lands where it is written.
    context.translateBy(x: 0, y: canvas.height)
    context.scaleBy(x: 1, y: -1)
    context.addPath(path)
    context.setFillColor(gray: 0, alpha: 1)
    context.fillPath()
    guard let image = context.makeImage() else { return nil }
    return raster(image, scale: scale)
}

@MainActor
private func image(_ view: some View, scale: CGFloat = 8) -> CGImage? {
    let renderer = ImageRenderer(content: view)
    renderer.scale = scale
    return renderer.cgImage
}

@MainActor
private func raster(_ view: some View, scale: CGFloat = 8) -> Raster? {
    guard let cgImage = image(view, scale: scale) else { return nil }
    return raster(cgImage, scale: scale)
}

// MARK: - Contrast

private func luminance(red: Double, green: Double, blue: Double) -> Double {
    func linear(_ channel: Double) -> Double {
        channel <= 0.040_45 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
}

@MainActor
private func components(_ color: Color) -> (red: Double, green: Double, blue: Double)? {
    guard let srgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
    return (Double(srgb.redComponent), Double(srgb.greenComponent), Double(srgb.blueComponent))
}

@MainActor
private func luminance(_ color: Color) -> Double {
    guard let parts = components(color) else { return -1 }
    return luminance(red: parts.red, green: parts.green, blue: parts.blue)
}

/// CIE L*, the perceptual lightness of a relative luminance.
///
/// Everything about the mark's gleam and its shimmer is stated in L* rather
/// than in relative luminance, because relative luminance is linear light and
/// collapses at the dark end: the same step that measures 18.5 L* on light
/// chrome and 13.4 L* on dark measures 0.031 and 0.306 in luminance. A
/// threshold stated in luminance therefore means two different things in the
/// two appearances, which is how a test came to measure the light appearance's
/// shimmer and not the dark one's.
private func lstar(_ luminance: Double) -> Double {
    luminance > 216.0 / 24389 ? 116 * pow(luminance, 1.0 / 3) - 16 : luminance * 24389 / 27
}

/// WCAG contrast ratio.
@MainActor
private func contrast(_ one: Color, _ other: Color) -> Double {
    let first = luminance(one)
    let second = luminance(other)
    return (max(first, second) + 0.05) / (min(first, second) + 0.05)
}

private let contexts = [
    DesignContext(reduceMotion: false, opaqueChrome: false, dark: false),
    DesignContext(reduceMotion: false, opaqueChrome: false, dark: true),
    DesignContext(reduceMotion: false, opaqueChrome: true, dark: false),
    DesignContext(reduceMotion: false, opaqueChrome: true, dark: true),
]

/// The 18 pt square the M1 badge was designed and measured at, kept as the
/// stricter size for the mark's weight (`theMarkIsAMinorityOfItsBadgeAtEighteenPoints`):
/// the spark itself is a 24 pt plate (`Tokens.Shape.sparkDiameter`), and the
/// tests of what it draws measure it there.
private let side: CGFloat = 18

/// The furthest inked pixel within a cone around a direction, measured from
/// `centre`. y-down, so `dy < 0` is up.
///
/// Shared, because the mirror made "which diagonal does the mark actually
/// reach furthest along" the question three separate tests ask — the mark's
/// own orientation, where the prism lobes belong, and which corner the
/// attention dot goes in.
private func reach(
    _ ink: [CGPoint],
    from centre: CGPoint,
    dx: Double,
    dy: Double,
    withinCosine cosine: Double = 0.951 // 18°
) -> Double {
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

/// The four diagonals, in the order the mark names its corners.
private let diagonalNames = ["top-leading", "top-trailing", "bottom-trailing", "bottom-leading"]
private let diagonals: [(dx: Double, dy: Double)] = [
    (-1, -1), (1, -1), (1, 1), (-1, 1),
]

/// A unit point's corner, as an index into `diagonals`.
private func corner(of point: UnitPoint) -> Int {
    let right = point.x > 0.5
    let down = point.y > 0.5
    switch (right, down) {
    case (false, false): return 0
    case (true, false): return 1
    case (true, true): return 2
    case (false, true): return 3
    }
}

@MainActor
@Test func theMarkIsAMinorityOfItsBadgeAtEighteenPoints() throws {
    // Weight, measured against the square the mark sits in rather than
    // against the mark's own box: the owner's reference badge is 5.8 % bright
    // ink, the M1 mark at 13.5 % read as a blob in a frame, and below about
    // 7 % an 18 px mark has too few pixels left to be a shape. G3·2b is a
    // stroke round an open ring, so it is light for its size: measured 11.6 %
    // at the master and 17.0 % with the 1x optics it draws at 18 px — the
    // stroke the optics add is the weight a 1x screen needs, and the ceiling
    // is set over it.
    let markSide = side * SparkIcon.markFraction
    let box = CGRect(x: (side - markSide) / 2, y: (side - markSide) / 2,
                     width: markSide, height: markSide)
    for (name, mark) in [("master", GlintMark()), ("1x", GlintMark(displayScale: 1))] {
        let sheet = try #require(raster(path: mark.path(in: box).cgPath,
                                        canvas: CGSize(width: side, height: side), scale: 16))
        let fraction = sheet.inkArea(minAlpha: 0.5) / Double(side * side)
        #expect(fraction > 0.07, "\(name): the mark inks \(fraction) of the square — too little to read")
        #expect(fraction < 0.18, "\(name): the mark inks \(fraction) of the square — a blob in a frame")
    }
}

@MainActor
@Test func theMarksInkStaysInsideThePlate() throws {
    // The invariant: the mark keeps `minRingClearance` of clear field between
    // its ink and the inner edge of a `ringWidthOpaqueChrome` ring around the
    // plate. Measured on the **24 pt plate the spark draws**, inside the
    // plate's own shape (`SparkIcon.plateShape`) rather than a circle — the
    // plate is a squircle, so the room a tip has depends on the direction it
    // points in, and the long tips point at the corners. Re-pointed in M6a from
    // the M1 badge's 18 pt ring, with the same floor and the same ceiling.
    //
    // **Binary-searched, not merely checked.** This used to assert only that no
    // inked pixel sat inside the band, which passes identically at 0.38 pt of
    // clearance and at 0.01 — and 0.38 pt is what it was, under half a device
    // pixel at 1x. Measuring the largest inset that still contains the ink
    // pins the number, so a later tweak that eats it fails here instead of
    // shipping.
    let plate = Tokens.Shape.sparkDiameter
    let markSide = plate * SparkIcon.markFraction
    let markRect = CGRect(x: (plate - markSide) / 2, y: (plate - markSide) / 2,
                          width: markSide, height: markSide)
    // At the 1x optics, whose growth reaches furthest.
    let ink = try #require(raster(path: GlintMark(displayScale: 1).path(in: markRect).cgPath,
                                  canvas: CGSize(width: plate, height: plate), scale: 16))
    let points = ink.inkPoints(minAlpha: 0.5)
    #expect(!points.isEmpty, "the mark drew nothing")

    /// Does the plate's real shape, inset by `inset`, contain every inked pixel?
    func contains(inset: CGFloat) throws -> Bool {
        let safe = try #require(raster(
            SparkIcon.plateShape(side: plate)
                .inset(by: inset)
                .fill(Color.black)
                .frame(width: plate, height: plate),
            scale: 16
        ))
        for point in points where (safe.at(point: point)?.alpha ?? 0) <= 0.5 { return false }
        return true
    }
    var low: CGFloat = 0
    var high = plate / 2
    for _ in 0 ..< 12 {
        let mid = (low + high) / 2
        if try contains(inset: mid) { low = mid } else { high = mid }
    }
    let clearance = low - SparkIcon.ringWidthOpaqueChrome
    #expect(clearance >= SparkIcon.minRingClearance,
            """
            the mark's ink comes within \(clearance) pt of the Increase Contrast ring, \
            against a floor of \(SparkIcon.minRingClearance) pt (largest containing inset \(low) pt)
            """)
    // Not clearance for its own sake: the plate must not become an empty tile
    // either, so the derived `markFraction` is not free to keep shrinking.
    #expect(clearance < SparkIcon.minRingClearance + 1.5,
            "the mark clears the ring by \(clearance) pt — the plate is emptying out")

    // And the mark still runs out past a quarter of the plate.
    let centre = CGPoint(x: plate / 2, y: plate / 2)
    let maxRadius = points.map { hypot($0.x - centre.x, $0.y - centre.y) }.max() ?? 0
    #expect(maxRadius > plate / 4)
}

// MARK: - The plate's outline

@MainActor
@Test func theHitShapeIsThePlateShape() throws {
    // The spark window draws the plate and hit-tests it through
    // `SparkIcon.plateShape(side:)` itself since M6b (K2), where M6a left a
    // `SparkBadge.shape(side:)` shim between them. Both shapes it uses must be
    // the plate's own outline at the size each is asked for — the 24 pt plate
    // `SparkGlassPlate` draws, with the material's mask at the same corner,
    // and the 30 pt hit area SwiftUI tests — or the clickable area and the
    // drawn one disagree. `SparkWindowGrepTests` holds the window to stating
    // no outline of its own beside these.
    let drawnSide = Tokens.Shape.sparkDiameter
    let drawn = SparkGlassPlate(side: drawnSide)
    let uses: [(name: String, shape: RoundedRectangle, side: CGFloat)] = [
        ("the drawn plate", drawn.shape, drawnSide),
        ("SwiftUI's hit shape", SparkView.hitShape, SparkHit.side),
    ]
    for use in uses {
        let plate = SparkIcon.plateShape(side: use.side)
        #expect(use.shape.cornerSize == plate.cornerSize,
                "\(use.name)'s corner is \(use.shape.cornerSize) at \(use.side) pt, the plate's \(plate.cornerSize)")
        #expect(use.shape.style == plate.style, "\(use.name) is not continuous")
        let rect = CGRect(x: 0, y: 0, width: use.side, height: use.side)
        #expect(use.shape.path(in: rect) == plate.path(in: rect), "\(use.name) draws another shape")
    }
    #expect(drawn.materialCornerRadius == SparkIcon.plateShape(side: drawnSide).cornerSize.width,
            "the glass's mask is cut at \(drawn.materialCornerRadius) pt, not the plate's corner")
    #expect(SparkHit.side == drawnSide + 2 * Tokens.Metric.sparkHitTolerance)

    // And the plate is a squircle, not a disc — the owner's M1 change, measured
    // as area, which no near-miss can pass: a circle inscribed in the same box
    // covers π/4 = 78.5 % of it, the squircle roughly 96 %.
    let plate = Tokens.Shape.sparkDiameter
    let sheet = try #require(raster(
        SparkIcon.plateShape(side: plate).fill(Color.black).frame(width: plate, height: plate),
        scale: 16
    ))
    let coverage = sheet.inkArea(minAlpha: 0.5) / Double(plate * plate)
    #expect(coverage > 0.90, "the plate covers \(coverage) of its box — a disc covers 0.785")
    #expect(coverage < 0.995, "the plate covers \(coverage) — the corners are not rounded at all")
    // Continuous curvature, so the corner is a squircle rather than an arc.
    #expect(SparkIcon.plateShape(side: plate).style == .continuous)
}

// MARK: - The capsule's trailing glyph (the owner's item 2)

@MainActor
@Test func theCapsuleGlyphIsTheSameMarkAsTheBadge() throws {
    // **The owner's item 2, stated as the thing that must not regress into two
    // logos.** The capsule used to draw the SF Symbol `sparkle`; it now draws
    // `GlintMark`. Filling it differently is allowed — it has no dark field to
    // be white against — but the *silhouette* has to be the badge's, or the
    // spark → popover morph turns one mark into another a second later, which
    // is the defect this replaces.
    //
    // Measured as the two alpha masks at the capsule's own 16 pt: every pixel
    // the glyph inks, the bare mark inks, and vice versa.
    let glyphSide = Tokens.Metric.capsuleSparkGlyphSize
    let design = contexts[0]
    let scale: CGFloat = 8
    let glyph = try #require(raster(
        SparkGlyph(size: glyphSide, design: design).frame(width: glyphSide, height: glyphSide),
        scale: scale
    ))
    let bare = try #require(raster(
        GlintMark().fill(Color.black).frame(width: glyphSide, height: glyphSide),
        scale: scale
    ))
    #expect(glyph.width == bare.width && glyph.height == bare.height)
    var inked = 0
    var differing = 0
    for index in 0 ..< min(glyph.samples.count, bare.samples.count) {
        let one = glyph.samples[index].alpha
        let other = bare.samples[index].alpha
        if one > 0.5 || other > 0.5 { inked += 1 }
        if abs(one - other) > 0.15 { differing += 1 }
    }
    #expect(inked > 0, "the capsule glyph drew nothing")
    #expect(Double(differing) / Double(inked) < 0.05,
            """
            \(differing) of \(inked) inked pixels differ between the capsule glyph and \
            GlintMark — the capsule is drawing a different shape
            """)
}

// Two tests held the violet → sky dispersion's derivations — the light
// stops equalised to one luminance, and the pair tinted toward the body —
// and retired with the signature in the M10a seam (strictly monochrome;
// `SignatureBudgetGrepTests.theSignatureIsRetired`): there is no gradient
// token left to derive.

/// The popover's surfaces in a context — what the capsule's glyph sits on:
/// the material's recorded surfaces, or under Increase Contrast and Reduce
/// Transparency the opaque window background, in the plain and the
/// high-contrast appearance (Reduce Transparency alone keeps the plain one).
@MainActor
private func popoverSurfaces(_ design: DesignContext) -> [(name: String, colour: Color)] {
    if design.opaqueChrome {
        let names: [NSAppearance.Name] = design.dark
            ? [.darkAqua, .accessibilityHighContrastDarkAqua]
            : [.aqua, .accessibilityHighContrastAqua]
        return names.compactMap { name in
            guard let appearance = NSAppearance(named: name) else { return nil }
            var resolved: NSColor?
            appearance.performAsCurrentDrawingAppearance {
                resolved = NSColor.windowBackgroundColor.usingColorSpace(.sRGB)
            }
            return resolved.map { ("the window background in \(name.rawValue)", Color(nsColor: $0)) }
        }
    }
    let light = Tokens.Palette.MaterialSurface.light
    let dark = Tokens.Palette.MaterialSurface.dark
    return design.dark
        ? [("dark over dark content", dark.overDarkContent), ("dark over dim content", dark.overDimContent),
           ("dark over mid content", dark.overMidContent), ("dark over light content", dark.overLightContent)]
        : [("light over dark content", light.overDarkContent), ("light over mid content", light.overMidContent),
           ("light over light content", light.overLightContent)]
}

/// A raster pixel's colour as a SwiftUI colour.
private func colour(_ parts: (red: Double, green: Double, blue: Double)) -> Color {
    Color(red: parts.red, green: parts.green, blue: parts.blue)
}

@MainActor
@Test func theSparksGlyphIsWhite() throws {
    // **M10a: the mark is white** (PLAN §4.9) on the spark's plate, flat, in
    // every appearance and under Increase Contrast — whatever
    // `DesignContext.signature` holds. On the drawn glyph at the spark's
    // 18 pt: every inked pixel is white, and nothing carries a hue.
    let glyphSide = Tokens.Shape.sparkDiameter * SparkIcon.markFraction
    for design in contexts {
        let glyph = try #require(raster(
            SparkGlyph(size: glyphSide, design: design).frame(width: glyphSide, height: glyphSide)
        ))
        var inked = 0
        var offWhite = 0
        for y in 0 ..< glyph.height {
            for x in 0 ..< glyph.width where glyph.at(x: x, y: y).alpha > 0.5 {
                inked += 1
                if glyph.at(x: x, y: y).luminance <= 0.98 || glyph.chroma(x: x, y: y) >= 0.01 { offWhite += 1 }
            }
        }
        #expect(inked > 200, "\(design): the glyph inks \(inked) pixels")
        #expect(offWhite == 0, "\(design): \(offWhite) of the spark glyph's inked pixels are not white")
    }
}

@MainActor
@Test func theWhiteMarkClearsTheFloorOnThePlateAsDrawn() throws {
    // **The plate under the white mark is dark in every appearance** (DESIGN
    // decision 344): `SparkPlateTint` — the layer `SparkGlassPlate` lays over
    // its material, or the opaque plate in its place — drawn over every
    // surface the material was recorded at, and over a bare white and black
    // page besides, in all four appearances; white clears DESIGN §10's 3:1
    // non-text floor against every result. The `NSVisualEffectView` itself
    // cannot be rasterised, so the material is its recorded surfaces
    // (`MaterialSurface`), and `SparkWindowGrepTests` holds the window to
    // drawing this tint over it.
    //
    // This replaces M6b's `theCapsuleGlyphsFillIsLegibleOnBothMaterials`,
    // which held the glyph to 3:1 on both materials and went when the mark
    // turned white over an undarkened plate (the review's blocking finding:
    // 1.12–2.49:1 on the light material, 1.18:1 on the light window
    // background under Increase Contrast).
    let white = Color(white: 1)
    let plate = Tokens.Shape.sparkDiameter
    var worst: [String: Double] = [:]
    for design in contexts {
        let light = Tokens.Palette.MaterialSurface.light
        let dark = Tokens.Palette.MaterialSurface.dark
        var surfaces: [Color] = design.dark
            ? [dark.overDarkContent, dark.overDimContent, dark.overMidContent, dark.overLightContent]
            : [light.overDarkContent, light.overMidContent, light.overLightContent]
        surfaces += [Color.white, Color.black]
        for surface in surfaces {
            let sheet = try #require(raster(
                ZStack { surface; SparkPlateTint(side: plate, design: design) }.frame(width: plate, height: plate),
                scale: 1
            ))
            let centre = sheet.colours[sheet.width * (sheet.height / 2) + sheet.width / 2]
            let ratio = contrast(white, colour(centre))
            #expect(ratio >= 3, "\(design): white on the plate over \(surface) is \(ratio):1")
            let key = "\(design.dark ? "dark" : "light")\(design.opaqueChrome ? " opaque" : "")"
            worst[key] = min(worst[key] ?? 21, ratio)
        }
    }
    // The published figures (DESIGN 344, `SparkIcon.plateDarkening`), to the
    // tenth: the light material's lightest surface, the dark material's, a
    // bare white page under either, and the opaque plate.
    func tenth(_ value: Double?) -> Double { ((value ?? 0) * 10).rounded() / 10 }
    #expect(tenth(worst["light"]) == 4.6, "light: \(worst["light"] ?? 0)")
    #expect(tenth(worst["dark"]) == 4.6, "dark: \(worst["dark"] ?? 0)")
    #expect(tenth(worst["light opaque"]) == 17.0, "light opaque: \(worst["light opaque"] ?? 0)")
    #expect(worst["dark opaque"] == worst["light opaque"], "the opaque plate differs by appearance")

    // The darkening is a value above the floor the white mark needs over a
    // white page — 0.42, and 0.41 is not enough.
    func page(darkening alpha: CGFloat) -> Color { Color(white: 1 - alpha) }
    #expect(SparkIcon.plateDarkening >= SparkIcon.minimumPlateDarkening)
    #expect(contrast(white, page(darkening: SparkIcon.minimumPlateDarkening)) >= 3)
    #expect(contrast(white, page(darkening: SparkIcon.minimumPlateDarkening - 0.01)) < 3)
}

@MainActor
@Test func theCapsuleGlyphClearsTheFloorOnThePopover() throws {
    // **The capsule's glyph sits on the popover's own surface**, which in the
    // light appearance is light, so its ink follows the popover's appearance
    // (`SparkIcon.markOnChrome(_:on: .popover)`): graphite on light chrome,
    // white on dark. Measured against every surface the popover's material
    // was recorded at and the opaque background Increase Contrast and Reduce
    // Transparency put in its place.
    for design in contexts {
        let ink = SparkIcon.ink(design, on: .popover)
        for surface in popoverSurfaces(design) {
            let ratio = contrast(ink, surface.colour)
            if surface.name == "dark over light content" {
                // The dark material at the end of its range: nothing drawn on
                // it clears 3:1 — white measures 2.03:1, the popover's own
                // `labelColor` text 1.84:1 — which is §6.3's material, not
                // this mark; M10a's darkened glass is the fix.
                #expect(ratio < 3 && ratio > 2, "\(design): \(surface.name) is \(ratio):1")
            } else {
                #expect(ratio >= 3, "\(design): the capsule's glyph is \(ratio):1 on \(surface.name)")
            }
        }
    }
    // White in the capsule would vanish on the light popover — what the
    // review found the white-everywhere glyph doing — so the light ink is not
    // white …
    let light = Tokens.Palette.MaterialSurface.light
    #expect(contrast(Color(white: 1), light.overDarkContent) < 3)
    #expect(contrast(Color(white: 1), light.overLightContent) < 1.5)
    // … and the published figures: 5.07:1 at the light material's darkest,
    // 11.29:1 at its lightest.
    func hundredth(_ value: Double) -> Double { (value * 100).rounded() / 100 }
    #expect(hundredth(contrast(SparkIcon.graphiteOnLightChrome, light.overDarkContent)) == 5.07)
    #expect(hundredth(contrast(SparkIcon.graphiteOnLightChrome, light.overLightContent)) == 11.29)

    // And the drawn glyph is that ink, flat and monochrome: every interior
    // pixel of the capsule's 16 pt glyph is the token.
    let glyphSide = Tokens.Metric.capsuleSparkGlyphSize
    for design in contexts {
        let wanted = try #require(components(SparkIcon.ink(design, on: .popover)))
        let glyph = try #require(raster(
            SparkGlyph(size: glyphSide, design: design, on: .popover).frame(width: glyphSide, height: glyphSide)
        ))
        var interior = 0
        var off = 0
        for index in 0 ..< glyph.samples.count where glyph.samples[index].alpha > 0.99 {
            interior += 1
            let drawn = glyph.colours[index]
            if abs(drawn.red - wanted.red) > 0.01 || abs(drawn.green - wanted.green) > 0.01
                || abs(drawn.blue - wanted.blue) > 0.01 { off += 1 }
        }
        #expect(interior > 200, "\(design): the capsule's glyph has \(interior) interior pixels")
        #expect(off == 0, "\(design): \(off) interior pixels of the capsule's glyph are not its ink")
    }
}

@MainActor
@Test func theCapsuleGlyphShimmersAlongTheMarkAndNotUnderReduceMotion() async throws {
    // The shimmer is DESIGN §7.1's one continuous indicator and it had to
    // survive the swap, including its Reduce Motion substitute — which is not a
    // slower shimmer but no shimmer at all.
    let glyphSide = Tokens.Metric.capsuleSparkGlyphSize
    let still = DesignContext(reduceMotion: true, opaqueChrome: false, dark: false)

    // It renders, with and without, in both appearances.
    for context in contexts {
        #expect(raster(SparkGlyph(size: glyphSide, shimmering: true, design: context, on: .popover),
                       scale: 4) != nil)
    }

    // Reduce Motion: the shimmering glyph is pixel-identical to the still one.
    // Sampled repeatedly, because the sweep's phase comes from the wall clock —
    // a single frame could coincide with the band being off the mark.
    for _ in 0 ..< 4 {
        let shimmering = try #require(raster(
            SparkGlyph(size: glyphSide, shimmering: true, design: still, on: .popover), scale: 4
        ))
        let motionless = try #require(raster(
            SparkGlyph(size: glyphSide, shimmering: false, design: still, on: .popover), scale: 4
        ))
        let differing = zip(shimmering.samples, motionless.samples).count {
            abs($0.luminance - $1.luminance) > 0.02 || abs($0.alpha - $1.alpha) > 0.02
        }
        #expect(differing == 0, "Reduce Motion still shimmers (\(differing) pixels)")
    }

    // **And it moves when it is allowed to — in both appearances, by the same
    // amount.** Everything above this line passes against a shimmer that draws
    // nothing at all: a mask whose stops all collapse, a zero-opacity fill, a
    // `TimelineView` that never ticks. "Renders non-nil" plus "is identical
    // under Reduce Motion" is exactly what a dead sweep looks like.
    //
    // **Both appearances, and in L\*.** This half used to run only in
    // `contexts[0]` and threshold on relative luminance at 0.01 — which is the
    // light appearance, the one where a white sweep on a graphite crystal was
    // making its *biggest* step, and a threshold in linear light that means
    // something entirely different at the two ends of the range. The dark
    // appearance's sweep could have stopped moving and nothing here would have
    // said so, and the 2.7× asymmetry the polarity flip fixed went unreported.
    //
    // Sampled in **real time**, because the phase comes from the wall clock
    // (`SparkGlyph.phase(at:)`) rather than from view state: the samples have
    // to span a `motion.shimmerPeriod` for the band to cross the mark.
    // Composited over the material surface for that appearance, so what is
    // measured is the step the eye gets rather than an alpha the compositor
    // will resolve later.
    // Since M10a the capsule's glyph is graphite on the light material and
    // white on the dark one (`SparkIcon.markOnChrome(_:on: .popover)`), each
    // composited over the middle of its own material's range.
    var peaks: [Double] = []
    for design in [contexts[0], contexts[1]] {
        let surface = design.dark
            ? Tokens.Palette.MaterialSurface.dark.overDimContent
            : Tokens.Palette.MaterialSurface.light.overMidContent
        func composed(_ shimmering: Bool) -> some View {
            ZStack {
                surface
                SparkGlyph(size: glyphSide, shimmering: shimmering, design: design, on: .popover)
            }
            .frame(width: glyphSide, height: glyphSide)
        }
        let baseline = try #require(raster(composed(false), scale: 4))
        let mask = try #require(raster(
            SparkGlyph(size: glyphSide, design: design, on: .popover)
                .frame(width: glyphSide, height: glyphSide),
            scale: 4
        ))
        var peak = 0.0
        let samples = 16
        for _ in 0 ..< samples {
            let frame = try #require(raster(composed(true), scale: 4))
            guard frame.samples.count == baseline.samples.count,
                  mask.samples.count == baseline.samples.count else { break }
            for index in 0 ..< frame.samples.count where mask.samples[index].alpha > 0.99 {
                peak = max(peak, abs(lstar(frame.samples[index].luminance)
                        - lstar(baseline.samples[index].luminance)))
            }
            try await Task.sleep(
                nanoseconds: UInt64(Tokens.Motion.shimmerPeriod / Double(samples) * 1e9)
            )
        }
        // Measured on the drawn G3·2b glyph over a full period: 3.7 L* in
        // both appearances, the far grey's band at 8 % over white. The floor
        // is one number for both appearances — that
        // is the whole point of stating it in L* — and it sits under the
        // measured peak rather than at it, because the samples are taken on the
        // wall clock and sixteen of them can land either side of the band's
        // centre. It is still far above the zero two identical `ImageRenderer`
        // passes produce, which the Reduce Motion half above has just
        // demonstrated at a tighter threshold.
        #expect(peak > 1.2, """
        \(design): the shimmering glyph peaked at \(peak) L* over \
        \(Tokens.Motion.shimmerPeriod) s — the sweep draws nothing
        """)
        peaks.append(peak)
    }
    // **And the two are the same sweep.** Round four's white-in-both-appearances
    // sweep measured +9.30 L* in light against +3.43 L* in dark — a 2.7×
    // asymmetry in the one layer of the mark that had not taken the polarity
    // flip, and the reason the light glyph fell to 2.71:1 while it shimmered.
    #expect(peaks.count == 2)
    #expect(abs(peaks[0] - peaks[1]) < 1, """
    the sweep steps \(peaks[0]) L* in light and \(peaks[1]) L* in dark — \
    one of the two appearances is getting a different shimmer
    """)

    // The sweep travels leading to trailing across the G (`MarkGeometry.sweep`).
    #expect(MarkGeometry.sweep.start == .leading)
    #expect(MarkGeometry.sweep.end == .trailing)
}

@MainActor
@Test func theShimmerNeverSpendsTheMarksFloor() async throws {
    // **The shimmer may move the capsule's glyph toward its surface, never
    // below DESIGN §10's 3:1.** The sweep is the light's far grey at 8 %
    // (`SparkIcon.shimmerSweep`): it dims the white glyph on dark chrome and
    // lifts the graphite one on light chrome, toward the surface either way.
    // Measured on the drawn glyph, still and shimmering, over every surface
    // of each material the still glyph clears the floor on
    // (`theCapsuleGlyphClearsTheFloorOnThePopover`): the light material's
    // darkest (`#A4A4A4`) is the worst, 5.07:1 still.
    let glyphSide = Tokens.Metric.capsuleSparkGlyphSize
    let light = Tokens.Palette.MaterialSurface.light
    let dark = Tokens.Palette.MaterialSurface.dark
    let cases: [(DesignContext, [Color])] = [
        (contexts[0], [light.overDarkContent, light.overMidContent, light.overLightContent]),
        (contexts[1], [dark.overDarkContent, dark.overDimContent, dark.overMidContent]),
    ]
    for (design, surfaces) in cases {
        let mask = try #require(raster(
            SparkGlyph(size: glyphSide, design: design, on: .popover).frame(width: glyphSide, height: glyphSide),
            scale: 4
        ))
        for surface in surfaces {
            let surfaceLuminance = luminance(surface)
            /// The worst contrast any **interior** pixel of the drawn mark has
            /// against the surface — edges are antialiased into it and are
            /// nobody's legibility.
            func worst(_ shimmering: Bool) throws -> Double {
                let drawn = try #require(raster(
                    ZStack {
                        surface
                        SparkGlyph(size: glyphSide, shimmering: shimmering, design: design, on: .popover)
                    }
                    .frame(width: glyphSide, height: glyphSide),
                    scale: 4
                ))
                guard drawn.samples.count == mask.samples.count else { return 0 }
                var ratio = 21.0
                for index in 0 ..< drawn.samples.count where mask.samples[index].alpha > 0.99 {
                    let ink = drawn.samples[index].luminance
                    ratio = min(ratio, (max(ink, surfaceLuminance) + 0.05) / (min(ink, surfaceLuminance) + 0.05))
                }
                return ratio
            }
            let still = try worst(false)
            var shimmering = 21.0
            let samples = 8
            for _ in 0 ..< samples {
                shimmering = min(shimmering, try worst(true))
                try await Task.sleep(nanoseconds: UInt64(Tokens.Motion.shimmerPeriod / Double(samples) * 1e9))
            }
            #expect(still >= 4.5, "\(design): the still mark is \(still):1 on \(surface)")
            #expect(shimmering >= 3, "\(design): the shimmering mark falls to \(shimmering):1 on \(surface)")
            #expect(shimmering <= still + 0.01, "\(design): the sweep takes the mark away from \(surface)")
        }
    }
}

// MARK: - The material every one of those numbers is quoted against

@MainActor
@Test func theRecordedMaterialSurfacesAreOrderedNeutralsInsideTheMaterialsRange() throws {
    // `Tokens.Palette.MaterialSurface` is the surface every contrast figure in
    // `SparkIcon` is measured against, and until round five it was the one
    // measurement with nothing pinning it at all. The cheap half runs always:
    // the rows are **neutral** (a hue here would silently bias every ratio),
    // **ordered** darkest to lightest, and inside the range this material can
    // physically produce — nothing behind the window is darker than black or
    // lighter than white, so a row outside these bounds is a typo rather than a
    // measurement.
    let light = Tokens.Palette.MaterialSurface.light
    let dark = Tokens.Palette.MaterialSurface.dark
    for colour in [light.overDarkContent, light.overMidContent, light.overLightContent,
                   dark.overDarkContent, dark.overDimContent, dark.overMidContent,
                   dark.overLightContent] {
        let rgb = try #require(components(colour))
        #expect(abs(rgb.red - rgb.green) < 0.004 && abs(rgb.green - rgb.blue) < 0.004,
                "\(colour) is not neutral")
    }
    let lightRow = [light.overDarkContent, light.overMidContent, light.overLightContent]
    let darkRow = [dark.overDarkContent, dark.overDimContent, dark.overMidContent,
                   dark.overLightContent]
    for row in [lightRow, darkRow] {
        let values = row.map { luminance($0) }
        #expect(zip(values, values.dropFirst()).allSatisfy { $0 < $1 }, "\(row) is not ordered")
    }
    // And the four endpoints are the recorded ones, to the byte — so a row
    // edited without re-measuring fails here rather than quietly restating
    // every contrast figure in the file.
    for (colour, recorded) in [(light.overDarkContent, 0xA4), (light.overLightContent, 0xF2),
                               (dark.overDarkContent, 0x1B), (dark.overLightContent, 0xB6)] {
        let rgb = try #require(components(colour))
        #expect(abs(rgb.red - Double(recorded) / 255) < 0.5 / 255,
                "the recorded extreme moved: \(colour) is not #\(String(recorded, radix: 16))")
    }
}

/// The expensive half of the same check: **re-measure the material**.
///
/// Opt-in, in the way `GLINT_ICON_RENDERS` is and for the same kind of reason:
/// it drives `NSVisualEffectView`, whose resolved output depends on the
/// machine, the display profile and the OS build, and CI is a headless runner
/// that is none of those (see `.github/workflows/ci.yml`).
///
///     GLINT_MATERIAL_TESTS=1 swift test --filter theMaterialStillResolves
///
/// It checks the four **extremes** only — `.popover` over black and over white,
/// `.hudWindow` over black and over white — because those are the two ends of
/// the material's own response and the only points two harnesses agreed on.
/// Measured here: `#A3A3A3` / `#F1F1F1` and `#141414` / `#B4B4B4`, against the
/// recorded `#A4A4A4` / `#F2F2F2` and `#1B1B1B` / `#B6B6B6`. The tolerance is
/// the difference between harnesses, not a design tolerance: 0.03 of relative
/// luminance is under 2 % of the range and far tighter than any drift that
/// would matter to a contrast figure.
@MainActor
@Test(.enabled(if: ProcessInfo.processInfo.environment["GLINT_MATERIAL_TESTS"] != nil,
               "opt-in: set GLINT_MATERIAL_TESTS=1 to re-measure the material"))
func theMaterialStillResolvesToTheRecordedSurfaces() throws {
    let cases: [(material: NSVisualEffectView.Material, appearance: NSAppearance.Name,
                 backdrop: CGFloat, recorded: Color)] = [
        (.popover, .aqua, 0, Tokens.Palette.MaterialSurface.light.overDarkContent),
        (.popover, .aqua, 1, Tokens.Palette.MaterialSurface.light.overLightContent),
        (.hudWindow, .darkAqua, 0, Tokens.Palette.MaterialSurface.dark.overDarkContent),
        (.hudWindow, .darkAqua, 1, Tokens.Palette.MaterialSurface.dark.overLightContent),
    ]
    for item in cases {
        let measured = try #require(resolvedMaterial(
            item.material, appearance: item.appearance, backdrop: item.backdrop
        ))
        let difference = abs(luminance(measured) - luminance(item.recorded))
        #expect(difference < 0.03, """
        \(item.material.rawValue) over \(item.backdrop) resolves to \(measured), \
        recorded as \(item.recorded)
        """)
    }
}

/// `NSVisualEffectView` composited over a known backdrop and sampled.
///
/// `.withinWindow` blending, so no window-server backdrop is needed; it is the
/// same material recipe `.behindWindow` resolves, and it is what
/// `Tokens.Palette.MaterialSurface`'s own measurement used.
@MainActor
private func resolvedMaterial(
    _ material: NSVisualEffectView.Material,
    appearance: NSAppearance.Name,
    backdrop: CGFloat
) -> Color? {
    let side = 60
    let bounds = NSRect(x: 0, y: 0, width: side, height: side)
    let root = NSView(frame: bounds)
    root.wantsLayer = true
    root.layer?.backgroundColor = NSColor(srgbRed: backdrop, green: backdrop,
                                          blue: backdrop, alpha: 1).cgColor
    root.appearance = NSAppearance(named: appearance)
    let effect = NSVisualEffectView(frame: bounds)
    effect.material = material
    effect.blendingMode = .withinWindow
    effect.state = .active
    effect.isEmphasized = false
    effect.appearance = NSAppearance(named: appearance)
    root.addSubview(effect)
    guard let rep = root.bitmapImageRepForCachingDisplay(in: bounds) else { return nil }
    root.cacheDisplay(in: bounds, to: rep)
    guard let srgb = rep.converting(to: .sRGB, renderingIntent: .default),
          let sampled = srgb.colorAt(x: side / 2, y: side / 2) else { return nil }
    return Color(red: Double(sampled.redComponent), green: Double(sampled.greenComponent),
                 blue: Double(sampled.blueComponent))
}

// MARK: - The hit area

@Test func theHitAreaFollowsTheBadgeAndIsNeverSmallerThanIt() {
    // DESIGN §6.5 states the hit area as "the 18 pt circle plus
    // `metric.sparkHitTolerance`". The badge is no longer a circle, so the hit
    // shape follows the badge instead — and the thing that must hold either way
    // is that it **contains every drawn pixel** with the tolerance to spare, so
    // no click that lands on the spark is refused and handed to the app
    // underneath.
    // The live spark's plate — 24 pt since 2026-10-04 — whose outline is
    // `SparkIcon.plateShape` (`theHitShapeIsThePlateShape`).
    let plate = Tokens.Shape.sparkDiameter
    let tolerance = Tokens.Metric.sparkHitTolerance
    #expect(SparkHit.side == plate + 2 * tolerance)

    // Every corner of the drawn plate, and every edge midpoint, is inside.
    let half = plate / 2
    let radius = plate * SparkIcon.cornerFraction
    let straight = half - radius
    for x in [-half, -straight, 0, straight, half] as [CGFloat] {
        for y in [-half, -straight, 0, straight, half] as [CGFloat] {
            // The badge's own boundary points: on a straight run, or on a
            // corner arc.
            let onBadge = abs(x) <= straight || abs(y) <= straight
                ? CGPoint(x: x, y: y)
                : CGPoint(x: (straight + radius * 0.7071) * (x < 0 ? -1 : 1),
                          y: (straight + radius * 0.7071) * (y < 0 ? -1 : 1))
            #expect(SparkHit.contains(onBadge), "the badge point \(onBadge) is not clickable")
        }
    }
    // Just outside the hit rectangle: not ours, so the click reaches the app
    // underneath. The window is 36 pt and the hit area 30 pt, so there is a
    // 3 pt band on each side that must stay click-through (DESIGN §3).
    let outside = SparkHit.side / 2 + 0.1
    #expect(!SparkHit.contains(CGPoint(x: outside, y: 0)))
    #expect(!SparkHit.contains(CGPoint(x: 0, y: -outside)))
    // And the hit shape's own corners are cut, not square.
    let corner = SparkHit.side / 2
    #expect(!SparkHit.contains(CGPoint(x: corner, y: corner)))
}

// MARK: - The menu-bar image

@MainActor
@Test func theMenuBarImageIsOneSizeInEveryState() throws {
    let states: [MenuBarIcon.State] = [.normal, .paused, .needsAttention]
    var sizes: [CGSize] = []
    for state in states {
        let image = try #require(MenuBarIcon.image(state), "\(state) produced no image")
        #expect(image.isTemplate)
        sizes.append(image.size)
    }
    // The defect: needs-attention was drawn on a 20.5 pt canvas and the other
    // two on 18 pt, so the status item grew 2.5 pt and the mark slid about
    // 1.25 pt whenever attention appeared — every neighbouring menu-bar item
    // shuffled for a state change that is meant to be "a dot appears".
    #expect(sizes[0] == sizes[1])
    #expect(sizes[1] == sizes[2])
    #expect(sizes[0] == CGSize(width: MenuBarIcon.glyphSize, height: MenuBarIcon.glyphSize))
}

@MainActor
@Test func everyMenuBarStateActuallyHasInk() throws {
    // `width > 0` and `isTemplate` would both pass against a blank image.
    var counts: [MenuBarIcon.State: Int] = [:]
    for state in [MenuBarIcon.State.normal, .paused, .needsAttention] {
        let image = try #require(MenuBarIcon.image(state))
        var rect = CGRect(origin: .zero, size: image.size)
        let cgImage = try #require(image.cgImage(forProposedRect: &rect, context: nil, hints: nil))
        let sheet = try #require(raster(cgImage, scale: CGFloat(cgImage.width) / image.size.width))
        counts[state] = sheet.inkCount(minAlpha: 0.2)
        #expect(counts[state, default: 0] > 0, "\(state) drew nothing")
    }
    // The dot is ink the normal state does not have.
    #expect(counts[.needsAttention, default: 0] > counts[.normal, default: 0])
    // Paused is the same silhouette at 40 % alpha (`MenuBarIcon.pausedOpacity`),
    // as AppKit draws it at 1x and 2x: none of it is more than 0.4 opaque —
    // drawn at full alpha it would look like the normal state — and at a 0.2
    // threshold it inks the normal silhouette's pixels at 0.5 (0.4 of 0.5),
    // give or take a pixel the 8-bit rounding puts either side.
    #expect(MenuBarIcon.pausedOpacity == 0.4)
    for scale in [1, 2] {
        let normalImage = try #require(MenuBarIcon.image(.normal))
        let pausedImage = try #require(MenuBarIcon.image(.paused))
        let normal = try #require(drawn(normalImage, scale: scale))
        let paused = try #require(drawn(pausedImage, scale: scale))
        let peak = paused.samples.map(\.alpha).max() ?? 0
        #expect(peak > 0.38 && peak <= 0.41, "at \(scale)x the paused image's ink peaks at \(peak) alpha, not 0.4")
        #expect((normal.samples.map(\.alpha).max() ?? 0) > 0.99, "at \(scale)x the normal image is not opaque")
        let silhouette = Set(normal.samples.indices.filter { normal.samples[$0].alpha > 0.5 })
        let pausedInk = Set(paused.samples.indices.filter { paused.samples[$0].alpha > 0.2 })
        let differing = silhouette.symmetricDifference(pausedInk).count
        #expect(silhouette.count > 50 && Double(differing) <= Double(silhouette.count) * 0.03,
                "at \(scale)x the paused state differs from the normal silhouette in \(differing) of \(silhouette.count) pixels")
    }
}

/// `image` as the menu bar draws it: `NSImage.draw(in:)` into a bitmap of
/// its own size at `scale`, read top row first. Not the image's own
/// `cgImage(forProposedRect:…)`, whose answer depends on the screen.
@MainActor
private func drawn(_ image: NSImage, scale: Int) -> Raster? {
    let size = image.size
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: Int(size.width) * scale, pixelsHigh: Int(size.height) * scale,
        bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
        colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
    ) else { return nil }
    // The rep's size in points before its context is made, so a point is
    // `scale` pixels there.
    rep.size = size
    guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context
    image.draw(in: CGRect(origin: .zero, size: size))
    context.flushGraphics()
    NSGraphicsContext.restoreGraphicsState()
    guard let cgImage = rep.cgImage else { return nil }
    return raster(cgImage, scale: CGFloat(scale))
}

/// The menu-bar image **as drawn** is the right way up (M6a review, finding
/// 18): the attention dot fills the top-trailing corner and is absent from
/// the normal state, and the star sits above the G's middle with the ring's
/// hole below it. `MenuBarIcon.image` draws a flipped image so the y-down mark
/// lands where it is written; drawn unflipped, the whole image is mirrored top
/// to bottom — the star in the hole's place, the dot bottom-trailing — while
/// every test of its inputs (`GlintMark().path`, `dotRect`) still passes. At
/// 1×, the owner's main screen, and at 2×.
@MainActor
@Test func theMenuBarImageIsDrawnTheRightWayUp() throws {
    let canvas = MenuBarIcon.canvasSize
    let dot = MenuBarIcon.dotRect
    let markRect = MenuBarIcon.markRect
    let attention = try #require(MenuBarIcon.image(.needsAttention))
    let normal = try #require(MenuBarIcon.image(.normal))
    for scale in [1, 2] {
        let withDot = try #require(drawn(attention, scale: scale))
        let without = try #require(drawn(normal, scale: scale))
        #expect(withDot.width == Int(canvas.width) * scale && withDot.height == Int(canvas.height) * scale)

        /// The mean alpha over a square of `side` points centred on `centre`.
        func meanAlpha(_ raster: Raster, around centre: CGPoint, side: CGFloat) -> Double {
            let low = Int(((centre.x - side / 2) * CGFloat(scale)).rounded())
            let high = Int(((centre.x + side / 2) * CGFloat(scale)).rounded())
            let top = Int(((centre.y - side / 2) * CGFloat(scale)).rounded())
            let bottom = Int(((centre.y + side / 2) * CGFloat(scale)).rounded())
            var total = 0.0
            var count = 0
            for y in max(0, top) ..< min(raster.height, bottom) {
                for x in max(0, low) ..< min(raster.width, high) {
                    total += raster.at(x: x, y: y).alpha
                    count += 1
                }
            }
            return count == 0 ? 0 : total / Double(count)
        }
        let dotCentre = CGPoint(x: dot.midX, y: dot.midY)
        let mirrored = CGPoint(x: dot.midX, y: canvas.height - dot.midY)
        #expect(meanAlpha(withDot, around: dotCentre, side: 3) > 0.9,
                "at \(scale)×, the top-trailing corner holds no dot")
        #expect(meanAlpha(without, around: dotCentre, side: 3) < 0.2,
                "at \(scale)×, the normal state draws ink where the dot goes")
        #expect(meanAlpha(withDot, around: mirrored, side: 3) < 0.3,
                "at \(scale)×, the bottom-trailing corner holds the dot: the image is drawn upside down")
    }

    // The orientation of the mark itself, at 4×: the near side is the heavy
    // one and it is at the bottom. Down the column through the ring's middle,
    // the ink below the mark's middle is several times the ink above it (the
    // far side's thin taper); drawn upside down, the other way round.
    let fine = try #require(drawn(normal, scale: 4))
    let column = Int(markRect.minX + markRect.width * 0.5) * 4
    var above = 0.0
    var below = 0.0
    for y in 0 ..< fine.height {
        let alpha = fine.at(x: column, y: y).alpha
        if (Double(y) + 0.5) / 4 < markRect.midY { above += alpha } else { below += alpha }
    }
    #expect(below > above * 2.5, "the ink above the middle is \(above) px, below \(below): the mark is upside down")
}

@MainActor
@Test func theAttentionDotSitsInTheGsOpenCorner() throws {
    // The dot (5 pt) sits in the corner of the canvas over the quarter of the
    // mark the stroke leaves open — the G's mouth, top-trailing, where only
    // the star's top point reaches — and keeps a 1 pt gap from the ink at the
    // optics the menu bar draws at 1x and at 2x. This reads the image's
    // **inputs** (`GlintMark().path`, `dotRect`), so a mirrored image passes
    // it; the image as drawn is `theMenuBarImageIsDrawnTheRightWayUp`'s
    // (review finding 18).
    let canvas = MenuBarIcon.canvasSize
    let markRect = MenuBarIcon.markRect
    let dot = MenuBarIcon.dotRect
    let centre = CGPoint(x: dot.midX, y: dot.midY)
    #expect(corner(of: UnitPoint(x: centre.x / canvas.width, y: centre.y / canvas.height))
        == corner(of: MarkGeometry.attentionCorner))
    #expect(CGRect(origin: .zero, size: canvas).contains(dot))

    // **The only corner with room**: a 5 pt dot in each of the canvas's four
    // corners, against the ink the menu bar draws at 1x and at 2x — the
    // top-trailing one keeps the 1 pt gap and no other does. Measured: 1.26
    // and 1.35 pt there; 0.0–0.5 pt in the other three, where the ring's ends
    // reach the canvas's edge.
    let dotSide = dot.width
    let centres: [CGPoint] = [
        CGPoint(x: dotSide / 2, y: dotSide / 2), CGPoint(x: canvas.width - dotSide / 2, y: dotSide / 2),
        CGPoint(x: canvas.width - dotSide / 2, y: canvas.height - dotSide / 2),
        CGPoint(x: dotSide / 2, y: canvas.height - dotSide / 2),
    ]
    for scale in [CGFloat(1), 2] {
        let path = GlintMark(displayScale: scale).path(in: markRect).cgPath
        let sheet = try #require(raster(path: path, canvas: canvas, scale: 16))
        let ink = sheet.inkPoints(minAlpha: 0.5)
        let gaps = centres.map { place in (ink.map { hypot($0.x - place.x, $0.y - place.y) }.min() ?? 0) - dotSide / 2 }
        let roomy = gaps.indices.filter { gaps[$0] >= 1 }
        #expect(roomy == [corner(of: MarkGeometry.attentionCorner)],
                "at \(Int(scale))x the corners' gaps are \(zip(diagonalNames, gaps).map { "\($0) \($1)" })")
        let gap = (ink.map { hypot($0.x - centre.x, $0.y - centre.y) }.min() ?? 0) - dotSide / 2
        #expect(gap >= 1, "at \(Int(scale))x the dot's edge is \(gap) pt from the mark's ink")
    }
}

// MARK: - Looking at it

/// Writes the sheets the owner checks, when `GLINT_ICON_RENDERS` is set.
/// Otherwise it renders them in memory and writes nothing, so CI still proves
/// every sheet can be drawn — and that it drew something.
///
///     GLINT_ICON_RENDERS=1 swift test --filter theMarkSheetsCanBeRendered
///
/// Output: `Tools/build/icon-renders/` — `Tools/build/` is gitignored.
@MainActor
@Test func theMarkSheetsCanBeRendered() throws {
    let sheets: [(name: String, image: CGImage?)] = [
        ("gallery", image(SparkIconGallery(), scale: 2)),
        ("spark-at-size", IconRenderSheet.sparkAtSizeSheet()),
        ("menu-bar", IconRenderSheet.menuBarSheet()),
        ("capsule-glyph", IconRenderSheet.capsuleGlyphSheet()),
        ("capsule-in-context", IconRenderSheet.capsuleInContextSheet()),
        ("hero", IconRenderSheet.heroSheet()),
    ]
    var rendered: [(name: String, image: CGImage)] = []
    for sheet in sheets {
        let cgImage = try #require(sheet.image, "\(sheet.name) did not render")
        // A size proves nothing: count the pixels that differ from the sheet's
        // own ground by 0.2 of luminance, so a sheet whose cells all drew
        // nothing fails here. Every cell's image is a whole number of points
        // (`box` below), so a blank cell leaves no half-covered edge for the
        // sheet's grey to show through and be counted.
        let pixels = try #require(raster(cgImage, scale: 1))
        let ground = pixels.at(x: 0, y: 0).luminance
        let drawn = pixels.samples.count { abs($0.luminance - ground) > 0.2 }
        #expect(drawn > pixels.samples.count / 100,
                "\(sheet.name) drew \(drawn) of \(pixels.samples.count) pixels off its ground")
        rendered.append((sheet.name, cgImage))
    }

    guard ProcessInfo.processInfo.environment["GLINT_ICON_RENDERS"] != nil else { return }
    let directory = IconRenderSheet.outputDirectory
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    for (name, cgImage) in rendered {
        let url = directory.appendingPathComponent("\(name).png")
        let rep = NSBitmapImageRep(cgImage: cgImage)
        let data = try #require(rep.representation(using: .png, properties: [:]))
        try data.write(to: url)
    }
    print("icon renders written to \(directory.path)")
}

/// The sheets themselves: every surface at its real size, rasterised at 1x and
/// 2x and then blown up with nearest-neighbour, so what the owner looks at is
/// the pixels a real screen would draw rather than a smooth vector at poster
/// size.
@MainActor
private enum IconRenderSheet {
    static var outputDirectory: URL {
        if let override = ProcessInfo.processInfo.environment["GLINT_ICON_RENDERS"],
           override != "1", !override.isEmpty {
            return URL(fileURLWithPath: override)
        }
        // …/Packages/GlintUI/Tests/GlintUITests/SparkIconTests.swift → repo root.
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 5 { root.deleteLastPathComponent() }
        return root.appendingPathComponent("Tools/build/icon-renders")
    }

    /// A row's y origin in `compose`'s context, counting **from the top** — the
    /// direction a contact sheet is read in, and the opposite of the direction a
    /// `CGContext` counts in.
    ///
    /// Row 0 used to land at the bottom of every sheet, so `capsuleGlyphSheet`'s
    /// "Rows: light, dark, Increase Contrast" described a PNG that read Increase
    /// Contrast, dark, light from the top down — and the top row, a flat
    /// accent-blue glyph, invited the reader to take the Increase Contrast
    /// rendering for the light appearance.
    ///
    /// The context stays unflipped on purpose: `CGContext.draw(_:in:)` renders a
    /// `CGImage` right way up in a bottom-left-origin context, so flipping the
    /// context to fix the row order would stand every cell on its head. Only the
    /// order needed turning over, and this is where it turns.
    private static func rowOrigin(_ row: Int, of count: Int, cell: CGFloat) -> CGFloat {
        cell * CGFloat(count - 1 - row)
    }

    /// **The spark as the window draws it**: `SparkGlyph` at `markFraction` on
    /// the 24 pt plate. The plate's glass cannot be rasterised here
    /// (`ImageRenderer` cannot draw an `NSVisualEffectView`), so each cell
    /// stands it in with what the glass resolves to — every recorded material
    /// surface for the appearance (`Tokens.Palette.MaterialSurface`) — with
    /// the plate's own tint over it (`SparkPlateTint`), which under Increase
    /// Contrast is the opaque plate.
    ///
    /// Rows, top to bottom: light, dark, Increase Contrast light, Increase
    /// Contrast dark. Columns: each surface at 1x then 2x.
    static func sparkAtSizeSheet() -> CGImage? {
        let cell: CGFloat = 150
        let rows: [(design: DesignContext, surfaces: [Color])] = [
            (DesignContext(reduceMotion: false, opaqueChrome: false, dark: false),
             [Tokens.Palette.MaterialSurface.light.overDarkContent,
              Tokens.Palette.MaterialSurface.light.overMidContent,
              Tokens.Palette.MaterialSurface.light.overLightContent]),
            (DesignContext(reduceMotion: false, opaqueChrome: false, dark: true),
             [Tokens.Palette.MaterialSurface.dark.overDarkContent,
              Tokens.Palette.MaterialSurface.dark.overDimContent,
              Tokens.Palette.MaterialSurface.dark.overMidContent,
              Tokens.Palette.MaterialSurface.dark.overLightContent]),
            (DesignContext(reduceMotion: false, opaqueChrome: true, dark: false),
             [Tokens.Palette.opaqueBackground]),
            (DesignContext(reduceMotion: false, opaqueChrome: true, dark: true),
             [Tokens.Palette.opaqueBackground]),
        ]
        let columns = (rows.map(\.surfaces.count).max() ?? 1) * 2
        return compose(width: cell * CGFloat(columns), height: cell * CGFloat(rows.count)) { context in
            for (row, item) in rows.enumerated() {
                var column = 0
                for surface in item.surfaces {
                    for scale in [CGFloat(1), CGFloat(2)] {
                        blit(into: context,
                             badge: spark(item.design, surface: surface, scale: scale),
                             at: CGPoint(x: CGFloat(column) * cell,
                                         y: rowOrigin(row, of: rows.count, cell: cell)),
                             size: cell)
                        column += 1
                    }
                }
            }
        }
    }

    /// **The Welcome badge** (`HeroBadge`, D6) at the 96 pt Welcome draws and at
    /// 64, at 1x and 2x, on the Obsidian window's stand-in `#0E0E12`. Rows: the
    /// default context, then Increase Contrast.
    static func heroSheet() -> CGImage? {
        let cell: CGFloat = 200
        let designs = [DesignContext(reduceMotion: false, opaqueChrome: false, dark: true),
                       DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)]
        let obsidian = CGColor(srgbRed: 0x0E / 255, green: 0x0E / 255, blue: 0x12 / 255, alpha: 1)
        return compose(width: cell * 4, height: cell * CGFloat(designs.count)) { context in
            for (row, design) in designs.enumerated() {
                var column = 0
                for heroSide in [CGFloat(96), CGFloat(64)] {
                    for scale in [CGFloat(1), CGFloat(2)] {
                        blit(into: context,
                             badge: hero(design, side: heroSide, backdrop: obsidian, scale: scale),
                             at: CGPoint(x: CGFloat(column) * cell,
                                         y: rowOrigin(row, of: designs.count, cell: cell)),
                             size: cell)
                        column += 1
                    }
                }
            }
        }
    }

    /// The capsule's trailing glyph at **16 pt** — its real size — at 1x and 2x
    /// and then blown up, over a stand-in for the popover's material in each
    /// appearance, beside the Welcome badge so the crystal can be compared in
    /// both of its treatments: on chrome, and on its own dark field.
    ///
    /// Rows, top to bottom: light, dark, Increase Contrast. Columns: the glyph
    /// at 1x then 2x over each of the **three measured material surfaces** for
    /// that appearance (dark content, mid content, light content — six columns),
    /// then the glyph blown up and the Welcome badge beside it.
    ///
    /// **The surfaces are measured, not invented** (`Tokens.Palette
    /// .MaterialSurface`). This sheet used to draw the glyph on a flat 0.97 and
    /// a flat 0.12, which is the mistake that makes a glyph look fine in a test
    /// and wrong in the app: `.popover` in the light appearance is never white
    /// — it runs `#F2F2F2` down to `#A4A4A4` depending on what is behind the
    /// window — and `.hudWindow` in the dark appearance runs `#1B1B1B` up to
    /// `#B6B6B6`. A mark judged on one stand-in is judged on one point of a
    /// range it has to hold across.
    static func capsuleGlyphSheet() -> CGImage? {
        let cell: CGFloat = 150
        let glyphSide = Tokens.Metric.capsuleSparkGlyphSize
        let appearances = GalleryAppearance.allCases
        let columns = materialSurfaces(dark: false).count * 2 + 2
        return compose(width: cell * CGFloat(columns),
                       height: cell * CGFloat(appearances.count)) { context in
            for (row, appearance) in appearances.enumerated() {
                let design = appearance.context
                let surfaces = materialSurfaces(dark: design.dark)
                var column = 0
                let y = rowOrigin(row, of: appearances.count, cell: cell)
                for surface in surfaces {
                    for scale in [CGFloat(1), CGFloat(2)] {
                        blit(into: context,
                             badge: glyph(design, side: glyphSide, backdrop: surface,
                                          scale: scale),
                             at: CGPoint(x: CGFloat(column) * cell, y: y),
                             size: cell)
                        column += 1
                    }
                }
                // The blow-ups sit on the middle surface: the point of them is
                // the mark's own structure, not its contrast.
                let reference = surfaces[surfaces.count / 2]
                blit(into: context,
                     badge: glyph(design, side: glyphSide * 6, backdrop: reference, scale: 2),
                     at: CGPoint(x: CGFloat(column) * cell, y: y), size: cell)
                column += 1
                blit(into: context,
                     badge: hero(design, side: 64, backdrop: reference, scale: 2),
                     at: CGPoint(x: CGFloat(column) * cell, y: y), size: cell)
            }
        }
    }

    /// The measured surfaces `Tokens.Palette.MaterialSurface` records, as
    /// `CGColor`s, darkest first.
    static func materialSurfaces(dark: Bool) -> [CGColor] {
        let colours: [Color] = dark
            ? [Tokens.Palette.MaterialSurface.dark.overDarkContent,
               Tokens.Palette.MaterialSurface.dark.overDimContent,
               Tokens.Palette.MaterialSurface.dark.overLightContent]
            : [Tokens.Palette.MaterialSurface.light.overDarkContent,
               Tokens.Palette.MaterialSurface.light.overMidContent,
               Tokens.Palette.MaterialSurface.light.overLightContent]
        return colours.map { NSColor($0).cgColor }
    }

    /// The mark **where the owner asked for it**: the trailing edge of the
    /// prompt capsule, at its real 16 pt, on the popover's own surface, in both
    /// appearances and at 1x and 2x. A contact sheet of the glyph alone cannot
    /// show whether it reads there. Rows, top to bottom: 2x, then 1x. Columns:
    /// light, then dark.
    ///
    /// The capsule alone rather than the whole popover, and in its **Streaming**
    /// state: `ImageRenderer` cannot rasterise an `NSViewRepresentable` and
    /// stamps a "no entry" placeholder across the whole surface where it meets
    /// one, and the popover has three of them (the vibrancy view, the prompt
    /// field and the result text view). Streaming is also where the glyph is
    /// doing its job — the thinking shimmer.
    @MainActor
    static func capsuleInContextSheet() -> CGImage? {
        let width = Tokens.Metric.popoverWidth
        let rowHeight: CGFloat = 80
        return compose(width: width * 2, height: rowHeight * 2) { context in
            for (row, scale) in [CGFloat(2), CGFloat(1)].enumerated() {
                for (column, dark) in [false, true].enumerated() {
                    let model = PopoverFixtures.model(for: .streamingThinking)
                    let view = ZStack {
                        // The measured material, not a flat stand-in: the
                        // middle of the range each appearance's material
                        // actually resolves across (`MaterialSurface`).
                        dark
                            ? Tokens.Palette.MaterialSurface.dark.overDimContent
                            : Tokens.Palette.MaterialSurface.light.overMidContent
                        // M10a: the bar's field row (the capsule and its
                        // glyph went with the redesign).
                        SpotlightFieldRow(model: model, router: PopoverKeyRouter(model: model))
                    }
                    .frame(width: width / 2, height: rowHeight / 2)
                    .environment(\.colorScheme, dark ? .dark : .light)
                    let renderer = ImageRenderer(content: view)
                    renderer.scale = scale
                    guard let image = renderer.cgImage else { continue }
                    context.saveGState()
                    context.interpolationQuality = .none
                    context.draw(image, in: CGRect(x: CGFloat(column) * width,
                                                   y: rowOrigin(row, of: 2, cell: rowHeight),
                                                   width: width, height: rowHeight))
                    context.restoreGState()
                }
            }
        }
    }

    private static func glyph(
        _ design: DesignContext,
        side glyphSide: CGFloat,
        backdrop: CGColor,
        scale: CGFloat
    ) -> CGImage? {
        let pad = glyphSide * 0.35
        let box = (glyphSide + pad * 2).rounded(.up)
        let view = ZStack {
            Color(cgColor: backdrop)
            SparkGlyph(size: glyphSide, design: design, on: .popover)
        }
        .frame(width: box, height: box)
        .environment(\.colorScheme, design.dark ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return renderer.cgImage
    }

    /// One spark: the plate's outline filled with `surface` and stroked with
    /// the popover's hairline, on that same surface, with the glyph at
    /// `markFraction` — the 24 pt the window draws.
    private static func spark(_ design: DesignContext, surface: Color, scale: CGFloat) -> CGImage? {
        let plate = Tokens.Shape.sparkDiameter
        let box = (plate * 1.6).rounded(.up)
        let shape = SparkIcon.plateShape(side: plate)
        let view = ZStack {
            surface
            ZStack {
                shape.fill(surface)
                SparkPlateTint(side: plate, design: design)
                shape.strokeBorder(Tokens.Palette.hairline, lineWidth: 1)
                SparkGlyph(size: plate * SparkIcon.markFraction, design: design)
            }
            .frame(width: plate, height: plate)
        }
        .frame(width: box, height: box)
        .environment(\.colorScheme, design.dark ? .dark : .light)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return renderer.cgImage
    }

    private static func hero(
        _ design: DesignContext,
        side heroSide: CGFloat,
        backdrop: CGColor,
        scale: CGFloat
    ) -> CGImage? {
        let pad = heroSide * 0.3
        let box = (heroSide + pad * 2).rounded(.up)
        let view = ZStack {
            Color(cgColor: backdrop)
            HeroBadge(side: heroSide, design: design)
        }
        .frame(width: box, height: box)
        let renderer = ImageRenderer(content: view)
        renderer.scale = scale
        return renderer.cgImage
    }

    /// The three menu-bar states, tinted the way the system tints a template
    /// image. Rows, top to bottom: a light bar, then a dark one. Columns:
    /// normal, paused, needs-attention.
    static func menuBarSheet() -> CGImage? {
        let cell: CGFloat = 150
        let states: [MenuBarIcon.State] = [.normal, .paused, .needsAttention]
        return compose(width: cell * CGFloat(states.count), height: cell * 2) { context in
            for (row, dark) in [false, true].enumerated() {
                for (column, state) in states.enumerated() {
                    guard let source = MenuBarIcon.image(state) else { continue }
                    var rect = CGRect(origin: .zero, size: source.size)
                    guard let cgImage = source.cgImage(forProposedRect: &rect, context: nil,
                                                       hints: nil) else { continue }
                    let origin = CGPoint(x: CGFloat(column) * cell,
                                         y: rowOrigin(row, of: 2, cell: cell))
                    context.saveGState()
                    context.setFillColor(dark ? CGColor(srgbRed: 0.15, green: 0.15, blue: 0.17,
                                                        alpha: 1)
                        : CGColor(srgbRed: 0.93, green: 0.93, blue: 0.93, alpha: 1))
                    context.fill(CGRect(origin: origin, size: CGSize(width: cell, height: cell)))
                    context.clip(to: CGRect(origin: origin,
                                            size: CGSize(width: cell, height: cell)),
                                 mask: cgImage)
                    context.setFillColor(dark ? CGColor(gray: 1, alpha: 1)
                        : CGColor(gray: 0, alpha: 1))
                    context.fill(CGRect(origin: origin, size: CGSize(width: cell, height: cell)))
                    context.restoreGState()
                }
            }
        }
    }

    private static func blit(into context: CGContext, badge: CGImage?, at origin: CGPoint,
                             size: CGFloat) {
        guard let badge else { return }
        context.saveGState()
        context.interpolationQuality = .none
        context.draw(badge, in: CGRect(x: origin.x, y: origin.y, width: size, height: size))
        context.restoreGState()
    }

    private static func compose(width: CGFloat, height: CGFloat,
                                _ body: (CGContext) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: Int(width), height: Int(height),
                                      bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.setFillColor(CGColor(gray: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        body(context)
        return context.makeImage()
    }
}

// MARK: - The hairline belongs to the screen the view is drawn on

/// `shape.hairline` is `1 / backingScaleFactor`, so it is a property of a
/// screen. It was read from `NSScreen.main` — the screen holding the **key
/// window** — which is a different question and the wrong one: a popover
/// anchored on a 1× external display while a 2× built-in display is main
/// stroked its rules at 0.5 pt, half a device pixel, which the compositor
/// renders washed out or not at all.
///
/// Measured rather than asserted on the token: the value has to reach the
/// drawing, and it now travels `DesignContext` through an environment key the
/// panel sets from its placement's own screen. Rendering the divider at a known
/// scale and counting inked rows is what proves the whole path.
@MainActor
@Test func theDividerIsOneDevicePixelOnTheScreenItIsGiven() throws {
    func inkedHeight(hairline: CGFloat, renderScale: CGFloat) throws -> Double {
        let sheet = try #require(raster(
            HairlineDivider()
                .frame(width: 20)
                .environment(\.glintHairline, hairline),
            scale: renderScale
        ))
        // `color.hairline` is black at 8 % in light mode, so the threshold has
        // to be below that or the rule reads as blank.
        return Double(sheet.inkCount(minAlpha: 0.01)) / Double(20 * renderScale) / Double(renderScale)
    }

    // A 1× display: one point, one pixel.
    let onePoint = try inkedHeight(hairline: 1, renderScale: 4)
    // A 2× display: half a point, which is still one device pixel there.
    let halfPoint = try inkedHeight(hairline: 0.5, renderScale: 4)

    #expect(abs(onePoint - 1) < 0.3, "a 1× hairline drew \(onePoint) pt")
    #expect(abs(halfPoint - 0.5) < 0.3, "a 2× hairline drew \(halfPoint) pt")
    #expect(halfPoint < onePoint, "the hairline did not follow the screen it was given")
}
