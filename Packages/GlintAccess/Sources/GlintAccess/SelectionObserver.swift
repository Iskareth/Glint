//  SelectionObserver.swift — detection (PLAN §4.6 step 1).
//
//  Global `NSEvent` monitors for `leftMouseUp` after a drag or a multi-click,
//  and for ⇧+arrow `keyUp`. **No `AXObserver`**: its selection-changed
//  notifications are unreliable across the target apps, which is a decision on
//  the record (ARCHITECTURE §12), not a preference.
//
//  Two properties of global monitors matter here and are relied on rather than
//  re-implemented: they deliver events from **other** applications only, so
//  Glint's own windows are excluded by construction (PLAN §4.6 step 1), and
//  they need the Accessibility grant — without it the keyboard monitor silently
//  delivers nothing, which is the most likely first-day symptom of a build that
//  looks broken (ARCHITECTURE §5).
//
//  The decision logic is deliberately separate from the plumbing: `GestureFilter`
//  and `DwellTracker` are values with no AppKit state, so the thresholds are
//  unit-tested headless and the monitor callback stays four lines long.

import AppKit
import CoreGraphics
import Foundation

/// PLAN §4.6 step 1's qualifying gestures.
public struct GestureFilter: Sendable {
    /// A drag shorter than this is a click, not a selection.
    public var dragThreshold: CGFloat = 4

    public init(dragThreshold: CGFloat = 4) {
        self.dragThreshold = dragThreshold
    }

    /// A completed mouse selection: a drag longer than `dragThreshold`, or a
    /// double/triple click (which selects a word or a line without a drag).
    public func qualifies(mouseDownAt: CGPoint?, mouseUpAt: CGPoint, clickCount: Int) -> Bool {
        if clickCount >= 2 { return true }
        guard let mouseDownAt else { return false }
        return moved(from: mouseDownAt, to: mouseUpAt)
    }

    /// What the mouse-up point proves about the selection this gesture made —
    /// the evidence the anchor chain needs and cannot recover later
    /// (`Geometry.PointerEvidence`).
    ///
    /// A drag ends where its selection ends. A double or triple click selects
    /// the word or the line *around* the click, so its point is inside the
    /// selection and says nothing about the trailing edge; that is the gesture
    /// behind the owner's M1 round-2 report, and the click count was already
    /// being read here and then thrown away.
    ///
    /// The **movement**, not the click count alone, decides: a drag that begins
    /// with a double click (word-granularity drag in an `NSTextView`) reports
    /// `clickCount == 2` on its mouse-up and is still a drag, still ending at
    /// the boundary it selected to. A multi-click with no mouse-down recorded —
    /// the monitor missed it, or the app was not front when it happened —
    /// claims nothing.
    public func evidence(mouseDownAt: CGPoint?, mouseUpAt: CGPoint,
                         clickCount: Int) -> Geometry.PointerEvidence
    {
        guard clickCount >= 2 else { return .selectionEndpoint }
        guard let mouseDownAt else { return .insideTheSelection }
        return moved(from: mouseDownAt, to: mouseUpAt) ? .selectionEndpoint : .insideTheSelection
    }

    private func moved(from start: CGPoint, to end: CGPoint) -> Bool {
        hypot(end.x - start.x, end.y - start.y) > dragThreshold
    }

    /// ⇧ plus an arrow, Home, End, Page Up or Page Down — the keys that extend
    /// a selection. ⇧ with anything else types a capital letter.
    public func qualifies(keyCode: UInt16, shiftHeld: Bool) -> Bool {
        guard shiftHeld else { return false }
        return Self.selectionKeys.contains(keyCode)
    }

    /// Left, right, down, up, Home, End, Page Up, Page Down.
    static let selectionKeys: Set<UInt16> = [123, 124, 125, 126, 115, 119, 116, 121]
}

/// DESIGN §7.2 `motion.sparkDwell`: the spark may appear only once the pointer
/// has rested 300 ms since the gesture ended. A **rest** is no movement beyond
/// 2 pt; without that tolerance a hand-held mouse, which jitters 1–2 pt, would
/// never satisfy the dwell and the spark would never appear.
public struct DwellTracker: Sendable {
    public let required: Duration
    public let tolerance: CGFloat
    private var anchor: CGPoint
    private var restingSince: ContinuousClock.Instant

