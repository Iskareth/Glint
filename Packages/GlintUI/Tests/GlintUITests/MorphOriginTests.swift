//  MorphOriginTests.swift — the popover has one opening, and it always begins
//  where the user is looking (DESIGN §7.1).
//
//  The M1 design gate reported two different openings from the same gesture:
//  "sometimes it's just a fade in … sometimes it fades in from the left". Two of
//  the three causes were ordering inside `PopoverPanelController` and cannot be
//  put on screen by a test; the third is this arithmetic, and it is exactly the
//  kind that is invisible on one display and wrong on a second — so it is pure,
//  and it is pinned here against synthetic screens rather than looked at.
//
//  Every rectangle below is in AppKit screen points (y up) and every popover
//  rectangle is the **visible** rect, never the window frame (DESIGN §6.4).

import AppKit
import CoreGraphics
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

// The same two displays `PlacementTests` uses: a 1440×900 main display with a
// 25 pt menu bar, and a second one to its left, at a negative origin and a
// different scale factor.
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
private let promptHeight: CGFloat = 149

/// The whole composition the app runs: an anchor rectangle produces a spark
/// frame and a popover placement, and the opening's origin is taken from both.
private func opening(
    anchor: CGRect,
    source: BoundsSource = .selectionBounds,
    contentHeight: CGFloat = promptHeight
) -> (origin: UnitPoint, placed: PopoverPlacement, spark: CGRect) {
    let spark = Placement.spark(
        anchor: AnchorRect(rect: anchor, source: source),
        screens: screens,
        mainScreen: mainScreen
    )
    let placed = Placement.popover(
        anchor: anchor, contentHeight: contentHeight, screens: screens, mainScreen: mainScreen
    )
    let origin = MorphOrigin.anchor(
        sparkFrame: spark, visibleRect: placed.visibleRect, edge: placed.edge
    )
    return (origin, placed, spark)
}

// MARK: - With a spark: the opening begins at the spark

@Test func aPopoverBelowTheAnchorOpensFromItsTopEdgeOnTheSparkSide() {
    // A short selection in the middle of the screen: the popover fits below.
    let (origin, placed, spark) = opening(anchor: CGRect(x: 600, y: 600, width: 200, height: 18))

    #expect(placed.edge == .below)
    // The spark sits 4 pt below the anchor's bottom edge and the popover starts
    // 8 pt below it, so the spark's centre is above the panel: the opening
    // begins at the top edge, never mid-panel.
    #expect(origin.y == 0)
    // …and on the side the spark is on. The spark is offset from the anchor's
    // *trailing* corner (DESIGN §8.2), so the origin is past the middle.
    #expect(origin.x > 0.5)
    #expect(spark.midX > placed.visibleRect.midX)
}

@Test func aFullLineSelectionStillOpensFromTheTopTrailingCorner() {
    // The case the owner reported in Notes: a triple-click selects the whole
    // line, so the rectangle is far wider than the popover and the spark lands
    // well beyond its trailing edge. The origin clamps to the corner nearest
    // the spark — the opening never begins on the leading side.
    let (origin, placed, spark) = opening(anchor: CGRect(x: 300, y: 600, width: 800, height: 18))

    #expect(placed.edge == .below)
    #expect(spark.midX > placed.visibleRect.maxX)
    #expect(origin == UnitPoint(x: 1, y: 0))
}

@Test func aPopoverFlippedAboveTheAnchorOpensFromItsBottomEdge() {
    // 40 pt from the bottom of the visible frame: 149 pt cannot fit below, so
    // §8.3 flips it above and the spark is now *under* the panel. The origin
    // has to follow, or the opening grows away from the spark.
    let (origin, placed, spark) = opening(anchor: CGRect(x: 600, y: 40, width: 200, height: 18))

    #expect(placed.edge == .above)
    #expect(spark.midY < placed.visibleRect.minY)
    #expect(origin.y == 1)
    #expect(origin.x > 0.5)
}

@Test func aPopoverClampedAtTheLeadingMarginKeepsTheOriginOnTheSpark() {
    // A selection hard against the left of the screen: the popover cannot be
    // centred on it and is clamped to the 12 pt margin, so the spark is now
    // *inside* the panel horizontally rather than past its trailing edge. The
    // origin must be the real unit point, not a corner.
    let anchor = CGRect(x: 0, y: 600, width: 10, height: 18)
    let (origin, placed, spark) = opening(anchor: anchor)

    #expect(placed.visibleRect.minX == mainScreen.visibleFrame.minX + Tokens.Metric.screenMargin)
    #expect(origin.y == 0)
    #expect(origin.x > 0)
    #expect(origin.x < 1)
    // The unit point is the spark's own position in the panel, to the pixel.
    let expected = (spark.midX - placed.visibleRect.minX) / placed.visibleRect.width
    #expect(abs(origin.x - expected) < 0.0001)
}

