//  PlacementTests.swift — DESIGN §8 arithmetic, against synthetic screens.
//
//  PLAN M2 makes the coordinate work unit-tested with multi-display fixtures
//  because it is "invisible on a single display and badly wrong on a second
//  one". The same is true of the placement rules themselves, so they are tested
//  here, in M1, before a window ever uses them.

import CoreGraphics
import GlintCore
import Testing
@testable import GlintUI

// A 1440×900 main display with a 25 pt menu bar, and a second display to its
// left with a different scale factor — the case DESIGN §8.1 warns about.
private let mainScreen = ScreenGeometry(
    frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
    visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875),
    backingScaleFactor: 2
)

private let leftScreen = ScreenGeometry(
    frame: CGRect(x: -1920, y: -180, width: 1920, height: 1080),
    visibleFrame: CGRect(x: -1920, y: -180, width: 1920, height: 1055),
    backingScaleFactor: 1
)

private let screens = [mainScreen, leftScreen]
private let width = Tokens.Metric.popoverWidth
private let gap = Tokens.Metric.anchorGap
private let margin = Tokens.Metric.screenMargin

@Test func placesBelowTheAnchorByTheAnchorGap() {
    let anchor = CGRect(x: 600, y: 600, width: 200, height: 18)
    let placed = Placement.popover(anchor: anchor, contentHeight: 149, screens: screens, mainScreen: mainScreen)

    #expect(placed.edge == .below)
    #expect(placed.visibleRect.maxY == anchor.minY - gap)
    #expect(placed.visibleRect.width == width)
    // Horizontally centred on the anchor.
    #expect(abs(placed.visibleRect.midX - anchor.midX) < 0.001)
    #expect(placed.screen == mainScreen)
}

@Test func flipsAboveWhenItWouldNotFitBelow() {
    // 40 pt from the bottom of the visible frame: 149 pt cannot fit below.
    let anchor = CGRect(x: 600, y: 40, width: 200, height: 18)
    let placed = Placement.popover(anchor: anchor, contentHeight: 149, screens: screens, mainScreen: mainScreen)

    #expect(placed.edge == .above)
    #expect(placed.visibleRect.minY == anchor.maxY + gap)
    #expect(placed.visibleRect.maxY <= mainScreen.visibleFrame.maxY - margin)
}

@Test func clampsToTheLeadingAndTrailingMargins() {
    let atLeft = Placement.popover(
        anchor: CGRect(x: 0, y: 600, width: 10, height: 18),
        contentHeight: 149, screens: screens, mainScreen: mainScreen
    )
    #expect(atLeft.visibleRect.minX == mainScreen.visibleFrame.minX + margin)

    let atRight = Placement.popover(
        anchor: CGRect(x: 1430, y: 600, width: 10, height: 18),
        contentHeight: 149, screens: screens, mainScreen: mainScreen
    )
    #expect(atRight.visibleRect.maxX == mainScreen.visibleFrame.maxX - margin)
}

@Test func goesToASideWhenNeitherAboveNorBelowFits() {
    // A tall anchor in the middle of the screen leaves too little either way.
    let anchor = CGRect(x: 100, y: 200, width: 60, height: 500)
    let placed = Placement.popover(anchor: anchor, contentHeight: 600, screens: screens, mainScreen: mainScreen)

    #expect(placed.edge == .trailing)
    #expect(placed.visibleRect.minX == anchor.maxX + gap)
    #expect(placed.visibleRect.maxY <= mainScreen.visibleFrame.maxY - margin)
}

@Test func fallsBackToBelowAndLetsTheResultAreaShrink() {
    // No room on either side and none above or below: DESIGN §8.3 item 5.
    let anchor = CGRect(x: 40, y: 300, width: 1360, height: 400)
    let placed = Placement.popover(anchor: anchor, contentHeight: 700, screens: screens, mainScreen: mainScreen)

    #expect(placed.edge == .below)
    #expect(placed.isHeightConstrained)
    #expect(placed.visibleRect.minY >= mainScreen.visibleFrame.minY + margin - 0.001)
}

@Test func followsTheScreenThatContainsTheAnchor() {
    let anchor = CGRect(x: -1000, y: 500, width: 200, height: 18)
    let placed = Placement.popover(anchor: anchor, contentHeight: 149, screens: screens, mainScreen: mainScreen)

    #expect(placed.screen == leftScreen)
    #expect(placed.visibleRect.minX >= leftScreen.visibleFrame.minX + margin)
    #expect(placed.visibleRect.maxX <= leftScreen.visibleFrame.maxX - margin)
    // The panel never spans two displays (DESIGN §8.3 item 8).
    #expect(placed.visibleRect.maxX <= mainScreen.frame.minX)
}

