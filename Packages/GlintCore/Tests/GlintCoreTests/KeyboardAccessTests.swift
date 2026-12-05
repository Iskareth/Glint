//  KeyboardAccessTests.swift — a chord is a keyboard way in only once a press
//  of it has reached Glint (owner, 2026-11-16; DESIGN decisions 280 and 281).
//
//  Measured with the same macOS setting on two Macs: macOS 15.7 took every
//  ⌃Space press, macOS 27.2.1 let them through — and KeyboardShortcuts'
//  `isTakenBySystem` said "taken" on both. Only a press that arrives counts.

import Testing
@testable import GlintCore

/// A double tap is a way in; a chord is one only once a press of it has
/// reached Glint. The table, whole.
@Test func aChordCountsOnlyOnceAPressHasArrived() {
    for chord in InvokeChordState.allCases {
        for tap in [nil] + DoubleTapModifier.allCases.map(Optional.some) {
            let expected = tap != nil || chord == .working
            #expect(KeyboardAccess.hasKeyboardWayIn(doubleTap: tap, chord: chord) == expected,
                    "\(chord), tap \(tap?.symbol ?? "off")")
        }
    }
    // The owner's old Mac on 2026-11-12: ⌃Space stored, never received, the
    // tap off — no keyboard way in.
    #expect(!KeyboardAccess.hasKeyboardWayIn(doubleTap: nil, chord: .unproven))
    #expect(KeyboardAccess.hasKeyboardWayIn(doubleTap: nil, chord: .working))
    #expect(!KeyboardAccess.hasKeyboardWayIn(doubleTap: nil, chord: .none))
}

/// Stored, then seen working; seen working with nothing stored is no chord.
@Test func theChordsStateIsStoredThenSeenWorking() {
    #expect(InvokeChordState(stored: false, seenWorking: false) == .none)
    #expect(InvokeChordState(stored: false, seenWorking: true) == .none)
    #expect(InvokeChordState(stored: true, seenWorking: false) == .unproven)
    #expect(InvokeChordState(stored: true, seenWorking: true) == .working)
}

/// The tap that stands in is ⌃, the owner's choice of 2026-11-16 — not ⇧,
/// which he rejected on 2026-11-12.
@Test func theFallbackTapIsControl() {
    #expect(KeyboardAccess.fallbackTap == .control)
}

/// A chord is remembered by its key code and modifiers: ⌃Space is `49:4096`,
/// and another chord is another id.
@Test func aChordIsRememberedByItsKeys() {
    #expect(KeyboardAccess.chordID(carbonKeyCode: 49, carbonModifiers: 4096) == "49:4096")
    #expect(KeyboardAccess.chordID(carbonKeyCode: 49, carbonModifiers: 2048)
        != KeyboardAccess.chordID(carbonKeyCode: 49, carbonModifiers: 4096))
    #expect(KeyboardAccess.chordID(carbonKeyCode: 40, carbonModifiers: 4096)
        != KeyboardAccess.chordID(carbonKeyCode: 49, carbonModifiers: 4096))
}

/// The way in a sentence names: the chord once it has reached Glint; before
/// that the tap, with the chord to try; the tap alone; the chord when there
/// is nothing else.
@Test func theWayInNamedIsTheOneThatWorks() {
    let controlSpace = ChordLabel(modifiers: ["⌃"], key: "Space")
    #expect(KeyboardAccess.wayInNow(chord: controlSpace, chordWorking: true, doubleTap: .control)
        == .chord(controlSpace))
    #expect(KeyboardAccess.wayInNow(chord: controlSpace, chordWorking: false, doubleTap: .control)
        == .doubleTapTryingChord(.control, controlSpace))
    #expect(KeyboardAccess.wayInNow(chord: controlSpace, chordWorking: false, doubleTap: nil) == .chord(controlSpace))
    #expect(KeyboardAccess.wayInNow(chord: nil, chordWorking: false, doubleTap: .option) == .doubleTap(.option))
    #expect(KeyboardAccess.wayInNow(chord: nil, chordWorking: true, doubleTap: .option) == .doubleTap(.option))
    #expect(KeyboardAccess.wayInNow(chord: nil, chordWorking: false, doubleTap: nil) == nil)
}

/// The hot key is registered again only when macOS's list lets go of it.
@Test func theHotKeyIsRegisteredAgainOnlyOnRelease() {
    #expect(KeyboardAccess.registersAgain(heldBefore: true, heldNow: false))
    #expect(!KeyboardAccess.registersAgain(heldBefore: true, heldNow: true))
    #expect(!KeyboardAccess.registersAgain(heldBefore: false, heldNow: false))
    #expect(!KeyboardAccess.registersAgain(heldBefore: false, heldNow: true))
}
