//  MarkSurfaceTests.swift — every surface the mark is drawn on (M6a, M10a).

import AppKit
import SwiftUI
import Testing
@testable import GlintUI

@MainActor
@Test func eachSurfacesInkFitsItsCanvas() throws {
    // The mark's ink stays on its canvas at every surface, at the optics it
    // draws there on a 1x and a 2x screen (the 1x growth reaches furthest): as
    // geometry, and as drawn pixels — rasterised on a canvas twice the size
    // with the surface's square in the middle, so ink that spilled over an
    // edge is there to count.
    for surface in MarkSurface.allCases {
        let canvas = surface.canvas
        let rect = surface.markRect()
        #expect(surface.inkFraction > 0 && surface.inkFraction <= 1, "\(surface): ink fraction \(surface.inkFraction)")
        #expect(abs(rect.width - canvas * surface.inkFraction) < 1e-9)
        #expect(abs(rect.height / rect.width - MarkGeometry.inkBox.height / MarkGeometry.inkBox.width) < 1e-9)
        // Centred.
        #expect(abs(rect.midX - canvas / 2) < 1e-9 && abs(rect.midY - canvas / 2) < 1e-9)
        let square = CGRect(x: 0, y: 0, width: canvas, height: canvas)
        for scale in [CGFloat(1), 2] {
            let path = GlintMark(displayScale: scale).path(in: rect).cgPath
            #expect(square.insetBy(dx: -0.01, dy: -0.01).contains(path.boundingBoxOfPath),
                    "\(surface) at \(scale)x: the mark's box \(path.boundingBoxOfPath) leaves its canvas")
            let raster = 256 / canvas
            let sheet = try #require(markRaster(path: path, canvas: CGSize(width: canvas * 2, height: canvas * 2),
                                                scale: raster, offset: CGPoint(x: canvas / 2, y: canvas / 2)))
            let ink = sheet.inkPoints(minAlpha: 0.01)
            #expect(!ink.isEmpty, "\(surface) drew nothing")
            let inside = CGRect(x: canvas / 2, y: canvas / 2, width: canvas, height: canvas)
                .insetBy(dx: -1 / raster, dy: -1 / raster)
            let outside = ink.filter { !inside.contains($0) }
            #expect(outside.isEmpty, "\(surface) at \(scale)x: \(outside.count) inked pixels outside its \(canvas) canvas")
        }
    }
}

@Test func theSurfacesReadTheTokensTheyDraw() {
    // The rows are the tokens the drawing code reads, not copies of them.
    #expect(MarkSurface.menuBar.canvas == MenuBarIcon.glyphSize)
    #expect(MarkSurface.menuBar.inkFraction == SparkIcon.menuBarMarkFraction)
    #expect(MarkSurface.spark.canvas == Tokens.Shape.sparkDiameter)
    #expect(MarkSurface.spark.inkFraction == SparkIcon.markFraction)
    #expect(MarkSurface.capsule.canvas == Tokens.Metric.capsuleSparkGlyphSize)
    #expect(MarkSurface.appIcon.canvas == AppIconSpec.body)
    #expect(MarkSurface.appIcon.inkFraction == AppIconSpec.markFraction)
    #expect(MarkSurface.hero.inkFraction == AppIconSpec.markFraction)
    // M10a's numbers (DESIGN decisions 343–345).
    #expect(MarkSurface.menuBar.canvas == 18 && MarkSurface.menuBar.inkFraction == 0.94)
    #expect(MarkSurface.spark.canvas == 24 && MarkSurface.spark.inkFraction == 0.75)
    #expect(MarkSurface.capsule.inkFraction == 1)
    #expect(MarkSurface.favicon.canvas == 16 && MarkSurface.favicon.inkFraction == 1)
    #expect(MarkSurface.hero.canvas == 96 && abs(MarkSurface.hero.markWidth() - 72.96) < 1e-9)
    #expect(MarkSurface.appIcon.inkFraction == 0.76)
    // Only the menu bar is a template and a bare silhouette; the app icon and
    // the Welcome badge are lit; the rest are flat.
    #expect(MarkSurface.allCases.filter(\.isTemplate) == [.menuBar])
    #expect(MarkSurface.allCases.filter { $0.detail == .silhouette } == [.menuBar])
    #expect(MarkSurface.allCases.filter { $0.detail == .lit } == [.hero, .appIcon])
    #expect(MarkSurface.allCases.filter { $0.detail == .flat } == [.spark, .capsule, .favicon])
}