@Test func theResultAreaCapIsHalfTheAnchorScreen() {
    let onMain = Placement.popover(
        anchor: CGRect(x: 600, y: 600, width: 10, height: 10),
        contentHeight: 149, screens: screens, mainScreen: mainScreen
    )
    let onLeft = Placement.popover(
        anchor: CGRect(x: -1000, y: 500, width: 10, height: 10),
        contentHeight: 149, screens: screens, mainScreen: mainScreen
    )
    #expect(onMain.resultAreaCap == 437.5)
    #expect(onLeft.resultAreaCap == 527.5)
}

@Test func growthKeepsThePinnedEdge() {
    let below = Placement.popover(
        anchor: CGRect(x: 600, y: 600, width: 200, height: 18),
        contentHeight: 149, screens: screens, mainScreen: mainScreen
    )
    let grown = Placement.resized(below, toHeight: 320)
    // Placed below: the top edge is pinned and the window grows downwards.
    #expect(grown.visibleRect.maxY == below.visibleRect.maxY)
    #expect(grown.visibleRect.height == 320)

    let above = Placement.popover(
        anchor: CGRect(x: 600, y: 40, width: 200, height: 18),
        contentHeight: 149, screens: screens, mainScreen: mainScreen
    )
    let grownUp = Placement.resized(above, toHeight: 320)
    // Flipped above: the bottom edge is pinned.
    #expect(grownUp.visibleRect.minY == above.visibleRect.minY)
    #expect(grownUp.visibleRect.height == 320)
}

@Test func growthStopsAtTheScreenMargin() {
    let below = Placement.popover(
        anchor: CGRect(x: 600, y: 400, width: 200, height: 18),
        contentHeight: 149, screens: screens, mainScreen: mainScreen
    )
    let grown = Placement.resized(below, toHeight: 2000)
    #expect(grown.visibleRect.minY >= mainScreen.visibleFrame.minY + margin - 0.001)
    #expect(grown.isHeightConstrained)
}

@Test func theWindowFrameIsTheVisibleRectPlusTheShadowMargin() {
    let visible = CGRect(x: 100, y: 200, width: width, height: 149)
    let frame = Placement.windowFrame(forVisibleRect: visible)

    #expect(frame.minX == visible.minX - Tokens.Metric.shadowMarginSide)
    #expect(frame.minY == visible.minY - Tokens.Metric.shadowMarginBottom)
    #expect(frame.maxY == visible.maxY + Tokens.Metric.shadowMarginTop)
    #expect(Placement.visibleRect(forWindowFrame: frame) == visible)
    // y +12 with blur 32 has to fit inside the margin (DESIGN §6.4).
    #expect(Tokens.Metric.shadowMarginBottom >= Tokens.Elevation.popover.yOffset + Tokens.Elevation.popover.blur / 2)
}

@Test func reclampingKeepsARecordedRectangleOnScreen() {
    let recorded = CGRect(x: 1300, y: -40, width: width, height: 300)
    let rect = Placement.reclamped(recorded, on: mainScreen)
    #expect(rect.minY >= mainScreen.visibleFrame.minY + margin)
    #expect(rect.maxX <= mainScreen.visibleFrame.maxX - margin)
}

// MARK: - Spark

@Test func theSparkSitsOffTheAnchorsTrailingBottomCorner() {
    let anchor = AnchorRect(rect: CGRect(x: 600, y: 600, width: 200, height: 18), source: .selectionBounds)
    let frame = Placement.spark(anchor: anchor, screens: screens, mainScreen: mainScreen)

    #expect(frame.width == Tokens.Metric.sparkWindowSide)
    #expect(frame.midX == anchor.rect.maxX + Tokens.Metric.sparkOffsetX)
    #expect(frame.midY == anchor.rect.minY - Tokens.Metric.sparkOffsetY)
}

@Test func theSparkUsesTheMousePointOffsetWhenThatIsTheAnchor() {
    let point = CGRect(x: 500, y: 500, width: 0, height: 0)
    let frame = Placement.spark(
        anchor: AnchorRect(rect: point, source: .mouseUpPoint), screens: screens, mainScreen: mainScreen
    )
    #expect(frame.midX == 500 + Tokens.Metric.sparkMousePointOffset)
    #expect(frame.midY == 500 - Tokens.Metric.sparkMousePointOffset)
}

@Test func theSparkMirrorsInRightToLeftLayouts() {
    let anchor = AnchorRect(rect: CGRect(x: 600, y: 600, width: 200, height: 18), source: .selectionBounds)
    let frame = Placement.spark(
        anchor: anchor, screens: screens, mainScreen: mainScreen, layoutDirection: .rightToLeft
    )
    #expect(frame.midX == anchor.rect.minX - Tokens.Metric.sparkOffsetX)
}

