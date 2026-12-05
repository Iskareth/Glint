//  ClaudeActSession+Conversation.swift — an act conversation on the official
//  `claude` CLI (the owner's block of 2026-11-12; the build spec §1.2, as the
//  M1 measurement of the same day corrected it, ENGINES §4e).
//
//  ONE PROCESS FOR THE CONVERSATION'S LIFE. Spawned at ⏎ — `/clear`, its
//  `init` through the act invariant (`checkConversation`) — it takes the first
//  message, then every follow-up while it is idle, and it is the session's one
//  operation until the popover closes, Esc, sleep or quit, its idle timeout or
//  its death. Its phases: connecting → turn ⇄ idle → ended.
//
//  WHAT CLAUDE DOES IN A TURN is read off the stream and judged by the ledger
//  (`CallLedger`): Claude's words stream as `.text` (from the deltas alone —
//  `--include-partial-messages`, M1 f — never the assistant message's text
//  again); a read the user's rules allow runs unasked (M1 a) and shows as a
//  step; every other call reaches Glint as `can_use_tool` and is held at the
//  gate (`ActRules.conversationGate`) for the card. The user's answer is a
//  decision: allow with the card's values (`fit`, then `allow` with
//  `updatedInput`), a typed change or a decline — both a deny WITHOUT
//  interrupt, so the turn and the process go on and Claude reads why (M1 b).
//  Holds come one at a time (M1 d), and the ledger keeps any number. An `init`
//  arrives after every message written (M1 c), and each must pass in full.
//
//  EVERY INPUT IS ANSWERED. The flow reads the inbox one input at a time, as
//  every flow of this session does, so a decision is judged against the state
//  the flow is in when it reads it (CLAUDE.md pattern 5) — and a follow-up, a
//  decision or a commit it cannot use is answered at once, never left
//  waiting.
//
//  EVERY WAY OUT says one of three things: closed (or idle) with nothing out;
//  refused, nothing held was sent; or may have happened — an allow with no
//  result, a result Glint did not allow, a call nobody asked Glint about.
//  Once the process has gone and its last lines are read, a word that says
//  nothing was sent can change, only towards "may have happened" — and any
//  word that does not trip the breaker becomes one that does when those
//  lines carry its evidence (ACT-2, `ActRules.lastWord(after:ledger:late:)`).

import Foundation
import GlintCore
import os

extension ClaudeActSession {
    /// A call held at the card.
    struct HeldCall {
        let ready: ActReady
        /// What `fit` holds the commit to: the proposal's constant.
        let target: ActTarget
        /// The order holds came in.
        let sequence: Int
    }

    /// What a conversation's timer is for.
    enum ConversationTimer: Equatable {
        /// The card waited past `beforeCommit`: denied, and the turn goes on.
        case beforeCommit(requestID: String)
        /// The allowed call's result did not come.
        case afterAllow(toolUseID: String)
        /// A withdrawn call's outcome was not seen.
        case afterWithdrawal(requestID: String)
        /// The turn wrote nothing with nothing of Glint's pending.
        case turnSilence
        /// Idle too long (T25).
        case idle
    }

    enum ConversationPhase {
        case turn, idle
    }

