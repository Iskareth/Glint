//  TapReconfigureTests.swift — the double tap's modifier, changed while Glint
//  runs (Settings › General, D16).
//
//  Fed through the monitor's own `feed`, on a virtual clock, so the
//  replacement of the detector is what is tested — not a detector the test
//  built itself.

import AppKit
import Foundation
import GlintCore
import Testing
@testable import GlintAccess

@MainActor
private final class TapRig {
    let clock = FakeClock()
    let monitor: ModifierTapMonitor
    private(set) var fired = 0

    init() {
        // Nothing else going on, whatever the owner is doing at his own
        // keyboard while this runs: the virtual clock measures the pair, and
        // the real surroundings would answer in real time.
        monitor = ModifierTapMonitor(clock: clock, surroundings: QuietSurroundings())
        monitor.onDoubleTap = { [weak self] in self?.fired += 1 }
    }

    /// One clean tap of `flags`: press, 70 ms held, release, then 120 ms idle.
    func tap(_ flags: NSEvent.ModifierFlags) {
        monitor.feed(.flags(flags))
        clock.advance(by: .milliseconds(70), asSleep: false)
        monitor.feed(.flags([]))
        clock.advance(by: .milliseconds(120), asSleep: false)
    }
}

private struct QuietSurroundings: TapSurroundings {
    func secondsSinceOtherInput() -> Double { 86_400 }
    func isMouseButtonDown() -> Bool { false }
}

@MainActor
@Test func theDefaultIsShiftAndEachChoiceMapsToItsFlag() {
    #expect(TapRig().monitor.configuration.modifier == .shift)
    #expect(DoubleTapModifier.control.flags == .control)
    #expect(DoubleTapModifier.option.flags == .option)
    #expect(DoubleTapModifier.command.flags == .command)
    #expect(DoubleTapModifier.shift.flags == .shift)
}

@MainActor
@Test func reconfiguredToOptionOnlyOptionFires() {
    let rig = TapRig()
    rig.tap(.shift)
    rig.tap(.shift)
    #expect(rig.fired == 1, "the default ⇧⇧ should fire before any change")

    rig.monitor.reconfigure(.init(modifier: DoubleTapModifier.option.flags))
    rig.tap(.shift)
    rig.tap(.shift)
    #expect(rig.fired == 1, "⇧⇧ still fired after the change to ⌥")

    rig.tap(.option)
    rig.tap(.option)
    #expect(rig.fired == 2, "⌥⌥ did not fire after the change to ⌥")
}

/// The first half of a pair, then a reconfigure — to the same modifier, so
/// only a kept half-pair could complete it — then one more tap: nothing.
@MainActor
@Test func aHalfPairBeforeReconfigureDoesNotCompleteAfterIt() {
    let rig = TapRig()
    rig.tap(.shift)
    rig.monitor.reconfigure(.init(modifier: DoubleTapModifier.shift.flags))
    rig.tap(.shift)
    #expect(rig.fired == 0, "a pair was completed across a reconfigure")

    // A whole new pair after it still works.
    rig.tap(.shift)
    #expect(rig.fired == 1)
}

@MainActor
@Test func aStoppedMonitorCanBeReconfigured() {
    let rig = TapRig()
    rig.monitor.stop()
    rig.monitor.reconfigure(.init(modifier: DoubleTapModifier.option.flags))
    #expect(rig.monitor.configuration.modifier == .option)
    #expect(!rig.monitor.isRunning)
}
