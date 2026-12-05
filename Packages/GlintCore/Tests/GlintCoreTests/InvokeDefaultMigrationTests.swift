//  InvokeDefaultMigrationTests.swift — the one-time move to ⌃Space (owner,
//  2026-11-12; DESIGN decisions 251 and 252).
//
//  A Mac that ran the old default stores `invoke.doubleTap = shift` and no
//  chord — the owner's does. Once, behind its own flag, such a Mac gets ⌃Space
//  stored and its ⇧ gives way; a Mac that recorded a chord of its own keeps
//  it and its tap. The rule the move must never break is DESIGN 142's: Glint
//  is never left with no keyboard way in, so a ⇧ is turned off only once
//  ⌃Space is a way in — stored, and seen working; until a ⌃Space press has
//  reached Glint, the double tap of ⌃ stands in for it (decision 280).
//
//  Every test builds its own defaults suite; none touches the owner's
//  `com.iskareth.glint` domain. The chord itself is KeyboardShortcuts', which
//  this module cannot write: the store is handed a closure that stores it and
//  says whether it did, as App's does (`ShortcutSettings.launch`).

import Foundation
import Testing
@testable import GlintCore

/// The stored double tap's raw object, as the move left it. The suite is
/// `PreferenceStoreTests`' `Suite`: a fixed name per test and per checkout.
@MainActor
private func storedTap(_ suite: Suite) -> Any? {
    suite.defaults.object(forKey: GlintPreferenceKey.doubleTap.rawValue)
}

/// ⌃Space's id as the store remembers a chord seen working.
private let controlSpaceID = KeyboardAccess.chordID(carbonKeyCode: 49, carbonModifiers: 4096)

/// A stand-in for KeyboardShortcuts: what App's closure would leave behind.
@MainActor
private final class FakeChordStore {
    var stored = false
    var calls = 0
    var succeeds = true

    func store() -> Bool {
        calls += 1
        if succeeds { stored = true }
        return succeeds
    }
}

// MARK: - The rule, as a value

/// What happens to the tap, given what is stored and whether ⌃Space now is
/// — and has been seen working.
@Test func theTapChangesOnlyFromTheOldDefault() {
    typealias M = InvokeDefaultMigration
    #expect(M.tapChange(storedDoubleTap: "shift", defaultChord: .working) == .turnOff)
    for kept in ["control", "option", "command", "off"] {
        #expect(M.tapChange(storedDoubleTap: kept, defaultChord: .working) == .keep, "\(kept)")
    }
    // Absent already reads as the new default, off: nothing to write.
    #expect(M.tapChange(storedDoubleTap: nil, defaultChord: .working) == .keep)
    // ⌃Space could not be stored: a ⇧ stays on, and a Mac that stored no tap
    // — on the old default, ⇧ — keeps one.
    #expect(M.tapChange(storedDoubleTap: "shift", defaultChord: .none) == .keep)
    #expect(M.tapChange(storedDoubleTap: nil, defaultChord: .none) == .turnOnShift)
    #expect(M.tapChange(storedDoubleTap: "off", defaultChord: .none) == .keep)
}

/// ⌃Space stored but never received is no way in (decision 280): the old
/// default's ⇧, stored or absent, gives way to the double tap of ⌃; a tap the
/// user chose stays, and an explicit Off is the stand-in step's to judge.
@Test func anUnprovenControlSpaceTakesTheOldDefaultsPlaceWithControl() {
    typealias M = InvokeDefaultMigration
    #expect(M.tapChange(storedDoubleTap: "shift", defaultChord: .unproven) == .standInTap)
    #expect(M.tapChange(storedDoubleTap: nil, defaultChord: .unproven) == .standInTap)
    for kept in ["control", "option", "command", "off"] {
        #expect(M.tapChange(storedDoubleTap: kept, defaultChord: .unproven) == .keep, "\(kept)")
    }
}

// MARK: - The owner's Mac

