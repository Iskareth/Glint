//  OffscreenGlass.swift — lets an off-screen render draw what is inside the
//  macOS 26 glass.
//
//  The companion window's rail and panels take `glassEffect` from macOS 26
//  (`obsidianLayerGlass`). Measured on macOS 27 (26B131, 2026-11-16): until
//  the process has laid out an `NSHostingView` inside a window,
//  `ImageRenderer` draws **nothing** inside a glass effect. An `ObsidianPanel`
//  holding one row came back as its border alone, 0 lit pixels against 2,174
//  under opaque chrome; after one hosting view had been laid out in a window,
//  never shown, it drew the glass as a dark tint with the row on it, 2,167.
//  So every glass render in a test run drew or did not depending on whether
//  some earlier test had happened to host a view in a window: the
//  companion's render tests passed in the full suite and failed run alone,
//  and `GlintUIDemo --render`'s `ImageRenderer` pictures had empty panels.
//
//  `warmUp()` does that once, first: a borderless window far off any
//  display, transparent, never ordered front, holding a glass view, laid out
//  and closed. Before macOS 26 there is no glass, and it does nothing. Only
//  off-screen renders need it — the app's own windows are real windows.
//
//  It does not help `cacheDisplay`: a hosting view in a window that holds a
//  tinted glass over a `Rectangle` — the rail — snapshots almost wholly
//  transparent on macOS 27, its backdrop included, warm or not (measured the
//  same day), so the demo's shell renders of Settings and onboarding come out
//  blank there.

import AppKit
import SwiftUI

@MainActor
public enum OffscreenGlass {
    private static var isWarm = false

    /// Makes later off-screen renders draw the inside of a glass effect.
    /// Idempotent; does nothing before macOS 26.
    public static func warmUp() {
        guard !isWarm else { return }
        isWarm = true
        guard #available(macOS 26, *) else { return }
        let window = NSWindow(
            contentRect: CGRect(x: -10_000, y: -10_000, width: 40, height: 40),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        window.isReleasedWhenClosed = false
        window.alphaValue = 0
        let hosting = NSHostingView(rootView: Color.clear.frame(width: 40, height: 40)
            .glassEffect(.regular, in: Rectangle()))
        window.contentView?.addSubview(hosting)
        window.layoutIfNeeded()
        hosting.layoutSubtreeIfNeeded()
        hosting.displayIfNeeded()
        window.close()
    }
}
