//  MenuBarAttention.swift — why the menu-bar item wears its dot, and the
//  headline that says so (M6a, D21, D41, D43; DESIGN §1, §9.4).
//
//  The dot is the menu bar's only way to say "something needs you", and it is
//  carried by shape, never colour (DESIGN §1, §10). Before M6a it asked
//  `EngineRegistry.currentNeedsAttention` [App] and said nothing about why;
//  now every reason is a value, in a fixed order, and the first is the
//  headline row on top of the menu: §9.4's sentence and one action that opens
//  the window where it is fixed.
//
//  Not a reason: a chord's near-miss **risk**. That is a property of the
//  binding the user chose, said where it is chosen; a chord that is
//  registered reaches nothing else.

import GlintCore

/// `HotkeyController.Health` [App], mirrored: whether Carbon holds the chord.
public enum ChordHealth: Sendable, Equatable {
    /// No chord, or not known yet.
    case none
    /// Carbon holds it: a press opens Glint and reaches nothing else.
    case held
    /// Carbon does not: every press reaches the front app instead.
    case notHeld
}

/// What acts left for the user to look at after their popover was gone
/// (M8; DESIGN decision 197): kept by App until it is dismissed in Settings ›
/// Actions, never written to disk. A later note is added, never put in the
/// place of one not dismissed yet (the M8 review's COMMIT-4, CARD-9): a
/// spill after an act that may have happened, or a second act's note, keeps
/// the first act's label — the menu bar may be the only place a closed
/// popover's "may have happened" is said.
public struct ActAttention: Sendable, Equatable {
    /// The labels of the acts that may have happened — "check <label>" —
    /// in the order they were said, each once.
    public private(set) var mayHaveHappenedLabels: [String]
    /// An act left something on disk Glint would not remove (§0.7).
    public private(set) var leftAFile: Bool

    /// An act may have happened — "check <label>".
    public static func mayHaveHappened(label: String) -> ActAttention {
        ActAttention(mayHaveHappenedLabels: [label], leftAFile: false)
    }

    /// An act left something on disk Glint would not remove (§0.7).
    public static let spilled = ActAttention(mayHaveHappenedLabels: [], leftAFile: true)

    /// What a note says once `later` is said after it.
    public func adding(_ later: ActAttention) -> ActAttention {
        var labels = mayHaveHappenedLabels
        for label in later.mayHaveHappenedLabels where !labels.contains(label) {
            labels.append(label)
        }
        return ActAttention(mayHaveHappenedLabels: labels, leftAFile: leftAFile || later.leftAFile)
    }

    /// The note to keep when `later` is said while `earlier` — `nil` once
    /// dismissed — still stands: everything both say.
    public static func note(_ later: ActAttention, after earlier: ActAttention?) -> ActAttention {
        earlier?.adding(later) ?? later
    }
}

public enum MenuBarAttention {
    public struct Facts: Sendable, Equatable {
        public var trusted: Bool
        public var engine: EngineID
        public var engineRegistered: Bool
        public var engineStatus: EngineStatus?
        public var chord: ChordHealth
        public var sparkPaused: Bool
        public var onboardingCompleted: Bool
        /// D41: the keyboard way in after Glint cleared a refused invoke
        /// chord at this launch — ⌃Space put back, or the double tap
        /// (decision 255) — non-nil until Settings › General is shown.
        public var clearedShortcutWayIn: KeyboardWayIn?
        /// M8: what an act left for the user to check, until dismissed.
        public var act: ActAttention?

        public init(trusted: Bool, engine: EngineID, engineRegistered: Bool, engineStatus: EngineStatus?,
                    chord: ChordHealth, sparkPaused: Bool, onboardingCompleted: Bool,
                    clearedShortcutWayIn: KeyboardWayIn? = nil, act: ActAttention? = nil)
        {
            self.trusted = trusted
            self.engine = engine
            self.engineRegistered = engineRegistered
            self.engineStatus = engineStatus
            self.chord = chord
            self.sparkPaused = sparkPaused
            self.onboardingCompleted = onboardingCompleted
            self.clearedShortcutWayIn = clearedShortcutWayIn
            self.act = act
        }
    }

    public enum Reason: Equatable, Sendable {
        case accessibility
        case engineNotInstalled(EngineID)
        case notSignedIn(EngineID)
        /// The status check failed (`.error`): the dot shows, as it did before
        /// M6a, while the spark stays (D20).
        case engineError(EngineID)
        case noEngine
        case shortcutNotReceived
        case shortcutCleared(KeyboardWayIn)
        /// An act may have happened, or left a file (M8).
        case act(ActAttention)
    }

