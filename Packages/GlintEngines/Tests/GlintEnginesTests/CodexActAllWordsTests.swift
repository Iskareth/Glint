//  CodexActAllWordsTests.swift — a link on a ChatGPT card is approvable only
//  when the user gave it (the ChatGPT act build plan's I2, with lane C's
//  withheld rule): the session sanitises every held call against the
//  selection sent and **every word the user typed in the act** — the first
//  words, each follow-up's (`FollowUp.actWords`, `PromptBuilder.actFollowUp`)
//  and each typed change (`decide(.change)`). A link that came only from a
//  tool's result, or only from the model's arguments, stays withheld: no
//  Allow on ⌘⏎, Turn down still there.
//
//  Every test here runs `CodexActSession` with the real sanitiser
//  (`ActSanitiser.sanitise`), never a replaced one, on the in-memory
//  `codex app-server`. No process, no account, no usage.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("codex act session: a link is approvable only when the user typed it (I2)")
struct CodexActAllWordsTests {
    typealias Lines = CodexActLines
    typealias Testbed = CodexActTestbed

    /// The link the tests' user types — in neither the selection
    /// (`ActChat.selection`) nor the first words.
    static let link = "https://example.com/glint-spec"
    /// A link only a lookup's result carries.
    static let looked = "https://linear.example.invalid/issue/ENG-7"

    /// A Linear create carrying `link` in its description: plain text, so a
    /// link is the only thing the withheld rule can find in it.
    static func create(_ id: String, link: String) -> JSONValue {
        Lines.call(id, arguments: Self.arguments(link: link))
    }

    static func arguments(link: String) -> JSONValue {
        ["team": "Engineering", "title": "Login fails on Safari", "description": .string("See \(link) for the spec.")]
    }

    /// The first turn: a create with no link, its question `q1`.
    static let plain: JSONValue = ["team": "Engineering", "title": "Login fails on Safari"]

    // MARK: - (a) A follow-up's words

    @Test("a link typed in a follow-up is approvable: ⌘⏎ writes Allow")
    func aFollowUpsLinkIsApprovable() async throws {
        let host = FakeCodexActHost { process, heard in
            guard case let .turnStart(index, _, turn) = heard else { return }
            if index == 1 {
                process.emit(Lines.delta("Which document should it point to?", turn: turn))
                process.emit(Lines.turnCompleted(turn))
            } else {
                process.emit(Lines.started(Self.create("call-2", link: Self.link), turn: turn))
                process.emit(Lines.question("q2", itemID: "call-2", turn: turn))
            }
        }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        _ = await log.turnEnded()
        #expect(await session.send(PromptBuilder.actFollowUp(prompt: "point it at \(Self.link)")) == .sent)
        let ready = try #require(await log.hold(), "\(log.events)")
        #expect(!ready.approvalWithheld, "a link the user typed in a follow-up was withheld")
        let decision = try #require(Testbed.allow(ready, values: Self.arguments(link: Self.link)))
        #expect(await session.decide(decision) == .written)
        #expect(Testbed.labels(host.last, request: "q2", itemID: "call-2") == ["Allow"])
        #expect(await session.allowsWritten.map(\.byRule) == [false])
        await session.cancel()
        _ = await log.end()
    }

    // MARK: - (b) A typed change's words

