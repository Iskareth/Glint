//  InvocationRulesTests.swift — Glint never ends up with no way in, whether
//  the user's change or a launch-time clear would cause it (D15, D41), and a
//  chord counts only once a press of it has reached Glint (DESIGN decision
//  280).

import Carbon.HIToolbox
import GlintCore
import Testing
@testable import GlintAccess

private func ways(_ tap: DoubleTapModifier?, chord: Bool, spark: Bool) -> InvocationRules.WaysIn {
    InvocationRules.WaysIn(doubleTap: tap, chord: chord ? .working : .none, sparkOn: spark)
}

private func unproven(_ tap: DoubleTapModifier?, spark: Bool) -> InvocationRules.WaysIn {
    InvocationRules.WaysIn(doubleTap: tap, chord: .unproven, sparkOn: spark)
}

// MARK: - The user's own changes (D15)

/// No double tap, no chord and no spark is no way in at all: refused.
@Test func mayChange() {
    #expect(InvocationRules.mayChange(to: ways(nil, chord: false, spark: false)) == .refuse(.noWayIn))
}

/// With the spark on, the same change goes ahead and says the spark is now
/// the only way in.
@Test func theSparkAloneIsAllowedAndSaid() {
    #expect(InvocationRules.mayChange(to: ways(nil, chord: false, spark: true)) == .warn(.sparkIsTheOnlyWayIn))
}

/// A double tap or a chord is a way in on its own, spark or not.
@Test func aTapOrAChordIsEnough() {
    #expect(InvocationRules.mayChange(to: ways(.control, chord: false, spark: false)) == .accept)
    #expect(InvocationRules.mayChange(to: ways(nil, chord: true, spark: false)) == .accept)
    #expect(InvocationRules.mayChange(to: ways(.shift, chord: true, spark: true)) == .accept)
}

/// A chord no press of which has reached Glint may open nothing — macOS 15.7
/// took every ⌃Space press — so with no double tap it is refused like no
/// chord at all, or kept with the spark alone; each sentence says to press it
/// once, since "no shortcut" is false (decision 280).
@Test func anUnprovenChordIsNoWayIn() {
    #expect(InvocationRules.mayChange(to: unproven(nil, spark: false)) == .refuse(.unprovenChordNoWayIn))
    #expect(InvocationRules.mayChange(to: unproven(nil, spark: true)) == .warn(.unprovenChordSparkIsTheOnlyWayIn))
    for tap in DoubleTapModifier.allCases {
        #expect(InvocationRules.mayChange(to: unproven(tap, spark: false)) == .accept)
    }
}

// MARK: - The menu bar's `Pause spark` (D15)

/// Pausing the spark is a change to the ways in like any other: refused when
/// the spark is the last one — no double tap and no chord — as Settings ›
/// General's switch refuses it, so the menu bar cannot leave Glint with no
/// way in (lane G's seam request 1).
@Test func theMenuMayNotPauseTheLastWayIn() {
    #expect(!InvocationRules.maySetSparkPaused(true, doubleTap: nil, chord: .none))
    // A chord not yet received leaves the spark the last way in.
    #expect(!InvocationRules.maySetSparkPaused(true, doubleTap: nil, chord: .unproven))
}

/// With a double tap or a chord left, pausing is allowed.
@Test func theMenuMayPauseWithAKeyboardWayLeft() {
    #expect(InvocationRules.maySetSparkPaused(true, doubleTap: .control, chord: .none))
    #expect(InvocationRules.maySetSparkPaused(true, doubleTap: nil, chord: .working))
    #expect(InvocationRules.maySetSparkPaused(true, doubleTap: .option, chord: .working))
    #expect(InvocationRules.maySetSparkPaused(true, doubleTap: .control, chord: .unproven))
}

/// Resuming adds a way in, so it is always allowed — even with nothing else
/// set: a paused spark must stay one click from coming back.
@Test func theMenuMayAlwaysResumeTheSpark() {
    #expect(InvocationRules.maySetSparkPaused(false, doubleTap: nil, chord: .none))
    #expect(InvocationRules.maySetSparkPaused(false, doubleTap: nil, chord: .unproven))
    #expect(InvocationRules.maySetSparkPaused(false, doubleTap: .control, chord: .working))
}

// MARK: - The launch-time clear (D41, decision 255)

private let commandJ = ChordInput(carbonKeyCode: kVK_ANSI_J, modifiers: [.command])

private func restore(tap: DoubleTapModifier? = nil, cleared: ChordInput? = commandJ, remains: Bool = false,
                     controlSpaceRefused: Bool = false, seen: Bool = true) -> InvocationRules.Restore?
{
    InvocationRules.restoreAfterLaunchClear(storedTap: tap, clearedInvokeChord: cleared, invokeChordRemains: remains,
                                            controlSpaceRefused: controlSpaceRefused, controlSpaceSeenWorking: seen)
}

