//  GeneralStateTests.swift — the spark's settings as General writes and
//  applies them (D9, D10), in a throwaway defaults suite, never the owner's.

import Foundation
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

/// Records what the pane asked App to do.
@MainActor
private final class RecordingActions: GeneralActions {
    var placements: [SparkPlacement] = []
    var timings: [SparkTiming] = []
    var retries = 0
    /// What App does while it retries: `HotkeyController.retryRegistration`
    /// reports the chord's health before it returns.
    var onRetry: () -> Void = {}

    func setOpenAtLogin(_: Bool) {}
    func openLoginItems() {}
    func chooseDoubleTap(_: DoubleTapModifier?) {}
    func setSparkShown(_: Bool) {}
    func applySparkPlacement(_ placement: SparkPlacement) { placements.append(placement) }
    func applySparkTiming(_ timing: SparkTiming) { timings.append(timing) }
    func setCaptureShortcutEnabled(_: Bool) {}
    func retryShortcutRegistration() {
        retries += 1
        onRetry()
    }
    func showPermissions() {}
    var keyboardSettingsOpened = 0
    func openKeyboardSettings() { keyboardSettingsOpened += 1 }
    var keptMacOSShortcut = 0
    func keepMacOSShortcut() { keptMacOSShortcut += 1 }
}

/// A state over the calling test's own suite (`withScratchDefaults`), with
/// its actions; the suite is emptied when `body` ends.
@MainActor
private func withState(test: String = #function,
                       _ body: (GeneralState, PreferenceStore, RecordingActions) throws -> Void) rethrows
{
    try withScratchDefaults(test: test) { defaults in
        let store = PreferenceStore(defaults: defaults, simulated: false)
        let state = GeneralState(preferences: store,
                                 loginRow: LaunchAtLogin.row(status: .notRegistered, location: .applications),
                                 sparkShown: true, captureEnabled: false)
        let actions = RecordingActions()
        state.actions = actions
        try body(state, store, actions)
    }
}

/// A slider's value is snapped before anything sees it, and moving one
/// slider leaves the other where it was: the stored timing and the one the
/// spark runs with are the same, snapped value.
@MainActor
@Test func theSparkSlidersSnap() {
    withState { state, store, actions in
        state.setStay(milliseconds: 4_700)
        #expect(state.sparkTiming == SparkTiming(delayMilliseconds: 300, stayMilliseconds: 4_500))
        state.setDelay(milliseconds: 312)
        #expect(state.sparkTiming.delayMilliseconds == 300, "no change: 312 snaps back to 300")
        state.setDelay(milliseconds: 337.6)
        #expect(state.sparkTiming == SparkTiming(delayMilliseconds: 350, stayMilliseconds: 4_500))
        #expect(store.snapshot.sparkTiming == state.sparkTiming)
        #expect(actions.timings == [SparkTiming(delayMilliseconds: 300, stayMilliseconds: 4_500),
                                    SparkTiming(delayMilliseconds: 350, stayMilliseconds: 4_500)])
        state.setStay(milliseconds: 60_000)
        #expect(state.sparkTiming.stayMilliseconds == 10_000)
        #expect(state.sparkTiming.delayMilliseconds == 350)
    }
}

/// `Reset timing` puts both back, stored and applied.
@MainActor
@Test func resetTimingRestoresTheDefaults() {
    withState { state, store, actions in
        state.setDelay(milliseconds: 800)
        state.setStay(milliseconds: 6_000)
        #expect(!state.timingIsDefault)
        state.resetTiming()
        #expect(state.sparkTiming == .default)
        #expect(state.timingIsDefault)
        #expect(store.snapshot.sparkTiming == .default)
        #expect(actions.timings.last == .default)
    }
}

/// `Where it shows` is written to the store, then applied live; choosing the
/// one in force does neither.
@MainActor
@Test func aPlacementChangeWrites() {
    withState { state, store, actions in
        #expect(store.snapshot.sparkPlacement == .readAndEdit)
        state.setPlacement(.editOnly)
        #expect(state.sparkPlacement == .editOnly)
        #expect(store.snapshot.sparkPlacement == .editOnly)
        #expect(actions.placements == [.editOnly])
        state.setPlacement(.editOnly)
        #expect(actions.placements == [.editOnly])
    }
}

