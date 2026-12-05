//  SparkGate.swift — whether a selection may raise the spark at all (M6a, D20,
//  LD5; PLAN §7 M6a: "completes even with no engine installed — spark off,
//  menu-bar badge").
//
//  A spark that opens a popover which can only say "no engine" is a promise
//  Glint cannot keep, so the spark is off while the selected engine is **not
//  installed** or **not signed in**. Only those two: a status not known yet
//  (nil), a check that failed (`.error` — a CLI that errored once, a login
//  shell that was slow) and `.ready` keep it, because hiding the spark on a
//  transient failure would hide it for hours. The shortcut is never gated: it
//  is how the user reaches setup.
//
//  A gesture dropped for one of the two asks for a re-check of the selected
//  engine — at most once per interval — so a sign-in done in Terminal brings
//  the spark back without the user reopening Glint. ChatGPT's interval is
//  long because its status check starts `codex app-server`, which stays about
//  60 s (`CodexEngine.controlIdleTeardown`); the values are INFERRED and
//  tunable.

import GlintCore

public enum SparkGate {
    public enum Reason: Sendable, Equatable {
        case paused, untrusted, noEngine, engineNotInstalled, notSignedIn
    }

    public enum Verdict: Equatable, Sendable {
        case allowed
        case off(Reason)
    }

    /// First match wins: the user's pause, the grant, an engine at all, then
    /// the selected engine's status.
    public static func verdict(paused: Bool, trusted: Bool, engineRegistered: Bool,
                               engineStatus: EngineStatus?) -> Verdict
    {
        if paused { return .off(.paused) }
        if !trusted { return .off(.untrusted) }
        if !engineRegistered { return .off(.noEngine) }
        switch engineStatus {
        case .notInstalled: return .off(.engineNotInstalled)
        case .notSignedIn: return .off(.notSignedIn)
        case nil, .ready, .error: return .allowed
        }
    }

    /// Whether a gesture dropped under `verdict` should ask for a re-check:
    /// only when the engine's own state is the reason, and that state can
    /// change outside Glint — an install or a sign-in in Terminal.
    public static func asksForRecheck(_ verdict: Verdict) -> Bool {
        switch verdict {
        case .off(.engineNotInstalled), .off(.notSignedIn): true
        case .allowed, .off(.paused), .off(.untrusted), .off(.noEngine): false
        }
    }

    /// Whether `SelectionObserver` reports gestures at all (M6b): unless the
    /// spark is paused. Paused, a gesture can only ever be dropped, and each
    /// one still cost a debounce, a dwell poll and a blocking frontmost
    /// lookup first. **Only** the pause: a gesture dropped for
    /// `.engineNotInstalled` or `.notSignedIn` is what asks for the re-check
    /// that brings the spark back after a sign-in in Terminal
    /// (`asksForRecheck`), so it must still arrive. The shortcut needs
    /// nothing from the observer.
    public static func reportsGestures(paused: Bool) -> Bool { !paused }

    /// The least time between two re-checks of one engine.
    public static func recheckInterval(for engine: EngineID) -> Duration {
        switch engine {
        case .claude: .seconds(30)
        case .chatgpt: .seconds(300)
        }
    }

    /// Whether a re-check may run now, given when the last one did.
    public static func recheckDue(last: ContinuousClock.Instant?, now: ContinuousClock.Instant,
                                  engine: EngineID) -> Bool
    {
        guard let last else { return true }
        return now - last >= recheckInterval(for: engine)
    }
}
