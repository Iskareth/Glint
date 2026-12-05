//  ActConversationModelTests.swift — an act conversation's rules, as the
//  popover holds it (the owner's block of 2026-11-12; the build spec §6, §9;
//  DESIGN decisions 260–263).
//
//  The phase moves connecting → working ⇄ idle → ended; held cards wait first
//  in first out and leave as steps; the live line says what Claude is doing;
//  and **"may have happened" outranks everything**: no later word turns it
//  back, and no allowed call is ever called not sent.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

@Suite("Act conversation: the popover's model")
@MainActor
struct ActConversationModelTests {
    /// A step line's fold, if it is one (M10a).
    static func fold(_ line: ActStepLine?) -> ActFold? {
        if case let .fold(fold)? = line { return fold }
        return nil
    }

    static func card(_ id: String, _ toolUseID: String, title: String = "A title") throws -> ActCardModel {
        let held = try ActProposal.held(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
                                        input: ["team": "ENG", "title": .string(title)]).get()
        return ActCardModel.held(id: id, toolUseID: toolUseID, binding: held.binding,
                                 sanitised: ActSanitised(values: held.values, report: ActSanitiserReport()),
                                 connection: "Linear", toolPart: held.toolPart, shape: .measured, askedByGlint: true)
    }

    static func lookup(_ id: String, _ tool: String = "list_teams", addresses: [String] = []) -> ActStep {
        ActStep(id: id, connection: "Linear", toolPart: tool, addresses: addresses, outcome: .looking)
    }

    @Test func thePhaseMovesAsTheSessionSays() {
        var model = ActConversationModel(connections: ["Linear"])
        #expect(model.phase == .connecting)
        #expect(model.activity == "Connecting to Linear…")
        #expect(model.showsActivity)
        model.connected()
        #expect(model.phase == .working)
        #expect(model.activity == "Claude is working…")
        model.turnEnded(note: nil)
        #expect(model.phase == .idle)
        #expect(!model.showsActivity)
        model.followUp()
        #expect(model.phase == .working)
        model.ended(.closed)
        #expect(model.phase == .ended)
        // Nothing moves an ended conversation.
        model.connected()
        model.turnEnded(note: "x")
        model.followUp()
        #expect(model.phase == .ended)
        #expect(model.turnNote == nil)
    }

    /// A lookup is the live line while it runs, then folds into the trail; one
    /// that carried an address keeps a row of its own.
    @Test func lookupsFoldUnlessTheyCarriedAnAddress() {
        var model = ActConversationModel(connections: ["Linear"])
        model.connected()
        model.looking(Self.lookup("r1"))
        #expect(model.activity == "Listing teams in Linear…")
        #expect(model.folded.isEmpty && model.rows.isEmpty)
        model.callEnded(id: "r1", .lookedUp)
        #expect(model.activity == "Claude is working…")
        #expect(model.folded.map(\.id) == ["r1"])
        #expect(model.trailLines == ["Looked in Linear · 1 step"])
        model.trailOpen = true
        #expect(model.trailLines == ["Looked in Linear · 1 step", "Listed teams in Linear"])
        model.looking(Self.lookup("r2", "get_page", addresses: ["https://a.example/x"]))
        model.callEnded(id: "r2", .lookedUp)
        #expect(model.folded.map(\.id) == ["r1"])
        #expect(model.rows.map(\.id) == ["r2"])
        #expect(model.stepLines == [.done("Read page in Linear"), .word("With https://a.example/x")])
    }

    /// Held cards wait first in first out; the head is on screen, the rest are
    /// counted; each leaves as a step when its call ends.
    @Test func cardsWaitInOrderAndLeaveAsSteps() throws {
        var model = ActConversationModel(connections: ["Linear"])
        model.connected()
        model.enqueue(try Self.card("q1", "t1"))
        model.enqueue(try Self.card("q2", "t2"))
        model.enqueue(try Self.card("q1", "t1"))
        #expect(model.cards.map(\.id) == ["q1", "q2"], "a request is held once")
        #expect(model.head?.id == "q1")
        #expect(model.waiting == 1)
        #expect(model.closingLines == [.info("1 more waiting")])
        #expect(!model.showsActivity, "the card is the thing on screen")
        model.committed(id: "q1")
        #expect(model.head?.status == .sending)
        model.callEnded(id: "t1", .sent(reply: "Created ENG-1", tooLongToShow: false))
        #expect(model.head?.id == "q2")
        #expect(model.steps.map(\.outcome) == [.sent(reply: "Created ENG-1", tooLongToShow: false)])
        // A carded write is its card's fold (M10a): one line, and open, the
        // card's own lines and the vendor's reply, inert.
        #expect(model.stepLines.map(\.text) == ["Saved in Linear · save_issue"])
        #expect(Self.fold(model.stepLines.first)?.kind == .done)
        model.toggleFold("t1")
        #expect(model.stepLines.last == .reply("Created ENG-1"))
        #expect(Self.fold(model.stepLines.first)?.isOpen == true)
        #expect(Self.fold(model.stepLines.first)?.details.first == "Create a Linear issue?")
        model.callEnded(id: "t2", .notSent(.declined))
        #expect(model.cards.isEmpty)
        #expect(model.showsActivity)
    }