@Test func aPopoverClampedAtTheTrailingMarginKeepsTheOriginOnTheSpark() {
    let anchor = CGRect(x: 1380, y: 600, width: 50, height: 18)
    let (origin, placed, _) = opening(anchor: anchor)

    #expect(placed.visibleRect.maxX
        == mainScreen.visibleFrame.maxX - Tokens.Metric.screenMargin)
    #expect(origin.y == 0)
    // The spark is clamped to the same margin, so it lands inside the panel.
    #expect(origin.x > 0.5)
    #expect(origin.x <= 1)
}

@Test func theOriginIsTheSameOnASecondDisplay() {
    // Both rectangles are in one screen space, so the origin is a difference
    // and must be translation-invariant. Getting this wrong is the bug
    // DESIGN §8.1 warns about: invisible on one display, badly wrong on two.
    let onMain = CGRect(x: 600, y: 600, width: 200, height: 18)
    // The same geometry, moved onto the display at x = −1920, y = −180.
    let onSecond = CGRect(x: 600 - 1920, y: 600 - 180, width: 200, height: 18)

    let main = opening(anchor: onMain)
    let second = opening(anchor: onSecond)

    #expect(second.placed.screen == leftScreen)
    #expect(second.placed.edge == main.placed.edge)
    #expect(abs(second.origin.x - main.origin.x) < 0.0001)
    #expect(abs(second.origin.y - main.origin.y) < 0.0001)
}

@Test func theOriginNeverLeavesThePanel() {
    // A `scaleEffect` about a point outside the view translates it by
    // (1 − scale) × distance, so an unclamped origin would turn the 0.92 open
    // scale into a slide across the user's text. Swept over the screen, in and
    // out of every clamp and the flip.
    for x in stride(from: CGFloat(-200), through: 1600, by: 97) {
        for y in stride(from: CGFloat(-100), through: 1000, by: 89) {
            for width in [CGFloat(1), 40, 200, 800, 1600] {
                let (origin, _, _) = opening(anchor: CGRect(x: x, y: y, width: width, height: 18))
                #expect(origin.x >= 0 && origin.x <= 1, "x out of range at \(x), \(y), width \(width)" as Comment)
                #expect(origin.y >= 0 && origin.y <= 1, "y out of range at \(x), \(y), width \(width)" as Comment)
            }
        }
    }
}

@Test func aMouseUpAnchorOpensFromTheSparkToo() {
    // The gesture-only path anchors on the mouse-up point, a 1×1 rectangle, and
    // the spark goes 8 pt down-trailing of it (DESIGN §8.2). The popover is
    // centred on the same point, so the spark is just past its middle — a
    // different origin from a selection rectangle, and still the spark's.
    let point = CGRect(x: 700, y: 600, width: 1, height: 1)
    let (origin, placed, spark) = opening(anchor: point, source: .mouseUpPoint)

    #expect(placed.edge == .below)
    #expect(origin.y == 0)
    let expected = (spark.midX - placed.visibleRect.minX) / placed.visibleRect.width
    #expect(abs(origin.x - expected) < 0.0001)
    #expect(origin.x > 0.5)
}

// MARK: - Without a spark: one deliberate opening

@Test func withNoSparkTheOpeningBeginsAtTheEdgeFacingTheSelection() {
    // DESIGN §7.1's hotkey row names the placement rectangle's top-centre,
    // which is the edge facing the anchor for the preferred placement. It is
    // the *near* edge that matters, so the other three placements mirror it
    // rather than all opening from the top.
    let rect = CGRect(x: 600, y: 400, width: 380, height: 149)
    #expect(MorphOrigin.anchor(sparkFrame: nil, visibleRect: rect, edge: .below) == .top)
    #expect(MorphOrigin.anchor(sparkFrame: nil, visibleRect: rect, edge: .above) == .bottom)
    #expect(MorphOrigin.anchor(sparkFrame: nil, visibleRect: rect, edge: .trailing) == .leading)
    #expect(MorphOrigin.anchor(sparkFrame: nil, visibleRect: rect, edge: .leading) == .trailing)
}

