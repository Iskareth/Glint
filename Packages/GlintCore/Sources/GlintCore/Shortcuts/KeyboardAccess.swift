//  KeyboardAccess.swift — a chord is a keyboard way in only once a press of
//  it has reached Glint (owner, 2026-11-16; DESIGN decisions 280 and 281,
//  PLAN §10).
//
//  Two measurements with the same conditions — one keyboard layout (Swedish
//  – Pro), macOS's "Select the previous input source" on at ⌃Space
//  (`com.apple.symbolichotkeys` key 60, on by default), and KeyboardShortcuts'
//  `isTakenBySystem` true for ⌃Space:
//
//    · the owner's Intel Mac on macOS 15.7, 2026-11-12: ⌃Space never reached
//      Glint, though Carbon held the registration — and the one-time move
//      had turned his double tap off, leaving no keyboard way in, against
//      DESIGN 142's rule;
//    · his M1 Pro on macOS 27.2.1, 2026-11-16: ⌃Space reached Glint and
//      opened it, with no setting changed.
//
//  So `isTakenBySystem` predicts nothing about whether a press arrives — a
//  lying input for this decision (CLAUDE.md pattern 1) — and only a press
//  that arrives is evidence. The rule every surface asks — the ways in a
//  change would leave (`InvocationRules` [Access]), the move
//  (`InvokeDefaultMigration`), what a launch clear puts back, the double tap
//  that stands in until then (`StandInTap`), and the way in a sentence names
//  — is this one: a double tap is a keyboard way in; a chord is one only once
//  Glint has received a press of it (`PreferenceStore.recordChordSeenWorking`,
//  called by the hot key's own handler, the step's practice included).
//  `isTakenBySystem` decides only whether setup offers to free ⌃Space
//  (`GeneralState.updateControlSpaceAsk` [UI]). Glint changes no system
//  setting, reads no other app's preferences and calls no private API.
//
//  It lives here, not in GlintAccess, because GlintUI asks it too and cannot
//  import GlintAccess (ARCHITECTURE §2.1 rule 4).

/// The invoke chord, as a way in.
public enum InvokeChordState: Sendable, Equatable, CaseIterable {
    /// No invoke chord is stored.
    case none
    /// A chord is stored, and no press of it has reached Glint yet.
    case unproven
    /// A chord is stored, and a press of it has reached Glint.
    case working

    /// - Parameters:
    ///   - stored: KeyboardShortcuts holds an invoke chord.
    ///   - seenWorking: a press of that chord has reached Glint
    ///     (`PreferenceStore.isChordSeenWorking`).
    public init(stored: Bool, seenWorking: Bool) {
        self = stored ? (seenWorking ? .working : .unproven) : .none
    }
}

public enum KeyboardAccess {
    /// Whether Glint has a keyboard way in: a double tap, or a chord a press
    /// of which has reached it. The spark is not one, and a menu item opens
    /// no prompt.
    public static func hasKeyboardWayIn(doubleTap: DoubleTapModifier?, chord: InvokeChordState) -> Bool {
        doubleTap != nil || chord == .working
    }

    /// The double tap Glint turns on while the invoke chord has not reached it
    /// (`StandInTap`), and the one a launch clear puts back when it cannot put
    /// back ⌃Space (decision 255): ⌃, the owner's choice of 2026-11-16 — he
    /// rejected ⇧⇧ on 2026-11-12.
    public static let fallbackTap: DoubleTapModifier = .control

    /// How a chord is remembered as seen working: its Carbon key code and
    /// modifiers, so another chord recorded in its place starts unproven.
    /// Configuration, never anything typed.
    public static func chordID(carbonKeyCode: Int, carbonModifiers: Int) -> String {
        "\(carbonKeyCode):\(carbonModifiers)"
    }

    /// The keyboard way in a sentence names now: the chord once it has
    /// reached Glint; before that the double tap, with the chord to try; the
    /// tap alone; or — with no tap at all — the chord, the only key there is.
    ///
    /// - Parameter chord: the invoke chord's keys, nil when none is stored.
    public static func wayInNow(chord: ChordLabel?, chordWorking: Bool,
                                doubleTap: DoubleTapModifier?) -> KeyboardWayIn?
    {
        switch (chord, doubleTap) {
        case let (chord?, _) where chordWorking: .chord(chord)
        case let (chord?, tap?): .doubleTapTryingChord(tap, chord)
        case let (nil, tap?): .doubleTap(tap)
        case let (chord?, nil): .chord(chord)
        case (nil, nil): nil
        }
    }

    /// Whether the hot key is registered again: macOS had an enabled shortcut
    /// on the chord at an earlier check and has none now (decision 281) —
    /// insurance only, since that list does not say who gets the press.
    /// Carbon kept its registration all along; writing it back through
    /// KeyboardShortcuts' front door is what the repair of a lost
    /// registration already does.
    public static func registersAgain(heldBefore: Bool, heldNow: Bool) -> Bool {
        heldBefore && !heldNow
    }
}
