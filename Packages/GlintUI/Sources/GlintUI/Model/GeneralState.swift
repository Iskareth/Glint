//  GeneralState.swift — what Settings › General and onboarding's Shortcut &
//  spark show, and the actions they take (M6a, D2, D9, D10, D15–D17, D41).
//
//  The pane and the step are GlintUI views over this state, so they render in
//  tests and in the demo; App's `ShortcutSettings` fills it and does what it
//  cannot — the login item, the hot keys, the live profiles — through
//  `GeneralActions` (M5's `VoicesWindowView` pattern).
//
//  The spark's timing and placement are written here, then applied live by
//  the actions: a value from the slider is snapped by `SparkTiming`'s one
//  initialiser before anything sees it, and the stored setting and the
//  running one can never be two different numbers. The double tap, the spark
//  toggle and the chords are judged in GlintAccess (`InvocationRules`,
//  `ShortcutRules`), which this module cannot import, so those go to the
//  actions whole and come back as state.

import GlintCore
import Observation

/// What the General views ask App to do.
@MainActor
public protocol GeneralActions: AnyObject {
    /// `Open Glint when you log in` (D17): the one place outside Done that
    /// registers or unregisters the login item.
    func setOpenAtLogin(_ on: Bool)
    /// `Open Login Items`, for a registration waiting on the user.
    func openLoginItems()
    /// The double-tap picker; nil is off. App checks the ways in (D15).
    func chooseDoubleTap(_ modifier: DoubleTapModifier?)
    /// `Show the spark when you select text`. App checks the ways in (D15),
    /// then hands it to the spark's one writer.
    func setSparkShown(_ shown: Bool)
    /// Where the spark shows, already stored: the live profiles' turn.
    func applySparkPlacement(_ placement: SparkPlacement)
    /// The spark's timing, already stored: the observer's and the spark's
    /// turn.
    func applySparkTiming(_ timing: SparkTiming)
    /// The screenshot shortcut's toggle.
    func setCaptureShortcutEnabled(_ on: Bool)
    /// `Try again` on a chord Glint is not receiving, called through
    /// `GeneralState.retryRegistration`, which has marked the retry.
    func retryShortcutRegistration()
    /// The double tap's needs-Accessibility note's action.
    func showPermissions()
    /// The input-source note's action: System Settings › Keyboard, where the
    /// user turns macOS's ⌃Space off (decision 254). Glint changes nothing.
    func openKeyboardSettings()
    /// The ask's no — keep macOS's shortcut: the double tap stays on for
    /// good, and the ask goes (decision 280).
    func keepMacOSShortcut()
}

/// The offer to free ⌃Space (owner, 2026-11-16; DESIGN decision 280): made
/// only while ⌃Space is the shortcut, no press of it has reached Glint and
/// macOS lists a shortcut of its own on it — which says only that it *may*
/// take the press: macOS 15.7 took it, macOS 27.2.1 let it through.
public enum ControlSpaceAsk: Sendable, Equatable {
    /// macOS lists ⌃Space: give it to Glint?
    case held
    /// macOS's list let go of it while the offer stood: press it to try,
    /// until a press arrives or the window closes.
    case freed
}

/// What opens Glint until ⌃Space has, as the offer says it — never a double
/// tap as working before the Accessibility grant it needs.
public enum HeldChordMeanwhile: Sendable, Equatable {
    case doubleTap(DoubleTapModifier)
    /// The tap is on, and works once Glint has Accessibility: the menu bar
    /// until then.
    case doubleTapAfterAccessibility(DoubleTapModifier)
    case spark
    case menuBar
}

/// What Shortcut & spark teaches and lets the user practise: the chord —
/// pressing it is how it is proven — unless the user kept macOS's shortcut;
/// never a tap waiting for a grant.
public enum StepLesson: Sendable, Equatable {
    /// The chord: its demo, and `Try it here: press ⌃Space`, whose press is
    /// what proves it (decision 280).
    case chord(ChordLabel)
    /// A double tap, with the grant: its demo, and `Try it here: tap ⌃ twice`.
    case doubleTap(DoubleTapModifier)
    /// A double tap without the grant: said, not practised — the step's own
    /// monitors would tick where the real tap cannot fire.
    case doubleTapAfterAccessibility(DoubleTapModifier)
    /// No chord to try and no tap: the spark.
    case spark
}

