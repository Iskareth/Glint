//  EnginePause.swift — whether one engine's answers or acts may run, and why
//  not (the resilience design's §5.4, §5.5 and §5.8; the owner's rule of
//  2026-11-26, PLAN §3.9; `docs/handoff/research/2026-11-26-cli-resilience/`).
//
//  One value per key — (Claude | ChatGPT) × (answers | acts) — in one of three
//  states:
//
//    - **running**;
//    - **paused** (`cliChanged`, `safety` or `managed`, the CLI version, and
//      whether it is sticky). A sticky pause is what a tool in a plain answer
//      leaves (§5.4): it holds for one CLI version on one Glint build, and the
//      engine that records it keeps it (`engines.chatgpt.pause`,
//      `engines.claude.pause`). Any other pause is re-derived by every spawn's
//      checks, so a CLI update that fixes it lifts it unaided: it lives in
//      memory only;
//    - **tripped**: a breaker (§5.5, `ActBreaker`) — acting with that engine
//      is off until a Glint build raises that engine's breaker generation.
//
//  Only a trip and a sticky pause persist. NOTHING HERE ROUTES: the owner
//  declined automatic routing on 2026-11-26 (O14, O12), so a paused engine's
//  row keeps offering the other engine, and nothing moves to it by itself.
//
//  The App only runs this value (CLAUDE.md pattern 2). It decides two things
//  there: whether a popover may start an act for that engine — never while
//  tripped — and what a stop row shows (`offersReport`, the words). A pause
//  is held by the engine that knows the CLI version before anything of the
//  user's is written (ENGINES §4.11), never by the App, which cannot know it.
//
//  Versions are keys and words only, never compared to decide what runs
//  (ARCHITECTURE G11): a sticky pause holds for the one version it names.

import Foundation

/// The two things an engine does: plain answers (and rewrites), and acts.
public enum EngineMode: String, Sendable, CaseIterable {
    case answers, acts
}

/// One engine in one mode.
public struct EnginePauseKey: Sendable, Hashable {
    public let engine: EngineID
    public let mode: EngineMode

    public init(_ engine: EngineID, _ mode: EngineMode) {
        self.engine = engine
        self.mode = mode
    }
}

/// One key's state.
public enum EnginePause: Sendable, Equatable {
    case running
    case paused(kind: Kind, cliVersion: String?, sticky: Bool)
    case tripped(ActBreaker.Trip)

    /// Why an engine is paused: its CLI changed in a way this Glint does not
    /// know, a safety refusal (a tool in a plain answer among them), or an
    /// organisation's policy.
    public enum Kind: String, Sendable, CaseIterable {
        case cliChanged, safety, managed
    }

    /// Whether a popover may start a turn for this key. Only a trip says no:
    /// it is never keyed to a CLI version, so the App can know it holds. A
    /// pause, sticky or not, is held by the engine, which reads the CLI's
    /// version before anything of the user's is written and refuses there
    /// (`CodexEngine.pausedStop`, lane A's Claude counterpart).
    public var mayStartTurn: Bool {
        if case .tripped = self { return false }
        return true
    }

    /// Whether this state's stop row offers "Tell Glint's maker" (AL-5, the
    /// owner's O11 a): a tripped breaker, and an act stopped because the CLI
    /// changed the shape acting relies on. Opt-in: the link only opens a
    /// prefilled issue (`MakerReport`); nothing is sent unless the user
    /// submits it.
    public func offersReport(in mode: EngineMode) -> Bool {
        switch self {
        case .tripped: true
        case let .paused(kind, _, _): mode == .acts && kind == .cliChanged
        case .running: false
        }
    }

    /// The schema word a report and the log name this state by.
    public var word: String {
        switch self {
        case .running: "running"
        case let .paused(kind, _, sticky): sticky ? "\(kind.rawValue).sticky" : kind.rawValue
        case let .tripped(trip): trip.reason.map { "breaker.\($0.rawValue)" } ?? "breaker"
        }
    }

    // MARK: - Words a store may hold

    /// A CLI version as Glint keeps it: digits first, then letters, digits,
    /// dots, hyphens and plus signs, at most 40 characters — what
    /// `claude_code_version` and Codex's `cliVersion` look like. A key and a
    /// word, never compared to decide anything (G11).
    public static func isCLIVersion(_ version: String) -> Bool {
        let scalars = Array(version.unicodeScalars)
        guard !scalars.isEmpty, scalars.count <= 40, let first = scalars.first, ("0" ... "9").contains(first)
        else { return false }
        return scalars.allSatisfy {
            ("a" ... "z").contains($0) || ("A" ... "Z").contains($0) || ("0" ... "9").contains($0) || $0 == "."
                || $0 == "-" || $0 == "+"
        }
    }

