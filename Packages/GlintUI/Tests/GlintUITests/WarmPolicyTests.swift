//  WarmPolicyTests.swift — who may start a warm process (D24).

import Testing
@testable import GlintUI

@Test func keepWarmOnWarmsOnEveryTrigger() {
    for trigger in WarmTrigger.allCases {
        #expect(WarmPolicy.shouldWarm(trigger, keepWarm: true), "\(trigger)")
    }
}

@Test func keepWarmOffWarmsOnlyForTheUser() {
    #expect(WarmPolicy.shouldWarm(.spark, keepWarm: false))
    #expect(WarmPolicy.shouldWarm(.popover, keepWarm: false))
    #expect(WarmPolicy.shouldWarm(.tryIt, keepWarm: false))
    for trigger: WarmTrigger in [.launch, .wake, .selected, .signedIn, .settingChanged] {
        #expect(!WarmPolicy.shouldWarm(trigger, keepWarm: false), "\(trigger) warmed with keep-warm off")
    }
}
