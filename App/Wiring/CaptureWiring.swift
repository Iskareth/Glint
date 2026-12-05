//  CaptureWiring.swift — the screenshot (M5 lane D, PLAN §3.11).
//
//  The holder `Coordinator` reaches the capture through: the screenshot until
//  it is sent, the permission, the overlay, the capture itself and the
//  optional shortcut. Every rule it applies is a tested value elsewhere —
//  what the screenshot's state is and how a capture ends (`CaptureFlow`
//  [UI]), where the rectangle lands (`CapturePlanner`), who is left out
//  (`CaptureExclusions`), which app the image shows (`CaptureAttribution`),
//  one capture at a time and bounded (`SingleFlightCapturer`), the encoding
//  (`ImageEncoder`) [Access] — so this file only runs them in order.
//
//  The hard rule, quoted whole: "a capture happens only when the user draws
//  one — never passively, never on a timer. It is shown in the popover before
//  it is sent, held in memory only and sent as base64 — never written to
//  disk, not even as a temporary file. Glint's own windows and the excluded
//  apps (password managers) are left out of the image, silently." A capture
//  starts only from `Coordinator+Capture`, on the button or the shortcut; the
//  image lives in `flow` and nowhere else.

import AppKit
import Foundation
import GlintAccess
import GlintCore
import GlintUI
import os

/// What a finished capture asks of `Coordinator`.
struct CaptureRun {
    let ending: CaptureFlow.Ending
    /// The drawn rectangle, AppKit global points; nil when it was cancelled.
    let drawn: CGRect?
    /// The app the image shows; nil when nothing was captured or attributed.
    let source: CaptureSource?
    /// When the overlay reported the mouse-up that drew the rectangle; nil
    /// when it was cancelled. What OWNER-CHECKS item 80 times from.
    var mouseUp: ContinuousClock.Instant?

    /// Whole milliseconds since the mouse-up, for the log.
    func millisecondsSinceMouseUp() -> Int64? {
        mouseUp.map { CaptureRun.milliseconds(ContinuousClock.now - $0) }
    }

    static func milliseconds(_ duration: Duration) -> Int64 {
        duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000
    }
}

@MainActor
final class CaptureWiring {
    weak var host: Coordinator?

    private let log = Logger(subsystem: "com.iskareth.glint", category: "capture")

    /// The screenshot and the capture in flight, as a tested value.
    private var flow = CaptureFlow()
    /// The system capturer, always behind single flight and its bounded wait.
    private let capturer = SingleFlightCapturer(inner: SystemScreenCapturer(), clock: SystemClock())
    private let windows: any WindowLister = SystemWindowLister()
    private let encoder = ImageEncoder()
    private let overlay = CaptureOverlayController()
    private let shortcut = CaptureShortcut()

    /// Installs the optional capture shortcut at launch (`AppDelegate`). Off
    /// by default; registered only when `CaptureShortcutPolicy` says so.
    /// Nothing about the permission is asked here.
    func launch() {
        shortcut.install { [weak self] in self?.host?.invokeCapture() }
    }

    /// The screenshots not yet sent. A sent one stays as the thumbnail and is
    /// never pending again.
    var pendingImages: [ImageAttachment] { flow.pendingImages }

    /// The pending screenshots went with a turn.
    func didSend() {
        flow.didSend()
        publish()
    }

    /// Whether the capture button is offered: the route's model reads images.
    /// Without the permission it is offered all the same, and leads to the
    /// Screenshots setup window (DESIGN decision 69).
    func refreshAvailability(acceptsImages: Bool) {
        host?.session.captureAvailable = acceptsImages
    }

    /// ⌫ on the thumbnail. Only an unsent screenshot goes.
    func removeAttachment() {
        guard flow.remove() else { return }
        log.debug("screenshot removed before it was sent")
        publish()
    }

    /// The invocation shortcut pressed while the overlay is up, or while the
    /// capture runs: the capture ends now, and its overlay with it.
    func cancel() {
        guard let ending = flow.cancel() else { return }
        log.debug("capture cancelled by the invocation shortcut")
        overlay.cancel()
        host?.endCapture(CaptureRun(ending: ending, drawn: nil, source: nil))
    }

    /// The Screenshots setup window.
    func openSetup() {
        host?.openScreenshotSetup()
    }

    /// The popover session ended: the screenshot goes with it — the flow's
    /// copy now, and the popover's once the popover has faded out. Cleared
    /// at once, the fading panel would lose its preview row and its context
    /// line's `Screenshot of …` mid-fade; left alone, the popover's copy (up
    /// to 3.5 MB) would stay referenced until the next popover or notice.
    /// After the fade it goes only while nothing shows the session model —
    /// idle or the spark (`CaptureFlow.mayReleaseShownScreenshot`) — and
    /// then the popover gets what the flow holds, which is nothing.
    func sessionEnded() {
        flow.sessionEnded()
        overlay.cancel()
        Task { @MainActor [weak self] in
            try? await Task.sleep(for: CaptureFlow.shownScreenshotReleaseDelay)
            guard let self, let host,
                  CaptureFlow.mayReleaseShownScreenshot(in: host.captureContext)
            else { return }
            publish()
        }
    }

    // MARK: - For Coordinator+Capture

    /// Whether the screen-recording permission is granted. Never prompts.
    var hasPermission: Bool { capturer.preflight() }

