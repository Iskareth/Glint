//  Hotkey.swift — the global invocation shortcut, and the two ways it can end
//  up typing into the user's document instead of opening Glint
//  (PLAN §3.2, §4.6 step 1).
//
//  The default is **⌃Space**, a chord, like Spotlight's ⌘Space, with or
//  without a selection (owner, 2026-11-12; DESIGN decision 251). It was
//  ⌥⇧Space until the M1 gate, when a one-modifier slip typed a space over the
//  owner's selection; then a double tap of ⌥, because a modifier pressed alone
//  can never insert a character; then ⌃⌃ on 2026-10-04, when ⌥⌥ turned out to
//  be the Claude app's own quick entry; then ⇧⇧ on 2026-11-05, when ⌃⌃ also
//  started Apple Dictation on the owner's Mac. The double tap stays in
//  Settings, off by default. The owner took ⌃Space with three costs measured
//  and put to him: macOS ships it as "Select the previous input source"
//  (symbolic hot key 60, on on his Mac), so which of the two gets the press is
//  the system's — said in Settings with a button to System Settings, never
//  changed by Glint; it is code completion in VS Code, JetBrains IDEs and
//  Xcode, which Glint takes from them; and a missed ⌃ types a space over the
//  selection (⌘Z restores it) — the slip PLAN §10 once moved Glint off a
//  chord to remove, accepted for this one chord on his word (`ControlSpace`
//  [Access], decision 253).
//
//  `KeyboardShortcuts` registers a **Carbon** hot key, which needs no
//  Accessibility grant and no input monitoring — unlike the `NSEvent` global
//  monitors the passive spark and the double tap use. So ⌃Space works before
//  the user has granted anything, which is exactly when the onboarding
//  Permissions step has to be reachable (ARCHITECTURE §5): a press without
//  the grant opens it.
//
//  ## Why this file is more than a `Name`
//
//  A registered Carbon hot key **consumes** the key press: the event never
//  reaches the frontmost app. Everything below exists because that sentence has
//  two failure modes, and the M1 tester hit one of them — the shortcut replaced
//  a Notes selection with a space instead of opening Glint.
//
//    1. **The registration is not there.** `KeyboardShortcuts` unregisters
//       *every* Carbon hot key while `isEnabled` is false — which Glint's own
//       recorder sets while it records (`ShortcutRecorder`, M6a) — or
//       while any `NSMenu` is tracking (`isMenuOpen`) — a menu-bar app opens one
//       of those on every click of its own icon — and replaces them with
//       **local** `NSEvent` monitors, which only see events delivered to Glint.
//       While Glint is not frontmost the press is then neither consumed nor
//       handled: it reaches the source app verbatim. A `RegisterEventHotKey`
//       failure is silent in the same way (`registerIfNeeded` stores the `nil`
//       and reports nothing). `HotkeyController.verify()` is the check that
//       makes that state visible instead of silent, and `reassert()` repairs
//       the cases that can be repaired.
//    2. **The user's finger missed a modifier.** ⌥⇧Space and its one-modifier
//       slip ⌥Space both produce U+00A0 on this machine's layout — measured
//       with `UCKeyTranslate`, below — so a near-miss silently replaces the
//       selection with a non-breaking space. Nothing in the app can consume a
//       key combination it is not registered for, so the fix is to stop such a
//       binding being *created*: `ShortcutRules` [Access] judges a candidate —
//       through `ShortcutRisk`, against the system's own key bindings and the
//       current layout (M5), then ⌘ alone, Glint's other chord and macOS's own
//       (M6a, D38) — and the recorder (`ShortcutRecorder`) refuses what it
//       refuses. ⌃Space alone is let through, with its slip said as a note
//       (decision 253).
//
//  A chord stored before a rule refused it is cleared at launch
//  (`clearRefusedStoredChords`, D41), before anything registers it; Settings ›
//  General (`ShortcutSettings`) decides what comes back afterwards — ⌃Space,
//  or the double tap when ⌃Space itself was cleared (decision 255) — so the
//  clear never leaves Glint with no way in. The double tap, when it is on, is
//  detected in `ModifierTapMonitor` [Access], and which modifier it watches is
//  this file's too.

import AppKit
import Carbon.HIToolbox
import GlintAccess
import GlintCore
import GlintUI
import KeyboardShortcuts
import os

