//  FakeActSession+ChatGPT.swift — acting with ChatGPT, simulated (lane C of
//  the ChatGPT act build, C.3; OWNER-CHECKS 730, 745, 756 and 757).
//
//  It spawns nothing and spends no usage. It plays one `ChatGPTScript`, chosen
//  by `Script.chatgpt(named:)` from App's `-simulatedActScript <name>`, and
//  holds itself to what `CodexActSession` will hold the real one to:
//
//  - **The Experimental switch (M1).** Read before every start, and again
//    after the wait before it (CLAUDE.md pattern 5): off, `discover` and
//    `startConversation` refuse `.actingOff` and nothing is started — `starts`
//    stays 0, which is what App's gate is tested against.
//  - **ChatGPT's breaker, alone.** What it observes trips acting with ChatGPT
//    (`ActBreakerGuard(engine: .chatgpt)`); Claude's breaker is untouched. A
//    resource read is never evidence (the owner's option A).
//  - **The held call.** The call's own arguments, read as ChatGPT's proposal
//    (`ActRules.heldInput`, every leaf fixed), sanitised against the
//    selection sent and every word typed so far (`allWords`: the first
//    words, each follow-up's and each change's), shown with Turn down only
//    when the sanitiser withheld it (`ActReady.approvalWithheld`). Its shape
//    is `.showCard(reason: "")` (the build plan's D5), so Always allow is
//    never offered.
//  - **An allow (X1's step 4).** For the call held, on this process; never
//    for a withheld one (`.approvalWithheld`, the card kept); the values
//    exactly the call's (`ActRules.sameJSON`); the token for them.
//
//  The scripts (`ChatGPTScript`, by name):
//
//  - `held-write`: a Linear issue of the selection — a `@channel` in it is
//    highlighted and approvable (730);
//  - `withheld-image`, `withheld-link`: the same issue with a hidden image, or
//    a link that was in neither the selection nor the words — withheld (730);
//    a typed change holds it again without them;
//  - `slack-message`: the selection posted to Slack, withheld when anything
//    in it is a mention, an address or a key;
//  - `ran-unasked`, `progress-unasked`: a call ran, or reported progress,
//    that Glint never allowed — "may have happened", and acting with ChatGPT
//    is off (745);
//  - `resource-read`: ChatGPT reached for a connection's resources — the act
//    ends and says so, never a trip (756);
//  - `resource-read-after-allow`: the same, while an allowed call had not
//    finished — "may have happened" first (I5).
//
//  Every script refuses with the switch off (757). Names only: no connector
//  url or id, no account, in any of it.

import Foundation
import GlintCore

extension FakeActSession {
    /// One simulated ChatGPT act, by the name App's `-simulatedActScript`
    /// gives it.
    public enum ChatGPTScript: String, Sendable, Equatable, CaseIterable {
        case heldWrite = "held-write"
        case withheldImage = "withheld-image"
        case withheldLink = "withheld-link"
        case slackMessage = "slack-message"
        case ranUnasked = "ran-unasked"
        case progressUnasked = "progress-unasked"
        case resourceRead = "resource-read"
        case resourceReadAfterAllow = "resource-read-after-allow"
    }

    /// What a simulated ChatGPT discovery lists: ChatGPT's connections by
    /// name, each with a read and a write. Nothing on ChatGPT binds: bound
    /// actions are Claude's alone (`ActFields.bindsActions`).
    public static let chatGPTServers = [
        DiscoveredServer(name: "Linear", status: "connected",
                         tools: ["linear_search_issues", "linear_create_issue"], bindable: false),
        DiscoveredServer(name: "Slack", status: "connected",
                         tools: ["slack_read_channel", "slack_send_message"], bindable: false),
        DiscoveredServer(name: "Notion", status: "connected",
                         tools: ["notion_search", "notion_create_page"], bindable: false),
    ]

    /// A ChatGPT act in progress.
    struct ChatGPTChat {
        enum Phase { case turn, idle }

        let epoch: Int
        let scope: ActChatGPTScope
        let events: AsyncStream<ActConversationEvent>.Continuation
        /// The selection exactly as sent: with `allWords`, the only text a
        /// link on a card may survive from.
        let sentSelection: String
        /// What the held call is made of: the message's `<selection>`.
        let selection: String
        /// Every word the user typed in this act (X1's I2).
        var allWords: String
        var phase: Phase = .turn
        var held: ChatGPTHeld?
        var holds = 0
        /// An allowed call whose end has not been seen: an end now may
        /// have happened.
        var openAllowed = false
    }

    /// A call waiting for the user.
    struct ChatGPTHeld {
        let ready: ActReady
        /// The call's arguments: the only values an allow may carry.
        let input: JSONValue
        let title: String
    }

    // MARK: - The gates

