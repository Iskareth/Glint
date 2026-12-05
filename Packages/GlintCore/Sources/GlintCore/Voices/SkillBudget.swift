//  SkillBudget.swift — what the skills on may carry, together (M9 lane S;
//  the owner's decision of 2026-10-23, PLAN §3.5).
//
//  Several skills can be on at once, and every one of them is in the system
//  prompt of every first turn. So there are two caps, both counted in Unicode
//  scalars by `VoiceLimits.guideLength` — the count the parser and the
//  editor's counter share: **20,000 a skill** (the parser refuses a file
//  over it) and **30,000 for the skills on**. Over either is **refused with
//  a sentence, never cut**: a skill shortened or silently left out would send
//  something other than what the user chose and previewed (T15).
//
//  The budget is asked everywhere a skill can change: switching one on, a
//  save in the editor, an update from its source ("review to update"), the
//  migration of M5's one voice, and the turn itself (`PromptBuilder
//  .skillsRefusal`) — the last because a skill edited in another editor and
//  read on Reload can put the skills on over the total with no switch
//  pressed. Each place runs this one rule.

import Foundation

/// Why a set of skills may not go together. Carries names and counts — never
/// a guide's text.
public enum SkillBudgetRefusal: Error, Sendable, Equatable {
    /// One skill is over the per-skill cap.
    case skillTooLong(name: String, scalars: Int, limit: Int)
    /// The skills together are over the total.
    case tooLongTogether(scalars: Int, limit: Int)
}

public struct SkillBudget: Sendable, Equatable {
    /// One skill's guide, at most.
    public var perSkill: Int
    /// The skills on, together, at most.
    public var total: Int

    /// The owner's caps unless a test says otherwise: a rule that takes its
    /// budget can be shown to refuse where the standard caps make a refusal
    /// impossible (one skill alone is always under the total).
    public init(perSkill: Int = VoiceLimits.maxGuideScalars, total: Int = VoiceLimits.maxEnabledScalars) {
        self.perSkill = perSkill
        self.total = total
    }

    /// 20,000 a skill, 30,000 together.
    public static let standard = SkillBudget()

    /// A skill's length as every cap counts it.
    public static func length(of skill: Skill) -> Int {
        VoiceLimits.guideLength(skill.guide)
    }

    /// The skills' lengths, added up.
    public static func length(of skills: [Skill]) -> Int {
        skills.reduce(0) { $0 + length(of: $1) }
    }

    /// Nil when `skills` may go together; otherwise why not — a skill over
    /// its cap first, by name, then the total.
    public func refusal(for skills: [Skill]) -> SkillBudgetRefusal? {
        refusal(lengths: skills.map { ($0.name, Self.length(of: $0)) })
    }

    /// The same rule over names and lengths: what the editor and an update
    /// ask about a guide that is not yet a skill.
    public func refusal(lengths: [(name: String, scalars: Int)]) -> SkillBudgetRefusal? {
        if let long = lengths.first(where: { $0.scalars > perSkill }) {
            return .skillTooLong(name: long.name, scalars: long.scalars, limit: perSkill)
        }
        let together = lengths.reduce(0) { $0 + $1.scalars }
        guard together <= total else { return .tooLongTogether(scalars: together, limit: total) }
        return nil
    }
}
