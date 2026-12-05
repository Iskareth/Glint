//  EngineStatusPoller.swift — runs `EngineSetup.nextCheck` for Choose your AI
//  and Settings › AI, for the card that is open (D26, D45), and
//  `EngineSetup.nextInstallationLook` for every tile and card showing only
//  its installation — a look at the filesystem and the captured `PATH` that
//  runs no provider binary (review finding 11). The one process a look can
//  start is the login shell, asked again past its back-off when its last
//  capture failed; so an installation the shell could not tell is looked at
//  once per appearance, never polled.
//
//  The App starts `run` as a `.task(id:)` keyed on `EngineSetup.PollTrigger`,
//  so SwiftUI cancels it whenever the step or pane, the window or the card
//  goes.
//  The loop lives here rather than in the view because one of its rules is
//  not obvious and is easy to undo by tidying: **a check that has started
//  finishes, whatever happens to the poll.**
//
//  Why. A check is `EngineRegistry.refreshStatus`, which awaits the engine's
//  `status()`, which runs `claude auth status` under a timeout. Cancelling the
//  task that awaits it cancels that timeout's sleep, the run throws, and
//  `status()` reports `.error("claude auth status did not answer.")` — which
//  the registry then publishes: an orange card next time, and the menu-bar
//  needs-attention dot now. The poll is cancelled exactly when the user acts —
//  Continue, closing the window, Open Terminal covering it — so a check in
//  flight at that moment is the common case, not the rare one. A correct
//  status check fed a cancelled task is a lying input (CLAUDE.md).
//
//  The second rule follows from the first: a check that outlives its poll is
//  still running when the next poll starts — leave the step and come straight
//  back — so the next poll waits for it rather than starting another beside
//  it. One poll-started check per engine at a time.
//
//  That is this type's guarantee, not the app's. The registry also refreshes
//  every engine when Glint is activated (ARCHITECTURE §3.6), and that refresh
//  can run beside a poll's check: showing the window activates the app and
//  puts the step on screen together, so both start within milliseconds. Two
//  `claude auth status` processes for a moment, asking the same question; one
//  refresh per engine across every caller would belong in
//  `EngineRegistry.refreshStatus`, not here.

import Foundation
import GlintCore

@MainActor
public final class EngineStatusPoller {
    public typealias Sleep = @Sendable (Duration) async throws -> Void

    /// What a loop does: ask an engine its status, or look for its CLI.
    private enum Kind: Hashable {
        case status
        case installation
    }

    private struct Key: Hashable {
        let engine: EngineID
        let kind: Kind
    }

    /// When each engine's last check **ended**, so the next is spaced from the
    /// end and checks never overlap however long one takes (`nextCheck`).
    private var lastCheck: [Key: ContinuousClock.Instant] = [:]
    /// The check under way for each engine, if any, whichever poll started it.
    private var inFlight: [Key: Task<Void, Never>] = [:]
    private let now: @MainActor () -> ContinuousClock.Instant
    private let sleep: Sleep

    public init(
        now: @escaping @MainActor () -> ContinuousClock.Instant = { ContinuousClock.now },
        sleep: Sleep? = nil
    ) {
        self.now = now
        // Real time when nil, built here rather than as the parameter's
        // default: an async closure literal given as a default argument
        // aborted a debug process when its sleep was cancelled, which every
        // poll's end does (`TaskSleep.swift` in GlintCore).
        self.sleep = sleep ?? { try await TaskSleep.sleepThrowing(for: $0) }
    }

    /// Checks `engine` for as long as `EngineSetup.nextCheck` says to, or
    /// until the calling task is cancelled. The four readers are asked afresh
    /// before every check, so a step, a window or a card that has gone by
    /// then stops the loop even if the cancellation has not arrived yet.
    /// `hasSetupFlow` is whether the engine's module supplied a `SetupGuide`;
    /// without one the loop checks nothing. `cardExpanded` is whether the
    /// engine's card is open (`EngineChoice.cardIsOpen`): only that card polls
    /// (D26, D45).
    public func run(
        _ engine: EngineID,
        hasSetupFlow: Bool,
        status: @MainActor () -> EngineStatus?,
        stepShowing: @MainActor () -> Bool,
        windowOnScreen: @MainActor () -> Bool,
        cardExpanded: @MainActor () -> Bool,
        check: @escaping @MainActor () async -> Void
    ) async {
        await loop(Key(engine: engine, kind: .status), next: { since in
            EngineSetup.nextCheck(
                hasSetupFlow: hasSetupFlow, status: status(), sinceLastCheck: since,
                stepShowing: stepShowing(), windowOnScreen: windowOnScreen(), cardExpanded: cardExpanded()
            )
        }, work: check)
    }

    /// Looks for `engine`'s CLI for as long as
    /// `EngineSetup.nextInstallationLook` says to, or until the calling task
    /// is cancelled — the tiles of Choose your AI and Settings › AI's card
    /// that shows only its installation, so a CLI installed while the step is
    /// on screen turns its tile `Found` (review finding 11). `look` is
    /// `EngineRegistry.refreshInstallation` [App]: the filesystem and the
    /// captured `PATH`, never a provider binary — and, when the login shell's
    /// last capture failed, that shell again past its back-off, which is why
    /// `nextInstallationLook` does not poll an installation it could not
    /// tell. The same rules as `run`: the
    /// readers are asked before every look, a look that has started finishes,
    /// and the next poll waits for it rather than starting another.
    public func lookForInstallation(
        _ engine: EngineID,
        installation: @MainActor () -> EngineInstallation?,
        stepShowing: @MainActor () -> Bool,
        windowOnScreen: @MainActor () -> Bool,
        look: @escaping @MainActor () async -> Void
    ) async {
        await loop(Key(engine: engine, kind: .installation), next: { since in
            EngineSetup.nextInstallationLook(
                installation: installation(), sinceLastLook: since,
                stepShowing: stepShowing(), windowOnScreen: windowOnScreen()
            )
        }, work: look)
    }

    /// The loop both share: wait for a piece of work already under way, ask
    /// `next` how long to wait — `nil` stops — and run the work when it says
    /// now.
    private func loop(
        _ key: Key,
        next: @MainActor (_ sinceLast: Duration?) -> Duration?,
        work: @escaping @MainActor () async -> Void
    ) async {
        while !Task.isCancelled {
            if let pending = inFlight[key] {
                await pending.value
                continue
            }
            let since = lastCheck[key].map { now() - $0 }
            guard let wait = next(since) else { return }
            if wait > .zero {
                do { try await sleep(wait) } catch { return }
                continue // Ask again: the step, the window or the status may have moved.
            }
            // Unstructured, so the poll's cancellation does not reach it: the
            // check runs to its own end and publishes what the engine really
            // said. Its end is recorded inside the task, before anyone waiting
            // on it resumes, so whichever poll looks next spaces from it.
            let task = Task {
                await work()
                lastCheck[key] = now()
                inFlight[key] = nil
            }
            inFlight[key] = task
            await task.value
        }
    }
}
