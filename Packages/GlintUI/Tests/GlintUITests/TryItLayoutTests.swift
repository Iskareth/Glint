//  TryItLayoutTests.swift — where the practice email opens (M6a lane O, D29).
//
//  Multi-display fixtures in AppKit's global coordinates (origin at the main
//  display's bottom-left, y up). Each states its display's density, because
//  a frame must sit on that display's pixel grid: whole points do at 1× and
//  at 2× alike, and every frame here is checked on its own grid.

import CoreGraphics
import Testing
@testable import GlintUI

private struct Fixture {
    let name: String
    /// Pixels per point of the display the companion is on.
    let scale: CGFloat
    /// That display's visible frame: no menu bar, no Dock.
    let screen: CGRect
    /// The companion window, at its size.
    let window: CGRect
}

private func companion(x: CGFloat, y: CGFloat) -> CGRect {
    CGRect(origin: CGPoint(x: x, y: y), size: Tokens.Obsidian.Window.size)
}

private let fixtures = [
    // The owner's main display: 1920×1080 at 1×, a 25 pt menu bar, the Dock
    // hidden; the window centred — on a half point, as centring 620 pt in
    // 1,055 gives, which is off the 1× grid.
    Fixture(name: "1× 1920×1080, centred", scale: 1,
            screen: CGRect(x: 0, y: 0, width: 1920, height: 1055), window: companion(x: 530, y: 217.5)),
    // A 14-inch laptop: 1512×982 pt at 2×, the Dock 70 pt at the bottom, the
    // menu bar 37 pt (the notch); the window centred, no room either side.
    Fixture(name: "2× 1512×982, centred", scale: 2,
            screen: CGRect(x: 0, y: 70, width: 1512, height: 875), window: companion(x: 326, y: 197)),
    // A 1× 1440×900 display to the left of the main one, at negative x.
    Fixture(name: "1× 1440×900 left of main", scale: 1,
            screen: CGRect(x: -1440, y: 0, width: 1440, height: 875), window: companion(x: -1100, y: 200)),
    // A 2× 2560×1440 pt display above the main one, the window at its left.
    Fixture(name: "2× 2560×1440 above main, at the left", scale: 2,
            screen: CGRect(x: 0, y: 1080, width: 2560, height: 1415), window: companion(x: 40, y: 1500)),
    // The window against the right edge of a 1× display: room on the leading
    // side only.
    Fixture(name: "1× 1920×1080, at the right edge", scale: 1,
            screen: CGRect(x: 0, y: 0, width: 1920, height: 1055), window: companion(x: 1040, y: 300)),
    // A 2× display whose visible frame starts on a half point (a 24.5 pt menu
    // bar), with the window dragged partly above it.
    Fixture(name: "2× 1440×900, half-point frame, window above the top", scale: 2,
            screen: CGRect(x: 0, y: 0, width: 1440, height: 875.5), window: companion(x: 300, y: 600)),
]

@Test func thePracticeWindowSitsBesideTheCompanionWhenThereIsRoom() {
    for fixture in fixtures {
        let frame = TryItLayout.frame(screen: fixture.screen, window: fixture.window)
        let trailingRoom = fixture.screen.maxX - fixture.window.maxX
        let leadingRoom = fixture.window.minX - fixture.screen.minX
        if trailingRoom >= TryItLayout.room {
            #expect(frame.minX == fixture.window.maxX + TryItLayout.gap, "\(fixture.name): not on the trailing side")
        } else if leadingRoom >= TryItLayout.room {
            #expect(frame.maxX == fixture.window.minX - TryItLayout.gap, "\(fixture.name): not on the leading side")
        } else {
            // No room: over the companion's trailing half, never its leading
            // half, where the checklist reads.
            #expect(frame.minX >= fixture.window.midX, "\(fixture.name): covers the leading half at \(frame.minX)")
            #expect(frame.intersects(fixture.window), "\(fixture.name): not over the companion")
        }
    }
}

@Test func thePracticeWindowStaysOnItsScreenAndItsPixelGrid() {
    for fixture in fixtures {
        let frame = TryItLayout.frame(screen: fixture.screen, window: fixture.window)
        #expect(fixture.screen.contains(frame), "\(fixture.name): \(frame) leaves \(fixture.screen)")
        #expect(frame.width == TryItLayout.size.width && frame.height == TryItLayout.size.height,
                "\(fixture.name): resized to \(frame.size)")
        for value in [frame.minX, frame.minY, frame.width, frame.height] {
            let pixels = value * fixture.scale
            #expect(pixels == pixels.rounded(), "\(fixture.name): \(value) pt is off the \(fixture.scale)× grid")
        }
    }
}

@Test func thePracticeWindowsSidesAreNamed() {
    let main = fixtures[0]
    #expect(TryItLayout.frame(screen: main.screen, window: main.window)
        == CGRect(x: 1410, y: 478, width: 500, height: 360))
    let laptop = fixtures[1]
    #expect(TryItLayout.frame(screen: laptop.screen, window: laptop.window).minX == 756, "the trailing half")
    let rightEdge = fixtures[4]
    #expect(TryItLayout.frame(screen: rightEdge.screen, window: rightEdge.window).minX == 520, "the leading side")
    // Top edges level to the nearest whole point, unless that leaves the
    // screen: then held under its top.
    #expect(abs(TryItLayout.frame(screen: main.screen, window: main.window).maxY - main.window.maxY) <= 0.5)
    let above = fixtures[5]
    let clamped = TryItLayout.frame(screen: above.screen, window: above.window)
    #expect(clamped.maxY <= above.screen.maxY && clamped.maxY > above.screen.maxY - 1)
}

/// A screen smaller than the practice window gets the whole of it.
@Test func aSmallScreenGetsAWindowItsSize() {
    let screen = CGRect(x: 0, y: 0, width: 480, height: 300)
    let frame = TryItLayout.frame(screen: screen, window: companion(x: 0, y: 0))
    #expect(screen.contains(frame))
    #expect(frame.size == CGSize(width: 480, height: 300))
}

@Test func theHelpersArgumentIsWholePoints() {
    #expect(TryItLayout.argument(CGRect(x: -1100, y: 417, width: 500, height: 360)) == "-1100,417,500,360")
}
