//  Screens.swift — the one place `NSScreen` is read.
//
//  `visibleFrame` is read at placement time and never cached (PLAN §4.8,
//  DESIGN §8.3), so these are functions, not stored values. Everything else in
//  the placement path works on `ScreenGeometry`, which is a value and can be
//  written by hand in a test.

import AppKit

public extension ScreenGeometry {
    init(_ screen: NSScreen) {
        self.init(
            frame: screen.frame,
            visibleFrame: screen.visibleFrame,
            backingScaleFactor: screen.backingScaleFactor
        )
    }

    /// Every attached display, read fresh.
    @MainActor
    static func all() -> [ScreenGeometry] {
        NSScreen.screens.map(ScreenGeometry.init)
    }

    @MainActor
    static func main() -> ScreenGeometry? {
        NSScreen.main.map(ScreenGeometry.init)
    }

    /// The screen a rectangle's centre is on, by the rules of DESIGN §8.3
    /// item 1.
    @MainActor
    static func containing(_ rect: CGRect, pointer: CGPoint? = NSEvent.mouseLocation) -> ScreenGeometry? {
        Placement.targetScreen(anchor: rect, screens: all(), pointer: pointer, mainScreen: main())
    }
}