    @Test("a link typed in a change is approvable: the next card's ⌘⏎ writes Allow")
    func aChangesLinkIsApprovable() async throws {
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                process.emit(Lines.started(Lines.call("call-1", arguments: Self.plain), turn: turn))
                process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
            case let .answer(id, _) where id == "q1":
                // Turned down: Codex ends the call with its cancel text.
                process.emit(Lines.completed(Lines.failed(Lines.call("call-1", arguments: Self.plain)), turn: "turn-1"))
            case let .steer(_, turn):
                // The change's words reach the turn: ChatGPT asks again,
                // with the link the user typed.
                let turn = turn ?? "turn-1"
                process.emit(Lines.started(Self.create("call-2", link: Self.link), turn: turn))
                process.emit(Lines.question("q2", itemID: "call-2", turn: turn))
            default:
                break
            }
        }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let first = try #require(await log.hold(), "\(log.events)")
        #expect(await session.decide(.change(requestID: first.requestID, words: "link it to \(Self.link)")) == .written)
        #expect(Testbed.labels(host.last, request: "q1", itemID: "call-1") == ["Cancel"])
        let ready = try #require(await log.hold(2), "\(log.events)")
        #expect(ready.toolUseID == "call-2")
        #expect(!ready.approvalWithheld, "a link the user typed in a change was withheld")
        let decision = try #require(Testbed.allow(ready, values: Self.arguments(link: Self.link)))
        #expect(await session.decide(decision) == .written)
        #expect(Testbed.labels(host.last, request: "q2", itemID: "call-2") == ["Allow"])
        await session.cancel()
        _ = await log.end()
    }

    // MARK: - (c) Never the tool's or the model's

    /// A lookup by the read rule returns `looked`; ChatGPT then puts it in a
    /// create. The user never typed it: withheld, so ⌘⏎ writes nothing and
    /// Turn down answers Cancel.
    @Test("a link only in a lookup's result stays withheld: ⌘⏎ writes nothing")
    func aToolResultsLinkStaysWithheld() async throws {
        let read = Lines.call("call-r", tool: "linear_search_issues", arguments: ["query": "Safari login"],
                              readOnlyHint: true)
        let host = FakeCodexActHost { process, heard in
            switch heard {
            case let .turnStart(_, _, turn):
                process.emit(Lines.started(read, turn: turn))
                process.emit(Lines.question("q-r", itemID: "call-r", turn: turn))
            case let .answer(id, _) where id == "q-r":
                process.emit(Lines.completed(Lines.ran(read, text: "ENG-7 Login fails: \(Self.looked)"),
                                             turn: "turn-1"))
                process.emit(Lines.started(Self.create("call-w", link: Self.looked), turn: "turn-1"))
                process.emit(Lines.question("q-w", itemID: "call-w", turn: "turn-1"))
            default:
                break
            }
        }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let ready = try #require(await log.hold(), "\(log.events)")
        #expect(log.events.contains(.callEnded(toolUseID: "call-r", .lookedUp)), "\(log.events)")
        #expect(ready.toolUseID == "call-w")
        try await Self.expectWithheld(ready, session: session, host: host, request: "q-w", itemID: "call-w")
        #expect(await session.allowsWritten.map(\.byRule) == [true], "only the lookup, by rule")
        await session.cancel()
        _ = await log.end()
    }

    /// A link the model brought on its own, in neither the selection, the
    /// words nor any result, stays withheld too.
    @Test("a link only in the model's arguments stays withheld: ⌘⏎ writes nothing")
    func aModelsLinkStaysWithheld() async throws {
        let host = FakeCodexActHost { process, heard in
            guard case let .turnStart(_, _, turn) = heard else { return }
            process.emit(Lines.started(Self.create("call-1", link: Self.looked), turn: turn))
            process.emit(Lines.question("q1", itemID: "call-1", turn: turn))
        }
        let session = Testbed.session(host)
        let log = ConversationLog(await session.startConversation(Testbed.request()))
        let ready = try #require(await log.hold(), "\(log.events)")
        try await Self.expectWithheld(ready, session: session, host: host, request: "q1", itemID: "call-1")
        #expect(await session.allowsWritten.isEmpty)
        await session.cancel()
        _ = await log.end()
    }

    static func expectWithheld(_ ready: ActReady, session: CodexActSession, host: FakeCodexActHost,
                               request: String, itemID: String) async throws
    {
        #expect(ready.approvalWithheld, "a link the user never gave was approvable")
        let decision = try #require(Testbed.allow(ready, values: Self.arguments(link: Self.looked)))
        #expect(await session.decide(decision) == .rejected(.approvalWithheld))
        #expect(host.last?.answers(to: request).isEmpty == true, "something was written on ⌘⏎")
        // Turn down is still there, and answers Cancel.
        #expect(await session.decide(.decline(requestID: ready.requestID)) == .written)
        #expect(Testbed.labels(host.last, request: request, itemID: itemID) == ["Cancel"])
    }
}