    /// A Glint build as kept: plain and short, as `CFBundleShortVersionString`
    /// and `CFBundleVersion` are — `1.0 (42)`.
    public static func isBuild(_ build: String) -> Bool {
        let scalars = build.unicodeScalars
        guard !scalars.isEmpty, scalars.count <= 64 else { return false }
        return scalars.allSatisfy {
            ("a" ... "z").contains($0) || ("A" ... "Z").contains($0) || ("0" ... "9").contains($0)
                || " .()+-_".unicodeScalars.contains($0)
        }
    }

    /// A schema word: an ASCII letter, then letters and digits, at most 40.
    public static func isWord(_ word: String) -> Bool {
        let scalars = Array(word.unicodeScalars)
        guard let first = scalars.first, scalars.count <= 40,
              ("a" ... "z").contains(first) || ("A" ... "Z").contains(first)
        else { return false }
        return scalars.allSatisfy { ("a" ... "z").contains($0) || ("A" ... "Z").contains($0) || ("0" ... "9").contains($0) }
    }
}

/// This Glint's build, `1.0 (42)`: what a sticky pause and a trip are kept
/// under. Read from the app's bundle; `0 (0)` in a test runner.
public enum GlintBuild {
    public static var current: String {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
        let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "0"
        return "\(version) (\(build))"
    }
}

// MARK: - A sticky pause, as an engine keeps it

/// A plain-answer pause one engine recorded after a tool, or something it has
/// never seen, in a plain answer (§5.4): the reason as a schema word, the CLI
/// version, the Glint build and the date — nothing of the user's. ChatGPT's
/// is `CodexPause` [Engines] under `engines.chatgpt.pause`; Claude's is lane
/// A's under `engines.claude.pause`, in exactly the same shape:
/// `["reason": word, "cliVersion": version, "glintBuild": build, "since":
/// seconds since 1970]`. Read here as strictly as it is written; this value
/// never writes it.
public struct EngineStickyPause: Sendable, Equatable {
    public let reason: String
    public let cliVersion: String
    public let glintBuild: String
    public let since: Date

    public init?(reason: String, cliVersion: String, glintBuild: String, since: Date) {
        guard EnginePause.isWord(reason), EnginePause.isCLIVersion(cliVersion), EnginePause.isBuild(glintBuild)
        else { return nil }
        self.reason = reason
        self.cliVersion = cliVersion
        self.glintBuild = glintBuild
        self.since = since
    }

    /// The stored dictionary, or `nil`: a reason that is not a word, a
    /// version or build of another shape, or no date is no pause at all —
    /// the engine's own reader drops it the same way, and its next tool
    /// records it again.
    public init?(stored raw: [String: Any]) {
        guard let reason = raw["reason"] as? String, let version = raw["cliVersion"] as? String,
              let build = raw["glintBuild"] as? String, let since = raw["since"] as? Double
        else { return nil }
        self.init(reason: reason, cliVersion: version, glintBuild: build, since: Date(timeIntervalSince1970: since))
    }

    /// Whether it holds for a CLI reporting `version` under Glint build
    /// `build`: only on the build that recorded it, and — on that build —
    /// for the version it names, or when the CLI named none, which proves no
    /// change. The same rule as `CodexPause.holds` [Engines].
    public func holds(cliVersion version: String?, glintBuild build: String) -> Bool {
        guard build == glintBuild else { return false }
        guard let version else { return true }
        return version == cliVersion
    }

    /// What kind of pause the reason word is: an item or a block the engine
    /// has never seen (`unknownItem`, `unknown…`) is the CLI having changed;
    /// anything else — a tool in a plain answer — is a safety pause.
    public var kind: EnginePause.Kind {
        reason.hasPrefix("unknown") ? .cliChanged : .safety
    }
}

// MARK: - Every key, as the App holds it

/// The four keys' states, from what the engines keep — the sticky pauses and
/// the trips — and what the App noted in memory since launch. Built fresh
/// from the stores whenever a popover asks (`EnginePauses.read`), so a pause
/// or a trip an engine recorded a moment ago is in it.
public struct EnginePauses: Sendable, Equatable {
    /// Each engine's sticky plain-answer pause, if one is kept.
    public var sticky: [EngineID: EngineStickyPause]
    /// Each engine's breaker record, if one is kept.
    public var trips: [EngineID: ActBreaker.Trip]
    /// The pauses that are not kept: re-derived by every spawn, noted by the
    /// App when a turn or an act stops, and cleared when one runs.
    public private(set) var noted: [EnginePauseKey: EnginePause]
    /// This Glint's build.
    public let build: String
    /// This build's breaker generation per engine (`ActBreaker.generation`).
    public let generations: [EngineID: Int]

