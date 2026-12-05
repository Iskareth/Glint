//  Coordinator+Request.swift — what a turn is: the inputs it is built from,
//  the engine and model it goes to, and the request made of them. It hands a
//  `PreparedTurn` to `run` in Coordinator+Turns.swift and touches no turn
//  state of its own (`AppSplitGrepTests`).
//
//  Every part of a turn that belongs to an M5 lane is read from that lane's
//  holder — the text around the selection, the screenshot, the conversation
//  being continued, the skills, the action behind a chip, and from M9 the
//  memories — so `TurnInputs` is assembled in one place and `PromptBuilder`
//  [Core] turns it into the request and the manifest alike.
//
//  **Routing (M5 lane A1, PLAN §3.4).** A chip runs its action's template,
//  never its title, and an action may name the engine and model it runs on.
//  Which engine: the session's fallback, then the action's pin, then the
//  selected engine (`SessionRules.firstTurnRoute`). Which model: the pin's,
//  only on its own engine (`EngineChoice.requestModel`). Nothing here warms
//  a pinned engine or re-warms the selected one afterwards (DESIGN decision
//  L8, ARCHITECTURE §3.6): a pinned turn is a respawn, measured by the owner.

import AppKit
import Foundation
import GlintAccess
import GlintCore
import GlintEngines
import GlintUI
import os

extension Coordinator {
    // MARK: - Sending

    /// The field's text as a first turn. An empty field still sends when a
    /// screenshot is waiting (DESIGN decision L22): the screenshot is the
    /// question, and the sent-prompt row says `Screenshot of {App}`.
    ///
    /// Words that name a connection and say what to do there are an act
    /// conversation with the connections they name (DESIGN decision 266):
    /// asked here and nowhere else, of the field's own words, so no chip's
    /// template and no selection can route. It asks what the footer asks
    /// (`SessionModel.keyContext`), so the two cannot differ, and a screenshot
    /// waiting keeps it a question: an act would drop it unseen (L22).
    ///
    /// Words that ask to act in a service the account has not connected — or
    /// in a listed one that needs signing in again — get the Connect card (the
    /// owner's decision of 2026-11-17): **nothing is sent**, to any engine.
    ///
    /// `carryingOn` is the Connect card's carry-on (`ActWiring.invoked`): the
    /// same words, sent by an explicit invocation over the same text. It only
    /// ever starts the act or shows the card again — words the user asked to
    /// act with never become a question unasked — so a route that is neither
    /// puts them back in the field.
    func send(_ text: String, carryingOn: Bool = false) {
        let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if session.state == .prompt, mode == .read || mode == .edit, selection?.hasText == true,
           !session.hasUnsentAttachment
        {
            switch ActRoute.decide(typed: prompt, connections: act.routableConnections) {
            case let .act(connections):
                act.beginConversation(typed: prompt, connections: connections)
                return
            case let .notConnected(subject):
                act.showConnectCard(typed: prompt, subject: subject)
                return
            case let .actingOff(engine):
                // Acting with ChatGPT is off (D13): one card, nothing sent.
                act.showOffCard(typed: prompt, engine: engine)
                return
            case .none:
                break
            }
        }
        guard !carryingOn else {
            session.promptText = prompt
            log.notice("a carried-on connect did not route to an act; its words are back in the field")
            return
        }
        guard let sent = sentPrompt(for: prompt) else { return }
        beginTurn(typedPrompt: prompt, sentPrompt: sent, followUp: false, actionID: nil)
    }

    /// A follow-up continues the same conversation through `Engine.followUp`,
    /// with a `FollowUp` only `PromptBuilder` [Core] can build (ARCHITECTURE
    /// §3.1, G8) — words, a screenshot, or both.
    func sendFollowUp(_ text: String) {
        let prompt = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let sent = sentPrompt(for: prompt) else { return }
        beginTurn(typedPrompt: prompt, sentPrompt: sent, followUp: true, actionID: nil)
    }

    /// What the sent-prompt row says, or nil when there is nothing to send.
    private func sentPrompt(for prompt: String) -> String? {
        if !prompt.isEmpty { return prompt }
        guard let image = capture.pendingImages.first else { return nil }
        return Copy.imageOnlySentPrompt(app: image.origin.appName)
    }

