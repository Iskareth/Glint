//  ClaudeActLearn.swift — what act mode remembers about each Claude Code
//  version, and what one act's start-up adapted to (the owner's rule of
//  2026-11-26; the resilience design's CA-1, CA-2, CA-4, CA-6, CA-8, CA-9 and
//  CA-15, and the owner's R8 of 2026-11-27,
//  docs/handoff/research/2026-11-26-cli-resilience/).
//
//  Act mode's counterpart of read mode's `ClaudeLearn`, kept apart from it: an
//  act process runs another recipe (no `--safe-mode`, the user's claude.ai
//  connectors, a permission host), so what its one free respawn could or could
//  not remove says nothing about read mode's, and the other way round.
//
//  WHAT IS REMEMBERED, per Claude Code version, in Glint's own defaults:
//    - the built-in tools no server owns that the one free respawn removed
//      (`ListMcpResourcesTool`, a tool a newer CLI adds), so the next act on
//      that version starts with them switched off and spends no respawn —
//      built-ins only, by read mode's strict name rule: servers and their
//      tools are the account's, not the version's, and each discovery
//      refreshes them;
//    - the names that respawn could not remove (§5.1 d), so the next act on
//      that version refuses at once instead of spending its respawn again;
//    - `clearNotLocal`, when the version's `/clear` was refused or answered by
//      the model (CA-2), so a later act on it is ended at its pre-flight
//      `init`, before the model can answer again;
//    - the version an act last completed on (R8): the one whose stops keep
//      their own words. On any other a setup refusal reads as Claude Code
//      having changed (`ActStopWords`).
//  Every value read back passes the same rule again, and only ever switches
//  something off or refuses (§5.1 b, c).

import Foundation
import GlintCore

// MARK: - The rule on names

public enum ClaudeActLearn {
    /// A built-in tool act mode remembers switching off: read mode's strict
    /// rule (`ClaudeLearn.isBuiltInToolName` — letters and digits only, so
    /// never `mcp__`, a glob, a specifier or a flag), and never one act mode
    /// accepts as it is (`ActInvariant.acceptedBuiltIns`).
    public static func isRememberedTool(_ name: String) -> Bool {
        ClaudeLearn.isBuiltInToolName(name) && !ActInvariant.acceptedBuiltIns.contains(name)
    }

    /// A name that may be marked unremovable: a remembered built-in, a
    /// server's tool by S8's rule, or a server's display name — which only
    /// ever makes an act refuse sooner, and is never written into argv from
    /// here.
    public static func isUnremovableName(_ name: String) -> Bool {
        isRememberedTool(name) || (ActNames.isToolName(name) && ActNames.isSafeToolName(name)) || isServerName(name)
    }

    /// A server's display name as kept: 1 to 256 Unicode scalars, no control
    /// character, no line break.
    static func isServerName(_ name: String) -> Bool {
        let scalars = name.unicodeScalars
        guard (1 ... 256).contains(scalars.count) else { return false }
        return !scalars.contains { $0.properties.generalCategory == .control || $0 == "\u{2028}" || $0 == "\u{2029}" }
    }
}

/// What a version showed that changes how act mode runs it — never what is
/// checked.
public struct ClaudeActMarks: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// Its `/clear` was refused or answered by the model (CA-2): a later
    /// act-recipe spawn on it is ended at its pre-flight `init`.
    public static let clearNotLocal = ClaudeActMarks(rawValue: 1 << 0)

    static let words: [(ClaudeActMarks, String)] = [(.clearNotLocal, "clearNotLocal")]

    var storedWords: [String] { Self.words.filter { contains($0.0) }.map(\.1) }

    init(storedWords: [String]) {
        var marks = ClaudeActMarks()
        for (mark, word) in Self.words where storedWords.contains(word) { marks.insert(mark) }
        self = marks
    }
}

