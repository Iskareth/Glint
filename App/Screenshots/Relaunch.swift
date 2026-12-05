//  Relaunch.swift — Glint quits and opens itself again: `Restart Glint` in
//  the Screenshots setup window (M5 lane D, PLAN §3.11) and on the
//  Permissions step (M6a, D19). Frozen after the M6a scaffold.
//
//  The system applies a screen-recording grant only to a process started
//  after it, and an Accessibility grant may not reach a process that was
//  already running (D19, UNVERIFIED), so both offer a restart. A small shell
//  waits for this process to be gone and then opens the bundle again: `open`
//  on an app that is still running only activates it (CLAUDE.md, the
//  `Tools/run.sh` lesson), so the wait is the point.
//
//  **What the next process needs travels as launch arguments** (D18), read
//  from its arguments and never stored: the onboarding step on screen, so the
//  restart reopens it instead of dropping the user out of onboarding, and —
//  for a simulated Glint — `-simulatedEngines YES`, so a free `--simulated`
//  walk never comes back spending the owner's usage
//  (`LaunchArguments.forRelaunch` [UI]).
//
//  The script is a constant. The pid, the bundle path and every launch
//  argument are passed as positional arguments — `$1`, `$2`, then `"$@"` —
//  and never interpolated into it, so a path with a space or a quote in it is
//  a path, not shell. With no launch arguments, `open` gets no `--args` at all.

import AppKit
import Foundation
import GlintUI
import os

/// Why Glint is restarting itself, for the log line.
enum RelaunchReason: String {
    /// The Screenshots window: a screen-recording grant reaches only a new
    /// process.
    case screenRecording
    /// Permissions' `Restart Glint`: the Accessibility grant did not reach
    /// this one (D19).
    case accessibility
}

enum Relaunch {
    /// Waits for `$1` to exit, then opens `$2` with the rest of the arguments
    /// after `--args`, or with none.
    static let script = "while /bin/kill -0 \"$1\" 2>/dev/null; do /bin/sleep 0.2; done; app=\"$2\"; shift 2; "
        + "if [ \"$#\" -gt 0 ]; then /usr/bin/open \"$app\" --args \"$@\"; else /usr/bin/open \"$app\"; fi"

    /// `/bin/sh`'s arguments: the script, `$0`'s name, then the pid and the
    /// bundle path as `$1` and `$2`, then the launch arguments.
    static func arguments(pid: pid_t, bundlePath: String, launchArguments: [String] = []) -> [String] {
        ["-c", script, "glint-relaunch", String(pid), bundlePath] + launchArguments
    }

    /// The onboarding step on screen, which the next process reopens (D18).
    /// Set once by `AppDelegate` to read the companion's route, so both
    /// callers carry it — the Screenshots window and Permissions.
    @MainActor static var resumeStep: () -> OnboardingStep? = { nil }

    /// Starts the waiter, then quits. If the waiter cannot start, Glint stays
    /// running rather than quitting into nothing.
    @MainActor
    static func now(because reason: RelaunchReason = .screenRecording) {
        let log = Logger(subsystem: "com.iskareth.glint", category: "capture")
        let step = resumeStep()
        // Read exactly as `AppDelegate` reads it at launch, so a `--simulated`
        // Glint comes back simulated.
        let launchArguments = LaunchArguments.forRelaunch(
            simulated: UserDefaults.standard.bool(forKey: EngineRegistry.simulatedEnginesKey),
            resumeStep: step
        )
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = arguments(pid: ProcessInfo.processInfo.processIdentifier,
                                      bundlePath: Bundle.main.bundlePath,
                                      launchArguments: launchArguments)
        do {
            try process.run()
        } catch {
            log.error("relaunch: the waiter did not start (\((error as NSError).code, privacy: .public)); not quitting")
            return
        }
        log.notice("""
        relaunching (\(reason.rawValue, privacy: .public)), resuming \
        \(step?.rawValue ?? "nothing", privacy: .public)
        """)
        NSApp.terminate(nil)
    }
}
