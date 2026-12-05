//  ReplayBudgetTests.swift — the newest whole turns that fit, one message,
//  never over the budget (owner, 2026-10-07).

import Testing
@testable import GlintCore

private func turn(_ selection: Int, _ asked: Int, _ answered: Int, tag: String = "") -> EarlierTurn {
    EarlierTurn(app: "Mail" + tag, mode: .edit, selection: String(repeating: "s", count: selection),
                asked: String(repeating: "q", count: asked), answered: String(repeating: "a", count: answered),
                outcome: .complete)
}

@Test func theDefaultIsThirtyThousand() {
    #expect(ReplayBudget.defaultMaxCharacters == 30_000)
}

@Test func noTurnsIsNil() {
    #expect(ReplayBudget.plan([], title: "t") == nil)
}

@Test func exactlyTheBudgetIncludesEverything() throws {
    let turns = [turn(10, 5, 5, tag: "1"), turn(20, 5, 5, tag: "2"), turn(0, 10, 10, tag: "3")]
    let plan = try #require(ReplayBudget.plan(turns, title: "t", maxCharacters: 70))
    #expect(plan.turns == turns)
    #expect(plan.omitted == 0)
    #expect(plan.characters == 70)
    #expect(plan.shortened == nil)
}

@Test func oneOverTheBudgetLeavesTheOldestOut() throws {
    let turns = [turn(10, 5, 5, tag: "1"), turn(20, 5, 5, tag: "2"), turn(0, 10, 10, tag: "3")]
    let plan = try #require(ReplayBudget.plan(turns, title: "t", maxCharacters: 69))
    #expect(plan.turns == Array(turns.suffix(2)), "the newest, as a run ending with the newest")
    #expect(plan.omitted == 1)
    #expect(plan.characters == 50)
}

/// A turn that does not fit stops the run: an older, smaller one is not
/// slipped in behind it.
@Test func theRunIsContiguous() throws {
    let turns = [turn(1, 1, 1, tag: "small"), turn(50, 0, 0, tag: "big"), turn(5, 5, 5, tag: "newest")]
    let plan = try #require(ReplayBudget.plan(turns, title: "t", maxCharacters: 20))
    #expect(plan.turns.map(\.app) == ["Mailnewest"])
    #expect(plan.omitted == 2)
}

@Test func theNewestTurnAloneOverTheBudgetIsCutFromItsSelection() throws {
    let turns = [turn(5, 5, 5, tag: "old"), turn(100, 10, 10, tag: "new")]
    let plan = try #require(ReplayBudget.plan(turns, title: "t", maxCharacters: 50))
    #expect(plan.turns.count == 1, "the newest is always included")
    #expect(plan.turns.first?.app == "Mailnew")
    #expect(plan.turns.first?.selection == String(repeating: "s", count: 30), "the head of the selection")
    #expect(plan.turns.first?.answered.count == 10)
    #expect(plan.shortened == .selection)
    #expect(plan.omitted == 1)
    #expect(plan.characters == 50)
}

@Test func thenFromTheEndOfItsAnswer() throws {
    var newest = turn(30, 10, 0)
    newest.answered = String(repeating: "a", count: 40) + "THE END"
    let plan = try #require(ReplayBudget.plan([newest], title: "t", maxCharacters: 30))
    let cut = try #require(plan.turns.first)
    #expect(cut.selection.isEmpty, "a selection cut to nothing is left out")
    #expect(cut.answered == String(repeating: "a", count: 13) + "THE END", "the end of the answer is kept")
    #expect(cut.asked.count == 10)
    #expect(plan.shortened == .answer)
    #expect(plan.characters == 30)
}

/// In Ask the typed prompt is the only text, and a pasted one can be long.
@Test func newestAskedAloneOverBudgetIsCut() throws {
    let newest = turn(0, 30_001, 0)
    let plan = try #require(ReplayBudget.plan([newest], title: "t"))
    let cut = try #require(plan.turns.first)
    #expect(cut.asked.count == 30_000, "the head of what was asked")
    #expect(plan.shortened == .asked)
    #expect(plan.characters == 30_000)
    #expect(plan.characters <= ReplayBudget.defaultMaxCharacters)
}

@Test(arguments: [0, 1, 7, 29, 30, 31, 100])
func neverOverTheBudget(budget: Int) throws {
    let turns = [turn(9, 3, 4), turn(12, 1, 30), turn(40, 25, 60)]
    let plan = try #require(ReplayBudget.plan(turns, title: "t", maxCharacters: budget))
    let total = plan.turns.reduce(0) { $0 + $1.selection.count + $1.asked.count + $1.answered.count }
    #expect(total <= budget)
    #expect(total == plan.characters)
    #expect(plan.turns.count + plan.omitted == turns.count)
    #expect(!plan.turns.isEmpty)
}
