//  TokenTests.swift — the invariants of DESIGN §6, so a token cannot drift.
//
//  Two kinds of check:
//
//    · the values DESIGN §6 states outright (380 pt, 16 pt, 44/22, 18 pt, the
//      spring, the gradient stops);
//    · the *derived* heights of §6.5, which the document marks "verify against
//      measured metrics in M1, tolerance ±1 pt". Verified here as arithmetic;
//      the rendered measurement is step 10 of the §11 review.

import AppKit
import CoreGraphics
import SwiftUI
import Testing
@testable import GlintUI

@Test func popoverGeometryMatchesDesign() {
    #expect(Tokens.Metric.popoverWidth == 380)
    #expect(Tokens.Metric.popoverInset == 14)
    #expect(Tokens.Metric.contentWidth == 352)
    #expect(Tokens.Shape.popoverRadius == 16)
}

@Test func theCapsuleGrowsInTwentyPointStepsToThreeLines() {
    #expect(Tokens.Metric.capsuleHeight(lines: 1) == 44)
    #expect(Tokens.Metric.capsuleHeight(lines: 2) == 64)
    #expect(Tokens.Metric.capsuleHeight(lines: 3) == 84)
    // Beyond three lines the field scrolls internally: the capsule stops.
    #expect(Tokens.Metric.capsuleHeight(lines: 9) == Tokens.Shape.capsuleMaxHeight)
    // The radius is unchanged at every height.
    #expect(Tokens.Shape.capsuleRadius == 22)
}

@Test func chipWidthIsTheTitleWidthOrTheMinimum() {
    #expect(Tokens.Metric.chipWidth(titleWidth: 10) == Tokens.Metric.chipMinWidth)
    #expect(Tokens.Metric.chipWidth(titleWidth: 60) == 60 + 2 * Tokens.Metric.chipPadH)
    #expect(Tokens.Shape.chipHeight == 22)
    #expect(Tokens.Shape.chipRadius == 11)
}

@Test func theSparkIsATwentyFourPointPlateInAThirtySixPointWindow() {
    #expect(Tokens.Shape.sparkDiameter == 24)
    #expect(Tokens.Metric.sparkWindowSide == 36)
    // `elevation.spark` has to fit the 6 pt margin that leaves (DESIGN §6.4),
    // and so does the hit tolerance — a click the window cannot receive is not
    // a tolerance.
    let reach = Tokens.Elevation.spark.yOffset + Tokens.Elevation.spark.blur
    let margin = (Tokens.Metric.sparkWindowSide - Tokens.Shape.sparkDiameter) / 2
    #expect(reach <= margin)
    #expect(Tokens.Metric.sparkHitTolerance <= margin)
}

@Test func hairlineIsOnePixel() {
    #expect(Tokens.Shape.hairline(backingScaleFactor: 2) == 0.5)
    #expect(Tokens.Shape.hairline(backingScaleFactor: 1) == 1)
    // A nonsense scale factor must not produce a zero-width stroke.
    #expect(Tokens.Shape.hairline(backingScaleFactor: 0) == 1)
}

@Test func theSpringIsTheOneSpring() {
    #expect(Tokens.Motion.springDuration == 0.32)
    #expect(Tokens.Motion.springBounce == 0.18)
    // bounce = 1 − dampingFraction, and DESIGN §7 states 0.82.
    #expect(abs(Tokens.Motion.springDampingFraction - 0.82) < 0.0001)
}

@Test func motionDurationsMatchDesign() {
    #expect(Tokens.Motion.fadeDuration == 0.16)
    #expect(Tokens.Motion.chunkDuration == 0.12)
    #expect(Tokens.Motion.quickDuration == 0.12)
    #expect(Tokens.Motion.pressDuration == 0.10)
    #expect(Tokens.Motion.sparkDwell == 0.3)
    #expect(Tokens.Motion.sparkDwellTolerance == 2)
    #expect(Tokens.Motion.sparkAutoDismiss == 3)
    #expect(Tokens.Motion.noticeAutoDismiss == 2.5)
    #expect(Tokens.Motion.shimmerPeriod == 1.6)
    #expect(Tokens.Motion.noDeltaTimeout == 20)
}

