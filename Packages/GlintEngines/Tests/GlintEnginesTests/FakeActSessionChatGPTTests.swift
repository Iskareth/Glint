//  FakeActSessionChatGPTTests.swift — acting with ChatGPT, simulated (lane C
//  of the ChatGPT act build, C.3; M1's fake half and M4's session half on the
//  fake; OWNER-CHECKS 730, 745, 756, 757).
//
//  The fake must hold itself to what the real session will: nothing starts
//  while the Experimental switch is off, read again after each wait; ChatGPT's
//  breaker alone trips, and never on a resource read; a withheld step has no
//  allow; an allow carries the call's own values for the call held now.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

private let instant: FakeActSession.Sleeper = { _ in }
private let typed = "create a linear issue out of this"

/// The Experimental switch, as a test holds it: read through a lock, every
/// read counted.
private final class ActSwitch: @unchecked Sendable {
    private let lock = NSLock()
    private var on: Bool
    private var count = 0

    init(_ on: Bool) {
        self.on = on
    }

    var isOn: Bool {
        lock.withLock {
            count += 1
            return on
        }
    }

    var reads: Int {
        lock.withLock { count }
    }

    func set(_ value: Bool) {
        lock.withLock { on = value }
    }
}

private func fake(_ script: FakeActSession.ChatGPTScript, switch toggle: ActSwitch = ActSwitch(true),
                  store: InMemoryActBreakerStore = InMemoryActBreakerStore(),
                  sleeper: @escaping FakeActSession.Sleeper = instant) -> FakeActSession
{
    FakeActSession(script: .chatgpt(script), sleeper: sleeper, breakers: store, experimental: { toggle.isOn })
}

/// A test's own defaults suite, read from the reader's closure: nothing
/// else touches it while the test runs.
private struct HeldDefaults: @unchecked Sendable {
    let defaults: UserDefaults
}

/// A ChatGPT act as App asks for one: the message `PromptBuilder` builds, the
/// selection exactly as its frame holds it, and the words typed.
private func request(_ selection: String = "Login fails on Safari\nSteps: open the page.", typed words: String = typed,
                     connections: [String] = ["Linear", "Slack"],
                     rules: ActToolRuleSet = .byDefault(.chatgpt)) throws -> ActConversationRequest
{
    let message = try #require(PromptBuilder.actConversationMessage(
        mode: .read, selection: TestSelections.mail(selection), context: .init(appName: "Mail"), typed: words))
    return ActConversationRequest(scope: .chatgpt(ActChatGPTScope(connections: connections, rules: rules)),
                                  message: message, sentSelection: FakeActSession.selection(in: message),
                                  typedPrompt: words)
}

/// The values an allow carries: the call's own, as the card shows them.
private func values(_ ready: ActReady) throws -> JSONValue {
    try #require(ActChat.values(of: ready))
}

@Suite("Acting with ChatGPT, simulated", .timeLimit(.minutes(1)))
struct FakeActSessionChatGPTTests {
    // MARK: - The switch (M1, 757)

    /// Off, every script starts nothing — no discovery, no conversation, no
    /// learn, no bound act — and says why at once, before any wait.
    /// Mutation: delete the first read of the switch in `discover` or
    /// `startConversation` — red.
    @Test(arguments: FakeActSession.ChatGPTScript.allCases)
    func theSwitchOffStartsNothing(_ script: FakeActSession.ChatGPTScript) async throws {
        let toggle = ActSwitch(false)
        let waits = ActSwitch(false)
        let session = fake(script, switch: toggle, sleeper: { _ in waits.set(true) })
        #expect(await session.discover() == .refused(.actingOff))
        let log = ConversationLog(await session.startConversation(try request()))
        #expect(await log.end() == [.ended(.refused(.actingOff))])
        #expect(await session.learnFields(ActSessionTests.request.target) == .refused(.actingOff))
        #expect(await ActSessionTestbed.until(await session.start(ActSessionTests.request)) == [.refused(.actingOff)])
        #expect(await session.starts == 0)
        #expect(await session.commits.isEmpty)
        #expect(toggle.reads >= 4)
        #expect(!waits.isOn, "refused at once, before any wait")
        // On, the same session starts.
        toggle.set(true)
        guard case .servers = await session.discover() else {
            Issue.record("on, discovery was refused")
            return
        }
        let on = ConversationLog(await session.startConversation(try request()))
        let events = await on.wait { $0.count >= 2 }
        #expect(Array(events.prefix(2)) == [.connecting, .connected])
        #expect(await session.starts == 2)
        await session.cancel()
    }

