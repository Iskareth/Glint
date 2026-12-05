//  InspectorWindowController.swift — the Inspector's window (PLAN §4.8).
//
//  A plain titled window, not a panel: it is opened deliberately from the menu
//  bar, it is meant to sit beside the app under test, and it has no business
//  floating over everything. It does **not** activate Glint on its own after
//  the first show, because the whole point is to watch what happens in another
//  app while that app keeps focus — activating would change the very thing
//  being measured, which is the mistake `SparkWindow` made in M1.
//  Closing it hides Glint only when it was the last window of Glint's own
//  still open (`WindowCloseRule`, DESIGN §3); while it is open Glint is in
//  the Dock (`DockIcon`, decision 351).

import AppKit
import GlintAccess
import GlintUI
import SwiftUI

@MainActor
final class InspectorWindowController: NSObject, NSWindowDelegate {
    private let traces: TraceRing
    /// `actions.json`'s report, shown below the reads and exported with them.
    private let actions: ActionsBoard
    private var window: NSWindow?
    private let model: InspectorModel

    init(traces: TraceRing, actions: ActionsBoard) {
        self.traces = traces
        self.actions = actions
        model = InspectorModel(traces: traces)
        super.init()
    }

    func show() {
        model.refresh()
        if let window {
            // In the Dock while it is open (DESIGN decision 351).
            DockIcon.willPresentWindow()
            window.makeKeyAndOrderFront(nil)
            NSApp.activate()
            return
        }

        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 640, height: 520),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "Inspector"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = NSHostingView(
            rootView: InspectorContainer(
                model: model,
                actions: actions,
                onClear: { [weak self] in
                    self?.traces.clear()
                    self?.model.refresh()
                },
                onExport: { [weak self] in self?.export() }
            )
        )
        window.center()
        DockIcon.willPresentWindow()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        self.window = window
    }

    func windowWillClose(_: Notification) {
        // No Dock icon: with no other window of Glint's left open, give focus
        // back rather than sit activated with nothing on screen (DESIGN §3).
        // Asked before letting go of the window — the rule leaves the closing
        // one out by identity. Since M6a closing Settings leaves the
        // Inspector open, so it is often the last window to close.
        if WindowCloseRule.hidesApp(closing: window, among: NSApp.windows) { NSApp.hide(nil) }
        // Out of the Dock a turn later if it was the last (decision 351).
        DockIcon.windowDidClose()
        window = nil
    }

    /// PLAN §4.8's "Export AX snapshot", to a file the user picks.
    ///
    /// A save panel rather than the pasteboard: Glint may never write the
    /// pasteboard except to snapshot it before an insertion and to verify its
    /// own write-back (CLAUDE.md), and an Export button that quietly broke that
    /// rule would be a poor place to learn it. What is written is `[ReadTrace]`,
    /// which holds no selection text at all — that is why this needs no
    /// scrubbing pass and why the file is safe to attach to an issue — beside
    /// the `Actions` section's lines (M5), which name paths, keys and counts,
    /// never a value of `actions.json`'s (`TraceRing.exported(actionsReport:)`).
    private func export() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = "glint-traces.json"
        panel.allowedContentTypes = [.json]
        panel.message = "Structure only — app, role, strategy, lengths and timings. No selected text."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try traces.exported(actionsReport: actions.exportLines).write(to: url)
        } catch {
            let alert = NSAlert()
            alert.messageText = "Glint couldn't write that file."
            alert.informativeText = error.localizedDescription
            alert.runModal()
        }
    }
}

/// Bridges the lock-guarded ring to SwiftUI. The ring is written on the
/// reader's actor and read on the main one, so the snapshot is taken once per
/// notification rather than observed directly.
@MainActor
@Observable
final class InspectorModel {
    private let traces: TraceRing
    private(set) var snapshot: [ReadTrace] = []

    init(traces: TraceRing) {
        self.traces = traces
        snapshot = traces.all
        traces.observe { [weak self] in
            Task { @MainActor in self?.refresh() }
        }
    }

    func refresh() {
        snapshot = traces.all
    }
}

private struct InspectorContainer: View {
    @Bindable var model: InspectorModel
    let actions: ActionsBoard
    let onClear: () -> Void
    let onExport: () -> Void

    var body: some View {
        InspectorView(traces: model.snapshot, actions: actions, onClear: onClear, onExport: onExport)
    }
}
