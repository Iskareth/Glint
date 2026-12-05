//  ClaudeBuiltInPlugins.swift — the plugins `claude` loads on its own, and
//  how a spawn turns them off (ENGINES §3.3, §3.4, §4f).
//
//  MEASURED 2026-11-16 on the owner's Mac, Claude Code 2.1.323, with free
//  probes that sent `/clear` alone (ENGINES §4f): the CLI now loads three
//  **built-in** plugins even under `--safe-mode` and `--setting-sources ""`,
//  and lists them in `init.plugins` as `{"name", "path": "builtin", "source":
//  "<name>@builtin"}`. Its `--help` says `--safe-mode` disables installed
//  plugins while "built-in tools and plugins … work normally"; `--bare` takes
//  API-key auth only; no environment variable turns them off. What does is a
//  `--settings` carrying `{"enabledPlugins": {"<source>": false, …}}`: the
//  read-only recipe's `init` then lists `plugins: []`, and the act recipe's
//  too.
//
//  THE HARD RULE STAYS AS IT IS. `plugins` must be empty on every `init`
//  (G1, the act invariant); this file only makes the CLI comply. A spawn turns
//  off the three measured sources and every one learned since. When an `init`
//  still lists plugins it is refused, as before, before any user text; if
//  **every** listed plugin is a built-in that passes `isBuiltInSource`, its
//  sources are remembered for that CLI version (`BuiltInPluginStore`) and the
//  spawn is tried **once** more with them off. That respawn's `init` must list
//  none, or it is refused for good. A plugin that is not a built-in is never
//  learned. A learned source only ever goes inside the settings JSON, as a key
//  set to `false` — never an argv element of its own — so the most a forged
//  one could do is turn a plugin off.

import Foundation
import GlintCore

public enum ClaudeBuiltInPlugins {
    /// The built-ins 2.1.323 loaded under the read-only recipe on 2026-11-16
    /// (ENGINES §4f), each turned off by every spawn.
    public static let measured: [String] = [
        "cc-plugin-agents-md@builtin",
        "cc-plugin-privacy@builtin",
        "cc-plugin-plugin-authoring@builtin",
    ]

    /// The suffix every built-in's `source` carries.
    static let suffix = "@builtin"

    /// The longest name before `@builtin` Glint accepts.
    static let maxNameLength = 64

    /// A built-in's `source`, by a strict character check: one or more
    /// hyphen-joined runs of lowercase ASCII letters and digits, at most
    /// `maxNameLength` of them, then `@builtin` — `cc-plugin-agents-md@builtin`.
    /// Nothing that could be read as a flag, a path, a glob or JSON.
    public static func isBuiltInSource(_ source: String) -> Bool {
        guard source.hasSuffix(suffix) else { return false }
        let name = source.unicodeScalars.dropLast(suffix.unicodeScalars.count)
        guard !name.isEmpty, name.count <= maxNameLength, name.first != "-", name.last != "-" else { return false }
        var previous: Unicode.Scalar?
        for scalar in name {
            switch scalar {
            case "a" ... "z", "0" ... "9":
                break
            case "-":
                guard previous != "-" else { return false }
            default:
                return false
            }
            previous = scalar
        }
        return true
    }

    /// Whether one `init.plugins` entry is a built-in a respawn may turn off:
    /// an object whose `path` is `builtin` and whose `source` passes
    /// `isBuiltInSource` — for one listed without a `source`, the
    /// `<name>@builtin` it is tried as (`InitPlugin.reading`, CR-4).
    public static func isBuiltIn(_ plugin: InitPlugin) -> Bool {
        guard plugin.pathIsBuiltIn, let source = plugin.source else { return false }
        return isBuiltInSource(source)
    }

    /// The sources of `plugins`, sorted and unique, when there is at least
    /// one and **every** one is a built-in (`isBuiltIn`); `nil` otherwise —
    /// none listed, or any one that is not a built-in, which is never learned.
    public static func learnable(_ plugins: [InitPlugin]) -> [String]? {
        guard !plugins.isEmpty, plugins.allSatisfy(isBuiltIn) else { return nil }
        return Array(Set(plugins.compactMap(\.source))).sorted()
    }

    /// What a spawn turns off: the measured three and `learned`, each passing
    /// `isBuiltInSource` again — a value read back from `UserDefaults` is
    /// checked as strictly as one read off the wire — sorted and unique.
    public static func disabled(learned: [String]) -> [String] {
        Array(Set(measured + learned.filter(isBuiltInSource))).sorted()
    }

