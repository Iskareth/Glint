//  SessionRules.swift — the decisions `Coordinator` [App] makes about a turn
//  that two engines can run (PLAN §7 M4: "switching engines mid-session").
//
//  With one engine every turn of a popover session went to the same place,
//  and "the engine" meant the selected one. With two, a session's turns can
//  run on an engine other than the selected one — a follow-up goes to the
//  engine holding the conversation, whatever the menu now says — and a first
//  turn sent again after a menu switch moves the conversation to the other
//  engine. These rules say what follows from that. They are values here, run
//  by `Coordinator`, because App has no test target (CLAUDE.md, "a correct,
//  tested helper that no caller calls"); `SessionRulesTests` pins each one.

import Foundation
import GlintCore

public enum SessionRules {
    // MARK: - Which engine an error is about

    /// The Error row for a failed turn, labelled with the engine that **ran**
    /// it — `turnEngine`, read as the turn began — and offering the switch to
    /// that engine's other only when that one reports ready (DESIGN §9.4,
    /// decision 58). Labelling with the selected engine said "Claude engine
    /// needs attention" about a ChatGPT turn after a menu switch, and offered
    /// "Use Claude instead" while Claude was the engine to get away from.
    /// `selected` names the engine only when no turn has begun.
    ///
    /// For a model that cannot read images (DESIGN decision L12) the row
    /// also turns on the failed turn: `failedTurn` says whether the
    /// screenshot was the whole question (`screenshotWasTheQuestion`), when
    /// `Send without screenshot` would have nothing to send; and
    /// `otherEngineReadsImages` — whether the model the other engine would
    /// run that turn on reads images — joins its readiness, because a switch
    /// to a model that cannot read the image either fails the same way and
    /// offers the way back. Every other kind ignores both.
    ///
    /// `offersOtherEngine` is Settings › AI's `When one AI can't answer, offer
    /// the other` (M6a, D25, LD7). Off, the row never offers the switch,
    /// whatever the other engine's status — it says `Open setup` where it
    /// would have said `Use ChatGPT instead`.
    public static func errorSituation(
        for error: EngineError,
        turnEngine: EngineID?,
        selected: EngineID,
        statuses: [EngineID: EngineStatus],
        failedTurn: TurnInputs? = nil,
        otherEngineReadsImages: Bool = true,
        offersOtherEngine: Bool = true,
        canCheckForUpdates: Bool = false
    ) -> ErrorSituation {
        let engine = turnEngine ?? selected
        let statusReady = if case .ready = statuses[engine.other] { offersOtherEngine } else { false }
        let isImageRefusal = error.kind == .imagesUnsupported
        let otherReady = statusReady && (!isImageRefusal || otherEngineReadsImages)
        return .engine(kind: error.kind, engine: engine, otherEngineReady: otherReady,
                       providerMessage: error.message,
                       screenshotWasTheQuestion: failedTurn.map(screenshotWasTheQuestion) ?? false,
                       canCheckForUpdates: canCheckForUpdates)
    }

    /// The turn sent a screenshot and nothing else to ask: no words typed and
    /// no action's instruction, so there is no turn to send without it
    /// (`ErrorAction.turnWithoutScreenshot`).
    public static func screenshotWasTheQuestion(_ turn: TurnInputs) -> Bool {
        !turn.images.isEmpty && ErrorAction.turnWithoutScreenshot(turn) == nil
    }

    /// Whether a failed turn's row waits — briefly — for a fresh status of
    /// the other engine before it is shown: exactly when the row can offer
    /// the switch, the one thing on it that turns on that status. Launch and
    /// activation check only the selected engine (`EngineChoice
    /// .routineStatusChecks`), so without this the other's status is unknown
    /// and the row says `Open setup` where `Use ChatGPT instead` belongs.
    /// Read off `Copy` rather than listed again, so the two cannot drift —
    /// with the failed turn's `screenshotWasTheQuestion`, which turns the
    /// image row into one that can offer the switch.
    public static func checksOtherEngineFirst(_ kind: EngineError.Kind, screenshotWasTheQuestion: Bool = false) -> Bool {
        let engine = EngineID.allCases.first ?? .claude
        let row = Copy.error(.engine(kind: kind, engine: engine, otherEngineReady: true, providerMessage: nil,
                                     screenshotWasTheQuestion: screenshotWasTheQuestion))
        return row.action == .useOtherEngine(engine.other)
    }

