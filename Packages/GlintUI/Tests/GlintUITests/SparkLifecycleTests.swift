//  SparkLifecycleTests.swift — when the spark goes (PLAN §3.2, owner 2026-10-04).

import CoreGraphics
import Testing
@testable import GlintUI

private let rest = CGPoint(x: 400, y: 300)
private let moved = CGPoint(x: 410, y: 304)

@Test func aSparkNobodyReachesForGoesWhenTheTimerFires() {
    var life = SparkLifecycle()
    #expect(life.handle(.shown(pointer: rest)) == .startTimer)
    #expect(life.handle(.timerFired(hovering: false, pointer: rest)) == .dismiss)
    #expect(!life.isShowing)
}

/// The owner's report: the spark appears just past where the drag ended, under
/// a pointer that then stays still — and that used to hold it open forever.
@Test func aPointerThatWasAlreadyThereDoesNotHoldIt() {
    var life = SparkLifecycle()
    _ = life.handle(.shown(pointer: rest))
    #expect(life.handle(.hoverBegan(pointer: rest)) == .nothing)
    #expect(life.handle(.timerFired(hovering: true, pointer: rest)) == .dismiss)
}

@Test func movingOntoTheSparkHoldsItUntilThePointerLeaves() {
    var life = SparkLifecycle()
    _ = life.handle(.shown(pointer: rest))
    #expect(life.handle(.hoverBegan(pointer: moved)) == .cancelTimer)
    #expect(life.handle(.hoverEnded) == .startTimer)
    #expect(life.handle(.timerFired(hovering: false, pointer: CGPoint(x: 600, y: 600))) == .dismiss)
}

/// Arrived under a still pointer, then moved within the spark: there is no new
/// hover event for that, so the timer itself has to notice.
@Test func aPointerThatMovesWithinTheSparkIsReachingForIt() {
    var life = SparkLifecycle()
    _ = life.handle(.shown(pointer: rest))
    _ = life.handle(.hoverBegan(pointer: rest))
    #expect(life.handle(.timerFired(hovering: true, pointer: moved)) == .nothing)
    #expect(life.isShowing)
    #expect(life.handle(.hoverEnded) == .startTimer)
}

/// "I can unhighlight the text and it's still there": a click, a key or a
/// scroll elsewhere ends it, held or not.
@Test func attentionElsewhereEndsTheSparkEvenWhenHeld() {
    var life = SparkLifecycle()
    _ = life.handle(.shown(pointer: rest))
    _ = life.handle(.hoverBegan(pointer: moved))
    #expect(life.handle(.attentionElsewhere) == .dismiss)
    #expect(!life.isShowing)
}

@Test func nothingActsOnASparkThatHasGone() {
    var life = SparkLifecycle()
    _ = life.handle(.shown(pointer: rest))
    #expect(life.handle(.activated) == .cancelTimer)
    #expect(life.handle(.timerFired(hovering: false, pointer: rest)) == .nothing)
    #expect(life.handle(.attentionElsewhere) == .nothing)
    #expect(life.handle(.hoverEnded) == .nothing)
}

@Test func aNewSparkForgetsTheOldOnesPointerAndHold() {
    var life = SparkLifecycle()
    _ = life.handle(.shown(pointer: rest))
    _ = life.handle(.hoverBegan(pointer: moved))
    _ = life.handle(.shown(pointer: moved))
    // Resting where the *new* spark appeared is not reaching for it.
    #expect(life.handle(.timerFired(hovering: true, pointer: moved)) == .dismiss)
}

/// M6b: a Space change ends the spark, held or not — it belongs to a selection
/// on the Space the user left, and its window joins every Space.
@Test func aSpaceChangeEndsTheSparkEvenWhenHeld() {
    var life = SparkLifecycle()
    _ = life.handle(.shown(pointer: rest))
    _ = life.handle(.hoverBegan(pointer: moved))
    #expect(life.handle(.spaceChanged) == .dismiss)
    #expect(!life.isShowing)
    // Once: the spark has gone, so a second change acts on nothing.
    #expect(life.handle(.spaceChanged) == .nothing)
}

@Test func aSpaceChangeActsOnNoSparkThatHasGone() {
    var life = SparkLifecycle()
    #expect(life.handle(.spaceChanged) == .nothing)
    _ = life.handle(.shown(pointer: rest))
    #expect(life.handle(.activated) == .cancelTimer)
    #expect(life.handle(.spaceChanged) == .nothing)
}
