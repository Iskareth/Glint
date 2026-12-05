//  CaptureDragTests.swift — the overlay's drag math and its `W × H` label.
//
//  AppKit global points. Each screen states its density: the label is in
//  pixels, so it depends on it (CLAUDE.md).

import CoreGraphics
import GlintCore
import Testing
@testable import GlintUI

/// A 1× screen, 1,920 × 1,080 points.
private let oneX = CGRect(x: 0, y: 0, width: 1920, height: 1080)
/// A 2× screen left of it, 1,440 × 900 points.
private let twoX = CGRect(x: -1440, y: 0, width: 1440, height: 900)

private func drag(from start: CGPoint, to end: CGPoint, on screen: CGRect = oneX, scale: CGFloat = 1) -> CaptureDrag {
    var drag = CaptureDrag(start: start, screenFrame: screen, scale: scale)
    drag.move(to: end)
    return drag
}

@Test func theRectangleIsTheSameWhicheverWayItIsDrawn() {
    let forward = drag(from: CGPoint(x: 100, y: 100), to: CGPoint(x: 300, y: 250))
    let backward = drag(from: CGPoint(x: 300, y: 250), to: CGPoint(x: 100, y: 100))
    let across = drag(from: CGPoint(x: 300, y: 100), to: CGPoint(x: 100, y: 250))
    let expected = CGRect(x: 100, y: 100, width: 200, height: 150)
    #expect(forward.rect == expected)
    #expect(backward.rect == expected)
    #expect(across.rect == expected)
}

/// Clamped to the screen the drag began on, as the capture is.
@Test func theRectangleStaysOnItsScreen() {
    let off = drag(from: CGPoint(x: 1800, y: 1000), to: CGPoint(x: 2100, y: 1200))
    #expect(off.rect == CGRect(x: 1800, y: 1000, width: 120, height: 80))
    let left = drag(from: CGPoint(x: -100, y: 100), to: CGPoint(x: 200, y: 300), on: twoX, scale: 2)
    #expect(left.rect == CGRect(x: -100, y: 100, width: 100, height: 200))
}

/// Under 8 × 8 points is a click, not a capture.
@Test func underEightPointsIsNotACapture() {
    #expect(!drag(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 10, y: 10)).isLargeEnough)
    #expect(!drag(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 17, y: 300)).isLargeEnough)
    #expect(!drag(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 300, y: 17.5)).isLargeEnough)
    #expect(drag(from: CGPoint(x: 10, y: 10), to: CGPoint(x: 18, y: 18)).isLargeEnough)
    // Large as drawn, but almost all of it off the screen.
    #expect(!drag(from: CGPoint(x: 1915, y: 100), to: CGPoint(x: 2400, y: 500)).isLargeEnough)
}

/// The label is the image's size in pixels: points times the screen's scale,
/// fitted to `ImageLimits`.
@Test func theLabelIsThePixelSizeTheImageIsSentAt() {
    #expect(drag(from: CGPoint(x: 0, y: 0), to: CGPoint(x: 400, y: 300)).label == "400 × 300")
    let retina = drag(from: CGPoint(x: -1000, y: 100), to: CGPoint(x: -700, y: 200), on: twoX, scale: 2)
    #expect(retina.label == "600 × 200")
    #expect(retina.pixelSize == (600, 200))
    // 1,200 × 800 points at 2× is 2,400 × 1,600 pixels, sent at 1,920 × 1,280.
    let large = drag(from: CGPoint(x: -1440, y: 0), to: CGPoint(x: -240, y: 800), on: twoX, scale: 2)
    #expect(large.label == "1920 × 1280")
    #expect(max(large.pixelSize.width, large.pixelSize.height) <= ImageLimits.maxLongEdge)
}