    // MARK: - What a failed turn leaves behind

    /// These end the conversation with the process: there is nothing left
    /// for a follow-up to continue, so the next one starts over.
    public static func endsConversation(_ kind: EngineError.Kind) -> Bool {
        switch kind {
        case .processDied, .invariantFailed, .protocolDrift, .cliChanged, .toolInAnswer, .managed: true
        default: false
        }
    }

    /// Whether the text a failed turn streamed is thrown away rather than
    /// kept under the error row. Only for a refusal: an engine that finds a
    /// tool, an approval request or MCP activity mid-turn ends the turn as
    /// `.invariantFailed` **after** text may already have streamed — Codex's
    /// checks run before `turn/start`, so its deltas are not held back the way
    /// Claude's are until `init` passes (THREAT-MODEL T19, ENGINES §4.8). That
    /// text came from a turn that was refused; it is never applied, copied or
    /// followed up on. So is a turn on a CLI that changed in a way this Glint
    /// does not know (`.cliChanged`, 2026-11-17): what streamed before Glint
    /// stopped reading it came from a protocol it no longer understood.
    /// So is a turn in which the CLI used a tool (`.toolInAnswer`,
    /// 2026-11-26): it is a safety stop whatever words it shows. So is a
    /// turn Codex's managed policy stopped (`.managed`, 2026-11-29): raised
    /// before any text at the pre-flight, but mid-turn when a
    /// `configWarning`'s re-read finds an MDM or enterprise layer. Every
    /// other failure keeps what arrived.
    public static func discardsStreamedText(_ kind: EngineError.Kind) -> Bool {
        kind == .invariantFailed || kind == .cliChanged || kind == .toolInAnswer || kind == .managed
    }

    /// What a failed turn's own error says, which is what the popover and
    /// the run ask (`Coordinator.failOnScreen`, `TurnRunLifecycle`): the kind
    /// above, **or a refusal of any kind** (`EngineError.isRefusal`). Words
    /// do not decide what is kept: on a Claude Code older than every version
    /// this build was verified on, a safety refusal reads "How to update"
    /// (`.protocolDrift`), the kind a turn that merely failed keeps its text
    /// under (the 2026-11-29 fix round's WORDS-OLDER).
    public static func discardsStreamedText(_ error: EngineError) -> Bool {
        error.isRefusal || discardsStreamedText(error.kind)
    }

    // MARK: - Applying

    /// Whether ⏎'s write may run now (PLAN §4.10: nothing is applied without
    /// the key that means it). From a finished answer, and from exactly one
    /// Error: the one whose action is `Paste` — the manual recovery after a
    /// paste Glint could not confirm, where the text is still the answer the
    /// user chose to apply (PLAN §4.7). Any other Error carrying text — a
    /// stream that died, a turn that was refused — is not an answer the user
    /// accepted, and no route may write it into their document.
    ///
    /// `resultIsApplicable` is false for a recalled answer that did not
    /// finish — stopped by sleep, a dead process, a timeout (M5, DESIGN
    /// decision L4): it is shown in Result so it can be read and copied, and
    /// never written into a document as if it were whole.
    public static func mayApply(
        state: PopoverState,
        errorAction: ErrorAction?,
        hasResultText: Bool,
        resultIsApplicable: Bool
    ) -> Bool {
        guard hasResultText, resultIsApplicable else { return false }
        switch state {
        case .result: return true
        case .error: return errorAction == .paste
        // The Review card has no answer to apply (M8).
        case .prompt, .streaming, .engineMissing, .notice, .act: return false
        }
    }

    // MARK: - A conversation that moves

