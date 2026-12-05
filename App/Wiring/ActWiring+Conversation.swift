//  ActWiring+Conversation.swift — an act as a Claude conversation (the owner's
//  block of 2026-11-12; PLAN §3.9; the build spec §6, §9; DESIGN decisions
//  260–269).
//
//  The field's words named a connection and said what to do there
//  (`Coordinator.send`, the one caller): Glint starts a conversation with the
//  connections they named, its first message the words and the selection in
//  its frame — `PromptBuilder.actConversationMessage`, the only producer — and
//  maps what the session says onto the popover's model (`ActConversationModel`
//  [UI], which GlintUI keeps). This file runs the tested values and decides
//  nothing itself (CLAUDE.md pattern 2; `ActWiringGrepTests` holds it):
//
//    · A HOLD is sanitised off the main actor, and on the way back **the
//      conversation and that very hold are checked again** — a close, a
//      withdrawal or the conversation's end can have come meanwhile (pattern
//      5); another call's end must not drop it. Then
//      `ActAlways` decides: `.allow` commits the sanitised values at once and
//      lists every word sent; anything else draws the card, saying why.
//    · ⌘⏎ AND ALWAYS ALLOW commit only a key-down after the card was drawn
//      **and has been on screen long enough to read** (M10a: `ActCardSighting`,
//      which the card's own view feeds), never a repeat, never with marked
//      text (`ActRules.keyMayCommit`), with a token for exactly the card's
//      values (`ActRules.token`). Always allow's rule is stored **only once the
//      call has gone** (`.callEnded(.sent)`).
//    · A TYPED CHANGE, Cancel and a reply are answers the session writes; none
//      of them approves anything.
//    · A CLOSE — Esc, `resignKey`, a Space change — sleep or quit cancels the
//      conversation; "may have happened" is said in the menu bar too. Sleep
//      leaves the popover open, so there the end is drawn, and nothing more
//      is answered; words ⏎ took that cannot go are given back.
//
//  `ClaudeActSession` runs the conversation on one `claude` process
//  (ClaudeActSession+Conversation.swift); `FakeActSession` plays one under
//  `Tools/run.sh --simulated`.
//
//  ACTING WITH CHATGPT (§6) runs through the same doors, on its own session,
//  connections, rules and acting state, and only while it is turned on
//  (`ActExperimental` [Core]): a conversation keeps its engine for its whole
//  life, and every answer goes to that engine's session. Its steps are
//  approved or turned down as they are, never edited; a withheld one has no
//  approve path at all (`ActCardModel.withheld` [UI]).
//
//  **Never logged in the clear:** a value, a word, a reply, a name — each
//  `.private`; refusals by their case name.

import Foundation
import GlintCore
import GlintEngines
import GlintUI

extension ActWiring {
    /// One act conversation, from the field's words to its stream's end.
    final class Conversation {
        let number: Int
        /// The engine it acts with, for its whole life: every answer goes to
        /// this engine's session, and its end settles this engine's state.
        let engine: EngineID
        /// The connections as the user says them: `Linear`.
        let names: [String]
        /// What the first message's `<selection>` frame held: the one text
        /// besides the user's words a link on a card may survive from.
        let sentSelection: String
        /// Every word the user sent in it, the first message's and each reply's
        /// and change's: what the sanitiser keeps a link from.
        var allWords: String
        /// The popover it began in is still open.
        var open = true
        /// …and nothing happened elsewhere since: a write may still go unread.
        var live = true
        var events: Task<Void, Never>?
        /// The calls held for the user, by request id.
        var holds: [String: Hold] = [:]
        /// Each hold's own number: a sanitising still on its way draws a card
        /// only for the very hold it was asked for, still held.
        var holdCounter = 0
        /// The tool each call pressed Always allow for, by `tool_use_id`, by
        /// its own engine's names (`ActToolRef` [Core]): set as the press goes,
        /// kept only once that call has gone.
        var ruleOnSent: [String: ActToolRef] = [:]
        /// A ⌘⏎, an Always allow, a change or a Cancel is on its way.
        var deciding = false
        /// The session said its last word.
        var ended = false
        /// Glint cancelled it with its popover still open — sleep: its last
        /// word is on its way to the popover, and nothing more is answered.
        var cancelled = false