    /// A chip runs its action: the template, expanded with fixed references
    /// in place of `{selection}` and `{context}` and the user's language in
    /// place of `{language}` (DESIGN decision L20), goes before the data as
    /// the instruction — never the chip's title (PLAN §3.4). Words typed in
    /// the field are kept and sent as the user's prompt below it (DESIGN §5,
    /// decision 18); the sent-prompt row is the title, with those words.
    func runChip(_ chip: ChipItem, typed: String) {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let action = actions.action(id: chip.id) else {
            // Unreachable: every chip is made from an action this session
            // keeps. Logged rather than sent as its title, which would ask
            // the model something the action never said.
            log.error("chip \(chip.id, privacy: .public) has no action behind it; nothing sent")
            return
        }
        guard actions.isOffered(action) else {
            // A chip whose template names `{context}`: from M10a (D1) no turn
            // carries the text around the selection, so it is never offered.
            // Unreachable while the row is drawn from the same rule; nothing
            // is sent.
            log.error("chip \(chip.id, privacy: .public) is not offered; nothing sent")
            refreshDisclosure()
            return
        }
        // A chip bound to a tool acts, and is never a text turn (M8).
        if let binding = action.actBinding {
            runActChip(action, binding: binding, typed: text)
            return
        }
        let language = ActionLanguage.englishName(preferredLanguages: Locale.preferredLanguages)
        beginTurn(typedPrompt: text, sentPrompt: Copy.Actions.sentPrompt(title: action.title, typed: text),
                  instruction: action.template.expand(title: action.title, language: language),
                  followUp: false, actionID: action.id)
    }

    /// ⌘R repeats the last turn as the same kind of turn. In the same
    /// conversation, so the model sees the answer it is replacing and gives a
    /// different one; a first turn is sent again with its selection.
    func regenerate() {
        guard let lastTurn else { return }
        replay(lastTurn, inputs: lastTurn.inputs, followUp: lastTurn.isFollowUp)
    }

    /// An earlier turn again — ⌘R, `Try again`, the other engine, `Send
    /// without screenshot` — with the skills on now and the memories still
    /// usable now, re-derived at the press (DESIGN decision L7,
    /// `SessionRules.inputsForRegenerate`). The route is chosen again from
    /// the action's pin: a pinned chip repeats on its pin, a typed prompt on
    /// the engine the menu now names (M4's "a menu switch, then ⌘R").
    ///
    /// Never a turn of a forgotten conversation (DESIGN decision 99): the
    /// popover offers no repeat then, and this refuses one all the same
    /// (`SessionRules.replayable`).
    func replay(_ last: LastTurn, inputs: TurnInputs, followUp: Bool) {
        guard let kept = SessionRules.replayable(inputs, conversationForgotten: session.lastTurnForgotten) else {
            log.notice("a turn of a forgotten conversation is not sent again")
            return
        }
        // Memories: what of the turn's is still sendable at the press —
        // memory on, the folder ready, nothing forgotten since (M9).
        let inputs = SessionRules.inputsForRegenerate(kept, activeSkills: voices.activeSkillsSnapshot(),
                                                      memories: memory.stillSendable(kept.memories))
        // The repeat takes the latest exchange's place in the conversation
        // (M10a's exchanges), as it took the answer's before.
        session.repeatingLatest {
            beginTurn(inputs: inputs, sentPrompt: last.sentPrompt, followUp: followUp, actionID: last.actionID)
        }
    }

    /// A new turn from what is on screen now.
    func beginTurn(typedPrompt: String, sentPrompt: String, instruction: ActionInstruction? = nil,
                   followUp: Bool, actionID: String?)
    {
        guard let inputs = makeTurnInputs(typedPrompt: typedPrompt, instruction: instruction) else {
            session.showEngineMissing()
            return
        }
        beginTurn(inputs: inputs, sentPrompt: sentPrompt, followUp: followUp, actionID: actionID)
    }

    /// A turn from inputs already assembled — the last turn again.
    func beginTurn(inputs: TurnInputs, sentPrompt: String, followUp: Bool, actionID: String?) {
        guard let prepared = prepareTurn(inputs: inputs, sentPrompt: sentPrompt, followUp: followUp,
                                         actionID: actionID)
        else { return }
        run(prepared)
    }

    // MARK: - What a turn is made of