    /// The engine whose conversation must be ended before a turn begins:
    /// the one the session's previous turn ran on, when a first turn is about
    /// to go to another — a menu switch and then ⌘R, which goes to the engine
    /// now selected. The session ending ends only the engine of the last turn
    /// (`Coordinator.endSessionAndIdle`), so without this the earlier engine
    /// kept the conversation — the user's selection in its context — into the
    /// next popover session, the leak G7 exists to prevent. `nil` for a
    /// follow-up, which continues on the engine that already holds the
    /// conversation, and when the engine does not change.
    public static func engineToEnd(
        previousTurn: EngineID?,
        nextTurn: EngineID,
        continuesConversation: Bool
    ) -> EngineID? {
        guard !continuesConversation, let previousTurn, previousTurn != nextTurn else { return nil }
        return previousTurn
    }
}

extension SessionRules {
    // MARK: - "Use ChatGPT instead", for one session

    /// The engine a popover session's first turns go to once the user has
    /// taken the switch an error row offered — `nil` only when that is the
    /// engine the next first turn would use anyway.
    ///
    /// `wouldUse` is that engine: the one the failed turn ran on. Until M5 it
    /// was the selected engine, which was the same thing; with an action
    /// pinned to an engine (lane A1) it is not. On a chip pinned to ChatGPT
    /// with Claude selected, `Use Claude instead` compared Claude with the
    /// selected Claude, found no switch, and the pin sent the turn straight
    /// back to ChatGPT (review finding F7). Compared with the engine the turn
    /// would use, the user's explicit switch sticks.
    ///
    /// For that session only: "The switch is per-session unless the user
    /// changes the setting" (ARCHITECTURE §3.6). The selection is the
    /// user's; a usage limit is the provider's, and it resets. Moving the
    /// selection for it wrote `engine.selected`, retired the selected
    /// engine's warm process and sent every later popover — and every later
    /// launch — to the engine taken once as a fallback. `Coordinator` keeps
    /// the value for the session and drops it when the session ends or the
    /// user picks an engine in the menu, which is changing the setting.
    public static func fallback(to engine: EngineID, wouldUse: EngineID) -> EngineID? {
        engine == wouldUse ? nil : engine
    }

    /// The switch an error row's `Use … instead` makes: compared with the
    /// engine the failed turn ran on — `lastTurn`'s route — and with the
    /// selected engine only when no turn has run. What `Coordinator
    /// .switchEngine` [App] runs, so the comparison is a tested value and
    /// not a call site that could hand over the selected engine again (F7).
    public static func fallback(to engine: EngineID, failedTurn: EngineID?, selected: EngineID) -> EngineID? {
        fallback(to: engine, wouldUse: failedTurn ?? selected)
    }

    /// The engine a first turn goes to: the session's fallback while there
    /// is one, otherwise the selected engine. A follow-up goes to the engine
    /// holding the conversation instead, whatever this says.
    public static func firstTurnEngine(selected: EngineID, fallback: EngineID?) -> EngineID {
        fallback ?? selected
    }
}

extension SessionRules {
    // MARK: - An action pinned to an engine (M5, PLAN §3.4)

    /// The engine a first turn goes to once actions can name one: the
    /// session's fallback, then the action's pin, then the selected engine.
    ///
    /// The user's own `Use Claude instead` outranks the pin for the rest of
    /// the session: it was pressed on the row of a turn the pin sent to an
    /// engine that failed, and a pin that sent the next turn straight back
    /// there would undo the one thing the user asked for (F7). A typed prompt
    /// has no pin and goes where `firstTurnEngine` says.
    public static func firstTurnRoute(pin: EnginePin?, fallback: EngineID?, selected: EngineID) -> EngineID {
        firstTurnEngine(selected: pin?.engine ?? selected, fallback: fallback)
    }

    /// The engine a turn typed into the field now would go to — what What's
    /// sent names and the capture button is offered for (DESIGN decision
    /// L18). Below an answer that is a follow-up, which stays with the engine
    /// holding the conversation — a chip's pinned engine, after a pinned
    /// chip; otherwise a first turn, which no pin routes.
    public static func typedTurnEngine(
        conversation: EngineID?,
        continuesConversation: Bool,
        fallback: EngineID?,
        selected: EngineID
    ) -> EngineID {
        if typedTurnIsFollowUp(conversation: conversation, continuesConversation: continuesConversation),
           let conversation
        {
            return conversation
        }
        return firstTurnRoute(pin: nil, fallback: fallback, selected: selected)
    }

