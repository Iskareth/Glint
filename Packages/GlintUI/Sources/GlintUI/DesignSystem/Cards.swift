//  Cards.swift — card B's values and the monochrome warning (M10a lane C;
//  DESIGN decisions 330–338; the motion study's card B and its `.fbtn`).
//
//  Values, so the tests hold them and a view only draws them:
//
//    · `CardInk` — the glass inks by name (`GlassDarkening.primaryInk`,
//      `.secondaryInk`), which every card line draws in;
//    · `WarningMark` — **a warning is its ⚠︎ glyph and its weight, never a
//      colour** (DESIGN decision 303): `exclamationmark.triangle.fill`,
//      semibold, in the body text's ink;
//    · `ApproveShimmer` — the one white button and the light across its word:
//      a sweep left to right every `approveShimmerPeriod`, the band's place a
//      function of time; under Reduce Motion a still sheen
//      (`Tokens.Motion.Loop.approveShimmer`'s substitute, D4). Every colour a
//      grey (`SignatureBudgetGrepTests.noHueAnywhereInGlintUI`).

import AppKit
import SwiftUI

/// The two inks card B draws its words in, by the seam's name.
enum CardInk {
    static var primary: Color { Tokens.Palette.glassPrimaryInk }
    static var secondary: Color { Tokens.Palette.glassSecondaryInk }
    static var nsPrimary: NSColor { Tokens.Palette.nsGlassPrimaryInk }

    /// The rule card B hangs on: the quiet ink while it asks, fainter once
    /// it has folded.
    static var rule: Color { Tokens.Palette.glassSecondaryInk }
    static var foldedRule: Color { Tokens.Palette.glassSecondaryInk.opacity(0.45) }
}

extension Color {
    /// A glass ink as SwiftUI draws it.
    init(glass ink: GlassRGBA) {
        self.init(.sRGB, red: ink.red, green: ink.green, blue: ink.blue, opacity: ink.alpha)
    }
}

extension NSColor {
    /// A glass ink as AppKit draws it — the editors' text.
    convenience init(glass ink: GlassRGBA) {
        self.init(srgbRed: ink.red, green: ink.green, blue: ink.blue, alpha: ink.alpha)
    }
}

/// The monochrome warning: its glyph and its weight.
public enum WarningMark {
    /// ⚠︎ — every warning in the popover: the error row, the act card's lines
    /// to read, a step that may have happened, the memory card's warning.
    public static let symbol = "exclamationmark.triangle.fill"
    /// The glyph's weight: heavier than a note's, so it reads as a warning
    /// without a hue.
    public static let weight: NSFont.Weight = .semibold

    /// The weight a row glyph is drawn and measured at: the warning's for the
    /// warning glyph, regular for any other (`PopoverLayout.rowGlyphWidth`).
    public static func weight(for symbolName: String) -> NSFont.Weight {
        symbolName == symbol ? weight : .regular
    }

    static func swiftUIWeight(for symbolName: String) -> Font.Weight {
        symbolName == symbol ? .semibold : .regular
    }
}

/// A row's glyph, as the error row and the act card draw it: the warning in
/// the body ink at its weight, any other in the quiet ink.
struct RowGlyph: View {
    let symbolName: String
    /// The ink of a glyph that is not the warning.
    var quietInk: Color = Tokens.Palette.textSecondary
    /// The ink of the warning.
    var warningInk: Color = Tokens.Palette.warning

    var body: some View {
        Image(systemName: symbolName)
            .font(.system(size: Tokens.Metric.rowGlyphSize, weight: WarningMark.swiftUIWeight(for: symbolName)))
            .foregroundStyle(symbolName == WarningMark.symbol ? warningInk : quietInk)
            .accessibilityHidden(true)
    }
}

// MARK: - Approve

/// The one white button, and the light across its word (the study's `.fbtn`).
enum ApproveShimmer {
    /// The button's fill: white, a touch below, so its hover can brighten.
    static let fill = GlassRGBA.hex(0xF2F2F2)
    static let fillHover = GlassRGBA.hex(0xFFFFFF)
    static let fillPressed = GlassRGBA.hex(0xDEDEDE)
    /// Its word: near-black.
    static let ink = GlassRGBA.hex(0x161616)
    /// The key hint after the word, `⌘⏎`.
    static let keyInk = GlassRGBA.hex(0x6E6E6E)
    /// The light's edge and centre as it passes through the word.
    static let bandEdge = GlassRGBA.hex(0x8F8F8F)
    static let bandCentre = GlassRGBA.hex(0xDADADA)
    /// Under Reduce Motion, the still sheen's centre: dark enough that every
    /// letter keeps the word's contrast (`theStillSheenKeepsTheWordReadable`).
    static let stillCentre = GlassRGBA.hex(0x3A3A3A)

    /// How far the band reaches either side of its centre, in widths of the
    /// word: the study's gradient, 260 % wide, light from 38 % to 62 %.
    static let halfWidth = 0.312
    static let shoulder = 0.078
    /// Where the centre starts and ends a sweep, in widths of the word: from
    /// before the leading edge to past the trailing one (the study's
    /// background-position 100 % → −60 %).
    static let from = -0.3
    static let to = 2.26

    /// The band's centre across the word `elapsed` seconds after the card was
    /// drawn, or nil while no light is on it: before the delay, and between
    /// sweeps. Left to right, eased in and out.
    static func centre(elapsed: TimeInterval) -> Double? {
        let spot = Tokens.Motion.Spotlight.self
        let since = elapsed - spot.approveShimmerDelay
        guard since >= 0 else { return nil }
        let period = spot.approveShimmerPeriod
        let within = since - (since / period).rounded(.down) * period
        let sweep = period * spot.approveShimmerSweepFraction
        guard within < sweep else { return nil }
        let progress = within / sweep
        let eased = progress * progress * (3 - 2 * progress)
        return from + (to - from) * eased
    }

    /// The band's mask stops for a centre, in the word's own 0…1, ascending.
    static func bandStops(centre: Double) -> [(location: Double, opacity: Double)] {
        let raw: [(Double, Double)] = [
            (centre - halfWidth, 0), (centre - shoulder, 0.6), (centre, 1), (centre + shoulder, 0.6),
            (centre + halfWidth, 0),
        ]
        return raw.map { (min(1, max(0, $0.0)), $0.1) }
    }

    /// Whether the light moves: not under Reduce Motion, not on a button that
    /// takes no press, not while the panel is off screen
    /// (`Tokens.Motion.Loop.approveShimmer`).
    static func isMoving(reduceMotion: Bool, isEnabled: Bool, onScreen: Bool) -> Bool {
        Tokens.Motion.Loop.approveShimmer.period(reduceMotion: reduceMotion) != nil && isEnabled && onScreen
    }
}
