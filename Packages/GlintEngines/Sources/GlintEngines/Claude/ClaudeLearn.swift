//  ClaudeLearn.swift — what read mode switches off on a Claude Code it has
//  not seen, and what it remembers about each version (the owner's rule of
//  2026-11-26; the resilience design's CR-1, CR-2, CR-4, CR-6, CR-7, CR-12b,
//  §5.1 and §5.4, docs/handoff/research/2026-11-26-cli-resilience/).
//
//  Claude's counterpart of `CodexLearn`. A Claude Code update may turn a new
//  built-in on by default — a plugin (2.1.323 loaded three) or a tool that
//  `--tools ""` leaves behind. Glint does not loosen G1 for it. It switches
//  it off with the CLI's own switch — `enabledPlugins` for a plugin
//  (`ClaudeBuiltInPlugins`), `--disallowedTools` for a tool — learned from the
//  pre-flight `/clear`'s `init`, before any user text, for that version only.
//  Then **one** respawn, whose `init` must pass G1 unchanged; it may not learn
//  again (§5.1 a). Everything learnable in one report goes in that one
//  respawn, even beside something that cannot be learned, since a plugin's
//  own server or tool may go with the plugin.
//
//  WHAT A NAME MUST BE. A tool: an ASCII letter, then letters and digits, at
//  most 64 — never `mcp__`, `*`, `(` or a leading `-` — so it can only ever
//  be an argv element after `--disallowedTools`, a deny rule naming one
//  built-in, and never a glob, a flag or a rule with a specifier. A plugin:
//  `ClaudeBuiltInPlugins.isBuiltInSource`. A value read back from the store is
//  checked as strictly as one read off the wire, and only ever switches
//  something off (§5.1 c).
//
//  A NAME THE SWITCH DOES NOT REMOVE. A name a spawn switched off and its
//  `init` still lists is marked unremovable for that version (§5.1 d): it is
//  never a reason to respawn again, so the next spawn refuses at once — no
//  ping-pong.

import Foundation
import GlintCore

public enum ClaudeLearn {
    /// The longest tool name Glint writes.
    public static let maxNameLength = 64

    /// A leftover built-in tool's name (CR-1): an ASCII letter, then ASCII
    /// letters and digits, at most 64 — `EndConversation`, `WebSearch`. Never
    /// `mcp__` (a server's tool), `*` (a glob), `(` (a rule's specifier) or a
    /// leading `-` (a flag); the character check excludes all four, and they
    /// are named again so a widened check cannot let one through.
    public static func isBuiltInToolName(_ name: String) -> Bool {
        let scalars = name.unicodeScalars
        guard let first = scalars.first, scalars.count <= maxNameLength, isLetter(first) else { return false }
        guard !name.contains("mcp__"), !name.contains("*"), !name.contains("("), !name.hasPrefix("-") else {
            return false
        }
        return scalars.allSatisfy { isLetter($0) || ("0" ... "9").contains($0) }
    }

    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar)
    }

    /// What a name may be when it is read back as unremovable: a tool's or a
    /// built-in plugin's.
    static func isLearnableName(_ name: String) -> Bool {
        isBuiltInToolName(name) || ClaudeBuiltInPlugins.isBuiltInSource(name)
    }

    // MARK: - One report (§5.1)

    /// What one `init` says about learning.
    public enum Verdict: Sendable, Equatable {
        /// It passes G1 as it is.
        case passes
        /// Something learnable is listed that this spawn did not switch off:
        /// switch these off and respawn once — even beside something that
        /// cannot be learned (a server, a plugin that is not a built-in, a
        /// name that fails the check), whose fate the respawn's own check
        /// decides.
        case learn(tools: [String], plugins: [String])
        /// Refused as it is. `unremovable`: names this spawn switched off that
        /// the `init` still lists — the switch does not remove them on this
        /// version, so they are marked and never learned again.
        case refuse(unremovable: [String])
    }

    /// The rule, as a value. `switchedOffTools` and `switchedOffPlugins` are
    /// what this spawn passed (`--disallowedTools`, `enabledPlugins`);
    /// `unremovable` what this version was marked with; `mayLearn` is true
    /// only for a spawn's pre-flight `init` naming a version, on a spawn that
    /// has not already respawned for a learn (never a turn's own `init`,
    /// never the respawn's).
    public static func judge(_ event: InitEvent, profile: EngineProfile, switchedOffTools: Set<String>,
                             switchedOffPlugins: Set<String>, unremovable: Set<String>, mayLearn: Bool) -> Verdict
    {
        guard event.invariantFailure(for: profile) != nil else { return .passes }
        // The act profile is the act invariant's alone (`InitEvent`).
        guard !profile.isCheckedByActInvariantOnly else { return .refuse(unremovable: []) }
        let tools = Set(event.tools.filter(isBuiltInToolName)).subtracting(profile.expectedTools)
        // A built-in listed with no `source` is here as the `<name>@builtin`
        // it is tried as (`InitPlugin.reading`, CR-4), so it is learned and,
        // still listed after the respawn, stuck like any other.
        let plugins = Set(event.plugins.filter(ClaudeBuiltInPlugins.isBuiltIn).compactMap(\.source))
        let stuck = tools.intersection(switchedOffTools).union(plugins.intersection(switchedOffPlugins))
        if !stuck.isEmpty { return .refuse(unremovable: stuck.sorted()) }
        let newTools = tools.subtracting(unremovable)
        let newPlugins = plugins.subtracting(unremovable)
        guard mayLearn, !(newTools.isEmpty && newPlugins.isEmpty) else { return .refuse(unremovable: []) }
        return .learn(tools: newTools.sorted(), plugins: newPlugins.sorted())
    }
}

