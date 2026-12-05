//  InvokeDefaultMigration.swift — the one-time move to ⌃Space (owner,
//  2026-11-12; DESIGN decisions 251 and 252, and 280 for a ⌃Space no press of
//  which has reached Glint yet).
//
//  ⌃Space is the way into Glint now, and the double tap is off by default.
//  A new Mac reads both defaults with nothing stored. A Mac that ran the old
//  default stores the double tap it was given — the owner's stores
//  `invoke.doubleTap = shift` and no chord — and decision 246 says a stored
//  choice is never overwritten. The owner overrode that once, for this: on
//  the first launch of this build, behind its own flag
//  (`invokeDefaultMigrated`),
//
//    · a Mac with **no invoke chord stored** gets ⌃Space stored, and a stored
//      double tap of **⇧** — the old default — gives way. Any other tap it
//      chose stays on beside ⌃Space;
//    · a Mac with a chord of its own keeps it, and its tap, untouched.
//
//  DESIGN 142's rule binds the move: Glint is never left with no keyboard way
//  in (`KeyboardAccess`). ⌃Space just stored has not reached Glint — whether
//  macOS lets it through cannot be read beforehand (macOS 15.7 took every
//  press, macOS 27.2.1 let them through) — so the old default's ⇧, stored or
//  absent, gives way to the double tap of ⌃, marked as Glint's until the first
//  ⌃Space press arrives (`StandInTap`, owner, 2026-11-16). Only a ⌃Space
//  already seen working turns ⇧ off outright. A ⌃Space that could not be
//  stored leaves ⇧ on — and gives a Mac that stored no tap, on the old default
//  ⇧, an explicit ⇧ — and the move is tried again at the next launch rather
//  than marked done. A ⌃Space the launch clear refuses afterwards is D41's to
//  put right (`InvocationRules.restoreAfterLaunchClear`).
//
//  The chord itself is KeyboardShortcuts', which this module cannot write:
//  `PreferenceStore.migrateInvokeDefaultOnce` is handed a closure that stores
//  it and says whether it did, and ⌃Space's id to ask whether it has been
//  seen working (`ShortcutSettings.launch` [App]).

public enum InvokeDefaultMigration {
    /// What happens to the stored double tap.
    public enum TapChange: Sendable, Equatable {
        case keep
        /// ⇧, the old default, beside ⌃Space now stored.
        case turnOff
        /// No tap stored — ⇧ on the old default — and ⌃Space could not be
        /// stored: ⇧ is written, so the new default (off) cannot take the
        /// only keyboard way in.
        case turnOnShift
        /// ⌃Space is stored but no press of it has reached Glint, and the old
        /// default's ⇧ — stored or absent — was the tap: the double tap of ⌃
        /// in its place, marked as Glint's (`StandInTap`), until a ⌃Space
        /// press arrives.
        case standInTap
    }

    /// What the move did, for the launch's log line.
    public enum Outcome: Sendable, Equatable {
        /// It ran on an earlier launch: nothing was looked at.
        case alreadyRun
        /// A chord of the user's own is stored: kept, with the tap.
        case chordKept
        /// ⌃Space was stored, and ⇧ turned off when it was the stored tap.
        case defaultChordStored(tapTurnedOff: Bool)
        /// ⌃Space was stored, and the double tap of ⌃ stands in for it, in
        /// place of the old default's ⇧, until a ⌃Space press reaches Glint
        /// (decision 280).
        case defaultChordStoredWithStandIn
        /// ⌃Space could not be stored: nothing was turned off, and the move
        /// runs again at the next launch.
        case defaultChordNotStored
    }

    /// The stored double tap's raw value — `shift`, `off`, absent (nil) —
    /// and ⌃Space as the move left it: stored or not, and seen working or
    /// not.
    public static func tapChange(storedDoubleTap: String?, defaultChord: InvokeChordState) -> TapChange {
        // ⇧ on the old build: stored, or absent, which read as ⇧ there.
        let oldDefault = storedDoubleTap == nil || storedDoubleTap == DoubleTapModifier.shift.rawValue
        guard oldDefault else { return .keep }
        if KeyboardAccess.hasKeyboardWayIn(doubleTap: nil, chord: defaultChord) {
            // ⌃Space alone opens Glint: ⇧ goes. Absent already reads as the
            // new default, off.
            return storedDoubleTap == nil ? .keep : .turnOff
        }
        if defaultChord == .unproven { return .standInTap }
        return storedDoubleTap == nil ? .turnOnShift : .keep
    }
}