    /// Everything one turn is built from, read once — the skills above all,
    /// which are never re-read after an `await` (DESIGN decision L7). `nil`
    /// with no session.
    ///
    /// The memories (M9) are the ones shown, while nothing has been sent —
    /// a first turn's, from what the user sees; a follow-up carries none
    /// (`MemoryRules.firstTurnMemories`).
    func makeTurnInputs(typedPrompt: String, instruction: ActionInstruction?) -> TurnInputs? {
        guard let selection else { return nil }
        // The app's name and the window title, and nothing else of the
        // document (M10a, D1; THREAT-MODEL T12).
        // The app's own hints (Slack formatting, an email's register) ride in
        // the system prompt, which is session-level: a different app means a
        // new system prompt and therefore a `/clear` before the turn
        // (ARCHITECTURE §3.3).
        let hints = access.profiles.profile(forBundleID: selection.bundleID).promptHints
        return TurnInputs(
            mode: mode,
            selection: selection,
            context: PromptBuilder.Context(appName: appName, windowTitle: selection.windowTitle),
            instruction: instruction,
            typedPrompt: typedPrompt,
            images: capture.pendingImages,
            earlier: conversations.earlierForNextTurn(),
            skills: voices.activeSkillsSnapshot(),
            memories: memory.memoriesForFirstTurn(),
            appHints: hints
        )
    }

    /// Where a turn typed into the field now would go: below an answer, the
    /// engine and model holding the conversation — a pinned chip's, after
    /// one; otherwise a first turn, to the session's fallback or the selected
    /// engine, with the user's model there (Engine ▸ Model; Settings › AI
    /// from M6a) or the engine's own default. What's sent names it before
    /// anything is sent (DESIGN decision L18), and the capture button is
    /// offered for its model.
    func prospectiveRoute() -> TurnRoute {
        let engine = SessionRules.typedTurnEngine(conversation: conversationEngine?.id,
                                                  continuesConversation: session.isFollowUpField,
                                                  fallback: fallback, selected: registry.selected)
        if typedTurnIsFollowUp { return conversationRoute(on: engine) }
        return firstTurnRoute(on: engine, pin: nil, actionID: nil)
    }

    /// Whether a turn typed into the field now is a follow-up — below an
    /// answer, with an engine holding the conversation
    /// (`SessionRules.typedTurnIsFollowUp`): what What's sent describes and
    /// the route it names.
    private var typedTurnIsFollowUp: Bool {
        SessionRules.typedTurnIsFollowUp(conversation: conversationEngine?.id,
                                         continuesConversation: session.isFollowUpField)
    }

    /// A first turn's route on `engine`: the model `EngineChoice.requestModel`
    /// gives — an action's pinned model only on its own engine — and whether
    /// that model reads images. A pinned model the engine does not offer is
    /// named in the Inspector.
    private func firstTurnRoute(on engine: EngineID, pin: EnginePin?, actionID: String?) -> TurnRoute {
        let offered = registry.availableModels[engine] ?? []
        let request = EngineChoice.requestModel(pinned: pin?.model, pinEngine: pin?.engine, runningOn: engine,
                                                chosen: registry.model(for: engine), offered: offered)
        if request.pinnedModelUnavailable, let actionID {
            actions.pinnedModelUnavailable(actionID: actionID, on: engine)
            log.notice("""
            action \(actionID, privacy: .public): its model is not offered by \(engine.rawValue, privacy: .public); \
            the engine's default model answers instead
            """)
        }
        return TurnRoute(engine: engine, model: request.model,
                         acceptsImages: EngineChoice.acceptsImages(model: request.model, offered: offered),
                         // The user's effort for the engine (M10a), which its
                         // warm process was spawned with.
                         effort: registry.effort(for: engine))
    }

    /// Whether the model `engine` would run `actionID`'s turn on as a first
    /// turn reads images — where `Use {Other} instead` on an image row sends
    /// the turn, screenshot and all (`SessionRules.errorSituation`). Asked
    /// without the action's id, so a pinned model the engine lacks is named
    /// in the Inspector only by a turn that runs.
    func firstTurnReadsImages(on engine: EngineID, actionID: String?) -> Bool {
        firstTurnRoute(on: engine, pin: actions.pin(for: actionID), actionID: nil).acceptsImages
    }

    /// The route a follow-up continues on: the model the conversation was
    /// started with — a pinned chip's `opus` too — from the last turn on
    /// that engine, otherwise the user's (`EngineChoice.conversationRoute`).
    /// A follow-up carries no model (`FollowUp`); this is what What's sent
    /// and the capture button go by.
    private func conversationRoute(on engine: EngineID) -> TurnRoute {
        EngineChoice.conversationRoute(on: engine, lastTurn: lastTurn?.route, chosen: registry.model(for: engine),
                                       offered: registry.availableModels[engine] ?? [])
    }

