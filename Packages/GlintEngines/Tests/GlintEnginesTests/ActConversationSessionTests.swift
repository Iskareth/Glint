//  ActConversationSessionTests.swift — an act conversation's flow, against a
//  scripted `claude` in memory (the build spec §1.2, as M1 corrected it).
//
//  `ActProcessTests` runs the conversation through a real child process.
//  These pin what a real process makes hard to see: two holds at once, a
//  withdrawal crossing an allow, a timer firing on a held card, and the
//  promise that **no caller is ever left waiting** — a follow-up or a decision
//  posted while the flow is ending is answered, never dropped (CLAUDE.md
//  pattern 5).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

private let writeID = "toolu_glint_fixture_3"
private let writeRequest = "cccccccc-0000-4000-8000-000000000004"

/// The fixture's held write, as one message's answer.
private let heldWrite = ActChat.turnStart + ActWireFixtures.chatWriteToolUse + ActWireFixtures.chatPermissionRequest

/// A turn's closing words and its end.
private func closing(_ words: String = "Done.") -> [String] {
    ActChat.turnStart + [ActChat.delta(words)] + ActWireFixtures.chatResult
}

/// The CLI withdrawing `request`.
private func cancelLine(_ request: String) -> String {
    ActWireFixtures.cancel[0].replacingOccurrences(of: ActWireFixtures.requestID, with: request)
}

private func body(_ answer: JSONValue) -> (behavior: String?, message: String?, interrupt: Bool) {
    (answer["behavior"]?.stringValue, answer["message"]?.stringValue, answer["interrupt"] == true)
}

private func start(_ session: ClaudeActSession, _ request: ActConversationRequest = ActChat.request())
    async -> ConversationLog
{
    ConversationLog(await session.startConversation(request))
}

@Suite("An act conversation's flow", .timeLimit(.minutes(1)))
struct ActConversationSessionTests {
    // MARK: The order and the words

    /// `/clear` and its init, then `.connected` and the first message: the
    /// recipe's argv, its settings file and system prompt while it runs.
    @Test func theOrderIsClearInitThenTheMessage() async throws {
        let host = ChatHost { process, heard in
            if case .message = heard { process.answer(closing("Which team?")) }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let events = await log.turnEnded()
        #expect(Array(events.prefix(2)) == [.connecting, .connected])
        let process = try #require(host.processes.first)
        #expect(process.userTexts == [ClaudeRecipe.clear, ActChat.message])
        let spec = try #require(host.launches.first)
        let paths = ActRecipe.Paths(temporary: spec.workingDirectory.deletingLastPathComponent(), slot: 0)
        #expect(spec.arguments == ActRecipe.arguments(.conversation(ActChat.scope()), paths: paths))
        #expect(spec.arguments.contains("--include-partial-messages"))
        let settings = try JSONValue(parsing: String(contentsOf: paths.settingsFile, encoding: .utf8))
        #expect(settings == ActRecipe.settings(.conversation(ActChat.scope())))
        #expect(try String(contentsOf: paths.systemPromptFile, encoding: .utf8) == ActMessage.conversationSystemPrompt)
        await session.cancel()
        #expect(await log.end().last == .ended(.closed))
    }

    /// A message `PromptBuilder.actConversationMessage` did not build — a
    /// command, blank, plain words — is refused before anything spawns.
    @Test func aMessageNotOfThePromptBuilderNeverSpawns() async {
        let host = ChatHost { _, _ in }
        let session = ActChatTestbed.session(host)
        for message in ["/clear", "  \n ", "create a linear issue", "\n" + ActChat.message] {
            let log = await start(session, ActConversationRequest(scope: ActChat.scope(), message: message))
            #expect(await log.end() == [.ended(.refused(.invariant("the act message could not be built")))],
                    "\(message)")
        }
        #expect(host.launches.isEmpty)
        #expect(await !session.isBusy)
    }

