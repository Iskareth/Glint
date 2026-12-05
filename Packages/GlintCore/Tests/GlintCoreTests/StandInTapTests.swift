//  StandInTapTests.swift — the double tap of ⌃ opens Glint until a press of
//  the invoke chord has reached it, and only until then (owner, 2026-11-16;
//  DESIGN decision 280).
//
//  The owner's Mac, measured: `KeyboardShortcuts_invokeGlint` = ⌃Space,
//  `invoke.controlSpaceMigrated` = 1, `invoke.doubleTap` = off, no ⌃Space
//  press ever received — no keyboard way in. It must come out of the next
//  launch with ⌃⌃ on, and lose it only when a ⌃Space press arrives.
//
//  Every store test builds its own defaults suite (`Suite`,
//  `PreferenceStoreTests`); none touches the owner's domain.

import Foundation
import Testing
@testable import GlintCore

private typealias S = StandInTap.State
private let taps: [DoubleTapModifier?] = [nil] + DoubleTapModifier.allCases.map(Optional.some)
private let marks: [StandInTapMark?] = [nil] + StandInTapMark.allCases.map(Optional.some)
private let controlSpaceID = KeyboardAccess.chordID(carbonKeyCode: 49, carbonModifiers: 4096)

// MARK: - The rule

/// A chord no press of which has arrived, and nothing else a keyboard way in:
/// the tap of ⌃, marked as Glint's.
@Test func anUnprovenChordWithNoTapTurnsControlOn() {
    #expect(StandInTap.step(chord: .unproven, S(doubleTap: nil, mark: nil)) == S(doubleTap: .control, mark: .glint))
    // A mark of Glint's with the tap gone — not the user's doing — puts it back.
    #expect(StandInTap.step(chord: .unproven, S(doubleTap: nil, mark: .glint)) == S(doubleTap: .control, mark: .glint))
}

/// A tap the user chose while the chord was unproven, or their no, is never
/// turned on or off on the chord's account — spark only included.
@Test func theUsersChoiceWhileUnprovenStands() {
    for mark in [StandInTapMark.user, .declined] {
        for tap in taps {
            #expect(StandInTap.step(chord: .unproven, S(doubleTap: tap, mark: mark)) == S(doubleTap: tap, mark: mark),
                    "\(mark), \(tap?.symbol ?? "off")")
        }
    }
}

/// Any tap on is a way in already: nothing changes while the chord is
/// unproven.
@Test func aTapAlreadyOnIsLeftAlone() {
    for tap in DoubleTapModifier.allCases {
        for mark in marks {
            #expect(StandInTap.step(chord: .unproven, S(doubleTap: tap, mark: mark)) == S(doubleTap: tap, mark: mark))
        }
    }
}

/// A press has arrived: Glint's own ⌃ goes; a tap the user changed — any
/// other key — stays; every mark goes.
@Test func aWorkingChordTakesBackOnlyGlintsOwnTap() {
    #expect(StandInTap.step(chord: .working, S(doubleTap: .control, mark: .glint)) == S(doubleTap: nil, mark: nil))
    for tap in taps where tap != .control {
        #expect(StandInTap.step(chord: .working, S(doubleTap: tap, mark: .glint)) == S(doubleTap: tap, mark: nil),
                "\(tap?.symbol ?? "off") was Glint's to change")
    }
    for mark in [StandInTapMark.user, .declined] {
        for tap in taps {
            #expect(StandInTap.step(chord: .working, S(doubleTap: tap, mark: mark)) == S(doubleTap: tap, mark: nil))
        }
    }
    for tap in taps {
        #expect(StandInTap.step(chord: .working, S(doubleTap: tap, mark: nil)) == S(doubleTap: tap, mark: nil))
    }
}

/// No chord stored: the tap may be the only keyboard way in, so nothing
/// changes — not even Glint's own.
@Test func noChordChangesNothing() {
    for tap in taps {
        for mark in marks {
            #expect(StandInTap.step(chord: .none, S(doubleTap: tap, mark: mark)) == S(doubleTap: tap, mark: mark))
        }
    }
}

/// Glint's own tap goes only when a press has arrived: over every starting
/// point, a tap that was on is off after a step only with the chord working,
/// and only when it was Glint's ⌃.
@Test func onlyAPressTakesTheStandInAway() {
    for chord in InvokeChordState.allCases {
        for tap in taps {
            for mark in marks {
                let after = StandInTap.step(chord: chord, S(doubleTap: tap, mark: mark))
                if tap != nil, after.doubleTap != tap {
                    #expect(chord == .working && mark == .glint && tap == .control && after.doubleTap == nil,
                            "\(chord), \(tap?.symbol ?? "off"), \(mark?.rawValue ?? "none") lost its tap")
                }
                if tap == nil, let on = after.doubleTap {
                    #expect(on == .control && after.mark == .glint && chord == .unproven)
                }
            }
        }
    }
}

