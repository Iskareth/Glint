//  CodexUsage.swift — Codex's rate limits, as the meter's value (PLAN §7 M4:
//  "usage meter visible") and as where a rate-limit error's reset time comes
//  from.
//
//  `account/rateLimits/read` answers the whole snapshot — two rolling
//  windows, the limit hit if any, and `ordinaryUsageAllowed` — and
//  `account/rateLimits/updated` pushes **sparse** changes: the schema says
//  to merge them into the last read, and that a null "does not clear a
//  previously observed value". The push never carries
//  `ordinaryUsageAllowed`, so that stays whatever the last read said, and
//  the schema's own rule rides with it on `UsageSnapshot.isAtLimit`:
//  "clients must not infer recovery from percentages or reset times".
//
//  One bucket. A read's `rateLimits` is the schema's "backward-compatible
//  single-bucket view" — the probe's named `limitId: "codex"` — beside a
//  `rateLimitsByLimitId` map of every metered bucket, and a push carries
//  one snapshot that may name any of them. Only pushes for the read's
//  bucket are merged: another model's bucket at 100 % once overwrote the
//  meter's windows and set it at its limit (the 2026-10-06 review).

import Foundation
import GlintCore

struct CodexUsage: Sendable, Equatable {
    var primary: UsageSnapshot.Window?
    var secondary: UsageSnapshot.Window?
    /// The last read's `ordinaryUsageAllowed`; `nil` is "not reported".
    var usageAllowed: Bool?
    /// `rateLimitReachedType` was set — by a read, or by any push since.
    var limitReached = false
    /// Whether anything has been heard at all.
    private(set) var hasReport = false
    /// The bucket this meter shows: the last read's `limitId`, or — before a
    /// read names one — the first a push named.
    private(set) var limitID: String?

    /// A full read replaces what was known. `false` when the answer cannot
    /// be read, which leaves it as it was.
    mutating func read(_ result: JSONValue) -> Bool {
        guard let limits = result["rateLimits"], limits.objectValue != nil else { return false }
        primary = Self.window(limits["primary"])
        secondary = Self.window(limits["secondary"])
        limitReached = Self.isSet(limits["rateLimitReachedType"])
        usageAllowed = result["ordinaryUsageAllowed"]?.boolValue
        limitID = limits.text("limitId")
        hasReport = true
        return true
    }

    /// A push merges: what it carries replaces, what it leaves out or nulls
    /// is kept. `false` — nothing changed — when it cannot be read or is
    /// another bucket's. One that names no bucket is taken as this one's: a
    /// null "does not clear a previously observed value" (the schema), and
    /// the turn's own pushes may name none.
    mutating func update(_ params: JSONValue) -> Bool {
        guard let limits = params["rateLimits"], limits.objectValue != nil else { return false }
        if let pushed = limits.text("limitId") {
            if let limitID, pushed != limitID { return false }
            limitID = pushed
        }
        if let window = Self.window(limits["primary"]) { primary = window }
        if let window = Self.window(limits["secondary"]) { secondary = window }
        if Self.isSet(limits["rateLimitReachedType"]) { limitReached = true }
        hasReport = true
        return true
    }

    func snapshot(observedAt: Date) -> UsageSnapshot {
        UsageSnapshot(primary: primary, secondary: secondary, usageAllowed: usageAllowed,
                      limitReached: limitReached, observedAt: observedAt)
    }

    /// When the limit a failed turn hit is lifted: the later reset of the
    /// windows that are spent. `nil` when no window is reported spent —
    /// "nil if unknown" (ENGINES §3.11), never a guess from a window that
    /// is not.
    var resetAt: Date? {
        [primary, secondary].compactMap { $0 }.filter { $0.usedFraction >= 1 }.compactMap(\.resetsAt).max()
    }

    /// `RateLimitWindow {usedPercent, windowDurationMins?, resetsAt?}`.
    /// `resetsAt` is read as Unix seconds, as every other timestamp in the
    /// schema is — this one's unit is unstated (**INFERRED**, m4-protocol
    /// §9). A window with no `usedPercent` is no window.
    static func window(_ value: JSONValue?) -> UsageSnapshot.Window? {
        guard let value, let used = value["usedPercent"]?.intValue else { return nil }
        let minutes = value["windowDurationMins"]?.intValue.map { Int($0) }
        let resetsAt = value["resetsAt"]?.intValue.map { Date(timeIntervalSince1970: TimeInterval($0)) }
        return UsageSnapshot.Window(usedFraction: Double(used) / 100, windowMinutes: minutes, resetsAt: resetsAt)
    }

    private static func isSet(_ value: JSONValue?) -> Bool {
        guard let value else { return false }
        return !value.isNull
    }
}
