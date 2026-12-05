//  ReopenRule.swift — opening Glint again while it runs (the owner,
//  2026-11-24; PLAN §3.7; DESIGN decision 352).
//
//  Finder, the Apps library, Launchpad, Spotlight and a click on the Dock
//  icon send a running app the reopen event. Before 2026-11-24 Glint had no
//  answer, and AppKit activated it with nothing on screen — the state
//  `WindowCloseRule` exists to avoid. Now a reopen opens the companion window
//  exactly where the menu's `Open Glint` goes (`CompanionRouting`: Settings ›
//  General, or the onboarding step the user stopped at). With the window
//  already open — on screen, behind another app or in the Dock — it comes
//  forward where it is instead: a reopen is "show me Glint", and moving the
//  user off the pane they were on would be a navigation nobody asked for.
//
//  The answer to AppKit is always "handled": it does nothing further — no
//  untitled document, no window of its own choosing. `AppDelegate` [App]
//  runs this from `applicationShouldHandleReopen` and from its
//  `kAEReopenApplication` handler, whichever AppKit calls.

public enum ReopenRule {
    /// What a reopen does.
    public enum Action: Equatable, Sendable {
        /// Opens the companion window where this way in goes.
        case open(CompanionEntry)
        /// Brings the companion window, open already, forward where it is.
        case bringForward
    }

    /// The reopen's action: `Open Glint`'s place with the companion window
    /// closed, the window forward where it is with it open.
    public static func action(companionOpen: Bool) -> Action {
        companionOpen ? .bringForward : .open(.openGlint)
    }

    /// What `applicationShouldHandleReopen` answers: false, so AppKit does
    /// nothing further.
    public static let appKitActsToo = false
}