        init(number: Int, engine: EngineID, names: [String], sentSelection: String, words: String) {
            self.number = number
            self.engine = engine
            self.names = names
            self.sentSelection = sentSelection
            allWords = words
        }
    }

    /// One held call.
    struct Hold {
        let ready: ActReady
        let proposal: ActProposal
        /// `Conversation.holdCounter` when it arrived.
        let sequence: Int
        var sanitised: ActSanitised?
        /// When its card was drawn — the head of the queue — which a commit
        /// key must come after, and after its reading time on screen too
        /// (`ActCardSighting.commitFrom`, M10a).
        var shownAt: ContinuousClock.Instant?
    }

    // MARK: - Beginning

    /// The field's words routed (`Coordinator.send`): the Act state and the
    /// conversation. `connections` are whole names, as `ActRoute` gives them.
    /// The selected engine acts only with an act session of its own and
    /// acting with it on: Claude always, exactly as before; ChatGPT once it is
    /// registered and turned on (§6) — otherwise nothing begins.
    func beginConversation(typed: String, connections: [String]) {
        guard let host, host.session.state == .prompt, let selection = host.selection else { return }
        let engine: EngineID = host.registry.selected == .claude ? .claude : .chatgpt
        guard let session = self.session(for: engine), actingIsOn(engine) else { return }
        let names = connections.map { ActProposal.connectionName($0, engine: engine) }
        host.session.beginActConversation(sentPrompt: typed, connections: connections, engine: engine)
        // This engine's acting state, for this synchronous stretch alone.
        actStateEngine = engine
        defer { actStateEngine = .claude }
        // Acting is off while its engine's breaker holds (lane W,
        // `EnginePause` [Core]): the row says so and offers "Tell Glint's
        // maker", and nothing spawns.
        guard actMayStart() else {
            switch engine {
            case .claude:
                host.session.actConversationEnded(.refused(Copy.Act.stopped(.breakerTripped)), offersReport: true)
            case .chatgpt:
                host.session.actConversationEnded(.refused(Copy.Act.stopped(.breakerTripped, engine: .chatgpt)),
                                                  offersReport: true)
            }
            return
        }
        guard !boundActRunning, conversation == nil else {
            host.session.actConversationEnded(.refused(Copy.Act.stopped(.busy, engine: engine)))
            return
        }
        let listed = connectionsStore?.connections(engine) ?? []
        var named: [ActConnection] = []
        for name in connections {
            guard let entry = listed.first(where: { $0.name == name }), Self.mayAct(entry) else {
                host.session.actConversationEnded(.refused(Copy.Act.stopped(Self.whyNot(
                    listed.first { $0.name == name }, vendor: ActProposal.connectionName(name, engine: engine)
                ), engine: engine)))
                return
            }
            named.append(entry)
        }
        let others = listed.map(\.name).filter { !connections.contains($0) && !$0.isEmpty }
        guard let rules = toolRules else {
            host.session.actConversationEnded(.refused(Copy.Act.stopped(.setupDiffered, engine: engine)))
            return
        }
        let sentSelection = PromptBuilder.actValuesSelection(selection)
        let scope: ActRequestScope
        switch engine {
        case .claude:
            let lists = ActToolLists.make(connections: named, store: rules)
            guard let made = try? ActConversationScope.make(connections: named, lists: lists, otherServers: others)
            else {
                host.session.actConversationEnded(.refused(Copy.Act.stopped(.setupDiffered)))
                return
            }
            // What's sent says what these very lists let Claude do unasked
            // (the act review's AC-WHATSSENT).
            host.session.actConversationReach(ActConversationReach.make(connections: named, lists: lists,
                                                                        overrides: rules.overrides))
            scope = .claude(made)
        case .chatgpt:
            // ChatGPT's own rules, kept for the conversation's life, and what
            // they let it do unasked; its session sanitises its held calls
            // against the selection and the words, as App does Claude's.
            let chatGPTRules = rules.rules(.chatgpt)
            host.session.actConversationReach(ActConversationReach.make(connections: named, rules: chatGPTRules))
            scope = .chatgpt(ActChatGPTScope(connections: named.map(\.name), rules: chatGPTRules),
                             sentSelection: sentSelection, typedPrompt: typed)
        }
        // The app's name and the window title, and nothing else of the
        // document (M10a, D1; THREAT-MODEL T12).
        let context = PromptBuilder.Context(appName: host.appName, windowTitle: selection.windowTitle)
        guard let message = PromptBuilder.actConversationMessage(mode: host.mode, selection: selection,
                                                                 context: context, typed: typed)
        else {
            host.session.actConversationEnded(.refused(Copy.Act.stopped(.overCap, engine: engine)))
            return
        }
        conversationCounter += 1
        let conversation = Conversation(number: conversationCounter, engine: engine, names: names,
                                        sentSelection: sentSelection, words: typed)
        self.conversation = conversation
        // What's sent: the words, the selection and its context to the engine
        // that acts, and the connections it can use — no skill, memory or
        // screenshot. ChatGPT's act runs on the model its session chooses.
        let model = engine == .claude ? ActRecipe.conversationModel : Request.engineDefaultModel
        host.session.manifest = SendManifest(
            engine: engine, model: model, mode: host.mode, appName: host.appName,
            windowTitle: selection.windowTitle, selectionCharacters: selection.hasText ? selection.text.count : 0,
            selectionWords: selection.hasText ? SendManifest.words(in: selection.text) : 0,
            selectionWasTruncated: selection.wasTruncated, skillNames: [], memoryIDs: [], actionTitle: nil,
            hasTypedPrompt: true, images: [], earlier: nil
        )
        log.notice("an act conversation began")
        let request = ActConversationRequest(scope: scope, message: message)
        conversation.events = Task { @MainActor [weak self] in
            // A discovery holds the session's one slot: wait it out, and start
            // nothing if the popover closed meanwhile.
            await self?.connectionsTask?.value
            guard let self, self.conversation === conversation, conversation.open else {
                self?.conversationStreamEnded(conversation)
                return
            }
            for await event in await session.startConversation(request) {
                handle(event, of: conversation)
            }
            conversationStreamEnded(conversation)
        }
    }

