//  DetectionTests.swift — the gesture filter, the dwell, and text cleaning.
//
//  `SelectionObserver` itself is a thin wrapper around `NSEvent` global
//  monitors, which need the Accessibility grant and a real event stream, so
//  what is tested is the decision logic it delegates to — which is why that
//  logic is separate from the plumbing in the first place.

import CoreGraphics
import Foundation
import Testing
@testable import GlintAccess

// MARK: - PLAN §4.6 step 1

@Test func aDragLongerThanFourPointsIsASelection() {
    let filter = GestureFilter()
    #expect(filter.qualifies(mouseDownAt: CGPoint(x: 0, y: 0),
                             mouseUpAt: CGPoint(x: 5, y: 0), clickCount: 1))
    #expect(!filter.qualifies(mouseDownAt: CGPoint(x: 0, y: 0),
                              mouseUpAt: CGPoint(x: 4, y: 0), clickCount: 1))
    #expect(!filter.qualifies(mouseDownAt: CGPoint(x: 0, y: 0),
                              mouseUpAt: CGPoint(x: 3, y: 2), clickCount: 1))
}

@Test func aDoubleOrTripleClickIsASelectionWithoutAnyDrag() {
    let filter = GestureFilter()
    #expect(filter.qualifies(mouseDownAt: CGPoint(x: 10, y: 10),
                             mouseUpAt: CGPoint(x: 10, y: 10), clickCount: 2))
    #expect(filter.qualifies(mouseDownAt: nil, mouseUpAt: CGPoint(x: 10, y: 10), clickCount: 3))
}

@Test func aClickWithNoRecordedMouseDownIsNotASelection() {
    #expect(!GestureFilter().qualifies(mouseDownAt: nil,
                                       mouseUpAt: CGPoint(x: 10, y: 10), clickCount: 1))
}

// MARK: - What the mouse-up point is evidence of (owner report, M1 round 2)
//
// The click count was already being read here to decide whether a gesture
// qualified, and then dropped. The anchor chain needs it: a drag ends where its
// selection ends, a double or triple click does not, and reading a click point
// as an endpoint is what put the spark in the blank tail of a Notes line.

@Test func aDragEndsWhereItsSelectionEnds() {
    let filter = GestureFilter()
    #expect(filter.evidence(mouseDownAt: CGPoint(x: 0, y: 0),
                            mouseUpAt: CGPoint(x: 200, y: 0), clickCount: 1)
        == .selectionEndpoint)
}

@Test func aMultiClickPointIsInsideTheSelectionAndNotItsEnd() {
    let filter = GestureFilter()
    #expect(filter.evidence(mouseDownAt: CGPoint(x: 10, y: 10),
                            mouseUpAt: CGPoint(x: 10, y: 10), clickCount: 2)
        == .insideTheSelection)
    #expect(filter.evidence(mouseDownAt: CGPoint(x: 10, y: 10),
                            mouseUpAt: CGPoint(x: 12, y: 11), clickCount: 3)
        == .insideTheSelection)
    // No mouse-down recorded, so nothing says this click moved anywhere.
    #expect(filter.evidence(mouseDownAt: nil,
                            mouseUpAt: CGPoint(x: 10, y: 10), clickCount: 3)
        == .insideTheSelection)
}

/// The movement decides, not the click count: a drag that begins with a double
/// click selects by word and still ends at the boundary it was taken to.
@Test func aDragThatBeganWithADoubleClickIsStillADrag() {
    let filter = GestureFilter()
    #expect(filter.evidence(mouseDownAt: CGPoint(x: 10, y: 10),
                            mouseUpAt: CGPoint(x: 220, y: 10), clickCount: 2)
        == .selectionEndpoint)
}

@Test func onlyShiftPlusASelectionKeyCounts() {
    let filter = GestureFilter()
    // Left, right, up, down, Home, End, Page Up, Page Down.
    for code in GestureFilter.selectionKeys {
        #expect(filter.qualifies(keyCode: code, shiftHeld: true), "\(code)")
        #expect(!filter.qualifies(keyCode: code, shiftHeld: false), "\(code)")
    }
    // ⇧ with a letter types a capital; it does not extend a selection.
    #expect(!filter.qualifies(keyCode: 0, shiftHeld: true))
}

// MARK: - DESIGN §7.2 motion.sparkDwell

@Test func theDwellIsSatisfiedAfterThreeHundredMillisecondsAtRest() {
    let start = ContinuousClock.now
    var tracker = DwellTracker(start: CGPoint(x: 100, y: 100), now: start)

    // The macro cannot call a mutating method inline, so each step is a let.
    let early = tracker.update(point: CGPoint(x: 100, y: 100), now: start.advanced(by: .milliseconds(299)))
    let rested = tracker.update(point: CGPoint(x: 100, y: 100), now: start.advanced(by: .milliseconds(300)))
    #expect(!early)
    #expect(rested)
}