    /// The conversation, from its first message to its last word.
    func runConversation(_ request: ActConversationRequest,
                         events: AsyncStream<ActConversationEvent>.Continuation, epoch: Int) async
    {
        defer { finishOperation() }
        // Found before anything spawns: a message that is not
        // `PromptBuilder.actConversationMessage`'s — blank, or one the CLI
        // would read as a command (G8) — or another engine's act, which App
        // never routes here: no Claude act can be built from a ChatGPT
        // request, and nothing of it reaches a `claude`.
        let requested: ActConversationScope? = if case let .claude(scope) = request.scope { scope } else { nil }
        if requested == nil {
            EngineLog.act.error("an act conversation for another engine reached Claude's session: nothing spawned")
        }
        guard let requested, ActMessage.opensConversation(request.message) else {
            concludeConversation(events, .refused(.invariant("the act message could not be built")),
                                 spilled: false)
            return
        }
        let started = await spawnPassing(.conversation(requested), epoch: epoch) { events.yield(.connecting) }
        let process: ActProcess
        let purpose: ActRecipe.Purpose
        switch started {
        case let .failure(.refused(refusal)):
            concludeConversation(events, .refused(refusal), spilled: false)
            return
        case let .failure(.ranUnasked(violation, spilled)):
            // A call ran in the pre-flight that Glint never allowed (ACT-3).
            concludeConversation(events, .mayHaveHappened(violation), spilled: spilled)
            return
        case let .success((passed, passedPurpose)):
            process = passed
            purpose = passedPurpose
        }
        // The one respawn may have refreshed the lists; what the process
        // loads cannot have changed — until a tool of one of its connections
        // joins after a message (CA-15).
        var scope = purpose.conversationScope ?? requested
        var expected = expectation(purpose, process)

        var ledger = CallLedger(scope: scope)
        var holds: [String: HeldCall] = [:]
        var holdCount = 0
        var timers: [Int: ConversationTimer] = [:]
        var phase = ConversationPhase.turn
        var turnHasText = false
        var messageStarted = false
        /// The last line the CLI wrote, or the last deny Glint wrote it — a
        /// change, a Cancel, an expiry: the turn's silence is the CLI's, never
        /// the user's time at a card (the act review's F5). An allow needs no
        /// mark: while its call is out the silence is not checked.
        var lastLineAt = ContinuousClock.now
        /// `.spilled` was said: once a conversation.
        var spillSaid = false

        func start(_ timer: ConversationTimer, after duration: Duration) {
            timers[arm(duration)] = timer
        }

        func stop(_ timer: ConversationTimer) {
            timers = timers.filter { $0.value != timer }
        }

        /// Glint's own end of it: refused — unless a call it allowed is out,
        /// when it may have happened.
        func failed(_ refusal: ActRefusal, _ reason: String) -> ActConversationEnd {
            ledger.hasAllowedOutstanding ? .mayHaveHappened(.endedAfterAllow(reason)) : .refused(refusal)
        }

        /// A held call, denied without interrupt with `message` for Claude:
        /// the turn goes on.
        func refuseHeld(_ held: HeldCall, message: String, outcome: ActCallOutcome) {
            let id = held.ready.requestID
            write(ActRules.denyContinuing(requestID: id, message: message), to: process)
            lastLineAt = .now
            holds[id] = nil
            stop(.beforeCommit(requestID: id))
            ledger.denied(toolUseID: held.ready.toolUseID, requestID: id, message: message)
            events.yield(.callEnded(toolUseID: held.ready.toolUseID, outcome))
        }

        /// A request Glint will not hold, denied with interrupt — and its
        /// call settled in the ledger, so the end is not "a call nobody asked
        /// Glint about": it was asked, and denied.
        func denyAndSettle(_ incoming: PermissionRequest) {
            guard let id = incoming.requestID else { return }
            write(ActRules.deny(requestID: id), to: process)
            if let toolUse = incoming.toolUseID, ledger.held(incoming) {
                ledger.denied(toolUseID: toolUse, requestID: id, message: ActRules.denyMessage)
            }
        }

        /// What the CLI saved in the act's own project folder, removed while
        /// it waits on Glint (`removeSavedResults`) — said once if Glint had
        /// to leave it.
        func removeSaved() {
            guard removeSavedResults(of: process), !spillSaid else { return }
            spillSaid = true
            events.yield(.spilled)
        }

        /// Every way out: deny what is held — all but the last without
        /// interrupt, the last with it, which ends the turn (L2) — end the
        /// process, reading what it writes meanwhile, check what it left, say
        /// the last word.
        func finish(_ word: ActConversationEnd) async {
            let ordered = holds.values.sorted { $0.sequence < $1.sequence }
            for (index, held) in ordered.enumerated() {
                let id = held.ready.requestID
                let line = index == ordered.count - 1 ? ActRules.deny(requestID: id)
                    : ActRules.denyContinuing(requestID: id, message: ActRules.denyMessage)
                write(line, to: process)
                ledger.denied(toolUseID: held.ready.toolUseID, requestID: id, message: ActRules.denyMessage)
            }
            holds = [:]
            // After an allow, no grace: the result may still come, and the
            // word is "may have happened" whatever it says. (A call the
            // provider ran on its side has already asked for none, ACT-1.)
            if ledger.hasAllowedOutstanding { process.endsWithoutGrace = true }
            await end(process)
            let last = ActRules.lastWord(after: word, ledger: ledger, late: process.late)
            concludeConversation(events, last, spilled: afterRun(process) && !spillSaid)
        }

        events.yield(.connected)
        write(StreamJSONOutbound.userMessage(request.message), to: process)
        EngineLog.act.notice("""
        wrote an act conversation's first message to pid \(process.running.processIdentifier, privacy: .public) \
        (\(scope.servers.count, privacy: .public) connection(s), \(scope.allowed.count, privacy: .public) read(s), \
        \(scope.asked.count, privacy: .public) asked)
        """)
        start(.turnSilence, after: configuration.turnSilence)

        while true {
            let input = await nextInput()
            switch input {
            case let .line(message, generation) where generation == process.generation:
                lastLineAt = .now
                switch message {
                case let .initialized(event):
                    // One after every message (M1 c): each passes in full or
                    // ends it — except that a tool of a connection already
                    // checked, new since the pre-flight, joins the scope and
                    // is asked about at the card (CA-15).
                    switch ActInvariant.checkLate(event, scope: scope, expected) {
                    case let .pass(joined):
                        guard !joined.isEmpty, let widened = scope.joining(joined) else { break }
                        scope = widened
                        expected = ActInvariant.Expectation(purpose: .conversation(widened),
                                                            workingDirectory: expected.workingDirectory,
                                                            model: expected.model)
                        ledger.join(joined)
                        lastAdaptation.lateTools += joined.count
                        // Counts only: a connector's tools are the user's.
                        EngineLog.act.notice("""
                        \(joined.count, privacy: .public) tool(s) of a connection already checked joined the \
                        conversation; each call to one is held at the card
                        """)
                    case let .refuse(refusal):
                        let reason = refusal.isCLIChange ? refusal : .unexpectedSetup("an init after the message")
                        await finish(failed(reason, "an init that failed"))
                        return
                    }

                case let .status(status):
                    if case .refuse = ActInvariant.check(status, expected) {
                        await finish(failed(.modeChanged, "the permission mode changed"))
                        return
                    }

                case .messageStart:
                    // A new assistant message after words: one paragraph
                    // break before its own.
                    if phase == .turn, turnHasText { messageStarted = true }

                case let .textDelta(text):
                    guard phase == .turn, !text.isEmpty else { continue }
                    events.yield(.text(messageStarted ? "\n\n" + text : text))
                    messageStarted = false
                    turnHasText = true

                case let .assistantMessage(assistant):
                    // Its words came as deltas and are never shown again; its
                    // calls go to the ledger, and a read shows as a step.
                    let lookups = ledger.saw(assistant)
                    // Its other blocks, by read mode's rule (ACT-1): a call
                    // the provider ran on its side reaches Glint as no
                    // `can_use_tool` — ended at once, the breaker's evidence;
                    // a block Glint does not know is Claude Code changed.
                    switch ActRules.blocks(of: assistant) {
                    case .ranUngated?:
                        process.endsWithoutGrace = true
                        await finish(.mayHaveHappened(.resultWithoutAllow))
                        return
                    case .unknown?:
                        await finish(failed(.cliShape(ActRules.unknownBlock), ActRules.unknownBlock))
                        return
                    case nil:
                        break
                    }
                    for lookup in lookups {
                        events.yield(.looking(lookup))
                    }

                case let .permissionRequest(incoming):
                    guard phase == .turn else {
                        denyAndSettle(incoming)
                        await finish(failed(.unexpectedRequest("a permission request while idle"),
                                            "an unexpected request"))
                        return
                    }
                    switch ActRules.conversationGate(incoming, scope: scope) {
                    case let .hold(target, proposal, askedByGlint):
                        guard let id = incoming.requestID, let toolUse = incoming.toolUseID, holds[id] == nil,
                              ledger.held(incoming)
                        else {
                            if let id = incoming.requestID { write(ActRules.deny(requestID: id), to: process) }
                            // A second request for a call already held, or one
                            // with no id: not the call Glint was asked about.
                            await finish(failed(.parallelCalls, "a second request for one call"))
                            return
                        }
                        holdCount += 1
                        let ready = ActReady(epoch: process.generation, requestID: id, toolUseID: toolUse,
                                             requestKeys: incoming.keys, reasonFields: incoming.reasonFields,
                                             autoVerdict: ActRules.autoVerdict(
                                                 incoming, managedPolicyPresent: configuration.managedPolicyPresent()
                                             ),
                                             readyAt: .now, proposal: proposal, askedByGlint: askedByGlint)
                        holds[id] = HeldCall(ready: ready, target: target, sequence: holdCount)
                        start(.beforeCommit(requestID: id), after: configuration.beforeCommit)
                        let whose = askedByGlint ? "Glint's own ask" : "someone else's ask"
                        EngineLog.act.notice("a conversation's call is held for the card (\(whose, privacy: .public))")
                        // The CLI waits on the card: with nothing of the turn
                        // running, it writes nothing meanwhile.
                        if !ledger.hasRunningCall { removeSaved() }
                        events.yield(.hold(ready))
                    case let .refuseCall(refusal, message):
                        guard let id = incoming.requestID, let toolUse = incoming.toolUseID else { continue }
                        write(ActRules.denyContinuing(requestID: id, message: message), to: process)
                        ledger.denied(toolUseID: toolUse, requestID: id, message: message)
                        EngineLog.act.notice("refused a conversation's call: \(refusal.label, privacy: .public)")
                        events.yield(.callEnded(toolUseID: toolUse, .refused(refusal)))
                    case let .end(refusal):
                        denyAndSettle(incoming)
                        EngineLog.act.error("denied a conversation's call and ended: \(refusal.label, privacy: .public)")
                        await finish(failed(refusal, "a call Glint refused"))
                        return
                    }

                case let .controlCancel(requestID):
                    guard let requestID else { continue }
                    if holds.removeValue(forKey: requestID) != nil { stop(.beforeCommit(requestID: requestID)) }
                    switch ledger.withdrew(requestID: requestID) {
                    case .held:
                        // Not answered: the card leaves, and what follows
                        // decides.
                        start(.afterWithdrawal(requestID: requestID), after: configuration.afterWithdrawal)
                        EngineLog.act.notice("the CLI withdrew a held request")
                        events.yield(.holdWithdrawn(requestID: requestID))
                    case .allowed:
                        // The decision and the withdrawal crossed: whatever
                        // runs now ran on another answer.
                        EngineLog.act.error("the CLI withdrew a request Glint had just allowed")
                    case .unknown:
                        continue
                    }

                case let .user(line):
                    // Every result of the line is judged (ACT-2): once one
                    // ends the conversation, the rest only for the breaker's
                    // evidence, which a later result may carry when the first
                    // end does not trip.
                    var ending: ActViolation?
                    for result in line.toolResults {
                        let step = ledger.result(result)
                        if case let .end(violation) = step { ending = CallLedger.kept(ending, violation) }
                        guard ending == nil else { continue }
                        switch step {
                        case let .lookedUp(id):
                            events.yield(.callEnded(toolUseID: id, .lookedUp))
                        case let .sent(id, sent):
                            stop(.afterAllow(toolUseID: id))
                            EngineLog.act.notice("a conversation's allowed call ran")
                            events.yield(.callEnded(toolUseID: id, .sent(sent)))
                        case let .vendorError(id, reply):
                            stop(.afterAllow(toolUseID: id))
                            events.yield(.callEnded(toolUseID: id, .vendorError(reply: reply)))
                        case .denialConfirmed:
                            break
                        case .noSuchTool:
                            // Claude called a tool this conversation does not
                            // have; the CLI told it so, and nothing ran.
                            EngineLog.act.notice("a call to a tool this conversation did not load came back unrun")
                        case .accepted:
                            // `EndConversation` (O7): no connector, nothing
                            // of the user's.
                            EngineLog.act.notice("an accepted built-in's call came back")
                        case let .withdrawnConfirmed(id, requestID):
                            stop(.afterWithdrawal(requestID: requestID))
                            if holds.removeValue(forKey: requestID) != nil {
                                stop(.beforeCommit(requestID: requestID))
                                events.yield(.holdWithdrawn(requestID: requestID))
                            }
                            events.yield(.callEnded(toolUseID: id, .withdrawn))
                        case .end:
                            break
                        }
                    }
                    if let ending {
                        await finish(.mayHaveHappened(ending))
                        return
                    }
                    // A result in while a card waits, and nothing else running.
                    if !holds.isEmpty, !ledger.hasRunningCall { removeSaved() }

                case let .result(result):
                    guard phase == .turn else {
                        await finish(failed(.protocolDrift("a result while idle"), "a result while idle"))
                        return
                    }
                    switch ledger.atTurnEnd() {
                    case let .end(word):
                        await finish(word)
                        return
                    case let .ok(withdrawn):
                        // A turn completed on this version: its stops keep
                        // their own words (R8).
                        completed()
                        // A withdrawn call with no result by the turn's end
                        // never ran.
                        for id in withdrawn {
                            events.yield(.callEnded(toolUseID: id, .withdrawn))
                        }
                        timers = timers.filter { if case .afterWithdrawal = $0.value { false } else { true } }
                        stop(.turnSilence)
                        // The turn is over and the CLI idle: nothing it saved
                        // stays into the next (T26).
                        removeSaved()
                        phase = .idle
                        start(.idle, after: configuration.conversationIdle)
                        events.yield(.turnEnded(Self.turnEnd(result)))
                    }

                case let .elicitation(elicitation):
                    // Declined in 1.0 (D5); its message is never shown.
                    if let id = elicitation.requestID {
                        write(ActRules.declineElicitation(requestID: id), to: process)
                    }

                case .drift(.undecodableInit):
                    await finish(failed(.cliShape("an init that could not be read"), "an unreadable init"))
                    return

                case let .drift(.unknownControlSubtype(direction: .request, subtype)):
                    await finish(failed(ActRules.inboundRefusal(subtype: subtype), "an unexpected request"))
                    return

                // A block's start is read mode's to judge (CR-16); the act
                // session reads the whole message's blocks instead, at
                // `.assistantMessage` (`ActRules.blocks(of:)`, ACT-1).
                case .thinkingDelta, .messageStop, .streamEventIgnored, .contentBlockStart, .systemOther, .apiRetry,
                     .rateLimit, .conversationReset, .controlResponse, .ignored, .drift:
                    continue
                }

            case let .exited(generation) where generation == process.generation:
                if ledger.hasAllowedOutstanding {
                    await finish(.mayHaveHappened(.endedAfterAllow("the process ended")))
                } else if phase == .idle, holds.isEmpty {
                    await finish(.closed)
                } else {
                    await finish(.refused(.processDied))
                }
                return

            case let .send(followUp, reply):
                guard phase == .idle else {
                    reply.resume(returning: .busy)
                    continue
                }
                // Only `PromptBuilder.followUp`'s words, and never an image:
                // anything else is a caller's mistake, refused before it is
                // written.
                guard followUp.images.isEmpty, ActMessage.isFollowUp(followUp.user),
                      let line = StreamJSONOutbound.userMessage(followUp.user)
                else {
                    reply.resume(returning: .ended)
                    await finish(.refused(.invariant("a follow-up Glint will not send")))
                    return
                }
                write(line, to: process)
                stop(.idle)
                phase = .turn
                turnHasText = false
                messageStarted = false
                lastLineAt = .now
                start(.turnSilence, after: configuration.turnSilence)
                reply.resume(returning: .sent)

            case let .decide(decision, reply):
                switch decision {
                case let .allow(token, values):
                    guard let held = holds[token.requestID] else {
                        reply.resume(returning: .notReady)
                        continue
                    }
                    guard ActRules.mayCommit(token, values: values, epoch: process.generation,
                                             waiting: held.ready.requestID)
                    else {
                        reply.resume(returning: .stale)
                        continue
                    }
                    if let refusal = ActRules.fit(values, target: held.target) {
                        reply.resume(returning: .rejected(refusal))
                        continue
                    }
                    let id = held.ready.requestID
                    write(ActRules.allow(requestID: id, updatedInput: values), to: process)
                    holds[id] = nil
                    stop(.beforeCommit(requestID: id))
                    ledger.allowed(ActRules.AllowedCall(requestID: id, toolUseID: held.ready.toolUseID, sent: values))
                    start(.afterAllow(toolUseID: held.ready.toolUseID), after: configuration.afterAllow)
                    EngineLog.act.notice("allowed a conversation's held call")
                    reply.resume(returning: .written)
                case let .change(requestID, words):
                    guard let held = holds[requestID] else {
                        reply.resume(returning: .notReady)
                        continue
                    }
                    guard let message = ActRules.changeMessage(words) else {
                        let blank = words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        reply.resume(returning: .rejected(.inputRejected(blank ? "no change" : "over the cap")))
                        continue
                    }
                    refuseHeld(held, message: message, outcome: .changed)
                    reply.resume(returning: .written)
                case let .decline(requestID):
                    guard let held = holds[requestID] else {
                        reply.resume(returning: .notReady)
                        continue
                    }
                    refuseHeld(held, message: ActRules.declineMessage, outcome: .declined)
                    reply.resume(returning: .written)
                }

            case .cancel:
                // Esc, a close, sleep or quit. Held calls are denied by
                // `finish`, the last with interrupt; with none held a running
                // turn is interrupted.
                let word: ActConversationEnd = if ledger.hasAllowedOutstanding {
                    .mayHaveHappened(.endedAfterAllow("closed"))
                } else if phase == .idle, holds.isEmpty {
                    .closed
                } else {
                    .refused(.cancelled)
                }
                if holds.isEmpty, phase == .turn {
                    write(StreamJSONOutbound.controlRequest(ControlRequest(subtype: .interrupt)), to: process)
                }
                await finish(word)
                return

            case let .timer(id):
                guard let timer = timers.removeValue(forKey: id) else { continue }
                switch timer {
                case let .beforeCommit(requestID):
                    guard let held = holds[requestID] else { continue }
                    refuseHeld(held, message: ActRules.expiredMessage, outcome: .expired)
                case let .afterAllow(toolUseID):
                    guard ledger.isAllowedOutstanding(toolUseID) else { continue }
                    await finish(.mayHaveHappened(.endedAfterAllow("timed out")))
                    return
                case let .afterWithdrawal(requestID):
                    guard ledger.isWithdrawnOutstanding(requestID: requestID) else { continue }
                    await finish(.mayHaveHappened(.withdrawnUnresolved))
                    return
                case .turnSilence:
                    guard phase == .turn else { continue }
                    let quiet = lastLineAt.duration(to: .now)
                    // A card waits on the user, not the CLI; and a call Glint
                    // allowed has `afterAllow`'s own time, which a vendor slow
                    // to answer may take whole (the act review's F5).
                    let waiting = !holds.isEmpty || ledger.hasAllowedOutstanding
                    guard !waiting, quiet >= configuration.turnSilence else {
                        let left = waiting ? configuration.turnSilence : configuration.turnSilence - quiet
                        start(.turnSilence, after: left)
                        continue
                    }
                    await finish(failed(.stalled, "silent"))
                    return
                case .idle:
                    guard phase == .idle else { continue }
                    await finish(.idle)
                    return
                }

            default:
                answerStale(input)
            }
        }
    }