    /// Every reason that holds, in this order: an act that may have happened
    /// or left a file — something written as the user, to be checked first
    /// (M8) — Accessibility, the engine (not installed, not signed in, its
    /// check failed, or none at all), the chord Glint is not receiving, the
    /// chord Glint cleared.
    public static func reasons(_ facts: Facts) -> [Reason] {
        var reasons: [Reason] = []
        if let act = facts.act { reasons.append(.act(act)) }
        if !facts.trusted { reasons.append(.accessibility) }
        if facts.engineRegistered {
            switch facts.engineStatus {
            case .notInstalled: reasons.append(.engineNotInstalled(facts.engine))
            case .notSignedIn: reasons.append(.notSignedIn(facts.engine))
            case .error: reasons.append(.engineError(facts.engine))
            case nil, .ready: break
            }
        } else {
            reasons.append(.noEngine)
        }
        if facts.chord == .notHeld { reasons.append(.shortcutNotReceived) }
        if let wayIn = facts.clearedShortcutWayIn { reasons.append(.shortcutCleared(wayIn)) }
        return reasons
    }

    /// DESIGN §1's three states: the dot whenever there is a reason; paused
    /// only when there is none (the dot outranks the dimming).
    public static func iconState(_ facts: Facts) -> MenuBarIcon.State {
        if !reasons(facts).isEmpty { return .needsAttention }
        return facts.sparkPaused ? .paused : .normal
    }

    /// The menu's top row: one sentence and the item that fixes it.
    public struct Headline: Equatable, Sendable {
        public let sentence: String
        public let action: String
        public let route: CompanionRoute
        /// `Sign in to {Engine}…`'s engine: once the window shows its card,
        /// the item starts that engine's own sign-in where Glint has one
        /// (`EngineSetup.menuSignIn`, 2026-11-29). `nil` for every other
        /// item, which only opens the window.
        public let signsIn: EngineID?

        public init(sentence: String, action: String, route: CompanionRoute, signsIn: EngineID? = nil) {
            self.sentence = sentence
            self.action = action
            self.route = route
            self.signsIn = signsIn
        }
    }

    /// The first reason's headline, or nil when nothing needs the user.
    public static func headline(_ facts: Facts) -> Headline? {
        reasons(facts).first.map { headline(for: $0, onboardingCompleted: facts.onboardingCompleted) }
    }

    public static func headline(for reason: Reason, onboardingCompleted: Bool) -> Headline {
        let setup = CompanionRouting.setupRoute(onboardingCompleted: onboardingCompleted)
        let shortcut = CompanionRouting.shortcutRoute(onboardingCompleted: onboardingCompleted)
        switch reason {
        case .accessibility:
            return Headline(sentence: Copy.Companion.accessibilitySentence,
                            action: Copy.Companion.allowAccessibility, route: .onboarding(.permissions))
        case let .engineNotInstalled(engine):
            return Headline(sentence: Copy.Companion.notInstalledSentence(engine),
                            action: Copy.Companion.showMeHow, route: setup)
        case let .notSignedIn(engine):
            return Headline(sentence: Copy.Companion.notSignedInSentence(engine),
                            action: Copy.Companion.signIn(engine), route: setup, signsIn: engine)
        case let .engineError(engine):
            return Headline(sentence: Copy.Companion.engineErrorSentence(engine),
                            action: Copy.Companion.openSetup, route: setup)
        case .noEngine:
            return Headline(sentence: Copy.Companion.noEngineSentence,
                            action: Copy.Companion.openSetup, route: setup)
        case .shortcutNotReceived:
            return Headline(sentence: Copy.Companion.shortcutNotReceivedSentence,
                            action: Copy.Companion.fix, route: shortcut)
        case let .shortcutCleared(wayIn):
            return Headline(sentence: Copy.Companion.shortcutClearedSentence(wayIn),
                            action: Copy.Companion.chooseAShortcut, route: shortcut)
        case let .act(attention):
            // "May have happened" first: something may have been written
            // as the user; Settings › Actions names the spill beside it.
            let sentence = attention.mayHaveHappenedLabels.isEmpty
                ? Copy.Act.headlineSpilled
                : Copy.Act.headlineMayHaveHappened(labels: attention.mayHaveHappenedLabels)
            return Headline(sentence: sentence, action: Copy.Act.headlineAction, route: .settings(.connections))
        }
    }
}