// MARK: - What a version taught

/// What Glint learned about one Claude Code version beyond its built-in
/// plugins (`BuiltInPluginStore` keeps those, shared with the act session).
/// Names and words only — facts about a CLI, never a prompt or a result.
public struct ClaudeLearned: Sendable, Equatable {
    /// Leftover built-in tools `--disallowedTools` turns off, sorted, unique.
    public let tools: [String]
    /// Names a spawn switched off that its `init` still listed (§5.1 d).
    public let unremovable: [String]
    public let marks: ClaudeMarks

    public init(tools: [String] = [], unremovable: [String] = [], marks: ClaudeMarks = []) {
        self.tools = Array(Set(tools)).sorted()
        self.unremovable = Array(Set(unremovable)).sorted()
        self.marks = marks
    }

    public static let none = ClaudeLearned()

    /// Only what the rule allows: a value read back is checked as strictly as
    /// one read off the wire.
    public func validated() -> ClaudeLearned {
        ClaudeLearned(tools: tools.filter(ClaudeLearn.isBuiltInToolName),
                      unremovable: unremovable.filter(ClaudeLearn.isLearnableName), marks: marks)
    }

    public func union(_ other: ClaudeLearned) -> ClaudeLearned {
        ClaudeLearned(tools: tools + other.tools, unremovable: unremovable + other.unremovable,
                      marks: marks.union(other.marks))
    }
}

/// What a version showed that changes how Glint runs it — never what is
/// checked.
public struct ClaudeMarks: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// Its `/clear` was refused or answered by the model (CR-6, O6 a): Claude
    /// answers stop on that version, and a later spawn's pre-flight is ended
    /// at its `init`, before the model can answer.
    public static let clearNotLocal = ClaudeMarks(rawValue: 1 << 0)
    /// A reset's `/clear` brought no `init` (CR-7): on that version each
    /// conversation gets its own process, whose pre-flight `init` is checked
    /// before any user text.
    public static let freshProcessPerConversation = ClaudeMarks(rawValue: 1 << 1)

    static let words: [(ClaudeMarks, String)] = [
        (.clearNotLocal, "clearNotLocal"), (.freshProcessPerConversation, "freshProcessPerConversation"),
    ]

    var storedWords: [String] { Self.words.filter { contains($0.0) }.map(\.1) }

    init(storedWords: [String]) {
        var marks = ClaudeMarks()
        for (mark, word) in Self.words where storedWords.contains(word) { marks.insert(mark) }
        self = marks
    }
}

