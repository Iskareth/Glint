//  UsageSnapshot.swift — how much of a plan's usage limit is spent, as one
//  value both engines produce and the UI renders (PLAN §7 M4: "usage meter
//  visible").
//
//  Codex reports it through `account/rateLimits/read` and its sparse
//  `account/rateLimits/updated` pushes (`primary`/`secondary` windows with
//  `usedPercent`, `windowDurationMins`, `resetsAt`; `rateLimitReachedType`;
//  `ordinaryUsageAllowed`). Claude reports it through the measured
//  `rate_limit_event` (ENGINES §3.5: per-window `utilization` and `resetsAt`).
//  Each engine maps its own shape onto this one, so the meter is the same on
//  both and nothing here encodes a wire shape (EngineTypes.swift's rule).
//
//  One rule travels with the value, from the Codex schema's own words on
//  `ordinaryUsageAllowed`: "clients must not infer recovery from percentages
//  or reset times". `isAtLimit` is that rule, so every surface that asks
//  "can this engine answer?" asks it the same way.

import Foundation

public struct UsageSnapshot: Sendable, Equatable {
    /// One rolling usage window.
    public struct Window: Sendable, Equatable {
        /// How much of the window is spent, 0…1 — Codex's `usedPercent / 100`,
        /// Claude's `utilization`. A provider may report past 1.
        public let usedFraction: Double
        /// The window's length in minutes, when the provider says
        /// (`windowDurationMins`); what names it on screen ("5-hour").
        public let windowMinutes: Int?
        /// When the window rolls over, when the provider says.
        public let resetsAt: Date?

        public init(usedFraction: Double, windowMinutes: Int?, resetsAt: Date?) {
            self.usedFraction = usedFraction
            self.windowMinutes = windowMinutes
            self.resetsAt = resetsAt
        }
    }

    /// The shorter window, usually (Codex `primary`).
    public let primary: Window?
    /// The longer one, usually (Codex `secondary`).
    public let secondary: Window?
    /// Whether ordinary use is allowed right now, when the provider says:
    /// Codex `ordinaryUsageAllowed` (null means unavailable), Claude's
    /// `rate_limit_event` status. `nil` is "not reported", never "allowed".
    public let usageAllowed: Bool?
    /// The provider says a limit has been hit (Codex `rateLimitReachedType`
    /// present).
    public let limitReached: Bool
    /// When the engine received this — what a last-known figure's age is
    /// measured from.
    public let observedAt: Date

    public init(primary: Window?, secondary: Window?, usageAllowed: Bool?, limitReached: Bool, observedAt: Date) {
        self.primary = primary
        self.secondary = secondary
        self.usageAllowed = usageAllowed
        self.limitReached = limitReached
        self.observedAt = observedAt
    }

    /// The provider has said this account cannot be used now — by the flag,
    /// or by naming a limit hit — **whatever the percentages say**. A window
    /// at 40 % does not lift it: the schema tells clients not to infer
    /// recovery from the numbers. Nor does one at 100 % set it, because which
    /// window gates ordinary use is the provider's to say, and it does.
    public var isAtLimit: Bool {
        limitReached || usageAllowed == false
    }
}
