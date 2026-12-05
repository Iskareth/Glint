//  ActionAvailability.swift — which actions a popover offers as chips (M5
//  lane A1, DESIGN decision L9).
//
//  An action is offered in the modes it lists, in the file's order. One more
//  rule: an action whose template uses `{context}` — M5's `Continue
//  writing` — is never offered. `{context}` named the text around the
//  selection or caret, and from M10a (D1, THREAT-MODEL T12) no document text
//  beyond the selection is read or sent: offered, the action would ask the
//  model to continue text it was never sent. The chips themselves are hidden
//  from M10a (PLAN §3.4), their code kept.

import Foundation

public enum ActionAvailability {
    /// Whether `action` is a chip in `mode`: one of its modes, and no
    /// `{context}` (D1).
    public static func offers(_ action: Action, in mode: Mode) -> Bool {
        action.modes.contains(mode) && !action.template.usesContext
    }

    /// The actions offered in `mode`, in the order given.
    public static func offered(_ actions: [Action], in mode: Mode) -> [Action] {
        actions.filter { offers($0, in: mode) }
    }
}
