//  ReadModeProfileGuard.swift — a Read-mode engine runs `.readOnly` and
//  nothing else.
//
//  M8 adds `EngineProfile.act` (PLAN §3.9 decision 2). Only the act session
//  (`ClaudeActSession`) runs it: one process per act, its own recipe
//  (`ActRecipe`), its own invariant (`ActInvariant`). A `Request` naming it,
//  handed to `Engine.start`, is a Glint bug — `PromptBuilder` never builds one
//  (`ActProfileTests`) — and it is refused the way G8 is: before anything is
//  queued, spawned or written. Without this, a Claude engine respawned the
//  Read-mode recipe for it and ran the turn, and a fake played its script.

import GlintCore

enum ReadModeProfileGuard {
    /// Whether a Read-mode engine must refuse a request for `profile`.
    static func refuses(_ profile: EngineProfile) -> Bool {
        profile != .readOnly
    }

    static let refusal = EngineError(
        kind: .invariantFailed,
        message: "The request named the act profile, which only the act session runs. "
            + "It was refused before anything was written (M8, ActProfileGuardTests)."
    )
}