/// The state starts from what is stored.
@MainActor
@Test func theGeneralStateStartsFromTheStore() {
    withScratchDefaults { defaults in
        let store = PreferenceStore(defaults: defaults, simulated: false)
        store.setSparkPlacement(.editOnly)
        store.setSparkTiming(SparkTiming(delayMilliseconds: 600, stayMilliseconds: 5_000))
        store.setDoubleTap(.shift)
        let state = GeneralState(preferences: store,
                                 loginRow: LaunchAtLogin.row(status: .enabled, location: .applications),
                                 sparkShown: false, captureEnabled: true)
        #expect(state.sparkPlacement == .editOnly)
        #expect(state.sparkTiming == SparkTiming(delayMilliseconds: 600, stayMilliseconds: 5_000))
        #expect(state.doubleTap == .shift)
    }
}

/// The lines under the Shortcut panel come in order of urgency — the chord
/// in force's notes after the faults, before the double tap's — the
/// input-source note carries `Open Keyboard Settings` and the double tap's
/// note asking for Permissions that action, and a warning and a refusal are
/// told apart by their glyph.
@MainActor
@Test func theShortcutNoticesComeInOrder() {
    withState { state, _, actions in
        let controlSpace = ChordLabel(modifiers: ["⌃"], key: "Space")
        state.doubleTapNotes = [.dictationControlTwice, .tapNeedsAccessibility]
        state.chordNotes = [.inputSourceShortcut, .codeCompletion(names: ["Xcode"]), .controlSpaceSlip]
        state.updateRegistration(notReceived: true)
        state.invokeAssessment = .warn(.sendNearMiss(dropped: "⇧"))
        state.waysIn = .refuse(.noWayIn)
        state.cleared = [ClearedShortcut(role: .invoke, chord: ChordLabel(modifiers: ["⌘"], key: "J"),
                                         reason: .commandOnly(key: "J"), restored: .chord(controlSpace)),
                         ClearedShortcut(role: .capture, chord: ChordLabel(modifiers: ["⌘"], key: "K"),
                                         reason: .commandOnly(key: "K"), restored: nil)]
        let lines = GeneralNoticeLine.shortcut(state, on: .settings(askShown: false))
        #expect(lines.map(\.sentence) == [
            Copy.Shortcuts.cleared(ChordLabel(modifiers: ["⌘"], key: "J"), role: .invoke,
                                   reason: .commandOnly(key: "J"), restored: .chord(controlSpace)),
            Copy.Shortcuts.sentence(.noWayIn),
            Copy.Shortcuts.sentence(.sendNearMiss(dropped: "⇧")),
            Copy.General.notReceived,
            Copy.Shortcuts.sentence(.inputSourceShortcut),
            Copy.Shortcuts.sentence(.codeCompletion(names: ["Xcode"])),
            Copy.Shortcuts.sentence(.controlSpaceSlip),
            Copy.Shortcuts.sentence(.dictationControlTwice),
            Copy.Shortcuts.sentence(.tapNeedsAccessibility),
        ])
        #expect(lines.map(\.action) == [nil, nil, nil, .tryAgain, .keyboardSettings, nil, nil, nil, .permissions])
        #expect(lines[4].glyph == GeneralNoticeLine.info, "macOS's ⌃Space is a note, never a warning")
        ShortcutNoticeLines.action(.keyboardSettings, state: state)?.perform()
        #expect(actions.keyboardSettingsOpened == 1)
        #expect(lines[1].glyph == GeneralNoticeLine.warning)
        #expect(lines[2].glyph == GeneralNoticeLine.info)
        // The capture chord's clear is said under its own panel.
        #expect(GeneralNoticeLine.capture(state).count == 1)
    }
}

/// A press of ⌃Space is the step's practice only while the step is on screen
/// with Glint's own window in front (decision 256); in any other app — or
/// with the step gone — it opens Glint.
@Test func theChordPracticesOnlyOnTheStepInFront() {
    #expect(GeneralState.practiceTakesChordPress(stepOnScreen: true, companionIsFront: true))
    #expect(!GeneralState.practiceTakesChordPress(stepOnScreen: true, companionIsFront: false))
    #expect(!GeneralState.practiceTakesChordPress(stepOnScreen: false, companionIsFront: true))
    #expect(!GeneralState.practiceTakesChordPress(stepOnScreen: false, companionIsFront: false))
}

