//  TestBedHarness.swift — driving the real `GlintTestBed` app from a test.
//
//  Since M5 it also drives the capture bed for the screenshot pixel test
//  (`GLINT_CAPTURE_TESTS=1`, `CaptureTestGate`), which needs a window server
//  and the screen-recording grant rather than the Accessibility one.
//
//  These tests are **opt-in and never run in CI** (`GLINT_AX_TESTS=1`,
//  CLAUDE.md). They need three things the runner cannot provide: a window
//  server, the Accessibility grant for whatever process is running the tests,
//  and a built copy of the bed. Each is checked, and a missing one **skips with
//  a sentence saying which** — a silent skip would let this whole file rot into
//  decoration, which is the failure mode of every opt-in suite.
//
//  ## Why a second process at all
//
//  Because that is the part the 230 headless tests cannot reach. A fake
//  `AXClient` answers whatever the fixture says; a real one crosses a process
//  boundary, serialises, honours a per-element messaging timeout and can simply
//  not answer. Every M1 bug that reached the owner lived in that gap. Reading
//  Glint's own tree would not do either: `GuardRail` refuses a target whose pid
//  is its own, so a self-read is refused before it begins.

import AppKit
import Foundation
import GlintCore
import Testing
@testable import GlintAccess

enum AXTestGate {
    /// Whether these tests can run, and if not, whose problem that is.
    ///
    /// The distinction is the whole point. **Not asking for them is not a
    /// failure** — `swift test` and CI run without the gate every day and
    /// should stay green. **Asking for them and not getting them is**: the
    /// first version of this file skipped on a missing Accessibility grant and
    /// reported five green ticks for five tests that did nothing, which is
    /// exactly how an opt-in suite becomes decoration nobody notices is dead.
    enum Availability {
        /// The gate is off. Say nothing; this is the normal case.
        case notRequested
        /// The gate is on and the machine cannot honour it. Fail, loudly.
        case unavailable(String)
        case ready
    }

    /// Everything except the Accessibility grant.
    ///
    /// Separated because the two failures are different diagnoses and used to
    /// be indistinguishable: "Glint could not read the bed" and "the bed is
    /// broken" look identical from a failing assertion. `theTestBedAnswersOn
    /// EverySurface` needs only this much, so a run with no grant still proves
    /// the fixture itself works — which is the half that rots silently.
    @MainActor
    static func canDriveTheBed() -> Availability {
        guard ProcessInfo.processInfo.environment["GLINT_AX_TESTS"] == "1" else {
            return .notRequested
        }
        guard !NSScreen.screens.isEmpty else {
            return .unavailable("no window server — these need a real login session, not a runner")
        }
        guard bedURL() != nil else {
            return .unavailable("no GlintTestBed.app — run Tools/ax-tests.sh, which builds it")
        }
        return .ready
    }

    @MainActor
    static func availability() -> Availability {
        if case let other = canDriveTheBed(), !isReady(other) { return other }
        guard AXIsProcessTrusted() else {
            return .unavailable("""
            the process running these tests is not trusted for Accessibility. Grant it in \
            System Settings › Privacy & Security › Accessibility — it is the terminal or IDE \
            that launched the tests, never Glint and never the test bundle.
            """)
        }
        return .ready
    }

    private static func isReady(_ availability: Availability) -> Bool {
        if case .ready = availability { return true }
        return false
    }

