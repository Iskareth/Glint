//  ControlSpace.swift — ⌃Space, the way into Glint, and the one exception
//  D38's rules make for it (owner, 2026-11-12; DESIGN decisions 251, 253 and
//  254; PLAN §10).
//
//  Glint opens with ⌃Space, as Spotlight does with ⌘Space, with or without a
//  selection. Two of D38's rules would refuse it, and the owner accepted both
//  costs on his word, measured and put to him the same day:
//
//    · rule 1 — its slip, ⌃ missed, is Space, which types a space over the
//      selection (⌘Z restores it): the near-miss PLAN §10 once moved Glint
//      off ⌥⇧Space to remove;
//    · rule 4 — macOS ships ⌃Space as "Select the previous input source"
//      (symbolic hot key 60), switched on, on his Mac too.
//
//  So the exception is the narrowest that lets ⌃Space through, as the
//  default and when a user records it:
//
//    · **the invoke chord only** — the screenshot shortcut is judged as
//      before, and `CaptureShortcutPolicy` scores it raw;
//    · **exactly ⌃ and Space**, Caps Lock aside — not ⌃⇧Space, ⌃⌥Space,
//      ⌃⌘Space or ⌥Space: no other Space chord;
//    · for rule 1, **only the slip that drops ⌃, and only while that slip
//      types a plain space** — a layout that cannot be read, or one where
//      Space types something else, is judged as before, and the chord's own
//      effect (inert on every layout this was measured on) is never waived;
//    · for rule 4, the refusal becomes a note in Settings and in onboarding
//      (`notes`), with a button to System Settings › Keyboard — Glint changes
//      no system setting, and reads none but KeyboardShortcuts' own list
//      (D13).
//
//  A pure value, like the rules it bends (ARCHITECTURE §2.1 rule 3), so the
//  tests — and the mutation tests that hold the exception narrow — say
//  exactly what it covers.

import AppKit
import Carbon.HIToolbox
import GlintCore

public enum ControlSpace {
    /// ⌃Space as the rules see it.
    public static let chord = ChordInput(carbonKeyCode: kVK_Space, modifiers: [.control])

    /// Whether `chord`, recorded or stored as `role`, is the one the
    /// exception is for: the invoke chord, exactly ⌃ and Space.
    public static func isExempt(_ chord: ChordInput, as role: GlintChord) -> Bool {
        role == .invoke && chord.isSameChord(as: Self.chord)
    }

    /// The slip the owner accepted: no chord modifier left — ⌃ missed — and a
    /// plain space typed.
    static func isAcceptedSlip(_ slip: ShortcutSlip) -> Bool {
        slip.modifiers.isDisjoint(with: ChordInput.chordModifiers) && slip.effect == .types(" ")
    }

    /// `risk` with the accepted slip taken out, for the exempt chord alone;
    /// any other chord's score is returned unchanged.
    public static func accepted(_ risk: ShortcutRisk, of chord: ChordInput, as role: GlintChord) -> ShortcutRisk {
        guard isExempt(chord, as: role) else { return risk }
        return ShortcutRisk(fallThrough: risk.fallThrough, slips: risk.slips.filter { !isAcceptedSlip($0) })
    }

    // MARK: - What is said about it (decision 254)

    /// The editors where ⌃Space is code completion, each found installed by
    /// bundle id through Launch Services in App, as the Claude app and the
    /// JetBrains IDEs are (`DoubleTapRules`). VS Code's and Xcode's ids were
    /// read from the apps installed on the owner's Mac, 2026-11-12; the
    /// JetBrains ids are `DoubleTapRules.jetBrainsBundleIDs`.
    public static let editors: [(name: String, bundleIDs: Set<String>)] = [
        ("VS Code", ["com.microsoft.VSCode"]),
        ("JetBrains IDEs", DoubleTapRules.jetBrainsBundleIDs),
        ("Xcode", ["com.apple.dt.Xcode"]),
    ]

    /// Every bundle id `editors` names: what App looks up.
    public static var editorBundleIDs: Set<String> {
        editors.reduce(into: Set<String>()) { $0.formUnion($1.bundleIDs) }
    }

    /// What Settings › General and onboarding's Shortcut & spark say about
    /// the invoke chord in force. For ⌃Space: that macOS's input-source
    /// shortcut may take it, while macOS lists it and no press of it has
    /// reached Glint (with `Open Keyboard Settings`); the installed editors it
    /// is code completion in; and the slip, always. For any other chord, as
    /// before D251: that macOS may take it too, or nothing. A press that
    /// arrived says more than macOS's list: macOS 27.2.1 lets ⌃Space through
    /// with its shortcut on (DESIGN decision 280), so the warning goes once
    /// one has.
    ///
    /// - Parameters:
    ///   - shadowedBySystem: Carbon holds the chord and macOS has an enabled
    ///     shortcut on it too (`HotkeyController.isShadowedBySystem`).
    ///   - seenWorking: a press of the chord has reached Glint.
    public static func notes(invokeChord: ChordInput?, shadowedBySystem: Bool, seenWorking: Bool,
                             installedApps: Set<String>) -> [ShortcutNotice]
    {
        guard let invokeChord else { return [] }
        let mayBeTaken = shadowedBySystem && !seenWorking
        guard isExempt(invokeChord, as: .invoke) else { return mayBeTaken ? [.shadowedBySystem] : [] }
        var notes: [ShortcutNotice] = []
        if mayBeTaken { notes.append(.inputSourceShortcut) }
        let names = editors.filter { !$0.bundleIDs.isDisjoint(with: installedApps) }.map(\.name)
        if !names.isEmpty { notes.append(.codeCompletion(names: names)) }
        notes.append(.controlSpaceSlip)
        return notes
    }

    /// System Settings › Keyboard, where `Keyboard Shortcuts…` › Input
    /// Sources holds macOS's ⌃Space. The pane's legacy id: the Keyboard
    /// settings extension declares it as its `legacyBundleIdentifier`, with
    /// `allowsXAppleSystemPreferencesURLScheme`, in its Info.plist (read on
    /// macOS 15.7.7, 2026-11-12) — the form Glint's other System Settings
    /// links already use. macOS 14 and 26 are OWNER-CHECKS 532.
    public static let keyboardSettingsURL = "x-apple.systempreferences:com.apple.preference.keyboard"
}
