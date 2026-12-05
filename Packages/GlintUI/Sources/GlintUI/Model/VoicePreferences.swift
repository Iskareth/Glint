//  VoicePreferences.swift — which skills are on, in what order, remembered
//  (M5 lane B's one voice; M9 lane S's skills, PLAN §3.5).
//
//  Three `UserDefaults` keys, each a preference, never content — a skill's
//  text lives in its own file (`VoiceStore` [Core]):
//
//  * `skills.enabled` — the ids of the skills on, **in the user's order**,
//    the order their frames are sent in and the first of which wins. All off
//    stores `[]`; the key is never removed, because absent means "not yet
//    migrated".
//  * `voice.active` — M5's one active voice, kept byte for byte and read
//    once: the first launch with `skills.enabled` absent makes it that list's
//    first and only entry (`SkillMigration`). Nothing writes it any more.
//  * `skills.sources` — per imported skill, where its copy came from
//    (`SkillSources` [Core]): paths and a digest.
//
//  `writes` is false in simulated mode, as for `EnginePreferences`: a choice
//  made while looking at a replayed popover does not follow the owner into
//  his next live launch — the migration included, which then runs in memory
//  only.

import Foundation
import GlintCore

@MainActor
public struct VoicePreferences {
    /// M5's one voice: read for the migration, never written.
    public static let activeKey = GlintPreferenceKey.voiceActive.rawValue
    public static let enabledKey = GlintPreferenceKey.skillsEnabled.rawValue
    public static let sourcesKey = GlintPreferenceKey.skillsSources.rawValue

    private let defaults: UserDefaults
    public let writes: Bool

    public init(defaults: UserDefaults = .standard, writes: Bool) {
        self.defaults = defaults
        self.writes = writes
    }

    /// M5's stored voice id; `nil` when none is stored, or when what is
    /// stored is not an id at all.
    public var storedActive: VoiceID? {
        defaults.string(forKey: Self.activeKey).flatMap(VoiceID.init)
    }

    /// The skills on, as stored, in order; `nil` when the key is absent — not
    /// yet migrated. An entry that is not an id is dropped, and a repeated id
    /// counts once, where it first stands.
    public var storedEnabled: [VoiceID]? {
        guard let raw = defaults.object(forKey: Self.enabledKey) else { return nil }
        guard let strings = raw as? [String] else { return [] }
        var seen: Set<VoiceID> = []
        return strings.compactMap(VoiceID.init).filter { seen.insert($0).inserted }
    }

    /// Remembers the skills on, in order — `[]` for none, never removing the
    /// key.
    public func setEnabled(_ ids: [VoiceID]) {
        guard writes else { return }
        defaults.set(ids.map(\.rawValue), forKey: Self.enabledKey)
    }

    /// Where each imported skill came from.
    public var sources: [SkillID: SkillSource] {
        SkillSources.decode(defaults.object(forKey: Self.sourcesKey))
    }

    public func setSources(_ sources: [SkillID: SkillSource]) {
        guard writes else { return }
        defaults.set(SkillSources.encode(sources), forKey: Self.sourcesKey)
    }
}

/// The first launch with skills (M9): what `skills.enabled` starts as.
public enum SkillMigration {
    /// The skills on at launch, and whether that is to be written now.
    ///
    /// `skills.enabled` as stored, when it is; otherwise — once — M5's one
    /// active voice as the first and only skill on, or none. The voice is
    /// held to the budget like any skill switched on: one that the skills'
    /// caps refuse stays off, and the migration writes `[]` (with the
    /// standard caps one skill alone always fits — the parser refused any
    /// over 20,000 — so this refuses nothing today; it is the same rule, run
    /// here too). An id naming no skill the folder holds now — a file
    /// missing or broken — is carried over as M5 kept it: remembered, off
    /// until the file is fixed and read again. Every other skill starts off,
    /// so nothing new is sent without a click.
    public static func enabled(stored: [VoiceID]?, legacyActive: VoiceID?, catalog: VoiceCatalog,
                               budget: SkillBudget = .standard) -> (ids: [VoiceID], needsWrite: Bool)
    {
        if let stored { return (stored, false) }
        guard let legacyActive else { return ([], true) }
        if let voice = catalog.voice(legacyActive), budget.refusal(for: [voice]) != nil { return ([], true) }
        return ([legacyActive], true)
    }
}

/// What the skills on were before a change and are after it — what
/// `VoiceRules.catalogChanged` decides on.
public struct SkillTransition: Sendable, Equatable {
    public let previous: [Skill]
    public let now: [Skill]

    public init(previous: [Skill], now: [Skill]) {
        self.previous = previous
        self.now = now
    }
}

/// What switching a skill on or off did.
public enum SkillSwitch: Sendable, Equatable {
    case on
    case off
    /// Nothing changed: it already was so, or no skill has that id.
    case unchanged
    /// Switching it on would put the skills on over the budget; it stays off.
    case refused(SkillBudgetRefusal)
}