extension KeyboardShortcuts.Name {
    /// The chord that opens Glint: ⌃Space unless the user recorded another
    /// (decision 251). There is deliberately **no `initial:`**: the library
    /// would store it the first time anything named this — before the
    /// one-time move to ⌃Space could see whether a Mac had a chord of its own
    /// — and a clear would then store `false` rather than nothing. ⌃Space is
    /// stored instead by that move, once, behind its own flag
    /// (`PreferenceStore.migrateInvokeDefaultOnce`, decision 252), and by the
    /// launch clear's repair (decision 255); a chord the user clears stays
    /// cleared.
    static let invokeGlint = Self("invokeGlint")
}

extension KeyboardShortcuts.Shortcut {
    /// ⌃Space as KeyboardShortcuts stores it: `ControlSpace.chord` [Access].
    static let controlSpace = Self(carbonKeyCode: ControlSpace.chord.carbonKeyCode,
                                   carbonModifiers: ControlSpace.chord.modifiers.glintCarbonModifiers)
}

// MARK: - What the keyboard layout says a key types

/// `UCKeyTranslate` against the **current** keyboard layout, so the warning is
/// true for the keyboard in front of the user rather than for a U.S. one.
///
/// Only the translation lives here — it needs the Text Input Sources API —
/// and it is handed to `ShortcutRisk` [Access], which decides what a key press
/// does to a selection (M5, DESIGN decision L13).
enum KeyboardLayout {
    private static let log = Logger(subsystem: "com.iskareth.glint", category: "hotkey")

    /// What the layout types for a key with these modifiers, or that it would
    /// not say.
    static func translate(carbonKeyCode: Int, modifiers: NSEvent.ModifierFlags) -> KeyTranslation {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else {
            // `.error`, because the consequence is a binding accepted without
            // the one check that protects the user's selection. Configuration,
            // never content (CLAUDE.md).
            log.error("""
            keyboard layout unavailable on \(currentName ?? "unknown layout", privacy: .public) — \
            what this shortcut types cannot be determined; treating it as destructive
            """)
            return .unavailable
        }
        let layoutData = Unmanaged<CFData>.fromOpaque(pointer).takeUnretainedValue() as Data

        var characters = [UniChar](repeating: 0, count: 8)
        var length = 0
        var deadKeyState: UInt32 = 0
        // `NoDeadKeys` so a dead key reports the character it would compose
        // with: a dead key pressed over a selection still begins marked text,
        // which replaces the selection. Treating it as inert would under-report
        // the hazard this whole type exists to name.
        let options = OptionBits(1 << kUCKeyTranslateNoDeadKeysBit)
        let status = layoutData.withUnsafeBytes { raw -> OSStatus in
            guard let layout = raw.baseAddress?.assumingMemoryBound(to: UCKeyboardLayout.self)
            else { return OSStatus(paramErr) }
            return UCKeyTranslate(
                layout,
                UInt16(carbonKeyCode),
                UInt16(kUCKeyActionDown),
                // `UCKeyTranslate` takes the Carbon modifier word shifted down
                // into its low byte.
                (UInt32(modifiers.glintCarbonModifiers) >> 8) & 0xFF,
                UInt32(LMGetKbdType()),
                options,
                &deadKeyState,
                characters.count,
                &length,
                &characters
            )
        }
        // A translation that *failed* is unknown; a translation that succeeded
        // and produced nothing is a key that types nothing, which is exactly
        // the safe binding the recorder is meant to accept.
        guard status == noErr else {
            log.error("""
            UCKeyTranslate returned \(status, privacy: .public) on \
            \(currentName ?? "unknown layout", privacy: .public) — \
            what this shortcut types cannot be determined; treating it as destructive
            """)
            return .unavailable
        }
        return .text(String(utf16CodeUnits: characters, count: length))
    }

    /// The name of the layout, for the log lines.
    static var currentName: String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
              let pointer = TISGetInputSourceProperty(source, kTISPropertyLocalizedName)
        else { return nil }
        return Unmanaged<CFString>.fromOpaque(pointer).takeUnretainedValue() as String
    }
}

extension NSEvent.ModifierFlags {
    /// The Carbon modifier word. `KeyboardShortcuts` has its own copy of this
    /// and keeps it internal, so it is written out here rather than reached for.
    var glintCarbonModifiers: Int {
        var carbon = 0
        if contains(.command) { carbon |= cmdKey }
        if contains(.option) { carbon |= optionKey }
        if contains(.shift) { carbon |= shiftKey }
        if contains(.control) { carbon |= controlKey }
        if contains(.capsLock) { carbon |= alphaLock }
        return carbon
    }
}