    /// A connection may be named in an act: connected, or still connecting.
    private static func mayAct(_ connection: ActConnection) -> Bool {
        connection.status == "connected" || connection.status == "pending"
    }

    /// Why a connection named cannot act: it needs signing in again, by what
    /// discovery read, or it is not there to say.
    private static func whyNot(_ connection: ActConnection?, vendor: String) -> Copy.Act.Stop {
        switch connection?.status {
        case "needs-auth", "failed", "disabled": .reconnect(vendor: vendor)
        default: .connectionNotListed(vendor: vendor)
        }
    }

    private func isOnScreen(_ conversation: Conversation) -> Bool {
        conversation.open && self.conversation === conversation && host?.session.state == .act
    }

    // MARK: - What the session says

    private func handle(_ event: ActConversationEvent, of conversation: Conversation) {
        let onScreen = isOnScreen(conversation)
        switch event {
        case .connecting:
            break
        case .connected:
            if onScreen { host?.session.actConnected() }
        case let .text(delta):
            if onScreen { host?.session.appendDelta(delta) }
        case let .looking(lookup):
            if onScreen { host?.session.actLooking(Self.step(lookup, engine: conversation.engine)) }
        case let .hold(ready):
            holdArrived(ready, of: conversation)
        case let .holdWithdrawn(requestID):
            conversation.holds[requestID] = nil
            if onScreen {
                host?.session.actHoldWithdrawn(requestID: requestID)
                stampHead(conversation)
            }
        case let .callEnded(toolUseID, outcome):
            callEnded(toolUseID, outcome, of: conversation)
            if onScreen {
                host?.session.actCallEnded(id: toolUseID, Self.outcome(outcome, engine: conversation.engine))
                stampHead(conversation)
            }
        case let .turnEnded(end):
            if onScreen { host?.session.actTurnEnded(note: Self.note(end, engine: conversation.engine)) }
        case let .ended(end):
            conversation.ended = true
            conversation.holds = [:]
            switch end {
            // A ChatGPT act that read from a connected app on its own ended
            // with a call out (I5): it may have happened, as any other.
            case let .mayHaveHappened(violation), let .endedOnResourceRead(violation?):
                log.error("an act conversation may have happened: \(violation.label, privacy: .public)")
                // Said in the menu bar too, until dismissed: the popover may be
                // gone, or about to be.
                note(.mayHaveHappened(label: Copy.Act.names(conversation.names, shown: nil)))
            case let .refused(refusal):
                log.notice("an act conversation was refused: \(refusal.label, privacy: .public)")
            case .closed, .idle, .endedOnResourceRead(nil):
                break
            }
            // What the end leaves of its own engine's acting state (lane W):
            // a trip says the breaker's sentence, and a breaker or an act the
            // CLI changed offers "Tell Glint's maker". Never another engine's.
            actStateEngine = conversation.engine
            defer { actStateEngine = .claude }
            let offersReport = settle(end)
            if onScreen {
                host?.session.actConversationEnded(conversationEnd(end, of: conversation), offersReport: offersReport)
            }
        case .spilled:
            log.error("an act conversation left something on disk Glint would not remove")
            note(.spilled)
        }
    }

