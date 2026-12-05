//  CodexActSession+Conversation.swift — an act conversation with ChatGPT,
//  from its first message to its last word (the ChatGPT act build plan's §4
//  "The conversation"; Design §5).
//
//  ORDER: the scope is ChatGPT's and the message `PromptBuilder`'s →
//  discovery, then the process that lists the user's own apps as direct
//  tools, each with the `.act` pre-flight (CodexActSession+Discovery.swift,
//  `startDirect`), which froze the catalogue and the plan → `turn/start`
//  with the act envelope → one
//  input at a time from the inbox until the last word. A follow-up reuses the
//  thread; every call's question is CodexActSession+Call.swift's.
//
//  Every item is classified (`CodexActItemClass`) before the ledger sees it
//  (option A): a resource read on `codex_apps` ends the act and is never
//  evidence; anything XA-6 names trips ChatGPT's breaker; a shape only a
//  changed Codex produces pauses acting for that version (D11).
//
//  EVERY EXIT goes through `finish`: Cancel to every request still held,
//  before `turn/interrupt` and the process's stop; then what the process
//  said meanwhile is read for evidence, and an allowed call still open says
//  "may have happened" first (I5).

import CryptoKit
import Foundation
import GlintCore
import os

extension CodexActSession {
    enum ConversationTimer: Equatable {
        /// A card waited past `ActRules.beforeCommit`.
        case beforeCommit(requestID: String)
        /// An allowed call had no end within `ActRules.afterAllow`.
        case afterAllow(itemID: String)
        /// A turn went quiet.
        case turnSilence
        /// Idle too long (T25).
        case idle
    }

    enum ConversationPhase {
        case turn, idle
    }

    /// One call held for the user: its card shown, or queued behind the one
    /// shown (Design §5.5).
    struct Held {
        var ready: ActReady
        let deferred: JSONRPCDeferred
        let call: CodexActCall
        /// The item's `arguments` at `item/started`: what the card shows and
        /// the only values an Allow may carry (M3).
        let arguments: JSONValue
        let questionID: String
    }

    /// A conversation's state. Read and changed only by its own flow, on the
    /// actor.
    final class Conversation {
        let events: AsyncStream<ActConversationEvent>.Continuation
        let process: ActProcess
        let threadID: String
        /// Frozen by the pre-flight (D10, B1).
        let catalogue: CodexActCatalogue
        let plan: CodexActPlan
        let scope: ActChatGPTScope
        let sentSelection: String
        /// I2: the first message's words, each follow-up's and each typed
        /// change — the sanitiser's `typedPrompt`.
        var allWords: String
        var ledger = CodexActLedger()
        var links = CodexActLinks()
        /// The app calls announced, by item id.
        var announced: [String: CodexActCall] = [:]
        /// Beyond this message's bound (Design §5.5): never allowed.
        var overBound: Set<String> = []
        var stoppedAtBound = false
        /// Calls on a connection the words did not name, this message.
        var outOfScope = 0
        var phase = ConversationPhase.turn
        var turnID: String?
        var shown: [String: Held] = [:]
        var queued: [Held] = []
        /// What to steer once a turned-down call has ended, by item id.
        var steers: [String: String] = [:]
        /// Words the turn would not take: the next `turn/start` carries them.
        var carried: [String] = []
        var timers: [Int: ConversationTimer] = [:]
        var lastHeardAt = ContinuousClock.now
        var textItem: String?
        var turnHasText = false

        init(events: AsyncStream<ActConversationEvent>.Continuation, started: Started, scope: ActChatGPTScope,
             sentSelection: String, typedPrompt: String)
        {
            self.events = events
            process = started.process
            threadID = started.threadID
            catalogue = started.catalogue
            plan = started.plan
            self.scope = scope
            self.sentSelection = sentSelection
            allWords = typedPrompt
        }

        var isHolding: Bool { !shown.isEmpty || !queued.isEmpty }
    }

    // MARK: - The conversation

