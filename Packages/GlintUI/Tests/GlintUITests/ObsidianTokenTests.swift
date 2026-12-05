//  ObsidianTokenTests.swift — every value of DESIGN §13's token table, as the
//  code states it.
//
//  The literals below are transcribed from DESIGN §13 (and the mockups it was
//  measured from), so a token that drifts from the document goes red here; the
//  last test reads the document itself and checks that each group is still a
//  row of its table, so the two cannot quietly part.

import AppKit
import Foundation
import SwiftUI
import Testing
@testable import GlintUI

private typealias O = Tokens.Obsidian

/// The ink `role` takes on `layer` on the glass, as the views draw it. Where
/// the table states a control's ink that a role carries (the picker's label,
/// the readouts), the role is what is pinned: a component token that no view
/// read would pass here while the screen showed something else.
private func drawn(_ role: ObsidianInk, on layer: ObsidianLayer) -> Double {
    ObsidianSurface.inkLevel(role, on: layer, design: DesignContext(reduceMotion: false, opaqueChrome: false, dark: true))
        .alpha
}

@Test func theWindowIsFixedDarkAndFitsTheSmallestScreen() {
    #expect(O.Window.size == CGSize(width: 860, height: 620))
    // A 1280×800 screen, less the tallest menu bar and a Dock. The content runs
    // under the titlebar, so this is the whole window's height too.
    #expect(O.Window.size.width <= 1280)
    #expect(O.Window.size.height <= 800 - 37 - 70, "the window does not fit a 1280×800 screen")
    #expect(O.Window.topHighlight == .white(0.16))
    #expect(O.Window.hairline == .white(0.10))
    #expect(O.Window.isMovableByWindowBackground == false)
}

@Test func theBaseIsHudWindowGlassUnderTheSmoke() {
    #expect(O.Base.material == .hudWindow)
    #expect(O.Base.blending == .behindWindow)
    #expect(O.Base.state == .active)
    #expect(O.Base.smoke == ObsidianRGBA(red: 11.0 / 255, green: 11.0 / 255, blue: 16.0 / 255, alpha: 0.62))
}

@Test func theRailMatchesDesign() {
    #expect(O.Rail.width == 208)
    #expect(O.Rail.fill == .black(0.20))
    #expect(O.Rail.hairline == .white(0.10))
    #expect(O.Rail.titleOrigin == CGPoint(x: 24, y: 48))
    #expect(O.Rail.titleSize == 10)
    #expect(O.Rail.titleTracking == 0.8)
    #expect(O.Rail.rowsTop == 68)
    #expect(O.Rail.rowInset == 12)
    #expect(O.Rail.width - 2 * O.Rail.rowInset == 184, "rows span x 12–196")
    #expect(O.Rail.rowHeight == 30)
    #expect(O.Rail.rowGap == 2)
    #expect(O.Rail.rowRadius == 6)
    #expect(O.Rail.rowPadding == 12)
    #expect(O.Rail.glyphSize == 14)
    #expect(O.Rail.glyphGap == 10)
    #expect(O.Rail.labelSize == 13)
    #expect(O.Rail.selectedFill == .white(0.06))
    #expect(O.Rail.selectedFade == .white(0.08))
    #expect(O.Rail.selectedFadeEnd == 0.85)
    #expect(O.Rail.lightBarSize == CGSize(width: 2, height: 16))
    #expect(O.Rail.lightBarTop == 7)
    #expect(O.Rail.lightBar == .white(0.92))
    #expect(O.Rail.lightBarGlow == .white(0.55))
    #expect(O.Rail.lightBarGlowRadius == 8)
    #expect(O.Rail.separator == .white(0.08))
    #expect(O.Rail.separatorMargin == 8)
    #expect(O.Rail.separatorInset == 12)
    #expect(O.Rail.footerLeading == 24)
    #expect(O.Rail.footerBottom == 18)
}