@Test func reduceMotionRemovesMotionButKeepsFades() {
    // Every substitute in DESIGN §7.1: springs and scales go, fades stay.
    #expect(Tokens.Motion.appear(reduceMotion: true) == nil)
    #expect(Tokens.Motion.appear(reduceMotion: false) != nil)
    #expect(Tokens.Motion.chunk(reduceMotion: true) == nil)
    #expect(Tokens.Motion.press(reduceMotion: true) == nil)
    #expect(Tokens.Motion.fade(reduceMotion: true) != nil)
    #expect(Tokens.Motion.quick(reduceMotion: true) != nil)
    #expect(Tokens.Motion.scale(0.6, reduceMotion: true) == 1)
    #expect(Tokens.Motion.scale(0.6, reduceMotion: false) == 0.6)
}


/// M10a: strictly monochrome. The focus ring is luminance with a gap (the
/// companion's), the warning carries no colour of its own, and the text
/// selection is a grey wash — none of them the system accent or a hue
/// (`SignatureBudgetGrepTests.noHueAnywhereInGlintUI` holds the sources).
/// Replaces `theSignatureGradientHasTheDocumentedStops`, retired with the
/// gradient. Mutations: `focus` back to `controlAccentColor`; the ring inset
/// again.
@MainActor
@Test func theFocusRingWarningAndSelectionAreMonochrome() throws {
    for appearance in [NSAppearance.Name.aqua, .darkAqua, .accessibilityHighContrastAqua,
                       .accessibilityHighContrastDarkAqua]
    {
        let resolved = try #require(NSAppearance(named: appearance))
        for (name, colour) in [("focus", Tokens.Palette.nsFocus), ("selection", Tokens.Palette.nsTextSelection)] {
            var rgb: NSColor?
            resolved.performAsCurrentDrawingAppearance { rgb = colour.usingColorSpace(.sRGB) }
            let c = try #require(rgb, "\(name) did not resolve in \(appearance.rawValue)")
            #expect(abs(c.redComponent - c.greenComponent) < 0.001 && abs(c.greenComponent - c.blueComponent) < 0.001,
                    "\(name) has a hue in \(appearance.rawValue)")
        }
    }
    #expect(Tokens.Shape.focusRingWidth == 2 && Tokens.Shape.focusRingGap == 2)
    #expect(Tokens.Shape.focusRingOutset == 4, "the ring stands outside the control, past a 2 pt gap")
    #expect(Tokens.Shape.focusRingWidth == Tokens.Obsidian.Focus.width
        && Tokens.Shape.focusRingGap == Tokens.Obsidian.Focus.gap, "the popover's ring is the companion's")
}

@Test func shadowMarginClearsTheShadow() {
    #expect(Tokens.Metric.shadowMarginSide == 36)
    #expect(Tokens.Metric.shadowMarginTop == 36)
    #expect(Tokens.Metric.shadowMarginBottom == 48)
    #expect(Tokens.Elevation.popover.yOffset == 12)
    #expect(Tokens.Elevation.popover.blur == 32)
    #expect(Tokens.Elevation.popover.lightAlpha == 0.18)
    #expect(Tokens.Elevation.popover.darkAlpha == 0.42)
}

// MARK: - The derived heights of DESIGN §6.5

private func expectHeight(_ rows: PopoverLayout.Rows, _ documented: CGFloat, _ label: String) {
    let height = PopoverLayout.height(of: rows)
    #expect(abs(height - documented) <= 1, "\(label): \(height) vs documented \(documented)")
}

/// DESIGN §6.5's derived table as M10a rewrites it (decisions 314–319): the
/// bare bar, the bar with a notice above it, the notice surface, the card
/// layout, and the card the bar grows into, before the first word and with a
/// one-line error.
@Test func derivedPopoverHeightsMatchTheDocumentedTable() {
    expectHeight(PopoverLayout.bar(), 48, "The bare bar")
    expectHeight(PopoverLayout.noSelection(), 94, "No selection: the notice above the bar")
    expectHeight(PopoverLayout.noticeSurface(), 40, "Notice surface")
    expectHeight(PopoverLayout.card(), 74, "Card layout")
    // The conversation keeps the focus ring's 4 pt of room above and below
    // inside its scroll view (`ScrolledRowRing`).
    expectHeight(PopoverLayout.streamingThinking(), 140, "The card, before the first word")
    expectHeight(PopoverLayout.errorWithoutResult(), 216, "The card, a one-line error, no answer, its corner")
}

