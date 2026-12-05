//  CodexLearn.swift — what Glint switches off on a Codex it has not seen,
//  and what it never switches off (the owner's rule of 2026-11-26: O1 and
//  O2 a–d in docs/handoff/research/2026-11-26-cli-resilience/; the design's
//  XR-2 to XR-6, XA-1, §5.1 and §5.2).
//
//  A Codex update turns new flags and bundled skills on by default (0.172.0
//  turned on 29 flags and one skill Glint's 0.155.1 lists did not know:
//  OWNER-CHECKS 702). Glint does not loosen its check for them. It switches
//  them off with Codex's own switch — `[features] <name> = false`, a
//  `[[skills.config]]` entry — in its own `config.toml`, learned per Codex
//  version from what the server reports about itself before any user text,
//  restarts once, and runs the **same** check again, which must pass with
//  every switched-off flag reported off (`CodexPreflight.featureCheck`,
//  `CodexEngine.startThread`).
//
//  WHAT IS NEVER SWITCHED OFF. A flag on the reviewed keep-at-default list,
//  or one whose name holds a protection word, may be a protection: switching
//  it off could remove an approval step, say. It is left at Codex's default,
//  allowed, and reported (`FeatureCheck.keptAtDefault`), so the owner sorts it
//  into a list in the next build. This guesses from a name only in the
//  direction of not switching something off; read mode's other layers still
//  hold "no tool" (the read-only sandbox, every approval refused, the
//  tripwires). In an act, names holding mcp, app, connector, tool_call or
//  oauth stay at default too, as do the two flags an act turns on.
//
//  WHAT A NAME MUST BE. Only a name the CLI reported, passing a strict
//  character check — `[a-z0-9_]{1,64}` for a flag, `[a-z0-9-]{1,64}` for a
//  skill — is ever written, as a bare TOML key set to `false` or as a basic
//  string, so nothing learned can add a table, a key or a value. A value read
//  back from the store is checked as strictly as one read off the wire, and
//  only ever switches something off.

import Foundation
import GlintCore

public enum CodexLearn {
    /// Read mode, or an act (XA-1: the read rule plus the act-only words).
    public enum Profile: Sendable, Equatable {
        case read, act
    }

    /// The reviewed keep-at-default list (O2 b): on by default in 0.172.0,
    /// with doc lines that describe a protection or a fallback the user's
    /// network may need (`Tools/fixtures/codex-features/0.172.0.json`).
    public static let keptAtDefault: Set<String> = [
        "write_stdin_approval", "untrusted_as_tool_output", "system_proxy_fallback", "reasoning_effort_override",
        "guardian_include_additional_context", "guardian_reuse_parent_compaction",
    ]

    /// A name holding any of these is never switched off (O2 b).
    public static let protectionWords = [
        "approval", "approve", "review", "guardian", "untrusted", "trust", "sandbox", "policy", "permission",
        "elicitation", "secure", "safe", "restrict", "deny", "confirm", "protect", "guard",
    ]

    /// In an act, a name holding any of these is never switched off either
    /// (O2 d): the act's own surface is MCP apps reached through connectors.
    public static let actOnlyWords = ["mcp", "app", "connector", "tool_call", "oauth"]

    /// The flags an act turns on (`apps`) or may turn on
    /// (`tool_call_mcp_elicitation`); an act never learns them off (XA-1).
    public static let actEnabledFeatures: Set<String> = ["apps", "tool_call_mcp_elicitation"]

    /// The longest name Glint writes.
    public static let maxNameLength = 64

    // MARK: - Names

    /// A flag's name: one to 64 of `a`–`z`, `0`–`9` and `_`. A bare TOML key.
    public static func isFeatureName(_ name: String) -> Bool {
        isName(name, extra: "_")
    }

    /// A bundled skill's name: one to 64 of `a`–`z`, `0`–`9` and `-`, not
    /// starting with `-`. Written inside a TOML basic string.
    public static func isSkillName(_ name: String) -> Bool {
        isName(name, extra: "-") && name.first != "-"
    }

