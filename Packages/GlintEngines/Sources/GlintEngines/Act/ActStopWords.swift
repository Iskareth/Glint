//  ActStopWords.swift — which words an act's refusal is said in, by the
//  version it happened on (the owner's R8, 2026-11-27; the resilience
//  design's CA-7 and §5.7, docs/handoff/research/2026-11-26-cli-resilience/).
//
//  Read mode's `ReadModeStop` does this for Claude answers; this is the same
//  rule for acting. A process set up otherwise than Glint asked — another
//  permission mode, a server, tool or plugin still there after the one free
//  respawn, a `memory_paths`, another working folder or model family, a
//  request act mode never answers — keeps "Claude Code didn't set up the
//  action as Glint asked" only on the Claude Code version an act last
//  completed on, or, with no such history, on one this build was verified on
//  (`ClaudeRecipe.verifiedVersions`, EP-2). On any other it is most likely
//  Claude Code that changed: the changed words, "…so actions are off until
//  Glint updates" (`.cliShape`, which App says as `Copy.Act.Stop.cliChanged`).
//
//  Versions pick words only, never what runs (G11): the refusal is the same
//  either way, nothing is sent, and the process goes.

import Foundation

public enum ActStopWords {
    /// The refusals whose words depend on the version: a setup that differed.
    /// A call that differed, a stall, a connector that did not connect or
    /// needs signing in, a collision of the user's own names — those are not
    /// Claude Code changing, whatever its version.
    public static func isSetupRefusal(_ refusal: ActRefusal) -> Bool {
        switch refusal {
        case .unexpectedSetup, .modeChanged, .invariant, .unexpectedRequest, .notAnAccountConnector:
            true
        case .busy, .couldNotStart, .connectorNotReady, .reconnect, .connectorStatus, .collision, .toolMissing,
             .cliChanged, .protocolDrift, .cliShape, .stalled, .wrongCall, .deviation, .parallelCalls, .noCall,
             .cancelled, .withdrawn, .processDied, .inputRejected, .breakerTripped, .actingOff, .approvalWithheld,
             .fileFromMac:
            false
        }
    }

    /// `refusal`, worded for the Claude Code `version` it happened on, given
    /// the version an act last completed on: a setup refusal on another
    /// version becomes Claude Code having changed. A version that is not
    /// known says nothing, and changes nothing.
    public static func worded(_ refusal: ActRefusal, version: String?, lastCompleted: String?,
                              verified: [String] = ClaudeRecipe.verifiedVersions) -> ActRefusal
    {
        guard isSetupRefusal(refusal),
              ReadModeStop.versionChanged(version, lastCompleted: lastCompleted, verified: verified)
        else { return refusal }
        return .cliShape("\(changedPrefix)\(refusal.label)")
    }

    /// What a refusal worded as a change carries, before its own label.
    static let changedPrefix = "on a Claude Code no act has completed on: "
}
