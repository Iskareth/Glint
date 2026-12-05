//  CaptureSingleFlightTests.swift — captures never overlap, and a stuck one
//  is waited for only so long (PLAN §3.11: "a capture that hangs can leave
//  [the indicator] stuck on, so the wait is bounded and captures never
//  overlap").
//
//  Against `SingleFlightCapturer` wrapping a fake whose capture never returns
//  until the test releases it, with a clock that moves only when the test
//  says. CLAUDE.md pattern 5: the interleaving — a caller timed out while the
//  system call is still running, then a second caller — is the test.

import CoreGraphics
import Foundation
import GlintCore
import Testing
@testable import GlintAccess

// MARK: - Fakes

/// A clock whose sleeps end only when the test advances it past them, or
/// when their task is cancelled — as `Task.sleep` does.
private final class ManualClock: Clock, @unchecked Sendable {
    private struct Sleeper {
        let id: Int
        let deadline: Duration
        let continuation: CheckedContinuation<Void, any Error>
    }

    private let lock = NSLock()
    private var elapsed: Duration = .zero
    private var nextID = 0
    private var sleepers: [Sleeper] = []

    func now() -> ContinuousClock.Instant { ContinuousClock.now }

    var sleeperCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return sleepers.count
    }

    func sleep(for duration: Duration) async throws {
        let id = lock.withLock {
            defer { nextID += 1 }
            return nextID
        }
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
                lock.lock()
                if Task.isCancelled {
                    lock.unlock()
                    continuation.resume(throwing: CancellationError())
                    return
                }
                sleepers.append(Sleeper(id: id, deadline: elapsed + duration, continuation: continuation))
                lock.unlock()
            }
        } onCancel: {
            lock.lock()
            let cancelled = sleepers.first { $0.id == id }
            sleepers.removeAll { $0.id == id }
            lock.unlock()
            cancelled?.continuation.resume(throwing: CancellationError())
        }
    }

    func advance(by duration: Duration) {
        lock.lock()
        elapsed += duration
        let due = sleepers.filter { $0.deadline <= elapsed }
        sleepers.removeAll { $0.deadline <= elapsed }
        lock.unlock()
        for sleeper in due { sleeper.continuation.resume() }
    }
}

/// A capturer whose first capture hangs until `release()`; later ones return
/// at once. Counts what reaches it.
private final class HangingCapturer: ScreenCapturer, @unchecked Sendable {
    private let lock = NSLock()
    private var held: CheckedContinuation<CGImage, any Error>?
    private var calls = 0
    private let image: CGImage

    init(image: CGImage) { self.image = image }

    var callCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return calls
    }

    var isHolding: Bool {
        lock.lock()
        defer { lock.unlock() }
        return held != nil
    }

    func preflight() -> Bool { true }
    func requestAccess() -> Bool { true }

    func capture(_: CaptureRequest, within _: CaptureScope) async throws -> CGImage {
        let first = lock.withLock {
            calls += 1
            return calls == 1
        }
        guard first else { return image }
        return try await withCheckedThrowingContinuation { continuation in
            lock.lock()
            held = continuation
            lock.unlock()
        }
    }

    func release() {
        lock.lock()
        let waiting = held
        held = nil
        lock.unlock()
        waiting?.resume(returning: image)
    }
}

private func solidImage() -> CGImage? {
    guard let space = CGColorSpace(name: CGColorSpace.sRGB),
          let context = CGContext(data: nil, width: 4, height: 4, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
    else { return nil }
    context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1))
    context.fill(CGRect(x: 0, y: 0, width: 4, height: 4))
    return context.makeImage()
}

private let request = CaptureRequest(sourceRect: CGRect(x: 0, y: 0, width: 100, height: 100),
                                     pixelWidth: 100, pixelHeight: 100)
private let scope = CaptureScope(displayID: 1, exclusions: CaptureExclusions(), ownPID: 1)

/// Yields until `condition` holds, for a bounded number of turns — never a
/// sleep: the run may be loaded.
private func eventually(_ condition: () async -> Bool) async -> Bool {
    for _ in 0 ..< 10000 {
        if await condition() { return true }
        await Task.yield()
    }
    return await condition()
}

private final class Box<T: Sendable>: @unchecked Sendable {
    let lock = NSLock()
    var value: T?
}