    private static func isName(_ name: String, extra: Unicode.Scalar) -> Bool {
        let scalars = name.unicodeScalars
        guard !scalars.isEmpty, scalars.count <= maxNameLength else { return false }
        return scalars.allSatisfy { ("a" ... "z").contains($0) || ("0" ... "9").contains($0) || $0 == extra }
    }

    // MARK: - The rule

    /// Whether `name`, enabled and off the allow-list, is left at Codex's
    /// default and allowed instead of switched off (O2 b, d).
    public static func keepsAtDefault(_ name: String, profile: Profile) -> Bool {
        if keptAtDefault.contains(name) { return true }
        if protectionWords.contains(where: { name.contains($0) }) { return true }
        if profile == .act {
            if actEnabledFeatures.contains(name) { return true }
            if actOnlyWords.contains(where: { name.contains($0) }) { return true }
        }
        return false
    }

    /// Whether `name` may be written as `name = false`, whether it came off
    /// the wire or out of the store: a flag's name, never one kept at default,
    /// and none of Glint's own lists' — which it writes already, allows on,
    /// or turns on, so a learned copy could only duplicate a key or flip one.
    public static func mayLearnOff(_ name: String, profile: Profile) -> Bool {
        guard isFeatureName(name), !keepsAtDefault(name, profile: profile) else { return false }
        return !glintsOwn.contains(name)
    }

    /// Whether a bundled skill's `name` may be written as a
    /// `[[skills.config]]` entry: a skill's name, and not one of the six
    /// Glint writes already.
    public static func mayLearnSkillOff(_ name: String) -> Bool {
        isSkillName(name) && !CodexRecipe.disabledSkills.contains(name)
    }

    static let glintsOwn: Set<String> = Set(CodexRecipe.disabledFeatures + CodexRecipe.enabledFeatures)
        .union(CodexRecipe.allowedEnabledFeatures).union(CodexRecipe.removedFeaturesKnownEnabled)
}

// MARK: - What a version taught

/// The flags and bundled skills learned off for one Codex version, or for
/// all of them. Names only — facts about a CLI, never a prompt or a result
/// (PLAN §4.10).
public struct CodexLearned: Sendable, Equatable {
    /// `[features] <name> = false`, sorted and unique.
    public let features: [String]
    /// `[[skills.config]] name = "<name>" enabled = false`, sorted and unique.
    public let skills: [String]

    public init(features: [String] = [], skills: [String] = []) {
        self.features = Array(Set(features)).sorted()
        self.skills = Array(Set(skills)).sorted()
    }

    public static let none = CodexLearned()

    public var isEmpty: Bool { features.isEmpty && skills.isEmpty }

    /// Only what may be written for `profile` (`CodexLearn.mayLearnOff`,
    /// `mayLearnSkillOff`): a value read back is checked as strictly as one
    /// read off the wire.
    public func validated(profile: CodexLearn.Profile = .read) -> CodexLearned {
        CodexLearned(features: features.filter { CodexLearn.mayLearnOff($0, profile: profile) },
                     skills: skills.filter(CodexLearn.mayLearnSkillOff))
    }

    public func union(_ other: CodexLearned) -> CodexLearned {
        CodexLearned(features: features + other.features, skills: skills + other.skills)
    }
}

/// Where what was learned is kept: Glint's own state, never the user's
/// `~/.codex`. Shared by read mode and, later, the act session, which learn
/// the same facts about the same binary.
public protocol CodexLearnStore: Sendable {
    /// What was learned for `version`, each name checked again.
    func learned(forCLIVersion version: String) -> CodexLearned
    /// What every spawn writes: every version's, checked again. A spawn does
    /// not know its version until `thread/start` names it, and Codex logs
    /// and skips a `[features]` key it does not know (`Features::apply_map`,
    /// rust-v0.172.0; `FeaturesToml` takes any key, so `--strict-config` does
    /// not refuse one — **INFERRED** from the source, the owner's probe O13 2
    /// is the measurement). So a version's names reach every spawn, and a
    /// launch on a version already learned needs no restart.
    func allLearned() -> CodexLearned
    /// Every flag Glint has ever learned off, on any version — only ever added
    /// to (XR-4): one of them reported at stage `removed` is a switch that no
    /// longer switches anything, and stops ChatGPT answers.
    func everSwitchedOff() -> Set<String>
    /// Remembers `learned` for `version`, beside what it already had.
    func record(_ learned: CodexLearned, forCLIVersion version: String)