@Test func aThreeLineCapsuleAddsFortyPoints() {
    var rows = PopoverLayout.bar()
    let single = PopoverLayout.height(of: rows)
    rows.capsuleLines = 3
    #expect(PopoverLayout.height(of: rows) - single == 40)
}

/// Decision 61: the field grows to three lines in the card too, and the
/// arithmetic adds those 40 pt rather than leaving the answer to give them
/// up.
@Test func aThreeLineFollowUpCapsuleAddsFortyPoints() {
    var rows = PopoverLayout.streamingThinking()
    let single = PopoverLayout.height(of: rows)
    rows.followUpCapsuleLines = 3
    #expect(PopoverLayout.height(of: rows) - single == 40)
    // Clamped like the bar: past three lines the field scrolls.
    rows.followUpCapsuleLines = 7
    #expect(PopoverLayout.height(of: rows) - single == 40)
}

/// The card's own rows against DESIGN §6.5 (M10a): the `YOU` line is 20 pt,
/// `Thinking…` 6 + 16 under it, and the field the bar carried down sits 2 pt
/// under the footer, 48 pt tall — where a card with no field ends 10 pt
/// under its footer. Before M10a this held the sent prompt's 6 + 20 and the
/// capsule's 10 + 44 below the body.
@Test func theSentPromptRowAndTheFollowUpCapsuleCostWhatTheTableSays() {
    var rows = PopoverLayout.streamingThinking()
    let full = PopoverLayout.height(of: rows)
    rows.statusLine = false
    let statusLine: CGFloat = 6 + 16
    #expect(full - PopoverLayout.height(of: rows) == statusLine)
    rows.followUpCapsuleLines = 0
    let fieldBelowTheCard: CGFloat = 2 + 48 - 10
    #expect(full - PopoverLayout.height(of: rows) == statusLine + fieldBelowTheCard)
    // The `YOU` line is always the latest exchange's first row.
    #expect(ConversationViewRules.youRowHeight(.standard) == 20)
}

@Test func aTwoLineErrorAddsTwentyPointsAndNoMore() {
    var rows = PopoverLayout.errorWithoutResult()
    let oneLine = PopoverLayout.height(of: rows)
    rows.errorSentenceLines = 2
    let twoLines = PopoverLayout.height(of: rows)
    #expect(twoLines - oneLine == 20)
    // Beyond two lines the sentence truncates; the row does not keep growing.
    rows.errorSentenceLines = 5
    #expect(PopoverLayout.height(of: rows) == twoLines)
}

@Test func atMostFiveChipsAreKeyed() {
    #expect(Tokens.Metric.maxVisibleChips == 5)
    #expect(KeyMap.chipIndex(for: "1") == 0)
    #expect(KeyMap.chipIndex(for: "5") == 4)
    #expect(KeyMap.chipIndex(for: "6") == nil)
    #expect(KeyMap.chipIndex(for: "a") == nil)
}

// MARK: - The menu-bar image (DESIGN §1)

@MainActor
@Test func theMenuBarImageExistsInAllThreeStatesAndStaysATemplate() {
    for state in [MenuBarIcon.State.normal, .paused, .needsAttention] {
        let image = MenuBarIcon.image(state)
        #expect(image != nil, "\(state) produced no image")
        // Template, so the system tints it for light, dark and menu-highlight —
        // which is also why the attention state is a dot's shape, not a colour.
        #expect(image?.isTemplate == true)
        #expect((image?.size.width ?? 0) > 0)
    }
    #expect(MenuBarIcon.pausedOpacity == 0.4)
    #expect(Tokens.Metric.menuBarDot == 5)
}

@MainActor
@Test func badgeFillIsStillNotAnSFSymbol() {
    // The measurement DESIGN §1 rests on. If a future macOS adds the symbol
    // this fails, and the composed image can be reconsidered.
    #expect(NSImage(systemSymbolName: "badge.fill", accessibilityDescription: nil) == nil)
    // The symbols the design does use all resolve.
    for name in ["sparkle", "text.quote", "pencil.line", "square.and.pencil",
                 "lock.fill", "exclamationmark.circle.fill"] {
        #expect(NSImage(systemSymbolName: name, accessibilityDescription: nil) != nil, "\(name) missing")
    }
}