/// Flags Glint passes for comfort, not safety, and stops passing to a Claude
/// Code version that refuses them at start-up (CR-12b). Dropping one never
/// loosens a check: the same pre-flight runs, and must pass.
public struct ClaudeComforts: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// `--effort`: the model's own default takes its place.
    public static let noEffort = ClaudeComforts(rawValue: 1 << 0)
    /// `--fallback-model`: an overloaded model is an error instead.
    public static let noFallbackModel = ClaudeComforts(rawValue: 1 << 1)
    /// `--include-partial-messages`: the text arrives as whole assistant
    /// messages, which the engine already reads when no delta came.
    public static let noPartialMessages = ClaudeComforts(rawValue: 1 << 2)

    /// Each comfort, the flag it drops and the word it is stored as.
    static let table: [(comfort: ClaudeComforts, flag: String, word: String)] = [
        (.noEffort, "--effort", "noEffort"),
        (.noFallbackModel, "--fallback-model", "noFallbackModel"),
        (.noPartialMessages, "--include-partial-messages", "noPartialMessages"),
    ]

    /// The comfort a flag is, or `nil` for a flag that is not a comfort.
    static func dropping(flag: String) -> ClaudeComforts? {
        table.first { $0.flag == flag }?.comfort
    }

    var storedWords: [String] { Self.table.filter { contains($0.comfort) }.map(\.word) }

    init(storedWords: [String]) {
        var comforts = ClaudeComforts()
        for row in Self.table where storedWords.contains(row.word) { comforts.insert(row.comfort) }
        self = comforts
    }
}

/// The versions a stop's words are picked by, and the next spawn's comfort
/// flags.
public struct ClaudeVersionsSeen: Sendable, Equatable {
    /// The version the last `init` named: what the next spawn chooses its
    /// comfort flags by, before it can know its own (CR-12b).
    public var lastSeen: String?
    /// The version that last completed a turn: what a stop is compared with
    /// to pick its words (the owner's R8, 2026-11-27).
    public var lastCompleted: String?

    public init(lastSeen: String? = nil, lastCompleted: String? = nil) {
        self.lastSeen = lastSeen
        self.lastCompleted = lastCompleted
    }
}

/// Claude answers paused for one Claude Code version on one Glint build
/// (CR-16, §5.4): what a tool in a plain answer leaves behind. Nothing of the
/// user's — the reason, the version, the build and the date — stored in
/// `CodexPause`'s exact shape, so lane W's `EnginePause` reads both. It holds
/// only for that version and build; a passing respawn never lifts it, and
/// nothing in the engine ever clears it: another Claude Code version or
/// another Glint build simply finds it does not hold.
public struct ClaudePause: Sendable, Equatable {
    public enum Reason: String, Sendable, CaseIterable {
        case toolInAnswer
    }

    public let reason: Reason
    public let cliVersion: String
    public let glintBuild: String
    public let since: Date

    public init(reason: Reason, cliVersion: String, glintBuild: String, since: Date) {
        self.reason = reason
        self.cliVersion = cliVersion
        self.glintBuild = glintBuild
        self.since = since
    }

    /// Whether it holds for a Claude Code reporting `version` under Glint
    /// build `build`. One that names no version proves no change, so the
    /// pause holds for it on the same build.
    public func holds(cliVersion version: String?, glintBuild build: String) -> Bool {
        guard build == glintBuild else { return false }
        guard let version else { return true }
        return version == cliVersion
    }

