//  EngineInstallation.swift — whether an engine's CLI is on this Mac, from a
//  filesystem look alone (M6a, D26, D45).
//
//  Not `EngineStatus`. A status is the provider's own answer — `claude auth
//  status`, Codex's `account/read` — and asking ChatGPT's starts `codex
//  app-server` (ENGINES §3.9). Choose your AI's tiles and Settings › AI's other
//  card show only this, so showing them starts nothing: `Engine.installation()`
//  [Engines] reads paths and the captured login-shell `PATH`, and never runs a
//  provider binary.

public enum EngineInstallation: Sendable, Equatable {
    /// An executable was found on a known path or on the login shell's `PATH`.
    case found
    /// The search ran and found nothing.
    case notFound
    /// The search could not finish — the login shell did not answer, or this
    /// engine cannot say. Not "not installed": the CLI may be on a `PATH` only
    /// the shell knows (ENGINES §3.2).
    case unknown
}
