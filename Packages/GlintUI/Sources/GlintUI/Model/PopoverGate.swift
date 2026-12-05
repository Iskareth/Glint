//  PopoverGate.swift — whether a popover opens on its prompt or on DESIGN
//  §4.2's Engine missing card (ARCHITECTURE §3.6; the 2026-11-29 fix round's
//  READ-3).
//
//  The card — one sentence, `Open setup`, no prompt field — is for an engine
//  that cannot answer until the user does something: none registered, not
//  installed, not signed in, or a check that failed (a login shell or a
//  status command that did not answer; the Coordinator asks once more
//  before this is read). A status nobody has asked for yet is not an alarm.
//
//  An answer to Claude Code's sign-in check that Glint cannot read
//  (`EngineStatus.isUnreadableSignIn` [Core], CR-14) is none of those: a
//  Claude Code that reshaped `auth status` may well be signed in, the spark
//  shows for it (`SparkGate`), and a turn on it has its own `init` checked
//  before anything of the user's is written. So the prompt opens, and the
//  engine's checks alone decide the turn — with "Claude Code changed" when
//  they refuse it, never setup's words.
//
//  The App runs this value (CLAUDE.md pattern 2; `PopoverGateTests` holds
//  its call in `Coordinator.presentPrompt`).

import GlintCore

public enum PopoverGate {
    /// Whether the popover opens on its prompt, for the selected engine's
    /// registration and its last status.
    public static func opensPrompt(engineRegistered: Bool, status: EngineStatus?) -> Bool {
        guard engineRegistered else { return false }
        guard let status else { return true }
        switch status {
        case .ready: return true
        case .error: return status.isUnreadableSignIn
        case .notInstalled, .notSignedIn: return false
        }
    }
}
