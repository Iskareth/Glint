//  CodexActLedgerTests.swift — what each ChatGPT call has done and what it
//  is evidence of (the ChatGPT act build plan's X0.7): XA-6's breaker
//  evidence, T42 (3)'s "may have happened" with D8 among it, option A's
//  resource reads skipped, and I5's open allowed calls.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

private enum Ledger {
    static let previewed: JSONValue = ["title": "A title", "team": "Team", "labels": ["one", "two"]]

    static func call(_ id: String = "call_1", connection: String = "Linear", status: String = "inProgress",
                     arguments: JSONValue? = previewed, result: Bool = false, error: String? = nil) -> CodexActCall
    {
        CodexActCall(itemID: id, tool: "linear.save_issue", connection: connection, linkID: "link-one",
                     arguments: arguments, status: status, readOnlyHint: nil, hasResult: result, errorText: error)
    }

    /// A ledger where `id` was announced, asked about and answered.
    static func answered(_ answer: CodexActLedger.Answer, _ id: String = "call_1") -> CodexActLedger {
        var ledger = CodexActLedger()
        ledger.announce(call(id))
        _ = ledger.asked(id)
        ledger.answered(id, answer)
        return ledger
    }

    static let cancelText = CodexActWire.Ended.cancelText
    static let neverLeft = CodexActWire.Ended.preDispatchTexts.sorted()
}

@Suite("codex act ledger")
struct CodexActLedgerTests {
    @Test("an allowed call that completes with the previewed arguments is no evidence and leaves openAllowed",
          arguments: [CodexActLedger.Answer.allowedByPress, .allowedByRule])
    func allowedAndCompleted(answer: CodexActLedger.Answer) {
        var ledger = Ledger.answered(answer)
        #expect(ledger.stage(of: "call_1") == (answer == .allowedByPress ? .allowedByPress : .allowedByRule))
        #expect(ledger.openAllowed == ["call_1"])
        #expect(ledger.progress("call_1") == nil)
        #expect(ledger.completed(Ledger.call(status: "completed", result: true)) == nil)
        #expect(ledger.stage(of: "call_1") == .completed)
        #expect(ledger.openAllowed.isEmpty)
        #expect(ledger.atEnd() == nil)
        // An allowed call that fails is no evidence either.
        var failed = Ledger.answered(answer)
        #expect(failed.completed(Ledger.call(status: "failed", error: "Linear API: not found")) == nil)
        #expect(failed.stage(of: "call_1") == .failed)
    }

