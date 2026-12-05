//  Engine.swift — the contract every engine satisfies.
//
//  ARCHITECTURE §3.1 declares this protocol; it is reproduced here with **one
//  addition**, `isSimulated`, to carry back into that section at the M3 gate in
//  the same way §3.1 already carries its own `followUp(_:)` refinement back
//  into PLAN §4.2. The reason is in the property's own documentation: without
//  it, a `Coordinator` holding `any Engine` cannot tell a replayed turn from a
//  real one, and M1 is the milestone that has to rule that confusion out.
//
//  M3 and M4 added more, each marked **Not in ARCHITECTURE §3.1** where it is
//  declared: `shutdown`, `preferModel` and `prepare` (M3); in-app sign-in and
//  the usage meter (M4); `preferSystemPrompt` (M5). M6a's three for Settings ›
//  AI and Choose your AI — `installation`, `refreshEnvironment` and
//  `residentProcessIdentifiers` — are in ARCHITECTURE §3.1 from the start.
//  Each has a default below, so an engine with nothing to offer conforms by
//  saying nothing. M4 also made `id` `nonisolated`.
//
//  GlintEngines owns the machinery that produces the engine value types; the
//  values themselves live in GlintCore (ARCHITECTURE §2), which is the only
//  Glint module this one imports.
//
//  Only text in, text out. **No tools, ever** (PLAN §5, §11).

import Foundation
import GlintCore

/// One provider CLI, behind an actor.
///
/// The guarantees an implementation must hold are ARCHITECTURE §3.4 G1–G12.
/// The ones that bind every conformer, including `FakeEngine`:
///
/// - **G5 — streams always terminate.** `start`/`followUp` return immediately;
///   the stream ends with `.done(usage)`, `.error(…)` or a thrown error, never
///   hangs. A missing final `result` after an interrupt is mapped to `.done`.
///   A stream that merely *stalls* is the one case an engine cannot detect for
///   itself: `Coordinator` owns the 20 s no-delta deadline and synthesises
///   `.timedOut` (DESIGN §4.2).
/// - **G6 — cancellation is cooperative.** Cancelling the consuming `Task`
///   must reach `interrupt()`.
/// - **G8 — a user message never starts with `/`.** The CLI would intercept it
///   as a command and the model would never see it (measured: `/model opus`
///   returns in 0.01 s with no model turn, ENGINES §5.1 Q11). An engine handed
///   a `Request`/`FollowUp` whose first non-whitespace character is `/`
///   refuses the turn with `.error(.invariantFailed, …)`: that is a Glint bug,
///   not something the user can cause. The `/clear` an engine sends from
///   `endSession()` is the one deliberate exception and is never built from
///   user text.
/// - **G12 — one turn at a time.** A second `start`/`followUp` while a turn is
///   in flight returns a stream whose first and only event is `.error(.busy)`.
///   Actor isolation serialises the calls; it does not prevent a second turn.
///
/// `.emptyResult` and `.timedOut` are **not an engine's to emit**: `Coordinator`
/// synthesises both (ARCHITECTURE §3.2).
public protocol Engine: Actor {
    /// Which provider this engine speaks to. `nonisolated`, so it is read
    /// without a hop: `Coordinator` labels a turn with the engine that ran it
    /// as the turn begins (`followUp` may go to another engine than the one
    /// selected). **Isolated in ARCHITECTURE §3.1** — made `nonisolated` in
    /// M4; every conformer already declared it `nonisolated let`.
    nonisolated var id: EngineID { get }

    /// True when this engine replays a recording instead of talking to a
    /// provider. **Not in ARCHITECTURE §3.1 — see the file header.**
    ///
    /// `id` cannot answer this: a `FakeEngine` carries `.claude`, because the
    /// prototype has to look like the engine it stands in for. Anything that
    /// reports what happened — the Inspector, the log, a debug menu — needs the
    /// distinction, and a `Coordinator` holding `any Engine` has no other way
    /// to make it. Defaults to `false`, so a real engine never has to say so.
    var isSimulated: Bool { get }

    /// May only invoke the provider's own status command. Never reads a token,
    /// a keychain item or `auth.json` (G3, PLAN §5).
    func status() async -> EngineStatus

