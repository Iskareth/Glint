//  CopyConversationsTests.swift — the words of recall, pins and the history
//  (DESIGN §9.3, M5 lane C).

import Foundation
import GlintCore
import Testing
@testable import GlintUI

private typealias Words = Copy.Conversations

@Test func theContinuationSaysWhatWasLeftOut() {
    #expect(Words.continues(title: "Q3 budget", omitted: 0, shortened: false) == "Continues 'Q3 budget'")
    #expect(Words.continues(title: "Q3 budget", omitted: 2, shortened: false)
        == "Continues 'Q3 budget' · 2 earlier left out")
    #expect(Words.continues(title: "Q3 budget", omitted: 2, shortened: true)
        == "Continues 'Q3 budget' · 2 earlier left out · last turn shortened")
    #expect(Words.continues(title: "Q3 budget", omitted: 0, shortened: true)
        == "Continues 'Q3 budget' · last turn shortened")
}

@Test func theContinuationReadsAReplayPlan() throws {
    let turn = EarlierTurn(app: "Mail", mode: .ask, selection: "", asked: "q",
                           answered: String(repeating: "a", count: 50), outcome: .complete)
    let plan = try #require(ReplayBudget.plan([turn, turn, turn], title: "Q3", maxCharacters: 60))
    #expect(Words.continues(title: "Q3", plan: plan) == "Continues 'Q3' · 2 earlier left out")
    let cut = try #require(ReplayBudget.plan([turn], title: "Q3", maxCharacters: 10))
    #expect(Words.continues(title: "Q3", plan: cut) == "Continues 'Q3' · last turn shortened")
    #expect(Words.continues(title: "Q3", plan: nil) == "Continues 'Q3'")
}

@Test func theStatusesAndQuestions() {
    #expect(Words.finishing == "Finishing…")
    #expect(Words.stopped == "Stopped")
    #expect(Words.didNotFinish == "Didn't finish")
    #expect(Words.forgetQuestion(title: "Q3 budget") == "Forget 'Q3 budget'?")
    #expect(Words.newConversation == "New conversation")
    #expect(Words.newConversationLabel == "Conversation: new")
    #expect(Words.pinLabel == "Pin conversation")
    #expect(Words.forgetRecentAnswers == "Forget recent answers")
    #expect(Words.detail(app: "Mail", when: "2 min ago") == "Mail · 2 min ago")
    #expect(Words.detail(app: "", when: "2 min ago") == "2 min ago")
}

@Test func relativeTimeAtItsBoundaries() {
    let now = Date(timeIntervalSince1970: 1_791_000_000)
    let cases: [(TimeInterval, String)] = [
        (0, "just now"), (59, "just now"), (60, "1 min ago"), (3_599, "59 min ago"), (3_600, "1 h ago"),
        (86_399, "23 h ago"), (86_400, "yesterday"), (172_799, "yesterday"), (172_800, "2 days ago"),
        (29 * 86_400, "29 days ago"), (30 * 86_400, "1 month ago"), (90 * 86_400, "3 months ago"),
        (365 * 86_400, "1 year ago"), (800 * 86_400, "2 years ago"), (-30, "just now"),
    ]
    for (ago, text) in cases {
        #expect(Words.relativeTime(now - ago, now: now) == text, "\(ago) s ago")
    }
}