/// A chord Glint cleared at this launch (D41), named in General until the
/// window closes.
public struct ClearedShortcut: Sendable, Equatable {
    public let role: GlintChord
    public let chord: ChordLabel
    public let reason: ShortcutNotice
    /// The way in put back because of the clear, if one was: ⌃Space, or
    /// the double tap when ⌃Space itself was cleared (decision 255).
    public let restored: KeyboardWayIn?

    public init(role: GlintChord, chord: ChordLabel, reason: ShortcutNotice, restored: KeyboardWayIn?) {
        self.role = role
        self.chord = chord
        self.reason = reason
        self.restored = restored
    }
}

/// The chord Glint is not receiving: Carbon does not hold it.
public enum ShortcutRegistrationFault: Sendable, Equatable {
    /// With `Try again`.
    case notReceived
    /// `Try again` was pressed and did not help: the recorder is the remedy.
    case stillNotReceived
}

@MainActor
@Observable
public final class GeneralState {
    // MARK: Startup

    public var loginRow: LaunchAtLogin.Row

    // MARK: Shortcut

    /// The double tap in force; nil is off.
    public var doubleTap: DoubleTapModifier?
    /// What `DoubleTapRules` says about it.
    public var doubleTapNotes: [ShortcutNotice] = []
    /// The invocation chord, if one is set — ⌃Space by default (decision
    /// 251).
    public var invokeChord: ChordLabel?
    /// The last recording's verdict, while it is worth saying.
    public var invokeAssessment: ShortcutAssessment?
    /// A change to the ways in that was refused or kept with a sentence (D15).
    public var waysIn: ShortcutAssessment?
    /// Set only by `updateRegistration(notReceived:)`.
    public private(set) var registrationFault: ShortcutRegistrationFault?
    /// The chord in force misses destructively (`missesDestructively`).
    public var risk: ShortcutNotice?
    /// What is worth knowing about the chord in force (`ControlSpace.notes`
    /// [Access]): that macOS holds it too — for ⌃Space, its input-source
    /// shortcut, with `Open Keyboard Settings` — the editors ⌃Space is code
    /// completion in, and ⌃Space's slip.
    public var chordNotes: [ShortcutNotice] = []
    /// Chords cleared at this launch (D41).
    public var cleared: [ClearedShortcut] = []
    /// The double tap is on only to stand in for a chord no press of which
    /// has reached Glint yet (`StandInTapMark.glint` [Core], decision 280):
    /// the step does not draw its row, and General says until when.
    public var tapIsStandIn = false
    /// The user kept macOS's shortcut (`StandInTapMark.declined`): the step
    /// teaches the tap, and the offer is not made again.
    public var keepsMacOSShortcut = false
    /// Whether Glint has the Accessibility grant, which the double tap needs.
    public var trusted = false
    /// The offer to free ⌃Space, or its follow-up; set only by
    /// `updateControlSpaceAsk`.
    public private(set) var controlSpaceAsk: ControlSpaceAsk?
    /// Shortcut & spark has been on screen `askDelay` with no press of the
    /// chord: only then does the step show the offer — the first thing it
    /// says is `Try it here: press ⌃Space`. Set by App's re-check; cleared
    /// when the window closes.
    public var stepWaitedForPress = false
    /// How long the step waits for a press before it shows the offer.
    public static let askDelay: Duration = .seconds(5)

    // MARK: Spark

    public var sparkShown: Bool
    public private(set) var sparkPlacement: SparkPlacement
    public private(set) var sparkTiming: SparkTiming

    // MARK: Screenshots

    public var captureEnabled: Bool
    public var captureChord: ChordLabel?
    public var captureAssessment: ShortcutAssessment?

    // MARK: Onboarding's step

    /// `Try it here: press ⌃Space` — or, with no chord, `tap ⇧ twice` —
    /// turned to a ✓.
    public var practiceDone = false

    @ObservationIgnored public weak var actions: (any GeneralActions)?
    @ObservationIgnored private let preferences: PreferenceStore
    /// General or the step has had the cleared chords on screen.
    @ObservationIgnored private var clearedWereShown = false
    /// `Try again` was pressed since Carbon last held the chord.
    @ObservationIgnored private var retriedRegistration = false
    /// The offer has stood since the window last closed, so macOS's list
    /// letting go of ⌃Space earns its follow-up.
    @ObservationIgnored private var askWasUp = false

