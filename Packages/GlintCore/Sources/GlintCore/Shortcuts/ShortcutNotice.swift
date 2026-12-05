//  ShortcutNotice.swift — what Glint says about a shortcut, as a value
//  (M6a, D13–D16, D38, D41; DESIGN §9.5).
//
//  The rules that judge a binding live in GlintAccess (`ShortcutRules`,
//  `ShortcutCapture`, `DoubleTapRules`, `InvocationRules`), because they read
//  key codes and modifier flags; the words live in GlintUI
//  (`Copy.Shortcuts`), which imports only this module (ARCHITECTURE §2.1
//  rule 4). This file is what passes between them: a reason with no AppKit in
//  it — the kind of notice, the chord's glyphs, what a missed press does — so
//  a sentence can be chosen, and tested, without either side naming the
//  other's types.
//
//  Nothing here ever holds content: a key's glyph and an app's name are
//  configuration, and the only "typed" text is what the keyboard layout says
//  a key types, never anything the user typed.

/// A chord as keys: its modifier glyphs, in the order macOS writes them
/// (⌃ ⌥ ⇧ ⌘), and the key's own label — `⇧⌘K`, `⌥Space`, `F5`.
///
/// Built in GlintAccess from a key code and the layout (`ChordInput.label`),
/// drawn by GlintUI as keycaps (`ShortcutField`) and named in sentences
/// (`{chord} was cleared: …`).
public struct ChordLabel: Sendable, Hashable {
    /// macOS's order for modifier glyphs, as menus draw them.
    public static let modifierOrder = ["⌃", "⌥", "⇧", "⌘"]

    public let modifiers: [String]
    public let key: String

    /// The modifiers are put in macOS's order whatever order they arrive in,
    /// and a repeated one is kept once; a glyph outside the four sorts last.
    public init(modifiers: [String], key: String) {
        var seen: Set<String> = []
        let unique = modifiers.filter { seen.insert($0).inserted }
        self.modifiers = unique.enumerated().sorted { lhs, rhs in
            let left = Self.modifierOrder.firstIndex(of: lhs.element) ?? Self.modifierOrder.count
            let right = Self.modifierOrder.firstIndex(of: rhs.element) ?? Self.modifierOrder.count
            return left == right ? lhs.offset < rhs.offset : left < right
        }.map(\.element)
        self.key = key
    }

    /// One keycap per modifier, then the key.
    public var keycaps: [String] { modifiers + [key] }

    /// The chord as one word: `⇧⌘K`.
    public var text: String { (modifiers + [key]).joined() }
}

/// Which of Glint's two chords a sentence is about: the one that opens the
/// prompt, or the optional screenshot shortcut (M5's O1).
public enum GlintChord: String, CaseIterable, Sendable {
    case invoke, capture
}

/// What a press Glint does not consume does to the user's selection, in the
/// words a sentence needs (`ShortcutRisk`'s `KeyEffect` [Access], narrowed).
public enum MissedPressEffect: Sendable, Equatable {
    /// Types this text over the selection.
    case types(String)
    case lineBreak
    case tab
    case deletes
    /// Some other text-editing command (a transposition, a yank).
    case changes
    /// The keyboard layout would not say what the key types.
    case unknownLayout
}

/// A press that reaches the app instead of Glint, and whether it is the
/// binding itself (pressed while Glint does not hold it) or a one-modifier
/// slip of it.
public struct MissedPress: Sendable, Equatable {
    public let effect: MissedPressEffect
    public let byTheBindingItself: Bool

    public init(effect: MissedPressEffect, byTheBindingItself: Bool) {
        self.effect = effect
        self.byTheBindingItself = byTheBindingItself
    }
}

/// Every reason Glint gives about a shortcut or the double tap. Whether a
/// reason refuses, warns or only informs is the assessment's, not the
/// notice's (`ShortcutAssessment`): the same words can do either.
public enum ShortcutNotice: Sendable, Equatable {
    // MARK: Recording a chord (D38), first match wins