    public init(start: CGPoint, now: ContinuousClock.Instant,
                required: Duration = .milliseconds(300), tolerance: CGFloat = 2)
    {
        anchor = start
        restingSince = now
        self.required = required
        self.tolerance = tolerance
    }

    /// Feed the pointer position. Returns true once the rest has been held for
    /// `required`; any movement beyond `tolerance` restarts the timer from 0.
    public mutating func update(point: CGPoint, now: ContinuousClock.Instant) -> Bool {
        if hypot(point.x - anchor.x, point.y - anchor.y) > tolerance {
            anchor = point
            restingSince = now
            return false
        }
        return now >= restingSince.advanced(by: required)
    }
}

/// Where the pointer is. A seam so the dwell can be driven without a mouse.
public protocol PointerLocation: Sendable {
    /// AppKit screen points, like `NSEvent.mouseLocation`.
    func current() -> CGPoint
}

public struct SystemPointerLocation: PointerLocation {
    public init() {}
    public func current() -> CGPoint { NSEvent.mouseLocation }
}

/// Watches for completed selection gestures and reports a `SelectionTarget`.
///
/// It reports; it does not read and it does not decide. The read is
/// `SelectionReader`'s, the spark is `Coordinator`'s (PLAN §4.6 step 4).
@MainActor
public final class SelectionObserver {
    public struct Configuration: Sendable {
        /// PLAN §4.6 step 1.
        public var debounce: Duration = .milliseconds(120)
        /// DESIGN §7.2 `motion.sparkDwell`.
        public var dwell: Duration = .milliseconds(300)
        public var dwellTolerance: CGFloat = 2
        public var dwellPoll: Duration = .milliseconds(20)
        /// A dwell that is never satisfied must not hold a task open forever.
        public var dwellCap: Duration = .seconds(5)

        public init() {}
    }

    private let filter: GestureFilter
    private let pointer: any PointerLocation
    private let frontmost: FrontmostResolver
    /// Glint's own process, and **deliberately not defaulted**: "which app is
    /// the user selecting in?" must never be answered *"Glint"*, and the only
    /// fact that can rule that answer out is this pid.
    ///
    /// `FrontmostResolver`'s route 2 asks which element has **keyboard focus**,
    /// which is Glint's own popover while it is key and for a moment after it
    /// is ordered out (APP-COMPAT §8: route 1 answered nothing at all on macOS
    /// 15.7.7, so route 2 is load-bearing). A target built around Glint's pid
    /// is refused by `GuardRail.beforeAnyRead` as `.ownWindow`, the read
    /// answers `.blocked`, and `Coordinator` drops a blocked gesture in
    /// silence — "selecting text in Slack does not make the spark appear
    /// reliably" (owner report, M1).
    private let ownPID: pid_t
    private let clock: any Clock
    /// `var` for one field: the dwell, which Settings › General changes while
    /// Glint runs (`setDwell`). Each gesture copies the configuration when it
    /// is scheduled, so a change reaches the next gesture, never one already
    /// pending.
    private var configuration: Configuration
    private let onDetected: @MainActor (SelectionTarget) -> Void
    /// Every mouse-down, key-up and scroll in another application, before any
    /// filtering: the user doing something somewhere else. `Coordinator` ends a
    /// notice on it (DESIGN §3, "never stay on screen after attention moves
    /// away"). Global monitors see only other apps' events, so a click on
    /// Glint's own panel never arrives here.
    private let onActivity: @MainActor () -> Void

    private let monitors = EventMonitors()
    private var mouseDownAt: CGPoint?
    private var pending: Task<Void, Never>?
    /// Whether gestures are reported (`setReportsGestures`).
    public private(set) var reportsGestures = true

    public init(
        filter: GestureFilter = GestureFilter(),
        pointer: any PointerLocation = SystemPointerLocation(),
        frontmost: FrontmostResolver,
        ownPID: pid_t,
        clock: any Clock = SystemClock(),
        configuration: Configuration = Configuration(),
        onActivity: @escaping @MainActor () -> Void = {},
        onDetected: @escaping @MainActor (SelectionTarget) -> Void
    ) {
        self.filter = filter
        self.pointer = pointer
        self.frontmost = frontmost
        self.ownPID = ownPID
        self.clock = clock
        self.configuration = configuration
        self.onDetected = onDetected
        self.onActivity = onActivity
    }

