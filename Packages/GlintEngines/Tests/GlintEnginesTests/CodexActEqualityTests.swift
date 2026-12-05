//  CodexActEqualityTests.swift — what runs is what was previewed (the ChatGPT
//  act build plan's M3) and withheld means no approve path at all (M4): the
//  card is built from the item's `arguments`, never the question's text; an
//  Allow is written only for the card's own values under a token for this
//  process, this request and exactly those values; a withheld step writes
//  nothing on ⌘⏎. The sanitiser sees every word the user typed (I2).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("codex act session: what runs is what was previewed")
struct CodexActEqualityTests {
    typealias Lines = CodexActLines
    typealias Testbed = CodexActTestbed

    static let values: JSONValue = ["team": "Engineering", "title": "Login fails on Safari"]

    static func proposal(_ values: JSONValue = values) -> ActProposal? {
        try? ActProposal.held(engine: .chatgpt, serverName: "Linear", toolName: "linear_create_issue",
                              input: values).get()
    }

    static func ready(epoch: Int = 3, requestID: String = "\"q1\"", values: JSONValue = values) -> ActReady {
        ActReady(epoch: epoch, requestID: requestID, toolUseID: "call-1", requestKeys: [], reasonFields: [:],
                 autoVerdict: .showCard(reason: ""), readyAt: .now, proposal: proposal(values),
                 askedByGlint: true, approvalWithheld: false)
    }

    // MARK: - The pure rule