// MARK: - The destructive-near-miss score

/// What a binding does to the user's document when it is *not* consumed by
/// Glint — either because the registration was not in place, or because the
/// user pressed one modifier short of it.
///
/// Since M5 the score is `ShortcutRisk` [Access], a tested value that knows
/// the system's own key bindings: ⌃K deletes to the end of the paragraph, ⌘⌫
/// to the start of the line, ⏎ inserts a line break — each over the
/// selection, as surely as a typed letter (DESIGN decision L13). M4's scorer
/// held that ⌘ and ⌃ suppress insertion and called all of those safe. This
/// type adapts it to `KeyboardShortcuts`; its sentences moved to
/// `Copy.Shortcuts` [UI] in M6a, through `ShortcutRules.missedPress` and
/// `ShortcutNotice.missesDestructively`, so they are tested.
struct HotkeyRisk: Equatable {
    let score: ShortcutRisk

    var isDestructive: Bool { score.isDestructive }

    /// The invoke chord's score as the rules judge it: ⌃Space's accepted
    /// slip is said as a note (`ControlSpace.notes`), not as this warning
    /// (decision 253); any other slip still is.
    static func score(_ shortcut: KeyboardShortcuts.Shortcut) -> Self {
        Self(score: ShortcutRules.risk(of: shortcut.chordInput, as: .invoke, translate: KeyboardLayout.translate))
    }

    /// What Settings says about the binding in force, when a missed press of
    /// it would harm the selection — reachable when the layout changed after
    /// it was recorded, since the recorder and the launch clear refuse it.
    var notice: ShortcutNotice? {
        ShortcutRules.missedPress(from: score).map(ShortcutNotice.missesDestructively)
    }

    static let none = Self(score: .none)
}

// MARK: - KeyboardShortcuts' chord, as the rules see it

extension KeyboardShortcuts.Shortcut {
    /// How the store remembers this chord as seen working
    /// (`KeyboardAccess.chordID` [Core], decision 280).
    var seenWorkingID: String {
        KeyboardAccess.chordID(carbonKeyCode: carbonKeyCode, carbonModifiers: carbonModifiers)
    }

    /// The chord as a value `ShortcutRules` [Access] can judge.
    var chordInput: ChordInput {
        ChordInput(carbonKeyCode: carbonKeyCode, modifiers: modifiers)
    }

    /// The chord's keycaps and name, against the layout in use.
    var label: ChordLabel {
        chordInput.label(translate: KeyboardLayout.translate)
    }
}

// MARK: - Is the hot key actually registered?

/// Asks Carbon, rather than asking `KeyboardShortcuts`, which does not say.
///
/// `RegisterEventHotKey` returns `eventHotKeyExistsErr` for a combination this
/// **process** already holds, and `noErr` for one held by another process or by
/// nobody — measured on this machine, 2026-09-20, with two processes and with
/// two registrations inside one process. So a successful registration from
/// inside Glint proves that Glint does **not** currently hold it, which is
/// exactly the state in which the press reaches the user's document.
enum CarbonHotkeyProbe {
    enum Outcome: Equatable {
        /// Glint holds the Carbon registration: the press is consumed.
        case held
        /// Glint does not hold it: the press reaches the frontmost app.
        case free
        /// Carbon refused for some third reason; nothing is claimed.
        case indeterminate(OSStatus)
    }

    // "GLNT". A signature of our own so the probe can never be mistaken for the
    // library's registration, which uses its own.
    private static let signature: UInt32 = 0x474C_4E54

    @MainActor
    static func check(_ shortcut: KeyboardShortcuts.Shortcut) -> Outcome {
        var reference: EventHotKeyRef?
        let status = RegisterEventHotKey(
            UInt32(shortcut.carbonKeyCode),
            UInt32(shortcut.carbonModifiers),
            EventHotKeyID(signature: signature, id: 1),
            GetEventDispatcherTarget(),
            0,
            &reference
        )
        if status == OSStatus(eventHotKeyExistsErr) { return .held }
        guard status == noErr else { return .indeterminate(status) }
        // The probe must not keep what it took: a second live registration for
        // the same combination inside this process would make the library's own
        // `resumeAllHotKeys()` fail, and it drops a hot key that fails to
        // resume.
        if let reference { UnregisterEventHotKey(reference) }
        return .free
    }
}

// MARK: - The controller

