//  ModifierTapTests.swift — the double tap's rules, to the millisecond, on ⌃:
//  the rules are not about any one key, `theWatchedModifierIsConfigurable…`
//  holds that, and the default's own hazards are `ShiftTapTests`'.
//
//  PLAN §10 chose this binding for safety: a modifier pressed alone cannot type
//  a character, so the failure that lost the owner's selection in Notes cannot
//  recur. That argument only holds if the detector stays out of the way of every
//  *other* thing ⌥ does on this platform — typing `å`, revealing alternate menu
//  items, ⌥-click, ⌥-drag, assembling a chord. So most of what follows asserts
//  that it does **not** fire.
//
//  Every case is a sequence of flag changes with explicit timestamps. That is
//  the whole reason the judgement lives in a value type over an injected clock
//  rather than inside the monitor: none of this needs a key press or a run loop.

import AppKit
import Foundation
import Testing
@testable import GlintAccess

/// Feeds a script of `(input, millisecond)` pairs and reports how many times
/// the detector fired.
private func fires(
    _ script: [(ModifierTapInput, Int)],
    configuration: ModifierTapDetector.Configuration = .init(modifier: .control)
) -> Int {
    var detector = ModifierTapDetector(configuration: configuration)
    let start = ContinuousClock.now
    var count = 0
    for (input, milliseconds) in script
    where detector.handle(input, now: start.advanced(by: .milliseconds(milliseconds))) {
        count += 1
    }
    return count
}

private let down = ModifierTapInput.flags(.control)

private let up = ModifierTapInput.flags([])

// MARK: - It fires when it should

@Test func twoCleanTapsInsideTheWindowFireOnce() {
    #expect(fires([(down, 0), (up, 70), (down, 190), (up, 260)]) == 1)
}

@Test func theSecondReleaseIsWhatFiresNotTheSecondPress() {
    // The popover must not open while the key is still down: an invocation the
    // user has not finished is one they can still abandon.
    var detector = ModifierTapDetector(configuration: .init(modifier: .control))
    let start = ContinuousClock.now
    #expect(detector.handle(down, now: start) == false)
    #expect(detector.handle(up, now: start.advanced(by: .milliseconds(60))) == false)
    #expect(detector.handle(down, now: start.advanced(by: .milliseconds(150))) == false)
    let fired = detector.handle(up, now: start.advanced(by: .milliseconds(210)))
    #expect(fired)
}

@Test func capsLockBeingOnDoesNotBlockTheShortcut() {
    // Caps Lock is a mode, not a chord: it can be on for hours, and it is
    // present in every `flagsChanged` while it is.
    let script: [(ModifierTapInput, Int)] = [
        (.flags([.control, .capsLock]), 0), (.flags([.capsLock]), 70),
        (.flags([.control, .capsLock]), 190), (.flags([.capsLock]), 260),
    ]
    #expect(fires(script) == 1)
}

@Test func theFunctionKeyFlagDoesNotBlockTheShortcut() {
    // `fn` is set by the arrow and function keys on every laptop keyboard, so
    // treating it as a chord would break the shortcut on exactly the machines
    // Glint is built on.
    let script: [(ModifierTapInput, Int)] = [
        (.flags([.control, .function]), 0), (.flags([.function]), 70),
        (.flags([.control, .function]), 190), (.flags([.function]), 260),
    ]
    #expect(fires(script) == 1)
}

// MARK: - It stays out of the way of ⌥ doing its real job

@Test func aChordDoesNotFireEvenWhenItsPressesLookLikeTaps() {
    // ⌥C: flags → keyDown → flags. The keystroke inside the press is what makes
    // it a chord, and it must disqualify the tap even though the press itself
    // was short and ⌥ was the only modifier.
    let script: [(ModifierTapInput, Int)] = [
        (down, 0), (.otherInput, 30), (up, 70),
        (down, 190), (.otherInput, 220), (up, 260),
    ]
    #expect(fires(script) == 0)
}