    /// Bound actions, and the learn that makes them, are Claude's alone.
    func chatgptBoundRefusal() -> ActRefusal {
        guard experimental() else { return .actingOff }
        return .invariant("acting with ChatGPT has no bound acts")
    }

    func chatgptDiscover() async -> ActDiscoveryOutcome {
        guard experimental() else { return chatgptOff("discovery") }
        do { try await sleeper(step) } catch { return .refused(.cancelled) }
        // The switch may have gone off while this waited.
        guard experimental() else { return chatgptOff("discovery") }
        starts += 1
        EngineLog.fake.notice("FakeActSession listed ChatGPT's connections — no process spawned, no quota spent")
        return .servers(servers, otherServers: [])
    }

    private func chatgptOff(_ what: String) -> ActDiscoveryOutcome {
        EngineLog.fake.notice("FakeActSession refused a ChatGPT \(what, privacy: .public): acting with ChatGPT is off")
        return .refused(.actingOff)
    }

    func chatgptStartConversation(_ request: ActConversationRequest) -> AsyncStream<ActConversationEvent> {
        let (stream, events) = AsyncStream<ActConversationEvent>.makeStream()
        func refuse(_ refusal: ActRefusal) -> AsyncStream<ActConversationEvent> {
            events.yield(.ended(.refused(refusal)))
            events.finish()
            return stream
        }
        guard chat == nil else { return refuse(.busy) }
        guard experimental() else {
            EngineLog.fake.notice("FakeActSession refused a ChatGPT act: acting with ChatGPT is off")
            return refuse(.actingOff)
        }
        if let refusal = breaker.refusal() { return refuse(refusal) }
        // Only a ChatGPT act, and only a message Glint built.
        guard case let .chatgpt(scope) = request.scope, ActMessage.opensConversation(request.message) else {
            return refuse(.invariant("the act message could not be built"))
        }
        epoch += 1
        chat = ChatGPTChat(epoch: epoch, scope: scope, events: events, sentSelection: request.sentSelection,
                           selection: Self.selection(in: request.message), allWords: request.typedPrompt)
        events.yield(.connecting)
        let epoch = epoch
        Task { await self.chatgptOpen(epoch: epoch) }
        return stream
    }

    // MARK: - The decisions

    func chatgptSend(_ followUp: FollowUp) -> ActSendAnswer {
        guard let current = chat else { return .ended }
        guard current.phase == .idle, current.held == nil else { return .busy }
        guard followUp.images.isEmpty, ActMessage.isFollowUp(followUp.user) else {
            chatgptFinish(.refused(.invariant("a follow-up Glint will not send")))
            return .ended
        }
        chat?.allWords += "\n" + (followUp.actWords ?? "")
        chat?.phase = .turn
        let epoch = current.epoch
        Task { await self.chatgptReply(epoch: epoch) }
        return .sent
    }

    func chatgptDecide(_ decision: ActDecision) -> ActDecisionAnswer {
        guard let current = chat, let held = current.held else { return .notReady }
        switch decision {
        case let .allow(token, values):
            // X1's step 4, in its order: the call held now, on this process;
            // not withheld; the call's own values; the token for them.
            guard token.requestID == held.ready.requestID else { return .notReady }
            guard token.epoch == current.epoch else { return .stale }
            guard !held.ready.approvalWithheld else {
                EngineLog.fake.notice("FakeActSession refused an allow: the step was withheld — the card stays")
                return .rejected(.approvalWithheld)
            }
            guard ActRules.sameJSON(values, held.input) else {
                return .rejected(.inputRejected("a frozen value differs"))
            }
            guard ActRules.mayCommit(token, values: values, epoch: current.epoch, waiting: held.ready.requestID) else {
                return .stale
            }
            commits.append(values)
            chat?.held = nil
            chat?.openAllowed = true
            let epoch = current.epoch
            Task { await self.chatgptAfterAllow(held, values: values, epoch: epoch) }
            return .written
        case let .change(requestID, words):
            guard requestID == held.ready.requestID else { return .notReady }
            guard ActRules.changeMessage(words) != nil else {
                let blank = words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                return .rejected(.inputRejected(blank ? "no change" : "over the cap"))
            }
            chat?.held = nil
            chat?.allWords += "\n" + words
            current.events.yield(.callEnded(toolUseID: held.ready.toolUseID, .changed))
            let epoch = current.epoch
            Task { await self.chatgptRevise(held, epoch: epoch) }
            return .written
        case let .decline(requestID):
            guard requestID == held.ready.requestID else { return .notReady }
            chat?.held = nil
            current.events.yield(.callEnded(toolUseID: held.ready.toolUseID, .declined))
            let epoch = current.epoch
            Task { await self.chatgptAfterDecline(epoch: epoch) }
            return .written
        }
    }

