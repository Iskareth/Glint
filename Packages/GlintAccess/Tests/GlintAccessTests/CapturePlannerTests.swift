//  CapturePlannerTests.swift — a drawn rectangle in AppKit global points onto
//  the display it began on: clamped, flipped to the display's top-left, and
//  sized in pixels within `ImageLimits`.
//
//  The arrangement, in AppKit global points (origin at the primary display's
//  bottom-left, y up), and each display's density, stated because the pixel
//  sizes depend on it (CLAUDE.md: tests that depend on the pixel grid state
//  the density they assume):
//
//                      ┌───────────── above (3), 2560 × 1440 at 1× ─────────────┐
//                      │ x 0…2560, y 1080…2520                                   │
//  ┌── left (2) ──────┐└─────────────────────────────────────────────────────────┘
//  │ 1440 × 900 at 2× │┌── primary (1), 1920 × 1080 at 1× ──┐
//  │ x −1440…0, y 0…900││ x 0…1920, y 0…1080                 │
//  └──────────────────┘└─────────────────────────────────────┘
//  ┌── below-left (4), 1280 × 1024 at 1× ─┐
//  │ x −1280…0, y −1024…0                  │
//  └───────────────────────────────────────┘

import CoreGraphics
import GlintCore
import Testing
@testable import GlintAccess

private let primary = CaptureDisplay(id: 1, frame: CGRect(x: 0, y: 0, width: 1920, height: 1080), scale: 1)
private let left = CaptureDisplay(id: 2, frame: CGRect(x: -1440, y: 0, width: 1440, height: 900), scale: 2)
private let above = CaptureDisplay(id: 3, frame: CGRect(x: 0, y: 1080, width: 2560, height: 1440), scale: 1)
private let belowLeft = CaptureDisplay(id: 4, frame: CGRect(x: -1280, y: -1024, width: 1280, height: 1024), scale: 1)

private func plan(_ rect: CGRect, on display: CaptureDisplay) -> CapturePlan? {
    CapturePlanner.plan(rect, on: display)
}

/// The primary display, 1×: y flips about its own top edge, and a point is a pixel.
@Test func primaryAtOneXFlipsAboutItsTopEdge() throws {
    let result = try #require(plan(CGRect(x: 100, y: 100, width: 400, height: 300), on: primary))
    #expect(result.displayID == 1)
    #expect(result.request.sourceRect == CGRect(x: 100, y: 680, width: 400, height: 300))
    #expect(result.request.pixelWidth == 400)
    #expect(result.request.pixelHeight == 300)
    #expect(result.globalRect == CGRect(x: 100, y: 100, width: 400, height: 300))
}

/// A 2× display left of the primary: negative x, and two pixels per point.
@Test func negativeOriginAtTwoX() throws {
    let result = try #require(plan(CGRect(x: -1000, y: 200, width: 300, height: 100), on: left))
    #expect(result.displayID == 2)
    #expect(result.request.sourceRect == CGRect(x: 440, y: 600, width: 300, height: 100))
    #expect(result.request.pixelWidth == 600)
    #expect(result.request.pixelHeight == 200)
}

/// A 1× display above the primary: local y counts down from its own top,
/// 2,520 in global points.
@Test func displayAboveThePrimaryAtOneX() throws {
    let result = try #require(plan(CGRect(x: 500, y: 2000, width: 200, height: 100), on: above))
    #expect(result.request.sourceRect == CGRect(x: 500, y: 420, width: 200, height: 100))
    #expect(result.request.pixelWidth == 200)
    #expect(result.request.pixelHeight == 100)
}

/// A 1× display below and left of the primary: both origins negative.
@Test func negativeXAndYAtOneX() throws {
    let result = try #require(plan(CGRect(x: -1000, y: -500, width: 100, height: 100), on: belowLeft))
    #expect(result.request.sourceRect == CGRect(x: 280, y: 400, width: 100, height: 100))
    #expect(result.request.pixelWidth == 100)
}