    // MARK: Since lane C's second half (2026-11-26)

    /// The comfort settings Glint stopped sending to `version` (XR-7, XR-21).
    func comforts(forCLIVersion version: String) -> CodexComforts
    /// Remembers `comforts` dropped for `version`, beside what it had: only
    /// ever added to, so a version never gets a dropped setting back.
    func record(_ comforts: CodexComforts, forCLIVersion version: String)
    /// The last version a spawn named, and the last whose checks passed.
    func versions() -> CodexVersionsSeen
    func recordSeen(cliVersion version: String)
    func recordPassing(cliVersion version: String)
    /// A turn on `version` completed: what a stop's words are picked by (R8).
    func recordCompleted(cliVersion version: String)
    /// ChatGPT answers paused for one Codex version and Glint build (XR-14),
    /// or `nil`.
    func pause() -> CodexPause?
    /// Records a pause, or lifts it with `nil`.
    func setPause(_ pause: CodexPause?)

    // MARK: Since lane X1 (2026-12-03): acting with ChatGPT's own pause (D11)

    /// Acting with ChatGPT paused for one Codex version and Glint build, or
    /// `nil`. Apart from `pause()`: a must-stop in an act never pauses
    /// ChatGPT answers, and a tool in an answer never pauses acting.
    func actPause() -> CodexActPause?
    /// Records the act's pause, or lifts it with `nil`.
    func setActPause(_ pause: CodexActPause?)
}

/// Acting with ChatGPT paused for one Codex version on one Glint build (the
/// ChatGPT act build plan's D11, XA-3): what a must-stop leaves behind — a
/// connector-less tool, an app call with no `appContext`, an approval
/// missing `Allow` or `Cancel`, an item Glint has never seen, or a
/// remembered approval in `config.toml` (`CodexActMustStop`). Nothing of the
/// user's: the reason, the version, the build and the date. The act session
/// refuses `.cliChanged` at once while it holds, before any thread or user
/// text; a different Codex version or a different Glint build lifts it.
public struct CodexActPause: Sendable, Equatable {
    public let reason: CodexActMustStop
    public let cliVersion: String
    public let glintBuild: String
    public let since: Date

    public init(reason: CodexActMustStop, cliVersion: String, glintBuild: String, since: Date) {
        self.reason = reason
        self.cliVersion = cliVersion
        self.glintBuild = glintBuild
        self.since = since
    }

    /// Whether it still holds for a Codex reporting `version` under Glint
    /// build `build` — as `CodexPause.holds`: a Codex that names no version
    /// proves no change, so the pause holds for it on the same build.
    public func holds(cliVersion version: String?, glintBuild build: String) -> Bool {
        guard build == glintBuild else { return false }
        guard let version else { return true }
        return version == cliVersion
    }
}

/// The default store: it forgets with the process, so a store-less engine
/// learns once per app run.
public final class InMemoryCodexLearnStore: CodexLearnStore, @unchecked Sendable {
    private let lock = NSLock()
    private var byVersion: [String: CodexLearned] = [:]
    private var ever: Set<String> = []

    public init() {}

    public func learned(forCLIVersion version: String) -> CodexLearned {
        lock.withLock { byVersion[version] ?? .none }.validated()
    }

    public func allLearned() -> CodexLearned {
        lock.withLock { byVersion.values.reduce(CodexLearned.none) { $0.union($1) } }.validated()
    }

    public func everSwitchedOff() -> Set<String> {
        lock.withLock { ever }
    }

    public func record(_ learned: CodexLearned, forCLIVersion version: String) {
        let valid = learned.validated()
        guard EnginePause.isCLIVersion(version), !valid.isEmpty else { return }
        lock.withLock {
            byVersion[version] = (byVersion[version] ?? .none).union(valid)
            ever.formUnion(valid.features)
        }
    }