    /// The spark's placement and timing are read from the store; everything
    /// else is filled by App.
    public init(preferences: PreferenceStore, loginRow: LaunchAtLogin.Row, sparkShown: Bool,
                captureEnabled: Bool)
    {
        self.preferences = preferences
        self.loginRow = loginRow
        self.sparkShown = sparkShown
        self.captureEnabled = captureEnabled
        let snapshot = preferences.snapshot
        doubleTap = snapshot.doubleTap
        sparkPlacement = snapshot.sparkPlacement
        sparkTiming = snapshot.sparkTiming
    }

    // MARK: - Onboarding's practice (decision 256)

    /// Whether a press of the invoke chord is the step's practice rather
    /// than an invocation: the step is on screen and Glint's own window is in
    /// front. Carbon delivers the chord to Glint even then — unlike the
    /// double tap's global monitor, which never sees Glint's own windows — so
    /// the press would otherwise run the invocation, which refuses Glint's
    /// own window silently, and the practice would never tick. Pressed in any
    /// other app, it opens Glint as always.
    public nonisolated static func practiceTakesChordPress(stepOnScreen: Bool, companionIsFront: Bool) -> Bool {
        stepOnScreen && companionIsFront
    }

    // MARK: - ⌃Space until a press of it arrives (decision 280)

    /// The offer stands while ⌃Space is the shortcut, no press of it has
    /// reached Glint, the user has not said no, and macOS lists a shortcut of
    /// its own on it (`isTakenBySystem`) — the one thing that list decides.
    /// Once macOS's list lets go, the follow-up says to press it, until a
    /// press arrives or the window closes. Another chord, or none, has no
    /// offer.
    ///
    /// - Parameters:
    ///   - controlSpace: the invoke chord is ⌃Space (`ControlSpace.isExempt`
    ///     [Access]).
    ///   - seenWorking: a press of it has reached Glint.
    ///   - declined: the user kept macOS's shortcut.
    public func updateControlSpaceAsk(controlSpace: Bool, heldByMacOS: Bool, seenWorking: Bool, declined: Bool) {
        let open = controlSpace && !seenWorking && !declined
        let now: ControlSpaceAsk?
        if open, heldByMacOS {
            askWasUp = true
            now = .held
        } else if open, askWasUp {
            now = .freed
        } else {
            askWasUp = false
            now = nil
        }
        if now != controlSpaceAsk { controlSpaceAsk = now }
    }

    /// Whether Shortcut & spark shows the offer: its follow-up at once, the
    /// offer itself only after the step has waited `askDelay` for a press —
    /// where macOS lets ⌃Space through, the press comes first and the offer
    /// never does.
    public var stepShowsAsk: Bool {
        Self.stepShowsAsk(controlSpaceAsk, waited: stepWaitedForPress)
    }

    public nonisolated static func stepShowsAsk(_ ask: ControlSpaceAsk?, waited: Bool) -> Bool {
        switch ask {
        case .held: waited
        case .freed: true
        case nil: false
        }
    }

    /// What opens Glint while the offer stands: the tap — said as waiting
    /// for the grant without it — else the spark, else the menu bar.
    public var meanwhile: HeldChordMeanwhile {
        Self.meanwhile(doubleTap: doubleTap, trusted: trusted, sparkShown: sparkShown)
    }

    public nonisolated static func meanwhile(doubleTap: DoubleTapModifier?, trusted: Bool,
                                             sparkShown: Bool) -> HeldChordMeanwhile
    {
        if let doubleTap { return trusted ? .doubleTap(doubleTap) : .doubleTapAfterAccessibility(doubleTap) }
        return trusted && sparkShown ? .spark : .menuBar
    }

    /// What the step teaches now.
    public var lesson: StepLesson {
        Self.lesson(chord: invokeChord, keepsMacOSShortcut: keepsMacOSShortcut, doubleTap: doubleTap,
                    trusted: trusted)
    }

    /// The chord — a Carbon chord works before the grant, and a press of it
    /// is what proves it — unless the user kept macOS's shortcut; else the
    /// double tap, practised only with the grant; else the spark.
    public nonisolated static func lesson(chord: ChordLabel?, keepsMacOSShortcut: Bool, doubleTap: DoubleTapModifier?,
                                          trusted: Bool) -> StepLesson
    {
        if let chord, !keepsMacOSShortcut { return .chord(chord) }
        if let doubleTap { return trusted ? .doubleTap(doubleTap) : .doubleTapAfterAccessibility(doubleTap) }
        return .spark
    }

