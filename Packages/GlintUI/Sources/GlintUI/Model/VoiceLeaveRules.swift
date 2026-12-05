//  VoiceLeaveRules.swift — when leaving a voice's editor asks first, and what
//  it asks (M6a, D27, D32; DESIGN decision 98).
//
//  The guide may be long hand-written text, so unsaved changes are never
//  dropped without asking. Since M6a the editor lives in Settings › Skills and
//  in onboarding's Your skills, inside the companion window, and there are
//  four ways to leave it: another pane or step, closing the window, the
//  pane's own `‹ Voices`, and another choice made over it (another voice,
//  New, the importer — onboarding's two buttons). All four ask the one rule
//  here, and the question is asked inside the window with K1's
//  `CompanionConfirmation`, never an `NSAlert`:
//
//    · the window's own departures — a pane switch, a step change, the close
//      button — through `CompanionSection.confirmationBeforeLeaving` (App's
//      `LibrarySettings` returns `LibraryState.confirmationBeforeLeaving()`);
//    · the pane's — `‹ Voices` and the step's choices — through
//      `VoicesWindowState.choose`, whose waiting choice `LibraryState`
//      asks about over the pane.
//
//  Moving a voice to the Trash is asked the same way, every time, with
//  M5's strings (`removal(name:)`).

import Foundation

public enum VoiceLeaveRules {
    /// What leaving an editor holding `name` asks, or nil to leave quietly:
    /// `Discard your changes to '{name}'?` with `Keep editing` — the primary
    /// answer, which ⏎ and Esc give — and `Discard`. An editor with nothing
    /// unsaved asks nothing.
    public static func confirmation(isDirty: Bool, name: String) -> LeaveConfirmation? {
        guard isDirty else { return nil }
        return LeaveConfirmation(sentence: Copy.Voices.discardTitle(name),
                                 keepTitle: Copy.Voices.keepEditing,
                                 discardTitle: Copy.Voices.discard)
    }

    /// `Remove`'s question, asked every time: `Move '{name}' to the Trash?
    /// Glint stops using it. You can put it back from the Trash.` — `Cancel`,
    /// the primary answer that a stray ⏎ or Esc gives, and `Move to Trash`.
    public static func removal(name: String) -> LeaveConfirmation {
        LeaveConfirmation(sentence: Copy.Voices.removeTitle(name) + " " + Copy.Voices.removeDetail,
                          keepTitle: Copy.Voices.cancel,
                          discardTitle: Copy.Voices.removeConfirm)
    }
}