@Test func theSparkStaysInsideTheScreenMargins() {
    let anchor = AnchorRect(
        rect: CGRect(x: 1200, y: 600, width: 240, height: 18), source: .selectionBounds
    )
    let frame = Placement.spark(anchor: anchor, screens: screens, mainScreen: mainScreen)
    #expect(frame.maxX <= mainScreen.visibleFrame.maxX - margin)
    // Clamping would have put it over the selection, so it flipped to the
    // leading side instead of covering the user's text (DESIGN §3, §8.2).
    // The 32 pt window is a hit target; what must stay clear is the 18 pt glyph.
    let inset = (Tokens.Metric.sparkWindowSide - Tokens.Shape.sparkDiameter) / 2
    let glyph = frame.insetBy(dx: inset, dy: inset)
    #expect(glyph.maxX <= anchor.rect.minX)
}

// MARK: - The spark follows the anchor's trailing edge, so the anchor must be tight
//
// Owner report, M1 round 2: in Notes a full-line selection answers a rectangle
// spanning the whole text column, one line tall and empty past the last word,
// and the spark landed at the far right of it. Nothing here can tell text from
// empty space — `Placement` only knows the rectangle it is handed — so the fix
// is upstream, in the anchor chain (`GlintAccess.Geometry` and
// `SelectionReader.resolveAnchor`, which trims the rectangle to where the
// glyphs stop or falls back to the mouse-up point). These two tests pin the
// contract that makes that fix visible on screen.

@Test func theSparkTracksTheAnchorsTrailingEdgeAndNothingElse() {
    let column = CGRect(x: 60, y: 600, width: 700, height: 20)
    let trimmed = CGRect(x: 60, y: 600, width: 200, height: 20)

    let atColumnEdge = Placement.spark(
        anchor: AnchorRect(rect: column, source: .selectionBounds),
        screens: screens, mainScreen: mainScreen
    )
    let besideTheText = Placement.spark(
        anchor: AnchorRect(rect: trimmed, source: .selectionBounds),
        screens: screens, mainScreen: mainScreen
    )

    #expect(atColumnEdge.midX == 760 + Tokens.Metric.sparkOffsetX)
    #expect(besideTheText.midX == 260 + Tokens.Metric.sparkOffsetX)
    // The whole point of the upstream fix, in one number: 500 pt of empty space.
    #expect(atColumnEdge.midX - besideTheText.midX == 500)
    // Both sit on the same line, below it by the same offset.
    #expect(atColumnEdge.midY == besideTheText.midY)
}

/// The fallback the same report asked for by name — "in Slack the icon is
/// placed just below the mouse" — is the mouse-point branch, 8 pt down-trailing
/// of where the gesture ended rather than the selection-corner offsets.
@Test func aPointerAnchorPutsTheSparkJustBelowTheGestureThatMadeIt() {
    let mouseUp = CGPoint(x: 150, y: 610)
    let frame = Placement.spark(
        anchor: AnchorRect(rect: Geometry1x1(mouseUp), source: .mouseUpPoint),
        screens: screens, mainScreen: mainScreen
    )
    // `GlintAccess.Geometry.point(_:)` represents a point as a 1×1 rectangle, so
    // the trailing edge `Placement` offsets from is 1 pt past the pointer itself.
    #expect(frame.midX == mouseUp.x + 1 + Tokens.Metric.sparkMousePointOffset)
    #expect(frame.midY == mouseUp.y - Tokens.Metric.sparkMousePointOffset)
    // Below the pointer, never above it: the selection is what is above.
    #expect(frame.midY < mouseUp.y)
}

/// `GlintAccess.Geometry.point(_:)` in one line — GlintUI may not import
/// GlintAccess (ARCHITECTURE §2.1), and the shape of the rectangle the anchor
/// chain hands over is part of what these tests are checking.
private func Geometry1x1(_ point: CGPoint) -> CGRect {
    CGRect(x: point.x, y: point.y, width: 1, height: 1)
}

// MARK: - A display that goes away

/// A popover's whole geometry hangs off `placement.screen`: every height report
/// re-clamps against that screen's `visibleFrame`, and the x is carried over
/// rather than recomputed. Unplug the display and AppKit relocates the
/// *window*, leaving the *placement* describing somewhere that no longer
/// exists — after which the popover corrects itself toward a `visibleFrame`
/// whose origin is −1920, and never recovers, because every correction reads
/// the same stale screen.
@Test func aPlacementOnADisconnectedDisplayIsStale() {
    let external = ScreenGeometry(frame: CGRect(x: -1920, y: 0, width: 1920, height: 1080),
                                  visibleFrame: CGRect(x: -1920, y: 0, width: 1920, height: 1055),
                                  backingScaleFactor: 1)
    let built_in = ScreenGeometry(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                  visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875),
                                  backingScaleFactor: 2)
    let placed = PopoverPlacement(visibleRect: CGRect(x: -1800, y: 400, width: 380, height: 200),
                                  edge: .below, screen: external, requestedHeight: 200)

    #expect(Placement.isStale(placed, among: [built_in]))
    #expect(!Placement.isStale(placed, among: [built_in, external]))
}

