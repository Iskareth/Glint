//  ModeRouting.swift — which of the four modes a popover opens in (PLAN §3.3),
//  as a value fed with what `open()` really holds.
//
//  M4 decided this inline in `Coordinator`, from the selection and whether the
//  focused element was editable. That got one case wrong (F2 of the M5 plan):
//  a spark click whose explicit read came back empty — the passive read ran out
//  of its 80 ms budget, or the app dropped the selection by the time of the
//  click — opened **Compose** whenever the field was editable. The user had a
//  selection on screen, saw a spark over it and clicked it; Compose's ⏎ then
//  inserts "at the caret", which in an editable field with a live selection is
//  over that selection. It also said "No text selected", which was false, and
//  the notice that says what really happened, `Couldn't read the selection`,
//  was unreachable.
//
//  **This never reads `target.trigger`.** Every spark click is promoted to
//  `.explicit` before `open()` runs (`SelectionTarget.promotedToExplicit()`,
//  `Coordinator.sparkClicked`), so a rule keyed on `.gesture` would be a branch
//  production never takes — a correct helper fed a lying input (CLAUDE.md
//  pattern 1). How the popover was asked for is `InvocationSource`, which the
//  caller derives from the path it is on, not from a field the path rewrites.

import Foundation
import GlintCore

/// How the user asked for this popover.
public enum InvocationSource: String, Sendable, Equatable, CaseIterable {
    /// A click on the spark: the user pointed at a selection Glint showed a
    /// spark for.
    case sparkClick
    /// The invoke shortcut: the user may have a selection, a caret, or nothing.
    case hotkey
}

/// Why a popover opened in Ask with no selected text. Each one is a line in
/// the popover (DESIGN §9.4): Coordinator maps it to its `NoticeKind` [UI].
public enum EmptyReason: String, Sendable, Equatable, CaseIterable {
    /// The user pointed at a selection and the read did not get its text:
    /// `Couldn't read the selection — asking without it.`
    case unreadable
    /// Nothing was selected: `No text selected — asking without context.`
    case noSelection
}

/// PLAN §3.3: the mode is the selection's editability plus whether there is a
/// selection at all — and, since M5, how the popover was asked for.
public enum ModeRouting {
    /// - text in an editable element → Edit; text elsewhere → Read;
    /// - a **spark click** with no text → Ask with `.unreadable`, **never**
    ///   Compose: a spark is only ever shown over a selection, so an empty
    ///   read there is a read that failed, not a caret;
    /// - the **hotkey** with no text and an editable focused element →
    ///   Compose;
    /// - otherwise → Ask with `.noSelection`.
    ///
    /// `target` is taken so the routing sees everything `open()` holds; it is
    /// deliberately not consulted (see the file comment).
    public static func decide(
        source: InvocationSource,
        target: SelectionTarget,
        selection: Selection,
        editableFocus: Bool
    ) -> (mode: Mode, empty: EmptyReason?) {
        if selection.hasText {
            return (selection.isEditable ? .edit : .read, nil)
        }
        switch source {
        case .sparkClick:
            return (.ask, .unreadable)
        case .hotkey:
            return editableFocus ? (.compose, nil) : (.ask, .noSelection)
        }
    }
}
