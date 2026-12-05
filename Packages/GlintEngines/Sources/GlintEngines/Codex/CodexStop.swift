//  CodexStop.swift — why ChatGPT's read mode stops, and which words it shows
//  (the owner's rule of 2026-11-26; the resilience design's §5.4 and §5.7,
//  `docs/handoff/research/2026-11-26-cli-resilience/`).
//
//  Claude's counterpart is `ReadModeStop`. Every place the Codex engine stops
//  names its reason as one of these, and the reason decides the kind the
//  popover keys its row on (DESIGN §9.4):
//
//    - **Codex changed** (`.cliChanged`): a shape this Glint does not know —
//      an answer it cannot read, a flag still on after Glint switched it
//      off, a flag Glint once switched off that has become permanent, a skill
//      that is not Codex's own, a `turn/start` refused, a start-up that dies
//      with and without `--strict-config`. Nothing is run with it; the fix is
//      a Glint update: "Codex changed in a way this version of Glint doesn't
//      know yet. A Glint update is on its way."
//    - **A safety refusal** (`.safety`): something Read mode must never run
//      with — an MCP server, an app, a hook, a plugin, a non-ChatGPT account,
//      a thread that is not read-only — reported by a Codex this Glint
//      already knows: "ChatGPT engine needs attention · Run self-test", the
//      words it always had. On a Codex that differs from the last that passed
//      (or, with none, from the versions this build was verified on) it is
//      most likely Codex that changed, so it shows the changed words instead.
//    - **Managed** (`.managed`): an organisation's policy is in force — its
//      own sentence.
//    - **A tool in a plain answer** (`.toolInAnswer`) and **an item Glint has
//      never seen** (`.unknownItem`): sticky. ChatGPT answers are paused for
//      that Codex version and that Glint build (`CodexPause`) — a passing
//      restart does not lift it, a different Codex or a different Glint does
//      — so at most one turn per (Codex version, Glint build) can carry a
//      tool (§5.4), where the old refusal re-armed every 30 s.
//
//  Either way the process goes and nothing of the user's is sent after it;
//  only the words differ. A small value so lane W's `EnginePause` can fold it
//  in: no routing, no breaker generation here (the owner declined automatic
//  routing on 2026-11-26; the row keeps "Use Claude instead").

import Foundation
import GlintCore

public enum CodexStop: Sendable, Equatable {
    case cliChanged(String)
    case safety(String)
    case managed(String)
    case toolInAnswer(String)
    case unknownItem(String)

    /// The diagnostic sentence: schema words, never anything of the user's.
    public var reason: String {
        switch self {
        case let .cliChanged(reason), let .safety(reason), let .managed(reason), let .toolInAnswer(reason),
             let .unknownItem(reason):
            reason
        }
    }

    /// The sticky pause this stop records, if it is one.
    public var pauseReason: CodexPause.Reason? {
        switch self {
        case .toolInAnswer: .toolInAnswer
        case .unknownItem: .unknownItem
        case .cliChanged, .safety, .managed: nil
        }
    }

    /// What the turn ends with, and what the next is refused with. The kind
    /// decides the popover's words; the message is the Inspector's and the
    /// log's. `versionChanged` (`CodexStop.versionChanged`) turns a safety
    /// refusal into the changed words.
    public func engineError(versionChanged: Bool) -> EngineError {
        switch self {
        case let .cliChanged(reason), let .unknownItem(reason):
            EngineError(kind: .cliChanged, message: "Codex changed: \(reason)")
        case let .safety(reason):
            EngineError(kind: versionChanged ? .cliChanged : .invariantFailed,
                        message: "ChatGPT engine needs attention: \(reason)")
        case let .managed(reason):
            EngineError(kind: .managed, message: "ChatGPT engine needs attention: \(reason)")
        case let .toolInAnswer(reason):
            EngineError(kind: .toolInAnswer, message: "ChatGPT engine needs attention: \(reason)")
        }
    }

    /// Whether the Codex a stop happened on is one the words should call
    /// changed: it differs from the last version that completed a turn — or,
    /// with no such history, it is not one this build was verified on
    /// (`CodexRecipe.verifiedVersions`, the design's EP-2 baseline). A
    /// version that is not known says nothing, and is not called changed.
    /// For the words only: never a decision about what runs (G11).
    ///
    /// By a completed turn, not a passing pre-flight (the owner's R8,
    /// 2026-11-27): a version is recorded as passing before any turn runs, so
    /// the first turn after a Codex update that tripped would have read
    /// "needs attention · Run self-test" and sent the user to the wrong
    /// program.
    public static func versionChanged(_ version: String?, lastCompleted: String?,
                                      verified: [String] = CodexRecipe.verifiedVersions) -> Bool
    {
        StopVersionWords.changed(version, lastCompleted: lastCompleted, verified: verified)
    }

    // MARK: - Item types (XR-14)

