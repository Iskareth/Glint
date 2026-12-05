//  ShortcutRecorder.swift — Glint's own shortcut recorder (M6a, D14, D38).
//
//  KeyboardShortcuts' recorder is an `NSSearchField` — a system look in the
//  Obsidian window — and cannot record a double tap, so Glint records on the
//  library's public API instead: `Shortcut(event:)`, `isTakenBySystem`,
//  `setShortcut` and `isEnabled`. Its face is GlintUI's `ShortcutField`, pure
//  SwiftUI and render-tested; this file is only the part no test can drive —
//  first responder, the event monitor and the hot keys.
//
//  ## While it records
//
//  · `KeyboardShortcuts.isEnabled = false`, which unregisters every Carbon
//    hot key, so the chord being recorded reaches the recorder rather than
//    opening Glint (the library's own recorder does the same through its
//    internal `isPaused`).
//  · **A local event monitor** sees every key before the window's key
//    equivalents — the only way the recorder, and not Continue's ⏎ or a
//    menu's ⌘W or ⌘Q, gets the key. What it does with each event is
//    `ShortcutCapture` [Access], a tested value: key-downs are consumed but
//    Tab; `flagsChanged` feeds the double-tap detectors and goes on; a mouse
//    up goes on, and one outside the field ends recording.
//
//  ## The one way out
//
//  A hot key Glint does not hold is a press that reaches the user's
//  document (Hotkey.swift), and a monitor left installed swallows every key
//  typed in Glint's window afterwards. So there is exactly one
//  `endRecording()`, which removes the monitor and gives the hot keys back,
//  and every way out calls it: a commit, a cancel, losing first responder —
//  which the window forces on resign and on close
//  (`CompanionWindowController.releaseRecorderFocus`) — and leaving the
//  window. It is idempotent (`RecorderGrepTests` holds all of this: this
//  file's exits in `everyWayOutEndsTheRecording`, and the window's half —
//  focus dropped on resign, close and `closeNow` before the hot key is
//  checked, and the check told when a recorder may be recording — in
//  `theWindowEndsARecordingBeforeTheHotKeyIsChecked`).

import AppKit
import Carbon.HIToolbox
import GlintAccess
import GlintCore
import GlintUI
import KeyboardShortcuts
import os
import SwiftUI

/// What a recording came to, for the section to say and apply.
enum ShortcutRecorderOutcome {
    /// Recording started: an earlier verdict is no longer worth showing.
    case began
    /// Accepted or warned about, and stored (D38).
    case stored(ShortcutAssessment)
    /// Refused — before the rules or by them. Recording goes on.
    case refused(ShortcutNotice)
    /// ⌫: the chord was cleared.
    case cleared
    /// ⌫ refused: clearing it would leave no way in (D15).
    case clearRefused
    /// A double tap of this modifier was recorded (the invoke recorder only).
    case doubleTap(DoubleTapModifier)
    /// Esc, Tab, a click elsewhere, or focus lost: nothing changed.
    case cancelled
}

/// The recorder for one of Glint's two chords.
struct ShortcutRecorder: NSViewRepresentable {
    let name: KeyboardShortcuts.Name
    /// Which of Glint's chords this records: the rules judge each as itself
    /// — ⌃Space's exception is the invoke chord's alone (decision 253).
    let role: GlintChord
    /// Glint's other chord, which this one may not equal (D38 rule 3).
    let otherName: KeyboardShortcuts.Name
    /// Whether a double tap may be recorded here: the invoke recorder's tap
    /// is the double tap's setting (D14); the capture chord has none.
    let acceptsDoubleTap: Bool
    /// What VoiceOver calls it.
    let accessibilityTitle: String
    /// The known apps found installed, for a warning's names (D38 rule 6).
    let installedApps: () -> Set<String>
    /// Whether ⌫ may clear the chord (D15).
    let mayClear: () -> Bool
    let onOutcome: (ShortcutRecorderOutcome) -> Void

    func makeNSView(context _: Context) -> ShortcutRecorderView {
        ShortcutRecorderView()
    }

    func updateNSView(_ view: ShortcutRecorderView, context: Context) {
        view.configure(self, isEnabled: context.environment.isEnabled)
    }

    func sizeThatFits(_: ProposedViewSize, nsView view: ShortcutRecorderView, context _: Context) -> CGSize? {
        view.fittingSize
    }

    static func dismantleNSView(_ view: ShortcutRecorderView, coordinator _: ()) {
        view.endRecording()
    }
}

/// The `NSView` that takes first responder and records.
final class ShortcutRecorderView: NSView {
    private let log = Logger(subsystem: "com.iskareth.glint", category: "hotkey")
    /// The face, in its own hosting view: it hears no SwiftUI environment
    /// from the pane, so its enabled state is given here.
    private let face = NSHostingView(rootView: AnyView(ShortcutField(chord: nil, isRecording: false)))
    private var recorder: ShortcutRecorder?
    private var capture = ShortcutCapture()
    /// `addLocalMonitorForEvents` answers `Any?`, and `removeMonitor` takes
    /// `Any`.
    private var monitor: Any?
    private(set) var isRecording = false
    private var isEnabled = true
    private var hasFocus = false