    /// The settings that turn `sources` off: `{"enabledPlugins": {"<source>":
    /// false, …}}` and nothing else. Every key is one `isBuiltInSource`
    /// passes; one that does not is left out.
    public static func settings(disabling sources: [String]) -> JSONValue {
        var members: [String: JSONValue] = [:]
        for source in sources where isBuiltInSource(source) {
            members[source] = false
        }
        return ["enabledPlugins": .object(members)]
    }

    /// `settings(disabling:)` as one line of compact JSON, keys sorted: what
    /// the read-only recipe passes to `--settings` as one argv element.
    public static func settingsArgument(disabling sources: [String]) -> String {
        // Encoding a map of strings to `false` cannot fail; the fallback is
        // still a valid, empty map rather than a crash.
        settings(disabling: sources).encoded() ?? #"{"enabledPlugins":{}}"#
    }
}

// MARK: - What was learned, kept per CLI version

/// The built-in plugins a CLI version was seen to load beyond the measured
/// three, kept as the thinking verdict is (ENGINES §3.3): a fact about a CLI,
/// never a prompt or a result (PLAN §4.10). Shared by the read-only engine and
/// the act session, which learn the same facts about the same binary.
public protocol BuiltInPluginStore: Sendable {
    /// What every spawn turns off beyond `ClaudeBuiltInPlugins.measured`: the
    /// sources learned on any CLI version. A spawn does not know its CLI's
    /// version until its `init` names it, so it turns off every source ever
    /// learned; one the running CLI does not have is a key it does not look
    /// up (ENGINES §4f).
    func learned() -> [String]
    /// Remembers `sources` for `version`, beside what it already had.
    func record(_ sources: [String], forCLIVersion version: String)
}

/// The default store: it forgets with the process, so a store-less engine
/// learns once per app run.
public final class InMemoryBuiltInPluginStore: BuiltInPluginStore, @unchecked Sendable {
    private let lock = NSLock()
    private var byVersion: [String: Set<String>] = [:]

    public init() {}

    public func learned() -> [String] {
        lock.withLock { Array(byVersion.values.reduce(into: Set<String>()) { $0.formUnion($1) }).sorted() }
    }

    public func record(_ sources: [String], forCLIVersion version: String) {
        let valid = sources.filter(ClaudeBuiltInPlugins.isBuiltInSource)
        guard !valid.isEmpty else { return }
        lock.withLock { byVersion[version, default: []].formUnion(valid) }
    }

    /// What was recorded for `version`; the tests read it.
    public func sources(forCLIVersion version: String) -> [String] {
        lock.withLock { (byVersion[version] ?? []).sorted() }
    }
}

/// The store the App keeps across launches: one `UserDefaults` key,
/// `engines.claude.builtInPlugins` (`GlintPreferenceKey.claudeBuiltInPlugins`
/// [Core]), holding `[CLI version: [source]]`. Every value read back passes
/// `ClaudeBuiltInPlugins.isBuiltInSource` before it is used.
public final class UserDefaultsBuiltInPluginStore: BuiltInPluginStore, @unchecked Sendable {
    // `@unchecked`: `UserDefaults` is documented as thread-safe but is not
    // annotated `Sendable`; the lock makes `record`'s read-modify-write one
    // step for this instance, which the App shares between its two readers.
    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static let key = GlintPreferenceKey.claudeBuiltInPlugins.rawValue

    private func stored() -> [String: [String]] {
        guard let raw = defaults.dictionary(forKey: Self.key) else { return [:] }
        var stored: [String: [String]] = [:]
        for (version, value) in raw {
            guard let sources = value as? [String] else { continue }
            stored[version] = sources.filter(ClaudeBuiltInPlugins.isBuiltInSource)
        }
        return stored
    }

    public func learned() -> [String] {
        lock.withLock { Array(Set(stored().values.joined())).sorted() }
    }

    public func record(_ sources: [String], forCLIVersion version: String) {
        let valid = sources.filter(ClaudeBuiltInPlugins.isBuiltInSource)
        guard !valid.isEmpty else { return }
        lock.withLock {
            var all = stored()
            all[version] = Array(Set((all[version] ?? []) + valid)).sorted()
            defaults.set(all, forKey: Self.key)
        }
    }

    /// What was recorded for `version`; the tests read it.
    public func sources(forCLIVersion version: String) -> [String] {
        lock.withLock { stored()[version] ?? [] }
    }
}
