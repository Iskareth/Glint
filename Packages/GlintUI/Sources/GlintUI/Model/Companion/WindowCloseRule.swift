//  WindowCloseRule.swift — whether closing one of Glint's windows hands focus
//  back by hiding the app (DESIGN §3; the M6a review's blocking finding).
//
//  Glint has no Dock icon, so when its last window closes it must give focus
//  back — `NSApp.hide` — rather than sit active with nothing on screen. But
//  `NSApp.hide` orders out **every** window of the app, and since M6a the
//  companion window opens the Screenshots window (onboarding's `Set up
//  screenshots…`, Privacy's `Set up…`) and the Inspector (Advanced) from
//  inside itself. A close that always hid took the window still in use with
//  it — the onboarding window vanished mid-step when the Screenshots window
//  closed — and the next spark or popover, shown with
//  `orderFrontRegardless`, unhid the app and brought it back unasked.
//
//  So the app hides only when no other window of its own that the user works
//  in stays open: ordered in, titled, and below the status bar's level. That
//  leaves out the status item's own window (untitled, at the status bar's
//  level), the spark, the popover and the capture overlay (borderless panels
//  at the status bar's level or above) — counted, they would keep Glint
//  active with nothing of its own showing. A window on another Space still
//  counts: hiding would take it away too. (`canBecomeMain` is not asked:
//  AppKit answers it from the window's own ordering, which says no more than
//  `isVisible` does for a titled window.)
//
//  `CompanionWindowController`, `ScreenshotSetupWindowController` and
//  `InspectorWindowController` [App] ask this in their `windowWillClose` —
//  the Inspector too: once closing Settings left it open, it was often the
//  last window to close, and with no rule there Glint stayed active with
//  nothing on screen. Nothing in the product hides the app past it
//  (`CompanionGrepTests.aCloseHidesOnlyTheLastWindow`).

import AppKit

public enum WindowCloseRule {
    /// What the rule reads of one of the app's windows.
    public struct Window: Equatable, Sendable {
        /// Ordered in — on this Space or another; false once closed or
        /// miniaturised.
        public var isVisible: Bool
        public var isTitled: Bool
        /// `NSWindow.Level.rawValue`.
        public var level: Int

        public init(isVisible: Bool, isTitled: Bool, level: Int) {
            self.isVisible = isVisible
            self.isTitled = isTitled
            self.level = level
        }

        /// As AppKit answers for `window` now.
        @MainActor
        public init(_ window: NSWindow) {
            self.init(isVisible: window.isVisible, isTitled: window.styleMask.contains(.titled),
                      level: window.level.rawValue)
        }
    }

    /// Whether `window` is one the user works in that stays on screen.
    public static func keepsTheAppShown(_ window: Window) -> Bool {
        window.isVisible && window.isTitled && window.level < NSWindow.Level.statusBar.rawValue
    }

    /// Whether closing a window leaves none that keeps the app shown, among
    /// `others` — the app's windows but the one closing.
    public static func hidesApp(others: [Window]) -> Bool {
        !others.contains(where: keepsTheAppShown)
    }

    /// The same, from the app's windows. `closing` is left out by identity:
    /// inside `windowWillClose` it still reads visible, and counted, nothing
    /// would ever hide. Nil leaves nothing out.
    @MainActor
    public static func hidesApp(closing: NSWindow?, among windows: [NSWindow]) -> Bool {
        hidesApp(others: windows.filter { $0 !== closing }.map(Window.init))
    }
}
