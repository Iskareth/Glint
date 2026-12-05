//  SingleFlightCapturer.swift — captures never overlap, and a stuck one is
//  waited for only so long (PLAN §3.11, THREAT-MODEL T18).
//
//  PLAN §3.11 records why: "a capture that hangs can leave [the recording
//  indicator] stuck on, so the wait is bounded and captures never overlap".
//  Both halves live here, around any `ScreenCapturer`, so the ungated tests
//  reach them with a fake that never returns:
//
//  - **One at a time.** A capture asked for while another is in flight is
//    `.busy` at once.
//  - **A bounded wait.** The caller hears `.timedOut` after `timeLimit` while
//    the system call is still running. The popover comes back with the
//    capture-failed row; the user is never held by a hung capture.
//  - **In flight until it returns.** The system call is not abandoned by the
//    timeout: `inFlight` clears only when it actually returns, so a second
//    capture can never start beside a hung first one — every later capture
//    stays `.busy` until it does. Clearing on the timeout would let captures
//    pile up behind a stuck one, each a chance to strand the indicator.
//
//  A result that arrives after its caller has heard `.timedOut` is dropped.
//  The wait goes through `Clock`, so the tests drive it without sleeping.

import CoreGraphics
import Foundation

public actor SingleFlightCapturer {
    /// INFERRED: long enough for a fresh shareable-content fetch and one
    /// screenshot on a loaded Mac, short enough that a stuck capture is not
    /// mistaken for a slow one by the user. The owner times mouse-up to
    /// preview (OWNER-CHECKS).
    public static let defaultTimeLimit: Duration = .seconds(3)

    private let inner: any ScreenCapturer
    private let clock: any Clock
    private let timeLimit: Duration

    /// A system call is running. Cleared only by its return.
    public private(set) var isInFlight = false

    public init(inner: any ScreenCapturer, clock: any Clock, timeLimit: Duration = defaultTimeLimit) {
        self.inner = inner
        self.clock = clock
        self.timeLimit = timeLimit
    }

    /// Never prompts.
    public nonisolated func preflight() -> Bool { inner.preflight() }

    /// Prompts the first time; the Screenshots setup window's `Allow…` only.
    public nonisolated func requestAccess() -> Bool { inner.requestAccess() }

    /// One capture, or why there is none.
    public func capture(_ request: CaptureRequest, within scope: CaptureScope) async -> Result<CGImage, CaptureFailure> {
        guard !isInFlight else {
            captureLog.notice("capture refused: another is still in flight")
            return .failure(.busy)
        }
        isInFlight = true
        let first = FirstOutcome()
        let inner = inner
        Task {
            let result: Result<CGImage, CaptureFailure>
            do {
                result = try await .success(inner.capture(request, within: scope))
            } catch let failure as CaptureFailure {
                result = .failure(failure)
            } catch {
                result = .failure(.system(code: (error as NSError).code))
            }
            // In flight until here, and only until here.
            self.innerReturned()
            if !first.resolve(result) {
                captureLog.notice("a capture returned after its caller had stopped waiting; dropped")
            }
        }
        let clock = clock
        let timeLimit = timeLimit
        let timer = Task {
            do { try await clock.sleep(for: timeLimit) } catch { return }
            if first.resolve(.failure(.timedOut)) {
                captureLog.error("capture timed out; it stays in flight until the system returns")
            }
        }
        let result = await first.value()
        timer.cancel()
        return result
    }

    private func innerReturned() {
        isInFlight = false
    }
}

/// The first of two racers to finish, handed to one waiter. Resolving twice
/// keeps the first.
private final class FirstOutcome: @unchecked Sendable {
    private let lock = NSLock()
    private var outcome: Result<CGImage, CaptureFailure>?
    private var waiter: CheckedContinuation<Result<CGImage, CaptureFailure>, Never>?

    /// `true` when this call settled it.
    @discardableResult
    func resolve(_ value: Result<CGImage, CaptureFailure>) -> Bool {
        lock.lock()
        guard outcome == nil else {
            lock.unlock()
            return false
        }
        outcome = value
        let waiting = waiter
        waiter = nil
        lock.unlock()
        waiting?.resume(returning: value)
        return true
    }

    func value() async -> Result<CGImage, CaptureFailure> {
        await withCheckedContinuation { continuation in
            lock.lock()
            if let outcome {
                lock.unlock()
                continuation.resume(returning: outcome)
                return
            }
            waiter = continuation
            lock.unlock()
        }
    }
}
