//  ClaudeIgnoresAChatGPTScopeTests.swift — each engine's session takes only
//  its own act (the seam of acting with ChatGPT, 2026-12-02).
//
//  An act conversation's request names its engine (`ActConversationRequest
//  .Scope`). App routes a ChatGPT act only to ChatGPT's session, but should
//  one ever reach Claude's, nothing of it may reach a `claude`: it is refused
//  `.invariant` before anything spawns, as a message Glint did not build is.
//  The simulated session keeps the same rule until lane C gives it ChatGPT's
//  scripts.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

private let typed = "create a linear issue out of this"

/// A ChatGPT act with a message App really builds: only the scope is wrong
/// for Claude's session.
private func chatgptRequest() -> ActConversationRequest {
    ActConversationRequest(scope: .chatgpt(ActChatGPTScope(connections: ["Linear"], rules: .byDefault(.chatgpt))),
                           message: ActChat.message, sentSelection: ActChat.selection, typedPrompt: typed)
}

private let refusedAsBuilt: [ActConversationEvent] = [.ended(.refused(.invariant("the act message could not be built")))]

@Suite("Claude's act session takes only a Claude act", .timeLimit(.minutes(1)))
struct ClaudeIgnoresAChatGPTScopeTests {
    /// A ChatGPT scope is refused `.invariant` with no `claude` spawned — not
    /// even `.connecting` — and the session is free again. Mutation: let a
    /// ChatGPT request through on any Claude scope — the host records a
    /// spawn, red.
    @Test func aChatGPTScopeRefusesBeforeAnySpawn() async {
        let host = ChatHost { _, _ in }
        let session = ActChatTestbed.session(host)
        let log = ConversationLog(await session.startConversation(chatgptRequest()))
        #expect(await log.end() == refusedAsBuilt)
        #expect(host.launches.isEmpty)
        #expect(host.processes.isEmpty)
        #expect(await !session.isBusy)
    }

    /// The premise: the same message on Claude's own scope does spawn, so
    /// the refusal above is the scope's and not the message's.
    @Test func theSameMessageOnClaudesScopeSpawns() async {
        let host = ChatHost { process, heard in
            if case .message = heard {
                process.answer(ActChat.turnStart + [ActChat.delta("Which team?")] + ActWireFixtures.chatResult)
            }
        }
        let session = ActChatTestbed.session(host)
        let request = ActConversationRequest(scope: .claude(ActChat.scope()), message: ActChat.message,
                                             sentSelection: ActChat.selection, typedPrompt: typed)
        let log = ConversationLog(await session.startConversation(request))
        let events = await log.turnEnded()
        #expect(Array(events.prefix(2)) == [.connecting, .connected])
        #expect(host.launches.count == 1)
        await session.cancel()
        #expect(await log.end().last == .ended(.closed))
    }

    /// The simulated session refuses a ChatGPT scope the same way, says
    /// nothing else, and stays free for a Claude act after it.
    @Test func theSimulatedSessionRefusesItToo() async {
        let fake = FakeActSession(sleeper: { _ in })
        let log = ConversationLog(await fake.startConversation(chatgptRequest()))
        #expect(await log.end() == refusedAsBuilt)
        let claude = ConversationLog(await fake.startConversation(ActChat.request()))
        let events = await claude.wait { $0.count >= 2 }
        #expect(Array(events.prefix(2)) == [.connecting, .connected])
        await fake.cancel()
    }

    /// Claude's request as it always was: the convenience wraps the scope as
    /// Claude's and carries no selection or words, which Claude's session
    /// never reads.
    @Test func theOldInitialiserIsAClaudeRequest() {
        let request = ActChat.request()
        #expect(request.scope == .claude(ActChat.scope()))
        #expect(request.message == ActChat.message)
        #expect(request.sentSelection.isEmpty && request.typedPrompt.isEmpty)
        let chatgpt = chatgptRequest()
        #expect(chatgpt.sentSelection == ActChat.selection && chatgpt.typedPrompt == typed)
        #expect(chatgpt != ActConversationRequest(scope: .chatgpt(ActChatGPTScope(connections: ["Linear"],
                                                                                   rules: .byDefault(.chatgpt))),
                                                  message: ActChat.message, sentSelection: ActChat.selection))
    }
}