/// `invoke.doubleTap = shift` and no chord: ⌃Space is stored, once, and —
/// no ⌃Space press having reached Glint yet — ⇧ gives way to the double tap
/// of ⌃, Glint's, which the first ⌃Space press turns off: the move's end
/// state, ⌃Space and no tap.
@MainActor
@Test func theOwnersMacMovesToControlSpaceOnce() throws {
    let suite = try Suite()
    defer { suite.remove() }
    suite.defaults.set("shift", forKey: GlintPreferenceKey.doubleTap.rawValue)
    let chord = FakeChordStore()

    #expect(!suite.store().invokeDefaultMigrated)
    let outcome = suite.store().migrateInvokeDefaultOnce(invokeChordStored: chord.stored, defaultChordID: controlSpaceID,
                                                         storeDefaultChord: chord.store)
    #expect(outcome == .defaultChordStoredWithStandIn)
    #expect(chord.stored && chord.calls == 1)
    #expect(storedTap(suite) as? String == "control")
    #expect(suite.store().standInTapMark == .glint)
    #expect(suite.store().invokeDefaultMigrated)

    // The first ⌃Space press that reaches Glint.
    suite.store().recordChordSeenWorking(controlSpaceID)
    #expect(suite.store().applyStandInTap(chord: .working) == StandInTap.State(doubleTap: nil, mark: nil))
    #expect(suite.store().snapshot.doubleTap == nil)

    // Once: the user turns ⇧ back on, and nothing turns it off again.
    suite.store().setDoubleTap(.shift)
    let again = suite.store().migrateInvokeDefaultOnce(invokeChordStored: chord.stored, defaultChordID: controlSpaceID,
                                                       storeDefaultChord: chord.store)
    #expect(again == .alreadyRun)
    #expect(chord.calls == 1, "the chord was stored a second time")
    #expect(suite.store().snapshot.doubleTap == .shift)
}

/// A ⌃Space already seen working — a press of it reached Glint before — is a
/// way in on its own: ⇧ is turned off outright, and nothing stands in.
@MainActor
@Test func aControlSpaceSeenWorkingTurnsShiftOff() throws {
    let suite = try Suite()
    defer { suite.remove() }
    suite.defaults.set("shift", forKey: GlintPreferenceKey.doubleTap.rawValue)
    suite.store().recordChordSeenWorking(controlSpaceID)
    let chord = FakeChordStore()
    #expect(suite.store().migrateInvokeDefaultOnce(invokeChordStored: false, defaultChordID: controlSpaceID,
                                                   storeDefaultChord: chord.store)
        == .defaultChordStored(tapTurnedOff: true))
    #expect(storedTap(suite) as? String == "off")
    #expect(suite.store().standInTapMark == nil)
}

/// Once even after the user cleared ⌃Space: the flag, not the chord's
/// absence, says the move is done.
@MainActor
@Test func aClearedControlSpaceDoesNotComeBack() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let chord = FakeChordStore()
    _ = suite.store().migrateInvokeDefaultOnce(invokeChordStored: false, defaultChordID: controlSpaceID,
                                               storeDefaultChord: chord.store)
    #expect(chord.calls == 1)
    chord.stored = false
    #expect(suite.store().migrateInvokeDefaultOnce(invokeChordStored: false, defaultChordID: controlSpaceID,
                                                   storeDefaultChord: chord.store)
        == .alreadyRun)
    #expect(chord.calls == 1)
}

/// A new Mac stores nothing before the first launch: it gets ⌃Space, and —
/// until a ⌃Space press reaches Glint — the double tap of ⌃ beside it, so the
/// first minute after install works wherever macOS takes ⌃Space.
@MainActor
@Test func aNewMacGetsControlSpaceAndTheStandIn() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let chord = FakeChordStore()
    let outcome = suite.store().migrateInvokeDefaultOnce(invokeChordStored: false, defaultChordID: controlSpaceID,
                                                         storeDefaultChord: chord.store)
    #expect(outcome == .defaultChordStoredWithStandIn)
    #expect(chord.stored)
    #expect(suite.store().snapshot.doubleTap == .control)
    #expect(suite.store().standInTapMark == .glint)
}

/// A chord the user recorded is theirs: kept, with their tap as it is.
@MainActor
@Test func aRecordedChordKeepsItsTap() throws {
    let suite = try Suite()
    defer { suite.remove() }
    suite.defaults.set("shift", forKey: GlintPreferenceKey.doubleTap.rawValue)
    let chord = FakeChordStore()
    chord.stored = true
    let outcome = suite.store().migrateInvokeDefaultOnce(invokeChordStored: true, defaultChordID: controlSpaceID,
                                                         storeDefaultChord: chord.store)
    #expect(outcome == .chordKept)
    #expect(chord.calls == 0, "a recorded chord was overwritten")
    #expect(storedTap(suite) as? String == "shift")
    #expect(suite.store().invokeDefaultMigrated)
}

/// Another tap the user chose stays on beside ⌃Space, unmarked: it is theirs,
/// and a way in already.
@MainActor
@Test func aChosenTapStaysBesideControlSpace() throws {
    for kept in DoubleTapModifier.allCases where kept != .shift {
        let suite = try Suite(test: "aChosenTapStaysBesideControlSpace\(kept.rawValue)")
        defer { suite.remove() }
        suite.defaults.set(kept.rawValue, forKey: GlintPreferenceKey.doubleTap.rawValue)
        let chord = FakeChordStore()
        #expect(suite.store().migrateInvokeDefaultOnce(invokeChordStored: false, defaultChordID: controlSpaceID,
                                                       storeDefaultChord: chord.store)
            == .defaultChordStored(tapTurnedOff: false))
        #expect(suite.store().snapshot.doubleTap == kept)
        #expect(suite.store().standInTapMark == nil)
    }
}

