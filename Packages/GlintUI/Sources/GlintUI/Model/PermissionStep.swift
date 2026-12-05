//  PermissionStep.swift — what the Permissions step does as the grant comes,
//  or does not (M6a, D19).
//
//  Events in, effects out, with times, so the step's view only performs them
//  (CLAUDE.md pattern 2):
//
//  - **A grant while the step is shown** gives three effects at once: show
//    the granted state, bring the window forward, and advance after 1 s. They
//    are independent — macOS treats activation as cooperative ("does not
//    guarantee that the app will be activated at all", `NSApplication.h`), so
//    the advance never waits for the window to come forward.
//  - **The stale-grant hint** — the switch is on in System Settings, but this
//    process is not trusted, after an identity change — shows 15 s after
//    Allow or Open with no grant, and carries `Restart Glint`. Never after a
//    grant.
//  - **After Glint's own relaunch** (`OnboardingReason.resumedAfterRelaunch`)
//    there is no grant to wait for: a process that starts trusted never sees
//    one arrive. So the first appearance, trusted, shows the granted state
//    and advances by itself, once; untrusted, it shows the hint at once —
//    the restart did not bring the grant. The flag is consumed by that first
//    appearance: a later Back onto a trusted step shows the granted state and
//    waits for Continue.

public struct PermissionStep: Sendable, Equatable {
    public enum Event: Sendable, Equatable {
        /// The step came on screen; `trusted` is `AXIsProcessTrusted()` now.
        case appeared(trusted: Bool)
        /// `Allow Accessibility…` — the system prompt was asked for.
        case askedForAccess
        /// `Open System Settings`.
        case openedSettings
        /// The poll or activation found the grant.
        case grantArrived
        /// The step's clock: once a second while it is shown.
        case tick
    }

    public enum Effect: Sendable, Equatable {
        case showGranted
        case bringForward
        case advance(after: Duration)
        case showStaleHint
    }

    /// From the grant to the next step.
    public static let advanceDelay: Duration = .seconds(1)
    /// From Allow or Open, with no grant, to the stale-grant hint.
    public static let staleHintAfter: Duration = .seconds(15)

    /// Whether the next appearance is the first one after Glint's relaunch.
    private var relaunchPending: Bool
    private var granted = false
    private var askedAt: ContinuousClock.Instant?
    private var hintShown = false

    public init(resumedAfterRelaunch: Bool) {
        relaunchPending = resumedAfterRelaunch
    }

    public mutating func handle(_ event: Event, now: ContinuousClock.Instant) -> [Effect] {
        switch event {
        case let .appeared(trusted):
            let afterRelaunch = relaunchPending
            relaunchPending = false
            granted = trusted
            if trusted {
                return afterRelaunch ? [.showGranted, .advance(after: Self.advanceDelay)] : [.showGranted]
            }
            if afterRelaunch || hintShown {
                hintShown = true
                return [.showStaleHint]
            }
            return []

        case .askedForAccess, .openedSettings:
            // The hint counts from the first ask: a second click is the same
            // wait, not a new one.
            if !granted, askedAt == nil { askedAt = now }
            return []

        case .grantArrived:
            guard !granted else { return [] }
            granted = true
            return [.showGranted, .bringForward, .advance(after: Self.advanceDelay)]

        case .tick:
            guard !granted, !hintShown, let askedAt, now - askedAt >= Self.staleHintAfter else { return [] }
            hintShown = true
            return [.showStaleHint]
        }
    }
}
