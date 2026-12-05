//  DockPresence.swift — Glint's Dock icon, only while one of its own windows
//  is open (the owner, 2026-11-24; PLAN §3.7, §10; DESIGN decision 351).
//
//  `LSUIElement` stays: a launch at login or in the background starts Glint
//  as an accessory app, with no Dock icon and no ⌘⇥ entry, and takes no
//  focus. While one of its own titled windows is up — the companion window,
//  the Screenshots window, the Inspector — Glint is a regular app: its icon
//  is in the Dock, it is in ⌘⇥, its menus are in the menu bar. When the last
//  of them has gone it is an accessory again.
//
//  Four rules, each a value here because `App/` has no tests (CLAUDE.md
//  pattern 2); `DockIcon` [App] is the one file that runs them and the one
//  that calls `setActivationPolicy`:
//
//    · **Presenting** a titled window of Glint's own makes it regular before
//      the window is ordered front (`presenting`).
//    · **After a close**, a turn later — when the window closing has gone, so
//      it never counts — Glint goes back to an accessory only when no window
//      it counts is left (`afterClose(among:)`). Never while one is still up:
//      switching back with a window open drops that window behind the app in
//      front (the research's report, `docs/handoff/research/
//      2026-11-23-dictation-logos-dock/6-dock-and-apps.md`).
//    · **Never while a popover is open**: a non-activating panel on screen —
//      the popover, a notice, the capture overlay — holds the policy where it
//      is (nil). The policy never changes on the spark or popover path
//      (DESIGN §3).
//    · **Any window it counts asks again at its close**, Glint's or not
//      (`closeAsksAgain`): a system panel left up when Glint's last window
//      closed kept the icon, and nothing else would ask when it went.
//
//  What counts is `WindowCloseRule`'s window the user works in — titled,
//  below the status bar's level — with one difference: a **miniaturised**
//  window counts too. It sits in the Dock, and going back to an accessory
//  would take the Dock, and the window with it, away. The status item's own
//  window, the spark, the popover and the capture overlay never count.

import AppKit

public enum DockPresence {
    /// `NSApplication.ActivationPolicy`, as the rule decides it.
    public enum Policy: Equatable, Sendable {
        /// The Dock icon, ⌘⇥ and the menu bar's menus.
        case regular
        /// No Dock icon: the menu-bar item only, as `LSUIElement` starts it.
        case accessory
    }

    /// What the rule reads of one of the app's windows.
    public struct Window: Equatable, Sendable {
        /// Ordered in — on this Space or another.
        public var isVisible: Bool
        /// In the Dock as a minimised window.
        public var isMiniaturized: Bool
        public var isTitled: Bool
        /// `NSWindow.Level.rawValue`.
        public var level: Int
        /// A panel that never activates the app: the popover, the notice, the
        /// capture overlay.
        public var isNonactivatingPanel: Bool

        public init(isVisible: Bool, isMiniaturized: Bool = false, isTitled: Bool, level: Int,
                    isNonactivatingPanel: Bool = false)
        {
            self.isVisible = isVisible
            self.isMiniaturized = isMiniaturized
            self.isTitled = isTitled
            self.level = level
            self.isNonactivatingPanel = isNonactivatingPanel
        }

        /// As AppKit answers for `window` now.
        @MainActor
        public init(_ window: NSWindow) {
            self.init(isVisible: window.isVisible, isMiniaturized: window.isMiniaturized,
                      isTitled: window.styleMask.contains(.titled), level: window.level.rawValue,
                      isNonactivatingPanel: window.styleMask.contains(.nonactivatingPanel))
        }
    }

    /// Whether `window` is one of Glint's own the user works in and is open:
    /// titled, below the status bar's level, on screen or in the Dock.
    public static func counts(_ window: Window) -> Bool {
        (window.isVisible || window.isMiniaturized) && window.isTitled
            && window.level < NSWindow.Level.statusBar.rawValue
    }

    /// The policy for the windows the app has now: regular while one counts.
    public static func policy(among windows: [Window]) -> Policy {
        windows.contains(where: counts) ? .regular : .accessory
    }

    /// Before one of Glint's titled windows is ordered front.
    public static let presenting: Policy = .regular

    /// Whether `closing` — read as it closes, still on screen — asks the
    /// rules again a turn later: a window the rule counts, whoever made it.
    /// A titled window no controller of Glint's watches — the Edit menu's
    /// Spelling and Grammar or Substitutions panel, one of Sparkle's — keeps
    /// the Dock icon when Glint's last window closes under it, and if its own
    /// close asked nothing, Glint stayed regular, in the Dock and ⌘⇥, with
    /// nothing on screen (decision 358). Never the status item's window, the
    /// spark, the popover, a notice or the capture overlay: their close is the
    /// popover path, where the policy never changes (DESIGN §3).
    public static func closeAsksAgain(_ closing: Window) -> Bool {
        counts(closing)
    }

    /// A turn after a window closed, from every window the app still has —
    /// none left out: the closed one has gone. Nil holds the policy where it
    /// is: a non-activating panel is on screen, and the policy never changes
    /// while a popover is open.
    public static func afterClose(among windows: [Window]) -> Policy? {
        guard !windows.contains(where: { $0.isVisible && $0.isNonactivatingPanel }) else { return nil }
        return policy(among: windows)
    }
}
