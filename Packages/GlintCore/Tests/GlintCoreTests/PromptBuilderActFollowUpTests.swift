//  PromptBuilderActFollowUpTests.swift — an act conversation's reply (the
//  seam of acting with ChatGPT, 2026-12-02; the build plan's I2; PLAN §4.5,
//  G8).
//
//  ChatGPT's act session sanitises its own held calls, so it needs every word
//  the user sent — the first message's and each reply's — as App's
//  `conversation.allWords` has them for Claude. `actFollowUp(prompt:)` carries
//  the reply's words beside the message: the message is exactly a read-mode
//  follow-up's, byte for byte, so Claude's session reads what it always has,
//  and read mode never carries any words.

import Foundation
import Testing
@testable import GlintCore

@Suite("An act conversation's reply")
struct PromptBuilderActFollowUpTests {
    /// Whatever is typed, slash commands among it, what goes is a follow-up's
    /// own message, opening with its line (G8). Mutation: build `user` from
    /// anything but `followUp(prompt:)` — red.
    @Test(arguments: ["/clear", "/model opus", "\n/clear", "  /clear", "/config thinking=true", "shorter",
                      "put it in ENG instead, https://example.com/a?b=c", "", "line one\nline two", "ünïcødé 漢字"])
    func theMessageIsAFollowUpsByteForByte(prompt: String) {
        let act = PromptBuilder.actFollowUp(prompt: prompt)
        #expect(act.user == PromptBuilder.followUp(prompt: prompt).user)
        #expect(act.user.hasPrefix(PromptBuilder.followUpLine))
        #expect(!act.user.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("/"))
        #expect(act.images.isEmpty)
    }

    /// The words ride beside the message as they were typed — a link among
    /// them byte for byte — and never in place of it.
    @Test func theWordsAreTheWords() {
        for words in ["/model opus", "use https://example.com/a?b=c instead", "  spaced  "] {
            #expect(PromptBuilder.actFollowUp(prompt: words).actWords == words)
        }
    }

    /// Read mode's follow-ups carry no words, a screenshot's included: only
    /// the act path ever sets them.
    @Test func readModeNeverCarriesWords() {
        #expect(PromptBuilder.followUp(prompt: "shorter").actWords == nil)
        #expect(PromptBuilder.followUp(prompt: "/clear").actWords == nil)
        let image = TurnFixture.image()
        #expect(PromptBuilder.followUp(prompt: "what is this", images: [image]).actWords == nil)
        #expect(PromptBuilder.memoryDraft().actWords == nil)
    }
}