    /// The switch turned off while the start waited: nothing starts. The
    /// reader is read again after the wait (CLAUDE.md pattern 5). Mutation:
    /// read it before the wait only — a start is counted, red.
    @Test func theSwitchTurnedOffWhileQueuedStartsNothing() async throws {
        let toggle = ActSwitch(true)
        let flip: FakeActSession.Sleeper = { _ in toggle.set(false) }
        let session = fake(.heldWrite, switch: toggle, sleeper: flip)
        #expect(await session.discover() == .refused(.actingOff))
        #expect(await session.starts == 0)
        toggle.set(true)
        let log = ConversationLog(await session.startConversation(try request()))
        #expect(await log.end() == [.connecting, .ended(.refused(.actingOff))])
        #expect(await session.starts == 0)
    }

    /// Only a stored Bool `true` is on: an integer 1 starts nothing.
    /// Mutation (M1's last): `ActExperimental` reads `bool(forKey:)` — red.
    @Test func anIntegerOneIsNotOn() async throws {
        try await withAsyncScratchDefaults("fake-act-chatgpt-switch") { defaults in
            defaults.set(1, forKey: GlintPreferenceKey.actChatGPTExperimentalKey)
            let held = HeldDefaults(defaults: defaults)
            let session = FakeActSession(script: .chatgpt(.heldWrite), sleeper: instant,
                                         experimental: { ActExperimental.isOn(.chatgpt, in: held.defaults) })
            #expect(await session.discover() == .refused(.actingOff))
            #expect(await session.starts == 0)
            // Removed first: over a stored 1, `set(true)` leaves the 1 in place
            // (the two are equal NSNumbers), and the switch stays off.
            defaults.removeObject(forKey: GlintPreferenceKey.actChatGPTExperimentalKey)
            ActExperimental.set(true, in: defaults)
            guard case .servers = await session.discover() else {
                Issue.record("a stored true was refused")
                return
            }
            #expect(await session.starts == 1)
        }
    }

    /// Built with no reader, it reads the user's switch, which nobody set in
    /// a test run: off.
    @Test func withNoReaderItReadsTheUsersSwitch() async {
        guard UserDefaults.standard.object(forKey: GlintPreferenceKey.actChatGPTExperimentalKey) == nil else { return }
        let session = FakeActSession(script: .chatgpt(.heldWrite), sleeper: instant)
        #expect(await session.discover() == .refused(.actingOff))
        #expect(await session.starts == 0)
    }

    /// Claude's scripts never read the switch: acting with Claude has none.
    @Test func claudeNeverReadsTheSwitch() async throws {
        let toggle = ActSwitch(false)
        let claude = FakeActSession(sleeper: instant, experimental: { toggle.isOn })
        #expect(claude.engine == .claude)
        guard case .servers = await claude.discover() else {
            Issue.record("Claude's discovery was refused")
            return
        }
        let log = ConversationLog(await claude.startConversation(ActChat.request()))
        let events = await log.wait { $0.count >= 2 }
        #expect(Array(events.prefix(2)) == [.connecting, .connected])
        #expect(toggle.reads == 0)
        #expect(await claude.starts == 2)
        await claude.cancel()
    }

    // MARK: - The held write (730)

