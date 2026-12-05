//  ActBreaker.swift — acting with one engine turned off after a call Glint
//  never allowed ran (the resilience design's §5.5, CA-14 and XA-6; the
//  owner's O4 and O5 of 2026-11-26).
//
//  THE RULE. A breaker trips on evidence that a call ran that Glint never
//  allowed — on Claude, a result for a call Glint never answered with an
//  allow (`ActViolation.tripsBreaker` [Engines]). From then on acting with
//  that engine is off: across relaunches, across CLI updates, whatever the
//  CLI version — and plain answers are untouched. It lifts only on a Glint
//  build whose breaker generation for that engine is higher than the one in
//  force when it tripped. The owner raises a generation in a release where
//  he has re-checked that engine's approval path — Codex's watched source
//  files, or for Claude his own act walk. A CLI version is kept for him to
//  read and is never matched (S1-7: Claude Code ships about five versions a
//  week, so an exact list would keep acting off for good on most Macs).
//
//  THE RECORD is kept per engine in Glint's own defaults,
//  `engines.claude.actBreaker` and `engines.chatgpt.actBreaker`: the
//  generation at the trip, the CLI version, the Glint build, the date and the
//  schema word of what tripped it — nothing of the user's: no connection, no
//  tool, no value. A record Glint cannot read is rewritten as a trip at this
//  build's generation: closed, and a raised generation lifts it.
//
//  The residue (T42): one unasked act call per breaker generation (DC8).

import Foundation

public enum ActBreaker {
    // MARK: - The generations

    /// This build's breaker generation per engine. Both start at 1. Raise
    /// one — and only in a release where that engine's approval path has been
    /// re-checked — to lift a trip recorded at a lower one on every Mac.
    public static let generations: [EngineID: Int] = [.claude: 1, .chatgpt: 1]

    /// This build's generation for `engine`.
    public static func generation(_ engine: EngineID) -> Int {
        generations[engine] ?? 1
    }

    /// The highest generation a record may hold.
    public static let maxGeneration = 1_000_000

    // MARK: - A trip

    /// What tripped a breaker, as a schema word: the evidence, never a name.
    public enum Reason: String, Sendable, CaseIterable {
        /// A result came back for a call Glint never allowed (Claude: a
        /// `tool_result` that is not the CLI's own denial).
        case resultWithoutAllow
        /// A result came back for a call other than the one Glint allowed, or
        /// one Glint never saw.
        case foreignResult
        /// A result came back for a call Glint never allowed carrying a
        /// `non_execution_kind` this build has not measured (Claude, CA-13):
        /// the CLI's word for why it did not run, in a word Glint cannot read,
        /// so it may have run.
        case unknownNonExecutionKind
        /// Progress for a call Glint never answered Allow (Codex, XA-6;
        /// lane X).
        case progressWithoutAllow
        /// A call with no approval step completed: a web search, an image, a
        /// command or a file change (Codex, XA-6; lane X).
        case ranWithoutApproval
    }

    /// One engine's trip: what the owner reads, and what a raised
    /// generation lifts.
    public struct Trip: Sendable, Equatable {
        /// The breaker generation in force when it tripped.
        public let generation: Int
        /// The CLI version it tripped on, when the CLI named one — for the
        /// owner only, never matched.
        public let cliVersion: String?
        /// The Glint build it tripped on.
        public let glintBuild: String
        public let since: Date
        /// What tripped it; `nil` when a stored word is not one Glint names.
        public let reason: Reason?

        public init(generation: Int, cliVersion: String?, glintBuild: String, since: Date, reason: Reason?) {
            self.generation = generation
            self.cliVersion = cliVersion.flatMap { EnginePause.isCLIVersion($0) ? $0 : nil }
            self.glintBuild = EnginePause.isBuild(glintBuild) ? glintBuild : "unknown"
            self.since = since
            self.reason = reason
        }

        /// As kept: `["generation": n, "cliVersion": version, "glintBuild":
        /// build, "since": seconds, "reason": word]`, the version and the word
        /// left out when there is none.
        public var stored: [String: Any] {
            var raw: [String: Any] = ["generation": generation, "glintBuild": glintBuild,
                                      "since": since.timeIntervalSince1970]
            if let cliVersion { raw["cliVersion"] = cliVersion }
            if let reason { raw["reason"] = reason.rawValue }
            return raw
        }

