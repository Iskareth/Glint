//  ModifierTap.swift — a double tap of a modifier as the invocation shortcut:
//  ⇧ by default, the user's choice of ⇧ ⌃ ⌥ ⌘ in Settings (PLAN §10, M6a;
//  DESIGN decision 246).
//
//  ## Why a modifier and not a chord
//
//  The M1 gate lost the owner's selection in Notes: the default was ⌥⇧Space,
//  whose one-modifier slip is ⌥Space, which macOS turns into a non-breaking
//  space. The selected text was replaced by a space, silently. PLAN §10 chose a
//  double tap of a modifier in its place (⌥ at first; ⌃ from the owner's survey
//  of 2026-10-04, because ⌥⌥ is the Claude app's quick entry; ⇧ since his first
//  live run, 2026-11-05, because ⌃⌃ also started Apple Dictation on his Mac),
//  and the reason is structural rather than a matter of taste — **a modifier
//  pressed on its own cannot insert a character**, so the whole class of failure
//  stops existing instead of being guarded against. `HotkeyRisk` [App] scores a
//  chord's near-misses because a chord has them; this binding has none to score.
//
//  ## What it costs
//
//  A Carbon hot key is registered with the window server and needs no
//  permission at all. This does not exist as a registration anywhere: it is
//  inferred from `flagsChanged` events, and a **global** monitor for keyboard
//  events only ever fires for a process the user has trusted for Accessibility.
//  So the shortcut that used to work before the grant now does not, and
//  `HotkeyController` reports `.needsAccessibility` rather than leaving the user
//  pressing a key that answers nothing. Before the grant the menu-bar item is
//  the way in, and a user who wants a key before then can record a chord — the
//  Carbon path stays, it is simply no longer the default (ARCHITECTURE §5).
//
//  ## What it must never do
//
//  Fire while the modifier is doing its real job, and ⇧, the default, has more
//  of one than any other. It types every capital; it selects text by keyboard
//  and extends a selection by click, the exact moment Glint is used. ⌥ types
//  `å` and `∂`, reveals alternate menu items and changes what a click and a drag
//  mean. Every one of those has to read as "not a double tap" without the user
//  thinking about it. `ModifierTapDetector` is where that judgement lives, and it
//  is a value type over an injected clock so the judgement can be tested to the
//  millisecond without pressing a key (`ShiftTapTests`, `ModifierTapTests`).
//
//  It judges what the monitors feed it, and they are not told everything: no
//  monitor watches the scroll wheel, one drag began before the first tap, and a
//  key something else consumed never reaches them. So the pair the detector
//  would fire on has one more thing to pass, asked of the window server at that
//  moment and at no other (`TapSurroundings`).

import AppKit
import Foundation
import os

// MARK: - The state machine

/// What the detector is fed. Deliberately not `NSEvent`: the rules are about
/// time and modifier state, and a test that had to build an `NSEvent` to state
/// one would be testing AppKit.
public enum ModifierTapInput: Equatable, Sendable {
    /// A `flagsChanged` event, carrying the modifiers held **after** it.
    case flags(NSEvent.ModifierFlags)
    /// Anything else the user did with a key or a button. It cancels, because
    /// a tap with a keystroke inside it is a chord (⌥C), and a keystroke
    /// between two taps means the ⌥ presses were not a pair.
    case otherInput
}

/// Decides whether a stream of modifier changes contains a deliberate double
/// tap. Pure: same inputs, same answer, no clock of its own.
///
/// The rules, each of which exists because of a way ⌥ is really used:
///
///  * **One modifier only.** ⌥ arriving or leaving while ⇧, ⌃ or ⌘ is held is a
///    chord being assembled, not a tap. Caps Lock and `fn` are ignored entirely:
///    Caps Lock is a mode that can be on for hours, and `fn` is set by the arrow
///    and function keys on every laptop keyboard.
///  * **Nothing pressed inside a tap.** ⌥C delivers a `flagsChanged`, a
///    `keyDown` and a `flagsChanged`; the `keyDown` is what makes the middle one
///    not a tap.
///  * **A tap is short.** Holding ⌥ is how alternate menu items are revealed and
///    how ⌥-drag is started, so a press held past `maximumHold` is a hold.
///  * **The pair is close together.** The second press must begin within
///    `gap` of the first release, or the first tap is forgotten rather than
///    waiting indefinitely for a partner.
///
/// Both durations are starting values to tune in M2 against real use, like the
/// 80 ms read budget of PLAN §4.6 — not measured optima.
public struct ModifierTapDetector: Sendable {
    public struct Configuration: Sendable {
        /// The modifier that has to be tapped. **⇧ by default** (owner,
        /// 2026-11-05; DESIGN decision 246): ⌥⌥ is the Claude app's quick entry,
        /// ⌘⌘ is Type to Siri, Fn Fn the Character Viewer, and ⌃⌃ also started
        /// Dictation on his Mac. The type does not assume it, so Settings can
        /// offer the others.
        public var modifier: NSEvent.ModifierFlags
        /// First release → second press. Longer than this and the taps are two
        /// separate presses that happen to be near each other.
        public var gap: Duration
        /// How long one tap may be held before it is a hold, not a tap.
        public var maximumHold: Duration