    deinit {
        // A backstop for a teardown that forgot `stop()`. `deinit` can run on
        // any thread while `NSEvent.removeMonitor` is main-thread-only, so the
        // removal is handed to the main queue rather than assumed onto the main
        // actor — assuming would trap instead of cleaning up.
        let box = monitors
        guard !box.isEmpty else { return }
        DispatchQueue.main.async { box.removeAll() }
    }

    /// Installs the global monitors. Requires the Accessibility grant for the
    /// keyboard one; `AppDelegate` checks `AXIsProcessTrusted()` before calling
    /// this and keeps the spark disabled while untrusted (ARCHITECTURE §5).
    public func start() {
        guard monitors.isEmpty else { return }
        // Global monitor handlers are delivered on the main thread; the
        // assumption is documented by AppKit and is what lets this class be
        // `@MainActor` without a hop per event.
        if let down = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown], handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleMouseDown(event) }
        }) {
            monitors.add(down)
        }
        if let up = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseUp], handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleMouseUp(event) }
        }) {
            monitors.add(up)
        }
        if let key = NSEvent.addGlobalMonitorForEvents(matching: [.keyUp], handler: { [weak self] event in
            MainActor.assumeIsolated { self?.handleKeyUp(event) }
        }) {
            monitors.add(key)
        }
        // A scroll moves the text out from under the spark, which is anchored
        // to where the selection *was* (PLAN §3.2: the spark goes on scroll).
        // Activity only — a scroll never starts a selection.
        if let scroll = NSEvent.addGlobalMonitorForEvents(matching: [.scrollWheel], handler: { [weak self] _ in
            MainActor.assumeIsolated { self?.onActivity() }
        }) {
            monitors.add(scroll)
        }
        AccessLog.observe.info("selection monitors installed: \(self.monitors.count, privacy: .public)")
    }

    public func stop() {
        pending?.cancel()
        pending = nil
        monitors.removeAll()
    }



    /// Whether a qualifying gesture is reported at all (M6b). Off while the
    /// spark is paused (`SparkGate.reportsGestures` [UI]): every gesture was
    /// otherwise still debounced, dwelled on — a 20 ms poll for up to 5 s —
    /// and resolved to its app through a blocking accessibility call, only for
    /// the gate to drop it. Off cancels a gesture already pending. The
    /// monitors stay installed and activity elsewhere is still reported: it
    /// ends a notice, which the shortcut can still bring up. On is the
    /// default, and turning it on revives nothing — the next gesture reports.
    public func setReportsGestures(_ reports: Bool) {
        reportsGestures = reports
        guard !reports else { return }
        pending?.cancel()
        pending = nil
    }

    // MARK: - Event handling
    //
    // Internal rather than private for `ObserverPauseTests`, which feeds them
    // synthetic events without installing a monitor.

    func handleMouseDown(_ event: NSEvent) {
        mouseDownAt = event.locationInWindow.asScreenPoint(of: event)
        onActivity()
    }

    func handleMouseUp(_ event: NSEvent) {
        let point = event.locationInWindow.asScreenPoint(of: event)
        let qualifies = filter.qualifies(mouseDownAt: mouseDownAt,
                                         mouseUpAt: point,
                                         clickCount: event.clickCount)
        let evidence = filter.evidence(mouseDownAt: mouseDownAt,
                                       mouseUpAt: point,
                                       clickCount: event.clickCount)
        // The mouse-down is spent either way: kept through a paused gesture,
        // it would make the next plain click after the pause a drag.
        mouseDownAt = nil
        guard reportsGestures, qualifies else { return }
        schedule(from: point, evidence: evidence)
    }

    func handleKeyUp(_ event: NSEvent) {
        onActivity()
        guard reportsGestures else { return }
        let shift = event.modifierFlags.contains(.shift)
        guard filter.qualifies(keyCode: event.keyCode, shiftHeld: shift) else { return }
        // A keyboard selection has no mouse-up point: the anchor comes from the
        // selection's own bounds, and the popover degrades honestly when it
        // cannot (`BoundsSource`). With no pointer there is nothing for the
        // evidence to describe, so it stays at the value that claims nothing.
        schedule(from: nil, evidence: .insideTheSelection)
    }

    /// Debounce, then dwell, then report. A new qualifying gesture replaces the
    /// pending one rather than stacking a second detection — "a new selection
    /// while in Spark re-anchors" (ARCHITECTURE §4).
    ///
    /// Internal rather than private for `ObserverDwellTests`, which schedules
    /// a gesture without an `NSEvent`.
    ///
    /// The task is **written** `@MainActor` rather than merely inheriting it.
    /// An unstructured `Task` in a `@MainActor` method inherits that isolation
    /// whatever the capture list says, so the body already ran on the main
    /// thread; spelling it out is what makes the two halves distinguishable.
    /// The dwell belongs here — it only reads `NSEvent.mouseLocation`, which is
    /// main-thread state — while the frontmost lookup is a blocking
    /// accessibility call and is awaited on its own executor.
    func schedule(from mouseUpPoint: CGPoint?, evidence: Geometry.PointerEvidence) {
        pending?.cancel()
        pending = Task { @MainActor [configuration, clock, pointer, frontmost, ownPID, onDetected] in
            try? await clock.sleep(for: configuration.debounce)
            if Task.isCancelled { return }

            var tracker = DwellTracker(start: pointer.current(), now: clock.now(),
                                       required: configuration.dwell,
                                       tolerance: configuration.dwellTolerance)
            let capEnd = clock.now().advanced(by: configuration.dwellCap)
            while !tracker.update(point: pointer.current(), now: clock.now()) {
                if Task.isCancelled || clock.now() >= capEnd { return }
                try? await clock.sleep(for: configuration.dwellPoll)
            }
            if Task.isCancelled { return }

            guard let (app, route) = await frontmost.resolve() else {
                AccessLog.observe.error("no route reported a frontmost application")
                return
            }
            if Task.isCancelled { return }
            let target = SelectionTarget(app: app, mouseUpPoint: mouseUpPoint,
                                         pointerEvidence: evidence, trigger: .gesture)
            AccessLog.observe.debug("""
            gesture: pid=\(target.pid, privacy: .public) \(target.bundleID, privacy: .public) \
            via \(route.rawValue, privacy: .public) pointer=\(evidence.rawValue, privacy: .public)
            """)
            onDetected(target)
        }
    }
}