    /// The key a pause is kept under for a Claude Code that named no version
    /// Glint can read — none, or one of another shape (`2.1.400 (beta)`):
    /// it passes the store's rule, no Claude Code reports it, and every
    /// `init` that names no readable version is read as `nil`, which a pause
    /// on its build holds for (the fix round's READ-4). One that names a
    /// version is another Claude Code, as for any key.
    public static let unnamedVersion = "0"

    /// What a turn on a paused Claude Code is refused with.
    public var stop: ReadModeStop {
        let which = cliVersion == Self.unnamedVersion ? "a Claude Code that named no version" : "Claude Code \(cliVersion)"
        return .paused("Claude answers are paused on \(which): it used a tool in a plain answer")
    }
}

// MARK: - A start-up that died

/// A process that ended before answering its pre-flight `/clear` (CR-12a,
/// CR-12b): judged by which of Glint's own flags its stderr named
/// (`ClaudeRecipe.startupErrorWords`), never by the death alone — a binary
/// killed at exec or built for a newer macOS dies there too, and no Glint
/// change helps them.
enum ClaudeStartupDeath {
    enum Verdict: Equatable, Sendable {
        /// It named only comfort flags: spawned once without them.
        case withoutComforts(ClaudeComforts)
        /// It named a flag Glint never drops — a safety flag, or a comfort
        /// flag on a spawn that has already dropped once: the changed words,
        /// or "how to update" on a Claude Code older than this build knows.
        case refusedFlags([String])
        /// It named nothing of Glint's: "Claude did not answer its start-up
        /// check", as before, nothing recorded.
        case stopped
    }

    /// The rule, as a value. `named` are the flags (not the quoted words).
    static func verdict(named: Set<String>, mayDrop: Bool) -> Verdict {
        guard !named.isEmpty else { return .stopped }
        var comforts = ClaudeComforts()
        for flag in named {
            guard let comfort = ClaudeComforts.dropping(flag: flag) else { return .refusedFlags(named.sorted()) }
            comforts.insert(comfort)
        }
        return mayDrop ? .withoutComforts(comforts) : .refusedFlags(named.sorted())
    }
}

// MARK: - The store

/// Where what read mode learned is kept: Glint's own state, never the user's
/// `~/.claude`.
public protocol ClaudeLearnStore: Sendable {
    /// What was learned for `version`, each name checked again.
    func learned(forCLIVersion version: String) -> ClaudeLearned
    /// Every leftover tool learned on any version, checked again: what every
    /// spawn's `--disallowedTools` carries, since a spawn does not know its
    /// version until its `init` names it. A deny rule naming a tool the CLI
    /// does not have matches nothing (**INFERRED**, as for a plugin key,
    /// ENGINES §4f).
    func allLearnedTools() -> [String]
    /// Remembers `learned` for `version`, beside what it already had: only
    /// ever added to.
    func record(_ learned: ClaudeLearned, forCLIVersion version: String)

    /// The comfort flags Glint stopped passing to `version` (CR-12b).
    func comforts(forCLIVersion version: String) -> ClaudeComforts
    func record(_ comforts: ClaudeComforts, forCLIVersion version: String)
    /// The last version an `init` named, and the last that completed a turn.
    func versions() -> ClaudeVersionsSeen
    func recordSeen(cliVersion version: String)
    func recordCompleted(cliVersion version: String)
    /// Claude answers paused for one version and build (§5.4), or `nil`.
    func pause() -> ClaudePause?
    /// Records a pause. `nil` removes it — for lane W's `EnginePause` and the
    /// tests; the engine never calls it with `nil`.
    func setPause(_ pause: ClaudePause?)
}

/// The default store: it forgets with the process, so a store-less engine
/// learns once per app run.
public final class InMemoryClaudeLearnStore: ClaudeLearnStore, @unchecked Sendable {
    private let lock = NSLock()
    private var byVersion: [String: ClaudeLearned] = [:]
    private var dropped: [String: ClaudeComforts] = [:]
    private var seen = ClaudeVersionsSeen()
    private var paused: ClaudePause?

