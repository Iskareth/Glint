//  CaptureShortcutPolicy.swift — when the optional capture shortcut is
//  registered at all (owner decision O1, 2026-10-07).
//
//  The capture button in the popover is the way in. A global shortcut also
//  exists, **off by default**; its recorder and toggle come in M6a, and M5
//  builds only the plumbing. The rule it is registered by is this value, so
//  App only applies it (CLAUDE.md pattern 2).
//
//  A shortcut is a key press that reaches the user's app whenever Glint does
//  not consume it, so it is held to the invocation shortcut's standard: a
//  binding `ShortcutRisk` scores destructive — one that types, deletes or
//  breaks a line over the selection when missed — is never registered. And
//  it must differ from the invocation shortcut, or one press would do two
//  things.

import Foundation

public enum CaptureShortcutPolicy {
    /// The shortcut is off until the user turns it on (O1).
    public static let defaultEnabled = false

    /// Whether the capture shortcut is registered: enabled, not destructive,
    /// and not the invocation shortcut.
    public static func isActive(enabled: Bool, risk: ShortcutRisk, equalsInvoke: Bool) -> Bool {
        enabled && !risk.isDestructive && !equalsInvoke
    }
}