/// ⌃Space could not be stored: ⇧ is not turned off, a Mac with no tap stored
/// keeps the ⇧ it had, and the move is tried again at the next launch.
@MainActor
@Test func aChordThatWasNotStoredTurnsNothingOff() throws {
    let suite = try Suite()
    defer { suite.remove() }
    suite.defaults.set("shift", forKey: GlintPreferenceKey.doubleTap.rawValue)
    let chord = FakeChordStore()
    chord.succeeds = false
    #expect(suite.store().migrateInvokeDefaultOnce(invokeChordStored: false, defaultChordID: controlSpaceID,
                                                   storeDefaultChord: chord.store)
        == .defaultChordNotStored)
    #expect(suite.store().snapshot.doubleTap == .shift)
    #expect(!suite.store().invokeDefaultMigrated, "a move that did not happen was marked done")

    suite.defaults.removeObject(forKey: GlintPreferenceKey.doubleTap.rawValue)
    _ = suite.store().migrateInvokeDefaultOnce(invokeChordStored: false, defaultChordID: controlSpaceID,
                                               storeDefaultChord: chord.store)
    #expect(suite.store().snapshot.doubleTap == .shift, "no chord and no tap: Glint had no keyboard way in")

    chord.succeeds = true
    #expect(suite.store().migrateInvokeDefaultOnce(invokeChordStored: false, defaultChordID: controlSpaceID,
                                                   storeDefaultChord: chord.store)
        == .defaultChordStoredWithStandIn)
    #expect(suite.store().snapshot.doubleTap == .control)
    #expect(suite.store().invokeDefaultMigrated)
}

/// DESIGN 142's rule, over every starting point: whatever was stored, whether
/// or not ⌃Space could be stored and whether or not it had been seen working,
/// a Mac that had a keyboard way in before the move — on the old default, an
/// absent tap was ⇧ — has one after, a chord no press of which has reached
/// Glint not counted (`KeyboardAccess`). A chord of the user's own is kept as
/// it is; whether it has reached Glint is the stand-in step's
/// (`StandInTapTests`), which runs after the move at every launch.
@MainActor
@Test func theMoveNeverLeavesNoKeyboardWayIn() throws {
    let taps: [String?] = [nil, "shift", "control", "option", "command", "off", "fn"]
    var index = 0
    for tap in taps {
        for chordBefore in [false, true] {
            for succeeds in [false, true] {
                for seen in [false, true] {
                    index += 1
                    let suite = try Suite(test: "theMoveNeverLeavesNoKeyboardWayIn\(index)")
                    defer { suite.remove() }
                    if let tap { suite.defaults.set(tap, forKey: GlintPreferenceKey.doubleTap.rawValue) }
                    if seen { suite.store().recordChordSeenWorking(controlSpaceID) }
                    let chord = FakeChordStore()
                    chord.stored = chordBefore
                    chord.succeeds = succeeds
                    // Before the move, on the old build: absent read as ⇧.
                    let tapBefore = tap.map { $0 != "off" } ?? true
                    _ = suite.store().migrateInvokeDefaultOnce(invokeChordStored: chordBefore,
                                                             defaultChordID: controlSpaceID,
                                                             storeDefaultChord: chord.store)
                    let chordAfter: InvokeChordState = chordBefore ? .working
                        : InvokeChordState(stored: chord.stored, seenWorking: seen)
                    let after = KeyboardAccess.hasKeyboardWayIn(doubleTap: suite.store().snapshot.doubleTap,
                                                                chord: chordAfter)
                    if chordBefore || tapBefore {
                        #expect(after, "tap \(tap ?? "absent"), chord \(chordBefore), stored \(succeeds), seen \(seen)")
                    }
                }
            }
        }
    }
}

/// The flag's key is the table's, and holds a switch.
@MainActor
@Test func theFlagIsAStoredSwitch() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let chord = FakeChordStore()
    _ = suite.store().migrateInvokeDefaultOnce(invokeChordStored: false, defaultChordID: controlSpaceID, storeDefaultChord: chord.store)
    let flag = suite.defaults.object(forKey: GlintPreferenceKey.invokeDefaultMigrated.rawValue) as? NSNumber
    #expect(flag.map { CFGetTypeID($0) == CFBooleanGetTypeID() && $0.boolValue } == true)
    #expect(GlintPreferenceKey.invokeDefaultMigrated.rawValue == "invoke.controlSpaceMigrated")
}