    /// Before any rule: a press with no ⌃, ⌥ or ⌘ that is not F1–F20 — a
    /// lone letter, arrow, Esc or Return, ⇧ included (`ShortcutCapture`).
    case noModifier
    /// Rule 1: the binding, or a one-modifier slip of it, types, deletes or
    /// breaks a line over the selection when Glint misses it.
    case destructive(MissedPress)
    /// Rule 2, for ⏎ and keypad Enter: Insert in Glint's own popover, and
    /// Send in many apps.
    case commandOnlyReturn
    /// Rule 2: ⌘ and one key is a menu command in most apps.
    case commandOnly(key: String)
    /// Rule 3: it is Glint's other chord.
    case sameAsOtherChord
    /// Rule 4: an enabled macOS shortcut (`Shortcut.isTakenBySystem`, D13).
    case takenByMacOS
    /// Rule 5: dropping this modifier presses ⌘⏎. A warning.
    case sendNearMiss(dropped: String)
    /// Rule 6: a curated third-party chord (`KnownShortcuts`), apps found
    /// installed named first. A warning.
    case knownApp(names: [String])

    // MARK: The chord in force

    /// The chord in force misses destructively — reachable when the layout
    /// changed after it was recorded.
    case missesDestructively(MissedPress)
    /// Carbon holds the chord, and macOS has an enabled shortcut on it too.
    case shadowedBySystem

    // MARK: ⌃Space in force (DESIGN decisions 253, 254) — notes, never refusals

    /// macOS's `Select the previous input source` holds ⌃Space too: said,
    /// with `Open Keyboard Settings`. Glint changes no system setting.
    case inputSourceShortcut
    /// ⌃Space is code completion in these editors, found installed.
    case codeCompletion(names: [String])
    /// A missed ⌃ types a space over the selection, which ⌘Z restores — the
    /// slip the owner accepted for ⌃Space alone.
    case controlSpaceSlip

    // MARK: The double tap (D16) — notes, never refusals

    case claudeQuickEntry
    case typeToSiri
    case dictationControlTwice
    case jetBrainsShiftTwice
    case tapNeedsAccessibility

    // MARK: The ways in (D15)

    /// No double tap, no chord and no spark: refused.
    case noWayIn
    /// No double tap and no chord, with the spark on: allowed, and said.
    case sparkIsTheOnlyWayIn
    /// No double tap, and a chord no press of which has reached Glint yet
    /// (`KeyboardAccess`, decision 280), with the spark off: refused.
    case unprovenChordNoWayIn
    /// No double tap, and a chord not yet seen working, with the spark on:
    /// allowed, and said — "no shortcut" would be false.
    case unprovenChordSparkIsTheOnlyWayIn
}

/// A keyboard way into Glint, for the sentences that name the one in force
/// after a launch clear (D41, DESIGN decision 255): a chord — ⌃Space put
/// back — once a press of it has reached Glint; before that the double tap,
/// with the chord to try (decision 280); or the double tap alone.
public enum KeyboardWayIn: Sendable, Equatable {
    case chord(ChordLabel)
    case doubleTap(DoubleTapModifier)
    /// The double tap opens Glint; the chord is there to try.
    case doubleTapTryingChord(DoubleTapModifier, ChordLabel)
}

/// A verdict on a change: keep it, keep it and say why, or refuse it.
public enum ShortcutAssessment: Sendable, Equatable {
    case accept
    case warn(ShortcutNotice)
    case refuse(ShortcutNotice)

    /// Whether the change goes ahead: a warning is shown after it is kept.
    public var keeps: Bool {
        switch self {
        case .accept, .warn: true
        case .refuse: false
        }
    }

    /// The reason given, if there is one.
    public var notice: ShortcutNotice? {
        switch self {
        case .accept: nil
        case let .warn(notice), let .refuse(notice): notice
        }
    }
}
