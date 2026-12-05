//  Workspace.swift — running applications, and which one is in front.
//
//  The frontmost lookup is the single most load-bearing measurement in this
//  module: the paste guard compares it against the pid recorded at selection
//  time, so a stale or absent answer either pastes into the wrong app or
//  refuses every paste. Both failures were observed while running the M0 spike
//  and both are fixed here the way `Tools/spike-ax.swift` fixes them
//  (APP-COMPAT §8, 2026-09-19).

import AppKit
import Dispatch
import Foundation

/// One running application, as a value. `NSRunningApplication` is a reference
/// type with live, notification-driven state; nothing in this module keeps one.
public struct RunningApp: Sendable, Equatable {
    public let pid: pid_t
    public let bundleID: String?
    public let name: String?
    public let bundleURL: URL?

    public init(pid: pid_t, bundleID: String?, name: String?, bundleURL: URL? = nil) {
        self.pid = pid
        self.bundleID = bundleID
        self.name = name
        self.bundleURL = bundleURL
    }

    /// What the guards, the profile table and the Inspector key on. An app with
    /// no bundle id is not matched against any profile and is never excluded by
    /// id, so the empty string is a safe, inert key.
    public var bundleIdentifier: String { bundleID ?? "" }
    public var displayName: String { name ?? bundleIdentifier }
}

public protocol Workspace: Sendable {
    /// `NSWorkspace.shared.frontmostApplication`. **Route 3 only** — see
    /// `FrontmostResolver` for why it is never route 1.
    func frontmostApplication() -> RunningApp?
    func application(pid: pid_t) -> RunningApp?
    func runningApplications() -> [RunningApp]
    /// This process. The reader refuses to read Glint's own windows.
    func ownPID() -> pid_t
}

public struct SystemWorkspace: Workspace {
    public init() {}

    public func frontmostApplication() -> RunningApp? {
        NSWorkspace.shared.frontmostApplication.map(Self.value(of:))
    }

    public func application(pid: pid_t) -> RunningApp? {
        NSRunningApplication(processIdentifier: pid).map(Self.value(of:))
    }

    public func runningApplications() -> [RunningApp] {
        NSWorkspace.shared.runningApplications.map(Self.value(of:))
    }

    public func ownPID() -> pid_t { ProcessInfo.processInfo.processIdentifier }

    private static func value(of app: NSRunningApplication) -> RunningApp {
        RunningApp(pid: app.processIdentifier,
                   bundleID: app.bundleIdentifier,
                   name: app.localizedName,
                   bundleURL: app.bundleURL)
    }
}

/// Resolves the application that is frontmost **right now**, through three
/// routes in order.
///
/// Measured 2026-09-19 (APP-COMPAT §8), and the reason this is not one line:
///
/// * `NSWorkspace.shared.frontmostApplication` is refreshed by workspace
///   notifications delivered on a run loop. Glint has one, so it is usable —
///   but it is last, because a guard that reads a stale value is worse than no
///   guard, and the same code has to be correct in `Tools/spike-ax.swift`,
///   which has no pumped loop.
/// * `AXFocusedApplication` on the system-wide element **returned nothing at
///   all** on macOS 15.7.7, so a single-route implementation degraded silently
///   to "no answer" — and a paste guard with no answer refuses everything.
/// * Every element knows its pid, so the focused *element* answers where the
///   focused *application* does not.
///
/// The route that answered is returned with the answer: `doctor`-style
/// reporting is what made the first failure findable.
public struct FrontmostResolver: Sendable {
    public enum Route: String, Sendable, Equatable {
        case focusedApplication = "AXFocusedApplication (system-wide)"
        case focusedUIElement = "AXFocusedUIElement (system-wide) → pid"
        case workspace = "NSWorkspace.frontmostApplication"
    }

    private let ax: any AXClient
    private let workspace: any Workspace
    /// Where the async variants run their accessibility calls. A dedicated
    /// serial queue for the same reason `SelectionReader` has one: these calls
    /// are synchronous, they carry no messaging timeout (see below), and they
    /// must never be made on the main thread.
    private let queue: DispatchSerialQueue

    /// Glint's own pid, which no route is allowed to answer with.
    ///
    /// It is taken at construction rather than passed per call, and that is the
    /// point. Every production caller wanted the same exclusion and passed the
    /// same value — except one, `Coordinator.beginFromHotkey`, which forgot the
    /// argument and shipped a hotkey that went dead whenever Glint's own panel
    /// held focus. The seam was right, the test for it was right, and neither
    /// could see the caller: `App/` has no test target. An optional parameter
    /// that every caller passes identically is not a choice, it is a chance to
    /// get it wrong, so the choice is gone.
    private let ownPID: pid_t

