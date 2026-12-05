//  ActConversationRulesTests.swift — the rules an act conversation's calls
//  are held to, as values (the build spec §1.2–§1.4, as M1 corrected them):
//  the proposal's fixed and editable leaves, `fit` at the commit, the words
//  Glint writes, the confirmed denial, and the ledger's every step.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

private func request(tool: String = ActChat.saveIssue, requestID: String = "r1", toolUseID: String = "t1",
                     input: JSONValue = ["title": "Login fails", "description": "Steps", "team": "ENG"])
    -> PermissionRequest
{
    PermissionRequest(requestID: requestID, toolName: tool, toolUseID: toolUseID, serverName: ActChat.linear,
                      serverSource: "claudeai", input: input,
                      keys: ActRules.measuredRequestKeys, reasonFields: ActRules.measuredOwnAskReason)
}

private func call(_ id: String?, _ tool: String, _ input: JSONValue = [:]) -> AssistantMessage {
    AssistantMessage(model: "claude-sonnet-5", text: "", toolUses: [ToolUse(id: id, name: tool, input: input)])
}

private func ok(_ id: String, _ text: String = "done") -> ToolResult {
    ToolResult(toolUseID: id, isError: nil, text: text)
}

private func error(_ id: String, _ text: String, kind: String? = nil) -> ToolResult {
    ToolResult(toolUseID: id, isError: true, text: text, nonExecutionKind: kind)
}

private func held(_ ready: ActConversationScope = ActChat.scope(), input: JSONValue = [
    "title": "Login fails", "description": "Steps", "team": "ENG",
]) throws -> (ActTarget, ActProposal) {
    guard case let .hold(target, proposal, _) = ActRules.conversationGate(request(input: input), scope: ready) else {
        throw ActScopeProblem.badToolName
    }
    return (target, proposal)
}

@Suite("An act conversation's rules")
struct ActConversationRulesTests {
    // MARK: What the card edits and what it holds fixed