    /// The turn, ready to run — or nil, with the card shown, when there is no
    /// engine to run it.
    ///
    /// A follow-up goes to the engine holding the conversation. With none —
    /// its process died and took the conversation with it — it is sent as a
    /// first turn over the same selection, which is what the user is looking
    /// at, rather than refused. A first turn goes to the session's fallback,
    /// the action's pinned engine, or the selected engine, in that order
    /// (`SessionRules.firstTurnRoute`).
    func prepareTurn(inputs: TurnInputs, sentPrompt: String, followUp: Bool, actionID: String?) -> PreparedTurn? {
        // Read before `lastTurn` is replaced: a follow-up's route is the
        // conversation's, which the last turn holds.
        guard let target = turnTarget(followUp: followUp, actionID: actionID, namingUnofferedModel: true),
              selection != nil
        else {
            session.showEngineMissing()
            return nil
        }
        // The skills a first turn carries are held to the budget here, before
        // any request is built of them (M9 lane S): a skill edited outside
        // Glint and read on Reload can put the skills on over 30,000
        // together, or no longer load at all, and the turn is then refused
        // with a sentence and `Choose skills` — never sent with one dropped
        // or cut. Before `lastTurn` is replaced, so a refused repeat leaves
        // the turn it repeats.
        if let refusal = SessionRules.refusal(of: inputs, continuesConversation: target.continues,
                                              unloadable: voices.unloadableSkillFiles) {
            SessionRules.refuse(refusal, keeping: inputs.typedPrompt, session: session)
            log.notice("a first turn was not sent: the skills on are over the budget")
            return nil
        }
        let engine = target.engine
        let route = target.route
        let kind: PreparedTurn.Kind = target.continues
            ? .followUp(PromptBuilder.followUp(prompt: inputs.typedPrompt, images: inputs.images))
            : .first(PromptBuilder.request(inputs, route: route))

        lastTurn = LastTurn(inputs: inputs, sentPrompt: sentPrompt, isFollowUp: target.continues,
                            route: route, actionID: actionID)
        // A first turn lets go of the conversation it replaces; its engine
        // holds the new one only once the turn is handed over (`begin`), so a
        // turn that never reaches it — Esc while it waits — leaves none held
        // and the next first turn replays a continued conversation again
        // (`SessionRules.conversationHolder`; the M5 review, finding 6).
        moveConversationHold(.requested(engine.id, continuesConversation: target.continues), to: engine)
        if !target.continues {
            // Where ⏎ sends this conversation's answers: the mode's own, or
            // what the action narrows it to (`actions.json`'s `output`).
            // Follow-ups keep it.
            session.destination = Destination.resolve(mode: mode, output: actions.output(for: actionID))
        }
        // What's sent: the turn as it goes, until its answer is done and the
        // next turn's takes its place (`nextTurnManifest`). A follow-up
        // carries only the words and any screenshot (`PromptBuilder
        // .followUp`), and says so — by the rule the error row's list is
        // built by too (`SessionRules.manifest(of:continuesConversation:route:)`).
        session.manifest = SessionRules.manifest(of: inputs, continuesConversation: target.continues, route: route)
        // A screenshot that went with this turn stays as the thumbnail and is
        // never sent again. Only one that went: ⌘R, `Try again`, the other
        // engine and `Send without screenshot` replay an earlier turn's
        // images, and a capture drawn since stays unsent, still in the
        // preview row and still sendable (`AttachmentSummary.turnSendsPending`).
        if AttachmentSummary.turnSendsPending(turnImages: inputs.images, pending: capture.pendingImages) {
            capture.didSend()
        }
        // The next turn typed below this answer continues on this route, so
        // the capture button is offered for its model — a pinned chip's.
        capture.refreshAvailability(acceptsImages: route.acceptsImages)
        // ` · ChatGPT` when the turn goes to an engine other than the selected
        // one (DESIGN decision L18), shown with the sent-prompt row it ends.
        let engineNote = Copy.Actions.engineNote(ranOn: route.engine, selected: registry.selected)
        return PreparedTurn(engine: engine, kind: kind, sentPrompt: sentPrompt, inputs: inputs,
                            route: route, actionID: actionID, engineNote: engineNote)
    }