public extension SelectionObserver {
    /// The spark's delay — Settings › General's `Delay before it appears`
    /// (`SparkTiming.delay` [Core], D9): the pointer rest a gesture needs
    /// before it is reported. It applies from the **next** gesture; one
    /// already pending keeps the dwell it was scheduled with.
    ///
    /// Clamped below `dwellCap`, the bound on how long one gesture may wait:
    /// a dwell as long as the cap could never be satisfied, and the spark
    /// would silently stop appearing. Negative is zero.
    func setDwell(_ dwell: Duration) {
        let longest = configuration.dwellCap - configuration.dwellPoll
        configuration.dwell = min(max(dwell, .zero), longest)
    }

    /// The dwell the next gesture will wait for.
    var dwell: Duration { configuration.dwell }
}

/// The monitor tokens `NSEvent` hands back, in a box that can be touched from
/// `deinit` on any thread. The tokens themselves are opaque and `Any`, which is
/// not `Sendable`; only `removeAll` ever looks at them, and it runs on the main
/// thread.
final class EventMonitors: @unchecked Sendable {
    private let lock = NSLock()
    private var tokens: [Any] = []

    var isEmpty: Bool { lock.withLock { tokens.isEmpty } }
    var count: Int { lock.withLock { tokens.count } }

    func add(_ token: Any) { lock.withLock { tokens.append(token) } }

    /// Main thread only — `NSEvent.removeMonitor` requires it.
    func removeAll() {
        let removed: [Any] = lock.withLock {
            let existing = tokens
            tokens = []
            return existing
        }
        for token in removed { NSEvent.removeMonitor(token) }
    }
}

private extension CGPoint {
    /// A global monitor's events carry no window, so `locationInWindow` is
    /// already in screen coordinates; `NSEvent.mouseLocation` is the documented
    /// fallback for the cases where it is not.
    func asScreenPoint(of event: NSEvent) -> CGPoint {
        event.window == nil ? self : NSEvent.mouseLocation
    }
}