/// Owns the global shortcut: installs the handler, keeps the registration
/// honest, and publishes what it knows.
///
/// Nothing here ever posts a key event. The only way pressing the shortcut can
/// change the user's document is a press Glint failed to consume, so this type
/// exists to notice that and say so.
@MainActor
final class HotkeyController {
    /// Whether the press is actually being consumed.
    enum Health: Equatable {
        case unknown
        /// Carbon holds the registration: the press opens Glint and reaches
        /// nothing else.
        case registered
        /// Carbon does not hold it. Every press now goes straight to whatever
        /// app is frontmost — with a text-producing binding, that is the
        /// reported defect.
        case notRegistered
    }

    /// Whether the **default** binding — the double tap — is being watched.
    ///
    /// Separate from `Health` because the two bindings fail in unrelated ways
    /// and only one of them can fail *destructively*. `Health` is about a chord
    /// Carbon may or may not be consuming; this is about a monitor that fires
    /// only for a trusted process. A double tap that is not being watched does
    /// nothing at all — it cannot reach the user's document, because there is
    /// no key for it to reach it with.
    enum TapHealth: Equatable {
        /// The monitor is installed: two taps of the modifier open Glint.
        case listening
        /// Glint is not trusted for Accessibility, so a global keyboard monitor
        /// never fires. The menu-bar item is the way in until it is granted,
        /// and the Permissions step is where that is said.
        case needsAccessibility
        /// Turned off by the user, who is presumably using a chord instead.
        case off
    }

    private let log = Logger(subsystem: "com.iskareth.glint", category: "hotkey")

    private(set) var health: Health = .unknown
    private(set) var risk: HotkeyRisk = .none
    private(set) var tapHealth: TapHealth = .needsAccessibility
    /// The modifier the double tap watches, or nil when it is off (D16) —
    /// the default since ⌃Space became the way in (decision 251).
    /// `tapHealth` says whether it is being watched; this says which key —
    /// the two are logged together.
    private(set) var doubleTapModifier: DoubleTapModifier?
    /// Carbon holds the chord, and macOS has an enabled shortcut on it too
    /// (`Shortcut.isTakenBySystem`, D13): which of the two gets the press is
    /// the system's. Said in Settings › General, never as the menu bar's dot —
    /// nothing reaches the user's document. A separate fact rather than a
    /// case of `Health`, which the menu's rules map (`AppModel`).
    private(set) var isShadowedBySystem = false
    /// macOS has an enabled shortcut on the invoke chord, whether or not
    /// Carbon holds it, as the last check saw it. It says only that macOS
    /// *may* take the press — with "Select the previous input source" on,
    /// macOS 15.7 took every ⌃Space press and macOS 27.2.1 let them through
    /// (DESIGN decision 280) — so it decides only whether setup offers to
    /// free ⌃Space, never whether the chord counts (`invokeChordState`).
    private(set) var chordHeldBySystem = false
    /// macOS was seen listing the chord, and Glint has not registered it
    /// again since it was seen gone from the list (decision 281). A check that skips the
    /// probe — the recorder may be recording — leaves it set, so the next
    /// check that probes does it.
    private var registerWhenReleased = false

    /// The default binding of PLAN §10. Its judgement lives in
    /// `ModifierTapDetector` [Access] and is unit-tested there; this owns only
    /// its lifetime and which modifier it watches.
    private let tap = ModifierTapMonitor()
    private var tapEnabled = false
    private var isTrusted = false

    /// Raised when `health`, `risk`, the shadowing, whether macOS holds the
    /// chord or the double tap changes, so the menu bar and the companion
    /// window can follow without polling.
    var onChange: () -> Void = {}

    /// Asked first on every press of the chord: true when the press is
    /// onboarding's practice and nothing else (`GeneralState
    /// .practiceTakesChordPress`, decision 256). Carbon delivers the chord to
    /// Glint even with its own window in front, where the double tap's global
    /// monitor never fires; there the invocation would only refuse Glint's
    /// own window, silently.
    var practiceTakesChordPress: () -> Bool = { false }

    /// True while the shortcut recorder can be taking keystrokes — it sets
    /// `KeyboardShortcuts.isEnabled` to false, which unregisters every hot key
    /// on purpose. A probe then answers `.free` truthfully and uselessly, and
    /// the repair below would fight the recorder for the registration.
    var recorderMayBeActive: () -> Bool = { false }

    private var menuIsTracking = false
    private var observers: [any NSObjectProtocol] = []
    private var pendingVerification: Task<Void, Never>?
    /// Bounds `reassert()`: a repair that has not worked twice is a fault to
    /// report, not a loop to run (CLAUDE.md — nothing retries in a wrapper).
    private var repairAttempts = 0
    private static let repairLimit = 2