    public init() {}

    public func learned(forCLIVersion version: String) -> ClaudeLearned {
        lock.withLock { byVersion[version] ?? .none }.validated()
    }

    public func allLearnedTools() -> [String] {
        lock.withLock { byVersion.values.reduce(ClaudeLearned.none) { $0.union($1) } }.validated().tools
    }

    public func record(_ learned: ClaudeLearned, forCLIVersion version: String) {
        let valid = learned.validated()
        guard EnginePause.isCLIVersion(version), valid != .none else { return }
        lock.withLock { byVersion[version] = (byVersion[version] ?? .none).union(valid) }
    }

    public func comforts(forCLIVersion version: String) -> ClaudeComforts {
        lock.withLock { dropped[version] ?? [] }
    }

    public func record(_ comforts: ClaudeComforts, forCLIVersion version: String) {
        guard EnginePause.isCLIVersion(version), !comforts.isEmpty else { return }
        lock.withLock { dropped[version, default: []].formUnion(comforts) }
    }

    public func versions() -> ClaudeVersionsSeen { lock.withLock { seen } }

    public func recordSeen(cliVersion version: String) {
        guard EnginePause.isCLIVersion(version) else { return }
        lock.withLock { seen.lastSeen = version }
    }

    public func recordCompleted(cliVersion version: String) {
        guard EnginePause.isCLIVersion(version) else { return }
        lock.withLock { seen.lastCompleted = version }
    }

    public func pause() -> ClaudePause? { lock.withLock { paused } }

    public func setPause(_ pause: ClaudePause?) {
        if let pause, !(EnginePause.isCLIVersion(pause.cliVersion) && EnginePause.isBuild(pause.glintBuild)) { return }
        lock.withLock { paused = pause }
    }
}

/// The store the App keeps across launches, as Codex's is kept
/// (`UserDefaultsCodexLearnStore`): `engines.claude.learned`
/// (`GlintPreferenceKey.claudeLearned` [Core]), `engines.claude.comfortsDropped`
/// (`GlintPreferenceKey.claudeComfortsDropped`), `engines.claude.versionsSeen`
/// (`GlintPreferenceKey.claudeVersionsSeen`) and `engines.claude.pause`
/// (`GlintPreferenceKey.claudePause`, `CodexPause`'s exact shape). Every value
/// read back passes the rule again.
public final class UserDefaultsClaudeLearnStore: ClaudeLearnStore, @unchecked Sendable {
    // `@unchecked`: `UserDefaults` is documented as thread-safe but is not
    // annotated `Sendable`; the lock makes each read-modify-write one step
    // for this instance.
    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static let learnedKey = GlintPreferenceKey.claudeLearned.rawValue
    static let comfortsKey = GlintPreferenceKey.claudeComfortsDropped.rawValue
    static let versionsKey = GlintPreferenceKey.claudeVersionsSeen.rawValue
    static let pauseKey = GlintPreferenceKey.claudePause.rawValue

    private func stored() -> [String: ClaudeLearned] {
        guard let raw = defaults.dictionary(forKey: Self.learnedKey) else { return [:] }
        var stored: [String: ClaudeLearned] = [:]
        for (version, value) in raw where EnginePause.isCLIVersion(version) {
            guard let entry = value as? [String: Any] else { continue }
            stored[version] = ClaudeLearned(tools: entry["tools"] as? [String] ?? [],
                                            unremovable: entry["unremovable"] as? [String] ?? [],
                                            marks: ClaudeMarks(storedWords: entry["marks"] as? [String] ?? []))
                .validated()
        }
        return stored
    }

    public func learned(forCLIVersion version: String) -> ClaudeLearned {
        lock.withLock { stored()[version] ?? .none }
    }

    public func allLearnedTools() -> [String] {
        lock.withLock { stored().values.reduce(ClaudeLearned.none) { $0.union($1) }.tools }
    }