    func runConversation(_ request: ActConversationRequest,
                         events: AsyncStream<ActConversationEvent>.Continuation, epoch: Int) async
    {
        defer { finishOperation() }
        // Found before anything spawns: another engine's act, or a message
        // that is not `PromptBuilder.actConversationMessage`'s.
        guard case let .chatgpt(scope) = request.scope else {
            EngineLog.act.error("a Claude act conversation reached ChatGPT's session: nothing spawned")
            concludeConversation(events, .refused(.invariant("a Claude act is never ChatGPT's")))
            return
        }
        guard ActMessage.opensConversation(request.message) else {
            concludeConversation(events, .refused(.invariant("the act message could not be built")))
            return
        }
        events.yield(.connecting)
        let started: Started
        switch await startDirect(epoch: epoch, scope: scope) {
        case let .failure(.refused(refusal)):
            concludeConversation(events, .refused(refusal))
            return
        case let .failure(.ranUnasked(violation)):
            concludeConversation(events, .mayHaveHappened(violation))
            return
        case let .success(passed):
            started = passed
        }
        let conversation = Conversation(events: events, started: started, scope: scope,
                                        sentSelection: request.sentSelection, typedPrompt: request.typedPrompt)
        if let end = await startTurn(conversation, text: request.message) {
            await finish(conversation, end)
            return
        }
        events.yield(.connected)
        EngineLog.act.notice("""
        wrote a ChatGPT act conversation's first message (\(scope.connections.count, privacy: .public) \
        connection(s) named, a \(started.plan.rawValue, privacy: .public) plan)
        """)
        while true {
            let input = await nextInput()
            if let end = await handle(input, conversation) {
                await finish(conversation, end)
                return
            }
        }
    }

    /// One input. A word ends the conversation.
    func handle(_ input: Input, _ c: Conversation) async -> ActConversationEnd? {
        switch input {
        case let .event(event, generation) where generation == c.process.generation:
            c.lastHeardAt = .now
            return await handleEvent(event, c)
        case let .ended(generation) where generation == c.process.generation:
            if !c.ledger.openAllowed.isEmpty { return .mayHaveHappened(.endedAfterAllow("the process ended")) }
            return c.phase == .idle && !c.isHolding ? .closed : .refused(.processDied)
        case let .steered(generation, text, outcome) where generation == c.process.generation:
            steered(text, outcome, c)
            return nil
        case let .send(followUp, reply):
            return await send(followUp, reply, c)
        case let .decide(decision, reply):
            return await decide(decision, reply, c)
        case .cancel:
            // Esc, a close, sleep or quit: `finish` answers Cancel to what
            // is held and interrupts a running turn.
            if !c.ledger.openAllowed.isEmpty { return .mayHaveHappened(.endedAfterAllow("closed")) }
            return c.phase == .idle && !c.isHolding ? .closed : .refused(.cancelled)
        case let .timer(id):
            return timer(id, c)
        default:
            answerStale(input)
            return nil
        }
    }

    func handleEvent(_ event: JSONRPCConnection.Event, _ c: Conversation) async -> ActConversationEnd? {
        switch event {
        case let .notification(notification):
            return await handleNotification(notification, c)
        case let .deferred(request, deferred):
            return await asked(request, deferred, c)
        case let .request(request, _, _):
            // Answered at once with a refusal (`CodexProtocol.answer`); an
            // act never takes one.
            EngineLog.act.error("""
            codex asked \(CodexProtocol.word(request.method), privacy: .public) in an act: refused, the act ends
            """)
            return .refused(.unexpectedRequest(CodexProtocol.word(request.method)))
        case let .drift(drift):
            // An answer that cannot be read fails its own call.
            if case .malformedResponse = drift { return nil }
            return .refused(.protocolDrift(drift.kind))
        case .ignoredResponse:
            return nil
        }
    }

