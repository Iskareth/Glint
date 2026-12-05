//  ExchangeTests.swift — the conversation as a list of exchanges (M10a's
//  seam), the rule that the keys act on the latest, and Glint's text size as
//  layout arithmetic.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintUI

@Suite("The conversation's exchanges")
@MainActor
struct ExchangeTests {
    private func session() -> SessionModel {
        let model = PopoverFixtures.model(for: .prompt)
        model.announcementSink = { _, _ in }
        return model
    }

    /// Every exchange of the popover is kept, in order; an earlier one keeps
    /// the answer it finished with, and the latest one's is the live store.
    /// Mutation: `beginStreaming` replacing the list rather than appending.
    @Test func everyExchangeIsKeptInOrder() {
        let model = session()
        #expect(model.exchanges.isEmpty)
        model.beginStreaming(sentPrompt: "Shorter")
        model.appendDelta("A short one.")
        model.finishTurn()
        model.beginStreaming(sentPrompt: "Warmer", engineNote: " · ChatGPT")
        model.appendDelta("A warm one.")
        model.finishTurn()
        #expect(model.exchanges.map(\.prompt) == ["Shorter", "Warmer"])
        #expect(model.exchanges.map(\.id) == [1, 2])
        #expect(model.exchanges[0].answer == "A short one.")
        #expect(model.exchanges[0].outcome == .complete)
        #expect(model.exchanges[1].engineNote == " · ChatGPT")
        #expect(model.result.text == "A warm one.", "the latest answer is the live store")
        #expect(model.sentPrompt == "Warmer")
    }

    /// ⏎, ⌘⏎, ⌘C, ⌘R and ⌘S act on the latest exchange, whatever is
    /// scrolled into view; focus moves act on none. Mutation: the first.
    @Test func theKeysActOnTheLatestExchange() {
        let model = session()
        model.beginStreaming(sentPrompt: "one")
        model.finishTurn()
        model.beginStreaming(sentPrompt: "two")
        model.finishTurn()
        for action in [PopoverKeyAction.primaryAction, .insert, .copy, .regenerate, .remember, .done] {
            #expect(model.exchangeActedOn(by: action)?.prompt == "two", "\(action)")
        }
        #expect(model.exchangeActedOn(by: .focusNext) == nil)
        #expect(ExchangeRules.actsOn(.copy, in: []) == nil)
    }

    /// A repeat — ⌘R, `Try again`, the other engine — takes the latest
    /// exchange's place, as it took the answer's before M10a; a repeat that
    /// never began leaves the next turn a new exchange. Mutation: a repeat
    /// appended.
    @Test func aRepeatReplacesTheLatestExchange() {
        let model = session()
        model.beginStreaming(sentPrompt: "one")
        model.finishTurn()
        model.beginStreaming(sentPrompt: "two")
        model.showError(.engine(kind: .processDied, engine: .claude, otherEngineReady: false, providerMessage: nil))
        #expect(model.exchanges.last?.outcome == .failed)
        model.repeatingLatest { model.beginStreaming(sentPrompt: "two") }
        #expect(model.exchanges.map(\.prompt) == ["one", "two"])
        #expect(model.exchanges.last?.outcome == .streaming)
        model.repeatingLatest {}
        model.finishTurn()
        model.beginStreaming(sentPrompt: "three")
        #expect(model.exchanges.map(\.prompt) == ["one", "two", "three"])
    }

    /// A new popover starts a new conversation; a recalled answer is one of
    /// its own.
    @Test func aNewPopoverStartsAfresh() {
        let model = session()
        model.beginStreaming(sentPrompt: "one")
        model.finishTurn()
        model.beginPrompt(mode: .edit, summary: nil, chips: [], skillNames: [], insertAvailable: false)
        #expect(model.exchanges.isEmpty)
        model.beginRecalledResult(answer: "Earlier.", sentPrompt: "Asked before", applicable: true)
        #expect(model.exchanges.count == 1 && model.exchanges[0].isRecalled)
    }
}

@Suite("Glint's text size, as layout")
struct TextScaleLayoutTests {
    /// 100 % is the identity, to the point, so a default session lays out as
    /// before M10a; other sizes multiply, a row rounding up so its line
    /// fits. Mutation: round a row down.
    @Test func scalingIsOneFactorAndRowsRoundUp() {
        #expect(PopoverLayout.scaled(13, by: .standard) == 13)
        #expect(PopoverLayout.scaled(22.5, by: .standard) == 22.5)
        #expect(PopoverLayout.scaled(13, by: TextScale(percent: 125)) == 16)
        #expect(PopoverLayout.scaled(13, by: TextScale(percent: 80)) == 10)
        #expect(PopoverLayout.scaledRow(22, by: TextScale(percent: 110)) == 25)
        #expect(PopoverLayout.scaledRow(20, by: TextScale(percent: 125)) == 25)
        for percent in TextScale.steps {
            let scale = TextScale(percent: percent)
            #expect(PopoverLayout.scaledRow(17, by: scale) >= 17 * CGFloat(scale.factor))
        }
        #expect(DesignContext(reduceMotion: false, opaqueChrome: false, dark: true).textScale == .standard)
    }

    /// What VoiceOver hears for a change, and at the ends.
    @Test func theSizeIsAnnounced() {
        #expect(Copy.Appearance.sizeAnnouncement(TextScale(percent: 125)) == "Text size 125 %")
        #expect(Copy.Appearance.sizeAnnouncement(.largest) == "Text size 160 %, the largest")
        #expect(Copy.Appearance.sizeAnnouncement(.smallest) == "Text size 80 %, the smallest")
    }
}