    /// A call ended: the rule Always allow asked for is kept **only when it
    /// went** — a refusal, a vendor's error or a "may have happened" leaves
    /// none — and the hold, if it was one, is answered.
    private func callEnded(_ toolUseID: String, _ outcome: ActCallOutcome, of conversation: Conversation) {
        // The tool's own engine's ref: the store keeps Claude's by the full
        // tool name, as it always has, and ChatGPT's apart (`ActToolRef`).
        let tool = conversation.ruleOnSent.removeValue(forKey: toolUseID)
        if case .sent = outcome, let tool {
            keepAlwaysAllow(tool)
        }
        if let requestID = conversation.holds.first(where: { $0.value.ready.toolUseID == toolUseID })?.key {
            conversation.holds[requestID] = nil
        }
    }

    /// The tool's rule becomes Always allow: the one place one is written from a
    /// card, in its own engine's rules.
    private func keepAlwaysAllow(_ tool: ActToolRef) {
        toolRules?.set(.allow, for: tool)
        publishRules()
    }

    /// The conversation's stream ended: the next act may start.
    private func conversationStreamEnded(_ conversation: Conversation) {
        guard self.conversation === conversation else { return }
        self.conversation = nil
    }

    // MARK: - A held call

    /// A call is held: sanitised off the main actor, then — **the conversation
    /// and this very hold checked again** (CLAUDE.md pattern 5) —
    /// `ActAlways` decides, and the call goes unread or its card is drawn.
    private func holdArrived(_ ready: ActReady, of conversation: Conversation) {
        guard let proposal = ready.proposal else {
            // The seam promises one; without it there is nothing to show, and
            // nothing is sent.
            Task { [session = self.session(for: conversation.engine)] in
                _ = await session?.decide(.decline(requestID: ready.requestID))
            }
            return
        }
        conversation.holdCounter += 1
        let sequence = conversation.holdCounter
        conversation.holds[ready.requestID] = Hold(ready: ready, proposal: proposal, sequence: sequence)
        let selection = conversation.sentSelection
        let words = conversation.allWords
        Task { @MainActor [weak self] in
            let sanitised = await Task.detached(priority: .userInitiated) {
                ActSanitiser.sanitise(proposal, sentSelection: selection, typedPrompt: words)
            }.value
            guard let self, self.conversation === conversation, conversation.open, !conversation.ended,
                  !conversation.cancelled, conversation.holds[ready.requestID]?.sequence == sequence
            else { return }
            sanitisedHold(ready, proposal: proposal, sanitised: sanitised, of: conversation)
        }
    }