    /// Whether a turn typed into the field now is a follow-up: the field is
    /// below an answer and an engine holds the conversation. Otherwise — the
    /// conversation went with its process — it goes as a first turn over the
    /// same selection. What's sent describes that shape
    /// (`PromptBuilder.manifest(followUp:…)` or `manifest(_:route:)`), and the
    /// route above follows it, so the two cannot disagree.
    public static func typedTurnIsFollowUp(conversation: EngineID?, continuesConversation: Bool) -> Bool {
        continuesConversation && conversation != nil
    }

    /// Whether a turn continues the conversation: one asked as a follow-up,
    /// while an engine still holds the conversation. A follow-up whose
    /// conversation went with its process (`endsConversation`, sleep) is
    /// sent as a first turn over the same selection instead (`Coordinator
    /// .prepareTurn` [App]).
    public static func continuesConversation(followUp: Bool, conversationHeld: Bool) -> Bool {
        followUp && conversationHeld
    }

    /// A turn's step through the book that moves the session's conversation
    /// (`conversationHolder`).
    public enum ConversationHoldEvent: Sendable, Equatable {
        /// The turn is asked for, to go to `engine`.
        case requested(EngineID, continuesConversation: Bool)
        /// The turn is handed over to `engine` (`RunBook.handedOver`);
        /// `onScreen`: it is still the popover's own.
        case handedOver(EngineID, continuesConversation: Bool, onScreen: Bool)
    }

    /// The engine holding the session's conversation after `event`, from
    /// `current`. A first turn's request lets go of the old conversation —
    /// it starts a new one — and only its hand-over gives the new one to its
    /// engine; a follow-up changes nothing, and nor does a run no longer on
    /// screen. Held from the request, App said an engine had a continued
    /// conversation's turns when a first turn that waited behind a
    /// background answer ended by Esc before reaching it, and the next
    /// first turn went without the replay — recorded into that conversation
    /// as if answered from it (the M5 review, finding 6).
    public static func conversationHolder(_ current: EngineID?, after event: ConversationHoldEvent) -> EngineID? {
        switch event {
        case let .requested(_, continues):
            continues ? current : nil
        case let .handedOver(engine, continues, onScreen):
            !continues && onScreen ? engine : current
        }
    }

    /// What's sent for a turn, in the shape it is sent in: a follow-up's —
    /// only the words and any screenshot, into the conversation — when it
    /// continues one, otherwise a first turn's over the selection. The one
    /// rule both lists are built by, the turn's as it goes (`prepareTurn`)
    /// and the error row's (`retryManifest`), so neither can describe a
    /// shape the turn does not have (THREAT-MODEL T12).
    public static func manifest(of inputs: TurnInputs, continuesConversation: Bool, route: TurnRoute) -> SendManifest {
        continuesConversation
            ? PromptBuilder.manifest(followUp: inputs.typedPrompt, images: inputs.images, route: route,
                                     mode: inputs.mode, appName: inputs.context.appName)
            : PromptBuilder.manifest(inputs, route: route)
    }

    /// What's sent on an error row (DESIGN §9.3): the turn that failed, as
    /// `Try again` sends it again — with the skills on now and the memories
    /// still usable now (`inputsForRegenerate`), and as a first turn when the
    /// conversation it continued went with its process — on `route`, the route that turn
    /// takes, resolved as `prepareTurn` resolves it. Until the M5 review
    /// (finding 1) the row kept a failed follow-up's list, `Only what you
    /// type or draw, into the conversation` on the conversation's engine,
    /// while `Try again` sent the selection and the text around it as a
    /// first turn, perhaps to another provider.
    public static func retryManifest(of failed: TurnInputs, failedAsFollowUp: Bool, conversationHeld: Bool,
                                     activeSkills: [Skill], memories: [MemoryRef], route: TurnRoute) -> SendManifest
    {
        manifest(of: inputsForRegenerate(failed, activeSkills: activeSkills, memories: memories),
                 continuesConversation: continuesConversation(followUp: failedAsFollowUp,
                                                              conversationHeld: conversationHeld),
                 route: route)
    }

