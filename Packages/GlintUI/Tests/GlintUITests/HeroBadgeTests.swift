//  HeroBadgeTests.swift — the Welcome badge and the app icon are monochrome
//  (D6; M10a, strictly monochrome).
//
//  G3·2b lit is greys and white on black: the light's darkest grey, `#80828C`,
//  is 12/255 bluer than red — the pick's own cool cast, which the owner keeps
//  or neutralises (OWNER-CHECKS 649) — the most hue anything of the mark
//  carries. Both
//  surfaces are measured on drawn pixels, composited over the Obsidian
//  window's stand-in, because a size or a token proves nothing about what
//  reaches the screen (§2.4).

import AppKit
import SwiftUI
import Testing
@testable import GlintUI

/// The Obsidian window's stand-in for render tests (§2.4).
private let obsidian = Color(red: 0x0E / 255, green: 0x0E / 255, blue: 0x12 / 255)
private let obsidianLuminance = markLuminance(red: 0x0E / 255, green: 0x0E / 255, blue: 0x12 / 255)

/// Pixels at least 0.2 brighter than the stand-in.
private func litPixels(_ sheet: MarkRaster) -> Int {
    var count = 0
    for y in 0 ..< sheet.height {
        for x in 0 ..< sheet.width where sheet.luminance(x, y) >= obsidianLuminance + 0.2 {
            count += 1
        }
    }
    return count
}

/// The highest chroma over the pixels with alpha above 0.5, and where it is.
private func peakChroma(_ sheet: MarkRaster) -> (value: Double, at: CGPoint) {
    var peak = 0.0
    var at = CGPoint.zero
    for y in 0 ..< sheet.height {
        for x in 0 ..< sheet.width where sheet.alpha[sheet.index(x, y)] > 0.5 {
            let value = sheet.chroma(x, y)
            if value > peak {
                peak = value
                at = CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5)
            }
        }
    }
    return (peak, at)
}

@MainActor
@Test func heroIsMonochrome() throws {
    // D6: the Welcome badge carries no hue. Its bluest ink is the light's far
    // grey `#80828C` — chroma 12/255 = 0.047 by construction — so its peak
    // stays under 0.06 in every context, alone and on the window. The light
    // is a gradient, and Core Graphics dithers a gradient's channels by up to
    // ±1 LSB each, so it may read 14/255 = 0.055; 16/255 is past what dither
    // can add, so a red here is a hue in the drawing, not noise: fix the
    // drawing, never the bound.
    for design in [DesignContext(reduceMotion: false, opaqueChrome: false, dark: true),
                   DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)] {
        for side in [CGFloat(96), 64] {
            let alone = try #require(markRaster(
                view: HeroBadge(side: side, design: design).frame(width: side, height: side), scale: 4
            ))
            let peak = peakChroma(alone)
            #expect(peak.value < 0.06,
                    "\(design) at \(side) pt: the badge's peak chroma is \(peak.value) at \(peak.at) — it carries a hue")

            // And it draws: over the stand-in, the mark and its light are a
            // real share of the badge, not a blank tile.
            let composed = try #require(markRaster(
                view: ZStack { obsidian; HeroBadge(side: side, design: design) }
                    .frame(width: side * 1.5, height: side * 1.5),
                scale: 2
            ))
            let lit = litPixels(composed)
            let mark = MarkSurface.hero.markRect(on: side)
            let markPixels = Double(mark.width * 2) * Double(mark.height * 2)
            #expect(Double(lit) > markPixels * 0.08,
                    "\(design) at \(side) pt: \(lit) lit pixels — the badge's mark is not there")
        }
    }
}