    /// A Linear issue of the selection: a lookup by rule, then the held call,
    /// every leaf fixed, its shape never Always allow's, approvable with the
    /// `@channel` shown — and an allow sends exactly the call's arguments.
    @Test func aHeldWriteIsApprovableWithItsFindingsShown() async throws {
        let session = fake(.heldWrite)
        let asked = try request("Login fails on Safari\ncc @channel")
        let log = ConversationLog(await session.startConversation(asked))
        let ready = try #require(await log.hold())
        let lookup = ActLookup(toolUseID: "fake-chatgpt-read-1", serverName: "Linear",
                               toolName: "linear_search_issues", addresses: [])
        #expect(log.events == [
            .connecting, .connected, .text("I'll look for a matching issue first."), .looking(lookup),
            .callEnded(toolUseID: "fake-chatgpt-read-1", .lookedUp), .text("\n\nCreating it in Linear."), .hold(ready),
        ])
        let proposal = try #require(ready.proposal)
        #expect(proposal.binding.engine == .chatgpt && proposal.editing == .none)
        #expect(proposal.binding.label == "Linear" && proposal.toolPart == "linear_create_issue")
        #expect(ready.autoVerdict == .showCard(reason: "") && ready.askedByGlint)
        #expect(!ready.approvalWithheld)
        let report = ActSanitiser.sanitise(proposal, sentSelection: asked.sentSelection, typedPrompt: typed).report
        #expect(!report.isClean && !report.isWithheld, "the mention is shown, and approvable")
        let sent = try values(ready)
        #expect(sent == ["description": "Login fails on Safari\ncc @channel", "team": "ENG",
                         "title": "Login fails on Safari"])
        let token = try #require(ActRules.token(for: ready, values: sent))
        #expect(await session.decide(.allow(token, values: sent)) == .written)
        #expect(await session.commits == [sent])
        let rest = await log.turnEnded()
        #expect(rest.suffix(3) == [
            .callEnded(toolUseID: ready.toolUseID,
                       .sent(ActSent(reply: "Done (simulated).", tooLongToShow: false, sentInput: sent))),
            .text("\n\nCreated ENG-123 (simulated)."), .turnEnded(.answered),
        ])
        #expect(await session.starts == 1)
        await session.cancel()
        #expect(await log.end().last == .ended(.closed))
    }

    /// A withheld step has no allow: the session refuses it and keeps the
    /// card; a typed change holds the call again without what withheld it.
    /// Mutation (M4): forward an allow on a withheld Ready — red.
    @Test(arguments: [FakeActSession.ChatGPTScript.withheldImage, .withheldLink])
    func aWithheldStepHasNoAllow(_ script: FakeActSession.ChatGPTScript) async throws {
        let session = fake(script)
        let log = ConversationLog(await session.startConversation(try request()))
        let ready = try #require(await log.hold())
        #expect(ready.approvalWithheld)
        let sent = try values(ready)
        let token = try #require(ActRules.token(for: ready, values: sent))
        #expect(await session.decide(.allow(token, values: sent)) == .rejected(.approvalWithheld))
        #expect(await session.decide(.allow(token, values: sent)) == .rejected(.approvalWithheld), "still held")
        // Another process's token is stale first, whatever the card.
        let earlier = ActRules.CommitToken(epoch: ready.epoch + 1, requestID: ready.requestID,
                                           valuesDigest: token.valuesDigest)
        #expect(await session.decide(.allow(earlier, values: sent)) == .stale)
        #expect(await session.commits.isEmpty)
        #expect(await session.decide(.change(requestID: ready.requestID, words: "leave that out")) == .written)
        let second = try #require(await log.hold(2))
        #expect(!second.approvalWithheld)
        let revised = try values(second)
        let again = try #require(ActRules.token(for: second, values: revised))
        #expect(await session.decide(.allow(again, values: revised)) == .written)
        #expect(await session.commits == [revised])
        await session.cancel()
    }

    /// A link is the user's when it is in the words they typed or the
    /// selection sent: then the step is not withheld.
    @Test func aLinkTheUserGaveIsNotWithheld() async throws {
        let link = "https://docs.example.net/setup"
        for asked in [try request(typed: typed + " and link " + link),
                      try request("Login fails on Safari\nSetup notes: \(link)")]
        {
            let session = fake(.withheldLink)
            let log = ConversationLog(await session.startConversation(asked))
            let ready = try #require(await log.hold())
            #expect(!ready.approvalWithheld, "\(asked.typedPrompt)")
            await session.cancel()
        }
    }

    /// Slack: a message with a mention in it is withheld; one without is not.
    @Test func aSlackMessageWithAMentionIsWithheld() async throws {
        for (selection, withheld) in [("Ping @here about the outage", true), ("The outage is over", false)] {
            let session = fake(.slackMessage)
            let log = ConversationLog(await session.startConversation(try request(selection, typed: "post this")))
            let ready = try #require(await log.hold())
            #expect(ready.approvalWithheld == withheld, "\(selection)")
            #expect(ready.proposal?.binding.isSlack == true)
            #expect(log.events.contains(.looking(ActLookup(toolUseID: "fake-chatgpt-read-1", serverName: "Slack",
                                                           toolName: "slack_read_channel", addresses: []))))
            await session.cancel()
        }
    }

    /// An allow is held to the rules: the call held now, on this process,
    /// with the call's own values and the token for them.
    @Test func anAllowIsHeldToTheRules() async throws {
        let session = fake(.heldWrite)
        let log = ConversationLog(await session.startConversation(try request()))
        let ready = try #require(await log.hold())
        let sent = try values(ready)
        let token = try #require(ActRules.token(for: ready, values: sent))
        let elsewhere = ActRules.CommitToken(epoch: ready.epoch, requestID: "nobody", valuesDigest: token.valuesDigest)
        #expect(await session.decide(.allow(elsewhere, values: sent)) == .notReady)
        let earlier = ActRules.CommitToken(epoch: ready.epoch + 1, requestID: ready.requestID,
                                           valuesDigest: token.valuesDigest)
        #expect(await session.decide(.allow(earlier, values: sent)) == .stale)
        let other: JSONValue = ["description": "Other", "team": "ENG", "title": "Login fails on Safari"]
        let otherToken = try #require(ActRules.token(for: ready, values: other))
        #expect(await session.decide(.allow(otherToken, values: other))
            == .rejected(.inputRejected("a frozen value differs")))
        #expect(await session.decide(.allow(token, values: other)) == .rejected(.inputRejected("a frozen value differs")))
        #expect(await session.decide(.allow(otherToken, values: sent)) == .stale, "the token is for other values")
        #expect(await session.decide(.decline(requestID: "nobody")) == .notReady)
        #expect(await session.commits.isEmpty)
        #expect(await session.decide(.decline(requestID: ready.requestID)) == .written)
        let rest = await log.turnEnded()
        #expect(rest.contains(.callEnded(toolUseID: ready.toolUseID, .declined)))
        #expect(await session.commits.isEmpty)
        await session.cancel()
    }

    /// A call to a connection the words did not name is never held.
    @Test func aConnectionTheWordsDidNotNameIsNeverHeld() async throws {
        let session = fake(.heldWrite)
        let log = ConversationLog(await session.startConversation(try request(connections: ["Notion"])))
        let events = await log.turnEnded()
        #expect(log.holds.isEmpty)
        #expect(events.contains(.callEnded(toolUseID: "fake-chatgpt-item-1-1",
                                           .refused(.wrongCall("a connection the words did not name")))))
        #expect(!events.contains { if case .looking = $0 { true } else { false } }, "no read of an unnamed one")
        await session.cancel()
    }

    // MARK: - The breaker (745) and the resource read (756, I5)

    /// A call that ran, or reported progress, unasked: "may have happened",
    /// and acting with ChatGPT is off — Claude's breaker untouched.
    @Test(arguments: [(FakeActSession.ChatGPTScript.ranUnasked, ActViolation.ranWithoutApproval),
                      (.progressUnasked, .progressWithoutAllow)])
    func anUnaskedRunTripsChatGPTsBreakerAlone(_ script: FakeActSession.ChatGPTScript,
                                                _ violation: ActViolation) async throws
    {
        let store = InMemoryActBreakerStore()
        let session = fake(script, store: store)
        let log = ConversationLog(await session.startConversation(try request()))
        #expect(await log.end().last == .ended(.mayHaveHappened(violation)))
        #expect(store.trip(for: .chatgpt)?.reason == violation.breakerReason)
        #expect(store.trip(for: .claude) == nil)
        let next = ConversationLog(await session.startConversation(try request()))
        #expect(await next.end() == [.ended(.refused(.breakerTripped))])
        #expect(await session.starts == 1)
        // Claude's act, on the same store, goes on.
        let claude = FakeActSession(sleeper: instant, breakers: store)
        let chat = ConversationLog(await claude.startConversation(ActChat.request()))
        let events = await chat.wait { $0.count >= 2 }
        #expect(Array(events.prefix(2)) == [.connecting, .connected])
        await claude.cancel()
    }

    /// A resource read ends the act and says so, never a trip, and the next
    /// act starts as usual (756).
    @Test func aResourceReadEndsTheActAndNeverTrips() async throws {
        let store = InMemoryActBreakerStore()
        let session = fake(.resourceRead, store: store)
        let log = ConversationLog(await session.startConversation(try request()))
        #expect(await log.end().last == .ended(.endedOnResourceRead(nil)))
        #expect(store.trip(for: .chatgpt) == nil && store.trip(for: .claude) == nil)
        let next = ConversationLog(await session.startConversation(try request()))
        let events = await next.wait { $0.count >= 2 }
        #expect(Array(events.prefix(2)) == [.connecting, .connected])
        await session.cancel()
    }

    /// The same while an allowed call had not finished: "may have happened"
    /// first, and still never a trip (I5).
    @Test func aResourceReadAfterAnAllowMayHaveHappenedFirst() async throws {
        let store = InMemoryActBreakerStore()
        let session = fake(.resourceReadAfterAllow, store: store)
        let log = ConversationLog(await session.startConversation(try request()))
        let ready = try #require(await log.hold())
        let sent = try values(ready)
        let token = try #require(ActRules.token(for: ready, values: sent))
        #expect(await session.decide(.allow(token, values: sent)) == .written)
        #expect(await log.end().last == .ended(.endedOnResourceRead(.endedAfterAllow("resourceRead"))))
        #expect(store.trip(for: .chatgpt) == nil && store.trip(for: .claude) == nil)
    }

    /// Closing with an allowed call not seen to end: it may have happened.
    @Test func closingAfterAnAllowMayHaveHappened() async throws {
        let session = fake(.heldWrite, sleeper: { _ in try await Task.sleep(for: .milliseconds(50)) })
        let log = ConversationLog(await session.startConversation(try request()))
        let ready = try #require(await log.hold())
        let sent = try values(ready)
        let token = try #require(ActRules.token(for: ready, values: sent))
        #expect(await session.decide(.allow(token, values: sent)) == .written)
        await session.cancel()
        #expect(await log.end().last == .ended(.mayHaveHappened(.endedAfterAllow("closed"))))
    }

    // MARK: - Only ChatGPT's act

    /// A Claude act, or a message Glint did not build, is refused before
    /// anything starts; ChatGPT has no bound acts, and no learn for them.
    @Test func onlyAChatGPTConversation() async throws {
        let session = fake(.heldWrite)
        let claude = ConversationLog(await session.startConversation(ActChat.request()))
        #expect(await claude.end() == [.ended(.refused(.invariant("the act message could not be built")))])
        let forged = ActConversationRequest(
            scope: .chatgpt(ActChatGPTScope(connections: ["Linear"], rules: .byDefault(.chatgpt))),
            message: "/clear", sentSelection: "", typedPrompt: "")
        let unbuilt = ConversationLog(await session.startConversation(forged))
        #expect(await unbuilt.end() == [.ended(.refused(.invariant("the act message could not be built")))])
        let bound = ActRefusal.invariant("acting with ChatGPT has no bound acts")
        #expect(await session.learnFields(ActSessionTests.request.target) == .refused(bound))
        #expect(await ActSessionTestbed.until(await session.start(ActSessionTests.request)) == [.refused(bound)])
        #expect(await session.starts == 0)
    }

    /// The scripts by name, as App's `-simulatedActScript` gives them; what
    /// discovery lists is ChatGPT's, by name only.
    @Test func theScriptsByName() async {
        for script in FakeActSession.ChatGPTScript.allCases {
            #expect(FakeActSession.Script.chatgpt(named: script.rawValue) == .chatgpt(script))
        }
        for name in ["", "Held-Write", "sends", "held write", "claude"] {
            #expect(FakeActSession.Script.chatgpt(named: name) == nil, "\(name)")
        }
        let session = fake(.heldWrite)
        #expect(session.engine == .chatgpt)
        guard case let .servers(servers, others) = await session.discover() else {
            Issue.record("refused")
            return
        }
        #expect(servers == FakeActSession.chatGPTServers && others.isEmpty)
        #expect(servers.map(\.name) == ["Linear", "Slack", "Notion"])
        for server in servers {
            #expect(!server.bindable)
            for tool in server.tools {
                #expect(!tool.hasPrefix("mcp__") && ActToolRef(engine: .chatgpt, connection: server.name, tool: tool)
                    != nil, "\(tool)")
            }
        }
        #expect(ActToolRef(engine: .chatgpt, connection: "Linear", tool: "linear_search_issues")?.kind == .read)
        #expect(ActToolRef(engine: .chatgpt, connection: "Linear", tool: "linear_create_issue")?.kind == .write)
    }
}