    private var dropped: [String: CodexComforts] = [:]
    private var seen = CodexVersionsSeen()
    private var paused: CodexPause?

    public func comforts(forCLIVersion version: String) -> CodexComforts {
        lock.withLock { dropped[version] ?? [] }
    }

    public func record(_ comforts: CodexComforts, forCLIVersion version: String) {
        guard EnginePause.isCLIVersion(version), !comforts.isEmpty else { return }
        lock.withLock { dropped[version, default: []].formUnion(comforts) }
    }

    public func versions() -> CodexVersionsSeen { lock.withLock { seen } }

    public func recordSeen(cliVersion version: String) {
        guard EnginePause.isCLIVersion(version) else { return }
        lock.withLock { seen.lastSeen = version }
    }

    public func recordPassing(cliVersion version: String) {
        guard EnginePause.isCLIVersion(version) else { return }
        lock.withLock { seen.lastPassing = version }
    }

    public func recordCompleted(cliVersion version: String) {
        guard EnginePause.isCLIVersion(version) else { return }
        lock.withLock { seen.lastCompleted = version }
    }

    public func pause() -> CodexPause? { lock.withLock { paused } }

    public func setPause(_ pause: CodexPause?) {
        if let pause, !(EnginePause.isCLIVersion(pause.cliVersion) && EnginePause.isBuild(pause.glintBuild)) { return }
        lock.withLock { paused = pause }
    }

    private var actPaused: CodexActPause?

    public func actPause() -> CodexActPause? { lock.withLock { actPaused } }

    public func setActPause(_ pause: CodexActPause?) {
        if let pause, !(EnginePause.isCLIVersion(pause.cliVersion) && EnginePause.isBuild(pause.glintBuild)) { return }
        lock.withLock { actPaused = pause }
    }
}

/// The store the App keeps across launches, as Claude's built-in plugins are
/// kept (`UserDefaultsBuiltInPluginStore`): `engines.chatgpt.learned`
/// (`GlintPreferenceKey.codexLearned` [Core]) holding `[CLI version:
/// ["features": [name], "skills": [name]]]`, and `engines.chatgpt.everSwitchedOff`
/// holding `[name]`. Every value read back passes the rule again.
public final class UserDefaultsCodexLearnStore: CodexLearnStore, @unchecked Sendable {
    // `@unchecked`: `UserDefaults` is documented as thread-safe but is not
    // annotated `Sendable`; the lock makes `record`'s read-modify-write one
    // step for this instance.
    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static let learnedKey = GlintPreferenceKey.codexLearned.rawValue
    static let everKey = GlintPreferenceKey.codexEverSwitchedOff.rawValue

    private func stored() -> [String: CodexLearned] {
        guard let raw = defaults.dictionary(forKey: Self.learnedKey) else { return [:] }
        var stored: [String: CodexLearned] = [:]
        for (version, value) in raw where EnginePause.isCLIVersion(version) {
            guard let entry = value as? [String: Any] else { continue }
            let learned = CodexLearned(features: entry["features"] as? [String] ?? [],
                                       skills: entry["skills"] as? [String] ?? [])
            stored[version] = learned.validated()
        }
        return stored
    }

    private func storedEver() -> Set<String> {
        Set((defaults.stringArray(forKey: Self.everKey) ?? []).filter(CodexLearn.isFeatureName))
    }

    public func learned(forCLIVersion version: String) -> CodexLearned {
        lock.withLock { stored()[version] ?? .none }
    }

    public func allLearned() -> CodexLearned {
        lock.withLock { stored().values.reduce(CodexLearned.none) { $0.union($1) } }
    }

    public func everSwitchedOff() -> Set<String> {
        lock.withLock { storedEver().union(stored().values.flatMap(\.features)) }
    }

    public func record(_ learned: CodexLearned, forCLIVersion version: String) {
        let valid = learned.validated()
        guard EnginePause.isCLIVersion(version), !valid.isEmpty else { return }
        lock.withLock {
            var all = stored()
            let merged = (all[version] ?? .none).union(valid)
            all[version] = merged
            var plist: [String: Any] = [:]
            for (key, value) in all {
                plist[key] = ["features": value.features, "skills": value.skills]
            }
            defaults.set(plist, forKey: Self.learnedKey)
            defaults.set(Array(storedEver().union(valid.features)).sorted(), forKey: Self.everKey)
        }
    }