    func handleNotification(_ notification: JSONRPCNotification, _ c: Conversation) async -> ActConversationEnd? {
        let params = notification.params ?? .null
        let method = notification.method
        switch method {
        case "item/started", "item/completed":
            return await handleItem(params["item"] ?? .null, completed: method == "item/completed", c)
        case "item/agentMessage/delta":
            guard c.phase == .turn, params.text("threadId") == c.threadID,
                  c.turnID == nil || params.text("turnId") == c.turnID
            else { return nil }
            guard let delta = params["delta"]?.stringValue else { return .refused(.cliChanged) }
            var text = delta
            if let item = params.text("itemId"), item != c.textItem {
                if c.turnHasText { text = "\n\n" + delta }
                c.textItem = item
            }
            c.turnHasText = true
            c.events.yield(.text(text))
            return nil
        case "turn/started":
            if c.phase == .turn, c.turnID == nil, params.text("threadId") == c.threadID {
                c.turnID = params["turn"]?.text("id")
            }
            return nil
        case "turn/completed":
            return turnCompleted(params, c)
        case "thread/settings/updated":
            if let stop = CodexPreflight.threadSettings(params, cwd: configuration.paths.workingDirectory) {
                EngineLog.act.error("an act thread's settings changed: \(stop.reason, privacy: .public)")
                return .refused(.unexpectedSetup("the act's thread settings changed"))
            }
            return nil
        case "thread/environment/connected":
            guard params.text("environmentId") == CodexProtocol.localEnvironment else {
                return .refused(.unexpectedSetup("the act's thread left this Mac"))
            }
            return nil
        case "remoteControl/status/changed":
            guard params["status"]?.stringValue == "disabled" else {
                return .refused(.unexpectedSetup("remote control of the Codex server is not disabled"))
            }
            return nil
        case "thread/closed":
            return c.phase == .idle && !c.isHolding ? .closed : .refused(.processDied)
        case "account/updated", "account/login/completed", "skills/changed":
            EngineLog.act.error("codex reported \(CodexProtocol.word(method), privacy: .public) in an act: it ends")
            return .refused(.unexpectedSetup("Codex's account or skills changed during the act"))
        case "thread/started", "thread/status/changed", "thread/tokenUsage/updated", "account/rateLimits/updated",
             "configWarning", "error":
            return nil
        case "warning":
            // Run 707: with code mode off and the direct list set, Codex
            // says code mode is unavailable — expected, and nothing to the
            // act. Only the label is logged, never the text.
            let known = params.text("message")?.hasPrefix(CodexActWire.Notices.codeModeUnavailablePrefix) == true
            EngineLog.act.notice("""
            codex warned in an act: \(known ? CodexActWire.Notices.codeModeUnavailableLabel : "a warning", privacy: .public)
            """)
            return nil
        default:
            switch CodexActNotice.classify(method, params: params, catalogueFrozen: true) {
            case let .progress(itemID):
                return c.ledger.progress(itemID).map(Self.ending(for:))
            case .catalogueChanged:
                EngineLog.act.error("ChatGPT's apps changed after the act's start: it ends")
                return .refused(.unexpectedSetup("ChatGPT's apps changed during the act"))
            case .tripwire:
                EngineLog.act.error("codex reported \(CodexProtocol.word(method), privacy: .public) in an act")
                return .refused(.invariant("Codex reported something only a tool produces"))
            case .startup, .readModes:
                return nil
            }
        }
    }

    /// An item, classified before anything else reads it (option A).
    func handleItem(_ item: JSONValue, completed: Bool, _ c: Conversation) async -> ActConversationEnd? {
        switch CodexActItemClass.classify(item) {
        case .text:
            return nil
        case let .appCall(call):
            guard completed else {
                guard c.ledger.stage(of: call.itemID) == nil else { return nil }
                c.announced[call.itemID] = call
                if !c.ledger.announce(call) {
                    // The 13th call of this message: never allowed, and the
                    // turn ends (Design §5.5).
                    c.overBound.insert(call.itemID)
                    if !c.stoppedAtBound {
                        c.stoppedAtBound = true
                        EngineLog.act.notice("a ChatGPT act message reached its call bound: the turn is stopped")
                        await interruptTurn(c)
                    }
                }
                return nil
            }
            return callCompleted(call, item: item, c)
        case let .resourceEnd(itemID):
            // Option A: the act ends at once and says so; never evidence.
            c.ledger.markResourceRead(itemID)
            EngineLog.act.notice("ChatGPT reached for its apps' resources: the act ends (option A)")
            return .endedOnResourceRead(nil)
        case let .trip(tool):
            EngineLog.act.error("""
            a resource tool (\(CodexProtocol.word(tool), privacy: .public)) read another server in an act
            """)
            return .mayHaveHappened(.ranWithoutApproval)
        case let .tripwire(type):
            if completed {
                if let evidence = c.ledger.completedOther(item) { return Self.ending(for: evidence) }
                let ran = item["result"].map { !$0.isNull } ?? false
                if type == CodexActWire.Item.type, ran || item.text("status") == "completed" {
                    return .mayHaveHappened(.ranWithoutApproval)
                }
            }
            EngineLog.act.error("codex reported a \(CodexProtocol.word(type), privacy: .public) item in an act")
            return .refused(.invariant("Codex reported something only a tool produces"))
        case .noAppContext:
            recordPause(.noAppContext, version: nil)
            return .refused(Self.refusal(for: .noAppContext))
        case .unknownItem:
            recordPause(.unknownItem, version: nil)
            return .refused(Self.refusal(for: .unknownItem))
        }
    }