    /// Pre-spawn / initialize. Idempotent and invisible (G4): nothing of the
    /// user's is sent and nothing is shown. An engine may check its `init`
    /// invariants here, where a start-up command of its own provokes one
    /// (Claude's pre-flight, ARCHITECTURE §3.5); otherwise they run once the
    /// first message of a session has been sent. Not always free: Claude's
    /// first try of its thinking setting may cost a model turn (ENGINES §3.3).
    func warm() async

    /// Begin a turn. Returns immediately; the work happens in the stream.
    func start(_ req: Request) -> AsyncThrowingStream<EngineEvent, Error>

    /// Continue the same conversation. Takes a `FollowUp`, not a `String`, so
    /// the envelope guarantee of G8 holds on this path too (ARCHITECTURE §3.1).
    func followUp(_ req: FollowUp) -> AsyncThrowingStream<EngineEvent, Error>

    /// End the current turn without killing the warm process where the
    /// protocol supports it (G6).
    func interrupt() async

    /// Context reset. Ordered **after** the turn, never into it (G7).
    func endSession() async

    func listModels() async -> [ModelInfo]

    /// Ends the warm process: quit, sleep and the idle teardown (PLAN §4.3,
    /// ENGINES §3.8). Any live turn is interrupted first and its stream ends
    /// (G5); the conversation goes with the process. The next `warm()` or
    /// `start` spawns again and re-runs the `init` checks. **Not in
    /// ARCHITECTURE §3.1** — added in M3, because `AppDelegate` has to reach
    /// it through `any Engine` on sleep and on quit.
    func shutdown() async

    /// The model the user chose for this engine — one of `listModels()`'s
    /// ids. `warm()` spawns with it, so a choice other than the default does
    /// not cost a cold start on every wake. A live process on another model is
    /// left alone: the next request carries the model and respawns it.
    /// **Not in ARCHITECTURE §3.1** — added in M3 with the model setting.
    func preferModel(_ model: String) async

    /// The effort the user chose for this engine (M10a's seam; Settings'
    /// model & effort list): Low, Medium or High. Like `preferModel`, it
    /// changes nothing live. Claude spawns with it (`--effort` is a spawn
    /// argument), so a warm process starts with the remembered effort and a
    /// first turn that carries it never cold-respawns; a request carrying
    /// another effort respawns on the engine's chain before its first turn —
    /// between conversations, never inside one, since a follow-up carries no
    /// effort of its own. Codex sends a request's effort with a thread's
    /// first turn only (`turn/start`), so there is nothing to warm and the
    /// default does nothing. Acts are untouched: `ActRecipe` fixes Sonnet at
    /// low effort. **Not in ARCHITECTURE §3.1** — added in M10a.
    func preferEffort(_ effort: Effort) async

    /// Readies the engine for `request` without sending it — whatever local
    /// commands can do: a spawn and its pre-flight, a settings respawn, a
    /// system-prompt change. A turn started next for the same request then
    /// goes straight to the model. Nothing of the user's is sent, but a
    /// system-prompt change is a reset, so it is for when no conversation is
    /// wanted: the self-test, which runs only while no popover session is
    /// open. Does nothing while a turn is live. **Not in ARCHITECTURE §3.1** —
    /// added in M3 so the self-test's timed turn is warm (review finding 6).
    func prepare(for request: Request) async

    /// The system prompt `warm()` readies the engine with — the active
    /// voice's, with no app hints (the warm process knows no app) — so the
    /// first turn with that voice does not pay a system-prompt change. Like
    /// `preferModel`, it changes nothing live: a live process with another
    /// system prompt is left alone, and the next request carries its own.
    /// Glint's own checks — Codex's refusal re-check and the self-test —
    /// keep the default `PromptBuilder.systemPrompt()`, so no voice can bend
    /// them. **Not in ARCHITECTURE §3.1** — added in M5 with voices.
    func preferSystemPrompt(_ system: String) async

