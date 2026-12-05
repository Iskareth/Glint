//  ObsidianMotionTests.swift — the companion's one movement (DESIGN §13, D8).
//
//  Two layers are held: the change as values (`stepChange`), and the
//  transition the window applies (`stepTransition`), read through the same
//  phase functions its body draws — so a transition that ignored Reduce
//  Motion goes red here even while the values stay right.

import SwiftUI
import Testing
@testable import GlintUI

@Test func aStepChangeRisesAndCrossFadesOnTheSpring() {
    let change = ObsidianMotion.stepChange(reduceMotion: false)
    #expect(change.rise == 8)
    #expect(change.crossFades)
    #expect(change.springs)
    #expect(ObsidianMotion.stepAnimation(reduceMotion: false) == Tokens.Motion.spring)
}

@Test func reduceMotionRemovesTheRiseAndKeepsTheFade() {
    let change = ObsidianMotion.stepChange(reduceMotion: true)
    #expect(change.rise == 0, "Reduce Motion still moves the content")
    #expect(change.crossFades, "Reduce Motion lost the cross-fade, which is not motion")
    #expect(!change.springs)
    #expect(ObsidianMotion.stepAnimation(reduceMotion: true) == Tokens.Motion.quick)
}

@Test func theTransitionRisesOnTheWayInAndFadesBothWays() {
    let transition = ObsidianMotion.stepTransition(reduceMotion: false)
    #expect(transition.rise == ObsidianMotion.stepRise)
    #expect(transition.offset(in: .willAppear) == 8, "the incoming content does not rise into place")
    #expect(transition.offset(in: .identity) == 0)
    #expect(transition.offset(in: .didDisappear) == 0, "the outgoing content moves; it should fade where it is")
    #expect(transition.opacity(in: .willAppear) == 0)
    #expect(transition.opacity(in: .identity) == 1)
    #expect(transition.opacity(in: .didDisappear) == 0)
}

@Test func reduceMotionsTransitionIsACrossFadeOnly() {
    let transition = ObsidianMotion.stepTransition(reduceMotion: true)
    #expect(transition.rise == 0, "the transition still rises under Reduce Motion")
    for phase in [TransitionPhase.willAppear, .identity, .didDisappear] {
        #expect(transition.offset(in: phase) == 0, "the content moves in \(phase) under Reduce Motion")
    }
    #expect(transition.opacity(in: .willAppear) == 0, "Reduce Motion lost the fade in")
    #expect(transition.opacity(in: .didDisappear) == 0, "Reduce Motion lost the fade out")
}