        /// `maximumHold` when no one says: 400 ms, and **250 ms for ⇧**. A
        /// press of ⇧ with no letter in it is an everyday thing — a capital
        /// thought better of — and it is the only modifier pressed hundreds of
        /// times an hour, so the two presses that count must be plainly quick.
        /// A starting value, like the others here: OWNER-CHECKS item 498 is
        /// where it is felt.
        public static func defaultMaximumHold(for modifier: NSEvent.ModifierFlags) -> Duration {
            modifier == .shift ? .milliseconds(250) : .milliseconds(400)
        }

        public init(
            modifier: NSEvent.ModifierFlags = .shift,
            gap: Duration = .milliseconds(300),
            maximumHold: Duration? = nil
        ) {
            self.modifier = modifier
            self.gap = gap
            self.maximumHold = maximumHold ?? Self.defaultMaximumHold(for: modifier)
        }
    }

    /// The modifiers that make a press a chord. **Membership of this set is the
    /// whole rule**: `capsLock` and `function` are absent, and that absence —
    /// not any masking of the incoming flags — is what keeps the shortcut
    /// working with Caps Lock on and on a laptop keyboard, where `fn` is set by
    /// the arrow and function keys. `capsLockBeingOnDoesNotBlockTheShortcut` and
    /// `theFunctionKeyFlagDoesNotBlockTheShortcut` fail if anything is added.
    static let exclusive: NSEvent.ModifierFlags = [.shift, .control, .option, .command]

    public let configuration: Configuration

    /// When the modifier went down, or nil while it is up.
    private var pressBegan: ContinuousClock.Instant?
    /// Cleared the moment anything disqualifies the press in progress. Sticky:
    /// a chord that resolves back to ⌥ alone before release is still a chord.
    private var pressIsClean = true
    /// When a complete, qualifying tap ended — the half of a pair that is
    /// waiting for its partner.
    private var firstTapEnded: ContinuousClock.Instant?
    /// When that tap's press began.
    private var firstTapBegan: ContinuousClock.Instant?
    /// When the pair `handle` last fired for began: its first press.
    public private(set) var firedPairBegan: ContinuousClock.Instant?

    public init(configuration: Configuration = Configuration()) {
        self.configuration = configuration
    }

    /// The modifiers that would make this press a chord: everything exclusive
    /// except the one being watched.
    private var competing: NSEvent.ModifierFlags {
        Self.exclusive.subtracting(configuration.modifier)
    }

    /// Feeds one event. Returns true exactly once per completed double tap.
    ///
    /// `now` is passed rather than read so the caller owns the clock seam
    /// (CLAUDE.md), and so a test can place two taps 299 ms apart.
    public mutating func handle(_ input: ModifierTapInput, now: ContinuousClock.Instant) -> Bool {
        switch input {
        case .otherInput:
            // Inside a press this makes it a chord; between two presses it
            // separates them. Both are "not a double tap".
            pressIsClean = false
            firstTapEnded = nil
            return false

        case let .flags(raw):
            let held = raw.contains(configuration.modifier)
            // Every flag outside `competing` — Caps Lock, `fn`, the
            // device-dependent left/right bits — falls out here rather than
            // being masked off first. Masking as well read as though it were
            // doing the work, and it was not: it could be deleted without a
            // single test noticing.
            let others = raw.intersection(competing)

            if held {
                guard pressBegan == nil else {
                    // The modifier was already down and the flags changed
                    // again: another modifier joined or left while it was held.
                    // Either way this press is now part of a chord.
                    if !others.isEmpty { pressIsClean = false }
                    return false
                }
                // A press. Forget a first tap that has waited too long, so the
                // pair is always two presses that really were close together.
                if let first = firstTapEnded, now - first > configuration.gap {
                    firstTapEnded = nil
                }
                pressBegan = now
                pressIsClean = others.isEmpty
                return false
            }

            guard let began = pressBegan else {
                // The modifier is up and was already up: some *other* modifier
                // changed. Between two taps that breaks the pair, for the same
                // reason a keystroke does.
                if !others.isEmpty { firstTapEnded = nil }
                return false
            }

            // A release. Everything the press needed to be has to still hold.
            pressBegan = nil
            let wasClean = pressIsClean && others.isEmpty && (now - began) <= configuration.maximumHold
            pressIsClean = true

            guard wasClean else {
                firstTapEnded = nil
                return false
            }
            guard firstTapEnded != nil else {
                firstTapEnded = now
                firstTapBegan = began
                return false
            }
            // The pair is complete. Cleared rather than kept, so three taps are
            // one invocation and not two.
            firstTapEnded = nil
            firedPairBegan = firstTapBegan ?? began
            firstTapBegan = nil
            return true
        }
    }