    public init(ax: any AXClient, workspace: any Workspace) {
        self.ax = ax
        self.workspace = workspace
        ownPID = workspace.ownPID()
        queue = DispatchSerialQueue(label: "com.iskareth.glint.frontmost", qos: .userInitiated)
    }

    /// The frontmost pid, resolved **off the main thread**.
    ///
    /// This is the variant every main-actor caller takes — the gesture path and
    /// the hotkey, both of which have to produce a spark in under 100 ms
    /// (PLAN §3.1 principle 2). `resolvePIDOnCurrentExecutor()` blocks for as
    /// long as the frontmost app takes to answer, and on a cold app that was
    /// measured at 183 ms and 304 ms (APP-COMPAT §8); on the main thread that
    /// is a stall of the whole UI.
    ///
    /// Glint's own pid is skipped on every route, which the detection path
    /// needs just as much as the insertion guard does: route 2 names **Glint**
    /// while the popover is key and for a moment after it is ordered out, and a
    /// `SelectionTarget` built around Glint's own pid makes
    /// `GuardRail.beforeAnyRead` answer `.ownWindow`, `read()` answer
    /// `.blocked`, and the spark never appear — silently, because a blocked
    /// gesture is silent by design (ARCHITECTURE §6 step 5a).
    public func resolvePID() async -> (pid: pid_t, route: Route)? {
        await withCheckedContinuation { continuation in
            queue.async {
                continuation.resume(returning: resolvePIDOnCurrentExecutor())
            }
        }
    }

    public func resolve() async -> (app: RunningApp, route: Route)? {
        guard let (pid, route) = await resolvePID() else { return nil }
        return (application(pid: pid), route)
    }

    /// The synchronous variant, for a caller that is **already** on a serial
    /// executor which is not the main one — `SelectionReader` and
    /// `TextInserter` are the two, and the paste guard of ARCHITECTURE §7 step
    /// 2b is its reason to exist: it runs between two writes and cannot afford
    /// a suspension point.
    ///
    /// Never call this from the main actor. There is no messaging timeout to
    /// bound it: setting one would have to go on the system-wide element, and
    /// `AXUIElementSetMessagingTimeout` there changes the **default for every
    /// element in this process** for the rest of the session, which would
    /// silently override the per-element 0.3 s of PLAN §4.6 step 3.
    /// A route that names Glint is skipped and the next route is tried, rather
    /// than the whole lookup answering with it.
    ///
    ///   This matters because of what the three routes actually measure. Route
    ///   1 (`AXFocusedApplication`) returned nothing at all on macOS 15.7.7
    ///   (APP-COMPAT §8), so route 2 is load-bearing — and route 2 asks which
    ///   element has **keyboard focus**, which is Glint's own popover for as
    ///   long as the popover is key and for a moment after it is ordered out.
    ///   The insertion guard of ARCHITECTURE §7 step 2b then compares Glint's
    ///   pid against the source app's, decides the user has switched away, and
    ///   refuses every insertion — "pressing Return raised an error and nothing
    ///   was inserted" (owner report, M1). Route 3 answers correctly throughout,
    ///   because Glint's panel is non-activating and never becomes the frontmost
    ///   *application*; it just has to be reachable.
    ///
    ///   `Tools/spike-ax.swift` cannot hit this: the spike runs in a terminal
    ///   process that never takes key while it measures.
    public func resolvePIDOnCurrentExecutor() -> (pid: pid_t, route: Route)? {
        // No messaging timeout is ever set on the system-wide element: that
        // would change the global default for this session.
        let systemWide = ax.systemWide()

        if let app = ax.element(AXAttribute.focusedApplication, of: systemWide),
           let pid = ax.pid(of: app), pid > 0, pid != ownPID
        {
            return (pid, .focusedApplication)
        }
        if let focused = ax.element(AXAttribute.focusedUIElement, of: systemWide),
           let pid = ax.pid(of: focused), pid > 0, pid != ownPID
        {
            return (pid, .focusedUIElement)
        }
        if let app = workspace.frontmostApplication(), app.pid > 0, app.pid != ownPID {
            return (app.pid, .workspace)
        }
        return nil
    }

    private func application(pid: pid_t) -> RunningApp {
        workspace.application(pid: pid) ?? RunningApp(pid: pid, bundleID: nil, name: nil)
    }
}
