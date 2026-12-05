//  PermissionStepTests.swift — the Permissions step's events and effects, on
//  a clock the test moves (D19).

import Testing
@testable import GlintUI

private let start = ContinuousClock.now
private func at(_ seconds: Double) -> ContinuousClock.Instant { start.advanced(by: .seconds(seconds)) }

@Test func aGrantWhileShownShowsBringsForwardAndAdvancesIndependently() {
    var step = PermissionStep(resumedAfterRelaunch: false)
    #expect(step.handle(.appeared(trusted: false), now: at(0)) == [])
    #expect(step.handle(.askedForAccess, now: at(1)) == [])
    // All three at once: the advance never waits for the window to come
    // forward, which macOS may not do at all.
    #expect(step.handle(.grantArrived, now: at(3)) == [.showGranted, .bringForward, .advance(after: .seconds(1))])
    // A second report of the same grant does nothing.
    #expect(step.handle(.grantArrived, now: at(4)) == [])
}

@Test func theStaleHintComesFifteenSecondsAfterAsking() {
    var step = PermissionStep(resumedAfterRelaunch: false)
    _ = step.handle(.appeared(trusted: false), now: at(0))
    #expect(step.handle(.tick, now: at(20)) == [], "no hint before anything was asked")
    _ = step.handle(.askedForAccess, now: at(20))
    #expect(step.handle(.tick, now: at(34)) == [])
    #expect(step.handle(.tick, now: at(35)) == [.showStaleHint])
    #expect(step.handle(.tick, now: at(36)) == [], "the hint is shown once")
}

@Test func openingSettingsStartsTheSameWait() {
    var step = PermissionStep(resumedAfterRelaunch: false)
    _ = step.handle(.appeared(trusted: false), now: at(0))
    _ = step.handle(.openedSettings, now: at(2))
    // A second click is the same wait, not a new one.
    _ = step.handle(.askedForAccess, now: at(10))
    #expect(step.handle(.tick, now: at(16)) == [])
    #expect(step.handle(.tick, now: at(17)) == [.showStaleHint])
}

@Test func anOrdinaryUntrustedAppearanceShowsNoHint() {
    var step = PermissionStep(resumedAfterRelaunch: false)
    #expect(step.handle(.appeared(trusted: false), now: at(0)) == [])
    #expect(step.handle(.tick, now: at(0)) == [])
}

@Test func theHintNeverFollowsAGrant() {
    var step = PermissionStep(resumedAfterRelaunch: false)
    _ = step.handle(.appeared(trusted: false), now: at(0))
    _ = step.handle(.askedForAccess, now: at(1))
    _ = step.handle(.grantArrived, now: at(5))
    #expect(step.handle(.tick, now: at(16)) == [])
    #expect(step.handle(.tick, now: at(60)) == [])
}

@Test func aRelaunchIntoAGrantedStepAdvancesByItself() {
    var step = PermissionStep(resumedAfterRelaunch: true)
    // No `.grantArrived` ever comes: the process started trusted.
    #expect(step.handle(.appeared(trusted: true), now: at(0)) == [.showGranted, .advance(after: .seconds(1))])
}

@Test func aLaterTrustedVisitWaitsForContinue() {
    var relaunched = PermissionStep(resumedAfterRelaunch: true)
    _ = relaunched.handle(.appeared(trusted: true), now: at(0))
    // Back onto the step later: the flag was consumed by the first appearance.
    #expect(relaunched.handle(.appeared(trusted: true), now: at(30)) == [.showGranted])

    var ordinary = PermissionStep(resumedAfterRelaunch: false)
    #expect(ordinary.handle(.appeared(trusted: true), now: at(0)) == [.showGranted])
    #expect(ordinary.handle(.grantArrived, now: at(1)) == [], "a step already granted is not bounced forward")
}

@Test func aRelaunchWithoutTheGrantShowsTheHintAtOnce() {
    var step = PermissionStep(resumedAfterRelaunch: true)
    #expect(step.handle(.appeared(trusted: false), now: at(0)) == [.showStaleHint])
    #expect(step.handle(.tick, now: at(15)) == [], "the hint is already shown")
    // And the grant still carries the step on when it comes.
    #expect(step.handle(.grantArrived, now: at(20)) == [.showGranted, .bringForward, .advance(after: .seconds(1))])
}