@Test func aKeystrokeBetweenTwoTapsBreaksThePair() {
    // The user tapped ⌥, typed, then tapped ⌥ again. Two presses that happen to
    // be near each other are not a double tap.
    #expect(fires([(down, 0), (up, 60), (.otherInput, 100), (down, 150), (up, 210)]) == 0)
}

@Test func aClickBetweenTwoTapsBreaksThePair() {
    #expect(fires([(down, 0), (up, 60), (.otherInput, 90), (down, 140), (up, 200)]) == 0)
}

@Test func optionClickDoesNotFire() {
    // ⌥-click and ⌥-drag are how ⌥ is used with the mouse. The mouse-down
    // arrives inside the press, so it disqualifies it the way a keystroke does.
    #expect(fires([(down, 0), (.otherInput, 40), (up, 120), (down, 220), (.otherInput, 250), (up, 330)]) == 0)
}

@Test func aHeldOptionIsNotATap() {
    // Holding ⌥ reveals alternate menu items. A press past `maximumHold` is a
    // hold, whatever follows it.
    #expect(fires([(down, 0), (up, 500), (down, 600), (up, 660)]) == 0)
}

@Test func aSecondPressAfterTheGapStartsOverRatherThanFiring() {
    #expect(fires([(down, 0), (up, 60), (down, 500), (up, 560)]) == 0)
}

@Test func aThirdTapAfterALateSecondOneStillFires() {
    // Forgetting the stale first tap must not also forget the one that replaces
    // it, or a slow first attempt would poison the retry.
    #expect(fires([(down, 0), (up, 60), (down, 500), (up, 560), (down, 650), (up, 700)]) == 1)
}

@Test func anotherModifierHeldThroughoutMakesBothPressesAChord() {
    // ⇧⌥ pressed twice is someone assembling a chord, not invoking Glint.
    let script: [(ModifierTapInput, Int)] = [
        (.flags([.shift, .control]), 0), (.flags([.shift]), 60),
        (.flags([.shift, .control]), 150), (.flags([.shift]), 210),
    ]
    #expect(fires(script) == 0)
}

@Test func aModifierJoiningMidPressDisqualifiesItEvenIfItLeavesAgain() {
    // ⌥ down, ⌘ down, ⌘ up, ⌥ up. At the release ⌥ is once again the only
    // modifier held, so only a sticky judgement catches this.
    let script: [(ModifierTapInput, Int)] = [
        (down, 0), (.flags([.control, .command]), 20), (down, 40), (up, 70),
        (down, 160), (up, 220),
    ]
    #expect(fires(script) == 0)
}

@Test func aModifierPressedBetweenTwoTapsBreaksThePair() {
    // ⌥ tap, then ⌘ down — the user has started something else.
    let script: [(ModifierTapInput, Int)] = [
        (down, 0), (up, 60), (.flags([.command]), 90), (.flags([]), 120),
        (down, 150), (up, 210),
    ]
    #expect(fires(script) == 0)
}

// MARK: - Repeats and boundaries

@Test func threeTapsAreOneInvocationNotTwo() {
    // Firing on taps 2-3 as well would open a second session from one gesture.
    #expect(fires([(down, 0), (up, 50), (down, 130), (up, 180), (down, 260), (up, 310)]) == 1)
}

@Test func fourTapsAreTwoInvocations() {
    let script: [(ModifierTapInput, Int)] = [
        (down, 0), (up, 50), (down, 130), (up, 180),
        (down, 260), (up, 310), (down, 390), (up, 440),
    ]
    #expect(fires(script) == 2)
}