    private func sanitisedHold(_ ready: ActReady, proposal: ActProposal, sanitised: ActSanitised,
                               of conversation: Conversation)
    {
        guard let host, let model = host.session.actConversation else { return }
        conversation.holds[ready.requestID]?.sanitised = sanitised
        let shape = Self.shape(ready.autoVerdict)
        // The call's own engine's rules, by the names it came with: Ask when
        // they make no ref of that engine's, and no rule of one engine ever
        // decides another's call (T29; the lane N review's important 3).
        // Claude's call runs under exactly the rule the flat lookup gave.
        let engine = proposal.binding.engine
        let rules = toolRules?.rules(engine) ?? ActToolRuleSet.byDefault(engine)
        let rule = rules.rule(engine: engine, connection: proposal.binding.serverName, tool: proposal.binding.toolName)
        let verdict = ActAlways.verdict(ActAlways.Facts(
            rule: rule, askedByGlint: ready.askedByGlint, requestShape: shape, report: sanitised.report,
            frozenAddresses: proposal.frozenAddresses, invocationLive: conversation.open && conversation.live,
            turnedDownThisTurn: model.turnedDownThisTurn, unreadThisTurn: model.unreadThisTurn
        ))
        switch verdict {
        case .allow:
            sendUnread(ready, proposal: proposal, values: sanitised.values, of: conversation)
        case let .showCard(why):
            // The card is the call's own engine's (`ActBinding.engine`): a
            // ChatGPT step is approved or turned down as it is, and one the
            // session withheld has no approve path at all.
            var card = ActCardModel.held(id: ready.requestID, toolUseID: ready.toolUseID, binding: proposal.binding,
                                         sanitised: sanitised,
                                         connection: ActProposal.connectionName(proposal.binding.serverName,
                                                                                engine: engine),
                                         approvalWithheld: ready.approvalWithheld,
                                         toolPart: proposal.toolPart, shape: shape, askedByGlint: ready.askedByGlint)
            if let note = Copy.Act.autoNote(why, engine: engine) { card.autoNote = note }
            host.session.enqueueActCard(card)
            stampHead(conversation)
        }
    }

    /// The head card was drawn: the instant a commit key must come after.
    private func stampHead(_ conversation: Conversation) {
        guard let head = host?.session.actConversation?.head, conversation.holds[head.id]?.shownAt == nil else {
            return
        }
        conversation.holds[head.id]?.shownAt = .now
    }

    /// `ActAlways`'s one way to commit: the sanitised values, unedited, and
    /// every word of them listed under "Sent without asking".
    private func sendUnread(_ ready: ActReady, proposal: ActProposal, values: ActValues, of conversation: Conversation) {
        guard let input = proposal.binding.input(with: values), let token = ActRules.token(for: ready, values: input),
              let session = self.session(for: conversation.engine)
        else { return }
        conversation.holds[ready.requestID] = nil
        host?.session.actSendingUnread(
            ActStep(id: ready.toolUseID,
                    connection: ActProposal.connectionName(proposal.binding.serverName, engine: conversation.engine),
                    toolPart: proposal.toolPart, outcome: .looking),
            words: Copy.Act.Conversation.words(of: input)
        )
        log.notice("a held call goes unread under Always allow")
        Task { @MainActor [weak self] in
            let answer = await session.decide(.allow(token, values: input))
            guard answer != .written else { return }
            // Its call's own end says how it stands.
            self?.log.notice("an unread allow was not written")
        }
    }

    // MARK: - The user's answers

    /// ⌘⏎ on the head card, or Approve.
    func conversationCommitPressed(_ press: ActCommitPress) {
        answerHead(press, alwaysAllow: false)
    }