@Test func theContentColumnMatchesDesign() {
    #expect(O.Content.x == 232)
    #expect(O.Content.width == 604)
    #expect(O.Content.x + O.Content.width == O.Window.size.width - 24, "the column ends 24 pt from the window's edge")
    #expect(O.Content.titleSize == 22)
    #expect(O.Content.titleTracking == -0.2)
    #expect(O.Content.titleTop == 36)
    #expect(O.Content.bodyTop == 84)
    #expect(O.ScrollColumn.fadeLength == 36)
    #expect(O.ScrollColumn.minimumGutter >= 15, "a legacy scroller is 15 pt wide")
    #expect(O.Window.size.width - O.Content.x - O.Content.width >= O.ScrollColumn.minimumGutter,
            "Settings leaves a scroller no room beside its column")
    #expect((O.Window.size.width - O.Onboarding.contentWidth) / 2 >= O.ScrollColumn.minimumGutter,
            "onboarding leaves a scroller no room beside its column")
    #expect(O.Onboarding.contentTop == 48)
    #expect(O.Onboarding.contentHeight == 500)
    #expect(O.Onboarding.contentWidth == 600)
    // The column's foot stands clear of the timeline's bar.
    let timelineTop = O.Window.size.height - O.Timeline.bottom - O.Timeline.labelLineHeight
        - O.Timeline.barToLabel - O.Timeline.barHeight
    #expect(O.Onboarding.contentTop + O.Onboarding.contentHeight <= timelineTop - 24)
    #expect(O.Rhythm.section == 28 && O.Rhythm.group == 16 && O.Rhythm.line == 8)
}

@Test func sectionsAndPanelsMatchDesign() {
    #expect(O.Section.labelSize == 10)
    #expect(O.Section.labelTracking == 0.8)
    #expect(O.Section.labelToPanel == 8)
    #expect(O.Section.spacing == O.Rhythm.section)
    #expect(O.Panel.radius == 10)
    #expect(O.Panel.fill == .white(0.04))
    #expect(O.Panel.border == .white(0.10))
    #expect(O.Panel.rim == .white(0.14))
    #expect(O.Panel.rowMinHeight == 52)
    #expect(O.Panel.rowMinHeightWithDetail == 60)
    #expect(O.Panel.padding == 16)
    #expect(O.Panel.verticalPadding == 10)
    // A one-line row with a detail line is held at its minimum, not grown by
    // the padding: 17 + 15 + 2 × 10 = 52 < 60.
    #expect(O.Panel.titleLineHeight + O.Panel.detailLineHeight + 2 * O.Panel.verticalPadding
        <= O.Panel.rowMinHeightWithDetail)
    #expect(O.Panel.separator == .white(0.08))
    #expect(O.Panel.separatorInset == 16)
    #expect(O.Panel.titleSize == 13 && O.Panel.titleLineHeight == 17)
    #expect(O.Panel.detailSize == 11 && O.Panel.detailLineHeight == 15)
}

@Test func theInksMatchDesignWithD40sRaises() {
    #expect(O.Ink.primary == 0.95)
    #expect(O.Ink.row == 0.92)
    #expect(O.Ink.strong == 0.86)
    #expect(O.Ink.readout == 0.66) // section labels .58 → .66, D40
    #expect(O.Ink.detailOnPanel == 0.70) // .62 → .70, D40
    #expect(O.Ink.lineUnderPanel == 0.66) // .62 → .66, D40
    #expect(O.Ink.sidebar == 0.70)
    #expect(O.Ink.disabled == 0.30)
    #expect(O.Ink.onLight == .hex(0x0B0B10))
    #expect(O.Record.inkOnPanel == 0.70) // .66 → .70, D40
    #expect(O.Timeline.upcomingLabel == 0.66) // .62 → .66, D40
}

