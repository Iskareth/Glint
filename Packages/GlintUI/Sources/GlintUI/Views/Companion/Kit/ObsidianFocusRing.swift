//  ObsidianFocusRing.swift — the companion's focus ring (DESIGN §13, §10).
//
//  The popover's ring is `color.focus`, the system accent (DESIGN §6.3). On
//  Obsidian's glass the accent's default blue measures about 2.1:1 at the
//  bright end — under DESIGN §10's 3:1 floor for a focus indicator — so the
//  companion's ring is luminance: 2 pt of white 92 %, standing 2 pt clear of
//  the control's own shape, which `ObsidianContrastTests` holds at ≥ 3:1 on
//  every layer and over the white controls' glow in that gap. The gap is what
//  makes it a ring around the primary button or a switch that is on: drawn
//  against their white, it read only as the control grown by 2 pt. Focus is
//  always visible (DESIGN §10): every focusable kit control draws this and
//  turns the system's own effect off, so there is one ring.

import SwiftUI

/// Draws the ring around `shape` while `isFocused`.
struct ObsidianFocusRing<S: InsettableShape>: ViewModifier {
    let shape: S
    let isFocused: Bool

    func body(content: Content) -> some View {
        content.overlay {
            if isFocused {
                shape
                    .inset(by: -Tokens.Obsidian.Focus.outset)
                    .strokeBorder(Tokens.Obsidian.Focus.ink.whiteColor, lineWidth: Tokens.Obsidian.Focus.width)
                    .accessibilityHidden(true)
            }
        }
    }
}

/// A custom control that takes keyboard focus: focusable, its own ring, the
/// system's effect off.
struct ObsidianFocusable<S: InsettableShape>: ViewModifier {
    let shape: S
    @FocusState private var focused: Bool

    func body(content: Content) -> some View {
        content
            .focusable()
            .focused($focused)
            .focusEffectDisabled()
            .modifier(ObsidianFocusRing(shape: shape, isFocused: focused))
    }
}

extension View {
    func obsidianFocusRing(_ shape: some InsettableShape, isFocused: Bool) -> some View {
        modifier(ObsidianFocusRing(shape: shape, isFocused: isFocused))
    }

    func obsidianFocusable(_ shape: some InsettableShape) -> some View {
        modifier(ObsidianFocusable(shape: shape))
    }
}

extension Double {
    /// White at this alpha — how every Obsidian ink is drawn.
    var whiteColor: Color { ObsidianRGBA.white(self).color }
}