/// A chord cleared at launch is named until a window that showed General or
/// the step closes (D41). A window that opened elsewhere first — Welcome,
/// Permissions — keeps it for the menu's `Choose a shortcut…`; what else the
/// window said goes with any close.
@MainActor
@Test func aClearedChordIsNamedUntilAWindowThatShowedItCloses() {
    withState { state, _, _ in
        let chord = ClearedShortcut(role: .invoke, chord: ChordLabel(modifiers: ["⌘"], key: "J"),
                                    reason: .commandOnly(key: "J"), restored: .doubleTap(.control))
        state.cleared = [chord]
        state.invokeAssessment = .refuse(.commandOnlyReturn)
        state.waysIn = .warn(.sparkIsTheOnlyWayIn)
        state.windowClosed()
        #expect(state.cleared == [chord], "a window that never showed General took the cleared chord")
        #expect(state.invokeAssessment == nil)
        #expect(state.waysIn == nil)
        state.shortcutViewShown()
        #expect(state.cleared == [chord], "shown, and still named while the window is open")
        state.windowClosed()
        #expect(state.cleared.isEmpty, "the window that named it closed, and it stays")
    }
}

/// A refused change to the ways in stays on screen while they are not
/// accepted — the sentence that the spark alone is allowed does not replace
/// it — and goes once they are; accepted ways in say nothing (D15).
@MainActor
@Test func aRefusedWayInStaysUntilTheWaysInAreAccepted() {
    withState { state, _, _ in
        state.updateWaysIn(.warn(.sparkIsTheOnlyWayIn))
        #expect(state.waysIn == .warn(.sparkIsTheOnlyWayIn), "the spark alone is not said")
        state.waysIn = .refuse(.noWayIn)
        state.updateWaysIn(.warn(.sparkIsTheOnlyWayIn))
        #expect(state.waysIn == .refuse(.noWayIn), "the spark-only sentence replaced the refusal")
        state.updateWaysIn(.accept)
        #expect(state.waysIn == nil, "accepted ways in still say something")
        state.updateWaysIn(.warn(.sparkIsTheOnlyWayIn))
        #expect(state.waysIn == .warn(.sparkIsTheOnlyWayIn))
    }
}

/// `Try again`, pressed on its own row, is marked before App retries, so a
/// fault reported during the retry already offers the recorder instead; a
/// chord Carbon holds again takes the row away and resets it, so the next
/// fault offers `Try again` afresh.
@MainActor
@Test func aTryAgainThatDoesNotHelpOffersTheRecorder() throws {
    try withState { state, _, actions in
        state.updateRegistration(notReceived: true)
        #expect(state.registrationFault == .notReceived)
        actions.onRetry = { state.updateRegistration(notReceived: true) }
        let tryAgain = try #require(ShortcutNoticeLines.action(.tryAgain, state: state))
        tryAgain.perform()
        #expect(actions.retries == 1)
        #expect(state.registrationFault == .stillNotReceived, "the retry that did not help still offers Try again")
        state.updateRegistration(notReceived: false)
        #expect(state.registrationFault == nil)
        state.updateRegistration(notReceived: true)
        #expect(state.registrationFault == .notReceived, "a new fault after the chord was held offers the recorder")
    }
}

// MARK: - Until ⌃Space has reached Glint (decision 280)

/// The offer stands while ⌃Space is the shortcut, no press of it has reached
/// Glint, the user has not said no and macOS lists it; macOS's list letting
/// go turns it to its follow-up, which stays until a press or the window
/// closes; another chord, or none, has no offer.
@MainActor
@Test func theOfferStandsUntilAPressArrives() {
    withState { state, _, _ in
        #expect(state.controlSpaceAsk == nil)
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: true, seenWorking: false, declined: false)
        #expect(state.controlSpaceAsk == .held)
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: false, seenWorking: false, declined: false)
        #expect(state.controlSpaceAsk == .freed, "macOS's list let go and nothing said to press")
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: false, seenWorking: false, declined: false)
        #expect(state.controlSpaceAsk == .freed)
        // The press arrives: nothing more to offer.
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: false, seenWorking: true, declined: false)
        #expect(state.controlSpaceAsk == nil)
        // Back to an offer, then the window closes: the follow-up goes with it.
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: true, seenWorking: false, declined: false)
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: false, seenWorking: false, declined: false)
        state.windowClosed()
        #expect(state.controlSpaceAsk == nil)
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: false, seenWorking: false, declined: false)
        #expect(state.controlSpaceAsk == nil, "a follow-up for an offer this window never made")
    }
}