@Test func theGapIsMeasuredFromReleaseToPressAndIncludesItsOwnBoundary() {
    let configuration = ModifierTapDetector.Configuration(modifier: .control, gap: .milliseconds(300))
    // Released at 60, pressed again at 360: exactly 300 ms, still a pair.
    #expect(fires([(down, 0), (up, 60), (down, 360), (up, 420)], configuration: configuration) == 1)
    // One millisecond later it is not.
    #expect(fires([(down, 0), (up, 60), (down, 361), (up, 420)], configuration: configuration) == 0)
}

@Test func aTapMayLastExactlyTheMaximumHold() {
    let configuration = ModifierTapDetector.Configuration(modifier: .control, maximumHold: .milliseconds(400))
    #expect(fires([(down, 0), (up, 400), (down, 500), (up, 560)], configuration: configuration) == 1)
    #expect(fires([(down, 0), (up, 401), (down, 500), (up, 560)], configuration: configuration) == 0)
}

@Test func aMissedReleaseCostsOneGestureAndThenRecovers() {
    // A `flagsChanged` can be missed — the monitor is stopped and restarted, or
    // the modifier is released while another app is being switched to. The next
    // press is read as "still held", so that gesture is lost; the state must not
    // stay wedged after it.
    let script: [(ModifierTapInput, Int)] = [
        (down, 0), /* release never arrives */
        (down, 200), (up, 260),
        (down, 340), (up, 400), (down, 480), (up, 540),
    ]
    #expect(fires(script) == 1)
}

@Test func resetDropsAHalfFinishedPair() {
    var detector = ModifierTapDetector(configuration: .init(modifier: .control))
    let start = ContinuousClock.now
    _ = detector.handle(down, now: start)
    _ = detector.handle(up, now: start.advanced(by: .milliseconds(60)))
    detector.reset()
    _ = detector.handle(down, now: start.advanced(by: .milliseconds(150)))
    #expect(detector.handle(up, now: start.advanced(by: .milliseconds(210))) == false)
}

@Test func theWatchedModifierIsConfigurableWithoutTouchingTheRules() {
    // The binding stays user-configurable (PLAN §10), so the rules must not
    // have ⌥ written into them.
    let configuration = ModifierTapDetector.Configuration(modifier: .command)
    let script: [(ModifierTapInput, Int)] = [
        (.flags([.command]), 0), (.flags([]), 60),
        (.flags([.command]), 150), (.flags([]), 210),
    ]
    #expect(fires(script, configuration: configuration) == 1)
    // And ⌥ must now be one of the modifiers that makes it a chord.
    #expect(fires([(down, 0), (up, 60), (down, 150), (up, 210)], configuration: configuration) == 0)
}

// MARK: - The diagnostic

@Test func aHalfFinishedPairIsVisibleToTheMonitor() {
    // `isWaitingForPartner` is what splits "the monitor is fed nothing" from
    // "the second tap was too late" in a log capture, so it has to be true in
    // exactly the window between one clean tap and its partner.
    var detector = ModifierTapDetector(configuration: .init(modifier: .control))
    let start = ContinuousClock.now
    #expect(detector.isWaitingForPartner == false)
    _ = detector.handle(down, now: start)
    #expect(detector.isWaitingForPartner == false)   // a press alone is not a tap
    _ = detector.handle(up, now: start.advanced(by: .milliseconds(60)))
    #expect(detector.isWaitingForPartner)
    _ = detector.handle(down, now: start.advanced(by: .milliseconds(150)))
    _ = detector.handle(up, now: start.advanced(by: .milliseconds(210)))
    #expect(detector.isWaitingForPartner == false)   // cleared by the firing
}

@Test func aDisqualifiedTapLeavesNoHalfPairBehind() {
    var detector = ModifierTapDetector(configuration: .init(modifier: .control))
    let start = ContinuousClock.now
    _ = detector.handle(down, now: start)
    _ = detector.handle(.otherInput, now: start.advanced(by: .milliseconds(20)))
    _ = detector.handle(up, now: start.advanced(by: .milliseconds(60)))
    #expect(detector.isWaitingForPartner == false)
}
