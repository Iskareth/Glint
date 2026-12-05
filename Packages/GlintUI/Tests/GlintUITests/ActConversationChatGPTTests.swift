//  ActConversationChatGPTTests.swift — a ChatGPT act conversation's own lines
//  (acting with ChatGPT, §6 lane U): the two-line end when it read from a
//  connected app on its own (I5, sentence 10), the step for a file from the
//  Mac it never showed (T41), and its live line. `ActConversationModelTests`
//  holds Claude's, unmodified.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

@Suite("Acting with ChatGPT: the conversation")
struct ActConversationChatGPTTests {
    static let mayHaveHappened = Copy.Act.mayHaveHappened(.approvedElsewhere, label: "Linear", engine: .chatgpt)

    /// Ended on a resource read with a call out: "may have happened" first,
    /// then sentence 10, both alerts; never replaced by a later end.
    @Test func theResourceReadEndIsTwoLines() {
        var model = ActConversationModel(connections: ["Linear"], engine: .chatgpt)
        model.connected()
        model.ended(.resourceRead(Copy.Act.Conversation.resourceRead(.chatgpt),
                                  mayHaveHappened: Self.mayHaveHappened), offersReport: true)
        #expect(model.closingLines.prefix(2) == [.alert(Self.mayHaveHappened),
                                                 .alert(Copy.Act.Conversation.resourceRead(.chatgpt))])
        #expect(model.offersReport)
        model.ended(.closed)
        #expect(model.end == .resourceRead(Copy.Act.Conversation.resourceRead(.chatgpt),
                                           mayHaveHappened: Self.mayHaveHappened))
    }

    /// With nothing out, one line: sentence 10 alone.
    @Test func withNothingOutItIsOneLine() {
        var model = ActConversationModel(connections: ["Linear"], engine: .chatgpt)
        model.connected()
        model.ended(.resourceRead(Copy.Act.Conversation.resourceRead(.chatgpt), mayHaveHappened: nil))
        #expect(model.closingLines == [.alert(Copy.Act.Conversation.resourceRead(.chatgpt))])
        #expect(Copy.Act.Conversation.resourceRead(.chatgpt).hasPrefix("ChatGPT started reading"))
    }

    /// Sentence 10 is the owner's choice of 2026-12-03 (OWNER-CHECKS 756),
    /// the main draft word for word; changing it is his call.
    @Test func sentenceTenIsTheOwnersWords() {
        #expect(Copy.Act.Conversation.resourceRead(.chatgpt)
            == "ChatGPT started reading from one of your connected apps on its own, so Glint ended the action. "
            + "It may already have read something.")
    }

    /// A call that would attach a file from the Mac, turned down before any
    /// card: its own step, saying nothing was sent.
    @Test func aFileFromTheMacIsItsOwnStep() {
        var model = ActConversationModel(connections: ["Linear"], engine: .chatgpt)
        model.connected()
        model.callEnded(id: "f1", .notSent(.refused(Copy.Act.fileFromMac(.chatgpt))))
        let step = model.steps.first { $0.id == "f1" }
        #expect(step?.outcome == .notSent(.refused(Copy.Act.fileFromMac(.chatgpt))))
        #expect(step?.connection == "Linear")
        #expect(Copy.Act.fileFromMac(.chatgpt)
            == "ChatGPT tried to attach a file from your Mac, so Glint turned that step down. Nothing was sent.")
    }

    /// What's sent says what ChatGPT's own rules let it do unasked: reads by
    /// default, a write only once set to Always allow, a web read as its
    /// switch says — and nothing of Claude's rules.
    @Test func whatsSentReadsChatGPTsOwnRules() throws {
        let linear = ActConnection(name: "Linear", status: "connected", tools: ["list_teams", "save_issue"])
        let save = try #require(ActToolRef(engine: .chatgpt, connection: "Linear", tool: "save_issue"))
        #expect(save.kind == .write)
        let plain = ActToolRuleSet(engine: .chatgpt, overrides: [:], webReadsUnasked: false)
        #expect(ActConversationReach.make(connections: [linear], rules: plain)
            == ActConversationReach(looksUpUnasked: true, webLookups: .none, changesUnasked: false))
        let allowed = ActToolRuleSet(engine: .chatgpt, overrides: [save.key: .allow], webReadsUnasked: false)
        #expect(ActConversationReach.make(connections: [linear], rules: allowed)
            == ActConversationReach(looksUpUnasked: true, webLookups: .none, changesUnasked: true))
        // Claude's rules never answer for ChatGPT's tools.
        let claude = ActToolRuleSet(engine: .claude, overrides: [.claude(tool: "save_issue"): .allow],
                                    webReadsUnasked: true)
        #expect(ActConversationReach.make(connections: [linear], rules: claude)
            == ActConversationReach(looksUpUnasked: false, webLookups: .none, changesUnasked: false))
    }

    /// The live line names the engine; Claude's is as it was.
    @Test func theLiveLineNamesTheEngine() {
        var chatGPT = ActConversationModel(connections: ["Linear"], engine: .chatgpt)
        chatGPT.connected()
        #expect(chatGPT.activity == "ChatGPT is working…")
        var claude = ActConversationModel(connections: ["Linear"])
        claude.connected()
        #expect(claude.activity == Copy.Act.Conversation.working)
    }

    /// ChatGPT's sentences are Claude's through its names: ChatGPT, and Codex
    /// where the sentence names the program.
    @Test func theSentencesNameChatGPTAndCodex() {
        #expect(Copy.Act.stopped(.couldNotStart, engine: .chatgpt) == "Glint couldn't start Codex. Nothing was sent.")
        #expect(Copy.Act.stopped(.breakerTripped, engine: .chatgpt) == Copy.Resilience.breakerHolds(.chatgpt))
        #expect(Copy.Act.stopped(.fileFromMac, engine: .chatgpt) == Copy.Act.fileFromMac(.chatgpt))
        #expect(Copy.Act.mayHaveHappened(.otherCall, label: "Linear", engine: .chatgpt)
            == "This may have happened — check Linear. Codex ran a call Glint didn't approve.")
        #expect(Copy.Act.Conversation.turnError(nil, engine: .chatgpt) == "Codex ended the turn with an error.")
        #expect(Copy.Act.Conversation.maxTurns(.chatgpt) == "ChatGPT stopped after 12 steps — say how to go on.")
        #expect(Copy.Act.Conversation.maxTurns(.claude) == Copy.Act.Conversation.maxTurns)
        #expect(Copy.Context.canUse(connections: "Linear", engine: .chatgpt)
            == "ChatGPT can use: Linear (looks things up without asking; asks before changing anything)")
        var report = ActSanitiserReport()
        report.fixedLinks = ["https://example.com/a"]
        #expect(Copy.Act.sanitising(report, engine: .chatgpt)
            .contains("1 link in the fixed lines, sent as ChatGPT wrote them: https://example.com/a"))
    }
}