    /// How a turn's `result` reads: `error_max_turns` is a normal end — Claude
    /// stopped after the recipe's steps and the user says how to go on (M1 e);
    /// any other error carries the CLI's text, shown inert.
    static func turnEnd(_ result: ResultEvent) -> ActTurnEnd {
        if result.subtype == "error_max_turns" { return .maxTurns }
        if result.isError { return .error(result.text) }
        return .answered
    }

    /// The conversation's last word, then — when the CLI wrote what it should
    /// not have — `.spilled`, then the stream's end.
    func concludeConversation(_ events: AsyncStream<ActConversationEvent>.Continuation,
                              _ word: ActConversationEnd, spilled: Bool)
    {
        var word = word
        // Worded by the version it happened on (R8, `ActStopWords`).
        if case let .refused(refusal) = word { word = .refused(worded(refusal)) }
        switch word {
        case let .mayHaveHappened(violation):
            EngineLog.act.error("act conversation may have happened: \(violation.label, privacy: .public)")
            breaker.observe(violation, cliVersion: lastInitVersion)
        default:
            EngineLog.act.notice("act conversation ended: \(word.label, privacy: .public)")
        }
        events.yield(.ended(word))
        if spilled { events.yield(.spilled) }
        events.finish()
    }
}

extension ActConversationEnd {
    /// The case's name alone, for the log in the clear.
    var label: String {
        switch self {
        case .closed: "closed"
        case .idle: "idle"
        case let .refused(refusal): "refused \(refusal.label)"
        case let .mayHaveHappened(violation): "mayHaveHappened \(violation.label)"
        case .endedOnResourceRead: "endedOnResourceRead"
        }
    }
}
