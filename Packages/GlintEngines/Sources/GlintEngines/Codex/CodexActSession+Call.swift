//  CodexActSession+Call.swift — one asked call, from Codex's question to
//  its end (the ChatGPT act build plan's §4 "The call path"; THREAT-MODEL
//  T41–T46).
//
//  ORDER, per question (`item/tool/requestUserInput`, held by the deferring
//  connection): correlate it with exactly one announced, unanswered call
//  (step 1) → the call bound → gates 0c (the frozen catalogue), 0a (a file
//  parameter), 0b (a path value), the scope, 0d (one link a connection) →
//  the user's rule → the read rule, or the card. Every gate runs before any
//  rule, read or Always allow, reads included.
//
//  `Allow` is written in exactly two places: `allowByRule` (a read, a
//  personal plan, no annotation that makes it a write) and `decide(.allow)`
//  (a press on a current, non-withheld card whose token and values are the
//  item's). Everything else answers `Cancel`.

import Foundation
import GlintCore
import os

extension CodexActSession {
    /// What step 1 makes of a question (T43 (1), XA-3).
    enum Correlation: Equatable {
        /// It names one call and offers both answers. Labels beyond `Allow`
        /// and `Cancel` are logged, never a refusal (minor 2).
        case matches(itemID: String, questionID: String, extraLabels: [String])
        /// It names one call but does not offer `Allow` and `Cancel`: a
        /// must-stop (D11).
        case labelsMissing(itemID: String, questionID: String)
        /// Anything else: Cancel, and the act ends. The word is Glint's own.
        case refused(String)
    }

    /// Step 1's shape half: everything but whether the item is one the
    /// ledger saw announced and not yet asked about.
    static func correlate(_ request: JSONRPCRequest, threadID: String, turnID: String?) -> Correlation {
        guard request.method == CodexActWire.Approval.method else { return .refused("not an approval") }
        guard let params = request.params, let members = params.objectValue else { return .refused("no params") }
        guard CodexActWire.Approval.requiredRequestKeys.isSubset(of: Set(members.keys)) else {
            return .refused("an approval missing its members")
        }
        guard params["isBlocking"]?.boolValue == true else { return .refused("not blocking") }
        guard params.text("threadId") == threadID else { return .refused("another thread") }
        guard let turnID, params.text("turnId") == turnID else { return .refused("another turn") }
        guard let itemID = params.text("itemId"), !itemID.isEmpty else { return .refused("no item") }
        guard let questions = params["questions"]?.arrayValue, questions.count == 1 else {
            return .refused("not exactly one question")
        }
        let question = questions[0]
        let questionID = CodexActWire.Approval.questionID(itemID: itemID)
        guard question.text("id") == questionID else { return .refused("a question that does not name its call") }
        guard question["isSecret"]?.boolValue == false, question["isOther"]?.boolValue == false else {
            return .refused("a secret or free-form question")
        }
        let labels = (question["options"]?.arrayValue ?? []).compactMap { $0.text("label") }
        let sent = Set(CodexActWire.Approval.sentLabels)
        guard sent.isSubset(of: Set(labels)) else { return .labelsMissing(itemID: itemID, questionID: questionID) }
        return .matches(itemID: itemID, questionID: questionID, extraLabels: labels.filter { !sent.contains($0) })
    }