@Test func aTwoPointJitterStillCountsAsRest() {
    // Without the tolerance a hand-held mouse would never satisfy the dwell and
    // the spark would never appear.
    let start = ContinuousClock.now
    var tracker = DwellTracker(start: CGPoint(x: 100, y: 100), now: start)

    let early = tracker.update(point: CGPoint(x: 101, y: 101), now: start.advanced(by: .milliseconds(100)))
    let rested = tracker.update(point: CGPoint(x: 101, y: 101), now: start.advanced(by: .milliseconds(301)))
    #expect(!early)
    #expect(rested)
}

@Test func movingFurtherThanTheToleranceRestartsTheTimerFromZero() {
    let start = ContinuousClock.now
    var tracker = DwellTracker(start: CGPoint(x: 100, y: 100), now: start)

    let moved = tracker.update(point: CGPoint(x: 200, y: 100), now: start.advanced(by: .milliseconds(290)))
    // 300 ms after the gesture, but only 10 ms after the pointer stopped.
    let tooSoon = tracker.update(point: CGPoint(x: 200, y: 100), now: start.advanced(by: .milliseconds(300)))
    let rested = tracker.update(point: CGPoint(x: 200, y: 100), now: start.advanced(by: .milliseconds(590)))
    #expect(!moved)
    #expect(!tooSoon)
    #expect(rested)
}

// MARK: - Cleaning what an app reports (APP-COMPAT §8, quirk Q4)

@Test func objectReplacementCharactersAreRemoved() {
    // Slack substitutes U+FFFC for emoji and mention chips.
    #expect(TextCleaning.clean("hi \u{FFFC} there") == "hi there")
    #expect(TextCleaning.clean("\u{FFFC}leading") == "leading")
    #expect(TextCleaning.clean("trailing \u{FFFC}") == "trailing")
    #expect(TextCleaning.clean("\u{FFFC}\u{FFFC}\u{FFFC}") == "")
}

@Test func lineBreaksAreNeverTouched() {
    // "Electron flattens line breaks" is FALSE on Slack 2026-09: two multi-line
    // samples came back intact, so there is no reconstruction here and there
    // must not be one.
    #expect(TextCleaning.clean("one\ntwo\nthree") == "one\ntwo\nthree")
    #expect(TextCleaning.clean("one \u{FFFC}\ntwo") == "one\ntwo")
    #expect(TextCleaning.clean("a\n\n\nb") == "a\n\n\nb")
}

@Test func textWithoutPlaceholdersIsReturnedUntouched() {
    let original = "  spaced   out \t text  "
    #expect(TextCleaning.clean(original) == original)
}

@Test func theSelectionCapIsAppliedInCharacters() {
    let long = String(repeating: "a", count: TextCleaning.selectionCap + 500)
    #expect(TextCleaning.capped(long).count == TextCleaning.selectionCap)
    #expect(TextCleaning.capped("short").count == 5)
    // Never mid-grapheme: an emoji is one character, however many UTF-16 units.
    let emoji = String(repeating: "👋", count: 10)
    #expect(TextCleaning.capped(emoji, limit: 3) == "👋👋👋")
}

@Test func theContentCheckIsWhitespaceOnly() {
    #expect(!TextCleaning.hasContent(""))
    #expect(!TextCleaning.hasContent("   \n\t "))
    #expect(TextCleaning.hasContent("."))
}

// MARK: - The detect-time selection

@Test func aTargetWithNoReadStillCarriesAnAnchorAndItsApp() {
    let target = SelectionTarget(pid: 42, bundleID: "com.example", appName: "Example",
                                 mouseUpPoint: CGPoint(x: 10, y: 20), trigger: .gesture)
    let selection = target.emptySelection()

    #expect(selection.pid == 42)
    #expect(selection.bundleID == "com.example")
    #expect(selection.text.isEmpty)
    #expect(selection.strategyUsed == .none)
    #expect(selection.boundsSource == .mouseUpPoint)
    #expect(selection.bounds == CGRect(x: 10, y: 20, width: 1, height: 1))
}

@Test func aHotkeyTargetWithNoPointerFallsBackToTheWindowCentreSource() {
    let target = SelectionTarget(pid: 42, bundleID: "com.example", appName: "Example",
                                 mouseUpPoint: nil, trigger: .explicit)
    #expect(target.emptySelection().boundsSource == .windowCentre)
    #expect(target.emptySelection().bounds == nil)
}
