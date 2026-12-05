//  Coordinator+Act.swift — where the popover reaches act mode (M8 lane C;
//  the design's §0, DESIGN decisions 190–199).
//
//  Two entries, each handed straight to `ActWiring`, which runs act mode's
//  tested values and decides nothing itself: a chip whose action is bound to
//  a tool, and ⌘⏎ on the Review card. The values turn's run is
//  `Coordinator+Turns`' (`beginActValues`), the only file besides
//  Coordinator.swift that touches turn state; this one names none
//  (`ActWiringGrepTests`). An act conversation begins in `send` (`+Request`),
//  where the field's words are, and its answers are routed straight to
//  `ActWiring` (`+Callbacks`).

import Foundation
import GlintCore
import GlintUI

extension Coordinator {
    /// A chip whose action is bound to a tool (`Action.actBinding`): never a
    /// text turn. The values turn is built from the binding, the selection,
    /// the typed words and the action's own prompt — never the fixed one a
    /// bound action is written with (`PromptBuilder.actValuesRequest`,
    /// `actValuesInstruction`).
    func runActChip(_ action: Action, binding: ActBinding, typed: String) {
        act.begin(action: action, binding: binding, typed: typed)
    }

    /// ⌘⏎ on the Review card, with the key press it came from.
    func commitAct(_ press: ActCommitPress) {
        act.commitPressed(press)
    }

    /// `Ask without Linear` on the Connect card (the owner's decision of
    /// 2026-11-17): the card goes, and its words — exactly as typed — are an
    /// ordinary first turn, as ⏎ on them would have been with nothing to
    /// connect. Never routed again: that would be the card again.
    func askWithoutService() {
        guard let words = act.askWithoutPressed(), !words.isEmpty else { return }
        beginTurn(typedPrompt: words, sentPrompt: words, followUp: false, actionID: nil)
    }

    /// `Use Claude instead` on the off card (acting with ChatGPT, D13): Claude
    /// is selected as the Engine menu selects it — remembered, and the end of
    /// any switch an error row made — and the words go back in the field, so
    /// ⏎ acts with Claude. Nothing is sent; a one-session switch would leave
    /// the route on ChatGPT and draw the same card again.
    func useClaudeInstead() {
        guard let words = act.useClaudePressed() else { return }
        engineChosenInMenu()
        registry.select(.claude)
        session.promptText = words
    }
}