@Test func theControlsMatchDesign() {
    #expect(O.Switch.size == CGSize(width: 36, height: 20))
    #expect(O.Switch.radius == 10)
    #expect(O.Switch.knob == 16)
    #expect(O.Switch.onFill == .white(0.90))
    #expect(O.Switch.onGlow == .white(0.12) && O.Switch.onGlowRadius == 10)
    #expect(O.Switch.onKnob == .hex(0x0B0B10) && O.Switch.onKnobX == 18)
    #expect(O.Switch.offBorder == .white(0.25))
    #expect(O.Switch.offKnob == .white(0.55) && O.Switch.offKnobX == 2)

    #expect(O.Segmented.trackHeight == 26)
    #expect(O.Segmented.trackPadding == 2)
    #expect(O.Segmented.trackRadius == 8)
    #expect(O.Segmented.trackBorder == .white(0.12))
    #expect(O.Segmented.segmentHeight == 22)
    #expect(O.Segmented.segmentRadius == 6)
    #expect(O.Segmented.segmentPadding == 10)
    #expect(O.Segmented.labelSize == 10 && O.Segmented.labelTracking == 0.6)
    #expect(O.Segmented.selectedFill == .white(0.90))
    #expect(drawn(.control, on: .panel) == 0.70) // the other segments

    #expect(O.Picker.height == 28)
    #expect(O.Picker.radius == 7)
    #expect(O.Picker.fill == .black(0.25))
    #expect(O.Picker.border == .white(0.12))
    #expect(O.Picker.labelSize == 12 && drawn(.strong, on: .control) == 0.86)
    #expect(drawn(.chevron, on: .control) == 0.62)

    #expect(O.Keycap.height == 22)
    #expect(O.Keycap.minWidth == 22)
    #expect(O.Keycap.padding == 5)
    #expect(O.Keycap.radius == 5)
    #expect(O.Keycap.fill == .white(0.06))
    #expect(O.Keycap.border == .white(0.14))
    #expect(O.Keycap.innerTop == .white(0.10))
    #expect(O.Keycap.size == 12)
    #expect(O.Keycap.ink == .white(1))

    #expect(O.Record.height == 28)
    #expect(O.Record.radius == 7)
    #expect(O.Record.border == .white(0.26))
    #expect(O.Record.labelSize == 10 && O.Record.labelTracking == 0.8)

    #expect(O.Slider.trackHeight == 4 && O.Slider.trackRadius == 2)
    #expect(O.Slider.track == .white(0.14))
    #expect(O.Slider.fill == .white(0.90))
    #expect(O.Slider.knob == 16)
    #expect(O.Slider.knobFill == .white(0.92))
    #expect(O.Slider.knobRing == .black(0.40) && O.Slider.knobRingWidth == 1)
    #expect(O.Slider.readoutSize == 12 && drawn(.strong, on: .panel) == 0.86)

    #expect(O.WarningLine.size == 11 && O.WarningLine.lineHeight == 15)
    #expect(drawn(.detail, on: .base) == 0.66) // the sentence, under a panel
    #expect(O.WarningLine.glyphSize == 12 && drawn(.glyph, on: .base) == 0.80)
    #expect(O.WarningLine.linkSize == 11 && O.WarningLine.linkInk == 0.92)
    #expect(O.WarningLine.underline == .white(0.30))
}