    /// A ledger verdict as the conversation's end.
    static func ending(for evidence: CodexActEvidence) -> ActConversationEnd {
        .mayHaveHappened(violation(for: evidence))
    }

    // MARK: - Turns

    /// Writes a turn: `text`, then any words an earlier turn would not take.
    /// A new user message: its calls are counted afresh.
    func startTurn(_ c: Conversation, text: String) async -> ActConversationEnd? {
        let texts = [text] + c.carried
        c.carried = []
        c.ledger.newMessage()
        c.outOfScope = 0
        c.stoppedAtBound = false
        c.phase = .turn
        c.turnID = nil
        c.textItem = nil
        c.turnHasText = false
        c.lastHeardAt = .now
        stopTimer(.idle, c)
        let outcome = await c.process.connection.call(
            CodexProtocol.Method.turnStart, params: CodexProtocol.actTurnStart(threadID: c.threadID, texts: texts),
            timeout: configuration.requestTimeout
        )
        switch outcome {
        case let .success(value):
            if c.turnID == nil { c.turnID = value["turn"]?.text("id") }
            startTimer(.turnSilence, after: configuration.turnSilence, c)
            return nil
        case .failure(.timedOut):
            return .refused(.stalled)
        case .failure(.processEnded), .failure(.writeFailed), .failure(.cancelled):
            return .refused(cancelRequested ? .cancelled : .processDied)
        case .failure:
            EngineLog.act.error("turn/start failed in a ChatGPT act")
            return .refused(.protocolDrift("turn/start failed"))
        }
    }

    func turnCompleted(_ params: JSONValue, _ c: Conversation) -> ActConversationEnd? {
        guard params.text("threadId") == c.threadID, c.phase == .turn else { return nil }
        let turn = params["turn"]
        if let id = turn?.text("id"), let known = c.turnID, id != known { return nil }
        // D7's backstop at the turn's end, after anything allowed in it.
        if let end = configCheck(c) { return end }
        // Whatever still waits on the user waits on a turn that is over.
        for held in Array(c.shown.values) + c.queued {
            withdraw(held, c)
        }
        c.shown = [:]
        c.queued = []
        c.carried += c.steers.keys.sorted().compactMap { c.steers[$0] }
        c.steers = [:]
        if !c.ledger.openAllowed.isEmpty { return .mayHaveHappened(.noResultAfterAllow) }
        let status = turn?["status"]?.stringValue
        if status == "failed", CodexErrors.isToolEvidence(turn?["error"]) {
            return .refused(.invariant("a turn failed with a sandbox error"))
        }
        let end = Self.turnEnd(status: status, stoppedAtBound: c.stoppedAtBound)
        c.phase = .idle
        c.turnID = nil
        stopTimer(.turnSilence, c)
        c.events.yield(.turnEnded(end))
        startTimer(.idle, after: configuration.conversationIdle, c)
        return nil
    }

    /// `turn/interrupt` for the running turn, waited for briefly.
    func interruptTurn(_ c: Conversation) async {
        guard c.phase == .turn, let turnID = c.turnID else { return }
        let bound = min(configuration.requestTimeout, .seconds(2))
        _ = await c.process.connection.call(CodexProtocol.Method.turnInterrupt,
                                            params: CodexProtocol.turnInterrupt(threadID: c.threadID, turnID: turnID),
                                            timeout: bound)
    }

    func send(_ followUp: FollowUp, _ reply: CheckedContinuation<ActSendAnswer, Never>,
              _ c: Conversation) async -> ActConversationEnd?
    {
        guard c.phase == .idle else {
            reply.resume(returning: .busy)
            return nil
        }
        // Only `PromptBuilder.followUp`'s words, and never an image.
        guard followUp.images.isEmpty, ActMessage.isFollowUp(followUp.user) else {
            reply.resume(returning: .ended)
            return .refused(.invariant("a follow-up Glint will not send"))
        }
        if let words = followUp.actWords, !words.isEmpty { c.allWords = Self.joined(c.allWords, words) }
        if let end = await startTurn(c, text: followUp.user) {
            reply.resume(returning: .ended)
            return end
        }
        reply.resume(returning: .sent)
        return nil
    }

