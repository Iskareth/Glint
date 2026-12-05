//  HotkeyCheck.swift — when the hot key's check may probe Carbon, and when it
//  keeps the last verdict (M6a; the review's finding 9).
//
//  `HotkeyController.verify` [App] asks Carbon whether Glint holds its chord
//  and repairs a registration that went missing. Two states turn every hot
//  key off on purpose, and in either a probe answers `.free` truthfully and
//  uselessly — and a repair would fight the library for the registration:
//
//  · **a menu is tracking** — KeyboardShortcuts pauses its hot keys until
//    the menu closes;
//  · **a shortcut recorder may be recording** — Glint's recorder sets
//    `KeyboardShortcuts.isEnabled` to false while it records (D14), and the
//    only outward sign is the companion window being key.
//
//  The second is an over-approximation, and one caller knows better: the
//  recorder's own `.stored` outcome. Its `commit` ends the recording — the
//  hot keys back on — before it tells the section, so the check straight
//  after may probe though the window is still key. Skipped there, General
//  kept saying `Glint isn't receiving this shortcut` under the chord Carbon
//  had just taken, and the menu kept its dot, until the window lost focus.
//  A menu tracking is never waived: a recording's end says nothing about it.

public enum HotkeyCheck {
    /// Why a check keeps the last verdict instead of probing.
    public enum Skip: Equatable, Sendable {
        case menuTracking
        case recorderMayBeActive

        /// For the check's log line.
        public var cause: String {
            switch self {
            case .menuTracking: "a menu is tracking"
            case .recorderMayBeActive: "the recorder may be active"
            }
        }
    }

    /// Nil to probe now.
    /// - Parameter recordingEnded: the caller knows a recording has just
    ///   ended and given the hot keys back — the recorder's `.stored` alone.
    public static func skip(menuIsTracking: Bool, recorderMayBeActive: Bool, recordingEnded: Bool) -> Skip? {
        if menuIsTracking { return .menuTracking }
        if recorderMayBeActive, !recordingEnded { return .recorderMayBeActive }
        return nil
    }
}