    /// What ⌘R, `Try again`, an engine switch and `Send without screenshot`
    /// send again: the turn as it was — its instruction, typed prompt,
    /// screenshot and earlier turns — with the skills and the memories
    /// **re-derived at the moment of pressing**, never copied from the turn
    /// (DESIGN decision L7; M9's seam). A skill changed since applies to the
    /// next turn, and a repeated turn is the next turn; a memory forgotten
    /// since, or memory turned off, must not go again (PLAN §3.10).
    ///
    /// `activeSkills` is what is on now; `memories` is what of the turn's
    /// memories may still be sent now — lane M re-checks the tombstones and
    /// that memory is on, at press time; until then every caller passes `[]`,
    /// which is what every turn carried.
    ///
    /// The route is not carried over: the caller asks `firstTurnRoute` again
    /// with the action's pin, so a pinned chip repeats on its pin and a typed
    /// prompt follows a menu switch, which moves the conversation (M4).
    public static func inputsForRegenerate(_ last: TurnInputs, activeSkills: [Skill],
                                           memories: [MemoryRef]) -> TurnInputs
    {
        var inputs = last
        inputs.skills = activeSkills
        inputs.memories = memories
        return inputs
    }

    /// Why a turn may not go for its skills (M9 lane S), or nil. A first
    /// turn carries the skills on, and is refused when they are over the
    /// budget — one edited in another editor and read on Reload — with a
    /// sentence and `Choose skills`; it is never sent with a skill dropped or
    /// cut. A follow-up continues a conversation that already has its system
    /// prompt and carries no skill, so nothing here refuses it. Asked where
    /// every turn is built (`Coordinator.prepareTurn` [App]), the repeats
    /// too: ⌘R and `Try again` carry the skills on at the press.
    ///
    /// `unloadable` names the files of skills on that no longer load
    /// (`SkillSelection.unloadable`): a first turn is refused for the first
    /// of them too, rather than sent without it.
    public static func refusal(of inputs: TurnInputs, continuesConversation: Bool,
                               unloadable: [String] = []) -> ErrorSituation?
    {
        guard !continuesConversation else { return nil }
        if let file = unloadable.first { return .skillNotLoaded(fileName: file) }
        guard let reason = PromptBuilder.skillsRefusal(inputs) else { return nil }
        return .skillsOverBudget(reason)
    }

    /// A turn refused before it was built: the error row, and the words it
    /// would have sent back in the field when the field is empty — what was
    /// typed is never lost to a refusal (a repeat's words go back only into
    /// an empty field, never over a draft).
    @MainActor
    public static func refuse(_ situation: ErrorSituation, keeping words: String, session: SessionModel) {
        session.showError(situation)
        if session.promptText.isEmpty, !words.isEmpty { session.promptText = words }
    }

    /// What ⌘R, `Try again`, the other engine and `Send without screenshot`
    /// may send again: the last turn — or nothing, once the conversation it
    /// went to was forgotten (DESIGN decision 99). Its words, its selection
    /// and every earlier turn a continued conversation replayed belong to
    /// that conversation; sent again they were answered from and recorded
    /// into a new one (the M5 review, findings 0 and 5). The turn after a
    /// Forget is the user's own, typed below the answer.
    public static func replayable(_ last: TurnInputs?, conversationForgotten: Bool) -> TurnInputs? {
        conversationForgotten ? nil : last
    }

    /// The focus once the chip row holds `chipCount` chips — after the chips
    /// on offer changed under the keyboard (M5 had `+ context` take `Continue
    /// writing` away; D1 retired both in M10a). A change leaves the focus
    /// where it was, so a focused chip that is gone gives
    /// the focus to the field: left on a chip that is not there, ⏎ would
    /// press nothing and no chip would show the focus. Any other focus stays.
    public static func focus(_ focus: FocusTarget, keptAmong chipCount: Int) -> FocusTarget {
        if case let .chip(index) = focus, index >= chipCount { return .field }
        return focus
    }
}