    init() {
        super.init(frame: .zero)
        face.translatesAutoresizingMaskIntoConstraints = false
        addSubview(face)
        NSLayoutConstraint.activate([
            face.leadingAnchor.constraint(equalTo: leadingAnchor),
            face.trailingAnchor.constraint(equalTo: trailingAnchor),
            face.topAnchor.constraint(equalTo: topAnchor),
            face.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
        focusRingType = .none
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityHelp(Copy.General.recorderHint)
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) {
        nil
    }

    func configure(_ recorder: ShortcutRecorder, isEnabled: Bool) {
        self.recorder = recorder
        self.isEnabled = isEnabled
        if !isEnabled, isRecording { cancel() }
        refresh()
    }

    override var intrinsicContentSize: NSSize { face.fittingSize }
    override var fittingSize: NSSize { face.fittingSize }

    // MARK: - Starting

    /// Every click on the field is the recorder's, not the face's.
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview, !isHidden else { return nil }
        return bounds.contains(convert(point, from: superview)) ? self : nil
    }

    override var acceptsFirstResponder: Bool { isEnabled }
    override var canBecomeKeyView: Bool { isEnabled }

    override func becomeFirstResponder() -> Bool {
        hasFocus = true
        refresh()
        return true
    }

    override func mouseDown(with _: NSEvent) {
        startRecording()
    }

    /// Space starts recording a focused field, as it presses a button.
    override func keyDown(with event: NSEvent) {
        if !isRecording, Int(event.keyCode) == kVK_Space,
           event.modifierFlags.intersection(ChordInput.chordModifiers).isEmpty
        {
            startRecording()
        } else {
            super.keyDown(with: event)
        }
    }

    override func accessibilityPerformPress() -> Bool {
        startRecording()
        return isRecording
    }

    private func startRecording() {
        guard isEnabled, !isRecording, let window, window.makeFirstResponder(self) else { return }
        isRecording = true
        capture = ShortcutCapture()
        KeyboardShortcuts.isEnabled = false
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseUp, .rightMouseUp]) {
            [weak self] event in
            let consumed = MainActor.assumeIsolated { self?.handle(event) ?? false }
            return consumed ? nil : event
        }
        log.debug("recording a shortcut: hot keys off until it ends")
        refresh()
        recorder?.onOutcome(.began)
    }

    // MARK: - While recording

    /// One event from the monitor; true when the recorder keeps it.
    private func handle(_ event: NSEvent) -> Bool {
        guard isRecording else { return false }
        let decision: ShortcutCapture.Decision
        switch event.type {
        case .leftMouseUp, .rightMouseUp:
            let point = convert(event.locationInWindow, from: nil)
            if event.window !== window || !bounds.insetBy(dx: -3, dy: -3).contains(point) { cancel() }
            return false
        case .keyDown:
            decision = capture.handle(.keyDown(carbonKeyCode: Int(event.keyCode), modifiers: event.modifierFlags),
                                      now: .now)
        case .flagsChanged:
            decision = capture.handle(.flagsChanged(event.modifierFlags), now: .now)
        default:
            return false
        }
        apply(decision, event: event)
        return decision.consumesEvent
    }

    private func apply(_ decision: ShortcutCapture.Decision, event: NSEvent) {
        guard let recorder else { return }
        switch decision {
        case .passOn:
            break
        case .cancel:
            cancel()
        case .endAndPassOn:
            // Tab: the event goes on and moves focus, which resigns this.
            cancel(resign: false)
        case .clear:
            guard recorder.mayClear() else {
                commit(.clearRefused)
                return
            }
            KeyboardShortcuts.setShortcut(nil, for: recorder.name)
            commit(.cleared)
        case let .refuse(notice):
            NSSound.beep()
            recorder.onOutcome(.refused(notice))
        case .chord:
            guard let shortcut = KeyboardShortcuts.Shortcut(event: event) else { return }
            let assessment = ShortcutRules.assess(
                shortcut.chordInput, as: recorder.role, translate: KeyboardLayout.translate,
                isTakenBySystem: shortcut.isTakenBySystem,
                otherGlintChord: KeyboardShortcuts.getShortcut(for: recorder.otherName)?.chordInput,
                installedApps: recorder.installedApps()
            )
            guard assessment.keeps else {
                if let notice = assessment.notice { recorder.onOutcome(.refused(notice)) }
                NSSound.beep()
                return
            }
            // Stored on accept and on a warning, which is shown after.
            KeyboardShortcuts.setShortcut(shortcut, for: recorder.name)
            commit(.stored(assessment))
        case let .doubleTap(modifier):
            guard recorder.acceptsDoubleTap else { return }
            commit(.doubleTap(modifier))
        }
    }

    // MARK: - Ending: every path through `endRecording()`

    /// Recording came to something: it ends, then the section hears what.
    private func commit(_ outcome: ShortcutRecorderOutcome) {
        endRecording()
        recorder?.onOutcome(outcome)
    }

    /// Recording ends with nothing changed. Esc and a click elsewhere also
    /// give up first responder, as the library's recorder does; Tab leaves
    /// that to the key it passes on.
    private func cancel(resign: Bool = true) {
        endRecording()
        recorder?.onOutcome(.cancelled)
        if resign, window?.firstResponder === self { window?.makeFirstResponder(nil) }
    }

    override func resignFirstResponder() -> Bool {
        endRecording()
        hasFocus = false
        refresh()
        return true
    }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        endRecording()
        super.viewWillMove(toWindow: newWindow)
    }

    /// Removes the monitor and gives the hot keys back. Safe to call at any
    /// time, any number of times.
    func endRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        KeyboardShortcuts.isEnabled = true
        guard isRecording else { return }
        isRecording = false
        log.debug("shortcut recording ended: hot keys back")
        refresh()
    }

    // MARK: - The face

    private func refresh() {
        let label = recorder.flatMap { KeyboardShortcuts.getShortcut(for: $0.name)?.label }
        face.rootView = AnyView(ShortcutField(chord: label, isRecording: isRecording, isFocused: hasFocus && isEnabled)
            .disabled(!isEnabled))
        setAccessibilityLabel(recorder?.accessibilityTitle)
        setAccessibilityValue(isRecording ? Copy.General.typeShortcut : label?.text ?? Copy.General.recordShortcut)
        invalidateIntrinsicContentSize()
    }
}