    /// Codex's question about a call.
    func asked(_ request: JSONRPCRequest, _ deferred: JSONRPCDeferred, _ c: Conversation) async
        -> ActConversationEnd?
    {
        let itemID: String
        let questionID: String
        switch Self.correlate(request, threadID: c.threadID, turnID: c.turnID) {
        case let .refused(reason):
            _ = deferred.answer(Self.cancelAnswer(request))
            // The Cancel is about the call it names when that call was
            // announced and not yet asked about: the ledger knows it was
            // answered, so its clean end is no "may have happened".
            if let item = request.params?.text("itemId"), c.announced[item] != nil, c.ledger.asked(item) {
                c.ledger.answered(item, .cancelled)
            }
            EngineLog.act.error("an approval Glint cannot match (\(reason, privacy: .public)): Cancel, the act ends")
            return .refused(.unexpectedRequest(reason))
        case let .labelsMissing(item, question):
            _ = deferred.answer(.result(CodexActWire.Approval.result(.cancel, questionID: question)))
            if c.ledger.asked(item) { c.ledger.answered(item, .cancelled) }
            recordPause(.approvalLabelsMissing, version: nil)
            return .refused(Self.refusal(for: .approvalLabelsMissing))
        case let .matches(item, question, extra):
            if !extra.isEmpty {
                EngineLog.act.notice("""
                an approval offered \(extra.count, privacy: .public) label(s) beside Allow and Cancel: \
                answered only Allow or Cancel
                """)
            }
            if request.params?["questions"]?.arrayValue?.first?.text("header") != CodexActWire.Approval.questionHeader {
                EngineLog.act.notice("an approval's header differs from Codex 0.172.0's")
            }
            itemID = item
            questionID = question
        }
        // Exactly one announced, unanswered call: a forged question, or a
        // second for one answered, ends the act.
        guard c.ledger.asked(itemID), let call = c.announced[itemID] else {
            _ = deferred.answer(.result(CodexActWire.Approval.result(.cancel, questionID: questionID)))
            EngineLog.act.error("an approval for no call Glint saw announced, or a second: Cancel, the act ends")
            return .refused(.unexpectedRequest("an approval for no announced call"))
        }
        let cancel: JSONRPCAnswer = .result(CodexActWire.Approval.result(.cancel, questionID: questionID))
        // Beyond the message's bound: never allowed (Design §5.5).
        if c.overBound.contains(itemID) {
            _ = deferred.answer(cancel)
            c.ledger.answered(itemID, .cancelled)
            return nil
        }
        let arguments = c.ledger.previewed(itemID)

        // Gate 0c: the frozen catalogue (T41 (3), T46).
        guard let tool = c.catalogue.tool(named: call.tool),
              CodexActGates.catalogueRefusal(c.catalogue, call: call) == nil
        else {
            _ = deferred.answer(cancel)
            c.ledger.answered(itemID, .cancelled)
            EngineLog.act.error("a call on a tool the act's start did not list: Cancel, the act ends")
            return .refused(Self.refusal(for: .notInCatalogue))
        }
        // Gates 0a and 0b: nothing from the Mac (T41 (1), (2)), reads too.
        if let gate = CodexActGates.fileParamRefusal(tool: tool, arguments: arguments)
            ?? CodexActGates.pathValueRefusal(arguments: arguments, probe: configuration.pathProbe)
        {
            EngineLog.act.notice("a call would have sent a file from the Mac: Cancel, the turn goes on")
            refuseCall(itemID: itemID, deferred: deferred, questionID: questionID,
                       outcome: .refused(Self.refusal(for: gate)), steer: ActRules.declineMessage, c)
            return nil
        }
        // The scope: a connection the words named (Design §5.2).
        guard c.scope.connections.contains(call.connection) else {
            c.outOfScope += 1
            if c.outOfScope > 1 {
                _ = deferred.answer(cancel)
                c.ledger.answered(itemID, .cancelled)
                return .refused(.wrongCall("a second call on a connection the words did not name"))
            }
            refuseCall(itemID: itemID, deferred: deferred, questionID: questionID,
                       outcome: .refused(.wrongCall("a connection the words did not name")),
                       steer: ActRules.declineMessage, c)
            return nil
        }
        // Gate 0d: one link a connection (DC3).
        if let gate = c.links.check(connection: call.connection, linkID: call.linkID) {
            _ = deferred.answer(cancel)
            c.ledger.answered(itemID, .cancelled)
            EngineLog.act.error("a second link for one connection: Cancel, the act ends")
            return .refused(Self.refusal(for: gate))
        }

        // How Codex asked: the request's own keys against 708's (D5).
        let keys = Set(request.params?.objectValue?.keys.map { $0 } ?? [])
        let shape = Self.requestShape(plan: c.plan, requestKeys: keys)

        // The user's rule.
        switch c.scope.rules.rule(engine: .chatgpt, connection: call.connection, tool: call.tool) {
        case .never:
            refuseCall(itemID: itemID, deferred: deferred, questionID: questionID, outcome: .declined,
                       steer: ActRules.declineMessage, c)
            return nil
        case .allow where Self.mayAllowByRule(call, tool: tool, plan: c.plan, shape: shape, rules: c.scope.rules):
            return allowByRule(itemID: itemID, call: call, arguments: arguments, deferred: deferred,
                               questionID: questionID, c)
        case .allow, .ask:
            break
        }

        // The card, from the item's arguments — never the question's text.
        let heldCall = ActHeldCall(engine: .chatgpt, requestID: request.id.description, itemID: itemID,
                                   connection: call.connection, tool: call.tool, input: arguments ?? .null,
                                   askedByGlint: true, requestShape: shape)
        switch ActRules.heldInput(heldCall) {
        case let .refuse(refusal, message):
            refuseCall(itemID: itemID, deferred: deferred, questionID: questionID, outcome: .refused(refusal),
                       steer: message, c)
            return nil
        case let .proposal(proposal):
            let report = configuration.sanitise(proposal, c.sentSelection, c.allWords).report
            if report.isRefused {
                refuseCall(itemID: itemID, deferred: deferred, questionID: questionID,
                           outcome: .refused(.inputRejected("over the cap")), steer: ActRules.declineMessage, c)
                return nil
            }
            let ready = ActReady(epoch: c.process.generation, requestID: heldCall.requestID, toolUseID: itemID,
                                 requestKeys: [], reasonFields: [:],
                                 autoVerdict: ActRules.autoVerdict(of: heldCall.requestShape), readyAt: .now,
                                 proposal: proposal, askedByGlint: true, approvalWithheld: report.isWithheld)
            let held = Held(ready: ready, deferred: deferred, call: call, arguments: arguments ?? .null,
                            questionID: questionID)
            if c.shown.isEmpty {
                show(held, c)
            } else {
                // A second question while a card is up waits its turn, its
                // arguments fixed (Design §5.5).
                c.queued.append(held)
            }
            return nil
        }
    }