    /// A read in Glint's allow list that an organisation's rule asks about all
    /// the same: the session says `.looking`, then holds it (ENGINES: the
    /// `can_use_tool` follows the `tool_use`). Its card is its one entry, so it
    /// leaves the queue at its end like any other — approved, it runs and is
    /// never "may have happened" — and the next write's card comes to the head
    /// (the review's F2).
    static func orgAskedRead(_ id: String, _ toolUseID: String) throws -> ActCardModel {
        let held = try ActProposal.held(serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__list_teams",
                                        input: ["query": "Engineering"]).get()
        return ActCardModel.held(id: id, toolUseID: toolUseID, binding: held.binding,
                                 sanitised: ActSanitised(values: held.values, report: ActSanitiserReport()),
                                 connection: "Linear", toolPart: held.toolPart, shape: .measured, askedByGlint: false)
    }

    @Test func anApprovedOrgAskedReadLeavesTheQueue() throws {
        var model = ActConversationModel(connections: ["Linear"])
        model.connected()
        model.looking(Self.lookup("t1"))
        model.enqueue(try Self.orgAskedRead("q1", "t1"))
        #expect(model.head?.id == "q1")
        #expect(model.steps.isEmpty, "the call is its card's, not a lookup's as well")
        model.committed(id: "q1")
        model.callEnded(id: "t1", .sent(reply: "ENG Engineering", tooLongToShow: false))
        #expect(model.cards.isEmpty, "\(model.cards.map(\.id))")
        #expect(model.steps.map(\.id) == ["t1"])
        #expect(model.steps.map(\.outcome) == [.sent(reply: "ENG Engineering", tooLongToShow: false)])
        model.turnEnded(note: nil)
        model.followUp()
        model.enqueue(try Self.card("q2", "t2"))
        #expect(model.head?.id == "q2" && model.head?.status == .ready)
        model.callEnded(id: "t2", .sent(reply: nil, tooLongToShow: false))
        model.ended(.closed)
        #expect(!model.steps.contains { $0.outcome == .mayHaveHappened }, "\(model.steps.map(\.outcome))")
    }

    @Test func aDeclinedOrgAskedReadLeavesTheQueue() throws {
        var model = ActConversationModel(connections: ["Linear"])
        model.connected()
        model.looking(Self.lookup("t1"))
        model.enqueue(try Self.orgAskedRead("q1", "t1"))
        model.callEnded(id: "t1", .notSent(.declined))
        #expect(model.cards.isEmpty, "\(model.cards.map(\.id))")
        #expect(model.steps.map(\.outcome) == [.notSent(.declined)])
        model.turnEnded(note: nil)
        // No card Ready: ⏎ with words in idle is a reply, not a change.
        #expect(model.phase == .idle && model.head == nil)
        #expect(model.steps.map(\.outcome) == [.notSent(.declined)], "a read declined never turns into looked up")
    }

    /// A call held as a card, ended with the conversation: one step for it,
    /// never "looked up" beside "not sent"; and a late `.looking` for it adds
    /// none.
    @Test func aHeldReadAtTheEndIsOneStep() throws {
        var model = ActConversationModel(connections: ["Linear"])
        model.connected()
        model.looking(Self.lookup("t1"))
        model.enqueue(try Self.orgAskedRead("q1", "t1"))
        model.looking(Self.lookup("t1"))
        #expect(model.steps.isEmpty && model.cards.map(\.id) == ["q1"])
        model.ended(.refused("Nothing was sent."))
        #expect(model.steps.map(\.id) == ["t1"])
        #expect(model.steps.map(\.outcome) == [.notSent(.refused(Copy.Act.Conversation.endedBeforeAnswer))])
    }

