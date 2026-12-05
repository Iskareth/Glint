//  ShortcutRules.swift — whether a recorded chord is kept, kept with a
//  warning, or refused (M6a, D38; PLAN §10, settings research §7.4).
//
//  A chord is a key press Glint registers system-wide, and a press Glint does
//  not consume reaches the frontmost app — with a selection in it. So a chord
//  is judged before it can exist, first match wins:
//
//    1. destructive — it, or a one-modifier slip of it, types, deletes or
//       breaks a line over the selection (`ShortcutRisk`) → refuse;
//    2. ⌘ and one key — a menu command in most apps; ⌘⏎ is Insert in Glint's
//       own popover and Send in many apps → refuse;
//    3. Glint's other chord (invoke vs capture) → refuse;
//    4. an enabled macOS shortcut (`isTakenBySystem`, KeyboardShortcuts' own
//       check — D13; Glint reads no other app's preferences) → refuse;
//    5. a one-modifier slip (⇧, ⌥, ⌃) lands on ⌘⏎ → warn;
//    6. a curated third-party chord (`KnownShortcuts`) → warn;
//
//  otherwise accept. Rule 5's other half — the binding itself landing on
//  ⌘⏎ — cannot be reached: a chord that is ⌘⏎ is ⌘ and one key, refused by
//  rule 2 first, so only the slips are looked at here.
//
//  **One exception, ⌃Space as the invoke chord** (owner, 2026-11-12; DESIGN
//  decision 253; `ControlSpace`): rule 1 does not count its slip — ⌃ missed,
//  a plain space typed — and rule 4 does not refuse it; both are said as
//  notes instead. Every other chord, and ⌃Space as the screenshot shortcut,
//  is judged exactly as before, so a chord is always judged as the role it
//  is recorded or stored for.
//
//  The same first two rules clear a stored chord at launch
//  (`clearedAtLaunch`, D41): a binding the recorder would refuse must not
//  stay live because it was recorded before the rule existed.
//
//  A pure value, like `ShortcutRisk` (ARCHITECTURE §2.1 rule 3): the layout
//  and the system's verdict are inputs, so the tests can say exactly what a
//  key types and whether macOS holds it.

import AppKit
import Carbon.HIToolbox
import GlintCore

/// A chord as the recorder and the store see it: a Carbon key code and its
/// modifiers. `KeyboardShortcuts.Shortcut` stays in App; this is its value.
public struct ChordInput: Sendable, Equatable {
    public let carbonKeyCode: Int
    public let modifiers: NSEvent.ModifierFlags

    public init(carbonKeyCode: Int, modifiers: NSEvent.ModifierFlags) {
        self.carbonKeyCode = carbonKeyCode
        self.modifiers = modifiers
    }

    /// The four modifiers a chord is made of. Caps Lock, Fn and the
    /// numeric-pad flag are left out: Caps Lock is a mode, and the other two
    /// are set by the key itself (an arrow, a keypad key).
    public static let chordModifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    /// The modifiers that make the chord.
    public var held: NSEvent.ModifierFlags { modifiers.intersection(Self.chordModifiers) }

    /// The same key with the same chord modifiers, Caps Lock and Fn aside.
    public func isSameChord(as other: ChordInput) -> Bool {
        carbonKeyCode == other.carbonKeyCode && held == other.held
    }

