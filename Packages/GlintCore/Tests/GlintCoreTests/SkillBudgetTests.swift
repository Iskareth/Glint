//  SkillBudgetTests.swift — the skills on, together (M9 lane S; the owner's
//  decision of 2026-10-23, PLAN §3.5): 20,000 scalars a skill and 30,000 for
//  the skills on, refused over either with a sentence, never cut. The budget
//  is what every way a skill can change asks — switching one on, a save, an
//  update from its source, the migration and the turn itself — so it is
//  tested here once, and each of those where it runs.

import Foundation
import Testing
@testable import GlintCore

private func skill(_ id: String, scalars: Int, name: String? = nil) -> Skill {
    Voice(id: VoiceID(id)!, name: name ?? id, summary: "", guide: String(repeating: "g", count: scalars),
          asksForTools: false)
}

@Test func theStandardBudgetIsTheOwners() {
    #expect(SkillBudget.standard.perSkill == 20_000)
    #expect(SkillBudget.standard.total == 30_000)
}

/// The total is inclusive: 30,000 together goes, 30,001 is refused with the
/// count — never a skill dropped or a guide cut to fit.
@Test func theTotalIsInclusiveAndRefusedOver() {
    let budget = SkillBudget.standard
    #expect(budget.refusal(for: [skill("a", scalars: 10_000), skill("b", scalars: 20_000)]) == nil)
    #expect(budget.refusal(for: [skill("a", scalars: 10_000), skill("b", scalars: 20_000), skill("c", scalars: 1)])
        == .tooLongTogether(scalars: 30_001, limit: 30_000))
    #expect(budget.refusal(for: []) == nil)
}

/// One skill over the per-skill cap is refused by name, before the total is
/// looked at — the parser refuses such a file already, so this is the turn's
/// own backstop against a skill made any other way.
@Test func oneSkillOverItsCapIsRefusedByName() {
    let budget = SkillBudget.standard
    #expect(budget.refusal(for: [skill("a", scalars: 20_000)]) == nil)
    #expect(budget.refusal(for: [skill("small", scalars: 5), skill("big", scalars: 20_001, name: "Big one")])
        == .skillTooLong(name: "Big one", scalars: 20_001, limit: 20_000))
}

/// Counted in Unicode scalars, as the parser and the editor's counter count
/// (`VoiceLimits.guideLength`): an emoji built from seven scalars is seven.
@Test func theBudgetCountsScalars() {
    let family = "👨‍👩‍👧‍👦"
    let emoji = Voice(id: VoiceID("e")!, name: "e", summary: "", guide: String(repeating: family, count: 2),
                      asksForTools: false)
    #expect(SkillBudget.length(of: [emoji, skill("a", scalars: 3)]) == 17)
    #expect(SkillBudget(perSkill: 100, total: 16).refusal(for: [emoji, skill("a", scalars: 3)])
        == .tooLongTogether(scalars: 17, limit: 16))
}

/// The same rule, from lengths: what the editor and an update ask before a
/// skill exists to be counted.
@Test func theBudgetJudgesLengthsTheSameWay() {
    let budget = SkillBudget(perSkill: 10, total: 15)
    #expect(budget.refusal(lengths: [("a", 10), ("b", 5)]) == nil)
    #expect(budget.refusal(lengths: [("a", 10), ("b", 6)]) == .tooLongTogether(scalars: 16, limit: 15))
    #expect(budget.refusal(lengths: [("a", 11)]) == .skillTooLong(name: "a", scalars: 11, limit: 10))
}

/// The turn's check (`PromptBuilder.skillsRefusal`): what a first turn's
/// system prompt would carry, judged before any request is made of it — a
/// skill changed outside Glint and read on Reload can put the skills on over
/// the total, and the turn is then refused, never sent with one dropped.
@Test func aFirstTurnOverTheBudgetIsRefusedBeforeItIsBuilt() {
    let selection = Selection(text: "Hi", range: nil, bounds: nil, isEditable: true, pid: 1,
                              bundleID: "com.apple.mail", windowTitle: nil, boundsSource: .elementFrame,
                              strategyUsed: .axSelectedText)
    var inputs = TurnInputs(mode: .edit, selection: selection, context: PromptBuilder.Context(appName: "Mail"),
                            typedPrompt: "Polish", skills: [skill("a", scalars: 20_000), skill("b", scalars: 10_000)])
    #expect(PromptBuilder.skillsRefusal(inputs) == nil)
    inputs.skills.append(skill("c", scalars: 1))
    #expect(PromptBuilder.skillsRefusal(inputs) == .tooLongTogether(scalars: 30_001, limit: 30_000))
}