@MainActor
@Test func theAppIconIsMonochromeAtEverySize() throws {
    // M10a: the icon carries **no hue but the pick's own**. The light's far
    // and mid stops are the sketch's cool greys — `#80828C` is 12/255 bluer
    // than red, `#DCDDE2` 6/255 — a steel cast the owner is asked to keep or
    // neutralise (OWNER-CHECKS 649); everything else is white and black. So
    // the bound is that cast and Core Graphics' gradient dither (±1 LSB a
    // channel, so up to 2/255 on a difference), **and only blue-ward**: no
    // pixel is redder than it is blue by more than dither, none bluer than
    // red by more than 12/255 and dither. Measured at every size: bluest
    // 14/255, reddest 1/255. A neutralised light (option 1 of 649) tightens
    // `bluest` to the dither alone.
    let cast = Double(MarkLight.far.blue - MarkLight.far.red) / 255
    #expect(cast == 12.0 / 255, "the light's far stop is \(cast * 255)/255 blue of red — update OWNER-CHECKS 649")
    let dither = 2.0 / 255
    for pixels in Set(AppIconSpec.entries.map(\.pixels)).sorted() {
        let sheet = try #require(markRaster(view: AppIconArtwork(pixels: pixels), scale: 1))
        var bluest = 0.0
        var reddest = 0.0
        for index in sheet.alpha.indices where sheet.alpha[index] > 0.5 {
            let colour = sheet.colours[index]
            bluest = max(bluest, colour.blue - colour.red)
            reddest = max(reddest, colour.red - colour.blue)
        }
        #expect(bluest <= cast + dither + 0.0005, "the \(pixels) px icon is \(bluest * 255)/255 blue of red")
        #expect(reddest <= dither + 0.0005, "the \(pixels) px icon is \(reddest * 255)/255 red of blue — a warm hue")
        let peak = peakChroma(sheet)
        #expect(peak.value <= cast + dither + 0.0005, "the \(pixels) px icon carries hue \(peak.value) at \(peak.at)")
    }
}

@MainActor
@Test func theAppIconDrawsEverySizeOnItsGrid() throws {
    // Every size of the set renders at its pixels, with the mark lit on the
    // tile; the tile sits on the macOS grid — its edge `bodyInset` of 1024 in
    // from the canvas's, measured down the middle column and across the
    // middle row, where the corner's curve does not reach — and the full-bleed
    // preview fills its canvas to the corners.
    for pixels in Set(AppIconSpec.entries.map(\.pixels)).sorted() {
        let sheet = try #require(markRaster(view: AppIconArtwork(pixels: pixels), scale: 1))
        #expect(sheet.width == pixels && sheet.height == pixels)
        let lit = litPixels(sheet)
        let markWidth = Double(AppIconSpec.markWidth(pixels: pixels))
        let markHeight = markWidth * MarkGeometry.inkBox.height / MarkGeometry.inkBox.width
        #expect(Double(lit) > markWidth * markHeight * 0.1, "\(pixels) px: \(lit) lit pixels — no mark")

        let inset = Double(pixels) * AppIconSpec.bodyInset / AppIconSpec.canvas
        let middle = pixels / 2
        let top = (0 ..< pixels).first { sheet.alpha[sheet.index(middle, $0)] > 0.9 } ?? pixels
        let leading = (0 ..< pixels).first { sheet.alpha[sheet.index($0, middle)] > 0.9 } ?? pixels
        for (edge, found) in [("top", top), ("leading", leading)] {
            #expect(abs(Double(found) - inset) <= 1.5,
                    "\(pixels) px: the tile's \(edge) edge is at \(found) px, not the grid's \(inset)")
        }
        // Outside the tile's squircle the corner stays clear.
        #expect(sheet.alpha[0] < 0.1, "\(pixels) px: the top-leading corner is drawn (\(sheet.alpha[0]))")
    }
    let bleed = try #require(markRaster(view: AppIconArtwork(pixels: 256, fullBleed: true), scale: 1))
    #expect(bleed.alpha[0] > 0.99 && bleed.alpha[bleed.alpha.count - 1] > 0.99, "the full-bleed tile is not edge to edge")
}