    var shortcut: KeyboardShortcuts.Shortcut? { KeyboardShortcuts.getShortcut(for: .invokeGlint) }

    /// Whether a press of the chord with this id has reached Glint — the
    /// store's answer (`PreferenceStore.isChordSeenWorking`), handed in by
    /// `ShortcutSettings.launch` before anything asks.
    var chordSeenWorking: (String) -> Bool = { _ in false }

    /// Told first on every press of the chord, before the practice and the
    /// invocation: the press reached Glint, which is the one evidence that
    /// the chord works (decision 280; `ShortcutSettings.chordReceived`).
    var chordReceived: () -> Void = {}

    /// The invoke chord as a way in: none, unproven, or working — a press of
    /// it has reached Glint (`KeyboardAccess` [Core], decision 280). Never
    /// macOS's list, which does not say who gets the press.
    var invokeChordState: InvokeChordState {
        let shortcut = shortcut
        return InvokeChordState(stored: shortcut != nil,
                                seenWorking: shortcut.map { chordSeenWorking($0.seenWorkingID) } ?? false)
    }

    /// `Shortcut.description` renders against the current layout, so it is
    /// read here — in a main-actor context — rather than formatted elsewhere.
    var shortcutDescription: String {
        guard let shortcut else { return "none" }
        return shortcut.description
    }

    // MARK: Install

