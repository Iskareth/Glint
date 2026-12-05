//  DockIcon.swift — Glint in the Dock while one of its own windows is open
//  (the owner, 2026-11-24; PLAN §3.7; DESIGN decision 351).
//
//  `LSUIElement` stays in the Info.plist, so a launch at login or in the
//  background never shows a Dock icon or takes focus. The one file that calls
//  `setActivationPolicy`, and it decides nothing: `DockPresence` [UI] says
//  regular before a titled window of Glint's own is ordered front, and a turn
//  after one closed — when it has gone — whatever the windows left say, held
//  while a popover is on screen. `UpdatesGrepTests` keeps the call to this
//  file; `DockGrepTests` keeps each window's controller calling it.
//
//  Never called from the spark or the popover path (DESIGN §3): only from
//  the three windows' own `show`/`present`, their `windowWillClose`, and the
//  end of a Sparkle session — and, from the first window presented, from the
//  close of any titled window the rule counts, Glint's or not
//  (`DockPresence.closeAsksAgain`, decision 358): the Spelling panel left up
//  when Settings closed kept the icon, and no controller of Glint's watches
//  it. The popover's panels are untitled, so their close never asks.

import AppKit
import GlintUI
import os

@MainActor
enum DockIcon {
    private static let log = Logger(subsystem: "com.iskareth.glint", category: "lifecycle")
    /// The watch on every window's close (`watchEveryClose`), once.
    private static var closeWatch: (any NSObjectProtocol)?

    /// Before one of Glint's titled windows is ordered front: regular first,
    /// so the window arrives as a regular app's — in front, in ⌘⇥.
    static func willPresentWindow() {
        watchEveryClose()
        apply(DockPresence.presenting)
    }

    /// After one of Glint's windows closed: a turn later, when it has gone,
    /// by every window the app still has. Never while one is still up.
    static func windowDidClose() {
        DispatchQueue.main.async {
            guard let policy = DockPresence.afterClose(among: NSApp.windows.map(DockPresence.Window.init)) else {
                log.notice("Dock icon held: a panel is on screen")
                return
            }
            apply(policy)
        }
    }

    /// From the first window presented — before it Glint is never regular —
    /// every titled window's close the rule counts asks again, a turn later
    /// when it has gone, the two rules a Sparkle session's end asks: focus
    /// back by `WindowCloseRule` while Glint is active, then the Dock icon.
    /// Glint's own three windows ask in their `windowWillClose` too; asked
    /// twice, both rules give the same answer.
    private static func watchEveryClose() {
        guard closeWatch == nil else { return }
        closeWatch = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: nil, queue: .main
        ) { note in
            // Read here: a window is the main actor's, so it may cross into it.
            let window = note.object as? NSWindow
            MainActor.assumeIsolated {
                guard let window, DockPresence.closeAsksAgain(DockPresence.Window(window)) else { return }
                DispatchQueue.main.async {
                    if NSApp.isActive, WindowCloseRule.hidesApp(closing: nil, among: NSApp.windows) { NSApp.hide(nil) }
                    windowDidClose()
                }
            }
        }
    }

    private static func apply(_ policy: DockPresence.Policy) {
        let wanted: NSApplication.ActivationPolicy = switch policy {
        case .regular: .regular
        case .accessory: .accessory
        }
        guard NSApp.activationPolicy() != wanted else { return }
        let changed = NSApp.setActivationPolicy(wanted)
        log.notice("activation policy \(String(describing: policy), privacy: .public): \(changed, privacy: .public)")
    }
}