/// The catalogue and the skills on together, so every change to either
/// reports the skills turns carried before it and the ones they carry after —
/// computed before the change, which is the easy thing to get wrong when a
/// skill on is itself the one removed — and so every way a skill changes
/// asks the one budget (`SkillBudget`).
public struct SkillSelection: Sendable, Equatable {
    public private(set) var catalog: VoiceCatalog
    /// The ids on, in the user's order. One may name a skill the catalogue no
    /// longer has: kept, sending nothing, on again once its file is back.
    public private(set) var enabledIDs: [VoiceID]
    public let budget: SkillBudget

    public init(catalog: VoiceCatalog = .empty, enabledIDs: [VoiceID], budget: SkillBudget = .standard) {
        self.catalog = catalog
        var seen: Set<VoiceID> = []
        self.enabledIDs = enabledIDs.filter { seen.insert($0).inserted }
        self.budget = budget
    }

    /// The skills a turn carries now, in order: the ids on that the
    /// catalogue holds.
    public var enabled: [Skill] { enabledIDs.compactMap(catalog.voice) }

    /// Skills exist — or a skill on whose file no longer loads, which the
    /// skills control and list must still reach, so it can be turned off.
    public var skillsExist: Bool { !catalog.voices.isEmpty || !unloadable.isEmpty }

    public func isOn(_ id: VoiceID) -> Bool { enabledIDs.contains(id) }

    /// The skills on, together, as the budget counts them.
    public var length: Int { SkillBudget.length(of: enabled) }

    /// Why the skills on may not go together now — a skill edited in another
    /// editor and read on Reload — or nil. Nothing is dropped for it: the
    /// turn is refused until the user turns one off (`PromptBuilder
    /// .skillsRefusal`).
    public var refusal: SkillBudgetRefusal? { budget.refusal(for: enabled) }

    /// The skills on whose file is still in the folder but no longer loads —
    /// edited in another editor past a cap, say — in the order they are on.
    /// Never dropped in silence: the skills list shows each, checked, as
    /// `Can't be loaded`, to be turned off there, and a first turn is refused
    /// until it is (`SessionRules.refusal`). An id whose file is gone is not
    /// one: the file was removed.
    public var unloadable: [VoiceProblem] {
        enabledIDs.compactMap { id in catalog.problems.first { $0.fileName == id.rawValue + ".md" } }
    }

    /// The folder, read again.
    public mutating func read(_ fresh: VoiceCatalog) -> SkillTransition {
        let previous = enabled
        catalog = fresh
        return SkillTransition(previous: previous, now: enabled)
    }

    /// Switches `id` on — last in the order — or off. **On is refused** when
    /// the skills on with it would be over the budget: the sentence says so,
    /// and nothing is dropped to make room. Off is never refused, and works
    /// for a skill on whose file no longer loads too; on needs a skill that
    /// loads.
    public mutating func set(_ id: VoiceID, on: Bool) -> SkillSwitch {
        guard on else {
            guard isOn(id) else { return .unchanged }
            enabledIDs.removeAll { $0 == id }
            return .off
        }
        guard let skill = catalog.voice(id), !isOn(id) else { return .unchanged }
        if let refusal = budget.refusal(for: enabled + [skill]) { return .refused(refusal) }
        enabledIDs.append(id)
        return .on
    }

    /// Moves a skill on one place earlier (`offset` −1) or later (+1) among
    /// the skills on that the catalogue holds; returns whether it moved.
    @discardableResult
    public mutating func move(_ id: VoiceID, by offset: Int) -> Bool {
        let shown = enabled.map(\.id)
        guard let from = shown.firstIndex(of: id) else { return false }
        let to = from + offset
        guard shown.indices.contains(to), let here = enabledIDs.firstIndex(of: id),
              let there = enabledIDs.firstIndex(of: shown[to]) else { return false }
        enabledIDs.swapAt(here, there)
        return true
    }

    /// `id` was moved to the Trash and the folder read again: it is off.
    public mutating func removed(_ id: VoiceID, thenRead fresh: VoiceCatalog) -> SkillTransition {
        let previous = enabled
        enabledIDs.removeAll { $0 == id }
        catalog = fresh
        return SkillTransition(previous: previous, now: enabled)
    }

    /// Whether the editor may save a guide of `scalars` as `id` (nil: a new
    /// skill, which starts off): a skill on is held to the budget with its
    /// new guide in its old one's place; any skill to its own cap.
    public func refusalForSave(of id: VoiceID?, name: String, scalars: Int) -> SkillBudgetRefusal? {
        guard let id, isOn(id) else { return budget.refusal(lengths: [(name, scalars)]) }
        return budget.refusal(lengths: enabled.map {
            $0.id == id ? (name, scalars) : ($0.name, SkillBudget.length(of: $0))
        })
    }

    /// Whether "review to update" may write the source's new version over
    /// `id`: the same rule as a save.
    public func refusalForUpdate(of id: VoiceID, to parsed: ParsedVoice) -> SkillBudgetRefusal? {
        refusalForSave(of: id, name: parsed.name, scalars: VoiceLimits.guideLength(parsed.guide))
    }
}