// MARK: - The thinking shimmer (DESIGN §7.1)

@Test func theShimmerPhaseLoopsOncePerPeriod() {
    // The bug this replaces: a phase animated 0 → 1 and turned into
    // `sin(phase · 2π)` animates a brightness from 0 to −2.4e-16 and repeats
    // that forever, so nothing moves. The phase is now read from a clock, and
    // what matters is that it advances and wraps.
    let start = Date(timeIntervalSinceReferenceDate: 0)
    #expect(SparkGlyph.phase(at: start) == 0)
    #expect(abs(SparkGlyph.phase(at: start.addingTimeInterval(Tokens.Motion.shimmerPeriod / 2)) - 0.5) < 0.0001)
    // One whole period later it is back where it began — a real loop.
    #expect(SparkGlyph.phase(at: start.addingTimeInterval(Tokens.Motion.shimmerPeriod)) < 0.0001)
    // And it keeps moving, rather than settling at an endpoint.
    let quarter = SparkGlyph.phase(at: start.addingTimeInterval(Tokens.Motion.shimmerPeriod * 5.25))
    #expect(abs(quarter - 0.25) < 0.0001)
}

@Test func theShimmerHighlightSweepsAcrossTheGlyph() {
    // A sweep, not a uniform brightness change (DESIGN §7.1): the band's centre
    // travels from before the leading edge to past the trailing one, and the
    // stops stay ordered at every phase so the gradient is always valid.
    var centres: [CGFloat] = []
    for step in 0 ... 20 {
        let stops = SparkGlyph.sweepStops(phase: Double(step) / 20)
        #expect(stops.count == 3)
        #expect(stops[0].location <= stops[1].location)
        #expect(stops[1].location <= stops[2].location)
        centres.append(stops[1].location)
    }
    #expect(centres.first == 0)
    #expect(centres.last == 1)
    // Strictly travelling, never parked.
    #expect(zip(centres, centres.dropFirst()).allSatisfy { $0 <= $1 })
    #expect(centres.contains { $0 > 0.4 && $0 < 0.6 })
    #expect(Tokens.Motion.shimmerAmplitude == 0.08)
}

@Test func theStructuralCrossFadesGoUnderReduceMotion() {
    // DESIGN §7.1's substitutes: "No fades; chips removed, capsule and window
    // set to their new heights on the same frame" and "No cross-fade".
    // `quick(reduceMotion:)` deliberately ignores its argument because it also
    // serves hover, so it is the wrong function for those three rows.
    #expect(Tokens.Motion.crossFade(reduceMotion: true) == nil)
    #expect(Tokens.Motion.crossFade(reduceMotion: false) != nil)
    #expect(Tokens.Motion.quick(reduceMotion: true) != nil)
    #expect(Tokens.Motion.pressScale == 0.97)
    // The spark's morph exit is faster than its auto-fade (DESIGN §7.1).
    #expect(Tokens.Motion.morphSparkFadeDuration == 0.12)
    #expect(Tokens.Motion.morphSparkFadeDuration < Tokens.Motion.fadeDuration)
    #expect(Tokens.Motion.shimmerStartDelay == 0.15)
}

@MainActor
@Test func thePromptFieldIsSizedFromItsFontNotFromTheCapsule() {
    // The field is sized to the text it lays out, so the HStack's centre
    // alignment puts that text on the capsule's centre line; the 8 pt glyph
    // gap (`metric.capsule.glyphGap`, DESIGN §6.5) is horizontal only.
    let lineHeight = Tokens.Typography.AppKitFont.promptLineHeight
    #expect(lineHeight > 0)
    #expect(lineHeight < Tokens.Shape.capsuleHeight)
    // Three lines of text still fit inside the 84 pt three-line capsule.
    #expect(CGFloat(Tokens.Metric.maxCapsuleLines) * lineHeight < Tokens.Shape.capsuleMaxHeight)
    #expect(Tokens.Metric.maxCapsuleLines == 3)
}