    /// The `ThreadItem` variants that are a tool: a command, a file change,
    /// an MCP or dynamic tool call, a sub-agent, a web search, an image
    /// viewed or made, a function's output, a hook's prompt
    /// (`v2/ItemStartedNotification.json`, unchanged from 0.155.1 to
    /// 0.172.0). One in a plain answer pauses ChatGPT answers for that Codex.
    public static let toolItemTypes: Set<String> = [
        "commandExecution", "fileChange", "mcpToolCall", "dynamicToolCall", "collabAgentToolCall",
        "subAgentActivity", "webSearch", "imageView", "imageGeneration", "functionCallOutput", "hookPrompt",
    ]

    /// The variants that are neither text nor a tool: a plan, a sleep, a
    /// review's markers. Each refuses its turn, as before, without a pause.
    public static let perTurnItemTypes: Set<String> = ["plan", "sleep", "enteredReviewMode", "exitedReviewMode"]

    /// The stop for an item of `type` in a plain answer — `nil` for the four
    /// a text answer is made of (`CodexProtocol.allowedItemTypes`). A type
    /// the pinned schema's 19 variants do not name, or none at all, is an
    /// unknown item: sticky, in the changed words.
    static func item(_ type: String?) -> CodexStop? {
        guard let type else { return .unknownItem("an untyped item began in a turn") }
        if CodexProtocol.allowedItemTypes.contains(type) { return nil }
        let named = CodexProtocol.word(type)
        if toolItemTypes.contains(type) { return .toolInAnswer("a \(named) item began in a turn") }
        if perTurnItemTypes.contains(type) { return .safety("a \(named) item began in a turn") }
        return .unknownItem("an item of a type Glint does not know (\(named)) began in a turn")
    }
}

/// ChatGPT answers paused for one Codex version on one Glint build (XR-14,
/// §5.4): what a tool, or an item Glint has never seen, in a plain answer
/// leaves behind. Nothing of the user's — the reason, the version, the build
/// and the date. Lifted only by a different Codex version or a different
/// Glint build; a restart that passes every check does not.
public struct CodexPause: Sendable, Equatable {
    public enum Reason: String, Sendable, CaseIterable {
        case toolInAnswer, unknownItem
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

    /// Whether it still holds for a Codex reporting `version` under Glint
    /// build `build`. A Codex that names no version proves no change, so the
    /// pause holds for it on the same build.
    public func holds(cliVersion version: String?, glintBuild build: String) -> Bool {
        guard build == glintBuild else { return false }
        guard let version else { return true }
        return version == cliVersion
    }

    /// What a turn on a paused Codex is refused with.
    public var stop: CodexStop {
        switch reason {
        case .toolInAnswer:
            .toolInAnswer("ChatGPT answers are paused on Codex \(cliVersion): it used a tool in a plain answer")
        case .unknownItem:
            .unknownItem("ChatGPT answers are paused on Codex \(cliVersion): it sent an item Glint does not know")
        }
    }
}

/// Settings Glint sends for comfort, not safety, and stops sending to a Codex
/// version that refuses them (XR-7, XR-21). Dropping one never loosens a
/// check: every live check still runs, and must pass.
public struct CodexComforts: OptionSet, Sendable, Hashable {
    public let rawValue: Int
    public init(rawValue: Int) { self.rawValue = rawValue }

    /// `--strict-config`: makes a config key the binary does not know an
    /// error at start-up. The live checks — every flag reported off, web
    /// search reported disabled, the skills reported disabled — are what
    /// hold Glint's config to its word (S2-5, XR-7).
    public static let noStrictConfig = CodexComforts(rawValue: 1 << 0)
    /// `turn/start`'s optional `effort`, which leaves the model's default in
    /// its place when it is not sent.
    public static let noEffort = CodexComforts(rawValue: 1 << 1)

    /// The stored words.
    static let words: [(CodexComforts, String)] = [(.noStrictConfig, "noStrictConfig"), (.noEffort, "noEffort")]

    var storedWords: [String] { Self.words.filter { contains($0.0) }.map(\.1) }

    init(storedWords: [String]) {
        var comforts = CodexComforts()
        for (comfort, word) in Self.words where storedWords.contains(word) { comforts.insert(comfort) }
        self = comforts
    }
}

/// The versions the words are picked by, and the next spawn's flags.
public struct CodexVersionsSeen: Sendable, Equatable {
    /// The version the last spawn's `initialize` named: what the next spawn
    /// chooses its comfort flags by, before it can know its own (XR-7).
    public var lastSeen: String?
    /// The version of the last thread whose checks all passed.
    public var lastPassing: String?
    /// The version of the last turn that completed: what a stop is compared
    /// with to pick its words (R8).
    public var lastCompleted: String?

    public init(lastSeen: String? = nil, lastPassing: String? = nil, lastCompleted: String? = nil) {
        self.lastSeen = lastSeen
        self.lastPassing = lastPassing
        self.lastCompleted = lastCompleted
    }
}
