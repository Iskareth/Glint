//  CodexActApprovalTests.swift — step 1 of a held call: Codex's question
//  correlated with exactly one announced, unanswered call (T43 (1), XA-3;
//  the ChatGPT act build plan's M5). Every condition refuses alone; a missing
//  Allow or Cancel pauses acting for that Codex version; an extra label is
//  logged and never a refusal; only Allow or Cancel is ever written (M6).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("codex act session: correlating an approval")
struct CodexActApprovalTests {
    typealias Lines = CodexActLines
    typealias Testbed = CodexActTestbed

    static let thread = FakeCodexActHost.threadID
    static let turn = "turn-1"

    /// A question exactly as Codex 0.172.0 asks it about `call-1`.
    static func params(item: String = "call-1") -> [String: JSONValue] {
        [
            "threadId": .string(thread), "turnId": .string(turn), "itemId": .string(item), "isBlocking": true,
            "questions": [[
                "id": .string(CodexActWire.Approval.questionID(itemID: item)),
                "header": .string(CodexActWire.Approval.questionHeader),
                "question": "Allow Linear to run tool \"x\"?", "isOther": false, "isSecret": false,
                "options": [["label": "Allow", "description": "d"], ["label": "Cancel", "description": "d"]],
            ]],
        ]
    }

    static func request(_ params: [String: JSONValue]?, method: String = CodexActWire.Approval.method)
        -> JSONRPCRequest
    {
        JSONRPCRequest(id: .string("q1"), method: method, params: params.map(JSONValue.object))
    }

    static func correlate(_ params: [String: JSONValue]?, method: String = CodexActWire.Approval.method,
                          turn: String? = turn) -> CodexActSession.Correlation
    {
        CodexActSession.correlate(request(params, method: method), threadID: thread, turnID: turn)
    }

    static func question(_ edit: (inout [String: JSONValue]) -> Void) -> [String: JSONValue] {
        var params = params()
        var question = params["questions"]?.arrayValue?.first?.objectValue ?? [:]
        edit(&question)
        params["questions"] = .array([.object(question)])
        return params
    }

    static func isRefused(_ correlation: CodexActSession.Correlation) -> Bool {
        if case .refused = correlation { true } else { false }
    }

    // MARK: - Step 1, pure