@Test func theHotkeyPathOpensFromTheTopWhenThePopoverIsBelowTheSelection() {
    // The whole path, as `Coordinator.beginFromHotkey` runs it: no spark was
    // ever shown, so `morphingFrom` is nil.
    let placed = Placement.popover(
        anchor: CGRect(x: 600, y: 600, width: 200, height: 18),
        contentHeight: promptHeight, screens: screens, mainScreen: mainScreen
    )
    #expect(placed.edge == .below)
    #expect(MorphOrigin.anchor(sparkFrame: nil, visibleRect: placed.visibleRect, edge: placed.edge)
        == .top)
}

@Test func aSparkFrameThatWasNeverPlacedFallsBackToTheNoSparkOpening() {
    // A zero frame is a plausible-looking rectangle at the bottom-left corner
    // of the primary display. Used as an origin it resolves to `.bottomLeading`
    // — an opening that grows up and to the right out of a corner of the panel,
    // which is exactly what "it fades in from the left" looks like. It is not a
    // spark, so it does not get to be one.
    let rect = CGRect(x: 600, y: 400, width: 380, height: 149)
    #expect(MorphOrigin.anchor(sparkFrame: .zero, visibleRect: rect, edge: .below) == .top)
    #expect(MorphOrigin.anchor(
        sparkFrame: CGRect(x: 10, y: 10, width: 0, height: 32), visibleRect: rect, edge: .below
    ) == .top)
    #expect(MorphOrigin.anchor(sparkFrame: .zero, visibleRect: rect, edge: .above) == .bottom)
}

@Test func adegeneratePlacementDoesNotDivideByZero() {
    let spark = CGRect(x: 600, y: 600, width: 32, height: 32)
    #expect(MorphOrigin.anchor(sparkFrame: spark, visibleRect: .zero, edge: .below) == .top)
    #expect(MorphOrigin.anchor(
        sparkFrame: spark,
        visibleRect: CGRect(x: 600, y: 400, width: 380, height: 0),
        edge: .above
    ) == .bottom)
}

// MARK: - The opening is driven from the controller, not from `onAppear`

@Test func bothHalvesOfTheOpeningShareOneTiming() {
    // DESIGN §7.1: the spark's fade and the panel's scale "both start on the
    // same frame". The window's alpha and the panel's scale are two owners of
    // one opening, so they must also end on one — `fadeIn()` takes the number
    // and `PopoverChrome` takes the curve, and both come from here.
    // M10a: Spotlight's 130 ms open (decision 308), both halves.
    #expect(Tokens.Motion.openingDuration(reduceMotion: false) == Tokens.Motion.Spotlight.openDuration)
    #expect(Tokens.Motion.openingDuration(reduceMotion: true) == Tokens.Motion.quickDuration)
    // Reduce Motion keeps the animation and drops the scale — §7.1's substitute
    // is a 120 ms cross-fade "at final size and position", not no animation.
    #expect(Tokens.Motion.scale(Tokens.Motion.panelAppearScale, reduceMotion: true) == 1)
    #expect(Tokens.Motion.scale(Tokens.Motion.panelAppearScale, reduceMotion: false)
        == Tokens.Motion.panelAppearScale)
}

@MainActor
@Test func theChromeRendersAtBothEndsOfTheOpening() {
    // `PopoverChrome` reads its scale from `PopoverOpenState`, so both frames
    // of the opening are reachable without a window — which is the point: an
    // `onAppear`-driven `@State` flag could not be rendered at its start value
    // at all, and could not be observed to animate either.
    let state = PopoverOpenState()
    #expect(!state.opened)
    #expect(state.origin == .top)

    let model = PopoverFixtures.model(for: .prompt)
    let chrome = PopoverChrome(
        model: model,
        router: PopoverKeyRouter(model: model),
        open: state,
        onHeightChange: { _ in }
    )
    let renderer = ImageRenderer(content: chrome)
    renderer.scale = 2
    #expect(renderer.nsImage != nil, "the opening's start frame did not render")

    state.origin = UnitPoint(x: 1, y: 0)
    state.opened = true
    let opened = ImageRenderer(content: chrome)
    opened.scale = 2
    #expect(opened.nsImage != nil, "the opening's end frame did not render")
}

// MARK: - The opening's transform (DESIGN §7.1)

