//  CaptureShortcut.swift — the optional global capture shortcut's plumbing
//  (owner decision O1, 2026-10-07; M5 lane D, M6a lane G).
//
//  The capture button in the popover is the way in. A global shortcut also
//  exists, **off by default and with no default chord**: its toggle and its
//  recorder are Settings › General's (M6a). It is registered only while
//  `CaptureShortcutPolicy` [Access] says so — enabled, not scored
//  destructive by `ShortcutRisk` (a missed press must not type, delete or
//  break a line over the user's selection), and not the invocation shortcut
//  — **and `ShortcutRules` [Access] does not refuse it** against the
//  invocation chord: so a ⌘-only chord, or one macOS holds, is never
//  registered, even in the moment between this file reading the stored chord
//  at launch and the launch-time clear removing it (D38, D41).
//
//  The setting is `capture.shortcutEnabled` in `UserDefaults` and the chord is
//  `KeyboardShortcuts`' own storage; both are re-read whenever the defaults
//  change, which is where Settings' toggle and recorder write.

import AppKit
import Foundation
import GlintAccess
import GlintCore
import KeyboardShortcuts
import os

extension KeyboardShortcuts.Name {
    /// The optional capture chord. Deliberately no `initial:` (O1): seeding a
    /// chord would put a global key on every machine without anyone choosing it.
    static let captureScreenshot = Self("captureScreenshot")
}

@MainActor
final class CaptureShortcut {
    /// Whether the user turned the shortcut on. Absent means
    /// `CaptureShortcutPolicy.defaultEnabled` — off.
    static let enabledKey = "capture.shortcutEnabled"

    /// The toggle, as stored.
    static var isEnabled: Bool {
        UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? CaptureShortcutPolicy.defaultEnabled
    }

    /// Settings' toggle. Every instance re-reads on the defaults change this
    /// causes.
    static func setEnabled(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: enabledKey)
    }

    private let log = Logger(subsystem: "com.iskareth.glint", category: "capture")
    private var onPress: (() -> Void)?
    private var isRegistered = false
    /// What the last decision was taken on, so a defaults change that touches
    /// neither does not score the chord again.
    private var decidedOn: (enabled: Bool, shortcut: KeyboardShortcuts.Shortcut?, invoke: KeyboardShortcuts.Shortcut?)?
    private var observer: (any NSObjectProtocol)?

    func install(onPress: @escaping () -> Void) {
        self.onPress = onPress
        refresh()
        observer = NotificationCenter.default.addObserver(
            forName: UserDefaults.didChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.refresh() }
        }
    }

    /// Registers the shortcut, or takes it away, as the policy and the rules
    /// say now.
    func refresh() {
        let enabled = Self.isEnabled
        let chord = KeyboardShortcuts.getShortcut(for: .captureScreenshot)
        let invoke = KeyboardShortcuts.getShortcut(for: .invokeGlint)
        if let decidedOn, decidedOn.enabled == enabled, decidedOn.shortcut == chord, decidedOn.invoke == invoke {
            return
        }
        decidedOn = (enabled, chord, invoke)

        let active: Bool
        if let chord {
            let input = chord.chordInput
            let risk = ShortcutRisk.score(carbonKeyCode: input.carbonKeyCode, modifiers: input.modifiers,
                                          translate: KeyboardLayout.translate)
            let assessment = ShortcutRules.assess(input, as: .capture, translate: KeyboardLayout.translate,
                                                  isTakenBySystem: chord.isTakenBySystem,
                                                  otherGlintChord: invoke?.chordInput, installedApps: [])
            active = CaptureShortcutPolicy.isActive(enabled: enabled, risk: risk, equalsInvoke: chord == invoke)
                && assessment.keeps
        } else {
            active = false
        }
        guard active != isRegistered else { return }
        if active {
            KeyboardShortcuts.onKeyDown(for: .captureScreenshot) { [weak self] in self?.onPress?() }
            log.notice("capture shortcut registered")
        } else {
            KeyboardShortcuts.removeHandler(for: .captureScreenshot)
            log.notice("capture shortcut not registered (off, or refused by the shortcut rules)")
        }
        isRegistered = active
    }
}