    // MARK: Comforts, versions and the pause

    static let comfortsKey = GlintPreferenceKey.codexComfortsDropped.rawValue
    static let versionsKey = GlintPreferenceKey.codexVersionsSeen.rawValue
    static let pauseKey = GlintPreferenceKey.codexPause.rawValue

    private func storedComforts() -> [String: CodexComforts] {
        guard let raw = defaults.dictionary(forKey: Self.comfortsKey) else { return [:] }
        var stored: [String: CodexComforts] = [:]
        for (version, value) in raw where EnginePause.isCLIVersion(version) {
            let comforts = CodexComforts(storedWords: value as? [String] ?? [])
            if !comforts.isEmpty { stored[version] = comforts }
        }
        return stored
    }

    public func comforts(forCLIVersion version: String) -> CodexComforts {
        lock.withLock { storedComforts()[version] ?? [] }
    }

    public func record(_ comforts: CodexComforts, forCLIVersion version: String) {
        guard EnginePause.isCLIVersion(version), !comforts.isEmpty else { return }
        lock.withLock {
            var all = storedComforts()
            all[version, default: []].formUnion(comforts)
            defaults.set(all.mapValues(\.storedWords), forKey: Self.comfortsKey)
        }
    }

    public func versions() -> CodexVersionsSeen {
        lock.withLock {
            let raw = defaults.dictionary(forKey: Self.versionsKey) ?? [:]
            func version(_ key: String) -> String? {
                (raw[key] as? String).flatMap { EnginePause.isCLIVersion($0) ? $0 : nil }
            }
            return CodexVersionsSeen(lastSeen: version("lastSeen"), lastPassing: version("lastPassing"),
                                     lastCompleted: version("lastCompleted"))
        }
    }

    private func setVersion(_ version: String, as key: String) {
        guard EnginePause.isCLIVersion(version) else { return }
        lock.withLock {
            var raw = defaults.dictionary(forKey: Self.versionsKey) ?? [:]
            raw = raw.filter { Self.versionWords.contains($0.key) }
            raw[key] = version
            defaults.set(raw, forKey: Self.versionsKey)
        }
    }

    public func recordSeen(cliVersion version: String) { setVersion(version, as: "lastSeen") }

    public func recordPassing(cliVersion version: String) { setVersion(version, as: "lastPassing") }

    public func recordCompleted(cliVersion version: String) { setVersion(version, as: "lastCompleted") }

    /// The keys `engines.chatgpt.versionsSeen` holds: one version each.
    static let versionWords: Set<String> = ["lastSeen", "lastPassing", "lastCompleted"]

    /// Read back as strictly as it is written: a reason Glint names, a
    /// version, a plain build and a date — anything else is no pause at all
    /// rather than a guess, and the next tool trips it again.
    public func pause() -> CodexPause? {
        lock.withLock {
            guard let raw = defaults.dictionary(forKey: Self.pauseKey),
                  let reason = (raw["reason"] as? String).flatMap(CodexPause.Reason.init(rawValue:)),
                  let version = raw["cliVersion"] as? String, EnginePause.isCLIVersion(version),
                  let build = raw["glintBuild"] as? String, EnginePause.isBuild(build),
                  let since = raw["since"] as? Double
              else { return nil }
            return CodexPause(reason: reason, cliVersion: version, glintBuild: build,
                              since: Date(timeIntervalSince1970: since))
        }
    }