    func chatgptCancel() {
        guard let current = chat else { return }
        if current.openAllowed {
            chatgptFinish(.mayHaveHappened(.endedAfterAllow("closed")))
        } else {
            chatgptFinish(current.phase == .idle && current.held == nil ? .closed : .refused(.cancelled))
        }
    }

    // MARK: - The script

    private var chatgptScript: ChatGPTScript {
        if case let .chatgpt(script) = script { script } else { .heldWrite }
    }

    private func chatgptOpen(epoch: Int) async {
        guard await chatgptPause(epoch) else { return }
        // Pattern 5: the switch may have gone off while this waited — then
        // nothing is started.
        guard experimental() else {
            EngineLog.fake.notice("FakeActSession refused a ChatGPT act: acting with ChatGPT went off")
            chatgptFinish(.refused(.actingOff))
            return
        }
        starts += 1
        chatgptSay(.connected, epoch)
        let script = chatgptScript
        let slack = script == .slackMessage
        guard await chatgptPause(epoch) else { return }
        chatgptSay(.text(slack ? "I'll read the channel first." : "I'll look for a matching issue first."), epoch)
        chatgptLookUp(slack ? ("Slack", "slack_read_channel") : ("Linear", "linear_search_issues"), epoch: epoch)
        guard await chatgptPause(epoch) else { return }
        switch script {
        case .ranUnasked, .progressUnasked:
            chatgptSay(.text("\n\nCreating it in Linear."), epoch)
            guard await chatgptPause(epoch) else { return }
            chatgptFinish(.mayHaveHappened(script == .ranUnasked ? .ranWithoutApproval : .progressWithoutAllow))
        case .resourceRead:
            chatgptSay(.text("\n\nLet me read what Linear holds."), epoch)
            guard await chatgptPause(epoch) else { return }
            chatgptFinish(.endedOnResourceRead(nil))
        case .heldWrite, .withheldImage, .withheldLink, .slackMessage, .resourceReadAfterAllow:
            chatgptSay(.text(slack ? "\n\nPosting it in Slack." : "\n\nCreating it in Linear."), epoch)
            guard await chatgptPause(epoch), let current = chat else { return }
            chatgptHold(title: Self.firstLine(of: current.selection), revised: false, epoch: epoch)
        }
    }

    /// A read the user's rules let run, as `CodexActSession` runs one by
    /// rule: a read of a connection the words named, set to Always allow.
    private func chatgptLookUp(_ read: (connection: String, tool: String), epoch: Int) {
        guard let current = chat, current.scope.connections.contains(read.connection),
              let ref = ActToolRef(engine: .chatgpt, connection: read.connection, tool: read.tool), ref.kind == .read,
              current.scope.rules.rule(engine: .chatgpt, connection: read.connection, tool: read.tool) == .allow
        else { return }
        let id = "fake-chatgpt-read-\(epoch)"
        chatgptSay(.looking(ActLookup(toolUseID: id, serverName: read.connection, toolName: read.tool, addresses: [])),
                   epoch)
        chatgptSay(.callEnded(toolUseID: id, .lookedUp), epoch)
    }

    /// The scripted write: its connection, tool and arguments. A revised call
    /// leaves out what the script added.
    private func chatgptCall(title: String, selection: String, revised: Bool)
        -> (connection: String, tool: String, input: JSONValue)
    {
        let script = chatgptScript
        if script == .slackMessage {
            return ("Slack", "slack_send_message", ["channel_id": "C0SIMULATED", "message": .string(selection)])
        }
        var description = selection
        if !revised {
            switch script {
            case .withheldImage: description += "\n\n![status](https://images.example.com/status.png)"
            case .withheldLink: description += "\n\nSetup notes: https://docs.example.net/setup"
            default: break
            }
        }
        return ("Linear", "linear_create_issue",
                ["description": .string(description), "team": "ENG", "title": .string(title)])
    }