@Test func thePrimaryButtonIsLuminanceOnly() {
    #expect(O.PrimaryButton.size == CGSize(width: 168, height: 32))
    #expect(O.ButtonShape.radius == 8, "one corner for the labelled buttons")
    #expect(O.PrimaryButton.radius == O.ButtonShape.radius && O.SecondaryButton.radius == O.ButtonShape.radius)
    #expect(O.ButtonShape.radius < O.SecondaryButton.height / 2 - 4, "a corner this big reads as a capsule")
    #expect(O.PrimaryButton.fillTop == .white(0.96))
    #expect(O.PrimaryButton.fillBottom == .hex(0xE4E4EA, alpha: 0.92))
    #expect(O.PrimaryButton.ink == .hex(0x0B0B10))
    #expect(O.PrimaryButton.labelSize == 13)
    #expect(O.PrimaryButton.innerTop == .white(1))
    #expect(O.PrimaryButton.outerRing == .black(0.40))
    #expect(O.PrimaryButton.glow == .white(0.10) && O.PrimaryButton.glowRadius == 18)
    #expect(O.PrimaryButton.shadow == .black(0.45))
    #expect(O.PrimaryButton.shadowY == 6 && O.PrimaryButton.shadowBlur == 16)
    #expect(O.PrimaryButton.returnGlyphOpacity == 0.55)
    // D42: no hue in the fill — each stop's channels differ by at most the
    // `#E4E4EA` cast, which is a grey's.
    for stop in [O.PrimaryButton.fillTop, O.PrimaryButton.fillBottom] {
        let chroma = max(stop.red, stop.green, stop.blue) - min(stop.red, stop.green, stop.blue)
        #expect(chroma < 0.03, "a fill stop carries a hue: \(stop)")
    }
}

@Test func theWelcomeMatchesDesign() {
    #expect(O.Welcome.badgeSide == 64)
    #expect(O.Welcome.innerRingDiameter == 148 && O.Welcome.innerRing == .white(0.06))
    #expect(O.Welcome.outerRingDiameter == 208 && O.Welcome.outerRing == .white(0.03))
    #expect(O.Welcome.bloomDiameter == 260 && O.Welcome.bloom == .white(0.07))
    #expect(O.Welcome.sideTickSize == CGSize(width: 9, height: 1) && O.Welcome.sideTick == .white(0.20))
    #expect(O.Welcome.badgeSide / 2 + O.Welcome.sideTickGap + O.Welcome.sideTickSize.width / 2
        == O.Welcome.innerRingDiameter / 2, "the ticks left the inner ring's radius")
    #expect(O.Welcome.titleSize == 30 && O.Welcome.titleLineHeight == 36)
    #expect(O.Welcome.titleTracking == -0.5)
    #expect(O.Welcome.titleGap == 20)
    #expect(O.Welcome.lineSize == 15 && O.Welcome.lineLineHeight == 21 && O.Welcome.lineGap == 8)
    #expect(O.Welcome.pointsGap == 32 && O.Welcome.pointGap == 28)
    #expect(O.Welcome.pointGlyphSize == 22)
    #expect(O.Welcome.pointTitleSize == 14 && O.Welcome.pointDetailSize == 12)
    #expect(O.Welcome.privacyGap == 24)
    #expect(O.Welcome.privacySize == 12 && O.Welcome.privacyLineHeight == 17)
    #expect(O.Welcome.bodySize == 13 && O.Welcome.bodyLineHeight == 19)
    #expect(O.Readout.size == 10.5 && O.Readout.lineHeight == 14)
    #expect(O.Readout.tracking == 1.2)
    #expect(drawn(.readout, on: .base) == 0.66 && drawn(.readout, on: .panel) == 0.70)
    #expect(O.Readout.dot == 6)
    #expect(O.Readout.dotLit == .white(0.92))
    #expect(O.Readout.dotRing == 0.66)
    #expect(drawn(.ring, on: .base) == 0.66 && drawn(.ring, on: .panel) == 0.66)
    #expect(O.Readout.itemGap == 24)
}