    public func record(_ learned: ClaudeLearned, forCLIVersion version: String) {
        let valid = learned.validated()
        guard EnginePause.isCLIVersion(version), valid != .none else { return }
        lock.withLock {
            var all = stored()
            all[version] = (all[version] ?? .none).union(valid)
            var plist: [String: Any] = [:]
            for (key, value) in all {
                plist[key] = ["tools": value.tools, "unremovable": value.unremovable, "marks": value.marks.storedWords]
            }
            defaults.set(plist, forKey: Self.learnedKey)
        }
    }

    private func storedComforts() -> [String: ClaudeComforts] {
        guard let raw = defaults.dictionary(forKey: Self.comfortsKey) else { return [:] }
        var stored: [String: ClaudeComforts] = [:]
        for (version, value) in raw where EnginePause.isCLIVersion(version) {
            let comforts = ClaudeComforts(storedWords: value as? [String] ?? [])
            if !comforts.isEmpty { stored[version] = comforts }
        }
        return stored
    }

    public func comforts(forCLIVersion version: String) -> ClaudeComforts {
        lock.withLock { storedComforts()[version] ?? [] }
    }

    public func record(_ comforts: ClaudeComforts, forCLIVersion version: String) {
        guard EnginePause.isCLIVersion(version), !comforts.isEmpty else { return }
        lock.withLock {
            var all = storedComforts()
            all[version, default: []].formUnion(comforts)
            defaults.set(all.mapValues(\.storedWords), forKey: Self.comfortsKey)
        }
    }

    public func versions() -> ClaudeVersionsSeen {
        lock.withLock {
            let raw = defaults.dictionary(forKey: Self.versionsKey) ?? [:]
            func version(_ key: String) -> String? {
                (raw[key] as? String).flatMap { EnginePause.isCLIVersion($0) ? $0 : nil }
            }
            return ClaudeVersionsSeen(lastSeen: version("lastSeen"), lastCompleted: version("lastCompleted"))
        }
    }

    private func setVersion(_ version: String, as key: String) {
        guard EnginePause.isCLIVersion(version) else { return }
        lock.withLock {
            var raw = defaults.dictionary(forKey: Self.versionsKey) ?? [:]
            raw = raw.filter { ["lastSeen", "lastCompleted"].contains($0.key) }
            guard raw[key] as? String != version else { return }
            raw[key] = version
            defaults.set(raw, forKey: Self.versionsKey)
        }
    }

    public func recordSeen(cliVersion version: String) { setVersion(version, as: "lastSeen") }

    public func recordCompleted(cliVersion version: String) { setVersion(version, as: "lastCompleted") }

    /// Read back as strictly as it is written: a reason Glint names, a
    /// version, a plain build and a date — anything else is no pause at all
    /// rather than a guess, and the next tool trips it again.
    public func pause() -> ClaudePause? {
        lock.withLock {
            guard let raw = defaults.dictionary(forKey: Self.pauseKey),
                  let reason = (raw["reason"] as? String).flatMap(ClaudePause.Reason.init(rawValue:)),
                  let version = raw["cliVersion"] as? String, EnginePause.isCLIVersion(version),
                  let build = raw["glintBuild"] as? String, EnginePause.isBuild(build),
                  let since = raw["since"] as? Double
            else { return nil }
            return ClaudePause(reason: reason, cliVersion: version, glintBuild: build,
                               since: Date(timeIntervalSince1970: since))
        }
    }

    public func setPause(_ pause: ClaudePause?) {
        lock.withLock {
            guard let pause else {
                defaults.removeObject(forKey: Self.pauseKey)
                return
            }
            guard EnginePause.isCLIVersion(pause.cliVersion), EnginePause.isBuild(pause.glintBuild) else { return }
            defaults.set(["reason": pause.reason.rawValue, "cliVersion": pause.cliVersion,
                          "glintBuild": pause.glintBuild, "since": pause.since.timeIntervalSince1970],
                         forKey: Self.pauseKey)
        }
    }
}