    public init(sticky: [EngineID: EngineStickyPause] = [:], trips: [EngineID: ActBreaker.Trip] = [:],
                build: String = GlintBuild.current,
                generations: [EngineID: Int] = ActBreaker.generations)
    {
        self.sticky = sticky
        self.trips = trips
        self.build = build
        self.generations = generations
        noted = [:]
    }

    /// The running build's generation for `engine`; an engine the table does
    /// not name is at the first.
    public func generation(_ engine: EngineID) -> Int {
        generations[engine] ?? 1
    }

    /// `key`'s state. A trip outranks everything, and only acts have one; a
    /// sticky pause is the answers' while this build is the one that
    /// recorded it; then whatever the App noted; else running.
    public func state(_ key: EnginePauseKey) -> EnginePause {
        if key.mode == .acts, let trip = trips[key.engine],
           ActBreaker.holds(trip, generation: generation(key.engine))
        {
            return .tripped(trip)
        }
        if key.mode == .answers, let pause = sticky[key.engine], pause.glintBuild == build {
            return .paused(kind: pause.kind, cliVersion: pause.cliVersion, sticky: true)
        }
        return noted[key] ?? .running
    }

    /// A turn or an act on `key` stopped with `kind`: noted, in memory only —
    /// the next spawn's checks re-derive it.
    public mutating func note(_ kind: EnginePause.Kind, cliVersion: String?, for key: EnginePauseKey) {
        let version = cliVersion.flatMap { EnginePause.isCLIVersion($0) ? $0 : nil }
        noted[key] = .paused(kind: kind, cliVersion: version, sticky: false)
    }

    /// A turn or an act on `key` ran: whatever was noted is gone. A trip and
    /// a sticky pause are the engines' to lift, never this.
    public mutating func ran(_ key: EnginePauseKey) {
        noted[key] = nil
    }

    /// The kept records, read again from `store`; what was noted stays.
    public mutating func reload(from store: any EnginePauseStore) {
        sticky = [:]
        trips = [:]
        for engine in EngineID.allCases {
            if let pause = store.stickyPause(for: engine) { sticky[engine] = pause }
            if let trip = store.trip(for: engine) { trips[engine] = trip }
        }
    }

    /// The four keys' states, from `store`.
    public static func read(from store: any EnginePauseStore, build: String = GlintBuild.current,
                            generations: [EngineID: Int] = ActBreaker.generations) -> EnginePauses
    {
        var pauses = EnginePauses(build: build, generations: generations)
        pauses.reload(from: store)
        return pauses
    }
}

/// Where the kept records are read from: Glint's own defaults
/// (`UserDefaultsEnginePauseStore`), or a test's.
public protocol EnginePauseStore: Sendable {
    func stickyPause(for engine: EngineID) -> EngineStickyPause?
    func trip(for engine: EngineID) -> ActBreaker.Trip?
}

/// The breakers alone, and no sticky pause: simulated mode's, whose act
/// session trips a store that forgets with the process (D37) and whose
/// engines keep no pause.
public struct BreakerPauseStore: EnginePauseStore {
    private let breakers: any ActBreakerStore

    public init(breakers: any ActBreakerStore) {
        self.breakers = breakers
    }

    public func stickyPause(for _: EngineID) -> EngineStickyPause? { nil }

    public func trip(for engine: EngineID) -> ActBreaker.Trip? { breakers.trip(for: engine) }
}

/// Reads the four keys from Glint's own defaults: `engines.chatgpt.pause`
/// (lane C's `CodexPause`), `engines.claude.pause` (lane A's, the same
/// shape), and the two breakers (`UserDefaultsActBreakerStore`). It writes
/// no pause — each engine keeps its own — and the breaker store it reads
/// through rewrites only a record it cannot read, closed.
public final class UserDefaultsEnginePauseStore: EnginePauseStore, @unchecked Sendable {
    // `@unchecked`: `UserDefaults` is documented as thread-safe but is not
    // annotated `Sendable`; this class only reads it.
    private let defaults: UserDefaults
    private let breakers: UserDefaultsActBreakerStore

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        breakers = UserDefaultsActBreakerStore(defaults: defaults)
    }

    /// The key each engine's sticky pause is kept under: the very keys its
    /// engine writes (`UserDefaultsClaudeLearnStore.setPause`,
    /// `UserDefaultsCodexLearnStore` [Engines]).
    public static func pauseKey(_ engine: EngineID) -> String {
        switch engine {
        case .claude: GlintPreferenceKey.claudePause.rawValue
        case .chatgpt: GlintPreferenceKey.codexPause.rawValue
        }
    }

    public func stickyPause(for engine: EngineID) -> EngineStickyPause? {
        defaults.dictionary(forKey: Self.pauseKey(engine)).flatMap(EngineStickyPause.init(stored:))
    }

    public func trip(for engine: EngineID) -> ActBreaker.Trip? {
        breakers.trip(for: engine)
    }
}
