//  ScreenshotSetupWindowController.swift — the Screenshots setup window (M5
//  lane D, DESIGN decision 69): the Screen & System Audio Recording
//  permission, asked for only from here.
//
//  It opens only from the capture button (or the capture shortcut) without
//  the permission, and since M6a from onboarding's `Set up screenshots…` and
//  Settings › Privacy's `Set up…` — from nowhere by itself (DESIGN §3).
//  Nothing is asked at launch, and with the permission declined Glint works
//  fully — the button only leads here (PLAN §3.11 c7). Closing it hides Glint
//  only when no other window of Glint's is still open (`WindowCloseRule`);
//  while it is open Glint is in the Dock (`DockIcon`, decision 351).
//
//  - `Allow…` is the only caller of the system prompt
//    (`SystemScreenCapturer.requestAccess`).
//  - `Open System Settings` opens the Screen Recording pane.
//  - The status line is read when the window becomes key — never polled.
//  - `Restart Glint` relaunches (`Relaunch`): the grant takes hold only in a
//    process started after it.

import AppKit
import GlintAccess
import GlintUI
import os
import SwiftUI

@MainActor
final class ScreenshotSetupWindowController: NSObject, NSWindowDelegate {
    private let log = Logger(subsystem: "com.iskareth.glint", category: "capture")
    /// Stateless and thin: only the preflight and the request are used here.
    private let capturer = SystemScreenCapturer()
    private var window: NSWindow?
    private lazy var model = ScreenshotSetupModel(
        allow: { [weak self] in self?.allow() },
        openSettings: { [weak self] in self?.openSettings() },
        restart: { Relaunch.now() }
    )

    /// The Screen Recording pane of System Settings.
    static let settingsURL = "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture"

    func show() {
        refreshStatus()
        if let window {
            // In the Dock while it is open (DESIGN decision 351).
            DockIcon.willPresentWindow()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 440, height: 160),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = Copy.Capture.setupTitle
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(rootView: ScreenshotSetupView(model: model))
        window.center()
        DockIcon.willPresentWindow()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        self.window = window
        log.notice("Screenshots setup window shown")
    }

    // MARK: NSWindowDelegate

    /// Coming back from System Settings: what the system says now.
    func windowDidBecomeKey(_: Notification) {
        refreshStatus()
    }

    func windowWillClose(_: Notification) {
        // No Dock icon: with no other window of Glint's left open, give focus
        // back rather than sit activated with nothing on screen (DESIGN §3).
        // Since M6a this window opens over onboarding and Settings, and
        // hiding the app would take the companion window with it
        // (`WindowCloseRule`).
        if WindowCloseRule.hidesApp(closing: window, among: NSApp.windows) { NSApp.hide(nil) }
        // Out of the Dock a turn later if it was the last (decision 351).
        DockIcon.windowDidClose()
    }

    // MARK: Actions

    private func allow() {
        let granted = capturer.requestAccess()
        log.notice("screen-recording access requested; granted now: \(granted, privacy: .public)")
        refreshStatus()
    }

    private func openSettings() {
        guard let url = URL(string: Self.settingsURL) else { return }
        NSWorkspace.shared.open(url)
    }

    private func refreshStatus() {
        model.isAllowed = capturer.preflight()
    }
}