/// The clear took the invoke chord, the tap was off and no chord is left:
/// ⌃Space, the way in, comes back — whatever the spark, which is not an
/// input — alone when a ⌃Space press has reached Glint before.
@Test func aClearThatLeavesNoKeyboardWayInRestoresControlSpace() {
    #expect(restore() == .controlSpace)
}

/// ⌃Space itself was what the clear took — its layout could not be read, or
/// Space typed something else — or ⌃Space would be refused now: the double
/// tap of ⌃ comes back instead (⇧ until 2026-11-16), so a clear never puts
/// back what it cleared — seen working or not.
@Test func aClearOfControlSpaceRestoresTheDoubleTap() {
    for seen in [false, true] {
        #expect(restore(cleared: ControlSpace.chord, controlSpaceRefused: true, seen: seen) == .doubleTap(.control))
        #expect(restore(cleared: ControlSpace.chord, seen: seen) == .doubleTap(.control))
        #expect(restore(controlSpaceRefused: true, seen: seen) == .doubleTap(.control))
    }
    #expect(InvocationRules.fallbackDoubleTap == .control)
    #expect(InvocationRules.fallbackDoubleTap == KeyboardAccess.fallbackTap)
}

/// The tap was on: it stays as the user chose it, and nothing comes back.
@Test func aClearWithTheTapOnKeepsTheTap() {
    #expect(restore(tap: .option) == nil)
    #expect(restore(tap: .shift, cleared: ControlSpace.chord) == nil)
}

/// Nothing was cleared: the user's own choice of no tap and no chord (with
/// the spark on, D15) is left alone.
@Test func noClearChangesNothing() {
    #expect(restore(cleared: nil) == nil)
    #expect(restore(tap: .command, cleared: nil, remains: true) == nil)
}

/// A chord that is still there after the clear — none in practice, since the
/// clear removes the one chord there is — puts nothing back.
@Test func aRemainingChordRestoresNothing() {
    #expect(restore(remains: true) == nil)
}

/// ⌃Space would come back, but no press of it has reached Glint: alone it
/// may open nothing, so it comes back with the double tap of ⌃ beside it
/// (decision 280).
@Test func anUnprovenControlSpaceComesBackWithTheStandIn() {
    #expect(restore(seen: false) == .controlSpaceWithStandIn)
    #expect(restore(seen: true) == .controlSpace)
    // Nothing to put back is still nothing, seen or not.
    #expect(restore(tap: .option, seen: false) == nil)
    #expect(restore(cleared: nil, seen: false) == nil)
    #expect(restore(remains: true, seen: false) == nil)
}

/// DESIGN 142 over the whole launch: whatever the clear took and left,
/// whether ⌃Space is refused or seen working, what the restore puts back —
/// and the stand-in step that runs after it (`StandInTap`) — leaves a
/// keyboard way in whenever the clear took the invoke chord.
@Test func theRestoreAndTheStepNeverLeaveNoKeyboardWayIn() {
    for tap in [nil] + DoubleTapModifier.allCases.map(Optional.some) {
        for cleared in [commandJ, ControlSpace.chord] {
            for refused in [false, true] {
                for seen in [false, true] {
                    let restored = restore(tap: tap, cleared: cleared, controlSpaceRefused: refused, seen: seen)
                    var state = StandInTap.State(doubleTap: tap, mark: nil)
                    var chord = InvokeChordState.none
                    // The chord as it really is after the restore, not as the
                    // restore says: ⌃Space stored is unproven until seen.
                    switch restored {
                    case .controlSpace: chord = InvokeChordState(stored: true, seenWorking: seen)
                    case .controlSpaceWithStandIn:
                        chord = InvokeChordState(stored: true, seenWorking: seen)
                        state = StandInTap.State(doubleTap: InvocationRules.fallbackDoubleTap, mark: .glint)
                    case let .doubleTap(modifier): state.doubleTap = modifier
                    case nil: break
                    }
                    let after = StandInTap.step(chord: chord, state)
                    #expect(KeyboardAccess.hasKeyboardWayIn(doubleTap: after.doubleTap, chord: chord),
                            "tap \(tap?.symbol ?? "off"), cleared \(cleared), refused \(refused), seen \(seen)")
                    // A tap the restore put beside ⌃Space is Glint's to take
                    // back once a press arrives.
                    if restored == .controlSpaceWithStandIn {
                        #expect(StandInTap.step(chord: .working, after).doubleTap == nil)
                    }
                }
            }
        }
    }
}