    /// Where a turn goes: to the engine holding the conversation when it
    /// continues one — a follow-up, while an engine holds it — otherwise as a
    /// first turn to the session's fallback, the action's pinned engine or
    /// the selected engine (`SessionRules.firstTurnRoute`); and the route it
    /// takes there. `prepareTurn` and the error row's What's sent
    /// (`discloseRetry`) both ask this, so the list cannot name another
    /// engine than the turn goes to. `namingUnofferedModel` lets a turn that
    /// runs name, in the Inspector, a pinned model its engine does not offer;
    /// a disclosure names nothing. Nil with no engine for it.
    private func turnTarget(followUp: Bool, actionID: String?, namingUnofferedModel: Bool)
        -> (engine: any Engine, continues: Bool, route: TurnRoute)?
    {
        let continues = SessionRules.continuesConversation(followUp: followUp,
                                                           conversationHeld: conversationEngine != nil)
        let pin = actions.pin(for: actionID)
        if continues, let conversation = conversationEngine {
            return (conversation, true, conversationRoute(on: conversation.id))
        }
        let firstTurn = SessionRules.firstTurnRoute(pin: pin, fallback: fallback, selected: registry.selected)
        guard let engine = registry.engine(firstTurn) else { return nil }
        return (engine, false, firstTurnRoute(on: engine.id, pin: pin,
                                              actionID: namingUnofferedModel ? actionID : nil))
    }

    /// What's sent on an error row (DESIGN §9.3): the turn that failed, as
    /// `Try again` would send it now — as a first turn, over the selection
    /// and to its first turn's engine, once the conversation it continued is
    /// gone (`SessionRules.endsConversation`, sleep), where the list still
    /// described the follow-up (the M5 review, finding 1). Run when the row
    /// is shown and whenever the conversation under it ends. Nothing to
    /// describe with no last turn — none sent, or forgotten.
    ///
    /// **And what a typed ⏎ there sends** (`SessionModel.fieldManifest`; the
    /// M10a seam review's finding): another turn than `Try again` — a first
    /// turn over the selection where no answer is retained, with no memory —
    /// which the popover's first line and memory icon say. The same rule the
    /// send asks (`nextTurnManifest`).
    func discloseRetry() {
        guard session.state == .error else { return }
        session.fieldManifest = nextTurnManifest()
        guard let lastTurn,
              let target = turnTarget(followUp: lastTurn.isFollowUp, actionID: lastTurn.actionID,
                                      namingUnofferedModel: false)
        else { return }
        session.manifest = SessionRules.retryManifest(
            of: lastTurn.inputs, failedAsFollowUp: lastTurn.isFollowUp, conversationHeld: conversationEngine != nil,
            // Memories: as `replay`'s, re-derived at the press.
            activeSkills: voices.activeSkillsSnapshot(), memories: memory.stillSendable(lastTurn.inputs.memories),
            route: target.route
        )
        capture.refreshAvailability(acceptsImages: prospectiveRoute().acceptsImages)
    }

    /// What's sent for a turn not yet sent, whether the capture button is
    /// offered for the model it would go to, and — in Prompt — the chips. Run
    /// when the popover opens and whenever what a turn would send changes.
    func refreshDisclosure() {
        // An act's What's sent is its values turn's, set as it began, with
        // where it writes (M8): nothing typed is sent from the Act state.
        guard session.state != .act else { return }
        let route = prospectiveRoute()
        if session.state == .error {
            // An error row's What's sent is the turn `Try again` sends
            // (`discloseRetry`); what changed here is the typed turn's.
            session.fieldManifest = nextTurnManifest(route: route)
        } else if let next = nextTurnManifest(route: route) {
            session.manifest = next
        }
        capture.refreshAvailability(acceptsImages: route.acceptsImages)
        if session.state == .prompt {
            let chips = actions.chips()
            if chips != session.chips {
                session.chips = chips
                session.focus = SessionRules.focus(session.focus, keptAmong: chips.count)
            }
        }
    }

    /// What's sent for the turn a typed prompt would send now, on `route`
    /// (`prospectiveRoute()` unless given): below an answer, while an engine
    /// holds the conversation, what a follow-up sends — the words and any
    /// screenshot waiting — not the first turn's selection; otherwise a first
    /// turn over the selection. Nil when there is no turn to describe.
    /// `refreshDisclosure` and a finished answer (`SessionModel
    /// .finishTurn(disclosing:)`) both show it.
    func nextTurnManifest(route: TurnRoute? = nil) -> SendManifest? {
        let route = route ?? prospectiveRoute()
        if typedTurnIsFollowUp {
            return PromptBuilder.manifest(followUp: "", images: capture.pendingImages, route: route,
                                          mode: mode, appName: appName)
        }
        guard let inputs = makeTurnInputs(typedPrompt: "", instruction: nil) else { return nil }
        return PromptBuilder.manifest(inputs, route: route)
    }
}