    /// Whether one qualifying tap has landed and is waiting for its partner.
    ///
    /// Exposed for one reason: when the owner reports that the shortcut did
    /// nothing, this is the question that splits the two causes. A `log stream`
    /// that shows a half-pair proves the events arrive and the rules accepted
    /// the first tap, so the fault is in the timing of the second; silence
    /// proves the monitor is being fed nothing at all, which is a permission,
    /// not a rule. Guessing between those two cost this project three rounds
    /// already (CLAUDE.md, "a correct guard fed a lying input").
    public var isWaitingForPartner: Bool { firstTapEnded != nil }

    /// Drops any press or half-pair in progress. Used when the monitor stops or
    /// the app loses the grant: resuming mid-gesture would judge a press whose
    /// beginning was never seen.
    public mutating func reset() {
        pressBegan = nil
        pressIsClean = true
        firstTapEnded = nil
        firstTapBegan = nil
    }
}

// MARK: - What the monitors do not see

/// What was going on around a pair that the monitors were not told.
///
/// A global monitor sees only what it asks for and what reaches it, and two
/// things that matter do not: **the scroll wheel**, because a global scroll
/// monitor wakes Glint for every scroll in every app, against the idle criterion
/// of PLAN M6b, and **a key or a click something else consumed first**. And a
/// button pressed *before* the first tap — ⇧ to constrain a drag — leaves
/// nothing for a monitor to hear between the taps at all.
///
/// So it is asked, once, of the window server's own record, at the moment a
/// pair would fire, which costs nothing while the user types.
public protocol TapSurroundings: Sendable {
    /// Seconds since the last key, button or scroll event on this Mac, whoever
    /// it went to. Never a modifier change, or a pair would refuse itself, and
    /// never the pointer simply moving, which a hand on a trackpad does anyway.
    func secondsSinceOtherInput() -> Double
    /// Whether a mouse button is down now.
    func isMouseButtonDown() -> Bool
}

public extension TapSurroundings {
    /// Whether a pair that lasted `lasted` had nothing else in it. A scroll
    /// or a key before its first press is nothing to do with it: scrolling to
    /// the text and then invoking Glint must work.
    func leftThePairBare(lasted: Duration) -> Bool {
        guard !isMouseButtonDown() else { return false }
        let parts = lasted.components
        return secondsSinceOtherInput() >= Double(parts.seconds) + Double(parts.attoseconds) / 1e18
    }
}

/// `CGEventSource`'s record of the session, which needs no monitor. (Whether it
/// needs a grant was not measured and does not matter: the double tap's monitors
/// run only with Accessibility.)
///
/// Measured on this Mac, 2026-11-05, nine minutes of the owner's ordinary use,
/// counts only, polled every 25 ms: the scroll timer moved 499 times and the
/// click timer 81; of 16 modifier changes none moved the key-down timer with it,
/// and of 249 key-downs none moved the modifier timer. So a pair's own taps do
/// not refuse it.
public struct SystemTapSurroundings: TapSurroundings {
    public init() {}

    static let otherInput: [CGEventType] = [
        .keyDown, .keyUp,
        .leftMouseDown, .leftMouseUp, .leftMouseDragged,
        .rightMouseDown, .rightMouseUp, .rightMouseDragged,
        .otherMouseDown, .otherMouseUp, .otherMouseDragged,
        .scrollWheel,
    ]

    public func secondsSinceOtherInput() -> Double {
        Self.otherInput.map {
            CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: $0)
        }.min() ?? .infinity
    }

    public func isMouseButtonDown() -> Bool {
        [CGMouseButton.left, .right, .center].contains {
            CGEventSource.buttonState(.combinedSessionState, button: $0)
        }
    }
}