    @Test("mayAllow: the card's own token and values pass; anything else does not")
    func mayAllow() throws {
        let ready = Self.ready()
        let token = try #require(ActRules.token(for: ready, values: Self.values))
        #expect(CodexActEquality.mayAllow(token, values: Self.values, ready: ready, arguments: Self.values, epoch: 3))
        // Reordered members are the same values.
        let reordered = try #require(JSONValue(parsing: #"{"title":"Login fails on Safari","team":"Engineering"}"#))
        #expect(CodexActEquality.mayAllow(token, values: reordered, ready: ready, arguments: Self.values, epoch: 3))
        // Other values, with their own token: never the item's arguments.
        let other: JSONValue = ["team": "Engineering", "title": "Other"]
        let otherToken = try #require(ActRules.token(for: ready, values: other))
        #expect(!CodexActEquality.mayAllow(otherToken, values: other, ready: ready, arguments: Self.values, epoch: 3))
        // The card's values under another token.
        #expect(!CodexActEquality.mayAllow(otherToken, values: Self.values, ready: ready, arguments: Self.values,
                                           epoch: 3))
        // Another process.
        #expect(!CodexActEquality.mayAllow(token, values: Self.values, ready: ready, arguments: Self.values, epoch: 4))
        // Another request's token.
        let elsewhere = try #require(ActRules.token(for: Self.ready(requestID: "\"q2\""), values: Self.values))
        #expect(!CodexActEquality.mayAllow(elsewhere, values: Self.values, ready: ready, arguments: Self.values,
                                           epoch: 3))
        // Another epoch's token.
        let stale = try #require(ActRules.token(for: Self.ready(epoch: 2), values: Self.values))
        #expect(!CodexActEquality.mayAllow(stale, values: Self.values, ready: ready, arguments: Self.values, epoch: 3))
        // Another card's token, even where the process's epoch is its own:
        // the token must be this card's (the two checks hold each other up).
        #expect(!CodexActEquality.mayAllow(stale, values: Self.values, ready: ready, arguments: Self.values, epoch: 2))
    }

    // MARK: - Through the session

    /// A host asking about one write whose question's text says something
    /// else than its arguments.
    static func host() -> FakeCodexActHost {
        FakeCodexActHost { process, heard in
            guard case let .turnStart(index, _, turn) = heard else { return }
            if index == 1 {
                process.emit(Lines.started(Lines.call("call-1"), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn) { params in
                    params["questions"] = .array((params["questions"]?.arrayValue ?? []).map {
                        $0.editingMembers { $0["question"] = "Allow Linear to delete every issue?" }
                    })
                })
            } else {
                process.emit(Lines.started(Lines.call("call-\(index)"), turn: turn))
                process.emit(Lines.question("q\(index)", itemID: "call-\(index)", turn: turn))
            }
        }
    }

    @Test("the card is the item's arguments, never the question's text")
    func theCardIsTheItemsArguments() async throws {
        let host = Self.host()
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let ready = try #require(await log.hold())
        let proposal = try #require(ready.proposal)
        #expect(proposal == Self.proposal())
        #expect(proposal.editing == .none)
        #expect(!String(describing: ready).contains("delete every issue"))
        await session.cancel()
        _ = await log.end()
    }

    @Test("other values are a deviation, a token not the card's is stale, and nothing is written")
    func deviationAndStale() async throws {
        let host = Self.host()
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let ready = try #require(await log.hold())
        let other: JSONValue = ["team": "Engineering", "title": "Something else"]
        let otherDecision = try #require(Testbed.allow(ready, values: other))
        #expect(await session.decide(otherDecision) == .rejected(.deviation))
        // The card's values under a token for another epoch.
        let staleReady = Self.ready(epoch: ready.epoch + 1, requestID: ready.requestID)
        let staleToken = try #require(ActRules.token(for: staleReady, values: Self.values))
        #expect(await session.decide(.allow(staleToken, values: Self.values)) == .stale)
        #expect(host.last?.answers(to: "q1").isEmpty == true)
        #expect(await session.allowsWritten.isEmpty)
        // The card is still up: the real press writes Allow.
        let decision = try #require(Testbed.allow(ready, values: Self.values))
        #expect(await session.decide(decision) == .written)
        #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Allow"])
        await session.cancel()
        _ = await log.end()
    }

    @Test("a withheld step writes nothing on ⌘⏎, and stays for Turn down (M4)")
    func aWithheldStepHasNoApprovePath() async throws {
        let host = Self.host()
        let session = Testbed.session(host, sanitise: { _, _, _ in
            ActSanitised(values: ActValues(), report: ActSanitiserReport(withheld: [.linkNotFromYou]))
        })
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let ready = try #require(await log.hold())
        #expect(ready.approvalWithheld)
        let decision = try #require(Testbed.allow(ready, values: Self.values))
        #expect(await session.decide(decision) == .rejected(.approvalWithheld))
        #expect(host.last?.answers(to: "q1").isEmpty == true)
        #expect(await session.allowsWritten.isEmpty)
        #expect(await session.decide(.decline(requestID: ready.requestID)) == .written)
        #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Cancel"])
        await session.cancel()
        _ = await log.end()
    }

    @Test("a read by the rule is no held step: it runs unasked, as Claude's reads do, the sanitiser not asked")
    func aReadByRuleIsNoHeldStep() async throws {
        let read = Lines.call("call-r", tool: "linear_search_issues", arguments: ["team": "Engineering"],
                              readOnlyHint: true)
        let host = FakeCodexActHost { process, heard in
            guard case let .turnStart(_, _, turn) = heard else { return }
            process.emit(Lines.started(read, turn: turn))
            process.emit(Lines.question("q-r", itemID: "call-r", turn: turn))
        }
        let session = Testbed.session(host, sanitise: { _, _, _ in
            ActSanitised(values: ActValues(), report: ActSanitiserReport(withheld: [.slack]))
        })
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        // The withheld rule is about a card's approve path; a read by rule
        // has no card (Design §5.3).
        await log.wait { $0.contains { if case .looking = $0 { true } else { false } } }
        #expect(Testbed.labels(host.last, request: "q-r", itemID: "call-r") == ["Allow"])
        await session.cancel()
        _ = await log.end()
    }

    @Test("over a cap the step is turned down, nothing written but Cancel")
    func overACapIsTurnedDown() async throws {
        let host = Self.host()
        let session = Testbed.session(host, sanitise: { _, _, _ in
            ActSanitised(values: ActValues(), report: ActSanitiserReport(capsHit: [.total(cap: 20000)]))
        })
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        await log.wait { $0.contains { if case .callEnded = $0 { true } else { false } } }
        #expect(log.holds.isEmpty)
        #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Cancel"])
        #expect(log.events.contains(.callEnded(toolUseID: "call-1", .refused(.inputRejected("over the cap")))))
        await session.cancel()
        _ = await log.end()
    }

    @Test("I2: the sanitiser is given the first words, each change's and each follow-up's")
    func theSanitiserSeesEveryWord() async throws {
        final class Seen: @unchecked Sendable {
            let lock = NSLock()
            var prompts: [String] = []
            var selections: [String] = []
        }
        let seen = Seen()
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(index, _, turn):
                process.emit(Lines.started(Lines.call("call-\(index)"), turn: turn))
                process.emit(Lines.question("q\(index)", itemID: "call-\(index)", turn: turn))
            case let .answer(id, _):
                let index = id.dropFirst()
                process.emit(Lines.completed(Lines.failed(Lines.call("call-\(index)")), turn: "turn-\(index)"))
                process.emit(Lines.turnCompleted("turn-\(index)"))
            default:
                break
            }
        }
        host.steerRefused = true
        let session = Testbed.session(host, sanitise: { proposal, selection, typed in
            seen.lock.withLock {
                seen.prompts.append(typed)
                seen.selections.append(selection)
            }
            return ActSanitiser.sanitise(proposal, sentSelection: selection, typedPrompt: typed)
        })
        let log = ConversationLog(await session.startConversation(Testbed.request(typed: "first words")))
        let first = try #require(await log.hold())
        #expect(await session.decide(.change(requestID: first.requestID, words: "make it urgent")) == .written)
        await log.turnEnded()
        #expect(await session.send(PromptBuilder.actFollowUp(prompt: "and tag it later")) == .sent)
        _ = try #require(await log.hold(2))
        let prompts = seen.lock.withLock { seen.prompts }
        #expect(prompts.count == 2)
        #expect(prompts.first == "first words")
        let last = try #require(prompts.last)
        #expect(last.contains("first words") && last.contains("make it urgent") && last.contains("and tag it later"))
        #expect(seen.lock.withLock { seen.selections }.allSatisfy { $0 == ActChat.selection })
        await session.cancel()
        _ = await log.end()
    }
}