    /// Signs in from inside the app, where the provider's own process offers
    /// a way to — Codex's (PLAN §4.4). `.browser`, first since 2026-11-29:
    /// the stream reports the provider's page, to open in the user's own
    /// browser, whose result the provider's binary receives on this Mac.
    /// `.deviceCode`, the fallback: it reports a challenge to show, a page
    /// and a code the user types there in their own browser. Then exactly
    /// one ending. Glint never sees a password or a token (PLAN §5); the
    /// page, the code and the login's id are never logged (THREAT-MODEL T6).
    /// An engine whose sign-in happens elsewhere — Claude's `claude auth
    /// login`, in Terminal (ENGINES §3.9) — has nothing to report, and its
    /// stream ends at once. **Not in ARCHITECTURE §3.1** — added in M4; the
    /// method in 2026-11.
    func beginSignIn(_ method: SignInMethod) async -> AsyncStream<SignInEvent>

    /// Abandons a sign-in `beginSignIn(_:)` began; its stream ends `.cancelled`.
    /// Harmless when none is under way. **Not in ARCHITECTURE §3.1** — M4.
    func cancelSignIn() async

    /// What the provider reports of the user's plan usage, as it arrives —
    /// never bought with a turn: the meter M4's acceptance asks for (PLAN §7).
    /// Each access is a stream of its own, starting with the newest snapshot:
    /// cancelling one consumer ends only its stream, so a meter restarted on
    /// an engine switch hears the next report. An engine with no meter
    /// reports nothing, and its stream ends at once. **Not in ARCHITECTURE
    /// §3.1** — added in M4.
    nonisolated var usageUpdates: AsyncStream<UsageSnapshot> { get }

    /// Asks for a fresh usage report, where the provider answers one for free
    /// and a process is already running; it never spawns one for the meter.
    /// An engine whose reports only arrive unasked — Claude's
    /// `rate_limit_event` (ENGINES §3.5) — does nothing. **Not in
    /// ARCHITECTURE §3.1** — added in M4.
    func refreshUsage() async

    /// Whether the provider's CLI is on this Mac — from the filesystem and the
    /// captured login-shell `PATH` alone (`CLILocator.locate`). **Never runs
    /// the provider's binary**, and so never starts `codex app-server`: Choose
    /// your AI's tiles and Settings › AI's other card show this, and showing
    /// them must cost nothing (M6a, D26, D45). Not a status: it says nothing
    /// about sign-in. Added in M6a.
    func installation() async -> EngineInstallation

    /// Asks the login shell for its environment again — the `PATH` a CLI
    /// installed since launch (npm, nvm, volta, bun) is on — so `Check again`
    /// finds it without a relaunch (ENGINES §3.2). The next status check and
    /// spawn use what it captured. Added in M6a.
    func refreshEnvironment() async

    /// The processes this engine keeps alive between turns, for Settings ›
    /// AI's `Uses about {n} MB while warm` (D24): Claude's warm session;
    /// Codex's one `app-server`, whether it is serving a conversation or only
    /// control requests. Empty when nothing is running. The pids are read, never
    /// signalled, by anyone but the engine. Added in M6a.
    func residentProcessIdentifiers() async -> [Int32]
}

public extension Engine {
    /// A real engine is not a simulation; only `FakeEngine` overrides this.
    var isSimulated: Bool { false }

    /// An engine with no process has nothing to end.
    func shutdown() async {}

    /// An engine with nothing to warm has nothing to prefer.
    func preferModel(_: String) async {}

    /// An engine whose effort travels with each first turn has nothing to
    /// warm with it.
    func preferEffort(_: Effort) async {}

    /// An engine with no process has nothing to ready.
    func prepare(for _: Request) async {}

    /// An engine with nothing to warm has no system prompt to prefer.
    func preferSystemPrompt(_: String) async {}

    /// An engine that signs in elsewhere has nothing to report here.
    func beginSignIn(_: SignInMethod) async -> AsyncStream<SignInEvent> {
        AsyncStream { $0.finish() }
    }

    /// An engine that signs in elsewhere has nothing to cancel.
    func cancelSignIn() async {}

    /// An engine with no meter reports nothing.
    nonisolated var usageUpdates: AsyncStream<UsageSnapshot> {
        AsyncStream { $0.finish() }
    }

    /// An engine with no meter has nothing to refresh.
    func refreshUsage() async {}

    /// An engine that cannot look says so, rather than "not installed".
    func installation() async -> EngineInstallation { .unknown }