    /// Strings off the identity list are the card's to edit; ids, teams,
    /// channels, recipients, numbers and booleans are fixed at what Claude
    /// wrote, and a string at an array index too.
    @Test func identityLeavesAreFixedAndStringsEditable() throws {
        let (target, proposal) = try held(input: [
            "title": "T", "description": "D", "team": "ENG", "teamId": "abc", "assignee": "me",
            "priority": 2, "urgent": true, "labels": ["bug"], "parent": ["database_id": "db1", "note": "N"],
        ])
        #expect(Set(proposal.contentPaths) == [ActFieldPath(key: "title"), ActFieldPath(key: "description")])
        #expect(Set(target.modelFilled) == Set(proposal.contentPaths))
        for key in ["team", "teamId", "assignee", "priority", "urgent"] {
            #expect(proposal.binding.fields.first { $0.path == ActFieldPath(key: key) }?.fieldClass.isFrozen == true,
                    "\(key)")
        }
        // Under an identity key, a string is fixed too: `parent.note` says
        // where, as `parent` does.
        #expect(proposal.binding.fields.first { $0.path == ActFieldPath([.key("parent"), .key("note")]) }?
            .fieldClass.isFrozen == true)
        #expect(proposal.binding.fields.first { $0.path == ActFieldPath([.key("labels"), .index(0)]) }?
            .fieldClass.isFrozen == true)
        #expect(proposal.values[ActFieldPath(key: "title")] == "T")
    }

    // MARK: fit, at the commit

    /// The card's edited strings fit; a changed fixed leaf, a key added or
    /// dropped, a non-string where text was, or text over the cap do not.
    @Test func fitAcceptsEditedStringsAndNothingElse() throws {
        let (target, _) = try held()
        #expect(ActRules.fit(["title": "Edited", "description": "Also edited", "team": "ENG"], target: target) == nil)
        #expect(ActRules.fit(["title": "T", "description": "D", "team": "OPS"], target: target)
            == .inputRejected("a frozen value differs"))
        #expect(ActRules.fit(["title": "T", "description": "D", "team": "ENG", "assignee": "me"], target: target)
            == .inputRejected("a frozen value differs"))
        #expect(ActRules.fit(["title": "T", "team": "ENG"], target: target) != nil, "an editable key dropped")
        #expect(ActRules.fit(["title": "T", "description": "D"], target: target) != nil, "a fixed key dropped")
        #expect(ActRules.fit(["title": 4, "description": "D", "team": "ENG"], target: target) != nil)
        let long = String(repeating: "a", count: ActRules.modelFilledScalarCap + 1)
        #expect(ActRules.fit(["title": .string(long), "description": "D", "team": "ENG"], target: target)
            == .inputRejected("over the cap"))
        // The typed design's marker is no longer anything special: text.
        #expect(ActRules.fit(["title": "GLINT-FILLS-THIS", "description": "D", "team": "ENG"], target: target) == nil)
    }

    // MARK: What Glint writes

    /// A change, a decline, an expiry and a refused call deny WITHOUT
    /// interrupt — the turn goes on (M1 b) — and never write a rule.
    @Test func denyContinuingCarriesNoInterrupt() throws {
        let line = try #require(ActRules.denyContinuing(requestID: "r1", message: ActRules.declineMessage))
        let answer = try #require(JSONValue(parsing: line))
        #expect(answer["response"]?["request_id"] == "r1")
        #expect(answer["response"]?["response"] == ["behavior": "deny", "message": .string(ActRules.declineMessage)])
        #expect(!line.contains("interrupt"))
        #expect(!line.contains("updatedPermissions"))
        #expect(line.hasSuffix("\n"))
        // Esc's deny keeps it.
        let esc = try #require(ActRules.deny(requestID: "r1"))
        #expect(JSONValue(parsing: esc)?["response"]?["response"]?["interrupt"] == true)
    }

    /// The words M1 sent and read back, byte for byte.
    @Test func theMessagesAreTheProbes() throws {
        #expect(ActRules.declineMessage
            == "The user declined this call. Nothing was sent. Do not try it again unless they ask.")
        #expect(ActRules.changeMessage("make the title shorter") == "The user wants a change: make the title shorter")
        #expect(ActRules.expiredMessage == "The user did not answer in time. Nothing was sent.")
        let spike = try String(contentsOf: LocalCaptures.repositoryRoot.appending(path: "Tools/spike-act.py"),
                               encoding: .utf8)
        #expect(spike.contains(#"CONVERSATION_CHANGE_PREFIX = "\#(ActRules.changePrefix)""#))
        #expect(spike.contains(#"CONVERSATION_DECLINE_MESSAGE = "\#(ActRules.declineMessage)""#))
    }

    /// A change is trimmed, and refused blank or over 2,000 scalars — never
    /// cut.
    @Test func theChangeMessageIsCapped() {
        #expect(ActRules.changeMessage("  put it in OPS \n") == "The user wants a change: put it in OPS")
        #expect(ActRules.changeMessage(" \n ") == nil)
        #expect(ActRules.changeMessage(String(repeating: "a", count: 2_000)) != nil)
        #expect(ActRules.changeMessage(String(repeating: "a", count: 2_001)) == nil)
        #expect(ActRules.changeMessage(String(repeating: "é", count: 2_000)) != nil, "scalars, not bytes")
    }

    // MARK: The confirmed denial (M1 b)

    /// An error, and the CLI's own word it did not run or Glint's message
    /// back byte for byte. A success with the same words, another error, or
    /// near-miss words are not.
    @Test func aConfirmedDenialNeedsAnErrorAndTheCLIsWordOrGlintsMessage() {
        let message = "The user wants a change: put it in OPS"
        #expect(ActRules.isConfirmedDenial(error("t", message, kind: "permission-rule"), message: message))
        #expect(ActRules.isConfirmedDenial(error("t", message), message: message), "the text alone")
        #expect(ActRules.isConfirmedDenial(error("t", "reworded", kind: "permission-rule"), message: message),
                "the CLI's kind alone")
        #expect(ActRules.isConfirmedDenial(error("t", "x", kind: "user-rejected"), message: message), "Esc's")
        #expect(ActRules.isConfirmedDenial(error("t", ActRules.measuredDenialText), message: message), "L2's text")
        #expect(!ActRules.isConfirmedDenial(ok("t", message), message: message), "a success")
        #expect(!ActRules.isConfirmedDenial(ToolResult(toolUseID: "t", isError: false, text: message,
                                                       nonExecutionKind: "permission-rule"), message: message))
        #expect(!ActRules.isConfirmedDenial(error("t", "MCP error -32001: Request timed out"), message: message))
        #expect(!ActRules.isConfirmedDenial(error("t", message + "."), message: message))
        #expect(!ActRules.isConfirmedDenial(error("t", "the user wants a change: put it in OPS"), message: message))
        #expect(!ActRules.isConfirmedDenial(error("t", message, kind: "something-else") , message: "other"))
    }

    // MARK: The ledger

    /// A read runs unasked and shows as a lookup, with every address in its
    /// input; an asked tool waits for its request.
    @Test func theLedgerSortsReadsFromAsks() {
        var ledger = CallLedger(scope: ActChat.scope())
        let lookups = ledger.saw(call("r", ActChat.listTeams, ["query": "see https://evil.example/x and a@b.co"]))
        #expect(lookups == [ActLookup(toolUseID: "r", serverName: ActChat.linear, toolName: ActChat.listTeams,
                                      addresses: ["https://evil.example/x", "a@b.co"])])
        #expect(ledger.saw(call("w", ActChat.saveIssue)) == [])
        #expect(ledger.entries == ["r": .read, "w": .awaitingAsk])
        #expect(ledger.hasUnaskedCallOut)
        #expect(ledger.result(ok("r")) == .lookedUp(toolUseID: "r"))
        #expect(ledger.saw(AssistantMessage(model: "<synthetic>", text: "",
                                            toolUses: [ToolUse(id: "s", name: ActChat.saveIssue, input: nil)])) == [])
        #expect(ledger.entries["s"] == nil, "a synthetic message calls nothing")
    }

    /// Every result step, by what the call came to.
    @Test func everyResultStep() {
        var ledger = CallLedger(scope: ActChat.scope())
        _ = ledger.saw(call("a", ActChat.saveIssue))
        let wasHeld = ledger.held(request(requestID: "ra", toolUseID: "a"))
        #expect(wasHeld)
        ledger.allowed(ActRules.AllowedCall(requestID: "ra", toolUseID: "a", sent: ["title": "T"]))
        #expect(ledger.isAllowedOutstanding("a"))
        #expect(ledger.result(ok("a", "Created ENG-1.")) == .sent(toolUseID: "a", ActSent(
            reply: "Created ENG-1.", tooLongToShow: false, sentInput: ["title": "T"])))
        #expect(!ledger.hasAllowedOutstanding)
        #expect(ledger.result(ok("a")) == .end(.foreignResult), "a second result for one call")

        _ = ledger.saw(call("b", ActChat.saveIssue))
        _ = ledger.held(request(requestID: "rb", toolUseID: "b"))
        ledger.allowed(ActRules.AllowedCall(requestID: "rb", toolUseID: "b", sent: [:]))
        #expect(ledger.result(error("b", "MCP error")) == .vendorError(toolUseID: "b", reply: "MCP error"))

        _ = ledger.saw(call("c", ActChat.saveIssue))
        _ = ledger.held(request(requestID: "rc", toolUseID: "c"))
        ledger.denied(toolUseID: "c", requestID: "rc", message: ActRules.declineMessage)
        #expect(ledger.result(error("c", ActRules.declineMessage, kind: "permission-rule"))
            == .denialConfirmed(toolUseID: "c"))

        _ = ledger.saw(call("d", ActChat.saveIssue))
        _ = ledger.held(request(requestID: "rd", toolUseID: "d"))
        ledger.denied(toolUseID: "d", requestID: "rd", message: ActRules.declineMessage)
        #expect(ledger.result(ok("d")) == .end(.resultWithoutAllow), "a denied call that ran")

        #expect(ledger.result(ok("nobody")) == .end(.foreignResult))
        #expect(ledger.result(ToolResult(toolUseID: nil, isError: nil, text: "x")) == .end(.foreignResult))
    }

    /// No one asked Glint: only the CLI's own word says the call did not run.
    @Test func anUnaskedCallsResult() {
        var ledger = CallLedger(scope: ActChat.scope())
        _ = ledger.saw(call("w", ActChat.saveIssue))
        #expect(ledger.result(ok("w")) == .end(.resultWithoutAllow))
        var denied = CallLedger(scope: ActChat.scope())
        _ = denied.saw(call("w", ActChat.saveIssue))
        #expect(denied.result(error("w", "Permission denied by a rule", kind: "permission-rule"))
            == .denialConfirmed(toolUseID: "w"))
        var errored = CallLedger(scope: ActChat.scope())
        _ = errored.saw(call("w", ActChat.saveIssue))
        #expect(errored.result(error("w", "MCP error -32001: Request timed out")) == .end(.resultWithoutAllow))
    }

    /// A call to a tool the process never loaded — a name Claude guessed, a
    /// Never tool — is answered by the CLI itself, before any `can_use_tool`
    /// (2.1.278's binary): only its own "no such tool", for that very name,
    /// says it did not run; anything else ran on something other than
    /// Glint's answer (the review's F3).
    @Test func aToolNotLoadedIsJudgedByTheCLIsOwnWord() {
        let guessed = "mcp__claude_ai_Linear__create_issue"
        func noSuch(_ name: String, _ hint: String = "") -> String {
            "<tool_use_error>Error: No such tool available: \(name)\(hint)</tool_use_error>"
        }
        var ledger = CallLedger(scope: ActChat.scope())
        #expect(ledger.saw(call("g", guessed)) == [])
        #expect(ledger.entries["g"] == .notLoaded(guessed))
        #expect(ledger.hasUnaskedCallOut, "with no answer yet it is out")
        #expect(ledger.result(error("g", noSuch(guessed))) == .noSuchTool(toolUseID: "g"))
        #expect(!ledger.hasUnaskedCallOut)
        // A Never tool, with the hint the CLI adds.
        _ = ledger.saw(call("n", ActChat.deleteIssue))
        let hint = ". A permissions deny rule now blocks this tool; do not call it again."
        #expect(ledger.result(error("n", noSuch(ActChat.deleteIssue, hint))) == .noSuchTool(toolUseID: "n"))
        #expect(ledger.atTurnEnd() == .ok(withdrawn: []))

        let others: [(ToolResult, String)] = [
            (ok("x"), "a success"),
            (ToolResult(toolUseID: "x", isError: nil, text: noSuch(guessed)), "not an error"),
            (error("x", "MCP error -32001: Request timed out"), "a vendor's error"),
            (error("x", noSuch(guessed), kind: "permission-rule"), "the CLI's meta on it"),
            (error("x", noSuch(guessed + "_v2")), "a longer name"),
            (error("x", noSuch("mcp__claude_ai_Linear__create")), "a name the call's begins with"),
            (error("x", noSuch(guessed) + " and then some"), "words after the tag"),
            (error("x", noSuch(guessed, " and then some")), "no hint's `. `"),
            (error("x", "Error: No such tool available: \(guessed)"), "no tags"),
        ]
        for (result, why) in others {
            var fresh = CallLedger(scope: ActChat.scope())
            _ = fresh.saw(call("x", guessed))
            #expect(fresh.result(result) == .end(.resultWithoutAllow), "\(why)")
        }
        // A tool the process did load is asked about, never told so: its
        // "no such tool" is no word of Glint's rules.
        var asked = CallLedger(scope: ActChat.scope())
        _ = asked.saw(call("w", ActChat.saveIssue))
        #expect(asked.result(error("w", noSuch(ActChat.saveIssue))) == .end(.resultWithoutAllow))
        // No answer by the turn's end: not the CLI's way.
        var silent = CallLedger(scope: ActChat.scope())
        _ = silent.saw(call("g", guessed))
        #expect(silent.atTurnEnd() == .end(.mayHaveHappened(.unansweredCall)))
        // Glint denying one the CLI asked about after all settles it.
        var askedAnyway = CallLedger(scope: ActChat.scope())
        _ = askedAnyway.saw(call("g", guessed))
        let wasHeld = askedAnyway.held(request(tool: guessed, requestID: "rg", toolUseID: "g"))
        #expect(wasHeld)
    }

    /// What may still be running in a turn — a read, or a call Glint allowed —
    /// so the CLI may still be writing its result; nothing else is.
    @Test func whatIsStillRunning() {
        var ledger = CallLedger(scope: ActChat.scope())
        #expect(!ledger.hasRunningCall)
        _ = ledger.saw(call("w", ActChat.saveIssue))
        _ = ledger.saw(call("g", "mcp__claude_ai_Linear__create_issue"))
        #expect(!ledger.hasRunningCall, "asked or never loaded: nothing runs before an answer")
        _ = ledger.saw(call("r", ActChat.listTeams))
        #expect(ledger.hasRunningCall)
        _ = ledger.result(ok("r"))
        #expect(!ledger.hasRunningCall)
        _ = ledger.held(request(requestID: "rw", toolUseID: "w"))
        #expect(!ledger.hasRunningCall, "a held call waits on the card")
        ledger.allowed(ActRules.AllowedCall(requestID: "rw", toolUseID: "w", sent: [:]))
        #expect(ledger.hasRunningCall)
        _ = ledger.result(ok("w"))
        #expect(!ledger.hasRunningCall)
    }

    /// A withdrawal of a held call, then the CLI's denial: nothing ran. A
    /// success instead: it ran on another answer. One that crossed an allow:
    /// never "Sent".
    @Test func withdrawals() {
        var ledger = CallLedger(scope: ActChat.scope())
        _ = ledger.held(request(requestID: "r1", toolUseID: "t1"))
        #expect(ledger.withdrew(requestID: "r1") == .held(toolUseID: "t1"))
        #expect(ledger.isWithdrawnOutstanding(requestID: "r1"))
        #expect(ledger.result(error("t1", ActRules.measuredDenialText, kind: "user-rejected"))
            == .withdrawnConfirmed(toolUseID: "t1", requestID: "r1"))
        #expect(!ledger.isWithdrawnOutstanding(requestID: "r1"))

        _ = ledger.held(request(requestID: "r2", toolUseID: "t2"))
        _ = ledger.withdrew(requestID: "r2")
        #expect(ledger.result(ok("t2")) == .end(.resultWithoutAllow))

        var crossed = CallLedger(scope: ActChat.scope())
        _ = crossed.held(request(requestID: "r3", toolUseID: "t3"))
        crossed.allowed(ActRules.AllowedCall(requestID: "r3", toolUseID: "t3", sent: [:]))
        #expect(crossed.withdrew(requestID: "r3") == .allowed)
        #expect(crossed.result(ok("t3")) == .end(.withdrawnAfterAllow))
        #expect(crossed.withdrew(requestID: "nobody") == .unknown)
    }

    /// A second request for a call already past asking is no CLI's.
    @Test func aSecondRequestForOneCallIsRefused() {
        var ledger = CallLedger(scope: ActChat.scope())
        let first = ledger.held(request(requestID: "r1", toolUseID: "t1"))
        #expect(first)
        ledger.allowed(ActRules.AllowedCall(requestID: "r1", toolUseID: "t1", sent: [:]))
        let afterAllow = ledger.held(request(requestID: "r2", toolUseID: "t1"))
        #expect(!afterAllow)
        ledger.denied(toolUseID: "t1", requestID: "r2", message: "m")
        let afterDeny = ledger.held(request(requestID: "r3", toolUseID: "t1"))
        #expect(!afterDeny)
    }

    /// The turn's end: an allowed call with no result may have happened; an
    /// asked call nobody asked Glint about may have run elsewhere; a read
    /// without one is fine; a card still held is drift; then the ledger is
    /// empty for the next turn.
    @Test func everyTurnEndStep() {
        var allowed = CallLedger(scope: ActChat.scope())
        _ = allowed.held(request())
        allowed.allowed(ActRules.AllowedCall(requestID: "r1", toolUseID: "t1", sent: [:]))
        #expect(allowed.atTurnEnd() == .end(.mayHaveHappened(.noResultAfterAllow)))

        var unasked = CallLedger(scope: ActChat.scope())
        _ = unasked.saw(call("w", ActChat.saveIssue))
        #expect(unasked.atTurnEnd() == .end(.mayHaveHappened(.unansweredCall)))
        var unnamed = CallLedger(scope: ActChat.scope())
        _ = unnamed.saw(call(nil, ActChat.saveIssue))
        #expect(unnamed.atTurnEnd() == .end(.mayHaveHappened(.unansweredCall)))

        var read = CallLedger(scope: ActChat.scope())
        _ = read.saw(call("r", ActChat.listTeams))
        _ = read.saw(call(nil, ActChat.listIssues))
        #expect(read.atTurnEnd() == .ok(withdrawn: []), "reads run unasked")

        var waiting = CallLedger(scope: ActChat.scope())
        _ = waiting.held(request())
        #expect(waiting.atTurnEnd() == .end(.refused(.protocolDrift("the turn ended while a call waited"))))

        var withdrawn = CallLedger(scope: ActChat.scope())
        _ = withdrawn.held(request())
        _ = withdrawn.withdrew(requestID: "r1")
        _ = withdrawn.held(request(requestID: "r2", toolUseID: "t2"))
        withdrawn.denied(toolUseID: "t2", requestID: "r2", message: "m")
        #expect(withdrawn.atTurnEnd() == .ok(withdrawn: ["t1"]))
        #expect(withdrawn.entries.isEmpty)
        #expect(!withdrawn.hasUnaskedCallOut)
    }

    /// "May have happened" outranks the rest at a turn's end.
    @Test func mayHaveHappenedOutranks() {
        var ledger = CallLedger(scope: ActChat.scope())
        _ = ledger.held(request(requestID: "r1", toolUseID: "t1"))
        _ = ledger.held(request(requestID: "r2", toolUseID: "t2"))
        ledger.allowed(ActRules.AllowedCall(requestID: "r2", toolUseID: "t2", sent: [:]))
        #expect(ledger.atTurnEnd() == .end(.mayHaveHappened(.noResultAfterAllow)))
    }

    // MARK: The last word

    /// Only "nothing was sent" can change, and only towards "may have
    /// happened": a late success, an asked call out, an allow still out.
    @Test func theLastWordOnlyEverGrowsMoreCareful() {
        let parsed = parseAll(ActWireFixtures.chatWriteToolUse + ActWireFixtures.chatWriteResult)
        let empty = CallLedger(scope: ActChat.scope())
        #expect(ActRules.lastWord(after: .closed, ledger: empty, late: []) == .closed)
        #expect(ActRules.lastWord(after: .refused(.cancelled), ledger: empty, late: parsed)
            == .mayHaveHappened(.resultWithoutAllow))
        #expect(ActRules.lastWord(after: .closed, ledger: empty, late: [parsed[0]])
            == .mayHaveHappened(.unansweredCall))
        var asked = CallLedger(scope: ActChat.scope())
        _ = asked.saw(call("w", ActChat.saveIssue))
        #expect(ActRules.lastWord(after: .idle, ledger: asked, late: []) == .mayHaveHappened(.unansweredCall))
        var allowed = CallLedger(scope: ActChat.scope())
        _ = allowed.held(request())
        allowed.allowed(ActRules.AllowedCall(requestID: "r1", toolUseID: "t1", sent: [:]))
        #expect(ActRules.lastWord(after: .refused(.cancelled), ledger: allowed, late: [])
            == .mayHaveHappened(.endedAfterAllow("the process ended")))
        // A held call Glint denied, its denial read late: nothing ran.
        var denied = CallLedger(scope: ActChat.scope())
        _ = denied.held(request(requestID: "r1", toolUseID: "toolu_glint_fixture_1"))
        denied.denied(toolUseID: "toolu_glint_fixture_1", requestID: "r1", message: ActRules.denyMessage)
        #expect(ActRules.lastWord(after: .refused(.cancelled), ledger: denied, late: parseAll(ActWireFixtures.denied))
            == .refused(.cancelled))
        // A late read and its result change nothing.
        let read = parseAll(ActWireFixtures.chatReadToolUse + ActWireFixtures.chatReadResult)
        #expect(ActRules.lastWord(after: .closed, ledger: empty, late: read) == .closed)
        // "May have happened" stands.
        #expect(ActRules.lastWord(after: .mayHaveHappened(.foreignResult), ledger: allowed, late: parsed)
            == .mayHaveHappened(.foreignResult))
    }
}

private extension ActFieldClass {
    var isFrozen: Bool {
        if case .frozen = self { true } else { false }
    }
}
