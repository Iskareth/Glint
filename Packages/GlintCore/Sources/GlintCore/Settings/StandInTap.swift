//  StandInTap.swift — the double tap of ⌃ opens Glint until a press of the
//  invoke chord has reached it, and only until then (owner, 2026-11-16;
//  DESIGN decision 280, PLAN §10).
//
//  ⌃Space stays the default. Whether macOS lets its press through cannot be
//  read beforehand — on macOS 15.7 it took every press, on macOS 27.2.1 it
//  let them through, with the same setting on both (`KeyboardAccess`) — so a
//  double tap of ⌃ opens Glint until a ⌃Space press has arrived, or for good
//  if the user says no. Glint never leaves the user without a shortcut that
//  works.
//
//  The tap is a stored choice like any other (`invoke.doubleTap`), so Glint
//  remembers **why** it is on, beside it (`invoke.standInTap`):
//
//    · `glint` — Glint turned the tap of ⌃ on because the chord had not yet
//      reached it. The first press that does turns it off — but only while it
//      is still ⌃: a tap the user changed is theirs;
//    · `user` — the user changed the tap while the chord was unproven:
//      theirs, and Glint never turns it on or off on the chord's account;
//    · `declined` — the user said no, keep macOS's shortcut: the tap stays for
//      good, and setup stops asking;
//    · absent — none of these.
//
//  Once the chord has reached Glint every mark is dropped. A chord removed
//  (none stored) changes nothing — the tap is then the one keyboard way in.
//
//  Applied at launch, whenever the hot key's state changes, on the chord's
//  first press, and on the user's own changes (`PreferenceStore`); App only
//  runs it (`ShortcutSettings` [App], CLAUDE.md pattern 2).

/// Why the double tap is on while the invoke chord has not reached Glint.
public enum StandInTapMark: String, Sendable, CaseIterable {
    case glint, user, declined
}

public enum StandInTap {
    /// The stored tap and its mark, as one value.
    public struct State: Sendable, Equatable {
        public var doubleTap: DoubleTapModifier?
        public var mark: StandInTapMark?

        public init(doubleTap: DoubleTapModifier?, mark: StandInTapMark?) {
            self.doubleTap = doubleTap
            self.mark = mark
        }
    }

    /// What the tap and its mark become, with the invoke chord as it is now.
    public static func step(chord: InvokeChordState, _ state: State) -> State {
        switch chord {
        case .unproven:
            // No keyboard way in, and the user has not chosen that: the tap
            // of ⌃, marked as Glint's.
            guard !KeyboardAccess.hasKeyboardWayIn(doubleTap: state.doubleTap, chord: chord),
                  state.mark != .user, state.mark != .declined
            else { return state }
            return State(doubleTap: KeyboardAccess.fallbackTap, mark: .glint)
        case .working:
            // A press has arrived: Glint's own tap goes, while it is still
            // ⌃; every mark goes.
            guard let mark = state.mark else { return state }
            let ownTap = mark == .glint && state.doubleTap == KeyboardAccess.fallbackTap
            return State(doubleTap: ownTap ? nil : state.doubleTap, mark: nil)
        case .none:
            return state
        }
    }

    /// The mark after the user changes the tap themselves — the picker, or a
    /// double tap recorded in the recorder. While the chord is unproven the
    /// tap is theirs from now on (a `declined` stays declined); otherwise
    /// there is nothing to remember.
    public static func markAfterUserChoice(chord: InvokeChordState, mark: StandInTapMark?) -> StandInTapMark? {
        guard chord == .unproven else { return nil }
        return mark == .declined ? .declined : .user
    }

    /// The user's no — keep macOS's shortcut: the tap stays for good, ⌃ if
    /// none is on, and setup stops asking.
    public static func decline(_ state: State) -> State {
        State(doubleTap: state.doubleTap ?? KeyboardAccess.fallbackTap, mark: .declined)
    }
}
