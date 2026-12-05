//  ObsidianText.swift — the companion's type, applied the one way (DESIGN §13).
//
//  The mockups state type as `size/line height`, a weight and a tracking:
//  `13/17`, `10 pt semibold, tracking .8, uppercase`. This modifier is how a
//  kit view says that, so the numbers come from `Tokens.Obsidian` and nowhere
//  else.
//
//  Uppercase is a rendering transform (D4): every string stays sentence case
//  in `Copy` and DESIGN §9, and a readout, a section label or the timeline
//  asks for `uppercase: true` here.

import SwiftUI

extension View {
    /// The system font at `size` and `weight`, `lineHeight` between baselines
    /// when given, `tracking` between letters, uppercase when asked.
    func obsidianType(
        _ size: CGFloat,
        _ weight: Font.Weight = .regular,
        lineHeight: CGFloat? = nil,
        tracking: CGFloat = 0,
        uppercase: Bool = false,
        tabular: Bool = false
    ) -> some View {
        font(tabular
            ? Tokens.Obsidian.font(size, weight).monospacedDigit()
            : Tokens.Obsidian.font(size, weight))
            .lineSpacing(lineHeight.map { Tokens.Obsidian.lineSpacing(size: size, lineHeight: $0) } ?? 0)
            .tracking(tracking)
            .textCase(uppercase ? .uppercase : nil)
    }
}