/// What act mode learned about one Claude Code version. Names and words only
/// — facts about a CLI and the names of what it would not switch off, never a
/// prompt, a selection or a result.
public struct ClaudeActLearned: Sendable, Equatable {
    /// Built-in tools the one free respawn removed, sorted, unique.
    public let tools: [String]
    /// Names the one free respawn could not remove (§5.1 d), sorted, unique.
    public let unremovable: [String]
    public let marks: ClaudeActMarks

    public init(tools: [String] = [], unremovable: [String] = [], marks: ClaudeActMarks = []) {
        self.tools = Array(Set(tools)).sorted()
        self.unremovable = Array(Set(unremovable)).sorted()
        self.marks = marks
    }

    public static let none = ClaudeActLearned()

    /// Only what the rule allows: a value read back is checked as strictly
    /// as one read off the wire.
    public func validated() -> ClaudeActLearned {
        ClaudeActLearned(tools: tools.filter(ClaudeActLearn.isRememberedTool),
                         unremovable: unremovable.filter(ClaudeActLearn.isUnremovableName), marks: marks)
    }

    public func union(_ other: ClaudeActLearned) -> ClaudeActLearned {
        ClaudeActLearned(tools: tools + other.tools, unremovable: unremovable + other.unremovable,
                         marks: marks.union(other.marks))
    }
}

// MARK: - What one start-up adapted to

/// What one act operation's start-up met and went on with — for the log and
/// the Claude Code watch's amber, never a reason to refuse. Schema words and
/// counts only: a built-in tool's name is the CLI's own; a server's or its
/// tools' names are the user's, and only counted.
public struct ActAdaptation: Sendable, Equatable {
    /// The version the first `init` named.
    public var cliVersion: String?
    /// Capabilities the act recipe was measured with that this `init` does
    /// not advertise (CA-1, O3): reported, never refused.
    public var missingCapabilities: [String] = []
    /// The `init` reported the model in a form Glint does not read (CA-4).
    public var modelUnread = false
    /// Built-ins accepted as they are (CA-9, O7): `EndConversation`.
    public var acceptedBuiltIns: [String] = []
    /// Connector entries whose status is a word Glint does not know, read as
    /// `pending` (CA-6).
    public var unknownStatuses = 0
    /// Built-in tools the one free respawn removed, or that a spawn turned
    /// off because an earlier act on this version had to (CA-8).
    public var rememberedTools: [String] = []
    /// Tools that joined a conversation's scope after its pre-flight (CA-15).
    public var lateTools = 0

    public init() {}

    /// Whether Glint went on past anything it was not measured with.
    public var adapted: Bool {
        !missingCapabilities.isEmpty || modelUnread || !acceptedBuiltIns.isEmpty || unknownStatuses > 0
            || !rememberedTools.isEmpty || lateTools > 0
    }
}

// MARK: - The store

/// Where what act mode learned is kept: Glint's own state, never the user's
/// `~/.claude`.
public protocol ClaudeActLearnStore: Sendable {
    /// What was learned for `version`, each name checked again.
    func learned(forCLIVersion version: String) -> ClaudeActLearned
    /// Every remembered built-in tool, of any version, checked again: what an
    /// act-recipe spawn's `--disallowedTools` carries from the start, since a
    /// spawn does not know its version until its `init` names it. A deny rule
    /// naming a tool the CLI does not have matches nothing (**INFERRED**, as
    /// read mode's, ENGINES §4.12).
    func allLearnedTools() -> [String]
    /// Remembers `learned` for `version`, beside what it already had: only
    /// ever added to.
    func record(_ learned: ClaudeActLearned, forCLIVersion version: String)
    /// The version an act last completed on (R8): it picks a stop's words.
    func lastCompleted() -> String?
    func recordCompleted(cliVersion version: String)
}

/// The default store: it forgets with the process.
public final class InMemoryClaudeActLearnStore: ClaudeActLearnStore, @unchecked Sendable {
    private let lock = NSLock()
    private var byVersion: [String: ClaudeActLearned] = [:]
    private var completed: String?

