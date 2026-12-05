//  ObserverPauseTests.swift — a paused spark costs nothing per gesture (M6b, C3).
//
//  While the spark is paused every gesture was still debounced, dwelled on
//  (a 20 ms poll for up to 5 s) and resolved to its frontmost app — a
//  blocking accessibility call — before `Coordinator`'s gate dropped it.
//  `setReportsGestures(false)` stops that at the observer: a mouse-up or a
//  ⇧-arrow key-up schedules nothing, and a gesture already pending is
//  cancelled. Activity elsewhere is still reported (it ends a notice), and a
//  mouse-down recorded before the pause cannot turn a later plain click into
//  a drag.
//
//  The handlers are fed synthetic events directly — the global monitors are
//  never installed — on the virtual clock. A report that should come is
//  waited for (up to 5 s); one that should not is given a quarter of a
//  second of real time, many times what a scheduled gesture takes on an
//  idle Mac. That wait alone is not proof on a loaded one, where a report
//  took seconds (the frontmost lookup runs on a queue of its own), so each
//  negative check also reads the virtual clock: a gesture's debounce and
//  dwell sleep on it from the main actor, ahead of the test's own turns, so
//  a gesture that was scheduled — or not cancelled — has slept there by the
//  time the test looks, however slow the machine (M6b lane review).

import AppKit
import CoreGraphics
import Foundation
import Testing
@testable import GlintAccess

@MainActor
private final class PauseRig {
    let harness = Harness()
    let clock = FakeClock()
    private(set) var reports = 0
    private(set) var activity = 0
    private(set) var observer: SelectionObserver?

    init() {
        harness.stubApp(pid: 42)
        observer = SelectionObserver(pointer: FakePointer(point: CGPoint(x: 300, y: 400)),
                                     frontmost: harness.frontmost, ownPID: harness.ownPID, clock: clock,
                                     onActivity: { [weak self] in self?.activity += 1 },
                                     onDetected: { [weak self] _ in self?.reports += 1 })
    }

    /// Waits until `count` gestures have been reported, for up to five
    /// seconds of real time: the virtual clock's sleeps only yield, but the
    /// frontmost lookup hops to a queue of its own, which a loaded machine
    /// can hold up.
    func waitForReports(_ count: Int) async {
        let deadline = ContinuousClock.now + .seconds(5)
        while reports < count, ContinuousClock.now < deadline {
            await Task.yield()
            try? await Task.sleep(nanoseconds: 2_000_000)
        }
    }

    /// Gives a gesture that should **not** report every chance to: a gesture
    /// that was scheduled reports within a few milliseconds of virtual-clock
    /// yields; this waits a quarter of a second of real time.
    func settle() async {
        for _ in 0 ..< 400 { await Task.yield() }
        try? await Task.sleep(nanoseconds: 250_000_000)
        for _ in 0 ..< 400 { await Task.yield() }
    }

    func mouse(_ type: NSEvent.EventType, at point: CGPoint, clicks: Int = 1) -> NSEvent? {
        NSEvent.mouseEvent(with: type, location: point, modifierFlags: [], timestamp: 0, windowNumber: 0,
                           context: nil, eventNumber: 0, clickCount: clicks, pressure: 0)
    }

    func key(_ code: UInt16, shift: Bool = true) -> NSEvent? {
        NSEvent.keyEvent(with: .keyUp, location: .zero, modifierFlags: shift ? .shift : [], timestamp: 0,
                         windowNumber: 0, context: nil, characters: "", charactersIgnoringModifiers: "",
                         isARepeat: false, keyCode: code)
    }
}

@MainActor
@Test func aGestureIsReportedWhileReportingIsOn() async throws {
    let rig = PauseRig()
    let observer = try #require(rig.observer)
    let doubleClick = try #require(rig.mouse(.leftMouseUp, at: CGPoint(x: 300, y: 400), clicks: 2))
    let shiftRight = try #require(rig.key(124))
    observer.handleMouseUp(doubleClick)
    await rig.waitForReports(1)
    #expect(rig.reports == 1, "a double click was not reported")
    observer.handleKeyUp(shiftRight)
    await rig.waitForReports(2)
    #expect(rig.reports == 2, "a ⇧→ key-up was not reported")
}

@MainActor
@Test func aPausedObserverSchedulesNothingAndStillReportsActivity() async throws {
    let rig = PauseRig()
    let observer = try #require(rig.observer)
    let doubleClick = try #require(rig.mouse(.leftMouseUp, at: CGPoint(x: 300, y: 400), clicks: 2))
    let shiftRight = try #require(rig.key(124))
    observer.setReportsGestures(false)

    observer.handleMouseUp(doubleClick)
    observer.handleKeyUp(shiftRight)
    await rig.settle()
    #expect(rig.reports == 0, "a paused observer reported a gesture")
    #expect(rig.clock.sleeps.isEmpty, "a paused observer waited on a gesture: \(rig.clock.sleeps)")
    #expect(rig.activity == 1, "the key-up's activity elsewhere went unreported")

    // Back on: gestures report again.
    observer.setReportsGestures(true)
    observer.handleMouseUp(doubleClick)
    await rig.waitForReports(1)
    #expect(rig.reports == 1)
}

@MainActor
@Test func pausingCancelsAGestureAlreadyPending() async throws {
    let rig = PauseRig()
    let observer = try #require(rig.observer)
    let doubleClick = try #require(rig.mouse(.leftMouseUp, at: CGPoint(x: 300, y: 400), clicks: 2))
    observer.handleMouseUp(doubleClick)
    // Paused before the gesture's task has run at all.
    observer.setReportsGestures(false)
    await rig.settle()
    #expect(rig.reports == 0, "a gesture pending at the pause was reported")
    // Cancelled, it wakes from its debounce and stops: one sleep, no dwell.
    #expect(rig.clock.sleeps.count <= 1, "a gesture pending at the pause went on: \(rig.clock.sleeps)")
    // Turning it back on does not revive it.
    observer.setReportsGestures(true)
    await rig.settle()
    #expect(rig.reports == 0)
    #expect(rig.clock.sleeps.count <= 1, "un-pausing revived the gesture: \(rig.clock.sleeps)")
}

@MainActor
@Test func aMouseDownBeforeThePauseIsForgottenByItsMouseUp() async throws {
    // A drag's mouse-up while paused still clears the mouse-down it began
    // with; kept, the next plain click after the pause measured its distance
    // from that old point and was taken for a drag.
    let rig = PauseRig()
    let observer = try #require(rig.observer)
    let down = try #require(rig.mouse(.leftMouseDown, at: CGPoint(x: 100, y: 100)))
    let upFar = try #require(rig.mouse(.leftMouseUp, at: CGPoint(x: 400, y: 100)))
    let plainClick = try #require(rig.mouse(.leftMouseUp, at: CGPoint(x: 300, y: 400)))

    observer.handleMouseDown(down)
    #expect(rig.activity == 1, "a mouse-down is activity elsewhere")
    observer.setReportsGestures(false)
    observer.handleMouseUp(upFar)
    observer.setReportsGestures(true)
    // A click with no mouse-down of its own: not a drag.
    observer.handleMouseUp(plainClick)
    await rig.settle()
    #expect(rig.reports == 0, "a plain click after the pause was taken for a drag")
    #expect(rig.clock.sleeps.isEmpty, "a plain click after the pause scheduled a gesture: \(rig.clock.sleeps)")

    // The premise: unpaused, the same down and up are a drag.
    observer.handleMouseDown(down)
    observer.handleMouseUp(upFar)
    await rig.waitForReports(1)
    #expect(rig.reports == 1)
}