    /// Claude's words come from the deltas alone, never doubled by the whole
    /// assistant message after them; a new message after words opens with one
    /// paragraph break.
    @Test func textIsTheDeltasAlone() async throws {
        let host = ChatHost { process, heard in
            guard case .message = heard else { return }
            let whole = ActChat.edited(ActWireFixtures.chatText[0]) { object in
                var message = object["message"] as? [String: Any] ?? [:]
                message["content"] = [["type": "text", "text": "Hello there"]]
                object["message"] = message
            }
            process.answer(ActChat.turnStart + [ActChat.delta("Hello"), ActChat.delta(" there"), whole]
                + ActChat.turnStart + [ActChat.delta("Second")] + ActWireFixtures.chatResult)
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        #expect(await log.turnEnded() == [.connecting, .connected, .text("Hello"), .text(" there"),
                                          .text("\n\nSecond"), .turnEnded(.answered)])
        await session.cancel()
    }

    // MARK: Reads and questions

    /// A read the rules allow runs unasked: a lookup step, its end, and no
    /// answer written. A question ends the turn idle with the process alive.
    @Test func aReadRunsUnaskedAndAQuestionEndsIdle() async throws {
        let host = ChatHost { process, heard in
            guard case .message = heard else { return }
            process.answer(ActChat.turnStart + ActWireFixtures.chatReadToolUse + ActWireFixtures.chatReadResult
                + closing("Which team should it go in?"))
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let events = await log.turnEnded()
        #expect(events.contains(.looking(ActLookup(toolUseID: "toolu_glint_fixture_2", serverName: ActChat.linear,
                                                   toolName: ActChat.listTeams, addresses: []))))
        #expect(events.contains(.callEnded(toolUseID: "toolu_glint_fixture_2", .lookedUp)))
        #expect(events.last == .turnEnded(.answered))
        let process = try #require(host.processes.first)
        #expect(ActChatTestbed.answers(process).isEmpty)
        #expect(process.isRunning, "the conversation's process ended with its turn")
        #expect(await session.isBusy)
        #expect(log.last == nil)
        await session.cancel()
        #expect(await log.end().last == .ended(.closed))
        #expect(!process.isRunning)
    }

    /// A follow-up opens with the follow-up line and is written only while
    /// idle; mid-turn it is busy and its words stay with the caller.
    @Test func aFollowUpIsWrittenOnlyWhileIdle() async throws {
        let host = ChatHost { process, heard in
            switch heard {
            case .message(0, _): process.answer(closing("Which team?"))
            case .message: process.answer(ActChat.turnStart + [ActChat.delta("On it")])
            default: break
            }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        await log.turnEnded()
        let process = try #require(host.processes.first)
        #expect(await session.send(PromptBuilder.followUp(prompt: "add it to what's suitable")) == .sent)
        #expect(process.userTexts.last?.hasPrefix(PromptBuilder.followUpLine + "\n") == true)
        await log.wait { $0.contains(.text("On it")) }
        #expect(await session.send(PromptBuilder.followUp(prompt: "and again")) == .busy)
        #expect(process.userTexts.count == 3)
        process.emit(ActWireFixtures.chatResult)
        await log.turnEnded(2)
        #expect(await session.send(PromptBuilder.followUp(prompt: "thanks")) == .sent)
        await session.cancel()
        await log.end()
        #expect(await session.send(PromptBuilder.followUp(prompt: "late")) == .ended)
    }

    /// A follow-up `PromptBuilder.followUp` did not build — one that would be
    /// a command — is never written, and ends the conversation.
    @Test func aFollowUpGlintWouldNotSendEnds() async throws {
        let host = ChatHost { process, heard in
            if case .message = heard { process.answer(closing()) }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        await log.turnEnded()
        #expect(await session.send(FollowUp(user: "/clear")) == .ended)
        #expect(await log.end().last == .ended(.refused(.invariant("a follow-up Glint will not send"))))
        #expect(try #require(host.processes.first).userTexts == [ClaudeRecipe.clear, ActChat.message])
    }

    // MARK: Holds and decisions

    /// Allowed with the card's values, held to the proposal: written as
    /// `updatedInput`, "Sent" on the result for that call, and the turn goes
    /// on to Claude's closing words.
    @Test func anAllowSendsTheCardsValues() async throws {
        let host = ChatHost { process, heard in
            switch heard {
            case .message: process.answer(heldWrite)
            case let .answer(answer) where answer["behavior"] == "allow":
                process.answer(ActWireFixtures.chatWriteResult + closing("Created ENG-123."))
            default: break
            }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let ready = try #require(await log.hold())
        #expect(ready.askedByGlint)
        #expect(ready.autoVerdict == .mayAllow)
        #expect(ready.requestID == writeRequest)
        #expect(ready.toolUseID == writeID)
        #expect(ready.proposal?.values[ActFieldPath(key: "title")] == "Login fails on Safari")
        let values = try #require(ActChat.values(of: ready))
        let token = try #require(ActRules.token(for: ready, values: values))
        #expect(await session.decide(.allow(token, values: values)) == .written)
        let events = await log.turnEnded()
        #expect(events.contains(.callEnded(toolUseID: writeID, .sent(ActSent(
            reply: "Created issue ENG-123 (fixture).", tooLongToShow: false, sentInput: values)))))
        #expect(events.last == .turnEnded(.answered))
        let answers = ActChatTestbed.answers(host.processes.first)
        #expect(answers == [["behavior": "allow", "updatedInput": values]])
        // A second decision on the same call finds nothing held.
        #expect(await session.decide(.allow(token, values: values)) == .notReady)
        await session.cancel()
    }

    /// The vendor's error: shown inert, never retried, and the turn goes on.
    @Test func aVendorErrorEndsTheCallNotTheConversation() async throws {
        let host = ChatHost { process, heard in
            switch heard {
            case .message: process.answer(heldWrite)
            case .answer:
                process.answer([ActChat.errorResult(toolUse: writeID, text: "MCP error -32001: Request timed out",
                                                    kind: nil)] + closing("It did not go through."))
            default: break
            }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let ready = try #require(await log.hold())
        let values = try #require(ActChat.values(of: ready))
        _ = await session.decide(.allow(try #require(ActRules.token(for: ready, values: values)), values: values))
        let events = await log.turnEnded()
        #expect(events.contains(.callEnded(toolUseID: writeID, .vendorError(reply: "MCP error -32001: Request timed out"))))
        #expect(log.last == nil)
        await session.cancel()
    }

    /// A typed change is a deny WITHOUT interrupt carrying the user's words:
    /// the process and the turn go on, and Claude's revised call is held
    /// anew (M1 b).
    @Test func aChangeKeepsTheProcessAndTheNextHoldArrives() async throws {
        let revised = ActChat.write(toolUse: "toolu_glint_fixture_4", request: "cccccccc-0000-4000-8000-000000000005",
                                    input: ["title": "Login fails on Safari", "description": "x", "team": "OPS"])
        let host = ChatHost { process, heard in
            switch heard {
            case .message: process.answer(heldWrite)
            case let .answer(answer) where answer["behavior"] == "deny":
                let message = answer["message"]?.stringValue ?? ""
                process.answer([ActChat.errorResult(toolUse: writeID, text: message, kind: "permission-rule"),
                                revised.call, revised.ask])
            case .answer:
                process.answer([ActChat.okResult(toolUse: "toolu_glint_fixture_4")] + closing())
            default: break
            }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let first = try #require(await log.hold())
        #expect(await session.decide(.change(requestID: first.requestID, words: "  put it in OPS ")) == .written)
        let second = try #require(await log.hold(2))
        #expect(log.events.contains(.callEnded(toolUseID: writeID, .changed)))
        #expect(second.requestID == "cccccccc-0000-4000-8000-000000000005")
        #expect(second.epoch == first.epoch, "the same process")
        let deny = try #require(ActChatTestbed.answers(host.processes.first).first)
        #expect(body(deny).behavior == "deny")
        #expect(body(deny).message == "The user wants a change: put it in OPS")
        #expect(!body(deny).interrupt)
        #expect(host.processes.count == 1)
        // The first card's token answers nothing now.
        let firstValues = try #require(ActChat.values(of: first))
        let stale = try #require(ActRules.token(for: first, values: firstValues))
        #expect(await session.decide(.allow(stale, values: firstValues)) == .notReady)
        let values = try #require(ActChat.values(of: second))
        #expect(await session.decide(.allow(try #require(ActRules.token(for: second, values: values)), values: values))
            == .written)
        #expect(await log.turnEnded().last == .turnEnded(.answered))
        #expect(log.last == nil)
        await session.cancel()
    }

    /// The card's Cancel declines: a deny without interrupt, the call ends,
    /// the conversation goes on.
    @Test func aDeclineEndsTheCallAndTheTurnGoesOn() async throws {
        let host = ChatHost { process, heard in
            switch heard {
            case .message: process.answer(heldWrite)
            case let .answer(answer):
                process.answer([ActChat.errorResult(toolUse: writeID, text: answer["message"]?.stringValue ?? "",
                                                    kind: "permission-rule")] + closing("OK, nothing was sent."))
            default: break
            }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let ready = try #require(await log.hold())
        #expect(await session.decide(.decline(requestID: ready.requestID)) == .written)
        let events = await log.turnEnded()
        #expect(events.contains(.callEnded(toolUseID: writeID, .declined)))
        #expect(events.last == .turnEnded(.answered))
        let deny = try #require(ActChatTestbed.answers(host.processes.first).first)
        #expect(body(deny).message == ActRules.declineMessage)
        #expect(!body(deny).interrupt)
        await session.cancel()
        #expect(await log.end().last == .ended(.closed))
    }

    /// A call Glint denied that comes back anything but a denial ran on
    /// someone else's answer: it may have happened.
    @Test func aDeniedCallThatRanMayHaveHappened() async throws {
        let host = ChatHost { process, heard in
            switch heard {
            case .message: process.answer(heldWrite)
            case .answer: process.answer(ActWireFixtures.chatWriteResult)
            default: break
            }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let ready = try #require(await log.hold())
        _ = await session.decide(.decline(requestID: ready.requestID))
        #expect(await log.end().last == .ended(.mayHaveHappened(.resultWithoutAllow)))
    }

    /// The card's timeout denies the call, without interrupt: the
    /// conversation stays.
    @Test func anExpiryDeniesWithoutEnding() async throws {
        let host = ChatHost { process, heard in
            switch heard {
            case .message: process.answer(heldWrite)
            case let .answer(answer):
                process.answer([ActChat.errorResult(toolUse: writeID, text: answer["message"]?.stringValue ?? "",
                                                    kind: "permission-rule")] + closing())
            default: break
            }
        }
        let session = ActChatTestbed.session(host, beforeCommit: .milliseconds(300))
        let log = await start(session)
        _ = try #require(await log.hold())
        let events = await log.turnEnded()
        #expect(events.contains(.callEnded(toolUseID: writeID, .expired)))
        let deny = try #require(ActChatTestbed.answers(host.processes.first).first)
        #expect(body(deny).message == ActRules.expiredMessage)
        #expect(!body(deny).interrupt)
        #expect(log.last == nil)
        await session.cancel()
    }

    /// Two holds at once — 2.1.278 sends one at a time (M1 d), and the ledger
    /// keeps any number: each is answered by its own token alone.
    @Test func twoHoldsQueueAndEitherIsAllowedByItsOwnToken() async throws {
        let second = ActChat.write(toolUse: "toolu_glint_fixture_5", request: "cccccccc-0000-4000-8000-000000000006",
                                   input: ["title": "Second", "description": "Two", "team": "ENG"])
        let allows = MessageCounter()
        let host = ChatHost { process, heard in
            switch heard {
            case .message: process.answer(heldWrite + [second.call, second.ask])
            case .answer:
                if allows.next() == 1 {
                    process.answer([ActChat.okResult(toolUse: writeID),
                                    ActChat.okResult(toolUse: "toolu_glint_fixture_5")] + closing())
                }
            default: break
            }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let first = try #require(await log.hold(1))
        let later = try #require(await log.hold(2))
        let firstValues = try #require(ActChat.values(of: first))
        let laterValues = try #require(ActChat.values(of: later))
        let firstToken = try #require(ActRules.token(for: first, values: firstValues))
        let laterToken = try #require(ActRules.token(for: later, values: laterValues))
        #expect(await session.decide(.allow(firstToken, values: laterValues)) == .stale, "another card's values")
        #expect(await session.decide(.allow(laterToken, values: laterValues)) == .written)
        #expect(await session.decide(.allow(firstToken, values: firstValues)) == .written)
        let events = await log.turnEnded()
        #expect(events.contains { if case .callEnded(writeID, .sent) = $0 { true } else { false } })
        #expect(events.contains { if case .callEnded("toolu_glint_fixture_5", .sent) = $0 { true } else { false } })
        await session.cancel()
    }

    /// A stale token, values that do not fit, a request no card holds.
    @Test func aDecisionIsHeldToTheRules() async throws {
        let host = ChatHost { process, heard in
            if case .message = heard { process.answer(heldWrite) }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let ready = try #require(await log.hold())
        let values = try #require(ActChat.values(of: ready))
        let digest = try #require(ActRules.digest(values))
        let otherProcess = ActRules.CommitToken(epoch: ready.epoch + 1, requestID: ready.requestID, valuesDigest: digest)
        #expect(await session.decide(.allow(otherProcess, values: values)) == .stale)
        let moved: JSONValue = ["title": "T", "description": "D", "team": "OPS"]
        let movedToken = try #require(ActRules.token(for: ready, values: moved))
        #expect(await session.decide(.allow(movedToken, values: moved)) == .rejected(.inputRejected("a frozen value differs")))
        let nobody = ActRules.CommitToken(epoch: ready.epoch, requestID: "nobody", valuesDigest: digest)
        #expect(await session.decide(.allow(nobody, values: values)) == .notReady)
        #expect(await session.decide(.change(requestID: "nobody", words: "x")) == .notReady)
        #expect(await session.decide(.decline(requestID: "nobody")) == .notReady)
        #expect(await session.decide(.change(requestID: ready.requestID, words: " ")) == .rejected(.inputRejected("no change")))
        #expect(await session.decide(.change(requestID: ready.requestID, words: String(repeating: "a", count: 2_001)))
            == .rejected(.inputRejected("over the cap")))
        #expect(ActChatTestbed.answers(host.processes.first).isEmpty, "nothing was written for any of them")
        await session.cancel()
    }

    /// A read the rules allow, asked about all the same, is someone else's
    /// ask — an organisation's — and the card says so (constraint 4).
    @Test func anAllowListedToolHeldIsSomeoneElsesAsk() async throws {
        let ask = ActChat.edited(ActWireFixtures.chatPermissionRequest[0]) { object in
            var body = object["request"] as? [String: Any] ?? [:]
            body["tool_name"] = ActChat.listTeams
            body["tool_use_id"] = "toolu_glint_fixture_2"
            body["input"] = ["query": "Engineering"]
            body["decision_reason"] = "Your organization requires approval for this tool"
            object["request"] = body
        }
        let host = ChatHost { process, heard in
            if case .message = heard { process.answer(ActChat.turnStart + ActWireFixtures.chatReadToolUse + [ask]) }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let ready = try #require(await log.hold())
        #expect(!ready.askedByGlint)
        #expect(ready.autoVerdict == .showCard(reason: "Your organization requires approval for this tool"))
        #expect(log.events.contains { if case .looking = $0 { true } else { false } }, "seen as a read first")
        await session.cancel()
    }

    // MARK: What refuses a call, and what ends the conversation

    /// An input the card cannot show refuses the call, and only the call.
    @Test func aHiddenCharacterRefusesTheCallOnly() async throws {
        let hidden = ActChat.write(toolUse: writeID, request: writeRequest,
                                   input: ["title": "T", "description": "D", "team": "EN\u{200B}G"])
        let host = ChatHost { process, heard in
            switch heard {
            case .message: process.answer(ActChat.turnStart + [hidden.call, hidden.ask])
            case let .answer(answer):
                process.answer([ActChat.errorResult(toolUse: writeID, text: answer["message"]?.stringValue ?? "",
                                                    kind: "permission-rule")] + closing())
            default: break
            }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let events = await log.turnEnded()
        #expect(events.contains(.callEnded(toolUseID: writeID, .refused(.inputRejected("hidden")))))
        #expect(!events.contains { if case .hold = $0 { true } else { false } })
        let deny = try #require(ActChatTestbed.answers(host.processes.first).first)
        #expect(body(deny).message == ActRules.hiddenMessage)
        #expect(!body(deny).interrupt)
        await session.cancel()
    }

    /// A request no scope of Glint's could have made ends it, with interrupt.
    @Test func aWrongRouteEndsWithInterrupt() async throws {
        let foreign = ActChat.edited(ActWireFixtures.chatPermissionRequest[0]) { object in
            var body = object["request"] as? [String: Any] ?? [:]
            body["mcp_server"] = ["name": "claude.ai Slack", "source": "claudeai"]
            object["request"] = body
        }
        let host = ChatHost { process, heard in
            if case .message = heard { process.answer(ActChat.turnStart + ActWireFixtures.chatWriteToolUse + [foreign]) }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        #expect(await log.end().last == .ended(.refused(.wrongCall("another server"))))
        let deny = try #require(ActChatTestbed.answers(host.processes.first).first)
        #expect(body(deny).interrupt)
    }

    /// A write that ran with no `can_use_tool`: something other than Glint
    /// approved it.
    @Test func anUnallowedWritesResultMayHaveHappened() async throws {
        let host = ChatHost { process, heard in
            if case .message = heard {
                process.answer(ActChat.turnStart + ActWireFixtures.chatWriteToolUse + ActWireFixtures.chatWriteResult)
            }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        #expect(await log.end().last == .ended(.mayHaveHappened(.resultWithoutAllow)))
        #expect(ActChatTestbed.answers(host.processes.first).isEmpty)
    }

    /// Claude calls a tool this conversation never loaded — a name it guessed
    /// for a connection outside the scope, a tool set to Never: the CLI
    /// answers it itself, unrun, before any `can_use_tool`, and the turn goes
    /// on — no card, no step, no end (the review's F3).
    @Test func aCallToAToolNotLoadedIsNotMayHaveHappened() async throws {
        let guessed = "mcp__claude_ai_Linear__create_issue"
        let first = ActChat.write(toolUse: "toolu_guessed", request: "unused", input: ["title": "T"], tool: guessed)
        let never = ActChat.write(toolUse: "toolu_never", request: "unused", input: ["id": "ENG-1"],
                                  tool: ActChat.deleteIssue)
        let host = ChatHost { process, heard in
            guard case .message = heard else { return }
            process.answer(ActChat.turnStart + [first.call, never.call] + [
                ActChat.errorResult(toolUse: "toolu_guessed",
                                    text: "<tool_use_error>Error: No such tool available: \(guessed)</tool_use_error>",
                                    kind: nil),
                ActChat.errorResult(toolUse: "toolu_never", text: """
                <tool_use_error>Error: No such tool available: \(ActChat.deleteIssue). A permissions deny rule now \
                blocks this tool; do not call it again.</tool_use_error>
                """, kind: nil),
            ] + closing("I can't do that in this conversation."))
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let events = await log.turnEnded()
        #expect(events.last == .turnEnded(.answered), "\(events)")
        #expect(log.last == nil, "the conversation goes on")
        #expect(!events.contains { if case .callEnded = $0 { true } else { false } }, "\(events)")
        #expect(ActChatTestbed.answers(host.processes.first).isEmpty)
        await session.cancel()
        #expect(await log.end().last == .ended(.closed))
    }

    /// …and one that came back anything but the CLI's own "no such tool" ran
    /// on something other than Glint's answer.
    @Test func aCallToAToolNotLoadedThatRanMayHaveHappened() async throws {
        let guessed = "mcp__claude_ai_Linear__create_issue"
        let call = ActChat.write(toolUse: "toolu_guessed", request: "unused", input: ["title": "T"], tool: guessed)
        let host = ChatHost { process, heard in
            if case .message = heard {
                process.answer(ActChat.turnStart + [call.call, ActChat.okResult(toolUse: "toolu_guessed")])
            }
        }
        let session = ActChatTestbed.session(host)
        #expect(await start(session).end().last == .ended(.mayHaveHappened(.resultWithoutAllow)))
    }

    /// An asked call that never reached Glint and never came back, at the
    /// turn's end: it may have run elsewhere.
    @Test func anAskedCallNobodyAskedAboutAtTheTurnsEnd() async throws {
        let host = ChatHost { process, heard in
            if case .message = heard {
                process.answer(ActChat.turnStart + ActWireFixtures.chatWriteToolUse + ActWireFixtures.chatResult)
            }
        }
        let session = ActChatTestbed.session(host)
        #expect(await start(session).end().last == .ended(.mayHaveHappened(.unansweredCall)))
    }

    /// The turn ends with an allowed call unanswered.
    @Test func aTurnEndWithAnAllowOutstandingMayHaveHappened() async throws {
        let host = ChatHost { process, heard in
            switch heard {
            case .message: process.answer(heldWrite)
            case .answer: process.answer(ActWireFixtures.chatResult)
            default: break
            }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let ready = try #require(await log.hold())
        let values = try #require(ActChat.values(of: ready))
        _ = await session.decide(.allow(try #require(ActRules.token(for: ready, values: values)), values: values))
        #expect(await log.end().last == .ended(.mayHaveHappened(.noResultAfterAllow)))
    }

    // MARK: Withdrawals

    /// Withdrawn before any answer, then the CLI's own denial: the card
    /// leaves, the call ended, nothing ran, the turn goes on.
    @Test func aWithdrawalBeforeTheAllow() async throws {
        let host = ChatHost { process, heard in
            guard case .message = heard else { return }
            let denial = ActChat.errorResult(toolUse: writeID, text: ActRules.measuredDenialText, kind: "user-rejected")
            process.answer(heldWrite + [cancelLine(writeRequest), denial] + closing())
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let events = await log.turnEnded()
        #expect(events.contains(.holdWithdrawn(requestID: writeRequest)))
        #expect(events.contains(.callEnded(toolUseID: writeID, .withdrawn)))
        #expect(await session.decide(.decline(requestID: writeRequest)) == .notReady)
        #expect(ActChatTestbed.answers(host.processes.first).isEmpty)
        await session.cancel()
    }

    /// Withdrawn, and nothing seen of it in time: it may have happened.
    @Test func aWithdrawalUnresolvedMayHaveHappened() async throws {
        let host = ChatHost { process, heard in
            if case .message = heard { process.answer(heldWrite + [cancelLine(writeRequest)]) }
        }
        let session = ActChatTestbed.session(host, afterWithdrawal: .milliseconds(300))
        #expect(await start(session).end().last == .ended(.mayHaveHappened(.withdrawnUnresolved)))
    }

    /// The allow and a withdrawal crossed: what ran ran on another answer —
    /// never "Sent".
    @Test func aWithdrawalAfterTheAllowIsNeverSent() async throws {
        let host = ChatHost { process, heard in
            switch heard {
            case .message: process.answer(heldWrite)
            case .answer: process.answer([cancelLine(writeRequest)] + ActWireFixtures.chatWriteResult)
            default: break
            }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let ready = try #require(await log.hold())
        let values = try #require(ActChat.values(of: ready))
        _ = await session.decide(.allow(try #require(ActRules.token(for: ready, values: values)), values: values))
        let events = await log.end()
        #expect(events.last == .ended(.mayHaveHappened(.withdrawnAfterAllow)))
        #expect(!events.contains { if case .callEnded(_, .sent) = $0 { true } else { false } })
    }

    // MARK: Ends

    /// Esc with a card up: the held call denied with interrupt, nothing sent.
    @Test func cancelWithAHoldDeniesItWithInterrupt() async throws {
        let second = ActChat.write(toolUse: "toolu_glint_fixture_5", request: "cccccccc-0000-4000-8000-000000000006",
                                   input: ["title": "Second", "description": "Two", "team": "ENG"])
        let host = ChatHost { process, heard in
            if case .message = heard { process.answer(heldWrite + [second.call, second.ask]) }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        _ = try #require(await log.hold(2))
        await session.cancel()
        #expect(await log.end().last == .ended(.refused(.cancelled)))
        let answers = ActChatTestbed.answers(host.processes.first)
        #expect(answers.count == 2)
        // All but the last without interrupt, the last with it.
        #expect(answers.map { body($0).interrupt } == [false, true])
        #expect(answers.allSatisfy { body($0).behavior == "deny" })
    }

    /// Esc after an allow, before its result: it may have happened.
    @Test func cancelAfterAnAllowMayHaveHappened() async throws {
        let host = ChatHost { process, heard in
            if case .message = heard { process.answer(heldWrite) }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        let ready = try #require(await log.hold())
        let values = try #require(ActChat.values(of: ready))
        _ = await session.decide(.allow(try #require(ActRules.token(for: ready, values: values)), values: values))
        await session.cancel()
        #expect(await log.end().last == .ended(.mayHaveHappened(.endedAfterAllow("closed"))))
    }

    /// Esc mid-turn with nothing held: the turn is interrupted, nothing was
    /// sent.
    @Test func cancelMidTurnInterrupts() async throws {
        let host = ChatHost { process, heard in
            if case .message = heard { process.answer(ActChat.turnStart + [ActChat.delta("Thinking")]) }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        await log.wait { $0.contains(.text("Thinking")) }
        await session.cancel()
        #expect(await log.end().last == .ended(.refused(.cancelled)))
        #expect(try #require(host.processes.first).written.contains(.control(subtype: "interrupt")))
    }

    /// Idle past its timeout: closed, quietly.
    @Test func theIdleTimerCloses() async throws {
        let host = ChatHost { process, heard in
            if case .message = heard { process.answer(closing()) }
        }
        let session = ActChatTestbed.session(host, idle: .milliseconds(300))
        let log = await start(session)
        #expect(await log.end().last == .ended(.idle))
        #expect(await !session.isBusy)
    }

    /// A turn that stalls with nothing of Glint's pending ends; a card held
    /// past the same time does not.
    @Test func aSilentTurnEnds() async throws {
        let host = ChatHost { process, heard in
            if case .message = heard { process.answer(ActChat.turnStart) }
        }
        let session = ActChatTestbed.session(host, turnSilence: .milliseconds(300))
        #expect(await start(session).end().last == .ended(.refused(.stalled)))

        let holding = ChatHost { process, heard in
            if case .message = heard { process.answer(heldWrite) }
        }
        let other = ActChatTestbed.session(holding, turnSilence: .milliseconds(200))
        let log = await start(other)
        _ = try #require(await log.hold())
        try await Task.sleep(for: .milliseconds(700))
        #expect(log.last == nil, "a card waiting on the user is no silence")
        await other.cancel()
    }

    /// **The user's time at a card is not the CLI's silence** (the act
    /// review's F5). Held past the silence, then allowed: the allowed call has
    /// `afterAllow`'s time, not what is left of the silence — a vendor slow to
    /// answer is never "may have happened" for that alone.
    @Test(.timeLimit(.minutes(1)))
    func aLongCardWaitLeavesTheAllowedCallItsTime() async throws {
        let host = ChatHost { process, heard in
            switch heard {
            case .message: process.answer(heldWrite)
            case .answer: process.answer(ActWireFixtures.chatWriteResult + closing("Created ENG-123."))
            default: break
            }
        }
        let session = ActChatTestbed.session(host, afterAllow: .seconds(30), turnSilence: .milliseconds(500))
        let log = await start(session)
        let ready = try #require(await log.hold())
        try await Task.sleep(for: .milliseconds(1_200))
        #expect(log.last == nil, "a card waiting on the user is no silence")
        let process = try #require(host.processes.first)
        // The vendor is slow: its answer waits past twice the silence.
        process.hold()
        let values = try #require(ActChat.values(of: ready))
        #expect(await session.decide(.allow(try #require(ActRules.token(for: ready, values: values)), values: values))
            == .written)
        try await Task.sleep(for: .milliseconds(1_500))
        #expect(log.last == nil, "the allowed call was cut off: \(String(describing: log.last))")
        process.release()
        let events = await log.turnEnded()
        #expect(events.contains { if case .callEnded(writeID, .sent) = $0 { true } else { false } })
        #expect(events.last == .turnEnded(.answered))
        await session.cancel()
        #expect(await log.end().last == .ended(.closed))
    }

    /// …and a deny written after a long card wait counts the silence from the
    /// deny: the CLI's answer to it may take a moment without the turn being
    /// called silent for the user's time at the card.
    @Test(.timeLimit(.minutes(1)))
    func aDenyAfterALongCardWaitCountsTheSilenceFromTheDeny() async throws {
        let host = ChatHost { process, heard in
            switch heard {
            case .message: process.answer(heldWrite)
            case let .answer(answer):
                process.answer([ActChat.errorResult(toolUse: writeID, text: answer["message"]?.stringValue ?? "",
                                                    kind: "permission-rule")] + closing("OK, nothing was sent."))
            default: break
            }
        }
        // The silence fires at 1.5, 3.0 and 4.5 s, re-armed while the card is
        // held; the deny goes at about 4.0 s and the CLI answers it at about
        // 5.0 s. Counted from the CLI's last line — the request, near 0 — the
        // check at 4.5 s would end the turn; counted from the deny, it waits.
        let session = ActChatTestbed.session(host, turnSilence: .milliseconds(1_500))
        let log = await start(session)
        let ready = try #require(await log.hold())
        try await Task.sleep(for: .milliseconds(4_000))
        let process = try #require(host.processes.first)
        process.hold()
        #expect(await session.decide(.decline(requestID: ready.requestID)) == .written)
        try await Task.sleep(for: .milliseconds(1_000))
        #expect(log.last == nil, "the turn was called silent: \(String(describing: log.last))")
        process.release()
        let events = await log.turnEnded()
        #expect(events.contains(.callEnded(toolUseID: writeID, .declined)))
        #expect(events.last == .turnEnded(.answered))
        await session.cancel()
        #expect(await log.end().last == .ended(.closed))
    }

    /// **Esc at the first of two calls from one message** (the act review's
    /// F1, refuted against 2.1.278 and kept as a test): the first is denied
    /// with interrupt, and the CLI writes the queued second's result as
    /// 2.1.278's streaming executor does — an error with L2's denial and
    /// `non_execution_kind` `user-rejected` — before its interrupt line and
    /// `result`, then exits 1. Nothing was sent: refused, never "may have
    /// happened" for the second call no one asked Glint about.
    @Test func escAtTheFirstOfTwoAsksIsCancelled() async throws {
        let second = ActChat.write(toolUse: "toolu_glint_fixture_5", request: "cccccccc-0000-4000-8000-000000000006",
                                   input: ["title": "Second", "description": "Two", "team": "ENG"])
        let host = ChatHost { process, heard in
            switch heard {
            case .message:
                // Two calls in one message; the second is asked about only
                // once the first is answered (M1 d).
                process.answer(ActChat.turnStart + ActWireFixtures.chatWriteToolUse + [second.call]
                    + ActWireFixtures.chatPermissionRequest)
            case let .answer(answer) where answer["interrupt"] == true:
                process.answer([
                    ActChat.errorResult(toolUse: writeID, text: ActRules.measuredDenialText, kind: "user-rejected"),
                    ActChat.errorResult(toolUse: "toolu_glint_fixture_5", text: ActRules.measuredDenialText,
                                        kind: "user-rejected"),
                ] + Array(ActWireFixtures.denied.dropFirst()))
                process.exit(1)
            default: break
            }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        _ = try #require(await log.hold())
        await session.cancel()
        #expect(await log.end().last == .ended(.refused(.cancelled)))
        let answers = ActChatTestbed.answers(host.processes.first)
        #expect(answers.count == 1 && body(answers[0]).behavior == "deny" && body(answers[0]).interrupt)

        // Without the sibling's result the same Esc may have happened: the
        // test above holds because of what 2.1.278 writes, not by luck.
        let silent = ChatHost { process, heard in
            switch heard {
            case .message:
                process.answer(ActChat.turnStart + ActWireFixtures.chatWriteToolUse + [second.call]
                    + ActWireFixtures.chatPermissionRequest)
            case let .answer(answer) where answer["interrupt"] == true:
                process.answer([ActChat.errorResult(toolUse: writeID, text: ActRules.measuredDenialText,
                                                    kind: "user-rejected")]
                    + Array(ActWireFixtures.denied.dropFirst()))
                process.exit(1)
            default: break
            }
        }
        let other = ActChatTestbed.session(silent)
        let otherLog = await start(other)
        _ = try #require(await otherLog.hold())
        await other.cancel()
        #expect(await otherLog.end().last == .ended(.mayHaveHappened(.unansweredCall)))
    }

    /// Death mid-turn: refused; while idle: closed.
    @Test func theProcessDying() async throws {
        let midTurn = ChatHost { process, heard in
            if case .message = heard {
                process.answer(ActChat.turnStart + [ActChat.delta("Half")])
                process.exit(1)
            }
        }
        #expect(await start(ActChatTestbed.session(midTurn)).end().last == .ended(.refused(.processDied)))
        let idle = ChatHost { process, heard in
            if case .message = heard { process.answer(closing()) }
        }
        let session = ActChatTestbed.session(idle)
        let log = await start(session)
        await log.turnEnded()
        try #require(idle.processes.first).exit(0)
        #expect(await log.end().last == .ended(.closed))
    }

    /// Every init after a message passes in full or ends it (M1 c).
    @Test func aFailingMidTurnInitEnds() async throws {
        let host = ChatHost(initOnMessage: false) { process, heard in
            guard case .message = heard else { return }
            let line = ChatHost.initLine(cwd: "x").replacingOccurrences(of: "claude-sonnet-5", with: "claude-haiku-4-5")
            process.answer([line])
        }
        let session = ActChatTestbed.session(host)
        #expect(await start(session).end().last == .ended(.refused(.unexpectedSetup("an init after the message"))))
        let joined = ChatHost(initOnMessage: false) { process, heard in
            guard case .message = heard else { return }
            let asana = ActChat.edited(ActWireFixtures.chatInit[0]) { object in
                object["tools"] = [ActChat.listIssues, ActChat.listTeams, ActChat.saveIssue,
                                   "mcp__claude_ai_Asana__create_task"]
                object["mcp_servers"] = [["name": ActChat.linear, "status": "connected", "source": "claudeai"],
                                         ["name": "claude.ai Asana", "status": "connected", "source": "claudeai"]]
            }
            process.answer([asana])
        }
        #expect(await start(ActChatTestbed.session(joined)).end().last
            == .ended(.refused(.unexpectedSetup("an init after the message"))))
    }

    // MARK: One operation, and every caller answered

    /// The conversation is the session's one operation for its life.
    @Test func aConversationIsTheOneOperation() async throws {
        let host = ChatHost { process, heard in
            if case .message = heard { process.answer(closing()) }
        }
        let session = ActChatTestbed.session(host)
        let log = await start(session)
        await log.turnEnded()
        #expect(await start(session).end() == [.ended(.refused(.busy))])
        #expect(await session.discover() == .refused(.busy))
        await session.cancel()
        await log.end()
        #expect(await !session.isBusy)
    }

    /// **No continuation is left waiting after `finishOperation`**: a
    /// follow-up and a decision posted while the flow is ending — its process
    /// slow to go — are answered, never dropped.
    @Test func noContinuationIsLeftWaitingAfterFinishOperation() async throws {
        let host = ChatHost(outlivesInput: true) { process, heard in
            if case .message = heard { process.answer(ActChat.turnStart + [ActChat.delta("Working")]) }
        }
        let session = ActChatTestbed.session(host, quitGrace: .milliseconds(400))
        let log = await start(session)
        await log.wait { $0.contains(.text("Working")) }
        await session.cancel()
        async let sent = RealProcess.within(.seconds(5)) {
            await session.send(PromptBuilder.followUp(prompt: "late"))
        }
        async let decided = RealProcess.within(.seconds(5)) {
            await session.decide(.decline(requestID: "nobody"))
        }
        #expect(await sent == .ended)
        #expect(await decided == .notReady)
        await log.end()
        #expect(await !session.isBusy)
    }

    /// The same promise in the other flows: a bound act at its card answers a
    /// follow-up and a decision at once.
    @Test func theBoundFlowAnswersAConversationsCalls() async throws {
        let host = ScriptedActHost()
        let session = ActSessionTestbed.session(host)
        let stream = await session.start(ActSessionTests.request)
        _ = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)))
        #expect(await RealProcess.within(.seconds(5)) { await session.send(PromptBuilder.followUp(prompt: "x")) }
            == .ended)
        #expect(await RealProcess.within(.seconds(5)) { await session.decide(.decline(requestID: "r")) } == .notReady)
        await session.cancel()
        _ = await ActSessionTestbed.until(stream)
        #expect(ClaudeActSession.sendAnswerWhileStarting(.conversation(ActChat.scope())) == .busy)
        #expect(ClaudeActSession.sendAnswerWhileStarting(.discovery) == .ended)
    }
}