/// DESIGN 142, over every starting point: after a step there is a keyboard
/// way in — unless the user chose spark only while the chord was unproven,
/// or had none before with no chord stored.
@Test func theStepNeverLeavesNoKeyboardWayInUnasked() {
    for chord in InvokeChordState.allCases {
        for tap in taps {
            for mark in marks {
                let after = StandInTap.step(chord: chord, S(doubleTap: tap, mark: mark))
                let way = KeyboardAccess.hasKeyboardWayIn(doubleTap: after.doubleTap, chord: chord)
                let usersOwn = chord == .unproven && tap == nil && (mark == .user || mark == .declined)
                let noneBefore = chord == .none && tap == nil
                if !usersOwn, !noneBefore {
                    #expect(way, "\(chord), \(tap?.symbol ?? "off"), \(mark?.rawValue ?? "none"): no way in")
                }
            }
        }
    }
}

/// Twice is once: a step over its own result changes nothing.
@Test func theStepIsIdempotent() {
    for chord in InvokeChordState.allCases {
        for tap in taps {
            for mark in marks {
                let once = StandInTap.step(chord: chord, S(doubleTap: tap, mark: mark))
                #expect(StandInTap.step(chord: chord, once) == once)
            }
        }
    }
}

/// A change of the user's while the chord is unproven makes the tap theirs;
/// a `declined` stays declined; with the chord working or absent there is
/// nothing to remember.
@Test func theUsersOwnChangeMarksTheTapTheirs() {
    for mark in marks {
        let unproven = StandInTap.markAfterUserChoice(chord: .unproven, mark: mark)
        #expect(unproven == (mark == .declined ? .declined : .user), "\(mark?.rawValue ?? "none")")
        #expect(StandInTap.markAfterUserChoice(chord: .working, mark: mark) == nil)
        #expect(StandInTap.markAfterUserChoice(chord: .none, mark: mark) == nil)
    }
}

/// The user's no keeps a tap for good — ⌃ when none was on, theirs when one
/// was — and marks it declined.
@Test func sayingNoKeepsATapForGood() {
    for tap in taps {
        for mark in marks {
            let after = StandInTap.decline(S(doubleTap: tap, mark: mark))
            #expect(after == S(doubleTap: tap ?? .control, mark: .declined))
            // And nothing takes it while the chord is unproven.
            #expect(StandInTap.step(chord: .unproven, after) == after)
        }
    }
}

// MARK: - The store

/// The owner's Mac as measured: ⌃Space stored, the move run, the tap off,
/// no press received. The next launch turns ⌃⌃ on, marked Glint's — and the
/// first ⌃Space press that arrives turns it off again.
@MainActor
@Test func theOwnersMacGetsControlControlBack() throws {
    let suite = try Suite()
    defer { suite.remove() }
    suite.defaults.set(true, forKey: GlintPreferenceKey.invokeDefaultMigrated.rawValue)
    suite.defaults.set("off", forKey: GlintPreferenceKey.doubleTap.rawValue)
    let store = suite.store()
    #expect(store.snapshot.doubleTap == nil)
    #expect(!store.isChordSeenWorking(controlSpaceID))

    let repaired = store.applyStandInTap(chord: .unproven)
    #expect(repaired == S(doubleTap: .control, mark: .glint))
    #expect(suite.defaults.string(forKey: GlintPreferenceKey.doubleTap.rawValue) == "control")
    #expect(suite.defaults.string(forKey: GlintPreferenceKey.standInTap.rawValue) == "glint")
    #expect(suite.store().snapshot.doubleTap == .control)
    #expect(suite.store().applyStandInTap(chord: .unproven) == nil, "a second launch changed something")

    // The first ⌃Space press that reaches Glint.
    suite.store().recordChordSeenWorking(controlSpaceID)
    #expect(suite.store().isChordSeenWorking(controlSpaceID))
    let proven = suite.store().applyStandInTap(chord: .working)
    #expect(proven == S(doubleTap: nil, mark: nil))
    #expect(suite.store().snapshot.doubleTap == nil)
    #expect(suite.defaults.object(forKey: GlintPreferenceKey.standInTap.rawValue) == nil, "the mark outlived the press")
}