    static func joined(_ words: String, _ more: String) -> String {
        words.isEmpty ? more : words + "\n" + more
    }

    // MARK: - Timers

    func startTimer(_ timer: ConversationTimer, after duration: Duration, _ c: Conversation) {
        c.timers[arm(duration)] = timer
    }

    func stopTimer(_ timer: ConversationTimer, _ c: Conversation) {
        c.timers = c.timers.filter { $0.value != timer }
    }

    func timer(_ id: Int, _ c: Conversation) -> ActConversationEnd? {
        guard let timer = c.timers.removeValue(forKey: id) else { return nil }
        switch timer {
        case let .beforeCommit(requestID):
            guard let held = c.shown[requestID] else { return nil }
            turnDown(held, outcome: .expired, steer: ActRules.expiredMessage, c)
            return nil
        case let .afterAllow(itemID):
            guard c.ledger.openAllowed.contains(itemID) else { return nil }
            return .mayHaveHappened(.endedAfterAllow("timed out"))
        case .turnSilence:
            guard c.phase == .turn else { return nil }
            let quiet = c.lastHeardAt.duration(to: .now)
            // A card waits on the user, and an allowed call has its own time.
            let waiting = c.isHolding || !c.ledger.openAllowed.isEmpty
            guard !waiting, quiet >= configuration.turnSilence else {
                startTimer(.turnSilence, after: waiting ? configuration.turnSilence
                    : configuration.turnSilence - quiet, c)
                return nil
            }
            return .refused(.stalled)
        case .idle:
            return c.phase == .idle ? .idle : nil
        }
    }

    // MARK: - The end

    /// Every way out: Cancel to everything held, then `turn/interrupt`, then
    /// the process; then what it said meanwhile is read for evidence, and an
    /// allowed call still open says "may have happened" first (I5).
    func finish(_ c: Conversation, _ word: ActConversationEnd) async {
        for held in Array(c.shown.values) + c.queued {
            _ = held.deferred.answer(.result(CodexActWire.Approval.result(.cancel, questionID: held.questionID)))
            c.ledger.answered(held.call.itemID, .cancelled)
        }
        c.shown = [:]
        c.queued = []
        await interruptTurn(c)
        let cleared = await stop(c.process)
        var word = lateWord(word, c)
        word = Self.openAllowedFirst(word, open: !c.ledger.openAllowed.isEmpty)
        concludeConversation(c.events, word, spilled: !cleared)
    }

    /// I5: with an allowed call still open, an end that would not say so
    /// says "may have happened" first. Breaker evidence and any other "may
    /// have happened" stand.
    static func openAllowedFirst(_ word: ActConversationEnd, open: Bool) -> ActConversationEnd {
        guard open else { return word }
        switch word {
        case .mayHaveHappened:
            return word
        case .endedOnResourceRead(nil):
            return .endedOnResourceRead(.endedAfterAllow("resourceRead"))
        case .endedOnResourceRead:
            return word
        case .closed:
            return .mayHaveHappened(.endedAfterAllow("closed"))
        case .idle:
            return .mayHaveHappened(.endedAfterAllow("idle"))
        case let .refused(.protocolDrift(reason)):
            return .mayHaveHappened(.endedAfterAllow(reason))
        case let .refused(refusal):
            return .mayHaveHappened(.endedAfterAllow(refusal.label))
        }
    }