    /// An engine with no environment of its own has nothing to refresh.
    func refreshEnvironment() async {}

    /// An engine with no process keeps none alive.
    func residentProcessIdentifiers() async -> [Int32] { [] }

    /// `warm()`, with the model and the system prompt it should spawn with
    /// handed over first, on the engine's own actor — so nothing that runs
    /// between the caller's hops can come between a preference and the warm
    /// it is for. `EngineRegistry.warmCurrent` [App] calls it with what it
    /// holds when it is called, which makes the launch order deterministic:
    /// a voice preferred before the warm is asked for is the warm process's
    /// (lane B's seam request). `system` nil leaves the engine's own — Glint's
    /// default until one was preferred.
    func warm(model: String, system: String?) async {
        await preferModel(model)
        if let system { await preferSystemPrompt(system) }
        await warm()
    }

    /// `warm(model:system:)` with the remembered effort handed over first, on
    /// the engine's own actor (M10a), so the warm process is spawned with it.
    func warm(model: String, effort: Effort, system: String?) async {
        await preferEffort(effort)
        await warm(model: model, system: system)
    }
}

// MARK: - Shared engine-side rules

extension EngineInstallation {
    /// What a locator's answer says about the installation, and nothing more:
    /// found is found; a search that ran to the end and found nothing — or had
    /// no login shell to ask — is not found; a login shell that did not answer
    /// is unknown, because the CLI may be on a `PATH` only that shell knows
    /// (ENGINES §3.2).
    init(_ located: Result<CLILocator.Located, CLILocator.Failure>) {
        switch located {
        case .success: self = .found
        case .failure(.notFound), .failure(.loginShellNotWired): self = .notFound
        case .failure(.loginShellTimedOut), .failure(.loginShellFailed): self = .unknown
        }
    }
}

/// The G8 check, in one place so every engine applies it identically.
///
/// A message carrying user content must never begin with a forward slash.
/// `PromptBuilder` [Core] guarantees the fixed instruction line; this is the
/// engine-side backstop that turns a `PromptBuilder` bug into a refusal
/// instead of a silently swallowed turn.
enum UserMessageGuard {
    static func isInterceptedAsCommand(_ text: String) -> Bool {
        text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("/")
    }

    static let refusal = EngineError(
        kind: .invariantFailed,
        message: "The request envelope began with \"/\", which the CLI would intercept as a command. "
            + "The turn was refused rather than sent (ARCHITECTURE §3.4 G8)."
    )
}

/// A screenshot the model a turn would run on cannot read: refused before
/// anything of the turn is written, so neither the image nor the text
/// without it reaches the provider (fail closed). Codex's models say what
/// they read (`inputModalities`); a `FakeEngine` can be scripted to refuse.
///
/// And a turn carrying more screenshots than one, refused before it is
/// queued on every engine: v1 sends at most one (`Request.images`), and one
/// is what the inbound line cap was checked for — Codex echoes a turn's
/// images back in a single line (ENGINES §4b I7), so two at
/// `ImageLimits.maxEncodedBytes` would make the turn's own echo drift.
enum ImageInputGuard {
    /// The most screenshots one turn may carry.
    static let maxImagesPerTurn = 1

    /// Whether a turn carrying `count` screenshots is refused.
    static func carriesTooMany(_ count: Int) -> Bool {
        count > maxImagesPerTurn
    }

    /// The refusal of a turn carrying `count` screenshots — a Glint bug,
    /// like G8: the popover holds one capture, and a second replaces it.
    static func tooMany(_ count: Int) -> EngineError {
        EngineError(
            kind: .invariantFailed,
            message: "The turn carries \(count) screenshots, and a turn carries at most \(maxImagesPerTurn). "
                + "It was refused before anything was written (ENGINES §4b I7)."
        )
    }

    /// `model` is the provider's own name for it, or `nil` when the engine
    /// has none to give; Glint's words, never the user's.
    static func refusal(model: String?) -> EngineError {
        let named = model.map { " (\($0))" } ?? ""
        return EngineError(
            kind: .imagesUnsupported,
            message: "The turn carries a screenshot, and the model\(named) cannot read images. "
                + "It was refused before anything was written."
        )
    }
}