    /// The way in a cleared invoke chord's line names, as it is now: macOS
    /// may have let go of ⌃Space since launch, or taken it. Only a line that
    /// named one names the new one.
    public func updateClearedWayIn(_ wayIn: KeyboardWayIn?) {
        guard let wayIn else { return }
        let renamed = cleared.map { chord in
            guard chord.role == .invoke, chord.restored != nil else { return chord }
            return ClearedShortcut(role: chord.role, chord: chord.chord, reason: chord.reason, restored: wayIn)
        }
        if renamed != cleared { cleared = renamed }
    }

    // MARK: - The window (D41)

    /// Settings › General or Shortcut & spark is on screen: the chords
    /// cleared at this launch have now been seen there.
    public func shortcutViewShown() {
        if !cleared.isEmpty { clearedWereShown = true }
    }

    /// The window closed, and what it said goes with it — the cleared chords
    /// only once General or the step has shown them. A window that opened at
    /// Welcome or Permissions first must not take them before the menu's
    /// `Choose a shortcut…` leads to General, which is where they are named.
    public func windowClosed() {
        if clearedWereShown {
            cleared = []
            clearedWereShown = false
        }
        invokeAssessment = nil
        captureAssessment = nil
        waysIn = nil
        // The follow-up was for this window, and so was the wait; an offer
        // still due comes back with the next refresh, after the next wait.
        askWasUp = false
        stepWaitedForPress = false
        if controlSpaceAsk == .freed { controlSpaceAsk = nil }
    }

    // MARK: - The shortcut's rows (D15)

    /// What the ways in are now — `InvocationRules.mayChange` over the double
    /// tap, the chord and the spark in force. A refused change stays on
    /// screen until the ways in are accepted again: the sentence that the
    /// spark alone is allowed must not replace the refusal the user just met.
    /// Accepted ways in say nothing.
    public func updateWaysIn(_ now: ShortcutAssessment) {
        if case .refuse = waysIn, now != .accept { return }
        waysIn = now == .accept ? nil : now
    }

    /// `Try again`: marked first, so a fault App reports while it retries —
    /// `HotkeyController.retryRegistration` reports at once — already reads
    /// as the retry's; then App re-asserts the chord.
    public func retryRegistration() {
        retriedRegistration = true
        actions?.retryShortcutRegistration()
    }

    /// Whether Carbon holds the invocation chord now (`HotkeyController
    /// .health`). Not held: `Try again`, or, once that has been pressed, the
    /// recorder as the remedy. Held: no row, and the next fault offers
    /// `Try again` afresh.
    public func updateRegistration(notReceived: Bool) {
        guard notReceived else {
            retriedRegistration = false
            registrationFault = nil
            return
        }
        registrationFault = retriedRegistration ? .stillNotReceived : .notReceived
    }

    // MARK: - The spark's settings (D9, D10)

    /// `Where it shows`: stored, then applied.
    public func setPlacement(_ placement: SparkPlacement) {
        guard placement != sparkPlacement else { return }
        sparkPlacement = placement
        preferences.setSparkPlacement(placement)
        actions?.applySparkPlacement(placement)
    }

    /// `Delay before it appears`, from its slider: snapped, the stay kept.
    public func setDelay(milliseconds value: Double) {
        setTiming(SparkTiming(delayMilliseconds: Self.whole(value), stayMilliseconds: sparkTiming.stayMilliseconds))
    }

    /// `How long it stays`, from its slider: snapped, the delay kept.
    public func setStay(milliseconds value: Double) {
        setTiming(SparkTiming(delayMilliseconds: sparkTiming.delayMilliseconds, stayMilliseconds: Self.whole(value)))
    }

    /// `Reset timing`: both back to their defaults.
    public func resetTiming() {
        setTiming(.default)
    }

    /// Whether `Reset timing` has anything to do.
    public var timingIsDefault: Bool { sparkTiming == .default }

    private func setTiming(_ timing: SparkTiming) {
        guard timing != sparkTiming else { return }
        sparkTiming = timing
        preferences.setSparkTiming(timing)
        actions?.applySparkTiming(timing)
    }

    /// A slider's value as whole milliseconds; a value that is not a number
    /// is the bottom of the range, which `SparkTiming` then clamps.
    static func whole(_ value: Double) -> Int {
        guard value.isFinite else { return 0 }
        return Int(max(min(value, Double(Int32.max)), Double(Int32.min)).rounded())
    }
}
