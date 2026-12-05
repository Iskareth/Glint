//  Coordinator+Capture.swift — a screenshot drawn by the user (M5 lane D,
//  PLAN §3.11; DESIGN §4.1, decisions 63, 69).
//
//  Two ways in: the capture button in the popover (O1), and the optional
//  global shortcut, off by default, which opens Ask with the screenshot and
//  reads no text at all (DESIGN decision L10 of the M5 plan) — no ⌘C is ever
//  posted on a path the user did not aim at text.
//
//  **Capturing** is a phase with no panel, like Applying: the panel is ordered
//  out at once (`hideForCapture`), a dismissal is ignored while it lasts, and
//  every outcome shows the popover again where it was. What each outcome
//  means is `CaptureFlow` [UI], a tested value; this file applies it to the
//  phase, the panel and the session.

import AppKit
import Foundation
import GlintAccess
import GlintCore
import GlintUI
import os

extension Coordinator {
    /// The capture button, from Prompt, Result or Error.
    ///
    /// Without the permission the button opens the Screenshots setup window
    /// and the popover closes, as an error row's window action does (DESIGN
    /// decision 69): a window takes the system prompt's key, and an error row
    /// belongs to a turn. Nothing is asked of the system here.
    func startCapture() {
        let context = captureContext
        let acceptsImages = captureAcceptsImages
        guard CaptureFlow.entry(for: .button, in: context, acceptsImages: acceptsImages) != nil else {
            log.debug("""
            capture button outside Prompt, Result or Error, or for a model that reads no images \
            (\(acceptsImages, privacy: .public)); ignored
            """)
            return
        }
        guard capture.hasPermission else {
            log.notice("capture without the screen-recording permission: opening the Screenshots setup window")
            dismiss(.errorAction)
            capture.openSetup()
            return
        }
        guard let ticket = capture.begin(.button, in: context, acceptsImages: acceptsImages) else { return }
        beginCapturing(ticket)
    }

    /// The optional capture shortcut: from idle or the spark, the capture-first
    /// path; with the popover open, the capture button; while a capture runs,
    /// the way out of it, like the invocation shortcut.
    func invokeCapture() {
        guard phase != .capturing else {
            capture.cancel()
            return
        }
        // A notice is not a popover the user is working in: it goes, and the
        // press carries on — as the invocation shortcut treats one.
        if phase == .notice { dismiss(.noticeEnded) }
        let context = captureContext
        let acceptsImages = captureAcceptsImages
        guard let entry = CaptureFlow.entry(for: .shortcut, in: context, acceptsImages: acceptsImages) else {
            log.debug("""
            capture shortcut pressed while busy, or for a model that reads no images \
            (\(acceptsImages, privacy: .public)); ignored
            """)
            return
        }
        guard entry == .shortcut else {
            startCapture()
            return
        }
        guard capture.hasPermission else {
            log.notice("capture shortcut without the screen-recording permission: opening the Screenshots setup window")
            openScreenshotSetup()
            return
        }
        guard let ticket = capture.begin(.shortcut, in: context, acceptsImages: acceptsImages) else { return }
        if phase == .spark { spark.dismiss() }
        beginCapturing(ticket)
    }

    /// A capture's ending, applied: the popover back, Ask opened, or nothing.
    func endCapture(_ run: CaptureRun) {
        switch run.ending {
        case let .reshow(failed):
            guard phase == .capturing else { return }
            phase = .panel
            session.noticeRow = CaptureFlow.notice(after: failed, current: session.noticeRow)
            panel.reshowAfterCapture()
            // What a turn would send changed with the screenshot.
            refreshDisclosure()
            if !failed, let elapsed = run.millisecondsSinceMouseUp() {
                log.notice("screenshot shown \(elapsed, privacy: .public) ms after mouse-up")
            }
        case let .openAsk(failed):
            Task { [weak self] in
                guard let self else { return }
                // Timed when the panel is shown — as on the button path,
                // where the re-show is the line — not when `presentPrompt`
                // returns, which is after the engine's warm-up: on a cold or
                // busy engine that is a spawn and its `/clear`, and the line
                // read as the popover's latency (the M5 review, finding 3).
                await openAsk(drawn: run.drawn, source: run.source, failed: failed) { [weak self] in
                    guard let self, !failed, let elapsed = run.millisecondsSinceMouseUp() else { return }
                    log.notice("screenshot shown \(elapsed, privacy: .public) ms after mouse-up")
                }
            }
        case .endQuietly:
            guard phase == .capturing else { return }
            selection = nil
            target = nil
            phase = .idle
        }
    }

    // MARK: - Private

    /// The phase, as the capture flow names it.
    var captureContext: CaptureFlow.Context {
        switch phase {
        case .idle: .idle
        case .spark: .spark
        case .panel: .panel(session.state)
        case .opening, .notice, .applying, .capturing: .busy
        }
    }

    /// Whether the model a turn would go to reads images. With the popover
    /// open, what the capture button shows (`captureAvailable`, refreshed with
    /// What's sent), so the shortcut acting as the button agrees with it;
    /// from idle or the spark, the route a first turn would take now.
    private var captureAcceptsImages: Bool {
        phase == .panel ? session.captureAvailable : prospectiveRoute().acceptsImages
    }

    /// Synchronous with the press, before any `await`: the phase is what makes
    /// a second press the way out rather than a second capture.
    private func beginCapturing(_ ticket: CaptureFlow.Ticket) {
        phase = .capturing
        if ticket.entry == .button {
            // At once, no fade: no frame of the panel may reach the image.
            panel.hideForCapture()
        }
        Task { [weak self] in
            guard let self, let run = await capture.run(ticket) else { return }
            endCapture(run)
        }
    }

    /// The capture-first path's popover: Ask, the screenshot attached, no text
    /// read — its selection is the target's own `emptySelection()`, the
    /// `Selection` of an invocation whose read never ran. The target is
    /// `CaptureAttribution.target`'s: the app the image shows, else the
    /// frontmost one, never Glint or an excluded app; with neither, it ends
    /// silently.
    private func openAsk(drawn: CGRect?, source: CaptureSource?, failed: Bool,
                         onShown: @escaping () -> Void) async {
        guard phase == .capturing else { return }
        let shown = source?.ownerPID.flatMap { access.workspace.application(pid: $0) }
        guard let app = CaptureAttribution.target(
            shown: shown,
            frontmost: access.workspace.frontmostApplication(),
            exclusions: CaptureExclusions(profiles: access.profiles),
            ownPID: access.workspace.ownPID()
        ) else {
            log.notice("capture-first: no app to open the popover for (none, Glint or excluded); ending")
            capture.sessionEnded()
            phase = .idle
            return
        }
        let rect = drawn ?? Geometry.point(NSEvent.mouseLocation)
        let target = SelectionTarget(app: app, mouseUpPoint: CGPoint(x: rect.midX, y: rect.midY),
                                     trigger: .explicit)
        // The screenshot is on the capture holder already (`CaptureWiring.run`);
        // `presentPrompt` shows it from there.
        await presentPrompt(
            target: target,
            selection: target.emptySelection(),
            mode: .ask,
            notice: failed ? .captureFailed : nil,
            editableFocus: false,
            anchor: AnchorRect(rect: rect, source: .selectionBounds),
            morphingFrom: nil,
            onShown: onShown
        )
    }
}
