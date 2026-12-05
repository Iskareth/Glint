//  PracticeLauncher.swift — opens and ends `Glint Practice.app`, Try it's
//  sample email (M6a lane O, D29).
//
//  The helper is the one app of Glint's own that it launches, and only from
//  Try it's `Open the practice email` (Terminal, the browser and System
//  Settings open only on a click too). It is a separate process with its
//  own bundle id, so the spark, the popover, the paste and the read-back meet
//  it exactly as they meet any other app, and every guard Glint has stays
//  literal: Glint never acts on its own windows, and this is not one of them.
//
//  When to launch and when to signal is `PracticeSession` [UI]; this file
//  performs what it returns, and nothing else:
//
//    · **Launch.** First any running instance with the helper's bundle id
//      whose bundle lies inside Glint's own is ended — a stale one, left by a
//      Glint that crashed before its helper noticed — then a **new instance**
//      is launched with its frame and Glint's pid, so it always gets this
//      `--frame` and watches this parent. Added to no recent-items list.
//    · **Watch.** The `NSRunningApplication` the launch returns is kept, and
//      its termination is heard from the workspace's notification.
//    · **End.** `SIGTERM` to that pid, **only while the kept process has not
//      terminated and still carries the helper's bundle id** — a pid the
//      helper gave up may belong to another process by now. No Apple Event,
//      so no Automation prompt (D29).
//
//    · **Come back.** When the user ends the email themselves and the window is
//      on Try it, `PracticeSession` says to bring the window forward, and to
//      look again twice in case macOS activated another app after that
//      (DESIGN decision 245). This file asks the window through the three
//      closures below and performs that; it decides nothing.
//
//  The helper also ends itself: when its window closes, on `SIGTERM`, and
//  when Glint exits (a watch on its parent's pid), so a crash of Glint leaves
//  nothing behind for long. It writes nothing, and nothing the user selects
//  or receives passes through here.

import AppKit
import Darwin
import GlintCore
import GlintUI
import os

@MainActor
final class PracticeLauncher {
    private var session = PracticeSession()
    /// The helper this session launched, while Glint knows of it.
    private var runningApp: NSRunningApplication?
    /// Installed with the first launch and kept: the launcher lives as long
    /// as the onboarding section, which lives as long as Glint.
    private var terminationObserver: (any NSObjectProtocol)?
    /// The next look at whether the window kept the front; one at a time.
    private var forwardCheck: Task<Void, Never>?
    private let log = Logger(subsystem: "com.iskareth.glint", category: "onboarding")

    /// Whether the companion window is open on Try it, now.
    var companionOnTryIt: () -> Bool = { false }
    /// Whether Glint is the active app with that window key, now.
    var companionIsFront: () -> Bool = { false }
    /// Brings that window forward and makes it key.
    var bringCompanionForward: () -> Void = {}

