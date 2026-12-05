//  UserDefaultsThinkingVerdictStore.swift — the thinking-setting verdict,
//  kept across launches (ENGINES §3.3).
//
//  Until ENGINES §4a L3 is measured, the first `/config thinking=false` on a
//  CLI version may cost one model turn to find out how the CLI answers it. An
//  in-memory store forgets that answer with the process, so every launch would
//  pay it again; this one keeps it per CLI version, so a version is asked
//  once. A verdict is a preference about a CLI — never a prompt or a result
//  (PLAN §4.10) — which is what `UserDefaults` is for.

import Foundation

public final class UserDefaultsThinkingVerdictStore: ThinkingVerdictStore, @unchecked Sendable {
    // `@unchecked`: `UserDefaults` is documented as thread-safe but is not
    // annotated `Sendable`; this class adds no state of its own.
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    static func key(_ version: String) -> String { "engines.claude.thinkingVerdict.\(version)" }

    public func verdict(forCLIVersion version: String) -> Bool? {
        defaults.object(forKey: Self.key(version)) as? Bool
    }

    public func record(applies: Bool, forCLIVersion version: String) {
        defaults.set(applies, forKey: Self.key(version))
    }
}