public extension ModifierTapDetector {
    /// The last word on a pair `handle` just fired for: whether `surroundings`
    /// say nothing else went on since its first press. A refusal costs that
    /// pair and nothing more.
    func pairWasBare(now: ContinuousClock.Instant, surroundings: any TapSurroundings) -> Bool {
        guard let firedPairBegan else { return false }
        return surroundings.leftThePairBare(lasted: now - firedPairBegan)
    }
}

// MARK: - The monitor

/// Installs the global event monitors that feed `ModifierTapDetector`, and
/// nothing else. All of the judgement is in the detector; this type exists to
/// be the part that cannot be unit-tested.
@MainActor
public final class ModifierTapMonitor {
    private let log = Logger(subsystem: "com.iskareth.glint", category: "hotkey")

    private var detector: ModifierTapDetector
    private let clock: any Clock
    private let surroundings: any TapSurroundings
    /// `addGlobalMonitorForEvents` answers `Any?`, and `removeMonitor` takes
    /// `Any`, so this is the type the API leaves us.
    private var monitors: [Any] = []
    /// So the half-pair line is logged on the transition rather than on every
    /// event that leaves the detector in that state.
    private var wasWaitingForPartner = false

    /// Raised on the main actor when a double tap completes.
    public var onDoubleTap: () -> Void = {}

    public var isRunning: Bool { !monitors.isEmpty }

    public init(
        configuration: ModifierTapDetector.Configuration = .init(),
        clock: any Clock = SystemClock(),
        surroundings: any TapSurroundings = SystemTapSurroundings()
    ) {
        detector = ModifierTapDetector(configuration: configuration)
        self.clock = clock
        self.surroundings = surroundings
    }

    /// Global monitors only. Events delivered to Glint's own windows are not
    /// this shortcut's business — the popover has Esc and its own key routing,
    /// and PLAN §4.6 step 1 already says to ignore events on our own windows.
    ///
    /// `.scrollWheel` is deliberately **not** watched, although ⇧-scroll is a
    /// real gesture: a global scroll monitor wakes this process for every
    /// scroll event in every app, against a measured idle-CPU criterion (PLAN
    /// M6b). `TapSurroundings` asks about it instead, when a pair would fire.
    public func start() {
        guard monitors.isEmpty else { return }
        detector.reset()
        wasWaitingForPartner = false

        let flags = NSEvent.addGlobalMonitorForEvents(matching: [.flagsChanged], handler: { [weak self] event in
            MainActor.assumeIsolated { self?.feed(.flags(event.modifierFlags)) }
        })
        if let flags { monitors.append(flags) }

        let other = NSEvent.addGlobalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown],
            handler: { [weak self] _ in
                MainActor.assumeIsolated { self?.feed(.otherInput) }
            }
        )
        if let other { monitors.append(other) }

        log.notice("double-tap monitor started")
    }

    public func stop() {
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
        detector.reset()
        wasWaitingForPartner = false
    }

    /// Internal rather than private for `TapReconfigureTests`, which feeds the
    /// monitor without an `NSEvent`.
    func feed(_ input: ModifierTapInput) {
        let now = clock.now()
        let paired = detector.handle(input, now: now)

        // Modifier state and timing only — never a key, never a character, and
        // never anything typed (CLAUDE.md). At `debug`, so it is present in a
        // `log stream` the owner runs and absent from the persisted log.
        if detector.isWaitingForPartner, !wasWaitingForPartner {
            log.debug("first tap accepted — waiting for its partner")
        }
        wasWaitingForPartner = detector.isWaitingForPartner

        guard paired else { return }
        guard detector.pairWasBare(now: now, surroundings: surroundings) else {
            log.debug("a pair with something else in it: not a double tap")
            return
        }
        log.debug("double tap detected")
        onDoubleTap()
    }
}

public extension ModifierTapMonitor {
    /// Watches another modifier, or the same one with other timings — the
    /// Settings choice (D16), applied without a relaunch. The detector is
    /// **replaced**, running or stopped: a first tap of the old modifier
    /// waiting for its partner is dropped, so a pair can never be completed
    /// half under one configuration and half under the next.
    func reconfigure(_ configuration: ModifierTapDetector.Configuration) {
        detector = ModifierTapDetector(configuration: configuration)
        wasWaitingForPartner = false
    }

    /// The configuration the monitor is watching with.
    var configuration: ModifierTapDetector.Configuration { detector.configuration }
}
