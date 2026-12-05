//  EngineTimings.swift — the bounds the shared engine core runs on.
//
//  Every engine that keeps a CLI process warm waits on the same things: a
//  turn's end after an interrupt, a process's exit once its stdin is closed,
//  a process nobody has used for a while, a process that keeps dying
//  (ENGINES §3.7, §3.8). The rules that wait are `ChainedProcessEngine`'s and
//  shared; the numbers are each engine's own — measured for Claude, not yet
//  for Codex — so each engine's `Configuration` carries one of these.

import Foundation
import GlintCore

struct EngineTimings: Sendable {
    /// G7's bound: how long an interrupt or a turn's end is waited for
    /// before escalating (ENGINES §3.7 — Claude's receipt measured at 1–13 ms).
    var receiptTimeout: Duration
    /// Quit: close stdin, wait this long, SIGTERM, wait 1 s, SIGKILL (§3.8).
    var quitGrace: Duration
    /// Warm processes are torn down after this long without a turn (§3.8).
    var idleTeardown: Duration
    /// Waits before a respawn, by how many times in a row the process has
    /// died (§3.3: "re-spawn on exit with exponential backoff").
    var respawnBackoff: [Duration]
    /// How a wait on a turn's end times out: a plain sleep. The tests swap
    /// in timers they fire themselves, so which of two waits times out
    /// first is the test's choice, never the scheduler's (ENGINES §5.1).
    /// Through `TaskSleep`, never a closure calling `Task.sleep(for:)`
    /// (`TaskSleep.swift` has why).
    var turnWaitTimer: @Sendable (Duration) async -> Void = { await TaskSleep.sleep(for: $0) }
}