        /// Read back: a generation from 1 to `maxGeneration`, a plain build
        /// and a date, with an optional version and word, each checked —
        /// anything else is `nil`, which the store treats as unreadable.
        public init?(stored raw: [String: Any]) {
            guard let generation = raw["generation"] as? Int, (1 ... ActBreaker.maxGeneration).contains(generation),
                  let build = raw["glintBuild"] as? String, EnginePause.isBuild(build),
                  let since = raw["since"] as? Double
            else { return nil }
            var version: String?
            if let value = raw["cliVersion"] {
                guard let text = value as? String, EnginePause.isCLIVersion(text) else { return nil }
                version = text
            }
            let reason = (raw["reason"] as? String).flatMap(Reason.init(rawValue:))
            self.init(generation: generation, cliVersion: version, glintBuild: build,
                      since: Date(timeIntervalSince1970: since), reason: reason)
        }
    }

    /// Whether `trip` still holds on a build whose generation for its
    /// engine is `generation`: it does unless that generation is higher.
    /// Never keyed to a CLI version or a Glint build.
    public static func holds(_ trip: Trip, generation: Int) -> Bool {
        generation <= trip.generation
    }
}

// MARK: - Where trips are kept

/// One record per engine. Shared by the engine's act session, which trips it,
/// and the App's `EnginePauses`, which reads it.
public protocol ActBreakerStore: Sendable {
    /// `engine`'s trip, if one is kept — lifted or not; `ActBreaker.holds`
    /// decides.
    func trip(for engine: EngineID) -> ActBreaker.Trip?
    /// Records `trip` for `engine`, over any lifted one.
    func record(_ trip: ActBreaker.Trip, for engine: EngineID)
    /// Removes `engine`'s record — only once a raised generation has lifted
    /// it.
    func remove(for engine: EngineID)
}

/// Forgets with the process: a store-less session's, and simulated mode's,
/// so a breaker tripped over a replayed act never follows the owner into a
/// live launch (D37).
public final class InMemoryActBreakerStore: ActBreakerStore, @unchecked Sendable {
    private let lock = NSLock()
    private var trips: [EngineID: ActBreaker.Trip] = [:]

    public init() {}

    public func trip(for engine: EngineID) -> ActBreaker.Trip? {
        lock.withLock { trips[engine] }
    }

    public func record(_ trip: ActBreaker.Trip, for engine: EngineID) {
        lock.withLock { trips[engine] = trip }
    }

    public func remove(for engine: EngineID) {
        _ = lock.withLock { trips.removeValue(forKey: engine) }
    }
}

/// The store the App keeps across launches: `engines.claude.actBreaker` and
/// `engines.chatgpt.actBreaker` (`GlintPreferenceKey.claudeActBreaker`,
/// `.chatgptActBreaker`).
public final class UserDefaultsActBreakerStore: ActBreakerStore, @unchecked Sendable {
    // `@unchecked`: `UserDefaults` is documented as thread-safe but is not
    // annotated `Sendable`; the lock makes a read-and-rewrite one step for
    // this instance.
    private let defaults: UserDefaults
    private let lock = NSLock()

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public static func key(_ engine: EngineID) -> String {
        switch engine {
        case .claude: GlintPreferenceKey.claudeActBreaker.rawValue
        case .chatgpt: GlintPreferenceKey.chatgptActBreaker.rawValue
        }
    }

    /// The kept trip. A value under the key that does not read back — a
    /// forged or damaged record — is rewritten as a trip at this build's
    /// generation and returned as one: acting stays off, and the next raised
    /// generation lifts it like any other.
    public func trip(for engine: EngineID) -> ActBreaker.Trip? {
        lock.withLock {
            guard let value = defaults.object(forKey: Self.key(engine)) else { return nil }
            if let raw = value as? [String: Any], let trip = ActBreaker.Trip(stored: raw) { return trip }
            let closed = ActBreaker.Trip(generation: ActBreaker.generation(engine), cliVersion: nil,
                                         glintBuild: GlintBuild.current, since: Date(), reason: nil)
            defaults.set(closed.stored, forKey: Self.key(engine))
            // As every later read will see it: the date as stored.
            return ActBreaker.Trip(stored: closed.stored) ?? closed
        }
    }

    public func record(_ trip: ActBreaker.Trip, for engine: EngineID) {
        lock.withLock { defaults.set(trip.stored, forKey: Self.key(engine)) }
    }

    public func remove(for engine: EngineID) {
        lock.withLock { defaults.removeObject(forKey: Self.key(engine)) }
    }
}