    static func bedURL() -> URL? {
        if let path = ProcessInfo.processInfo.environment["GLINT_TESTBED_PATH"] {
            let url = URL(fileURLWithPath: path)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
        return nil
    }
}

/// The screenshot pixel test's gate (`GLINT_CAPTURE_TESTS=1`, M5): the same
/// rule as `AXTestGate` — silent when not asked for, red when asked for and
/// the machine cannot honour it. The screen-recording grant is checked by
/// `CaptureLiveTests` itself, the one test file allowed to name the system
/// capture (`NoImageFilesTests` rule (c)); it belongs to the terminal or IDE
/// that runs the tests, never to Glint.
enum CaptureTestGate {
    @MainActor
    static func canDriveTheBed() -> AXTestGate.Availability {
        guard ProcessInfo.processInfo.environment["GLINT_CAPTURE_TESTS"] == "1" else {
            return .notRequested
        }
        guard !NSScreen.screens.isEmpty else {
            return .unavailable("no window server — these need a real login session, not a runner")
        }
        guard AXTestGate.bedURL() != nil else {
            return .unavailable("no GlintTestBed.app — run Tools/capture-tests.sh, which builds it")
        }
        return .ready
    }
}

/// A running `GlintTestBed`, and the commands that put text in it.
@MainActor
final class TestBed {
    let pid: pid_t
    private let app: NSRunningApplication

    /// Launches the bed and waits for it to say it is up.
    ///
    /// - Throws: nothing; returns nil when the bed could not be started, so the
    ///   caller can record a clear issue instead of trapping.
    static func launch() async -> TestBed? {
        guard let url = AXTestGate.bedURL() else { return nil }
        let waiter = ReadyWaiter()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = true
        configuration.createsNewApplicationInstance = true

        let app: NSRunningApplication? = await withCheckedContinuation { continuation in
            NSWorkspace.shared.openApplication(at: url, configuration: configuration) { running, _ in
                continuation.resume(returning: running)
            }
        }
        guard let app, let _ = await waiter.wait(seconds: 10) else { return nil }
        return TestBed(app: app)
    }

    private init(app: NSRunningApplication) {
        self.app = app
        pid = app.processIdentifier
    }

    func quit() {
        app.terminate()
    }

    /// Puts `text` in `surface`, selects `range`, and waits until the bed
    /// confirms what it selected.
    ///
    /// - Returns: the selection the **bed** believes it made. Compared against
    ///   what Glint read, it separates "Glint could not read this" from "the
    ///   bed never selected", which look identical from the far side and are
    ///   completely different bugs.
    @discardableResult
    func select(_ text: String, range: NSRange,
                in surface: TestBedSurface) async -> String?
    {
        await command(text, range: range, marked: nil, in: surface)?.selected
    }

    /// Selects `range`, then types `marked` into it the way an input method
    /// does — uncommitted, underlined, replacing the selection — and waits for
    /// the bed to say what it now has selected and marked.
    func compose(_ marked: String, over range: NSRange, of text: String,
                 in surface: TestBedSurface) async -> BedEcho?
    {
        await command(text, range: range, marked: marked, in: surface)
    }

    private func command(_ text: String, range: NSRange, marked: String?,
                         in surface: TestBedSurface) async -> BedEcho?
    {
        let waiter = ReadyWaiter(expecting: surface.rawValue, fromPID: pid)
        var info: [String: Any] = [
            "surface": surface.rawValue,
            "text": text,
            "location": range.location,
            "length": range.length,
            // Addressed: the channel is a broadcast and a stray bed from an
            // earlier run would otherwise answer for this one.
            "pid": String(pid),
        ]
        if let marked { info["marked"] = marked }
        DistributedNotificationCenter.default().postNotificationName(
            Notification.Name("com.iskareth.glint.testbed.command"),
            object: nil, userInfo: info, deliverImmediately: true
        )
        return await waiter.wait(seconds: 5)
    }

    /// Shows the capture bed — 300 × 200 points of solid magenta with a
    /// secure field — and returns its magenta area in AppKit global points,
    /// as the bed measured it (M5, `CaptureLiveTests`).
    func showCaptureBed() async -> CGRect? {
        await command("", range: NSRange(location: 0, length: 0), marked: nil, in: .captureBed)?.frame
    }