/// Seen working is per chord: another chord recorded in ⌃Space's place is
/// unproven, and a damaged value is no chord seen.
@MainActor
@Test func seenWorkingIsPerChord() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = suite.store()
    store.recordChordSeenWorking(controlSpaceID)
    #expect(store.chordSeenWorking == "49:4096")
    #expect(!store.isChordSeenWorking(KeyboardAccess.chordID(carbonKeyCode: 40, carbonModifiers: 2304)))
    for damage in [3, true, ["49:4096"]] as [Any] {
        suite.defaults.set(damage, forKey: GlintPreferenceKey.chordSeenWorking.rawValue)
        #expect(!suite.store().isChordSeenWorking(controlSpaceID), "\(damage)")
    }
}

/// The user turns the tap off while the chord is unproven (D15 lets them,
/// with the spark on): the mark says so, and nothing turns ⌃ on again.
@MainActor
@Test func aTapTurnedOffWhileUnprovenStaysOff() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = suite.store()
    store.applyStandInTap(chord: .unproven)
    store.chooseDoubleTap(nil, chord: .unproven)
    #expect(store.standInTapMark == .user)
    #expect(store.snapshot.doubleTap == nil)
    #expect(store.applyStandInTap(chord: .unproven) == nil, "Glint fought the user's choice")

    // A ⌥ chosen while unproven is theirs: once the chord works, it stays.
    store.chooseDoubleTap(.option, chord: .unproven)
    #expect(store.applyStandInTap(chord: .working) == S(doubleTap: .option, mark: nil))
    #expect(store.snapshot.doubleTap == .option)
}

/// A choice with the chord working leaves no mark — and clears Glint's, so
/// the tap is the user's from then on.
@MainActor
@Test func aChoiceWithTheChordWorkingLeavesNoMark() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = suite.store()
    store.applyStandInTap(chord: .unproven)
    store.chooseDoubleTap(.control, chord: .working)
    #expect(store.standInTapMark == nil)
    #expect(store.applyStandInTap(chord: .working) == nil, "the user's ⌃ was taken as Glint's")
    #expect(store.snapshot.doubleTap == .control)
}

/// The user's no: ⌃ on for good, declined; stored, and kept while unproven.
@MainActor
@Test func sayingNoIsStored() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = suite.store()
    #expect(store.keepMacOSShortcut() == S(doubleTap: .control, mark: .declined))
    #expect(suite.store().standInTapMark == .declined)
    #expect(suite.store().snapshot.doubleTap == .control)
    #expect(suite.store().applyStandInTap(chord: .unproven) == nil)
}

/// A mark Glint never writes — another word, a number — reads as none: an
/// unproven chord then turns ⌃ on, never off, so damage only adds a way in.
@MainActor
@Test func aDamagedMarkReadsAsNone() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let damages: [Any] = ["Glint", "", "off", 3, true]
    for damage in damages {
        suite.defaults.set(damage, forKey: GlintPreferenceKey.standInTap.rawValue)
        #expect(suite.store().standInTapMark == nil, "\(damage)")
    }
    suite.defaults.set("off", forKey: GlintPreferenceKey.doubleTap.rawValue)
    #expect(suite.store().applyStandInTap(chord: .unproven) == S(doubleTap: .control, mark: .glint))
}

/// Each mark round-trips as its word, and none removes the key.
@MainActor
@Test func theMarkRoundTrips() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = suite.store()
    store.setStandInTapMark(.glint)
    #expect(store.standInTapMark == .glint)
    store.setStandInTapMark(nil)
    #expect(suite.defaults.object(forKey: GlintPreferenceKey.standInTap.rawValue) == nil)
    for mark in StandInTapMark.allCases {
        store.setStandInTapMark(mark)
        #expect(suite.defaults.string(forKey: GlintPreferenceKey.standInTap.rawValue) == mark.rawValue)
    }
}

/// The launch's decision is stored in one go: only what changed, and an
/// unchanged state writes nothing.
@MainActor
@Test func theLaunchsDecisionIsStoredAsOne() throws {
    let suite = try Suite()
    defer { suite.remove() }
    let store = suite.store()
    store.storeStandInTap(S(doubleTap: .control, mark: .glint))
    #expect(store.standInTapState == S(doubleTap: .control, mark: .glint))
    store.storeStandInTap(S(doubleTap: .control, mark: .glint))
    #expect(suite.defaults.string(forKey: GlintPreferenceKey.doubleTap.rawValue) == "control")
    store.storeStandInTap(S(doubleTap: nil, mark: nil))
    #expect(store.standInTapState == S(doubleTap: nil, mark: nil))
    #expect(suite.defaults.object(forKey: GlintPreferenceKey.standInTap.rawValue) == nil)
}