    /// The head card is edited in place, never replaced by another request's.
    @Test func onlyTheHeadIsEditedInPlace() throws {
        var model = ActConversationModel(connections: ["Linear"])
        model.enqueue(try Self.card("q1", "t1"))
        var edited = try #require(model.head)
        edited.fields[edited.editableFieldIndices[0]].text = "Edited"
        model.replaceHead(edited)
        #expect(model.head?.values == edited.values)
        model.replaceHead(try Self.card("other", "t9", title: "Smuggled"))
        #expect(model.head?.id == "q1")
        #expect(model.cards.count == 1)
    }

    /// A typed change: the card is kept, dimmed, until the next one comes;
    /// Claude is revising; the change counts for this message only.
    @Test func aChangeDimsTheCardUntilTheNextComes() throws {
        var model = ActConversationModel(connections: ["Linear"])
        model.connected()
        model.enqueue(try Self.card("q1", "t1"))
        model.callEnded(id: "t1", .notSent(.changed))
        #expect(model.superseded?.id == "q1")
        #expect(model.superseded?.isSuperseded == true)
        #expect(model.activity == "Revising…")
        #expect(model.turnedDownThisTurn)
        #expect(model.stepLines.map(\.text) == ["Not sent — you asked for a change."])
        #expect(Self.fold(model.stepLines.first)?.kind == .notSent)
        model.enqueue(try Self.card("q2", "t2", title: "A title (revised)"))
        #expect(model.superseded == nil)
        model.callEnded(id: "t2", .notSent(.declined))
        model.turnEnded(note: nil)
        model.followUp()
        #expect(!model.turnedDownThisTurn)
        #expect(model.steps.isEmpty, "a new message's steps are its own")
    }

    /// **A Cancel and an expiry turn a call down as a change does** (the act
    /// review's AC-DECLINE): a selection that steered Claude into a call the
    /// user would not let through steers the next, so for the rest of the
    /// message nothing goes unread — on the model, and through `ActAlways`
    /// with every other guard set to let it go. A withdrawal, a refusal at
    /// Glint's gate, a lookup or a write that went turn nothing down; the
    /// user's next message starts clean.
    @Test func aDeclineOrAnExpiryStopsUnreadWritesForTheMessage() throws {
        func verdict(_ model: ActConversationModel) -> ActAuto.Verdict {
            var facts = ActAlwaysTests.goes
            facts.turnedDownThisTurn = model.turnedDownThisTurn
            facts.unreadThisTurn = model.unreadThisTurn
            return ActAlways.verdict(facts)
        }
        for why: ActStep.NotSent in [.declined, .expired, .changed] {
            var model = ActConversationModel(connections: ["Linear"])
            model.connected()
            #expect(verdict(model) == .allow)
            model.enqueue(try Self.card("q1", "t1"))
            model.callEnded(id: "t1", .notSent(why))
            #expect(model.turnedDownThisTurn, "\(why)")
            #expect(verdict(model) == .showCard(.turnedDown), "\(why)")
            // A later call of the same message ending any other way does not
            // undo it.
            model.callEnded(id: "t2", .lookedUp)
            model.callEnded(id: "t3", .sent(reply: "ok", tooLongToShow: false))
            #expect(verdict(model) == .showCard(.turnedDown), "\(why)")
            model.turnEnded(note: nil)
            model.followUp()
            #expect(verdict(model) == .allow, "the next message starts clean: \(why)")
        }
        // An expiry the session says with no card on screen — one still being
        // sanitised — turns it down all the same.
        var bare = ActConversationModel(connections: ["Linear"])
        bare.connected()
        bare.callEnded(id: "t9", .notSent(.expired))
        #expect(verdict(bare) == .showCard(.turnedDown))
        // Nothing the user did not turn down counts.
        for outcome: ActStep.Outcome in [.notSent(.withdrawn), .notSent(.refused("Nothing was sent.")), .lookedUp,
                                         .sent(reply: nil, tooLongToShow: false), .vendorError(reply: nil)]
        {
            var model = ActConversationModel(connections: ["Linear"])
            model.connected()
            model.enqueue(try Self.card("q1", "t1"))
            model.callEnded(id: "t1", outcome)
            #expect(!model.turnedDownThisTurn, "\(outcome)")
            #expect(verdict(model) == .allow, "\(outcome)")
        }
    }