    /// Always allow on the head card: this call, and once it has gone, its tool.
    func alwaysAllowPressed(_ press: ActCommitPress) {
        answerHead(press, alwaysAllow: true)
    }

    /// An allow for the head card, with exactly its values: judged by the key
    /// rule first (`ActRules.keyMayCommit`), against when the card was drawn
    /// and had been on screen long enough to read (`ActCardSighting`, M10a;
    /// THREAT-MODEL T24) — nil, so nothing commits, while it is not on screen.
    private func answerHead(_ press: ActCommitPress, alwaysAllow: Bool) {
        guard let conversation, isOnScreen(conversation), !conversation.cancelled, !conversation.deciding, let host,
              let card = host.session.actCard, card.status == .ready, let hold = conversation.holds[card.id]
        else { return }
        if let problem = card.commitProblem {
            host.session.showActProblem(Copy.Act.stopped(problem, engine: conversation.engine))
            return
        }
        let key = ActRules.CommitKey(downAt: press.downAt, isRepeat: press.isRepeat, hasMarkedText: press.hasMarkedText)
        // The session's sighting, none while a list covers the card (M10a
        // lane P1 review, F1): never the conversation's own, which the
        // card's view updates only after the list is drawn.
        let readyAt = ActCardSighting.commitFrom(drawnAt: hold.shownAt, sighting: host.session.actCardSighting,
                                                 card: card.id)
        let mayCommit = ActRules.keyMayCommit(key, readyAt: readyAt)
        if alwaysAllow {
            guard ActAlways.pressApproves(card: card, keyMayCommit: mayCommit) else {
                log.notice("an Always allow before the card was on screen to read, or on a card it does not cover: dropped")
                return
            }
        } else {
            guard mayCommit else {
                log.notice("a commit key before the card was on screen to read, a repeat or a composition: dropped")
                return
            }
        }
        guard let input = hold.proposal.binding.input(with: card.values),
              let token = ActRules.token(for: hold.ready, values: input)
        else {
            host.session.showActProblem(Copy.Act.stopped(.inputRejected, engine: conversation.engine))
            return
        }
        if alwaysAllow { conversation.ruleOnSent[hold.ready.toolUseID] = Self.ruleRef(hold.proposal.binding) }
        decide(.allow(token, values: input), card: card.id, in: conversation)
    }

    /// The card's Cancel: this call is declined, and the conversation goes on.
    func declinePressed() {
        guard let conversation, isOnScreen(conversation), !conversation.cancelled, !conversation.deciding,
              let card = host?.session.actCard, card.status == .ready
        else { return }
        decide(.decline(requestID: card.id), card: card.id, in: conversation)
    }