    /// A capture's ticket, or nil when none may start (`CaptureFlow.begin`).
    func begin(_ entry: CaptureFlow.Entry, in context: CaptureFlow.Context,
               acceptsImages: Bool) -> CaptureFlow.Ticket?
    {
        flow.begin(entry, in: context, acceptsImages: acceptsImages)
    }

    /// The overlay, then — once drawn — the plan, the attribution, the capture
    /// and the encoding. Nil when the ticket ended meanwhile (the invocation
    /// shortcut, or the session going): what it came to is dropped.
    func run(_ ticket: CaptureFlow.Ticket) async -> CaptureRun? {
        let screens = CaptureScreen.current()
        let (drawn, reportedAt) = await draw(on: screens)
        var rect: CGRect?
        var source: CaptureSource?
        var mouseUp: ContinuousClock.Instant?
        let outcome: CaptureFlow.Outcome
        switch drawn {
        case .cancelled:
            outcome = .cancelled
        case let .drawn(drawnRect, displayID):
            rect = drawnRect
            mouseUp = reportedAt
            (outcome, source) = await take(drawnRect, displayID: displayID, screens: screens, mouseUp: reportedAt)
        }
        // Re-read after the awaits: the ticket may have been cancelled, or the
        // session ended, while the overlay was up or the system worked.
        guard let ending = flow.finish(ticket, with: outcome) else {
            log.notice("a capture ended after its ticket had; dropped")
            return nil
        }
        publish()
        return CaptureRun(ending: ending, drawn: rect, source: source, mouseUp: mouseUp)
    }

    // MARK: - The steps

    /// The overlay's outcome, and when it reported it: for a drawn
    /// rectangle, the mouse-up — the overlay reports from its `mouseUp`,
    /// once its windows are ordered out.
    private func draw(on screens: [CaptureScreen]) async
        -> (CaptureOverlayController.Outcome, ContinuousClock.Instant)
    {
        await withCheckedContinuation { continuation in
            overlay.begin(on: screens, pointer: NSEvent.mouseLocation) { outcome in
                continuation.resume(returning: (outcome, ContinuousClock.now))
            }
        }
    }

    private func take(_ rect: CGRect, displayID: UInt32, screens: [CaptureScreen],
                      mouseUp: ContinuousClock.Instant) async -> (CaptureFlow.Outcome, CaptureSource?)
    {
        guard let screen = screens.first(where: { $0.displayID == displayID }),
              let plan = CapturePlanner.plan(rect, on: CaptureDisplay(id: displayID, frame: screen.frame,
                                                                      scale: screen.scale))
        else {
            log.error("capture: no plan for the drawn rectangle on display \(displayID, privacy: .public)")
            return (.failed, nil)
        }
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let exclusions = CaptureExclusions(profiles: host?.access.profiles)
        // At mouse-up, before the capture: which app is under the rectangle.
        let source = CaptureAttribution.source(
            of: plan.globalRect,
            primaryFrameMaxY: NSScreen.screens.first?.frame.maxY ?? screen.frame.maxY,
            windows: windows.onScreenWindows(),
            exclusions: exclusions,
            ownPID: ownPID,
            frontmost: host?.access.workspace.frontmostApplication(),
            unattributedName: Copy.Capture.unattributedApp
        )
        let scope = plan.scope(exclusions: exclusions, ownPID: ownPID, ownWindowsShown: Self.ownWindowsShown())
        let captured = await capturer.capture(plan.request, within: scope)
        let image: CGImage
        switch captured {
        case let .success(value):
            image = value
        case let .failure(failure):
            log.error("capture failed: \(String(describing: failure), privacy: .public)")
            return (.failed, source)
        }
        // Off the main actor: a PNG of 1,920 pixels is not instant.
        let encoder = encoder
        let origin = source.origin
        let encoded = await Task.detached(priority: .userInitiated) {
            encoder.encode(image, origin: origin)
        }.value
        guard let encoded else {
            log.error("capture: no encoding fits the limits")
            return (.failed, source)
        }
        let elapsed = CaptureRun.milliseconds(ContinuousClock.now - mouseUp)
        // Sizes and timings only; the app's name is content. The time runs
        // from the mouse-up through the plan, attribution, capture and
        // encoding; `screenshot shown` adds the popover's re-show.
        log.notice("""
        captured \(encoded.attachment.description, privacy: .public) \
        (\(String(describing: encoded.step), privacy: .public)) \
        \(elapsed, privacy: .public) ms after mouse-up, \
        from \(source.origin.appName, privacy: .private)
        """)
        return (.captured(encoded.attachment), source)
    }

    /// Whether a window of Glint's is on screen at mouse-up that the capture
    /// does not order out itself: the companion window, the Inspector, the
    /// Screenshots window, an alert — every ordinary window, below the
    /// status-bar level. The popover, the spark and the overlay sit at that
    /// level or above and are out of the way by now; the menu-bar item no
    /// filter can leave out either way (OWNER-CHECKS item 76). Only where
    /// the system does not list Glint among the shareable apps does this
    /// matter: the capture is then refused rather than taken with the
    /// window in it (`CaptureScope.leavesGlintOut`).
    private static func ownWindowsShown() -> Bool {
        NSApp.windows.contains { window in
            window.isVisible && window.isOnActiveSpace
                && window.level.rawValue < NSWindow.Level.statusBar.rawValue
        }
    }

    /// The popover shows what the flow holds.
    private func publish() {
        host?.session.attachment = flow.attachment
    }
}
