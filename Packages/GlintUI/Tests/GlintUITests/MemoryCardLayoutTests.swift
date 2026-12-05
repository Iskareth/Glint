//  MemoryCardLayoutTests.swift — ⌘S's card is as tall as `PopoverLayout`
//  says (M9 lane M; DESIGN decision 220), so the panel is placed for the
//  card it shows.

import AppKit
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

@MainActor
@Test func theCardIsAsTallAsTheArithmeticSays() {
    let long = "macOS didn't let Glint write to the memory folder. The note wasn't saved — and a little more text."
    let cards: [[MemoryCardLine]] = [
        [.sentence(Copy.Memory.drafting)],
        [.sentence(long)],
        [.heading(Copy.Memory.cardTitle, detail: "Saves to Vault/Glint"), .detail("People: Ada Lovelace"),
         .warning("Holds a link: obsidian://open?vault=Work"), .warning(long)],
    ]
    for lines in cards {
        let hosting = NSHostingView(rootView: MemoryCardView(lines: lines)
            .frame(width: Tokens.Metric.contentWidth)
            .frame(height: PopoverLayout.memoryCardHeight(lines), alignment: .top))
        let rendered = hosting.fittingSize.height
        #expect(abs(rendered - PopoverLayout.memoryCardHeight(lines)) <= 1, "\(lines)")
    }
    // A long warning takes two lines, as the error row's sentence does.
    #expect(PopoverLayout.memoryCardLineHeight(.warning(long)) == 2 * Tokens.Metric.errorRowLineHeight)
    #expect(PopoverLayout.memoryCardLineHeight(.detail(long)) == Tokens.Metric.panelListRowHeight)
}

/// The popover counts the card: the same session is taller with it.
@MainActor
@Test func thePopoverCountsTheCard() {
    let without = PopoverFixtures.model(for: .result)
    let with = PopoverFixtures.model(for: .resultMemoryCard)
    let card = PopoverLayout.rows(for: with).memoryCardHeight
    #expect(card > 0)
    #expect(PopoverLayout.rows(for: without).memoryCardHeight == 0)
    let difference = PopoverLayout.height(of: PopoverLayout.rows(for: with))
        - PopoverLayout.height(of: PopoverLayout.rows(for: without))
    // M10a: below the answer the card is the latest exchange's body, which
    // stands 6 pt under the answer (`exchangeSpacing`) when it was empty.
    #expect(abs(difference - (card + Tokens.Metric.panelListPadTop + ConversationViewRules.exchangeSpacing)) <= 0.5,
            "the card's height and its gaps")
}