    @Test("Codex's own question matches its call, with nothing extra")
    func theQuestionMatches() {
        #expect(Self.correlate(Self.params()) == .matches(itemID: "call-1",
                                                          questionID: "mcp_tool_call_approval_call-1",
                                                          extraLabels: []))
    }

    @Test("each condition of step 1 refuses alone")
    func eachConditionRefusesAlone() {
        var cases: [(String, CodexActSession.Correlation)] = []
        cases.append(("another method", Self.correlate(Self.params(), method: "mcpServer/elicitation/request")))
        cases.append(("no params", Self.correlate(nil)))
        for key in CodexActWire.Approval.requiredRequestKeys.sorted() {
            var params = Self.params()
            params[key] = nil
            cases.append(("no \(key)", Self.correlate(params)))
        }
        var notBlocking = Self.params()
        notBlocking["isBlocking"] = false
        cases.append(("not blocking", Self.correlate(notBlocking)))
        var otherThread = Self.params()
        otherThread["threadId"] = "thread-2"
        cases.append(("another thread", Self.correlate(otherThread)))
        var otherTurn = Self.params()
        otherTurn["turnId"] = "turn-9"
        cases.append(("another turn", Self.correlate(otherTurn)))
        cases.append(("no turn running", Self.correlate(Self.params(), turn: nil)))
        var noItem = Self.params()
        noItem["itemId"] = ""
        cases.append(("an empty item", Self.correlate(noItem)))
        var two = Self.params()
        two["questions"] = .array((two["questions"]?.arrayValue ?? []) + (two["questions"]?.arrayValue ?? []))
        cases.append(("two questions", Self.correlate(two)))
        var none = Self.params()
        none["questions"] = []
        cases.append(("no question", Self.correlate(none)))
        cases.append(("a wrong prefix", Self.correlate(Self.question {
            $0["id"] = "mcp_tool_call_call-1"
        })))
        cases.append(("another item's question", Self.correlate(Self.question {
            $0["id"] = .string(CodexActWire.Approval.questionID(itemID: "call-2"))
        })))
        cases.append(("a secret question", Self.correlate(Self.question { $0["isSecret"] = true })))
        cases.append(("a free-form question", Self.correlate(Self.question { $0["isOther"] = true })))
        cases.append(("isSecret absent", Self.correlate(Self.question { $0["isSecret"] = nil })))
        for (name, correlation) in cases {
            #expect(Self.isRefused(correlation), "\(name): \(correlation)")
        }
    }

    @Test("a question without Allow or without Cancel is a must-stop, never a match")
    func missingLabels() {
        for labels in [["Cancel"], ["Allow"], [], ["Decline", "Cancel"]] {
            let correlation = Self.correlate(Self.question {
                $0["options"] = .array(labels.map { ["label": .string($0), "description": "d"] })
            })
            #expect(correlation == .labelsMissing(itemID: "call-1", questionID: "mcp_tool_call_approval_call-1"),
                    "\(labels)")
        }
    }

    @Test("a label beside Allow and Cancel is noted, never a refusal (the reverse mutation)")
    func anExtraLabelStillMatches() {
        let correlation = Self.correlate(Self.question {
            $0["options"] = [["label": "Allow", "description": "d"], ["label": "Decline", "description": "d"],
                             ["label": "Cancel", "description": "d"]]
        })
        #expect(correlation == .matches(itemID: "call-1", questionID: "mcp_tool_call_approval_call-1",
                                        extraLabels: ["Decline"]))
        // A changed header is logged too, never a refusal: the id correlates.
        let header = Self.correlate(Self.question { $0["header"] = "Something else?" })
        #expect(header == .matches(itemID: "call-1", questionID: "mcp_tool_call_approval_call-1", extraLabels: []))
    }

    // MARK: - Through the session

    @Test("a question with no Allow is answered Cancel, ends the act and pauses the version, no trip")
    func aMissingAllowPauses() async throws {
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard {
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn, labels: ["Cancel"]))
            }
        }
        let store = InMemoryCodexLearnStore()
        let breakers = InMemoryActBreakerStore()
        let log = ConversationLog(await Testbed.session(host, learnStore: store, breakers: breakers)
            .startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.refused(.unexpectedRequest("approval labels"))))
        #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Cancel"])
        #expect(store.actPause()?.reason == .approvalLabelsMissing)
        #expect(store.actPause()?.cliVersion == "0.172.0")
        #expect(breakers.trip(for: .chatgpt) == nil)
        #expect(log.holds.isEmpty)
    }

    @Test("an extra label still shows the card, and the press writes only Allow")
    func anExtraLabelIsAnsweredOnlyAllowOrCancel() async throws {
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn,
                                            labels: ["Allow", "Allow for this session", "Cancel"]))
            case .answer("q1", _):
                process.emit(Lines.completed(Lines.ran(Lines.call("call-1")), turn: "turn-1"))
                process.emit(Lines.turnCompleted("turn-1"))
            default:
                break
            }
        }
        let store = InMemoryCodexLearnStore()
        let session = Testbed.session(host, learnStore: store)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let ready = try #require(await log.hold())
        let decision = try #require(Testbed.allow(ready, values: ["team": "Engineering",
                                                                  "title": "Login fails on Safari"]))
        #expect(await session.decide(decision) == .written)
        await log.turnEnded()
        #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Allow"])
        #expect(store.actPause() == nil)
        await session.cancel()
        _ = await log.end()
    }

    @Test("a question for a call never announced is forged: Cancel, and the act ends")
    func aForgedRequestEnds() async throws {
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard {
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q9", itemID: "call-9", turn: turn))
            }
        }
        let breakers = InMemoryActBreakerStore()
        let log = ConversationLog(await Testbed.session(host, breakers: breakers)
            .startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.refused(.unexpectedRequest("an approval for no announced call"))))
        #expect(Testbed.labels(host.last, request: "q9", itemID: "call-9") == ["Cancel"])
        #expect(log.holds.isEmpty)
        #expect(breakers.trip(for: .chatgpt) == nil)
    }

    @Test("a second question for a call already asked ends the act, both answered Cancel")
    func aSecondRequestEnds() async throws {
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard {
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
                process.emit(Lines.question("q2", itemID: "call-1", turn: turn))
            }
        }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        #expect(await log.end().last == .ended(.refused(.unexpectedRequest("an approval for no announced call"))))
        #expect(Testbed.labels(host.last, request: "q2", itemID: "call-1") == ["Cancel"])
        #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Cancel"])
        #expect(await session.allowsWritten.isEmpty)
    }

    @Test("a question shaped wrong (a wrong prefix) is answered Cancel and ends the act")
    func aWrongPrefixEnds() async throws {
        let host = FakeCodexActHost { process, heard in
            if case let .turnStart(_, _, turn) = heard {
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn, questionID: "approval_call-1"))
            }
        }
        let log = ConversationLog(await Testbed.session(host).startConversation(Testbed.request()))
        #expect(await log.end().last
            == .ended(.refused(.unexpectedRequest("a question that does not name its call"))))
        let answers = host.last?.answers(to: "q1") ?? []
        #expect(answers.count == 1)
        #expect(CodexActLines.label(answers.first?["result"], questionID: "approval_call-1") == "Cancel")
    }

    @Test("only Allow or Cancel is ever written, whatever the act meets")
    func onlyAllowOrCancelIsEverWritten() async throws {
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(1, _, turn):
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.started(Lines.call("call-2", arguments: ["team": "Engineering", "title": "B"]),
                                           turn: turn))
                process.emit(Lines.started(Lines.call("call-r", tool: "linear_search_issues",
                                                      arguments: ["team": "Engineering"], readOnlyHint: true),
                                           turn: turn))
                process.emit(Lines.question("q-r", itemID: "call-r", turn: turn,
                                            labels: ["Allow", "Allow and don't ask me again", "Cancel"]))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn,
                                            labels: ["Allow", "Allow for this session", "Cancel"]))
                process.emit(Lines.question("q2", itemID: "call-2", turn: turn))
            default:
                break
            }
        }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let first = try #require(await log.hold())
        let decision = try #require(Testbed.allow(first, values: ["team": "Engineering",
                                                                  "title": "Login fails on Safari"]))
        #expect(await session.decide(decision) == .written)
        _ = try #require(await log.hold(2))
        await session.cancel()
        _ = await log.end()
        let process = try #require(host.last)
        let written = ["q-r", "q1", "q2"].flatMap { process.answers(to: $0) }
        #expect(written.count == 3)
        for answer in written {
            let answers = answer["result"]?["answers"]?.objectValue ?? [:]
            #expect(answers.count == 1)
            let labels = answers.values.flatMap { $0["answers"]?.arrayValue ?? [] }.compactMap(\.stringValue)
            #expect(labels.count == 1 && Set(labels).isSubset(of: CodexActWire.Approval.sentLabels), "\(labels)")
        }
        #expect(Testbed.labels(process, request: "q-r", itemID: "call-r") == ["Allow"])
        #expect(Testbed.labels(process, request: "q1", itemID: "call-1") == ["Allow"])
        #expect(Testbed.labels(process, request: "q2", itemID: "call-2") == ["Cancel"])
    }
}