    /// The read rule, the only Allow without a press: a read by its name
    /// (or a web read with web reads on), tightened by the catalogue's and
    /// the item's annotations (D15), on a personal plan (DC5, I3), asked in
    /// exactly the shape 708 measured — a request with a key Glint has not
    /// seen gets its card, even for a read.
    static func mayAllowByRule(_ call: CodexActCall, tool: CodexActCatalogue.Tool, plan: CodexActPlan,
                               shape: ActRequestShape, rules: ActToolRuleSet) -> Bool
    {
        guard plan == .personal, shape == .measured, let ref = ActToolRef(engine: .chatgpt, connection: call.connection, tool: call.tool)
        else { return false }
        var kind = tool.kind(byName: ref.kind)
        if CodexActCatalogue.annotationsSayWrite(readOnlyHint: call.readOnlyHint, destructiveHint: nil) {
            kind = .write
        }
        switch kind {
        case .read: return true
        case .webRead: return rules.webReadsUnasked
        case .write: return false
        }
    }

    func allowByRule(itemID: String, call: CodexActCall, arguments: JSONValue?, deferred: JSONRPCDeferred,
                     questionID: String, _ c: Conversation) -> ActConversationEnd?
    {
        guard deferred.answer(.result(CodexActWire.Approval.result(.allow, questionID: questionID))) else {
            return nil
        }
        c.ledger.answered(itemID, .allowedByRule)
        recordAllow(itemID, byRule: true)
        EngineLog.act.notice("allowed a read by the user's rule on a personal plan")
        c.events.yield(.looking(ActLookup(toolUseID: itemID, serverName: call.connection, toolName: call.tool,
                                          addresses: CallLedger.addresses(in: arguments))))
        startTimer(.afterAllow(itemID: itemID), after: configuration.afterAllow, c)
        return configCheck(c)
    }

    func recordAllow(_ itemID: String, byRule: Bool) {
        allowsWritten.append((itemID: itemID, byRule: byRule))
    }

    // MARK: - The card