    public init() {}

    public func learned(forCLIVersion version: String) -> ClaudeActLearned {
        lock.withLock { byVersion[version] ?? .none }.validated()
    }

    public func allLearnedTools() -> [String] {
        lock.withLock { byVersion.values.reduce(ClaudeActLearned.none) { $0.union($1) } }.validated().tools
    }

    public func record(_ learned: ClaudeActLearned, forCLIVersion version: String) {
        let valid = learned.validated()
        guard EnginePause.isCLIVersion(version), valid != .none else { return }
        lock.withLock { byVersion[version] = (byVersion[version] ?? .none).union(valid) }
    }

    public func lastCompleted() -> String? { lock.withLock { completed } }

    public func recordCompleted(cliVersion version: String) {
        guard EnginePause.isCLIVersion(version) else { return }
        lock.withLock { completed = version }
    }
}

/// The store the App keeps across launches: `engines.claude.actLearned`
/// (`GlintPreferenceKey.claudeActLearned` [Core]) — `["versions": [CLI
/// version: ["tools": [name], "unremovable": [name], "marks": [word]]],
/// "lastCompleted": version]`. Every value read back passes the rule again.
public final class UserDefaultsClaudeActLearnStore: ClaudeActLearnStore, @unchecked Sendable {
    // `@unchecked`: `UserDefaults` is documented as thread-safe but is not
    // annotated `Sendable`; the lock makes each read-modify-write one step
    // for this instance.
    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static let key = GlintPreferenceKey.claudeActLearned.rawValue

    private func raw() -> [String: Any] {
        defaults.dictionary(forKey: Self.key) ?? [:]
    }

    private func stored() -> [String: ClaudeActLearned] {
        guard let versions = raw()["versions"] as? [String: Any] else { return [:] }
        var stored: [String: ClaudeActLearned] = [:]
        for (version, value) in versions where EnginePause.isCLIVersion(version) {
            guard let entry = value as? [String: Any] else { continue }
            stored[version] = ClaudeActLearned(tools: entry["tools"] as? [String] ?? [],
                                               unremovable: entry["unremovable"] as? [String] ?? [],
                                               marks: ClaudeActMarks(storedWords: entry["marks"] as? [String] ?? []))
                .validated()
        }
        return stored
    }

    private func write(versions: [String: ClaudeActLearned]? = nil, completed: String? = nil) {
        var next = raw().filter { ["versions", "lastCompleted"].contains($0.key) }
        if let versions {
            var plist: [String: Any] = [:]
            for (key, value) in versions {
                plist[key] = ["tools": value.tools, "unremovable": value.unremovable, "marks": value.marks.storedWords]
            }
            next["versions"] = plist
        }
        if let completed { next["lastCompleted"] = completed }
        defaults.set(next, forKey: Self.key)
    }

    public func learned(forCLIVersion version: String) -> ClaudeActLearned {
        lock.withLock { stored()[version] ?? .none }
    }

    public func allLearnedTools() -> [String] {
        lock.withLock { stored().values.reduce(ClaudeActLearned.none) { $0.union($1) }.tools }
    }

    public func record(_ learned: ClaudeActLearned, forCLIVersion version: String) {
        let valid = learned.validated()
        guard EnginePause.isCLIVersion(version), valid != .none else { return }
        lock.withLock {
            var all = stored()
            all[version] = (all[version] ?? .none).union(valid)
            write(versions: all)
        }
    }

    public func lastCompleted() -> String? {
        lock.withLock { (raw()["lastCompleted"] as? String).flatMap { EnginePause.isCLIVersion($0) ? $0 : nil } }
    }

    public func recordCompleted(cliVersion version: String) {
        guard EnginePause.isCLIVersion(version) else { return }
        lock.withLock {
            guard raw()["lastCompleted"] as? String != version else { return }
            write(completed: version)
        }
    }
}