/// `[x y 1] · M`, the convention `ProjectionTransform` stores its affine part
/// in. Written out rather than taken from an API so the test does not agree
/// with the code by using the same one.
private func mapped(_ point: CGPoint, through transform: ProjectionTransform) -> CGPoint {
    CGPoint(
        x: point.x * transform.m11 + point.y * transform.m21 + transform.m31,
        y: point.x * transform.m12 + point.y * transform.m22 + transform.m32
    )
}

private let panelSize = CGSize(width: Tokens.Metric.popoverWidth, height: promptHeight)

@Test func theOpeningTransformIsTheIdentityWhenItHasFinished() {
    // The end frame of every opening, and the *whole* of it under Reduce
    // Motion, where `Motion.scale` returns 1 at both ends.
    for anchor in [UnitPoint.top, .bottom, .leading, .trailing, UnitPoint(x: 1, y: 0)] {
        let transform = OpeningTransform(scale: 1, anchor: anchor).effectValue(size: panelSize)
        #expect(transform.isIdentity, "scale 1 about \(anchor) was not the identity" as Comment)
    }
}

@Test func theOpeningTransformHoldsItsAnchorStill() {
    // The point the popover grows out of is the one point on the panel that
    // does not move — that is what "grows from the spark" means.
    let scale = Tokens.Motion.panelAppearScale
    for unitX in stride(from: CGFloat(0), through: 1, by: 0.25) {
        for unitY in stride(from: CGFloat(0), through: 1, by: 0.25) {
            let anchor = UnitPoint(x: unitX, y: unitY)
            let transform = OpeningTransform(scale: scale, anchor: anchor).effectValue(size: panelSize)
            let fixed = CGPoint(x: unitX * panelSize.width, y: unitY * panelSize.height)
            let moved = mapped(fixed, through: transform)
            #expect(abs(moved.x - fixed.x) < 0.0001, "the anchor moved in x at \(anchor)" as Comment)
            #expect(abs(moved.y - fixed.y) < 0.0001, "the anchor moved in y at \(anchor)" as Comment)
        }
    }
}

@Test func theOpeningTransformScalesAboutTheAnchor() {
    // Everything else moves towards the anchor by exactly (1 − scale) of its
    // distance from it: a scale, not a translation with a scale in it.
    let scale = Tokens.Motion.panelAppearScale
    let anchor = UnitPoint(x: 1, y: 0) // the full-line-selection corner
    let transform = OpeningTransform(scale: scale, anchor: anchor).effectValue(size: panelSize)
    let origin = mapped(.zero, through: transform)
    #expect(abs(origin.x - panelSize.width * (1 - scale)) < 0.0001)
    #expect(abs(origin.y) < 0.0001)

    let farCorner = CGPoint(x: 0, y: panelSize.height)
    let moved = mapped(farCorner, through: transform)
    #expect(abs(moved.y - panelSize.height * scale) < 0.0001)
}

@Test func theOpeningTransformNeverTravelsFurtherThanTheClampAllows() {
    // `MorphOrigin` clamps the origin into the panel so the opening cannot
    // slide across the user's text; this is the other half of that claim, in
    // points. A clamped anchor bounds each axis by `(1 − scale) × that side` —
    // (1 − 0.92) × 380 = 30.4 pt horizontally on a prompt-sized popover — and
    // an *unclamped* one would not: that is the ~70 pt slide the M1 gate saw on
    // a full-line selection, where the spark sits some 2.4 panel-widths out.
    // M10a: from 105 %, so the travel is |1 − scale| — 5 % of a side.
    let scale = Tokens.Motion.panelAppearScale
    let capX = abs(1 - scale) * panelSize.width
    let capY = abs(1 - scale) * panelSize.height
    let corners = [CGPoint.zero,
                   CGPoint(x: panelSize.width, y: 0),
                   CGPoint(x: 0, y: panelSize.height),
                   CGPoint(x: panelSize.width, y: panelSize.height)]
    for unitX in stride(from: CGFloat(0), through: 1, by: 0.1) {
        for unitY in stride(from: CGFloat(0), through: 1, by: 0.1) {
            let transform = OpeningTransform(scale: scale, anchor: UnitPoint(x: unitX, y: unitY))
                .effectValue(size: panelSize)
            for point in corners {
                let moved = mapped(point, through: transform)
                #expect(abs(moved.x - point.x) <= capX + 0.0001,
                        "a corner travelled \(abs(moved.x - point.x)) pt in x at \(unitX), \(unitY)" as Comment)
                #expect(abs(moved.y - point.y) <= capY + 0.0001,
                        "a corner travelled \(abs(moved.y - point.y)) pt in y at \(unitX), \(unitY)" as Comment)
            }
        }
    }

    // The bound is tight, and it is the number the clamp's comment quotes: the
    // spark past the trailing edge, which is the case the owner reported.
    let clamped = OpeningTransform(scale: scale, anchor: UnitPoint(x: 1, y: 0))
        .effectValue(size: panelSize)
    // From 105 % the corner moves out, away from the anchor: the distance
    // is the bound.
    #expect(abs(abs(mapped(.zero, through: clamped).x) - capX) < 0.0001)

    // Unclamped — the origin `MorphOrigin` would return without `clampedUnit` —
    // the same opening translates the panel more than twice as far.
    let unclamped = OpeningTransform(scale: scale, anchor: UnitPoint(x: 2.4, y: 0))
        .effectValue(size: panelSize)
    #expect(abs(mapped(.zero, through: unclamped).x) > 2 * capX)
}