/// macOS's list alone is no reason once a press has arrived — macOS 27.2.1
/// lists ⌃Space and lets it through — and there is no offer after the
/// user's no, for another chord, or with macOS's list empty from the start.
@MainActor
@Test func noOfferOnceAPressHasArrivedOrForAnotherChord() {
    withState { state, _, _ in
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: true, seenWorking: true, declined: false)
        #expect(state.controlSpaceAsk == nil, "an offer to free a ⌃Space that already works")
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: false, seenWorking: false, declined: false)
        #expect(state.controlSpaceAsk == nil)
        state.updateControlSpaceAsk(controlSpace: false, heldByMacOS: true, seenWorking: false, declined: false)
        #expect(state.controlSpaceAsk == nil)
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: true, seenWorking: false, declined: true)
        #expect(state.controlSpaceAsk == nil)
    }
}

/// The step leads with the practice: the offer appears only after it has
/// waited for a press; its follow-up at once. General makes it at once.
@MainActor
@Test func theStepWaitsForAPressBeforeTheOffer() {
    #expect(!GeneralState.stepShowsAsk(.held, waited: false), "the settings detour came first")
    #expect(GeneralState.stepShowsAsk(.held, waited: true))
    #expect(GeneralState.stepShowsAsk(.freed, waited: false))
    #expect(!GeneralState.stepShowsAsk(nil, waited: true))
    #expect(GeneralState.askDelay == .seconds(5))
    withState { state, _, _ in
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: true, seenWorking: false, declined: false)
        #expect(!state.stepShowsAsk)
        state.stepWaitedForPress = true
        #expect(state.stepShowsAsk)
        state.windowClosed()
        #expect(!state.stepWaitedForPress, "the wait outlived its window")
    }
}

/// While the offer is on screen, the input-source note under the panel is
/// not said twice; without it, the note is there, with `Open Keyboard
/// Settings`. The double tap's notes go with its row.
@MainActor
@Test func theOfferTakesTheInputSourceNotesPlace() {
    withState { state, _, _ in
        state.chordNotes = [.inputSourceShortcut, .controlSpaceSlip]
        state.doubleTapNotes = [.dictationControlTwice]
        #expect(GeneralNoticeLine.chordNotes(state, askShown: true).map(\.sentence)
            == [Copy.Shortcuts.sentence(.controlSpaceSlip)])
        let lines = GeneralNoticeLine.chordNotes(state, askShown: false)
        #expect(lines.map(\.sentence) == [Copy.Shortcuts.sentence(.inputSourceShortcut),
                                           Copy.Shortcuts.sentence(.controlSpaceSlip)])
        #expect(lines.first?.action == .keyboardSettings)
        #expect(!GeneralNoticeLine.shortcut(state, on: .step(askShown: false, tapRowShown: false)).map(\.sentence)
            .contains(Copy.Shortcuts.sentence(.dictationControlTwice)), "a hidden row's note was said")
        #expect(GeneralNoticeLine.shortcut(state, on: .step(askShown: false, tapRowShown: true)).map(\.sentence)
            .contains(Copy.Shortcuts.sentence(.dictationControlTwice)))
        // On the step the offer is the one thing said about ⌃Space while it
        // stands; General keeps every other note.
        #expect(GeneralNoticeLine.shortcut(state, on: .step(askShown: true, tapRowShown: false)).isEmpty)
        #expect(GeneralNoticeLine.shortcut(state, on: .settings(askShown: true)).map(\.sentence)
            == [Copy.Shortcuts.sentence(.controlSpaceSlip), Copy.Shortcuts.sentence(.dictationControlTwice)])
    }
}

