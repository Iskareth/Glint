//  OnboardingRecordTests.swift — when onboarding counts as done.

import Testing
@testable import GlintCore

@Test func completionIsTheCurrentVersionOrLater() {
    #expect(OnboardingRecord.currentVersion == 1)
    #expect(OnboardingRecord(opened: true, completedVersion: nil).isCompleted == false)
    #expect(OnboardingRecord(opened: true, completedVersion: 0).isCompleted == false)
    #expect(OnboardingRecord(opened: true, completedVersion: 1).isCompleted)
    #expect(OnboardingRecord(opened: true, completedVersion: 2).isCompleted)
}

@Test func aFreshRecordIsUnopenedAndUnfinished() {
    let record = OnboardingRecord()
    #expect(record.opened == false)
    #expect(record.lastStepID == nil)
    #expect(record.isCompleted == false)
}