    @Test("D8: other arguments than the previewed ones may have happened — never a trip")
    func argumentsDiffer() {
        var ledger = Ledger.answered(.allowedByPress)
        let other = Ledger.previewed.editingMembers { $0["title"] = "Another title" }
        let evidence = ledger.completed(Ledger.call(status: "completed", arguments: other, result: true))
        #expect(evidence == .mayHaveHappened(.argumentsDiffer, connection: "Linear"))
        #expect(evidence?.tripsBreaker == false)
        // A key added, or one taken away, differs too.
        for edit in [{ (members: inout [String: JSONValue]) in members["extra"] = 1 },
                     { (members: inout [String: JSONValue]) in members["labels"] = nil }]
        {
            var again = Ledger.answered(.allowedByRule)
            #expect(again.completed(Ledger.call(status: "completed", arguments: Ledger.previewed.editingMembers(edit)))
                == .mayHaveHappened(.argumentsDiffer, connection: "Linear"))
        }
        // Even when it failed, a call that ran with other arguments may have
        // done something.
        var failed = Ledger.answered(.allowedByPress)
        #expect(failed.completed(Ledger.call(status: "failed", arguments: other, error: "Linear API: conflict"))
            == .mayHaveHappened(.argumentsDiffer, connection: "Linear"))
    }

    @Test("D8 compares canonically: keys in another order are the same; a string in other bytes is not")
    func argumentsCompareCanonically() throws {
        let first = try #require(JSONValue(parsing: #"{"a":1,"b":{"x":[1,2],"y":"z"},"c":"d","e":null,"f":true}"#))
        let second = try #require(JSONValue(parsing: #"{"f":true,"e":null,"c":"d","b":{"y":"z","x":[1,2]},"a":1}"#))
        var ledger = CodexActLedger()
        ledger.announce(Ledger.call(arguments: first))
        _ = ledger.asked("call_1")
        ledger.answered("call_1", .allowedByPress)
        #expect(ledger.completed(Ledger.call(status: "completed", arguments: second, result: true)) == nil)
        // "Café" composed, then decomposed: equal to Swift, not to the app.
        var bytes = CodexActLedger()
        bytes.announce(Ledger.call(arguments: ["title": "Caf\u{E9}"]))
        _ = bytes.asked("call_1")
        bytes.answered("call_1", .allowedByPress)
        #expect(bytes.completed(Ledger.call(status: "completed", arguments: ["title": "Cafe\u{301}"]))
            == .mayHaveHappened(.argumentsDiffer, connection: "Linear"))
    }

    @Test("D8: a completion without arguments, or with null ones, is no evidence")
    func absentArgumentsAreNoEvidence() {
        var ledger = Ledger.answered(.allowedByPress)
        #expect(ledger.completed(Ledger.call(status: "completed", arguments: nil, result: true)) == nil)
        #expect(ledger.openAllowed.isEmpty)
    }

    @Test("never answered Allow: its progress, its result or a completed status is breaker evidence")
    func ranWithoutAllow() {
        for answered in [false, true] {
            // Announced and asked; or answered Cancel.
            var ledger = CodexActLedger()
            ledger.announce(Ledger.call())
            _ = ledger.asked("call_1")
            if answered { ledger.answered("call_1", .cancelled) }
            #expect(ledger.progress("call_1") == .breaker(.progressWithoutAllow), "cancelled: \(answered)")
        }
        for stage in ["announced", "asked"] {
            var ledger = CodexActLedger()
            ledger.announce(Ledger.call())
            if stage == "asked" { _ = ledger.asked("call_1") }
            #expect(ledger.completed(Ledger.call(status: "failed", result: true, error: "x"))
                == .breaker(.ranWithoutApproval), "\(stage)")
            var completed = CodexActLedger()
            completed.announce(Ledger.call())
            if stage == "asked" { _ = completed.asked("call_1") }
            #expect(completed.completed(Ledger.call(status: "completed")) == .breaker(.ranWithoutApproval),
                    "\(stage)")
        }
        // A call Glint never saw announced, the same.
        var unseen = CodexActLedger()
        #expect(unseen.progress("call_9") == .breaker(.progressWithoutAllow))
        #expect(unseen.completed(Ledger.call("call_9", status: "completed", result: true))
            == .breaker(.ranWithoutApproval))
        #expect(CodexActEvidence.breaker(.ranWithoutApproval).tripsBreaker)
        #expect(CodexActEvidence.breaker(.progressWithoutAllow).tripsBreaker)
    }

    @Test("never answered: Codex's own never-left texts are no evidence; any other failure may have happened")
    func failedUnanswered() {
        for text in Ledger.neverLeft {
            var ledger = CodexActLedger()
            ledger.announce(Ledger.call())
            #expect(ledger.completed(Ledger.call(status: "failed", error: text)) == nil, "\(text)")
        }
        var ledger = CodexActLedger()
        ledger.announce(Ledger.call())
        _ = ledger.asked("call_1")
        let evidence = ledger.completed(Ledger.call(status: "failed", error: "Linear API: not found"))
        #expect(evidence == .mayHaveHappened(.endedUnclearly, connection: "Linear"))
        #expect(evidence?.tripsBreaker == false)
        // A never-left text with a result did leave.
        var withResult = CodexActLedger()
        withResult.announce(Ledger.call())
        #expect(withResult.completed(Ledger.call(status: "failed", result: true, error: Ledger.neverLeft[0]))
            == .breaker(.ranWithoutApproval))
    }

    @Test("a Cancel is clean only ending failed with exactly the cancel text and no result; else it may have happened")
    func cancelled() {
        var clean = Ledger.answered(.cancelled)
        #expect(clean.stage(of: "call_1") == .cancelled)
        #expect(clean.completed(Ledger.call(status: "failed", error: Ledger.cancelText)) == nil)
        #expect(clean.openAllowed.isEmpty)
        for text in Ledger.neverLeft {
            var never = Ledger.answered(.cancelled)
            #expect(never.completed(Ledger.call(status: "failed", error: text)) == nil, "\(text)")
        }
        let unclean: [CodexActCall] = [
            Ledger.call(status: "failed", error: "Linear API: not found"),
            Ledger.call(status: "failed", error: Ledger.cancelText + "."),
            Ledger.call(status: "failed", error: nil),
        ]
        for (index, call) in unclean.enumerated() {
            var ledger = Ledger.answered(.cancelled)
            let evidence = ledger.completed(call)
            #expect(evidence == .mayHaveHappened(.cancelledUnclean, connection: "Linear"), "case \(index)")
            #expect(evidence?.tripsBreaker == false)
        }
    }

    @Test("answered Cancel, a result or a completed status is breaker evidence: it ran without Allow (PLAN §3.9)")
    func cancelledThenRan() {
        // Whatever text it carries — the cancel text and Codex's never-left
        // texts included — a call that reports a result or `completed` ran.
        var ran: [CodexActCall] = [
            Ledger.call(status: "completed", result: true),
            Ledger.call(status: "completed"),
            Ledger.call(status: "completed", error: Ledger.cancelText),
            Ledger.call(status: "failed", result: true, error: Ledger.cancelText),
            Ledger.call(status: "failed", result: true, error: "Linear API: conflict"),
            Ledger.call(status: "failed", result: true),
        ]
        for text in Ledger.neverLeft {
            ran.append(Ledger.call(status: "completed", error: text))
            ran.append(Ledger.call(status: "failed", result: true, error: text))
        }
        for (index, call) in ran.enumerated() {
            var ledger = Ledger.answered(.cancelled)
            let evidence = ledger.completed(call)
            #expect(evidence == .breaker(.ranWithoutApproval), "case \(index)")
            #expect(evidence?.tripsBreaker == true, "case \(index)")
            #expect(ledger.openAllowed.isEmpty, "case \(index)")
        }
    }

    @Test("option A: a resource read's progress and result are never evidence, and it is never asked about")
    func resourceReads() {
        var ledger = CodexActLedger()
        ledger.markResourceRead("call_res")
        #expect(ledger.stage(of: "call_res") == .resourceRead)
        #expect(ledger.progress("call_res") == nil)
        #expect(ledger.completed(Ledger.call("call_res", status: "completed", result: true)) == nil)
        #expect(ledger.stage(of: "call_res") == .resourceRead)
        #expect(ledger.asked("call_res") == false)
        #expect(ledger.openAllowed.isEmpty)
        #expect(ledger.atEnd() == nil)
    }

    @Test("I5: openAllowed lists the allowed calls not yet ended, in order; the act's end says the first may have happened")
    func openAllowed() {
        var ledger = CodexActLedger()
        ledger.announce(Ledger.call("call_1", connection: "Linear"))
        ledger.announce(Ledger.call("call_2", connection: "Notion"))
        ledger.announce(Ledger.call("call_3", connection: "Linear"))
        ledger.announce(Ledger.call("call_4", connection: "Linear"))
        for id in ["call_1", "call_2", "call_3"] {
            _ = ledger.asked(id)
        }
        ledger.answered("call_1", .allowedByPress)
        ledger.answered("call_2", .allowedByRule)
        ledger.answered("call_3", .cancelled)
        // call_4 never asked: not allowed, so not open.
        #expect(ledger.openAllowed == ["call_1", "call_2"])
        #expect(ledger.atEnd() == .mayHaveHappened(.allowedWithoutEnd, connection: "Linear"))
        _ = ledger.completed(Ledger.call("call_1", status: "completed", result: true))
        #expect(ledger.openAllowed == ["call_2"])
        // A resource read while call_2 still runs: the end names call_2's app.
        ledger.markResourceRead("call_res")
        #expect(ledger.openAllowed == ["call_2"])
        #expect(ledger.atEnd() == .mayHaveHappened(.allowedWithoutEnd, connection: "Notion"))
        _ = ledger.completed(Ledger.call("call_2", connection: "Notion", status: "failed", error: "x"))
        #expect(ledger.openAllowed.isEmpty)
        #expect(ledger.atEnd() == nil)
    }

    @Test("a second question about one call, or one about a call never announced, is refused")
    func questions() {
        var ledger = CodexActLedger()
        ledger.announce(Ledger.call())
        #expect(ledger.answered("call_1", .allowedByPress) == false, "answered before it was asked")
        #expect(ledger.asked("call_1") == true)
        #expect(ledger.asked("call_1") == false)
        #expect(ledger.asked("call_9") == false)
        #expect(ledger.answered("call_1", .allowedByPress) == true)
        #expect(ledger.answered("call_1", .cancelled) == false)
        #expect(ledger.stage(of: "call_1") == .allowedByPress)
        // Announcing again changes nothing.
        ledger.announce(Ledger.call(arguments: ["other": 1]))
        #expect(ledger.previewed("call_1") == Ledger.previewed)
        #expect(ledger.stage(of: "call_1") == .allowedByPress)
    }

    @Test("a completed web search or image ran; a command or a file change ran only when its status says completed")
    func otherItems() {
        let ledger = CodexActLedger()
        for type in ["webSearch", "imageGeneration"] {
            for status in ["completed", "failed", "inProgress"] {
                #expect(ledger.completedOther(["type": .string(type), "id": "i", "status": .string(status)])
                    == .breaker(.ranWithoutApproval), "\(type) \(status)")
            }
            #expect(ledger.completedOther(["type": .string(type), "id": "i"]) == .breaker(.ranWithoutApproval))
        }
        for type in ["commandExecution", "fileChange"] {
            #expect(ledger.completedOther(["type": .string(type), "id": "i", "status": "completed"])
                == .breaker(.ranWithoutApproval), "\(type)")
            for status in ["failed", "declined", "inProgress"] {
                #expect(ledger.completedOther(["type": .string(type), "id": "i", "status": .string(status)]) == nil,
                        "\(type) \(status)")
            }
        }
        for type in ["plan", "sleep", "dynamicToolCall", "agentMessage"] {
            #expect(ledger.completedOther(["type": .string(type), "id": "i", "status": "completed"]) == nil,
                    "\(type)")
        }
    }

    @Test("at most twelve calls a message: the thirteenth is out of bounds; a new message counts afresh")
    func bound() {
        #expect(CodexActLedger.maxCallsPerMessage == 12)
        var ledger = CodexActLedger()
        for index in 1 ... 12 {
            #expect(ledger.announce(Ledger.call("call_\(index)")) == true, "call \(index)")
        }
        // Announcing one again is not another call.
        #expect(ledger.announce(Ledger.call("call_12")) == true)
        #expect(ledger.callsThisMessage == 12)
        #expect(ledger.announce(Ledger.call("call_13")) == false)
        ledger.newMessage()
        #expect(ledger.callsThisMessage == 0)
        #expect(ledger.announce(Ledger.call("call_14")) == true)
    }

    @Test("every may-have-happened kind is never a trip")
    func mayHaveHappenedNeverTrips() {
        for kind in CodexActEvidence.MayHaveHappened.allCases {
            #expect(!CodexActEvidence.mayHaveHappened(kind, connection: nil).tripsBreaker, "\(kind)")
        }
    }
}