/// What the step teaches: the chord — a press of it is what proves it, and a
/// Carbon chord works before the grant — unless the user kept macOS's
/// shortcut; else the double tap, practised only with the grant; else the
/// spark.
@Test func theStepTeachesTheChordUntilTheUserSaysNo() {
    let controlSpace = ChordLabel(modifiers: ["⌃"], key: "Space")
    func lesson(_ chord: ChordLabel?, kept: Bool, _ tap: DoubleTapModifier?, trusted: Bool) -> StepLesson {
        GeneralState.lesson(chord: chord, keepsMacOSShortcut: kept, doubleTap: tap, trusted: trusted)
    }
    for trusted in [false, true] {
        for tap in [nil, DoubleTapModifier.control] {
            #expect(lesson(controlSpace, kept: false, tap, trusted: trusted) == .chord(controlSpace))
        }
        #expect(lesson(controlSpace, kept: true, nil, trusted: trusted) == .spark)
        #expect(lesson(nil, kept: false, nil, trusted: trusted) == .spark)
    }
    #expect(lesson(controlSpace, kept: true, .control, trusted: true) == .doubleTap(.control))
    #expect(lesson(controlSpace, kept: true, .control, trusted: false) == .doubleTapAfterAccessibility(.control),
            "⌃⌃ was taught as working before the grant")
    #expect(lesson(nil, kept: false, .option, trusted: false) == .doubleTapAfterAccessibility(.option))
}

/// What the offer says works meanwhile never presents the tap as working
/// before the grant: the menu bar until then.
@Test func theMeanwhileNeverPromisesATapBeforeTheGrant() {
    typealias G = GeneralState
    #expect(G.meanwhile(doubleTap: .control, trusted: true, sparkShown: true) == .doubleTap(.control))
    #expect(G.meanwhile(doubleTap: .control, trusted: false, sparkShown: true) == .doubleTapAfterAccessibility(.control))
    #expect(G.meanwhile(doubleTap: nil, trusted: true, sparkShown: true) == .spark)
    #expect(G.meanwhile(doubleTap: nil, trusted: true, sparkShown: false) == .menuBar)
    #expect(G.meanwhile(doubleTap: nil, trusted: false, sparkShown: true) == .menuBar)
    #expect(Copy.General.meanwhile(.doubleTap(.control)) == "Until then, double-tap ⌃ to open Glint.")
    #expect(Copy.General.meanwhile(.doubleTapAfterAccessibility(.control))
        .hasPrefix("Until then, open Glint from the menu bar"))
}

/// A cleared chord's line names the way in that works now, and only a line
/// that named one is renamed.
@MainActor
@Test func aClearedLineFollowsTheWayInNow() {
    withState { state, _, _ in
        let controlSpace = ChordLabel(modifiers: ["⌃"], key: "Space")
        let commandJ = ChordLabel(modifiers: ["⌘"], key: "J")
        state.cleared = [ClearedShortcut(role: .invoke, chord: commandJ, reason: .commandOnly(key: "J"),
                                         restored: .doubleTapTryingChord(.control, controlSpace)),
                         ClearedShortcut(role: .capture, chord: commandJ, reason: .commandOnly(key: "J"), restored: nil)]
        state.updateClearedWayIn(.chord(controlSpace))
        #expect(state.cleared.map(\.restored) == [.chord(controlSpace), nil])
        state.updateClearedWayIn(nil)
        #expect(state.cleared.map(\.restored) == [.chord(controlSpace), nil], "a way in was dropped for none")
    }
}

/// General's `Double tap` row says until when a stand-in tap stays on.
@MainActor
@Test func aStandInTapSaysUntilWhen() {
    withState { state, _, _ in
        let controlSpace = ChordLabel(modifiers: ["⌃"], key: "Space")
        state.invokeChord = controlSpace
        state.doubleTap = .control
        state.tapIsStandIn = true
        #expect(GeneralPane<EmptyView, EmptyView>.doubleTapDetail(state)
            == "Tap ⌃ twice to open Glint — on until ⌃Space has opened it once.")
        state.tapIsStandIn = false
        #expect(GeneralPane<EmptyView, EmptyView>.doubleTapDetail(state) == Copy.General.doubleTapDetail(.control))
    }
}

/// The offer's no reaches App.
@MainActor
@Test func theOffersNoReachesTheActions() {
    withState { state, _, actions in
        state.actions?.keepMacOSShortcut()
        #expect(actions.keptMacOSShortcut == 1)
    }
}