    /// The target a gesture in the bed would produce.
    func target(trigger: InvocationTrigger = .gesture) -> SelectionTarget {
        SelectionTarget(pid: pid, bundleID: "com.iskareth.glint.testbed",
                        appName: "GlintTestBed", mouseUpPoint: nil, trigger: trigger)
    }

    /// A reader wired to the **real** accessibility client, with `ownPID` set
    /// to this test process so the bed is not mistaken for Glint's own window.
    func makeReader() -> SelectionReader {
        let ax = SystemAXClient()
        var configuration = SelectionReader.Configuration()
        // Real AX against a cold app was measured at 183–304 ms (APP-COMPAT
        // §8), and these tests are about what the chain *reads*, not about the
        // 80 ms race — which has its own headless tests.
        configuration.passiveBudget = .seconds(10)
        return SelectionReader(
            ax: ax,
            profiles: AppProfiles(),
            guardRail: GuardRail(probe: SystemSecureInput(),
                                 ownPID: ProcessInfo.processInfo.processIdentifier),
            pasteboard: SystemPasteboard(),
            clipboard: ClipboardLock(),
            poster: SystemEventPoster(),
            clock: SystemClock(),
            screens: SystemScreenGeometry(),
            configuration: configuration
        )
    }
}

/// What the bed says it has, after a command.
struct BedEcho: Sendable {
    let selected: String
    /// The input method's uncommitted range, as the text view reports it;
    /// `nil` when nothing is marked.
    let markedRange: NSRange?
    /// The capture bed's magenta area, AppKit global points; `nil` for the
    /// text surfaces.
    var frame: CGRect?
}

enum TestBedSurface: String {
    case textView
    case textField
    case secureField
    case webArea
    /// The screenshot pixel test's magenta window (M5).
    case captureBed
}

/// Waits for the bed's `ready` notification, optionally for one surface.
private final class ReadyWaiter: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<BedEcho?, Never>?
    private var settled = false
    private var observer: (any NSObjectProtocol)?
    private let expecting: String?
    private let fromPID: pid_t?

    init(expecting: String? = nil, fromPID: pid_t? = nil) {
        self.expecting = expecting
        self.fromPID = fromPID
        observer = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.iskareth.glint.testbed.ready"),
            object: nil, queue: .main
        ) { [weak self] note in
            guard let self else { return }
            if let expecting, note.userInfo?["surface"] as? String != expecting { return }
            if let fromPID, note.userInfo?["pid"] as? String != String(fromPID) { return }
            let marked = (note.userInfo?["markedRange"] as? String)
                .flatMap { raw -> NSRange? in
                    let parts = raw.split(separator: ",").compactMap { Int($0) }
                    return parts.count == 2 ? NSRange(location: parts[0], length: parts[1]) : nil
                }
            let frame = (note.userInfo?["frame"] as? String)
                .flatMap { raw -> CGRect? in
                    let parts = raw.split(separator: ",").compactMap { Double($0) }
                    guard parts.count == 4 else { return nil }
                    return CGRect(x: parts[0], y: parts[1], width: parts[2], height: parts[3])
                }
            settle(BedEcho(selected: note.userInfo?["selected"] as? String ?? "", markedRange: marked,
                           frame: frame))
        }
    }

    func wait(seconds: Double) async -> BedEcho? {
        let timeout = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            self?.settle(nil)
        }
        defer { timeout.cancel() }
        return await withCheckedContinuation { (c: CheckedContinuation<BedEcho?, Never>) in
            lock.lock()
            if settled { lock.unlock(); c.resume(returning: nil); return }
            continuation = c
            lock.unlock()
        }
    }

    private func settle(_ value: BedEcho?) {
        lock.lock()
        guard !settled else { lock.unlock(); return }
        settled = true
        let waiting = continuation
        continuation = nil
        if let observer {
            DistributedNotificationCenter.default().removeObserver(observer)
            self.observer = nil
        }
        lock.unlock()
        waiting?.resume(returning: value)
    }
}
