//  ObserverDwellTests.swift — the spark's delay, changed while Glint runs
//  (Settings › General, D9).
//
//  A gesture is scheduled straight into the observer (no `NSEvent`) on a
//  virtual clock and a pointer that never moves, so the dwell it waited for
//  is the virtual time from the gesture to its report, less the debounce.
//  A change reaches the next gesture; one already pending keeps the dwell it
//  was scheduled with, because changing a wait half-way through is how a
//  spark appears while the user is still moving.

import CoreGraphics
import Foundation
import Testing
@testable import GlintAccess

@MainActor
private final class DwellRig {
    let harness = Harness()
    let clock = FakeClock()
    private(set) var reports: [ContinuousClock.Instant] = []
    private var waiter: (count: Int, continuation: CheckedContinuation<Void, Never>)?
    private(set) var observer: SelectionObserver?

    init() {
        harness.stubApp(pid: 42)
        observer = SelectionObserver(pointer: FakePointer(point: CGPoint(x: 300, y: 400)),
                                     frontmost: harness.frontmost, ownPID: harness.ownPID, clock: clock,
                                     onDetected: { [weak self] _ in self?.reported() })
    }

    var debounce: Duration { SelectionObserver.Configuration().debounce }

    private func reported() {
        reports.append(clock.now())
        if let waiter, reports.count >= waiter.count {
            self.waiter = nil
            waiter.continuation.resume()
        }
    }

    /// Schedules a gesture now; returns when it was scheduled.
    func schedule() -> ContinuousClock.Instant {
        let started = clock.now()
        observer?.schedule(from: CGPoint(x: 300, y: 400), evidence: .selectionEndpoint)
        return started
    }

    /// Waits until `count` gestures have been reported in all.
    func waitForReports(_ count: Int) async {
        guard reports.count < count else { return }
        await withCheckedContinuation { continuation in waiter = (count, continuation) }
    }

    /// The dwell one gesture waited: from its scheduling to the report,
    /// less the debounce.
    func dwell(scheduledAt started: ContinuousClock.Instant, report index: Int) -> Duration {
        reports[index] - started - debounce
    }
}

@MainActor
@Test func theDefaultDwellIsThreeHundredMilliseconds() async throws {
    let rig = DwellRig()
    let started = rig.schedule()
    await rig.waitForReports(1)
    #expect(rig.dwell(scheduledAt: started, report: 0) == .milliseconds(300))
}

@MainActor
@Test func aNewDwellReachesTheNextGesture() async throws {
    let rig = DwellRig()
    let observer = try #require(rig.observer)
    observer.setDwell(.milliseconds(800))
    #expect(observer.dwell == .milliseconds(800))

    let started = rig.schedule()
    await rig.waitForReports(1)
    let waited = rig.dwell(scheduledAt: started, report: 0)
    #expect(waited >= .milliseconds(800), "reported after \(waited) of rest")
    #expect(waited < .milliseconds(820))
}

@MainActor
@Test func aGestureAlreadyPendingKeepsItsDwell() async throws {
    let rig = DwellRig()
    let observer = try #require(rig.observer)
    let first = rig.schedule()
    // Changed after the gesture was scheduled, before it has waited at all.
    observer.setDwell(.milliseconds(800))
    await rig.waitForReports(1)
    #expect(rig.dwell(scheduledAt: first, report: 0) == .milliseconds(300))

    // The gesture after it waits the new dwell.
    let second = rig.schedule()
    await rig.waitForReports(2)
    #expect(rig.dwell(scheduledAt: second, report: 1) >= .milliseconds(800))
}

@MainActor
@Test func theDwellIsClampedBelowItsCap() throws {
    let rig = DwellRig()
    let observer = try #require(rig.observer)
    let configuration = SelectionObserver.Configuration()
    observer.setDwell(.seconds(30))
    #expect(observer.dwell < configuration.dwellCap)
    #expect(observer.dwell >= configuration.dwellCap - configuration.dwellPoll)
    observer.setDwell(.milliseconds(-50))
    #expect(observer.dwell == .zero)
}
