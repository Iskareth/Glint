//  ShortcutCapture.swift — what Glint's shortcut recorder does with each key
//  event while it records (M6a, D14, D38).
//
//  The recorder is App's (`ShortcutRecorder`, a local event monitor); this is
//  its judgement, as a value, so every key is tested without an `NSEvent`. It
//  mirrors the KeyboardShortcuts recorder it replaces
//  (`RecorderCocoa.swift:436–461`), with two differences the library's could
//  not have:
//
//  · **Every key-down is the recorder's** but Tab. A local monitor sees a key
//    before the window's key equivalents, and the recorder consumes it — so
//    ⏎ never reaches the onboarding step's Continue, and ⌘W, ⌘Q and ⌘, never
//    act; each is recorded or refused. With no modifier, Esc cancels and ⌫
//    clears; Tab ends recording **and is passed on**, so focus moves.
//  · **The pre-check counts what a press is made of** (D38): ignoring ⇧, Fn,
//    Caps Lock and the numeric-pad flag, a press with no modifier left is
//    refused unless its key is F1–F20, which type nothing. Arrow and
//    navigation keys always carry the Fn flag, and `ShortcutRisk` scores a
//    lone arrow inert, so a literal "no modifier" would have registered ↓ as
//    a system-wide hot key.
//
//  It also records a **double tap**: four detectors, one per modifier Glint
//  offers, are fed every `flagsChanged` (which is passed on — a modifier
//  alone is nobody's key) and every key-down, which makes a tap in progress a
//  chord rather than a tap (`ModifierTapDetector`).

import AppKit
import Carbon.HIToolbox
import GlintCore

public struct ShortcutCapture: Sendable {
    /// What the recorder's monitor hands over.
    public enum Event: Sendable, Equatable {
        case keyDown(carbonKeyCode: Int, modifiers: NSEvent.ModifierFlags)
        case flagsChanged(NSEvent.ModifierFlags)
    }

    public enum Decision: Sendable, Equatable {
        /// Not the recorder's: the event goes on unchanged.
        case passOn
        /// Esc: recording ends and nothing changes.
        case cancel
        /// ⌫ or ⌦: the shortcut is to be cleared.
        case clear
        /// Tab: recording ends, and the event goes on so focus moves.
        case endAndPassOn
        /// Refused before any rule (the pre-check); recording goes on.
        case refuse(ShortcutNotice)
        /// A chord for `ShortcutRules.assess`.
        case chord(ChordInput)
        /// A double tap of this modifier completed.
        case doubleTap(DoubleTapModifier)

        /// Whether the monitor swallows the event. Every key-down but Tab
        /// is the recorder's; a `flagsChanged` never is.
        public var consumesEvent: Bool {
            switch self {
            case .passOn, .endAndPassOn, .doubleTap: false
            case .cancel, .clear, .refuse, .chord: true
            }
        }
    }

    /// F1–F20 — the keys a press may be alone on, as in `ShortcutRisk`'s
    /// fixed keys: they type nothing on any layout.
    public static let functionKeyCodes = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20,
    ]

    /// Not counted by the pre-check: ⇧ (it cannot carry a chord alone), and
    /// the flags a key sets by itself or a mode leaves on.
    public static let ignoredByThePreCheck: NSEvent.ModifierFlags = [.shift, .function, .capsLock, .numericPad]

    private var detectors: [DoubleTapModifier: ModifierTapDetector]

    public init() {
        detectors = Dictionary(uniqueKeysWithValues: DoubleTapModifier.allCases.map { modifier in
            (modifier, ModifierTapDetector(configuration: .init(modifier: modifier.flags)))
        })
    }

    public mutating func handle(_ event: Event, now: ContinuousClock.Instant) -> Decision {
        switch event {
        case let .flagsChanged(flags):
            return tapped(.flags(flags), now: now).map(Decision.doubleTap) ?? .passOn

        case let .keyDown(code, modifiers):
            // A key inside a tap makes it a chord; between two taps it
            // separates them.
            _ = tapped(.otherInput, now: now)
            let flags = modifiers.intersection(.deviceIndependentFlagsMask)
            if flags.intersection(ChordInput.chordModifiers).isEmpty {
                switch code {
                case kVK_Escape: return .cancel
                case kVK_Delete, kVK_ForwardDelete: return .clear
                case kVK_Tab: return .endAndPassOn
                default: break
                }
            }
            guard !flags.subtracting(Self.ignoredByThePreCheck).isEmpty || Self.functionKeyCodes.contains(code)
            else { return .refuse(.noModifier) }
            // As `Shortcut(event:)` stores it: Fn is never part of a chord.
            return .chord(ChordInput(carbonKeyCode: code, modifiers: flags.subtracting(.function)))
        }
    }

    /// Feeds every detector; the modifier whose pair completed, if one did.
    /// A completed pair resets them all, so three taps are one.
    private mutating func tapped(_ input: ModifierTapInput, now: ContinuousClock.Instant) -> DoubleTapModifier? {
        var fired: DoubleTapModifier?
        for modifier in DoubleTapModifier.allCases {
            if detectors[modifier]?.handle(input, now: now) == true, fired == nil { fired = modifier }
        }
        if fired != nil {
            for modifier in DoubleTapModifier.allCases { detectors[modifier]?.reset() }
        }
        return fired
    }
}
