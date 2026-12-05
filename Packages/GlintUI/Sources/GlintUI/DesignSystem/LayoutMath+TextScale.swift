//  LayoutMath+TextScale.swift — Glint's own text size, as layout arithmetic
//  (M10a's seam; Settings › Appearance, ⌘−/⌘+/⌘0; DESIGN decision 306).
//
//  The popover's type and the rows that hold a line of it grow and shrink
//  together by one factor, 80 % to 160 % (`TextScale` [Core]). Lane P applies
//  it to the fonts and to `PopoverLayout`'s rows; this is the one function
//  they go through, so a row and the text in it can never be scaled apart —
//  the "request follows the grant" class `PopoverGrowthTests` pins. Widths
//  that are not text (the popover's 380 pt, the insets, the hairline, the
//  glyph targets) do not scale; the panel's height grows with its rows.

import AppKit
import GlintCore

public extension PopoverLayout {
    /// `points` at `scale`, on the whole-point grid: a font size or a row
    /// height that holds text. 100 % gives `points` back exactly, so a
    /// session at the default lays out to the point as before M10a.
    static func scaled(_ points: CGFloat, by scale: TextScale) -> CGFloat {
        guard scale != .standard else { return points }
        return (points * CGFloat(scale.factor)).rounded()
    }

    /// A row's height at `scale`, rounded **up**, so the scaled line always
    /// fits the row that holds it.
    static func scaledRow(_ points: CGFloat, by scale: TextScale) -> CGFloat {
        guard scale != .standard else { return points }
        return (points * CGFloat(scale.factor)).rounded(.up)
    }

    /// An AppKit font at `scale`: the same face and weight, its point size
    /// scaled (`scaled(_:by:)`).
    static func scaledFont(_ font: NSFont, by scale: TextScale) -> NSFont {
        guard scale != .standard else { return font }
        return NSFont(descriptor: font.fontDescriptor, size: scaled(font.pointSize, by: scale)) ?? font
    }
}