/// A drag that runs off its display keeps only the part on it — never a
/// neighbour's pixels. 1× primary, the drag crossing into the 2× display.
@Test func clampedToTheDisplayTheDragBeganOn() throws {
    let across = try #require(plan(CGRect(x: -200, y: 100, width: 400, height: 200), on: primary))
    #expect(across.globalRect == CGRect(x: 0, y: 100, width: 200, height: 200))
    #expect(across.request.sourceRect == CGRect(x: 0, y: 780, width: 200, height: 200))
    #expect(across.request.pixelWidth == 200)

    // Off the top edge into the display above.
    let top = try #require(plan(CGRect(x: 100, y: 1000, width: 100, height: 200), on: primary))
    #expect(top.request.sourceRect == CGRect(x: 100, y: 0, width: 100, height: 80))
    #expect(top.request.pixelHeight == 80)

    // Off the right and bottom edges of the 2× display, into the primary
    // and below it: 140 × 60 points left on it, 280 × 120 pixels.
    let corner = try #require(plan(CGRect(x: -140, y: -40, width: 300, height: 100), on: left))
    #expect(corner.globalRect == CGRect(x: -140, y: 0, width: 140, height: 60))
    #expect(corner.request.sourceRect == CGRect(x: 1300, y: 840, width: 140, height: 60))
    #expect(corner.request.pixelWidth == 280)
    #expect(corner.request.pixelHeight == 120)
}

/// Under 8 × 8 points — drawn that way, or clamped to it — is no capture.
@Test func underEightPointsIsNoCapture() {
    #expect(plan(CGRect(x: 10, y: 10, width: 7, height: 100), on: primary) == nil)
    #expect(plan(CGRect(x: 10, y: 10, width: 100, height: 7.9), on: primary) == nil)
    #expect(plan(CGRect(x: 10, y: 10, width: 8, height: 8), on: primary) != nil)
    // 5 points of it on the primary; the rest on the left display.
    #expect(plan(CGRect(x: -195, y: 100, width: 200, height: 200), on: primary) == nil)
    // Wholly on another display.
    #expect(plan(CGRect(x: -1000, y: 200, width: 300, height: 100), on: primary) == nil)
}

/// A drag from bottom-right to top-left is the same rectangle.
@Test func aBackwardDragIsTheSameRectangle() throws {
    let backward = try #require(plan(CGRect(x: 500, y: 400, width: -400, height: -300), on: primary))
    let forward = try #require(plan(CGRect(x: 100, y: 100, width: 400, height: 300), on: primary))
    #expect(backward == forward)
}

/// The pixel size is fitted to `ImageLimits`: 1,200 × 800 points at 2× would
/// be 2,400 × 1,600 pixels, and is asked for at 1,920 × 1,280.
@Test func largeCapturesAreFittedToTheLimits() throws {
    let result = try #require(plan(CGRect(x: -1440, y: 0, width: 1200, height: 800), on: left))
    #expect(result.request.sourceRect.size == CGSize(width: 1200, height: 800))
    #expect(result.request.pixelWidth == 1920)
    #expect(result.request.pixelHeight == 1280)
    #expect(max(result.request.pixelWidth, result.request.pixelHeight) <= ImageLimits.maxLongEdge)

    // The whole 2,560-point display above, at 1×: 2,560 × 1,440 → 1,920 × 1,080.
    let whole = try #require(plan(above.frame, on: above))
    #expect(whole.request.sourceRect == CGRect(x: 0, y: 0, width: 2560, height: 1440))
    #expect(whole.request.pixelWidth == 1920)
    #expect(whole.request.pixelHeight == 1080)
}

/// A display with no frame or no scale is no capture.
@Test func anUnusableDisplayIsNoCapture() {
    let noScale = CaptureDisplay(id: 9, frame: primary.frame, scale: 0)
    #expect(plan(CGRect(x: 0, y: 0, width: 100, height: 100), on: noScale) == nil)
    let noFrame = CaptureDisplay(id: 9, frame: .zero, scale: 1)
    #expect(plan(CGRect(x: 0, y: 0, width: 100, height: 100), on: noFrame) == nil)
}