    func show(_ held: Held, _ c: Conversation) {
        var held = held
        let ready = held.ready
        held.ready = ActReady(epoch: ready.epoch, requestID: ready.requestID, toolUseID: ready.toolUseID,
                              requestKeys: ready.requestKeys, reasonFields: ready.reasonFields,
                              autoVerdict: ready.autoVerdict, readyAt: .now, proposal: ready.proposal,
                              askedByGlint: ready.askedByGlint, approvalWithheld: ready.approvalWithheld)
        c.shown[ready.requestID] = held
        startTimer(.beforeCommit(requestID: ready.requestID), after: configuration.beforeCommit, c)
        c.events.yield(.hold(held.ready))
    }

    func showNext(_ c: Conversation) {
        guard c.shown.isEmpty, !c.queued.isEmpty else { return }
        show(c.queued.removeFirst(), c)
    }

    /// A call turned down with no card, or its card's: Cancel, the words to
    /// steer once it has ended, and how it ended. The turn goes on.
    func refuseCall(itemID: String, deferred: JSONRPCDeferred, questionID: String, outcome: ActCallOutcome,
                    steer message: String?, _ c: Conversation)
    {
        _ = deferred.answer(.result(CodexActWire.Approval.result(.cancel, questionID: questionID)))
        c.ledger.answered(itemID, .cancelled)
        c.lastHeardAt = .now
        if let message { c.steers[itemID] = message }
        c.events.yield(.callEnded(toolUseID: itemID, outcome))
    }

    func turnDown(_ held: Held, outcome: ActCallOutcome, steer message: String, _ c: Conversation) {
        let requestID = held.ready.requestID
        c.shown[requestID] = nil
        stopTimer(.beforeCommit(requestID: requestID), c)
        refuseCall(itemID: held.call.itemID, deferred: held.deferred, questionID: held.questionID, outcome: outcome,
                   steer: message, c)
        showNext(c)
    }

    /// A held call Codex ended before anyone answered it: its card leaves.
    func withdraw(_ held: Held, _ c: Conversation) {
        let requestID = held.ready.requestID
        _ = held.deferred.answer(.result(CodexActWire.Approval.result(.cancel, questionID: held.questionID)))
        c.ledger.answered(held.call.itemID, .cancelled)
        if c.shown[requestID] != nil {
            c.shown[requestID] = nil
            stopTimer(.beforeCommit(requestID: requestID), c)
            c.events.yield(.holdWithdrawn(requestID: requestID))
        }
        c.queued.removeAll { $0.ready.requestID == requestID }
        c.events.yield(.callEnded(toolUseID: held.call.itemID, .withdrawn))
    }

    // MARK: - The user's answer

    func decide(_ decision: ActDecision, _ reply: CheckedContinuation<ActDecisionAnswer, Never>,
                _ c: Conversation) async -> ActConversationEnd?
    {
        switch decision {
        case let .allow(token, values):
            guard let held = c.shown[token.requestID] else {
                reply.resume(returning: .notReady)
                return nil
            }
            // Withheld means no approve path at all: nothing is answered,
            // and the card stays for Turn down or typed words (M4).
            guard !held.ready.approvalWithheld else {
                reply.resume(returning: .rejected(.approvalWithheld))
                return nil
            }
            // ChatGPT's card edits nothing: the values are the item's.
            guard ActRules.sameJSON(values, held.arguments) else {
                reply.resume(returning: .rejected(.deviation))
                return nil
            }
            guard CodexActEquality.mayAllow(token, values: values, ready: held.ready, arguments: held.arguments,
                                            epoch: c.process.generation)
            else {
                reply.resume(returning: .stale)
                return nil
            }
            guard held.deferred.answer(.result(CodexActWire.Approval.result(.allow, questionID: held.questionID)))
            else {
                reply.resume(returning: .notReady)
                return nil
            }
            let itemID = held.call.itemID
            // Marked before D7's check, so a check that fails says the call
            // may have happened.
            c.ledger.answered(itemID, .allowedByPress)
            recordAllow(itemID, byRule: false)
            c.shown[token.requestID] = nil
            stopTimer(.beforeCommit(requestID: token.requestID), c)
            startTimer(.afterAllow(itemID: itemID), after: configuration.afterAllow, c)
            EngineLog.act.notice("allowed a ChatGPT act's held call on the user's press")
            reply.resume(returning: .written)
            if let end = configCheck(c) { return end }
            showNext(c)
            return nil
        case let .change(requestID, words):
            guard let held = c.shown[requestID] else {
                reply.resume(returning: .notReady)
                return nil
            }
            guard let message = ActRules.changeMessage(words) else {
                let blank = words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                reply.resume(returning: .rejected(.inputRejected(blank ? "no change" : "over the cap")))
                return nil
            }
            c.allWords = Self.joined(c.allWords, words)
            turnDown(held, outcome: .changed, steer: message, c)
            reply.resume(returning: .written)
            return nil
        case let .decline(requestID):
            guard let held = c.shown[requestID] else {
                reply.resume(returning: .notReady)
                return nil
            }
            turnDown(held, outcome: .declined, steer: ActRules.declineMessage, c)
            reply.resume(returning: .written)
            return nil
        }
    }