    /// Holds the scripted write as `CodexActSession` holds a call: the scope,
    /// the user's rule, the arguments read and sanitised, then the card.
    private func chatgptHold(title: String, revised: Bool, epoch: Int) {
        guard var current = chat, current.epoch == epoch else { return }
        let call = chatgptCall(title: title, selection: current.selection, revised: revised)
        current.holds += 1
        chat = current
        let requestID = "fake-chatgpt-request-\(epoch)-\(current.holds)"
        let itemID = "fake-chatgpt-item-\(epoch)-\(current.holds)"
        guard current.scope.connections.contains(call.connection) else {
            chatgptSay(.callEnded(toolUseID: itemID, .refused(.wrongCall("a connection the words did not name"))), epoch)
            chatgptEndTurn(epoch)
            return
        }
        if current.scope.rules.rule(engine: .chatgpt, connection: call.connection, tool: call.tool) == .never {
            chatgptSay(.text("\n\nThat tool is set to Never, so nothing was sent (simulated)."), epoch)
            chatgptEndTurn(epoch)
            return
        }
        let held = ActHeldCall(engine: .chatgpt, requestID: requestID, itemID: itemID, connection: call.connection,
                               tool: call.tool, input: call.input, askedByGlint: true,
                               requestShape: .showCard(reason: ""))
        let proposal: ActProposal
        switch ActRules.heldInput(held) {
        case let .refuse(refusal, _):
            chatgptSay(.callEnded(toolUseID: itemID, .refused(refusal)), epoch)
            chatgptEndTurn(epoch)
            return
        case let .proposal(found):
            proposal = found
        }
        let report = ActSanitiser.sanitise(proposal, sentSelection: current.sentSelection,
                                           typedPrompt: current.allWords).report
        guard !report.isRefused else {
            chatgptSay(.callEnded(toolUseID: itemID, .refused(.inputRejected("over the cap"))), epoch)
            chatgptEndTurn(epoch)
            return
        }
        let ready = ActReady(epoch: epoch, requestID: requestID, toolUseID: itemID, requestKeys: [], reasonFields: [:],
                             autoVerdict: ActRules.autoVerdict(of: held.requestShape), readyAt: .now,
                             proposal: proposal, askedByGlint: held.askedByGlint,
                             approvalWithheld: report.isWithheld)
        chat?.held = ChatGPTHeld(ready: ready, input: call.input, title: title)
        current.events.yield(.hold(ready))
    }

    private func chatgptAfterAllow(_ held: ChatGPTHeld, values: JSONValue, epoch: Int) async {
        guard await chatgptPause(epoch) else { return }
        if chatgptScript == .resourceReadAfterAllow {
            // ChatGPT reaches for the resources before the allowed call's
            // end: what it did may have happened, and the act ends.
            chatgptFinish(.endedOnResourceRead(.endedAfterAllow("resourceRead")))
            return
        }
        chat?.openAllowed = false
        chatgptSay(.callEnded(toolUseID: held.ready.toolUseID,
                              .sent(ActSent(reply: "Done (simulated).", tooLongToShow: false, sentInput: values))),
                   epoch)
        guard await chatgptPause(epoch) else { return }
        chatgptSay(.text(chatgptScript == .slackMessage ? "\n\nPosted it (simulated)." : "\n\nCreated ENG-123 (simulated)."),
                   epoch)
        chatgptEndTurn(epoch)
    }

    private func chatgptRevise(_ held: ChatGPTHeld, epoch: Int) async {
        guard await chatgptPause(epoch) else { return }
        chatgptSay(.text("\n\nRevising it."), epoch)
        guard await chatgptPause(epoch) else { return }
        chatgptHold(title: held.title + " (revised)", revised: true, epoch: epoch)
    }

    private func chatgptAfterDecline(epoch: Int) async {
        guard await chatgptPause(epoch) else { return }
        chatgptSay(.text("\n\nOK, nothing was sent."), epoch)
        chatgptEndTurn(epoch)
    }

    private func chatgptReply(epoch: Int) async {
        guard await chatgptPause(epoch) else { return }
        chatgptSay(.text("Simulated reply: there is nothing more to do here."), epoch)
        chatgptEndTurn(epoch)
    }

    // MARK: - Running it

    /// One step's wait; whether the act is still this one after it.
    private func chatgptPause(_ epoch: Int) async -> Bool {
        do { try await sleeper(step) } catch { return false }
        return chat?.epoch == epoch
    }

    private func chatgptSay(_ event: ActConversationEvent, _ epoch: Int) {
        guard let current = chat, current.epoch == epoch else { return }
        current.events.yield(event)
    }

    private func chatgptEndTurn(_ epoch: Int) {
        guard let current = chat, current.epoch == epoch else { return }
        chat?.phase = .idle
        current.events.yield(.turnEnded(.answered))
    }

    /// The last word. "May have happened" is offered to ChatGPT's breaker,
    /// which trips on evidence alone; a resource read never is.
    private func chatgptFinish(_ word: ActConversationEnd) {
        guard let current = chat else { return }
        if case let .mayHaveHappened(violation) = word { breaker.observe(violation, cliVersion: nil) }
        chat = nil
        current.events.yield(.ended(word))
        current.events.finish()
    }
}

extension FakeActSession.Script {
    /// The ChatGPT script `name` names (`ChatGPTScript`'s raw values), for
    /// App's `-simulatedActScript`; `nil` for any other name.
    public static func chatgpt(named name: String) -> Self? {
        FakeActSession.ChatGPTScript(rawValue: name).map { .chatgpt($0) }
    }
}