/// The menu bar auto-hiding, or the Dock moving, changes `visibleFrame` without
/// any display going anywhere. Treating that as a disconnection would close the
/// popover under the user mid-answer, which is the opposite of the bug.
@Test func aVisibleFrameThatMerelyChangedIsNotStale() {
    let frame = CGRect(x: 0, y: 0, width: 1440, height: 900)
    let withMenuBar = ScreenGeometry(frame: frame,
                                     visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875),
                                     backingScaleFactor: 2)
    let fullScreen = ScreenGeometry(frame: frame, visibleFrame: frame, backingScaleFactor: 2)
    let placed = PopoverPlacement(visibleRect: CGRect(x: 100, y: 400, width: 380, height: 200),
                                  edge: .below, screen: withMenuBar, requestedHeight: 200)

    #expect(!Placement.isStale(placed, among: [fullScreen]))
}

/// A session flipped `.above` grows from its **bottom** edge, upward into the
/// room that made it flip in the first place. Re-showing it as `.below` pins
/// the top instead, so it grows *downward* into the gap it was flipped away
/// from — and `resized` clamps rather than overflowing, so the symptom is not a
/// popover off the screen. It is a popover that silently **cannot have the
/// height it asked for**: the Error state is taller than the Result it replaces
/// (DESIGN §6.5 adds the result area and its padding), and the row carrying the
/// one action the user has is what gets cut.
@Test func aFlippedPlacementGrowsUpwardsAndAMislabelledOneIsTruncated() {
    let screen = ScreenGeometry(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875),
                                backingScaleFactor: 2)
    // Near the bottom of the screen in AppKit's y-up coordinates, which is why
    // it was flipped above its anchor to begin with.
    let flipped = PopoverPlacement(visibleRect: CGRect(x: 100, y: 40, width: 380, height: 149),
                                   edge: .above, screen: screen, requestedHeight: 149)

    let grown = Placement.resized(flipped, toHeight: 260)
    #expect(grown.visibleRect.minY == flipped.visibleRect.minY, "the pinned bottom edge moved")
    #expect(grown.visibleRect.height == 260, "the flipped popover could not have the height it asked for")

    // The same rectangle labelled `.below` — which is what `reshow` did for
    // every session until the edge was carried through it.
    let mislabelled = PopoverPlacement(visibleRect: flipped.visibleRect, edge: .below,
                                       screen: screen, requestedHeight: 149)
    let truncated = Placement.resized(mislabelled, toHeight: 260)
    #expect(truncated.visibleRect.height < 260,
            "the regression this pins no longer reproduces — a mislabelled edge is now harmless")
    #expect(truncated.visibleRect.maxY == flipped.visibleRect.maxY, "it pinned the wrong edge")
}

/// The spark goes past the *end* of the selection, and in a right-to-left
/// interface that is its left edge.
///
/// The mirroring has always been implemented and was unreachable: `show` took a
/// `layoutDirection` with a left-to-right default and no call site ever passed
/// one, so `Placement.spark`'s mirrored branch could be measured in a test and
/// never run in the app. `SparkWindow.interfaceDirection()` is what connects it
/// to `NSApp`, and this is the arithmetic it feeds.
@Test func inARightToLeftInterfaceTheSparkSitsPastTheLeadingEdge() {
    let screen = ScreenGeometry(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875),
                                backingScaleFactor: 2)
    let anchor = AnchorRect(rect: CGRect(x: 600, y: 400, width: 200, height: 18),
                            source: .selectionBounds)

    let ltr = Placement.spark(anchor: anchor, screens: [screen], pointer: nil,
                              mainScreen: screen, layoutDirection: .leftToRight)
    let rtl = Placement.spark(anchor: anchor, screens: [screen], pointer: nil,
                              mainScreen: screen, layoutDirection: .rightToLeft)

    #expect(ltr.midX > anchor.rect.maxX, "the spark is not past the trailing edge")
    #expect(rtl.midX < anchor.rect.minX, "the spark is not past the leading edge")
    // Mirrored about the selection, not merely moved.
    #expect(abs((ltr.midX - anchor.rect.maxX) - (anchor.rect.minX - rtl.midX)) < 0.5)
}