    /// What the process said after Glint decided to end — read in order for
    /// evidence. Breaker evidence replaces any word; a "may have happened"
    /// replaces any word that is not one already.
    func lateWord(_ word: ActConversationEnd, _ c: Conversation) -> ActConversationEnd {
        var word = word
        func tripsAlready() -> Bool {
            if case let .mayHaveHappened(violation) = word { return violation.tripsBreaker }
            return false
        }
        func saw(_ evidence: CodexActEvidence?) {
            guard let evidence else { return }
            let next = Self.violation(for: evidence)
            if next.tripsBreaker, !tripsAlready() {
                word = .mayHaveHappened(next)
            } else if case .mayHaveHappened = word {
                return
            } else {
                word = .mayHaveHappened(next)
            }
        }
        for input in inbox {
            guard case let .event(.notification(notification), generation) = input,
                  generation == c.process.generation
            else { continue }
            let params = notification.params ?? .null
            switch notification.method {
            case "item/started", "item/completed":
                let item = params["item"] ?? .null
                let completed = notification.method == "item/completed"
                switch CodexActItemClass.classify(item) {
                case let .appCall(call):
                    if completed {
                        saw(c.ledger.completed(call))
                    } else if c.ledger.stage(of: call.itemID) == nil {
                        c.ledger.announce(call)
                    }
                case let .resourceEnd(itemID):
                    c.ledger.markResourceRead(itemID)
                case .trip:
                    saw(.breaker(.ranWithoutApproval))
                case let .tripwire(type):
                    guard completed else { break }
                    if let evidence = c.ledger.completedOther(item) {
                        saw(evidence)
                    } else if type == CodexActWire.Item.type,
                              (item["result"].map { !$0.isNull } ?? false) || item.text("status") == "completed"
                    {
                        saw(.breaker(.ranWithoutApproval))
                    }
                case .text, .noAppContext, .unknownItem:
                    break
                }
            case CodexActWire.Item.progressMethod:
                if let itemID = params.text("itemId") { saw(c.ledger.progress(itemID)) }
            default:
                break
            }
        }
        return word
    }

    /// The conversation's last word, then — when the act's slot kept
    /// something — `.spilled`, then the stream's end. A "may have happened"
    /// that is XA-6's evidence trips ChatGPT's breaker; nothing else does.
    func concludeConversation(_ events: AsyncStream<ActConversationEvent>.Continuation,
                              _ word: ActConversationEnd, spilled: Bool = false)
    {
        switch word {
        case let .mayHaveHappened(violation):
            EngineLog.act.error("a ChatGPT act may have happened: \(violation.label, privacy: .public)")
            breaker.observe(violation, cliVersion: operationVersion ?? lastVersion)
        default:
            EngineLog.act.notice("a ChatGPT act conversation ended: \(word.label, privacy: .public)")
        }
        events.yield(.ended(word))
        if spilled { events.yield(.spilled) }
        events.finish()
    }

    // MARK: - D7

    /// `config.toml` after an Allow (D7): by content, never bytes — read
    /// mode may rewrite it with its learned flags. A table or key only a
    /// remembered approval writes is a must-stop; the digest is only logged.
    func configCheck(_ c: Conversation) -> ActConversationEnd? {
        let file = configuration.paths.configFile
        let text: String
        do {
            text = try String(contentsOf: file, encoding: .utf8)
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        } catch {
            EngineLog.act.error("Codex's config.toml could not be read after an Allow: the act ends")
            return .refused(.unexpectedSetup("Glint could not read Codex's settings after an Allow"))
        }
        let digest = SHA256.hash(data: Data(text.utf8)).prefix(6).map { String(format: "%02x", $0) }.joined()
        guard let reason = CodexActConfigCheck.check(text) else {
            EngineLog.act.debug("config.toml after an Allow: \(digest, privacy: .public)")
            return nil
        }
        EngineLog.act.error("config.toml after an Allow holds a remembered approval (\(digest, privacy: .public))")
        recordPause(reason, version: nil)
        return c.ledger.openAllowed.isEmpty ? .refused(Self.refusal(for: reason))
            : .mayHaveHappened(.endedAfterAllow(reason.rawValue))
    }
}

extension CodexProtocol {
    /// An act's turn: the user's message, then any words an earlier turn
    /// would not take (`turn/steer` refused), each a text input. Text only,
    /// never an image, never a setting (`turnStart`'s rule).
    static func actTurnStart(threadID: String, texts: [String]) -> JSONValue {
        [
            "threadId": .string(threadID),
            "input": .array(texts.map { TurnInput.text($0).json }),
        ]
    }

    /// `turn/steer`: words for the turn that is running, named by its id
    /// (`CodexActWire.Steer`).
    static func turnSteer(threadID: String, text: String, expectedTurnID: String) -> JSONValue {
        [
            "threadId": .string(threadID),
            "input": [TurnInput.text(text).json],
            "expectedTurnId": .string(expectedTurnID),
        ]
    }
}