@MainActor
@Test func theMenuBarIsOneSizeInEveryState() throws {
    // One canvas in every state, and the mark placed where `MarkSurface`
    // says — the status item must not grow, nor the glyph move, when the dot
    // appears.
    let canvas = MarkSurface.menuBar.canvas
    for state in [MenuBarIcon.State.normal, .paused, .needsAttention] {
        let image = try #require(MenuBarIcon.image(state), "\(state) produced no image")
        #expect(image.size == CGSize(width: canvas, height: canvas), "\(state) is \(image.size)")
        #expect(image.isTemplate)
    }
    #expect(MenuBarIcon.markRect == MarkSurface.menuBar.markRect())
    // The dot: 5 pt, in the top-trailing corner, inside the canvas.
    let dot = MenuBarIcon.dotRect
    #expect(dot == CGRect(x: canvas - 5, y: 0, width: 5, height: 5))
    #expect(MarkGeometry.attentionCorner == .topTrailing)
}

/// The mean luminance of the pixels within `reach` canonical units of
/// `point`, where the mark is drawn into `markRect` of `sheet`.
private func luminance(_ sheet: MarkRaster, at point: CGPoint, markRect: CGRect, reach: CGFloat = 2) throws -> Double {
    let fit = try #require(MarkGeometry.fitting(markRect))
    let centre = point.applying(fit)
    let radius = reach * fit.a * sheet.scale
    let (x0, y0) = (centre.x * sheet.scale, centre.y * sheet.scale)
    var total = 0.0
    var count = 0
    for y in Int((y0 - radius).rounded(.down)) ... Int((y0 + radius).rounded(.up)) {
        for x in Int((x0 - radius).rounded(.down)) ... Int((x0 + radius).rounded(.up)) {
            total += sheet.luminance(x, y)
            count += 1
        }
    }
    return total / Double(count)
}

@MainActor
@Test func theDrawnSurfacesFollowTheirRows() throws {
    // `detail` and `isTemplate` are what each surface draws, not a
    // description of it: a drawing that changes while its row does not fails
    // here.
    //
    // A lit surface draws the far side darker than the near side — sampled at
    // the middle of the far side's stroke and of the near side's — and a flat
    // one fills both alike.
    let far = CGPoint(x: 60, y: 72)
    let near = CGPoint(x: 100, y: 175)
    func drop(_ sheet: MarkRaster, _ markRect: CGRect) throws -> Double {
        try luminance(sheet, at: near, markRect: markRect) - luminance(sheet, at: far, markRect: markRect)
    }

    // The Welcome badge, at its 96 pt on Welcome and at About's 64.
    for side in [CGFloat(96), 64] {
        let hero = try #require(markRaster(view: HeroBadge(side: side).frame(width: side, height: side), scale: 4))
        let lit = try drop(hero, MarkSurface.hero.markRect(on: side)) > 0.3
        #expect(lit == (MarkSurface.hero.detail == .lit), "the \(side) pt hero's row says \(MarkSurface.hero.detail)")
    }

    // The app icon's master.
    let pixels = Int(AppIconSpec.canvas)
    let icon = try #require(markRaster(view: AppIconArtwork(pixels: pixels), scale: 1))
    let tile = CGFloat(pixels) * AppIconSpec.body / AppIconSpec.canvas
    let iconMark = MarkSurface.appIcon.markRect(on: tile)
        .offsetBy(dx: (CGFloat(pixels) - tile) / 2, dy: (CGFloat(pixels) - tile) / 2)
    let iconDrop = try drop(icon, iconMark)
    #expect((iconDrop > 0.3) == (MarkSurface.appIcon.detail == .lit),
            "the \(pixels) px icon's near side is brighter than its far side by \(iconDrop)")

    // The spark's glyph is flat: the far side and the near side alike.
    let side: CGFloat = 96
    let glyph = try #require(markRaster(view: SparkGlyph(size: side).frame(width: side, height: side)
        .background(Color.black), scale: 2))
    let glyphRect = CGRect(x: 0, y: (side - side * MarkGeometry.inkBox.height / MarkGeometry.inkBox.width) / 2,
                           width: side, height: side * MarkGeometry.inkBox.height / MarkGeometry.inkBox.width)
    let glyphDrop = try drop(glyph, glyphRect)
    #expect(abs(glyphDrop) < 0.05, "the spark's glyph is lit: \(glyphDrop)")

    // The menu bar's image is a template exactly when its row says so.
    for state in [MenuBarIcon.State.normal, .paused, .needsAttention] {
        let image = try #require(MenuBarIcon.image(state))
        #expect(image.isTemplate == MarkSurface.menuBar.isTemplate, "\(state): isTemplate \(image.isTemplate)")
    }
}
