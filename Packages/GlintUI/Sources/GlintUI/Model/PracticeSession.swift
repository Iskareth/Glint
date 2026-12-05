//  PracticeSession.swift — the practice helper's life, as Glint sees it (M6a,
//  D29).
//
//  Try it's `Open the practice email` launches `Glint Practice.app`, and
//  leaving the step or closing the window ends it. Launching is asynchronous
//  — `NSWorkspace.openApplication` answers on its own time, after the window
//  may already have gone — and the helper can quit by itself (its window
//  closed, its Quit), after which its pid may belong to another process. So
//  when to launch and when to signal is decided here, from events, and
//  `PracticeLauncher` [App] only performs what this returns:
//
//    idle → launching → running(pid) → ending(pid) → idle,
//
//  and **gone** when the helper terminated by itself.
//
//  - **A close while launching** cannot signal anything yet: it is kept, and
//    the helper is ended the moment its launch completion arrives (CLAUDE.md
//    pattern 5 — the completion lands after the window has gone).
//  - **No signal is ever sent from `gone` or `idle`**: a helper that quit by
//    itself, or one never launched, has no pid of Glint's to signal, and a
//    stale pid is someone else's.
//  - A termination notice moves any state to `gone` — but for the helper
//    Glint was ending, whose termination is the end it asked for (`idle`).
//
//  ## The window comes back when the user ends the email (DESIGN decision 245)
//
//  Glint has no Dock icon and no ⌘⇥ entry, so a companion window that drops
//  behind another app is, to the user, gone. That is what the owner's first
//  live run measured: he closed the practice email, macOS brought forward the
//  next app in its order — System Settings, left open from the Accessibility
//  grant — and when he closed that too Claude's window covered onboarding. It
//  had not closed; it was thirteenth in the window order.
//
//  So a helper that ends **from `running`** — nobody but the user ended it —
//  with the window open on Try it brings the window forward and makes it key.
//  Not when Glint ended it (`ending`), not with the window closed or on another
//  step, and never before the process has gone, so never while the user is
//  still working in the email.
//
//  macOS activates the next app at about the same moment, and the order of the
//  two is not Glint's to know, so the bring-forward is checked again twice
//  (`forwardCheckDelays`): each time, only if Glint is not in front, and never
//  once the user has opened the email again or left the step.
//  The helper's own half hands activation over while it is still the active
//  app, which is what stops macOS choosing a next app at all (`handOverToGlint`,
//  Practice/main.swift). Unmeasured until OWNER-CHECKS item 497.

public struct PracticeSession: Sendable, Equatable {
    public enum State: Sendable, Equatable {
        case idle
        case launching
        case running(pid: Int32)
        case ending(pid: Int32)
        /// The helper terminated by itself. Its pid is kept for the log
        /// line, and is never signalled: it may be another process's now.
        case gone(pid: Int32?)
    }

    public enum Event: Sendable, Equatable {
        /// `Open the practice email`.
        case open
        /// The launch completed with this process.
        case launched(pid: Int32)
        /// The launch failed; nothing runs.
        case launchFailed
        /// Leaving Try it, or closing the window.
        case close
        /// The helper's process terminated, and whether the companion window
        /// is open on Try it as the notice arrives.
        case terminated(companionOnTryIt: Bool)
        /// A check `Effect.checkForward` asked for came due, and what is true
        /// of the window now.
        case forwardCheck(companionOnTryIt: Bool, companionIsFront: Bool)
    }

    public enum Effect: Sendable, Equatable {
        /// Launch a new instance.
        case launch
        /// Bring the running helper forward: the user asked for it again.
        case bringForward(pid: Int32)
        /// End it: SIGTERM to this pid, if it is still the helper.
        case signal(pid: Int32)
        /// Bring the companion window forward and make it key: the user ended
        /// the email, and Try it is what they came back for.
        case bringCompanionForward
        /// Send `.forwardCheck` after this long.
        case checkForward(after: Duration)
    }

    /// The waits before each check after the first bring-forward, each from
    /// the one before: at 200 ms and 600 ms. Unmeasured: long enough, on the
    /// reasoning that macOS's own activation follows the process's end within
    /// a moment, and short enough that nobody has yet moved on to another app
    /// on purpose. OWNER-CHECKS item 497 is what can correct them.
    public static let forwardCheckDelays: [Duration] = [.milliseconds(200), .milliseconds(400)]

    public private(set) var state: State = .idle
    /// A close arrived while launching: end the helper when it arrives.
    public private(set) var endWhenLaunched = false
    /// How many of `forwardCheckDelays` are still to come.
    public private(set) var forwardChecksLeft = 0

    public init() {}

    public mutating func handle(_ event: Event) -> [Effect] {
        // The user has moved on, whichever way: a check still to come must not
        // pull the window over the email they just reopened, nor bring forward
        // a window they have left or closed.
        if event == .open || event == .close { forwardChecksLeft = 0 }

        switch (event, state) {
        case (.open, .idle), (.open, .gone):
            state = .launching
            endWhenLaunched = false
            return [.launch]
        case (.open, .launching):
            // Already on its way; a close in between is taken back.
            endWhenLaunched = false
            return []
        case let (.open, .running(pid)):
            return [.bringForward(pid: pid)]
        case (.open, .ending):
            // Its end is on its way; the next click opens a new one.
            return []

        case let (.launched(pid), .launching):
            if endWhenLaunched {
                endWhenLaunched = false
                state = .ending(pid: pid)
                return [.signal(pid: pid)]
            }
            state = .running(pid: pid)
            return []
        case (.launched, _):
            // A completion for a launch this session no longer waits on.
            return []

        case (.launchFailed, .launching):
            endWhenLaunched = false
            state = .idle
            return []
        case (.launchFailed, _):
            return []

        case (.close, .launching):
            endWhenLaunched = true
            return []
        case let (.close, .running(pid)):
            state = .ending(pid: pid)
            return [.signal(pid: pid)]
        case (.close, .ending), (.close, .idle), (.close, .gone):
            return []

        case (.terminated, .ending):
            state = .idle
            return []
        case let (.terminated(companionOnTryIt), .running(pid)):
            state = .gone(pid: pid)
            // Glint ended nothing here, so the user did (or it crashed, which
            // lands them in the same place: Try it, with the email gone).
            guard companionOnTryIt else { return [] }
            forwardChecksLeft = Self.forwardCheckDelays.count
            return [.bringCompanionForward] + nextForwardCheck()
        case (.terminated, _):
            endWhenLaunched = false
            state = .gone(pid: nil)
            return []

        case let (.forwardCheck(companionOnTryIt, companionIsFront), _):
            guard forwardChecksLeft > 0 else { return [] }
            guard companionOnTryIt else {
                forwardChecksLeft = 0
                return []
            }
            forwardChecksLeft -= 1
            return (companionIsFront ? [] : [.bringCompanionForward]) + nextForwardCheck()
        }
    }

    /// The next check, if one is left.
    private func nextForwardCheck() -> [Effect] {
        guard forwardChecksLeft > 0 else { return [] }
        return [.checkForward(after: Self.forwardCheckDelays[Self.forwardCheckDelays.count - forwardChecksLeft])]
    }
}