    /// The chord as glyphs: its modifiers in macOS's order, and the key's
    /// label — a fixed name for the keys whose meaning no layout changes,
    /// otherwise what the layout types for the key alone, capitalised.
    public func label(translate: (Int, NSEvent.ModifierFlags) -> KeyTranslation) -> ChordLabel {
        let glyphs: [(NSEvent.ModifierFlags, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let modifiers = glyphs.filter { held.contains($0.0) }.map(\.1)
        return ChordLabel(modifiers: modifiers, key: Self.keyName(carbonKeyCode, translate: translate))
    }

    /// The label of a key on its own.
    public static func keyName(_ code: Int, translate: (Int, NSEvent.ModifierFlags) -> KeyTranslation) -> String {
        if let fixed = fixedKeyNames[code] { return fixed }
        if case let .text(text) = translate(code, []),
           let scalar = text.unicodeScalars.first, !CharacterSet.controlCharacters.contains(scalar),
           !CharacterSet.whitespacesAndNewlines.contains(scalar)
        {
            return text.uppercased()
        }
        return "Key \(code)"
    }

    /// The keys AppKit names the same on every layout.
    static let fixedKeyNames: [Int: String] = {
        var names: [Int: String] = [
            kVK_Return: "⏎", kVK_ANSI_KeypadEnter: "⌤", kVK_Tab: "⇥", kVK_Space: "Space", kVK_Delete: "⌫",
            kVK_ForwardDelete: "⌦", kVK_Escape: "⎋", kVK_ANSI_KeypadClear: "⌧", kVK_UpArrow: "↑",
            kVK_DownArrow: "↓", kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_Home: "↖", kVK_End: "↘",
            kVK_PageUp: "⇞", kVK_PageDown: "⇟", kVK_Help: "Help",
        ]
        for (offset, code) in ShortcutCapture.functionKeyCodes.enumerated() {
            names[code] = "F\(offset + 1)"
        }
        return names
    }()
}

public enum ShortcutRules {
    /// D38's rules, first match wins (this file's header).
    ///
    /// - Parameters:
    ///   - role: which of Glint's chords this is — ⌃Space's exception is the
    ///     invoke chord's alone.
    ///   - translate: the layout in use — `UCKeyTranslate` in the App, a
    ///     fixed table in the tests.
    ///   - isTakenBySystem: KeyboardShortcuts' `Shortcut.isTakenBySystem`.
    ///   - otherGlintChord: the invoke chord when recording the capture
    ///     chord, and the other way round.
    ///   - installedApps: bundle ids found installed, so the apps a warning
    ///     names that the user actually has come first.
    public static func assess(
        _ chord: ChordInput,
        as role: GlintChord,
        translate: (Int, NSEvent.ModifierFlags) -> KeyTranslation,
        isTakenBySystem: Bool,
        otherGlintChord: ChordInput?,
        installedApps: Set<String>
    ) -> ShortcutAssessment {
        if let refusal = clearedAtLaunch(chord, as: role, translate: translate) { return .refuse(refusal) }
        if let other = otherGlintChord, chord.isSameChord(as: other) { return .refuse(.sameAsOtherChord) }
        // ⌃Space: macOS's input-source shortcut is a note in Settings, never
        // a refusal (decision 253; `ControlSpace.notes`).
        if isTakenBySystem, !ControlSpace.isExempt(chord, as: role) { return .refuse(.takenByMacOS) }
        if let dropped = sendNearMiss(chord) { return .warn(.sendNearMiss(dropped: dropped)) }
        let names = KnownShortcuts.apps(using: chord, installed: installedApps)
        if !names.isEmpty { return .warn(.knownApp(names: names)) }
        return .accept
    }

    /// Rules 1 and 2 alone: the reason a stored chord is cleared at launch,
    /// or nil to keep it (D41). Neither depends on anything but the chord,
    /// its role and the layout, so a binding recorded before the rules is
    /// judged by them — and ⌃Space as the invoke chord is kept.
    public static func clearedAtLaunch(
        _ chord: ChordInput,
        as role: GlintChord,
        translate: (Int, NSEvent.ModifierFlags) -> KeyTranslation
    ) -> ShortcutNotice? {
        let risk = risk(of: chord, as: role, translate: translate)
        if let press = missedPress(from: risk) { return .destructive(press) }
        if chord.held == .command {
            return isReturn(chord.carbonKeyCode)
                ? .commandOnlyReturn
                : .commandOnly(key: ChordInput.keyName(chord.carbonKeyCode, translate: translate))
        }
        return nil
    }

    /// The binding's score as the rules judge it: `ShortcutRisk`'s, less
    /// the one slip the owner accepted for ⌃Space as the invoke chord
    /// (`ControlSpace.accepted`, decision 253). What rule 1, the launch
    /// clear and Settings' warning about the chord in force all read.
    public static func risk(of chord: ChordInput, as role: GlintChord,
                            translate: (Int, NSEvent.ModifierFlags) -> KeyTranslation) -> ShortcutRisk
    {
        let score = ShortcutRisk.score(carbonKeyCode: chord.carbonKeyCode, modifiers: chord.modifiers,
                                       translate: translate)
        return ControlSpace.accepted(score, of: chord, as: role)
    }

    /// What a missed press of a scored binding does, in a sentence's terms;
    /// nil for a binding that misses harmlessly.
    public static func missedPress(from risk: ShortcutRisk) -> MissedPress? {
        guard let example = risk.example, let effect = missedEffect(example.effect) else { return nil }
        return MissedPress(effect: effect, byTheBindingItself: risk.fallThrough.effect.isDestructive)
    }

    /// `KeyEffect`, narrowed to what a sentence says.
    static func missedEffect(_ effect: KeyEffect) -> MissedPressEffect? {
        switch effect {
        case .inert:
            return nil
        case .unknown:
            return .unknownLayout
        case let .types(text):
            return .types(text)
        case let .edits(selector):
            if selector.hasPrefix("insertNewline") || selector.hasPrefix("insertLineBreak")
                || selector.hasPrefix("insertParagraph")
            {
                return .lineBreak
            }
            if selector.hasPrefix("insertTab") || selector.hasPrefix("insertBacktab") { return .tab }
            if selector.hasPrefix("delete") { return .deletes }
            return .changes
        }
    }

    /// Rule 5: the modifier whose omission turns this chord into ⌘⏎.
    static func sendNearMiss(_ chord: ChordInput) -> String? {
        guard isReturn(chord.carbonKeyCode) else { return nil }
        let slips: [(NSEvent.ModifierFlags, String)] = [(.shift, "⇧"), (.option, "⌥"), (.control, "⌃")]
        return slips.first { flag, _ in
            chord.held.contains(flag) && chord.held.subtracting(flag) == .command
        }?.1
    }

    /// ⏎ and the keypad's Enter: both send in a chat or mail app.
    static func isReturn(_ code: Int) -> Bool {
        code == kVK_Return || code == kVK_ANSI_KeypadEnter
    }
}