@Test func onlyTheScaleOfTheOpeningIsAnimatable() {
    // The load-bearing property: `updateMorphOrigin` re-takes the anchor while
    // the opening is armed, and `PopoverChrome` attaches a spring to this
    // modifier. If the anchor were animatable data — as `scaleEffect`'s is —
    // that assignment would interpolate the anchor, and a scale about a
    // travelling point translates the panel. A second opening, sliding.
    var effect = OpeningTransform(scale: Tokens.Motion.panelAppearScale, anchor: .top)
    #expect(effect.animatableData == Tokens.Motion.panelAppearScale)

    effect.anchor = UnitPoint(x: 1, y: 0)
    #expect(effect.animatableData == Tokens.Motion.panelAppearScale,
            "the anchor reached the animatable data")

    effect.animatableData = 1
    #expect(effect.scale == 1)
    #expect(effect.anchor == UnitPoint(x: 1, y: 0), "animating the scale moved the anchor")
}

// MARK: - The panel is never ordered in opaque

@MainActor
@Test func armingAWindowLeavesItTransparentBeforeItIsOrderedIn() {
    // `orderFrontRegardless()` and `makeKey()` are synchronous window-server
    // calls: a panel ordered in at alpha 1 and snapped to 0 afterwards can
    // reach the compositor for one frame at `panelAppearScale`, fully opaque.
    // Nothing here is shown — the window is never ordered front.
    let window = NSWindow(
        contentRect: CGRect(x: 0, y: 0, width: 10, height: 10),
        styleMask: [.borderless], backing: .buffered, defer: false
    )
    window.alphaValue = 1
    WindowFade.arm(window)
    #expect(window.alphaValue == 0, "the window was armed opaque")
    // The spark's path still resets to 1: it has no fade in of its own.
    WindowFade.reset(window)
    #expect(window.alphaValue == 1)
}

@MainActor
@Test func theOpeningNeverChangesWhatThePopoverMeasures() {
    // The opening is a transform, not a layout: the panel controller springs
    // its window frame towards the height `PopoverView` reports, and if the
    // opening's start frame changed that number the window would be placed on
    // 92 % of the popover — and then grow into the real one, which is a second
    // opening. A `GeometryEffect` cannot alter the layout it is applied to;
    // this is that claim, measured at both ends of the opening.
    for state in [PopoverFixtures.Scenario.prompt, .streaming, .result, .errorLimit, .excludedApp] {
        let model = PopoverFixtures.model(for: state)
        let bare = NSHostingView(rootView: PopoverView(
            model: model, router: PopoverKeyRouter(model: model)
        )).fittingSize

        for opened in [false, true] {
            let open = PopoverOpenState()
            open.origin = UnitPoint(x: 1, y: 0)
            open.opened = opened
            let chrome = NSHostingView(rootView: PopoverChrome(
                model: model,
                router: PopoverKeyRouter(model: model),
                open: open,
                onHeightChange: { _ in }
            )).fittingSize
            #expect(abs(chrome.height - bare.height) < 0.5,
                    "\(state) measured \(chrome.height) pt opened=\(opened), not \(bare.height)" as Comment)
            #expect(abs(chrome.width - bare.width) < 0.5,
                    "\(state) measured \(chrome.width) pt wide opened=\(opened)" as Comment)
        }
    }
}
