//  UsageSnapshotTests.swift — the one rule the usage value carries: a limit
//  is the provider's word, never the percentages' (Codex schema,
//  `ordinaryUsageAllowed`).

import Foundation
import Testing
@testable import GlintCore

private let observed = Date(timeIntervalSince1970: 1_800_000_000)

private func snapshot(
    used: Double = 0.42,
    allowed: Bool? = true,
    reached: Bool = false
) -> UsageSnapshot {
    UsageSnapshot(
        primary: .init(usedFraction: used, windowMinutes: 300, resetsAt: observed.addingTimeInterval(3600)),
        secondary: .init(usedFraction: used / 2, windowMinutes: 10080, resetsAt: nil),
        usageAllowed: allowed, limitReached: reached, observedAt: observed
    )
}

@Test func aLimitIsReachedWhenTheProviderSaysSoWhateverThePercentages() {
    #expect(snapshot(used: 0.1, allowed: false).isAtLimit, "not allowed at 10 %")
    #expect(snapshot(used: 0.1, allowed: nil, reached: true).isAtLimit, "a limit named at 10 %")
    #expect(snapshot(used: 0.1, allowed: true, reached: true).isAtLimit, "a limit named while allowed")
}

@Test func aFullWindowIsNotALimitTheProviderDidNotName() {
    #expect(!snapshot(used: 1.0, allowed: true).isAtLimit)
    #expect(!snapshot(used: 1.3, allowed: nil).isAtLimit)
}

/// `nil` is "not reported" — never read as "not allowed".
@Test func anUnreportedFlagIsNotALimit() {
    #expect(!snapshot(allowed: nil).isAtLimit)
}

@Test func theMemberwiseValuesAreKept() {
    let value = snapshot()
    #expect(value.primary?.windowMinutes == 300)
    #expect(value.primary?.usedFraction == 0.42)
    #expect(value.primary?.resetsAt == observed.addingTimeInterval(3600))
    #expect(value.secondary?.windowMinutes == 10080)
    #expect(value.secondary?.resetsAt == nil)
    #expect(value.usageAllowed == true)
    #expect(!value.limitReached)
    #expect(value.observedAt == observed)
    #expect(value == snapshot())
    #expect(value != snapshot(used: 0.43))
}
