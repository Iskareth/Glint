//  DismissReason.swift — why a popover closed (M5, ARCHITECTURE §4).
//
//  Until M5 a close carried no reason: every route ended the session the same
//  way. With background completion a close is no longer one thing — Esc and a
//  click elsewhere let a handed-over answer finish into recall — so the
//  panel, the key router and `Coordinator` [App] say which close this is, and
//  the conversations lane (`RunBook`) decides what follows from it.
//
//  A reason belongs to a **close**: a route through `Coordinator.dismiss`.
//  A copy, an insertion or a replacement is not one. Each ends its session
//  from `Coordinator+Apply` directly (`endSessionAndIdle`), with the answer
//  finished and nothing of the session still running, so there is nothing
//  for a reason to decide.
//
//  Every case is declared here, in GlintUI, because App cannot add a case to a
//  GlintUI enum: a reason App needs and this file lacks would be a seam
//  request, not a local edit.

import Foundation

public enum DismissReason: String, Sendable, Equatable, CaseIterable {
    /// The panel stopped being key: a click in another app or another window.
    case resignKey
    /// The active Space changed (DESIGN §8.3 item 9).
    case spaceChanged
    /// The display the popover was placed on went away or changed
    /// (`Placement.isStale`).
    case screensChanged
    /// Esc or ⌘. in the panel (`PopoverKeyRouter`).
    case escape
    /// The invocation shortcut pressed again while the popover is open — the
    /// toggle. (A notice that a new invocation replaces is `.noticeEnded`.)
    case hotkeyToggle
    /// An error row's action that leaves the popover: `Open setup`,
    /// `Connect`, `Open Settings`, `Run self-test`, the Screenshots setup —
    /// and `Close`, on the row of a turn whose conversation was forgotten
    /// (DESIGN decision 99), which ends nothing still running.
    case errorAction
    /// `Done` on an answer that is shown only: the answer was used, and
    /// nothing was written. Copy, Insert and Replace end their sessions
    /// without a close (see the top of this file).
    case applied
    /// A notice surface went: its 2.5 s ran out, the user acted elsewhere, or
    /// a new selection or invocation replaced it (DESIGN §3, §9.4). A notice
    /// holds no turn, so nothing follows from it but the close.
    case noticeEnded
}