    /// `Glint Practice.app`, inside Glint's own bundle.
    private static var helperURL: URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/Glint Practice.app", isDirectory: true)
    }

    /// `Open the practice email`, with the window's frame (`TryItLayout`), or
    /// none for the helper to centre itself.
    func open(frame: CGRect?) {
        perform(session.handle(.open), frame: frame)
    }

    /// Leaving Try it, or closing the window.
    func end() {
        perform(session.handle(.close), frame: nil)
    }

    private func perform(_ effects: [PracticeSession.Effect], frame: CGRect?) {
        for effect in effects {
            switch effect {
            case .launch: launch(frame: frame)
            case let .bringForward(pid): bringForward(pid)
            case let .signal(pid): signal(pid)
            case .bringCompanionForward: comeForward()
            case let .checkForward(delay): scheduleForwardCheck(after: delay)
            }
        }
    }

    private func handle(_ event: PracticeSession.Event) {
        perform(session.handle(event), frame: nil)
    }

    // MARK: - Launch

    private func launch(frame: CGRect?) {
        endStaleInstances()
        let url = Self.helperURL
        guard FileManager.default.fileExists(atPath: url.path) else {
            log.error("the practice helper is not in Glint's bundle")
            handle(.launchFailed)
            return
        }
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        configuration.activates = true
        configuration.addsToRecentItems = false
        var arguments = ["--parent", String(ProcessInfo.processInfo.processIdentifier)]
        if let frame { arguments += ["--frame", TryItLayout.argument(frame)] }
        configuration.arguments = arguments
        // The click was in Glint's window, so Glint may hand activation on
        // (macOS 14's cooperative activation).
        NSApp.yieldActivation(toApplicationWithBundleIdentifier: GlintBundleID.practice)
        log.notice("launching the practice helper")
        NSWorkspace.shared.openApplication(at: url, configuration: configuration) { app, error in
            // Called off the main actor; the pid is all that crosses.
            let pid = app?.processIdentifier
            let code = (error as NSError?)?.code
            Task { @MainActor [weak self] in self?.launched(pid: pid, errorCode: code) }
        }
    }

    /// The launch's answer, back on the main actor — perhaps after the step
    /// was left, which the session has kept (`PracticeSession`).
    private func launched(pid: pid_t?, errorCode: Int?) {
        guard let pid,
              let app = NSRunningApplication(processIdentifier: pid),
              app.bundleIdentifier == GlintBundleID.practice
        else {
            log.error("the practice helper did not launch (\(errorCode ?? 0, privacy: .public))")
            handle(.launchFailed)
            return
        }
        runningApp = app
        observeTermination()
        handle(.launched(pid: pid))
        // It may have gone before Glint heard of it.
        // Not the user's doing: nothing was on screen for them to end.
        if app.isTerminated {
            runningApp = nil
            handle(.terminated(companionOnTryIt: false))
        }
    }

    /// Ends any helper still running from Glint's own bundle, other than the
    /// one this session holds: a stale one after a crash.
    private func endStaleInstances() {
        let ownBundle = Bundle.main.bundleURL.standardizedFileURL.path + "/"
        for app in NSRunningApplication.runningApplications(withBundleIdentifier: GlintBundleID.practice)
            where app.processIdentifier != runningApp?.processIdentifier
            && app.bundleURL?.standardizedFileURL.path.hasPrefix(ownBundle) == true
        {
            guard !app.isTerminated, app.bundleIdentifier == GlintBundleID.practice else { continue }
            log.notice("ending a stale practice helper (pid \(app.processIdentifier, privacy: .public))")
            kill(app.processIdentifier, SIGTERM)
        }
    }

    // MARK: - Watch

    private func observeTermination() {
        guard terminationObserver == nil else { return }
        terminationObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            let pid = app?.processIdentifier
            MainActor.assumeIsolated {
                guard let self, let pid, pid == self.runningApp?.processIdentifier else { return }
                self.log.notice("the practice helper ended (pid \(pid, privacy: .public))")
                self.runningApp = nil
                self.handle(.terminated(companionOnTryIt: self.companionOnTryIt()))
            }
        }
    }

    // MARK: - End

    /// `SIGTERM`, only to the helper Glint launched and only while it still
    /// runs as the helper (D29).
    private func signal(_ pid: pid_t) {
        guard let app = runningApp, app.processIdentifier == pid,
              !app.isTerminated, app.bundleIdentifier == GlintBundleID.practice
        else {
            log.notice("not signalling pid \(pid, privacy: .public): it is no longer the practice helper")
            return
        }
        log.notice("ending the practice helper (pid \(pid, privacy: .public))")
        kill(pid, SIGTERM)
    }

    /// The user asked for the email again while it is open.
    private func bringForward(_ pid: pid_t) {
        guard let app = runningApp, app.processIdentifier == pid, !app.isTerminated else { return }
        NSApp.yieldActivation(to: app)
        _ = app.activate(from: NSRunningApplication.current, options: [])
    }

    // MARK: - Come back

    private func comeForward() {
        log.notice("the practice email was ended by hand: bringing the window forward")
        bringCompanionForward()
    }

    /// `PracticeSession` is told what is true when the wait is over, not when
    /// it began: the user may have moved on (CLAUDE.md pattern 5).
    private func scheduleForwardCheck(after delay: Duration) {
        forwardCheck?.cancel()
        forwardCheck = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            self.handle(.forwardCheck(companionOnTryIt: self.companionOnTryIt(),
                                      companionIsFront: self.companionIsFront()))
        }
    }
}