    /// ⏎ with words while a card is Ready: a change to its call — denied, and
    /// Claude revises. **It never approves anything.** Words that cannot go
    /// are given back to the field, which the key cleared (F4).
    func typedChange(_ text: String) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, let conversation, isOnScreen(conversation), !conversation.cancelled,
              !conversation.deciding, let card = host?.session.actCard, card.status.takesTypedChange
        else {
            giveBack(text)
            return
        }
        conversation.allWords += "\n\n" + words
        decide(.change(requestID: card.id, words: words), card: card.id, in: conversation, restoring: text)
    }

    /// One answer to the session, and what the popover says of it. After the
    /// await, only what is still this conversation's is touched. A typed
    /// change's words (`restoring`) go back to the field on **every** answer
    /// that wrote nothing — the card expired or was withdrawn as ⏎ landed, a
    /// stale or rejected change — never only on a rejection (the act review's
    /// F7; DESIGN decision 271).
    private func decide(_ decision: ActDecision, card id: String, in conversation: Conversation,
                        restoring text: String? = nil)
    {
        let session = self.session(for: conversation.engine)
        guard let session else {
            if let text { giveBack(text) }
            return
        }
        conversation.deciding = true
        Task { @MainActor [weak self] in
            let answer = await session.decide(decision)
            guard let self else { return }
            conversation.deciding = false
            let onScreen = isOnScreen(conversation)
            switch answer {
            case .written:
                if case .allow = decision, onScreen { host?.session.actCardCommitted(id: id) }
            case .notReady:
                // The call or the conversation ended meanwhile; its own word says how.
                clearRule(for: decision, in: conversation)
            case .stale:
                clearRule(for: decision, in: conversation)
                if onScreen { host?.session.showActProblem(Copy.Act.stopped(.callDiffered, engine: conversation.engine)) }
            case let .rejected(refusal):
                clearRule(for: decision, in: conversation)
                log.notice("an answer to a held call was rejected: \(refusal.label, privacy: .public)")
                if onScreen {
                    host?.session.showActProblem(Copy.Act.stopped(Self.stop(refusal, vendor: ""),
                                                                  engine: conversation.engine))
                }
            }
            // Words ⏎ took that did not go are never lost.
            if answer != .written, onScreen, let text { giveBack(text) }
        }
    }

    /// An allow the session did not write leaves no rule behind.
    private func clearRule(for decision: ActDecision, in conversation: Conversation) {
        guard case let .allow(token, _) = decision,
              let toolUseID = conversation.holds[token.requestID]?.ready.toolUseID
        else { return }
        conversation.ruleOnSent[toolUseID] = nil
    }

    /// ⏎ with words while the conversation is idle: the reply, built by
    /// `PromptBuilder.actFollowUp` — whose message is `followUp`'s, which
    /// opens with its own line, so it never begins with "/" — and which also
    /// hands the words to a session that sanitises against every word the
    /// user sent (ChatGPT's; Claude reads only the message). The popover's message begins at once; a busy session
    /// puts the words back, and so does a conversation that cannot take them
    /// (F4).
    func followUp(_ text: String) {
        let words = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, let conversation, isOnScreen(conversation), !conversation.cancelled,
              let session = self.session(for: conversation.engine), host?.session.actConversation?.phase == .idle
        else {
            giveBack(text)
            return
        }
        conversation.allWords += "\n\n" + words
        host?.session.beginActFollowUp(sentPrompt: words)
        let followUp = PromptBuilder.actFollowUp(prompt: words)
        Task { @MainActor [weak self] in
            let answer = await session.send(followUp)
            guard let self, isOnScreen(conversation), answer != .sent else { return }
            log.notice("a reply was not sent")
            giveBack(text)
            if answer == .busy { host?.session.actTurnEnded(note: nil) }
        }
    }

    /// The words ⏎ took from the field, put back while it is still empty: a
    /// reply or a change that did not go is never lost.
    private func giveBack(_ text: String) {
        guard !text.isEmpty, host?.session.promptText.isEmpty == true else { return }
        host?.session.promptText = text
    }

    // MARK: - Ending

    /// The popover closed — Esc, `resignKey`, a Space change — or the session
    /// otherwise ended: the conversation is cancelled. A call allowed and not
    /// answered may have happened; its last word comes from the session.
    func conversationSessionEnded() {
        guard let conversation, conversation.open else { return }
        conversation.open = false
        conversation.live = false
        guard !conversation.ended, !conversation.cancelled else { return }
        let session = self.session(for: conversation.engine)
        Task { [session] in await session?.cancel() }
    }

    /// The Mac is going to sleep (`ActWiring.enginesWillStop`): the
    /// conversation is cancelled — its process goes with the sleep (T25) —
    /// but sleep does not close the popover, so it **stays open**: no longer
    /// live, answering nothing more, and the session's last word is drawn
    /// there — "This conversation has ended.", or "may have happened" — never
    /// a conversation that looks alive and drops what is typed into it (the
    /// review's F4). A close after it closes it as any close does.
    func conversationWillSleep() {
        guard let conversation, conversation.open, !conversation.cancelled else { return }
        conversation.live = false
        conversation.cancelled = true
        guard !conversation.ended else { return }
        let session = self.session(for: conversation.engine)
        Task { [session] in await session?.cancel() }
    }

    // MARK: - Mapping GlintEngines' answers into GlintUI's words

    /// The rule a card's Always allow asks for, by the call's own engine's
    /// names; `nil` — no rule kept — for names that make no ref of it, which
    /// a held call never has (`ActProposal.held` binds only a ref's).
    static func ruleRef(_ binding: ActBinding) -> ActToolRef? {
        ActToolRef(engine: binding.engine, connection: binding.serverName, tool: binding.toolName)
    }

    static func step(_ lookup: ActLookup, engine: EngineID = .claude) -> ActStep {
        ActStep(id: lookup.toolUseID, connection: ActProposal.connectionName(lookup.serverName, engine: engine),
                toolPart: Copy.Act.toolPart(lookup.toolName, serverName: lookup.serverName),
                addresses: lookup.addresses, outcome: .looking)
    }

    /// A call's end, in its engine's words: a call that would have sent a
    /// file from the Mac (T41) is its own not-sent step.
    static func outcome(_ outcome: ActCallOutcome, engine: EngineID = .claude) -> ActStep.Outcome {
        switch outcome {
        case .lookedUp: .lookedUp
        case let .sent(sent): .sent(reply: sent.reply, tooLongToShow: sent.tooLongToShow)
        case let .vendorError(reply): .vendorError(reply: reply)
        case .changed: .notSent(.changed)
        case .declined: .notSent(.declined)
        case .expired: .notSent(.expired)
        case .withdrawn: .notSent(.withdrawn)
        case let .refused(refusal): .notSent(.refused(Copy.Act.stopped(stop(refusal, vendor: ""), engine: engine)))
        }
    }

    static func note(_ end: ActTurnEnd, engine: EngineID = .claude) -> String? {
        switch end {
        case .answered: nil
        case .maxTurns: Copy.Act.Conversation.maxTurns(engine)
        case let .error(text): Copy.Act.Conversation.turnError(text.map(ActReasonText.clean), engine: engine)
        }
    }

    private func conversationEnd(_ end: ActConversationEnd, of conversation: Conversation) -> ActConversationModel.End {
        let engine = conversation.engine
        let label = Copy.Act.names(conversation.names, shown: nil)
        switch end {
        case .closed:
            return .closed
        case .idle:
            return .idle
        case let .refused(refusal):
            return .refused(Copy.Act.stopped(Self.stop(refusal, vendor: ""), engine: engine))
        case let .mayHaveHappened(violation) where violation.tripsBreaker && actIsTripped:
            // The act that tripped its engine's breaker (§5.7): where it may
            // have happened, and that acting with that engine is off until
            // Glint's next update. Claude's sentence exactly as it was.
            switch engine {
            case .claude: return .mayHaveHappened(Copy.Resilience.breakerTripped(.claude, connections: label))
            case .chatgpt: return .mayHaveHappened(Copy.Resilience.breakerTripped(.chatgpt, connections: label))
            }
        case let .mayHaveHappened(violation):
            return .mayHaveHappened(Copy.Act.mayHaveHappened(Self.mayHaveHappened(violation), label: label,
                                                             engine: engine))
        case let .endedOnResourceRead(violation):
            // ChatGPT started reading from a connected app on its own, and
            // Glint ended the act (I5, sentence 10): with a call out, "may have
            // happened" — or its breaker's sentence — comes first.
            let first = violation.map { violation in
                violation.tripsBreaker && actIsTripped
                    ? breakerTripped(engine, connections: label)
                    : Copy.Act.mayHaveHappened(Self.mayHaveHappened(violation), label: label, engine: engine)
            }
            return .resourceRead(Copy.Act.Conversation.resourceRead(engine), mayHaveHappened: first)
        }
    }

    /// The breaker's sentence, its own engine's.
    private func breakerTripped(_ engine: EngineID, connections label: String) -> String {
        Copy.Resilience.breakerTripped(engine, connections: label)
    }
}