    /// Installs both bindings. `trusted` decides only whether the double-tap
    /// monitor starts now or when the grant arrives — `setAccessibilityTrusted`
    /// is what carries it afterwards. Which modifier the tap watches, and
    /// whether a stored chord survives, were settled before this
    /// (`ShortcutSettings.launch`, which runs first): this registers what is
    /// left and clears nothing.
    func install(trusted: Bool, onPress: @escaping () -> Void) {
        KeyboardShortcuts.onKeyDown(for: .invokeGlint) { [weak self] in
            // The press reached Glint: the chord works (decision 280) — the
            // step's practice press counts as much as any.
            self?.chordReceived()
            if self?.practiceTakesChordPress() == true {
                self?.log.debug("the shortcut was pressed on Shortcut & spark: practice, not an invocation")
                return
            }
            onPress()
        }

        tap.onDoubleTap = onPress
        isTrusted = trusted
        refreshTap(reason: "launch")

        // `KeyboardShortcuts` unregisters every Carbon hot key while an `NSMenu`
        // tracks, so a probe taken then would report `.free` truthfully and
        // uselessly. Observing the same notifications is what lets the probe
        // know when its answer means something — and the press *is* unconsumed
        // during that window, which is worth a debug line of its own.
        let center = NotificationCenter.default
        observers.append(center.addObserver(
            forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.menuIsTracking = true
                // Worth a line: for as long as this menu is up, the shortcut is
                // not registered and a press of it reaches the frontmost app.
                self.log.debug("a menu is tracking — the shortcut is not consumed until it closes")
            }
        })
        observers.append(center.addObserver(
            forName: NSMenu.didEndTrackingNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.menuIsTracking = false
                // The library resumes its hot keys on the same notification.
                // Verify just after it, not in the same turn.
                self.verify(reason: "menu closed", after: .milliseconds(150))
            }
        })

        // The moment that matters most: the user has just gone back to their own
        // app, which is where an unconsumed press does its damage.
        observers.append(center.addObserver(
            forName: NSApplication.didResignActiveNotification, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.verify(reason: "returned to another app", after: .milliseconds(150))
            }
        })

        log.notice("hotkey handler installed for \(self.shortcutDescription, privacy: .public)")
        verify(reason: "launch", after: .milliseconds(250))
    }

    func invalidate() {
        tap.stop()
        pendingVerification?.cancel()
        pendingVerification = nil
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
    }

    // MARK: The double tap

    /// Carried from `AppDelegate.refreshTrust`. A global monitor for keyboard
    /// events only fires for a trusted process, and nothing tells us when that
    /// changes, so the one place that already polls for it owns this too.
    func setAccessibilityTrusted(_ trusted: Bool) {
        guard trusted != isTrusted else { return }
        isTrusted = trusted
        refreshTap(reason: trusted ? "grant given" : "grant withdrawn")
    }

    /// Which modifier the double tap watches, or nil to turn it off (D16) —
    /// the stored choice at launch and the user's in Settings, applied
    /// without a relaunch. The detector is replaced (`reconfigure`), so a
    /// first tap of the old key never pairs with one of the new. Nothing is
    /// stored here: `PreferenceStore` is, by the caller.
    func configureDoubleTap(_ modifier: DoubleTapModifier?) {
        let changed = modifier != doubleTapModifier || (modifier != nil) != tapEnabled
        doubleTapModifier = modifier
        tapEnabled = modifier != nil
        if let modifier {
            tap.reconfigure(ModifierTapDetector.Configuration(modifier: modifier.flags))
        }
        refreshTap(reason: "double tap set to \(modifier?.symbol ?? "off")", announce: changed)
    }

    private func refreshTap(reason: String, announce: Bool = false) {
        let wanted: TapHealth = !tapEnabled ? .off : (isTrusted ? .listening : .needsAccessibility)
        if wanted == .listening { tap.start() } else { tap.stop() }
        guard wanted != tapHealth || announce else { return }
        tapHealth = wanted
        // Modifier and state only — the key a tap watches is configuration.
        log.notice("""
        double tap of \(self.doubleTapModifier?.symbol ?? "nothing", privacy: .public) \
        \(String(describing: wanted), privacy: .public) [\(reason, privacy: .public)]
        """)
        onChange()
    }

    // MARK: The launch-time clear (D41)

    /// What `clearRefusedStoredChords` removed: each chord, its keycaps and
    /// why.
    struct ClearedChords {
        struct Chord {
            let input: ChordInput
            let label: ChordLabel
            let reason: ShortcutNotice
        }

        var invoke: Chord?
        var capture: Chord?
    }

    /// Clears a stored invoke or capture chord the recorder would now refuse
    /// for itself — destructive, or ⌘ and one key (`ShortcutRules
    /// .clearedAtLaunch`) — before anything registers it.
    ///
    /// ⌥⇧Space was the shipped **default** until PLAN §10 replaced it, and a
    /// default the library has written to disk outlives the code that chose
    /// it; a ⌘-only chord recorded before M6a would now be refused. A binding
    /// the recorder refuses must not stay live because it is older than the
    /// rule. When the clear would leave no keyboard way in, the caller
    /// (`ShortcutSettings.launch`) puts one back — ⌃Space, or the double tap
    /// of ⇧ when ⌃Space itself was cleared (`InvocationRules
    /// .restoreAfterLaunchClear`, decision 255). It runs once per launch and
    /// touches nothing the recorder would still allow.
    func clearRefusedStoredChords() -> ClearedChords {
        var cleared = ClearedChords()
        cleared.invoke = clearIfRefused(.invokeGlint, as: .invoke)
        cleared.capture = clearIfRefused(.captureScreenshot, as: .capture)
        return cleared
    }

    /// Judged as the chord it is: ⌃Space's exception is the invoke chord's
    /// alone (decision 253).
    private func clearIfRefused(_ name: KeyboardShortcuts.Name, as chord: GlintChord) -> ClearedChords.Chord? {
        guard let shortcut = KeyboardShortcuts.getShortcut(for: name),
              let reason = ShortcutRules.clearedAtLaunch(shortcut.chordInput, as: chord,
                                                         translate: KeyboardLayout.translate)
        else { return nil }
        let label = shortcut.label
        let role = chord == .invoke ? "shortcut" : "screenshot shortcut"
        // Key names and the rule only — configuration, never content.
        log.notice("""
        clearing the stored \(role, privacy: .public) \(label.text, privacy: .public): \
        \(Self.why(reason), privacy: .public) (D41)
        """)
        KeyboardShortcuts.setShortcut(nil, for: name)
        return ClearedChords.Chord(input: shortcut.chordInput, label: label, reason: reason)
    }

    /// Stores ⌃Space as the invoke chord — the one-time move to it
    /// (decision 252) and the launch clear's repair (decision 255) — and says
    /// whether KeyboardShortcuts now holds it. Never registers anything by
    /// itself: `install` does, after the launch.
    func storeDefaultChord() -> Bool {
        KeyboardShortcuts.setShortcut(.controlSpace, for: .invokeGlint)
        let stored = KeyboardShortcuts.getShortcut(for: .invokeGlint) == .controlSpace
        log.notice("storing ⌃Space as the shortcut: \(stored ? "stored" : "not stored", privacy: .public)")
        return stored
    }

    /// The rule a cleared chord broke, for the log.
    private static func why(_ reason: ShortcutNotice) -> String {
        switch reason {
        case .commandOnly, .commandOnlyReturn: "it is ⌘ and one key, a menu command in most apps"
        default: "it types over the selection when Glint misses it"
        }
    }

    // MARK: Verify

    /// The user asking, from Settings › General's row (or the step's), for
    /// the repair to be tried again.
    ///
    /// `reassert()` stops after `repairLimit` attempts and `repairAttempts` is
    /// only cleared by a `.held` probe, so by the time the row appears the
    /// automatic repair has given up — and nothing in the UI could restart it,
    /// which left DESIGN §9.4's "one sentence, exactly one action" with no
    /// action in the one place it matters. This is that action. It is still not
    /// a retry *wrapper*: it runs once, per press, and the counters live here
    /// rather than being reached into from a view.
    ///
    /// It repairs **directly** rather than calling `verify(reason:)`, because
    /// `recorderMayBeActive()` is true for as long as the companion window is
    /// key — which it necessarily is at the moment its own button is pressed —
    /// and `performVerification` skips the probe entirely in that state. Routed
    /// through `verify`, the one action on the row would have done nothing at
    /// all. The caller drops first responder first, which ends any recording
    /// and gives the hot keys back before this runs (`ShortcutRecorder`).
    func retryRegistration() {
        repairAttempts = 0
        guard let shortcut else {
            update(health: .unknown, risk: .none, reason: "user retried",
                   detail: "no shortcut is set")
            return
        }
        let risk = HotkeyRisk.score(shortcut)
        log.notice("re-asserting \(self.shortcutDescription, privacy: .public) at the user's request")
        reassert(shortcut)
        switch CarbonHotkeyProbe.check(shortcut) {
        case .held:
            update(health: .registered, risk: risk, reason: "user retried", detail: "re-asserted")
        case .free:
            update(health: .notRegistered, risk: risk, reason: "user retried",
                   detail: "Carbon still does not hold it after a re-assert")
        case let .indeterminate(status):
            log.error("hotkey probe returned \(status, privacy: .public) (user retried)")
            update(health: health, risk: risk, reason: "user retried", detail: "probe inconclusive")
        }
    }

    /// Re-checks the registration and the near-miss score, and repairs the
    /// registration if it can. Cheap — two Carbon calls and one layout query —
    /// so it runs at every moment the state can have changed, and never on a
    /// timer.
    ///
    /// `recordingEnded` is the recorder's `.stored` alone: its commit gave the
    /// hot keys back before the section heard of it, so the chord just
    /// recorded is probed although the window holding the recorder is still
    /// key (`HotkeyCheck`). Without it General kept saying the old chord was
    /// not received, under the new one, until the window lost focus.
    func verify(reason: String, after delay: Duration? = nil, recordingEnded: Bool = false) {
        pendingVerification?.cancel()
        guard let delay else {
            performVerification(reason: reason, recordingEnded: recordingEnded)
            return
        }
        pendingVerification = Task { @MainActor [weak self] in
            try? await Task.sleep(for: delay)
            guard let self, !Task.isCancelled else { return }
            pendingVerification = nil
            performVerification(reason: reason, recordingEnded: recordingEnded)
        }
    }

    /// Shortcut & spark's light re-check while it may offer to free ⌃Space
    /// (decision 281): asks macOS's list alone, and runs the full check only
    /// when the answer changed — no probe, no log line, while nothing has.
    func recheckHeldBySystem(reason: String) {
        guard (shortcut?.isTakenBySystem ?? false) != chordHeldBySystem else { return }
        verify(reason: reason)
    }

    private func performVerification(reason: String, recordingEnded: Bool) {
        guard let shortcut else {
            // Cleared on purpose: the spark still works and nothing is reaching
            // the user's document, so this is not the attention state that
            // `.notRegistered` is.
            update(health: .unknown, risk: .none, reason: reason, detail: "no shortcut is set")
            return
        }

        let risk = HotkeyRisk.score(shortcut)

        // Two states in which the library unregisters its hot keys on purpose.
        // Both are real — the press is not consumed while they last — and
        // neither is a fault to report or repair, so the last verdict stands.
        // A recording known to have ended is no longer one of them.
        if let skip = HotkeyCheck.skip(menuIsTracking: menuIsTracking, recorderMayBeActive: recorderMayBeActive(),
                                       recordingEnded: recordingEnded)
        {
            log.debug("""
            hotkey check skipped, \(skip.cause, privacy: .public) \
            [\(reason, privacy: .public)]; the press is not consumed until it ends
            """)
            update(health: health, risk: risk, reason: reason, detail: skip.cause)
            return
        }

        // macOS's list let go of the chord since a check saw it there:
        // registered again through the library's front door before the probe
        // — insurance, so a press macOS no longer takes is Glint's (decision
        // 281).
        let held = shortcut.isTakenBySystem
        if KeyboardAccess.registersAgain(heldBefore: registerWhenReleased, heldNow: held) {
            registerWhenReleased = false
            log.notice("""
            \(self.shortcutDescription, privacy: .public) is no longer a macOS shortcut: registering it again \
            [\(reason, privacy: .public)]
            """)
            reassert(shortcut)
        }

        switch CarbonHotkeyProbe.check(shortcut) {
        case .held:
            repairAttempts = 0
            update(health: .registered, risk: risk, reason: reason, detail: "Carbon holds it")
        case .free:
            if repairAttempts < Self.repairLimit {
                repairAttempts += 1
                log.error("""
                \(self.shortcutDescription, privacy: .public) is not registered \
                (\(reason, privacy: .public)); re-asserting, attempt \(self.repairAttempts, privacy: .public)
                """)
                reassert(shortcut)
                // One more probe decides. `verify` is not re-entered from here
                // with a delay, so this cannot spin.
                if case .held = CarbonHotkeyProbe.check(shortcut) {
                    update(health: .registered, risk: risk, reason: reason, detail: "re-asserted")
                    return
                }
            }
            update(health: .notRegistered, risk: risk, reason: reason,
                   detail: "Carbon does not hold it; presses reach the frontmost app")
        case let .indeterminate(status):
            log.error("hotkey probe returned \(status, privacy: .public) (\(reason, privacy: .public))")
            update(health: health, risk: risk, reason: reason, detail: "probe inconclusive")
        }
    }

    /// Re-registers through the library's own front door. It repairs a
    /// registration that failed at launch and one left disabled by
    /// `KeyboardShortcuts.isEnabled`; it cannot repair a menu that never
    /// reported closing, which is why `menuIsTracking` is tracked above.
    private func reassert(_ shortcut: KeyboardShortcuts.Shortcut) {
        KeyboardShortcuts.isEnabled = true
        KeyboardShortcuts.enable(.invokeGlint)
        // Written back byte for byte: this must never become a path that
        // invents a binding the user did not choose.
        KeyboardShortcuts.setShortcut(shortcut, for: .invokeGlint)
    }

    private func update(health newHealth: Health, risk newRisk: HotkeyRisk,
                        reason: String, detail: String)
    {
        // Held by Carbon, and on macOS's own list too: which one answers is
        // the system's (D13). Asked only of a chord Glint holds — one it does
        // not hold is the louder `.notRegistered`.
        // Whether macOS lists the chord is asked whatever Carbon says: it
        // decides whether setup offers to free ⌃Space (decision 280).
        let held = shortcut?.isTakenBySystem ?? false
        let shadowed = newHealth == .registered && held
        let changed = newHealth != health || newRisk != risk || shadowed != isShadowedBySystem
            || held != chordHeldBySystem
        if shadowed != isShadowedBySystem {
            log.notice("""
            \(self.shortcutDescription, privacy: .public) is \(shadowed ? "" : "no longer ", privacy: .public)\
            also a macOS shortcut [\(reason, privacy: .public)]
            """)
        }
        if held != chordHeldBySystem {
            log.notice("""
            macOS \(held ? "lists" : "no longer lists", privacy: .public) \
            \(self.shortcutDescription, privacy: .public) as its own [\(reason, privacy: .public)]
            """)
        }
        if held { registerWhenReleased = true }
        chordHeldBySystem = held
        isShadowedBySystem = shadowed
        health = newHealth
        risk = newRisk

        // Configuration, not content: the binding and the layout are safe to log
        // in the clear, and the owner needs them to read a capture at all. No
        // selection, prompt or result is ever named here (CLAUDE.md).
        let line = "hotkey \(String(describing: newHealth)) — \(shortcutDescription)"
            + " on \(KeyboardLayout.currentName ?? "unknown layout"); \(detail) [\(reason)]"
        if newHealth == .notRegistered {
            log.error("\(line, privacy: .public)")
        } else {
            log.debug("\(line, privacy: .public)")
        }

        if changed, newRisk.isDestructive, let notice = newRisk.notice {
            let sentence = Copy.Shortcuts.sentence(notice)
            log.notice("hotkey near-miss risk: \(sentence, privacy: .public)")
        }
        if changed { onChange() }
    }
}