    // MARK: - A call's end

    /// An app call's `item/completed`: the ledger's verdict first; then, for
    /// a call that ended as Glint answered, how it ended.
    func callCompleted(_ call: CodexActCall, item: JSONValue, _ c: Conversation) -> ActConversationEnd? {
        let before = c.ledger.stage(of: call.itemID)
        if let evidence = c.ledger.completed(call) { return Self.ending(for: evidence) }
        let neverLeft = !call.hasResult && call.errorText.map(CodexActWire.Ended.preDispatchTexts.contains) == true
        switch before {
        case .allowedByPress?:
            stopTimer(.afterAllow(itemID: call.itemID), c)
            if let end = configCheck(c) { return end }
            let outcome: ActCallOutcome
            let (reply, tooLong) = Self.reply(of: item["result"])
            if neverLeft {
                outcome = .withdrawn
            } else if call.status == "failed" {
                outcome = .vendorError(reply: reply)
            } else {
                outcome = .sent(ActSent(reply: reply, tooLongToShow: tooLong,
                                        sentInput: c.ledger.previewed(call.itemID) ?? .null))
            }
            c.events.yield(.callEnded(toolUseID: call.itemID, outcome))
        case .allowedByRule?:
            stopTimer(.afterAllow(itemID: call.itemID), c)
            if let end = configCheck(c) { return end }
            c.events.yield(.callEnded(toolUseID: call.itemID, .lookedUp))
        case .cancelled?:
            // Turned down: now the words for it go to the turn.
            if let message = c.steers.removeValue(forKey: call.itemID) { steer(message, c) }
        case .asked?:
            // Codex ended it while it waited on the user; it never left.
            if let held = c.shown.values.first(where: { $0.call.itemID == call.itemID })
                ?? c.queued.first(where: { $0.call.itemID == call.itemID })
            {
                withdraw(held, c)
                showNext(c)
            }
        case .announced?, .completed?, .failed?, .resourceRead?, nil:
            break
        }
        return nil
    }

    // MARK: - Steering

    /// Words for the running turn (`turn/steer`); when the turn will not
    /// take them, the next `turn/start` carries them.
    func steer(_ message: String, _ c: Conversation) {
        guard c.phase == .turn, let turnID = c.turnID else {
            c.carried.append(message)
            return
        }
        let connection = c.process.connection
        let generation = c.process.generation
        let params = CodexProtocol.turnSteer(threadID: c.threadID, text: message, expectedTurnID: turnID)
        let timeout = configuration.requestTimeout
        c.lastHeardAt = .now
        Task { [weak self] in
            let outcome = await connection.call(CodexActWire.Steer.method, params: params, timeout: timeout)
            await self?.post(.steered(generation: generation, text: message, outcome: outcome))
        }
    }

    func steered(_ text: String, _ outcome: JSONRPCOutcome, _ c: Conversation) {
        guard case let .failure(failure) = outcome else { return }
        if case let .server(error) = failure, error.message.contains(CodexActWire.Steer.notSteerable)
            || error.data?.encoded()?.contains(CodexActWire.Steer.notSteerable) == true
        {
            EngineLog.act.notice("the turn would not take Glint's words: the next turn carries them")
        } else {
            EngineLog.act.error("turn/steer failed in a ChatGPT act: the next turn carries the words")
        }
        c.carried.append(text)
    }
}