    public func setPause(_ pause: CodexPause?) {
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

    // MARK: Acting with ChatGPT's pause (D11)

    /// `engines.chatgpt.actPause` (`GlintPreferenceKey.codexActPause`
    /// [Core]): `["reason", "cliVersion", "glintBuild", "since"]`, the
    /// shape `engines.chatgpt.pause` has.
    static let actPauseKey = GlintPreferenceKey.codexActPause.rawValue

    /// Read back as strictly as `pause()`: a reason Glint names, a version, a
    /// plain build and a date — anything else is no pause at all, and the
    /// next must-stop records it again.
    public func actPause() -> CodexActPause? {
        lock.withLock {
            guard let raw = defaults.dictionary(forKey: Self.actPauseKey),
                  let reason = (raw["reason"] as? String).flatMap(CodexActMustStop.init(rawValue:)),
                  let version = raw["cliVersion"] as? String, EnginePause.isCLIVersion(version),
                  let build = raw["glintBuild"] as? String, EnginePause.isBuild(build),
                  let since = raw["since"] as? Double
            else { return nil }
            return CodexActPause(reason: reason, cliVersion: version, glintBuild: build,
                                 since: Date(timeIntervalSince1970: since))
        }
    }

    public func setActPause(_ pause: CodexActPause?) {
        lock.withLock {
            guard let pause else {
                defaults.removeObject(forKey: Self.actPauseKey)
                return
            }
            guard EnginePause.isCLIVersion(pause.cliVersion), EnginePause.isBuild(pause.glintBuild) else { return }
            defaults.set(["reason": pause.reason.rawValue, "cliVersion": pause.cliVersion,
                          "glintBuild": pause.glintBuild, "since": pause.since.timeIntervalSince1970],
                         forKey: Self.actPauseKey)
        }
    }
}

// MARK: - What Glint did about a Codex

/// What Glint did about the Codex a passing thread ran on: what is switched
/// off for that version, what was left at Codex's default, what was allowed by
/// its stage, and whether a learn's restart came first. Schema words only —
/// the log's line and a value the coming Codex watch reads ("Glint adapted").
public struct CodexAdaptation: Sendable, Equatable {
    public let cliVersion: String?
    /// Learned off for this version, on this launch or an earlier one.
    public let learnedOff: CodexLearned
    /// Enabled, off the allow-list, never switched off (O2 b, d).
    public let keptAtDefault: [String]
    /// Enabled at stage `removed` and not among those 0.155.1 reported:
    /// allowed by the stage alone (XR-3).
    public let removedByStage: [String]
    /// The thread is on the process a learn restarted.
    public let restarted: Bool
    /// Switched off on an earlier Codex, and not reported by this one at all
    /// (R5): a fact for the watch's amber read, never a stop.
    public var goneSinceLearned: [String] = []

    /// Nothing to tell: the version needed nothing of the rule.
    public var isQuiet: Bool {
        learnedOff.isEmpty && keptAtDefault.isEmpty && removedByStage.isEmpty && goneSinceLearned.isEmpty
    }
}

/// The one restart a learn earns: the process that taught Glint something has
/// been ended, unused, and a new one is spawned with it switched off. Never
/// leaves the engine.
struct CodexLearnRestart: Error {
    let version: String
}

/// A process that ended before it answered `initialize`: at start-up, which
/// `--strict-config` refusing a flag or a key does (XR-7) — and so does a
/// binary killed at exec, one built for a newer macOS or a broken shim. What
/// tells them apart is whether its stderr named one of Glint's own words
/// (`CodexRecipe.startupErrorWords`). Never leaves the engine.
struct CodexStartupDeath: Error {
    /// What a start-up death leads to.
    enum Verdict: Equatable, Sendable {
        /// It named the flag, or a key Glint wrote, under `--strict-config`:
        /// spawned once without it, and every live check decides.
        case withoutStrictConfig
        /// It named one of Glint's words without the flag: this Codex
        /// refuses what Glint asks of it even leniently — the changed words.
        case codexChanged
        /// It named nothing of Glint's: a death like any other, "Codex
        /// stopped during its start-up check", with no second spawn, no
        /// refusal and nothing recorded for the version.
        case stopped
    }

    /// The rule, as a value. Only a death attributed to Glint's own words
    /// changes how Codex is spawned; any other is the stop it always was.
    static func verdict(strictConfig: Bool, named: Set<String>) -> Verdict {
        guard !named.isEmpty else { return .stopped }
        return strictConfig ? .withoutStrictConfig : .codexChanged
    }
}