    /// An unread call lists every word it sent, from the moment it went, and
    /// keeps them with its answer; three counted for the message.
    @Test func anUnreadCallKeepsItsWords() {
        var model = ActConversationModel(connections: ["Linear"])
        model.connected()
        let step = ActStep(id: "t1", connection: "Linear", toolPart: "save_issue", outcome: .looking)
        model.sendingUnread(step, words: ["team: ENG", "title: X"])
        #expect(model.unreadThisTurn == 1)
        #expect(model.activity == "Sending to Linear without asking…")
        #expect(model.stepLines.first == .working("Sending without asking (Always allow) · Linear · save_issue"))
        model.callEnded(id: "t1", .sent(reply: nil, tooLongToShow: true))
        #expect(model.steps.first?.outcome == .sentUnread(reply: nil, tooLongToShow: true, words: ["team: ENG", "title: X"]))
        #expect(model.stepLines == [.done("Sent without asking (Always allow) · Linear · save_issue"),
                                    .word("team: ENG"), .word("title: X"), .word("The reply was too long to show.")])
        model.turnEnded(note: nil)
        model.followUp()
        #expect(model.unreadThisTurn == 0)
    }

    /// **An unread write's words stay under its vendor error** (the act
    /// review's F6): an error does not say nothing was written, so every word
    /// that went without the card is still drawn, under the alert and over the
    /// vendor's reply. A carded write's error has no words to keep.
    @Test func anUnreadWritesWordsStayOnAVendorError() throws {
        var model = ActConversationModel(connections: ["Linear"])
        model.connected()
        model.sendingUnread(ActStep(id: "t1", connection: "Linear", toolPart: "save_issue", outcome: .looking),
                            words: ["team: ENG", "title: X"])
        model.callEnded(id: "t1", .vendorError(reply: "MCP error -32001: Request timed out"))
        #expect(model.steps.first?.outcome == .vendorErrorUnread(reply: "MCP error -32001: Request timed out",
                                                                 words: ["team: ENG", "title: X"]))
        let alert = Copy.Act.Conversation.vendorError(toolPart: "save_issue", connection: "Linear")
        #expect(model.stepLines == [.alert(alert), .word("team: ENG"), .word("title: X"),
                                    .reply("MCP error -32001: Request timed out")])
        // "May have happened" still outranks it.
        model.callEnded(id: "t1", .mayHaveHappened)
        #expect(model.steps.first?.outcome == .mayHaveHappened)

        var carded = ActConversationModel(connections: ["Linear"])
        carded.connected()
        carded.enqueue(try Self.card("q1", "t1"))
        carded.committed(id: "q1")
        carded.callEnded(id: "t1", .vendorError(reply: nil))
        // Its fold is the alert itself, and opening it shows the card, never
        // a word list it never had.
        #expect(carded.stepLines.map(\.text) == [alert])
        #expect(Self.fold(carded.stepLines.first)?.kind == .alert)
        carded.toggleFold("t1")
        #expect(carded.stepLines.count == 1, "\(carded.stepLines)")
    }

    /// "May have happened" outranks everything: a step that may have happened
    /// takes no later word, an end that may have happened is never replaced,
    /// and a later one turns Glint's own "not sent" over.
    @Test func mayHaveHappenedOutranksEverything() throws {
        var model = ActConversationModel(connections: ["Linear"])
        model.connected()
        model.enqueue(try Self.card("q1", "t1"))
        model.committed(id: "q1")
        model.callEnded(id: "t1", .mayHaveHappened)
        model.callEnded(id: "t1", .notSent(.declined))
        model.callEnded(id: "t1", .sent(reply: "ok", tooLongToShow: false))
        #expect(model.steps.map(\.outcome) == [.mayHaveHappened])

        model.ended(.mayHaveHappened("This may have happened — check Linear."))
        model.ended(.closed)
        model.ended(.refused("Nothing was sent."))
        #expect(model.end == .mayHaveHappened("This may have happened — check Linear."))

        var closedFirst = ActConversationModel(connections: ["Linear"])
        closedFirst.enqueue(try Self.card("q1", "t1"))
        closedFirst.ended(.closed)
        #expect(closedFirst.steps.map(\.outcome)
            == [.notSent(.refused(Copy.Act.Conversation.endedBeforeAnswer))])
        closedFirst.ended(.mayHaveHappened("check"))
        #expect(closedFirst.end == .mayHaveHappened("check"))
        #expect(closedFirst.steps.map(\.outcome) == [.mayHaveHappened])
    }

    /// An allowed call is never "not sent": a card being sent, or an unread
    /// write, that ends any way but its answer may have happened.
    @Test func anAllowedCallIsNeverNotSent() throws {
        var sending = ActConversationModel(connections: ["Linear"])
        sending.enqueue(try Self.card("q1", "t1"))
        sending.committed(id: "q1")
        sending.callEnded(id: "t1", .notSent(.withdrawn))
        #expect(sending.steps.map(\.outcome) == [.mayHaveHappened])

        var withdrawn = ActConversationModel(connections: ["Linear"])
        withdrawn.enqueue(try Self.card("q1", "t1"))
        withdrawn.committed(id: "q1")
        withdrawn.holdWithdrawn(requestID: "q1")
        #expect(withdrawn.steps.map(\.outcome) == [.mayHaveHappened])

        var held = ActConversationModel(connections: ["Linear"])
        held.enqueue(try Self.card("q1", "t1"))
        held.holdWithdrawn(requestID: "q1")
        #expect(held.steps.map(\.outcome) == [.notSent(.withdrawn)])

        var ended = ActConversationModel(connections: ["Linear"])
        ended.enqueue(try Self.card("q1", "t1"))
        ended.enqueue(try Self.card("q2", "t2"))
        ended.committed(id: "q1")
        ended.sendingUnread(ActStep(id: "t3", connection: "Linear", toolPart: "save_issue", outcome: .looking),
                            words: ["x"])
        ended.ended(.refused("Claude Code stopped before anything was sent."))
        let outcomes = Dictionary(uniqueKeysWithValues: ended.steps.map { ($0.id, $0.outcome) })
        #expect(outcomes["t1"] == .mayHaveHappened, "a card being sent")
        #expect(outcomes["t3"] == .mayHaveHappened, "an unread write")
        #expect(outcomes["t2"] == .notSent(.refused(Copy.Act.Conversation.endedBeforeAnswer)), "a held card")
        #expect(ended.cards.isEmpty)

        var underMay = ActConversationModel(connections: ["Linear"])
        underMay.enqueue(try Self.card("q1", "t1"))
        underMay.ended(.mayHaveHappened("check"))
        #expect(underMay.steps.map(\.outcome) == [.mayHaveHappened], "under such an end, a held card too")
    }

    /// How a turn and the conversation ended, below everything.
    @Test func theClosingLinesSayHowItEnded() {
        var model = ActConversationModel(connections: ["Linear"])
        model.connected()
        model.turnEnded(note: Copy.Act.Conversation.maxTurns)
        #expect(model.closingLines == [.info(Copy.Act.Conversation.maxTurns)])
        model.ended(.idle)
        #expect(model.closingLines == [.info(Copy.Act.Conversation.maxTurns),
                                       .info("This conversation ended after ten minutes without a reply.")])
        var refused = ActConversationModel(connections: ["Linear"])
        refused.ended(.refused("Nothing was sent."))
        #expect(refused.closingLines == [.alert("Nothing was sent.")])
    }

    /// The session model runs the rules: the Act state, the field below, What's
    /// sent naming the connections, the answer begun again on a reply only.
    @Test func theSessionModelRunsThem() throws {
        let session = SessionModel()
        session.beginPrompt(mode: .read, summary: PopoverFixtures.summary(), chips: [], skillNames: [], insertAvailable: false)
        session.beginActConversation(sentPrompt: "create a linear issue", connections: ["claude.ai Linear"])
        #expect(session.state == .act)
        #expect(session.actConversation?.connections == ["Linear"])
        #expect(session.capsulePlacement == .belowBody)
        #expect(session.actDisclosure == ActDisclosure(label: "Linear", tool: ""))
        #expect(!session.hasResultArea)
        session.actConnected()
        session.appendDelta("Looking.")
        #expect(session.hasResultArea)
        session.enqueueActCard(try Self.card("q1", "t1"))
        #expect(session.actCard?.id == "q1")
        #expect(session.placeholder == Copy.Act.Conversation.placeholderCard)
        #expect(session.keyContext.actPhase == .working)
        #expect(session.keyContext.actButtons == [.cancel, .alwaysAllow, .approve])
        // An edit goes to the head card.
        let index = try #require(session.actCard?.editableFieldIndices.first)
        session.setActFieldText(index, "Edited")
        #expect(session.actConversation?.head?.fields[index].text == "Edited")
        // A change is part of the turn: the answer stays.
        session.actCallEnded(id: "t1", .notSent(.changed))
        #expect(session.result.text == "Looking.")
        session.actTurnEnded(note: nil)
        #expect(session.placeholder == Copy.Act.Conversation.placeholderReply)
        session.beginActFollowUp(sentPrompt: "and one more")
        #expect(session.sentPrompt == "and one more")
        #expect(session.result.text.isEmpty, "a reply begins the answer again")
        session.actConversationEnded(.closed)
        #expect(session.capsulePlacement == nil)
        #expect(session.focus == .field)
        // A new popover forgets it.
        session.beginPrompt(mode: .read, summary: PopoverFixtures.summary(), chips: [], skillNames: [], insertAvailable: false)
        #expect(session.actConversation == nil)
    }

    /// **What's sent says the conversation's own rules** (the act review's
    /// AC-WHATSSENT): read off the lists its process is set up with — a write
    /// set to Always allow may go unread, a lookup that opens web addresses
    /// asks unless the user let it run — never the defaults' sentence.
    @Test func whatsSentSaysTheConversationsOwnRules() throws {
        let tools = ["list_teams", "save_issue", "fetch_url"].map { "mcp__claude_ai_Linear__\($0)" }
        let linear = [ActConnection(name: "claude.ai Linear", status: "connected", tools: tools)]
        func reach(_ overrides: [String: ActToolRule] = [:], web: Bool = false) -> ActConversationReach {
            ActConversationReach.make(connections: linear,
                                      lists: ActToolLists.make(connections: linear, overrides: overrides,
                                                               webReadsUnasked: web),
                                      overrides: overrides)
        }
        func sentence(_ reach: ActConversationReach) -> String {
            Copy.Context.canUse(connections: "Linear", reach: reach)
        }
        // The defaults: lookups run, the web lookup asks, changes ask.
        #expect(sentence(reach()) == "Claude can use: Linear (looks things up without asking; asks before opening "
            + "a web address; asks before changing anything)")
        // A write set to Always allow.
        #expect(sentence(reach(["mcp__claude_ai_Linear__save_issue": .allow])) == "Claude can use: Linear (looks "
            + "things up without asking; asks before opening a web address; may make up to three changes a message "
            + "without asking)")
        // The switch on, or the web lookup set to Always allow.
        #expect(reach(web: true).webLookups == .unasked)
        #expect(reach(["mcp__claude_ai_Linear__fetch_url": .allow]).webLookups == .unasked)
        #expect(sentence(reach(web: true)).contains("opens web addresses without asking"))
        // A web lookup kept on Ask under the switch still asks; one set to
        // Never is not loaded and is not named.
        #expect(reach(["mcp__claude_ai_Linear__fetch_url": .ask], web: true).webLookups == .ask)
        #expect(reach(["mcp__claude_ai_Linear__fetch_url": .never]).webLookups == .none)
        // Every lookup set to Ask.
        #expect(!reach(["mcp__claude_ai_Linear__list_teams": .ask]).looksUpUnasked)
        #expect(sentence(reach(["mcp__claude_ai_Linear__list_teams": .ask])).contains("asks before looking anything up"))
        // The defaults' own sentence is what it was.
        #expect(Copy.Context.canUse(connections: "Linear")
            == "Claude can use: Linear (looks things up without asking; asks before changing anything)")

        // The session keeps it for What's sent's row.
        let session = SessionModel()
        session.beginPrompt(mode: .read, summary: PopoverFixtures.summary(), chips: [], skillNames: [], insertAvailable: false)
        session.beginActConversation(sentPrompt: "create a linear issue", connections: ["claude.ai Linear"])
        let unread = reach(["mcp__claude_ai_Linear__save_issue": .allow])
        session.actConversationReach(unread)
        #expect(session.actDisclosure == ActDisclosure(label: "Linear", tool: "", reach: unread))
        let rows = WhatsSent.rows(SendManifest.sample, act: session.actDisclosure)
        #expect(rows.first { $0.id == "writes" }?.title == sentence(unread), "\(rows)")
    }

    /// A card that leaves takes the keyboard's place on it back to the field.
    @Test func focusOnAGoneCardReturnsToTheField() throws {
        let session = SessionModel()
        session.beginPrompt(mode: .read, summary: PopoverFixtures.summary(), chips: [], skillNames: [], insertAvailable: false)
        session.beginActConversation(sentPrompt: "x", connections: ["claude.ai Linear"])
        session.enqueueActCard(try Self.card("q1", "t1"))
        session.focus = .actButton(.approve)
        session.actCallEnded(id: "t1", .notSent(.declined))
        #expect(session.focus == .field)
    }
}