@Test func theTimelineTicksAndOpaqueBranchMatchDesign() {
    #expect(O.Timeline.bottom == 24)
    #expect(O.Timeline.gap == 18)
    #expect(O.Timeline.labelSize == 9.5 && O.Timeline.labelLineHeight == 12)
    #expect(O.Timeline.labelTracking == 0.7)
    #expect(O.Timeline.barHeight == 2 && O.Timeline.barRadius == 1)
    #expect(O.Timeline.barToLabel == 6)
    #expect(O.Timeline.currentBar == .white(0.92) && O.Timeline.currentLabel == 0.95)
    #expect(O.Timeline.currentGlow == .white(0.50) && O.Timeline.currentGlowRadius == 6)
    #expect(O.Timeline.doneBar == .white(0.40) && O.Timeline.doneLabel == 0.80)
    #expect(O.Timeline.upcomingBar == .white(0.14))

    #expect(O.Ticks.length == 8)
    #expect(O.Ticks.inset == 16)
    #expect(O.Ticks.ink == .white(0.18))

    #expect(O.Opaque.root == .hex(0x141414))
    #expect(O.Opaque.panel == .hex(0x1E1E1E))
    #expect(O.Opaque.hairline == .white(0.32))

    #expect(O.Focus.ink == 0.92 && O.Focus.width == 2)
    #expect(O.Focus.gap == 2, "the focus ring no longer stands clear of its control")
    #expect(O.Focus.outset == O.Focus.gap + O.Focus.width)
}

/// The surfaces read the table: a fill is the tokens it names, and the
/// opaque branch replaces the glass on every layer.
@Test func theSurfacesAreBuiltFromTheTable() {
    let glass = DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)
    let opaque = DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)
    #expect(ObsidianSurface.fill(.base, glass)
        == ObsidianFill(material: .hudWindow, tint: O.Base.smoke, border: O.Window.hairline, rim: O.Window.topHighlight))
    #expect(ObsidianSurface.fill(.rail, glass) == ObsidianFill(tint: O.Rail.fill, border: O.Rail.hairline))
    #expect(ObsidianSurface.fill(.panel, glass)
        == ObsidianFill(tint: O.Panel.fill, border: O.Panel.border, rim: O.Panel.rim))
    #expect(ObsidianSurface.fill(.hero, glass).tint == O.Welcome.bloom)
    for layer in ObsidianLayer.allCases {
        let fill = ObsidianSurface.fill(layer, opaque)
        #expect(fill.opaque != nil, "\(layer) is not opaque under opaque chrome")
        #expect(fill.material == nil && fill.tint == nil && fill.rim == nil)
    }
    #expect(ObsidianSurface.fill(.panel, opaque).opaque == O.Opaque.panel)
    #expect(ObsidianSurface.hairlineWidth(opaque) == 1)
}

/// The rules between rows are hairlines too: white 8 % on the glass, and
/// under opaque chrome the opaque hairline, white 32 % at 1 pt (DESIGN §13.7).
@Test func theSeparatorsTakeTheOpaqueHairline() {
    let glass = DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)
    let opaque = DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)
    #expect(ObsidianSurface.separator(on: .panel, design: glass) == O.Panel.separator)
    #expect(ObsidianSurface.separator(on: .rail, design: glass) == O.Rail.separator)
    for layer in [ObsidianLayer.panel, .rail] {
        #expect(ObsidianSurface.separator(on: layer, design: opaque) == O.Opaque.hairline,
                "the \(layer)'s separator stays at white 8 % under opaque chrome")
    }
}

@Test func designThirteenHoldsEveryTokenGroup() throws {
    let design = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/DESIGN.md")
    let text = try String(contentsOf: design, encoding: .utf8)
    let start = try #require(text.range(of: "## 13. The companion window (Obsidian)"), "DESIGN §13 is missing")
    let section = text[start.upperBound...]
    for group in ["Window", "Base", "Rail", "Content", "Section", "Panel", "Ink", "Switch", "Segmented",
                  "Picker", "Keycap", "Record", "Slider", "Warning line", "Primary button", "Welcome",
                  "Timeline", "Ticks", "Opaque", "Focus", "Scroll column", "Rhythm"]
    {
        #expect(section.contains("| `\(group)` |"), "DESIGN §13's table has no `\(group)` row")
    }
    #expect(section.contains("208"), "DESIGN §13 does not state the rail's width")
}
