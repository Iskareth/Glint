//  Voice.swift — one of the user's skills, as the system prompt carries it
//  (PLAN §3.5). Replaces M4's `PromptBuilder.Voice`; M5 called it a voice,
//  and since M9 (the owner, 2026-10-21) it is a skill — the type keeps its
//  M5 name, and `Skill` / `SkillID` are what M9's code says.
//
//  A skill is a Markdown file the user wrote or imported from a skill folder
//  (lane B parses it). What reaches the engine is its name and its guide,
//  inside a `<skill>` frame the guide cannot close (THREAT-MODEL T15). Its
//  `description` from the file is shown in Glint's own UI and never sent.
//
//  The initialiser is internal on purpose: only GlintCore code — the voice
//  file's parser — makes a `Voice`, so every voice that reaches
//  `PromptBuilder` has been through the parser's checks (the cap, hidden
//  characters, a non-empty body). That pins T15 at the type level: App and
//  the UI can pass a voice along, never invent one.

import Foundation

/// A voice's file name without `.md`: `[a-z0-9-]{1,64}`. Validated on every
/// way in, decoding included, so an id is always safe as a file name.
public struct VoiceID: Sendable, Hashable, Codable, CustomStringConvertible {
    public let rawValue: String

    public init?(_ raw: String) {
        guard Self.isValid(raw) else { return nil }
        rawValue = raw
    }

    static func isValid(_ raw: String) -> Bool {
        let scalars = raw.unicodeScalars
        guard (1 ... 64).contains(scalars.count) else { return false }
        return scalars.allSatisfy { scalar in
            ("a" ... "z").contains(scalar) || ("0" ... "9").contains(scalar) || scalar == "-"
        }
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = try container.decode(String.self)
        guard Self.isValid(raw) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a voice id: [a-z0-9-]{1,64}")
        }
        rawValue = raw
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public var description: String { rawValue }
}

/// One voice, as the parser accepted it.
public struct Voice: Sendable, Equatable, Identifiable {
    public let id: VoiceID
    /// One line, shown in the voice list and sent as the `<voice name>`
    /// attribute.
    public let name: String
    /// The file's `description`. **UI only, never sent** — it is how a skill
    /// says what it is for, not how to write.
    public let summary: String
    /// The body of the file: what the model is asked to follow. Within
    /// `VoiceLimits.maxGuideScalars`, refused over it, never cut.
    public let guide: String
    /// The file asked for tools (`allowed-tools`). Glint never grants any; the
    /// importer shows the marker so the user knows the skill expected them.
    public let asksForTools: Bool

    init(id: VoiceID, name: String, summary: String, guide: String, asksForTools: Bool) {
        self.id = id
        self.name = name
        self.summary = summary
        self.guide = guide
        self.asksForTools = asksForTools
    }
}

/// A skill, as M9 names it (PLAN §3.5, the owner's decision of 2026-10-21:
/// Skills replace Voice). A skill **is** M5's voice — the same file, parser,
/// checks and internal initialiser (T15) — so the type keeps its M5 name and
/// this alias is what the turn types and M9's code say.
public typealias Skill = Voice

/// A skill's id, as M9 names it: the file name without `.md`.
public typealias SkillID = VoiceID

/// The bounds a skill file is held to — the owner's of 2026-10-23 (PLAN
/// §3.5) for one guide and for the skills on together, Claude Code's own for
/// the description. A file over any of them is refused, never cut; so is a
/// set of skills over the total (`SkillBudget`).
public enum VoiceLimits {
    /// One skill's guide, counted by `guideLength`: 20,000 scalars, about
    /// 5,000 tokens — Anthropic's guidance for a skill's body. M5's 8,000
    /// refused 7 of the 15 skills on the dev Mac (ENGINES, 2026-10-08).
    public static let maxGuideScalars = 20_000
    /// The skills that are on, together, counted the same way: what one
    /// first turn's system prompt may carry of them (`SkillBudget`).
    public static let maxEnabledScalars = 30_000
    public static let maxNameCharacters = 64
    /// A skill's description, as Claude Code caps it. Shown, never sent.
    public static let maxSummaryCharacters = 1_536
    /// The read cap on the file itself: 128 KB, so a guide at the cap
    /// written in four-byte scalars — 80 KB — fits with its frontmatter.
    public static let maxFileBytes = 131_072

    /// The guide's length in Unicode scalars — **the one count** the parser
    /// and the editor's live counter both use, so the counter can never say
    /// a guide fits that the parser then refuses. A scalar count is stable
    /// across Unicode versions where a grapheme count is not; the cost is
    /// that an emoji built from several scalars counts as several (a family
    /// of four counts 7).
    public static func guideLength(_ guide: String) -> Int {
        guide.unicodeScalars.count
    }
}