/// A task's value if it arrives within `seconds` of real time, else nil —
/// never an `await` that can outlive the test. A capturer whose bounded wait
/// regressed never answers its caller, and awaiting it directly hangs the
/// whole run: the time limit records the failure but cannot end a wait that
/// ignores cancellation (seen with the mutation that removes the wait).
private func value<T: Sendable>(of task: Task<T, Never>, within seconds: Double) async -> T? {
    let box = Box<T>()
    Task {
        let value = await task.value
        box.lock.withLock { box.value = value }
    }
    let deadline = ContinuousClock.now + .seconds(seconds)
    while ContinuousClock.now < deadline {
        if let value = box.lock.withLock({ box.value }) { return value }
        try? await Task.sleep(for: .milliseconds(5))
    }
    return box.lock.withLock { box.value }
}

private func isTimedOut(_ result: Result<CGImage, CaptureFailure>?) -> Bool {
    if case .failure(.timedOut) = result { return true }
    return false
}

private func isBusy(_ result: Result<CGImage, CaptureFailure>) -> Bool {
    if case .failure(.busy) = result { return true }
    return false
}

// MARK: - Tests

/// The first call hears `.timedOut` at 3 s while the system call still runs;
/// a second call before it returns is `.busy`, never a second system call;
/// once it returns, a third succeeds.
@Test(.timeLimit(.minutes(1)))
func busyEvenAfterTimeout() async throws {
    let image = try #require(solidImage())
    let inner = HangingCapturer(image: image)
    let clock = ManualClock()
    let capturer = SingleFlightCapturer(inner: inner, clock: clock)

    let first = Task { await capturer.capture(request, within: scope) }
    #expect(await eventually { inner.isHolding && clock.sleeperCount == 1 })
    clock.advance(by: .seconds(2))
    #expect(clock.sleeperCount == 1, "the wait ended before its 3 s")
    clock.advance(by: .seconds(1))
    let heard = await value(of: first, within: 10)
    guard isTimedOut(heard) else {
        Issue.record("the caller did not hear timedOut at 3 s: \(String(describing: heard))")
        inner.release()
        return
    }
    #expect(await capturer.isInFlight, "the timeout cleared the flight with the system call still running")

    let second = await capturer.capture(request, within: scope)
    #expect(isBusy(second))
    #expect(inner.callCount == 1, "a second system call started beside a hung first one")

    inner.release()
    #expect(await eventually { await !capturer.isInFlight })
    let third = await capturer.capture(request, within: scope)
    guard case let .success(captured) = third else {
        Issue.record("the capture after the hung one returned did not succeed: \(third)")
        return
    }
    #expect(captured.width == image.width)
    #expect(inner.callCount == 2)
}

/// The caller is never held by a capture that does not return.
@Test(.timeLimit(.minutes(1)))
func timesOutWhileInnerHangs() async throws {
    let inner = try HangingCapturer(image: #require(solidImage()))
    let clock = ManualClock()
    let capturer = SingleFlightCapturer(inner: inner, clock: clock)
    let waiting = Task { await capturer.capture(request, within: scope) }
    #expect(await eventually { inner.isHolding && clock.sleeperCount == 1 })
    clock.advance(by: SingleFlightCapturer.defaultTimeLimit)
    let heard = await value(of: waiting, within: 10)
    // Let the hung call go, so nothing is left waiting after the test —
    // whatever the caller heard.
    inner.release()
    #expect(isTimedOut(heard),
            "the caller is still waiting on a capture that does not return: \(String(describing: heard))")
}

/// A capture that returns in time is the result, and the flight is over
/// before its caller hears it — the next capture is never `.busy`.
@Test(.timeLimit(.minutes(1)))
func aPromptCaptureClearsTheFlightBeforeItsCallerHears() async throws {
    let image = try #require(solidImage())
    let inner = HangingCapturer(image: image)
    let capturer = SingleFlightCapturer(inner: inner, clock: ManualClock())
    let first = Task { await capturer.capture(request, within: scope) }
    #expect(await eventually { inner.isHolding })
    inner.release()
    guard case .success = await first.value else {
        Issue.record("a capture that returned in time did not come back")
        return
    }
    #expect(await !capturer.isInFlight)
    guard case .success = await capturer.capture(request, within: scope) else {
        Issue.record("the capture after a finished one was refused")
        return
    }
}

/// A failure from the system is passed through as what it is.
@Test func aFailureIsPassedThrough() async {
    struct Refusing: ScreenCapturer {
        func preflight() -> Bool { false }
        func requestAccess() -> Bool { false }
        func capture(_: CaptureRequest, within _: CaptureScope) async throws -> CGImage {
            throw CaptureFailure.permissionDenied
        }
    }
    let capturer = SingleFlightCapturer(inner: Refusing(), clock: ManualClock())
    let result = await capturer.capture(request, within: scope)
    guard case .failure(.permissionDenied) = result else {
        Issue.record("expected permissionDenied, got \(result)")
        return
    }
    #expect(!capturer.preflight())
    #expect(await !capturer.isInFlight)
}
