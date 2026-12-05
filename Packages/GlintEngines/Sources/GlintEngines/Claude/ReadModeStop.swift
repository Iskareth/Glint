//  ReadModeStop.swift — why Read mode's Claude engine stops, and which of two
//  things it is (the owner, 2026-11-17; PLAN §4.11 "Claude Code watch").
//
//  Claude Code updates itself every few days. 2.1.323 sent `plugins` as
//  objects, and every `init` failed to decode: a refusal, as it must be — but
//  the popover said "Claude engine needs attention" and offered a self-test,
//  which sent the user to the wrong program (ENGINES §4f). So every place the
//  engine stops names its reason here, and the reason decides the kind:
//
//    - **Claude Code changed** (`.cliChanged`): its protocol is not one this
//      Glint knows — an `init` that cannot be read, a `/clear` it no longer
//      answers itself, a turn with no `init` at all, a line of a shape never
//      measured. Nothing is run with it; the fix is a Glint update.
//    - **A safety refusal** (`.invariantFailed`, the words it always had): the
//      CLI reported something Read mode must never run with — a tool, an MCP
//      server or a plugin that is not a built-in (G1), a request for
//      permission, a tool's result, a request of a kind Read mode never
//      answers. Those stay "needs attention", whatever caused them.
//
//  Either way the process goes and nothing is sent; only the words differ.
//  The rule is this table (`ReadModeStopTests`), the engine runs it.
//
//  SINCE THE OWNER'S RULE OF 2026-11-26 (lane A; the resilience design's
//  §5.4 and §5.7, docs/handoff/research/2026-11-26-cli-resilience/) there
//  is a third kind and the words depend on the version too:
//
//    - **A tool in a plain answer** (`.toolInAnswer`): a tool's block or its
//      result in read mode. Sticky — Claude answers are paused for that
//      Claude Code version on that Glint build (`ClaudePause`) — with its own
//      words: "Claude Code used a tool in a plain answer, so Glint has paused
//      Claude answers until Claude Code or Glint updates."
//    - A safety refusal keeps "needs attention · Run self-test" only on the
//      version that last completed a turn (the owner's R8, 2026-11-27) — or,
//      with no such history, on one this build was verified on
//      (`ClaudeRecipe.verifiedVersions`, the design's EP-2). On any other it
//      is most likely Claude Code that changed: the changed words.
//    - On a Claude Code older than every version this build was verified on,
//      a change or a safety refusal reads "Claude engine needs an update ·
//      How to update" (`.protocolDrift`): the fix is the CLI's, not Glint's.
//
//  Versions pick words only, never what runs (G11).

import Foundation
import GlintCore

public enum ReadModeStop: Sendable, Equatable {
    // MARK: Claude Code changed

    /// A `system/init` that does not decode: a required key gone, or a shape
    /// the decoder was not written for (2.1.323's `plugins`, ENGINES §4f).
    case unreadableInit
    /// `/clear` — the pre-flight, and the reset every session relies on —
    /// refused by the CLI or answered by the model (ENGINES §3.3).
    case clearNotAnsweredLocally
    /// No `init` passed: a spawn's pre-flight `/clear` answered locally with
    /// none (the 2026-11-29 fix round's READ-2b, before anything of the
    /// user's is written), or a turn that ended with none ever passing for
    /// it (ARCHITECTURE §3.5's backstop). The CLI no longer sends one.
    case noInit
    /// A line Glint cannot take at face value (`ProtocolDrift`): not JSON, no
    /// `type`, a result it cannot read, a response of an unknown subtype.
    case lineDrift(ProtocolDrift)

    // MARK: A safety refusal

    /// An `init` that does not decode and holds something in `tools` or
    /// `mcp_servers`: a tool or a server was listed, whatever else failed, so
    /// it is refused as G1 refuses one — never as Claude Code having changed.
    case unreadableInitListingToolOrServer
    /// G1 failed on a decoded `init`: a tool, an MCP server or a plugin that
    /// is not a built-in (ENGINES §3.4). `failure` is the invariant's own
    /// description — counts, never names.
    case initFailed(String)
    /// An act-mode line — `can_use_tool`, an elicitation, a cancel — which
    /// Read mode's recipe, with no tool and no permission host, never has.
    case permissionRequest
    /// The conversation's echo carried a tool's result: a tool ran.
    case toolResult
    /// A request from the CLI of a kind Read mode never answers —
    /// `hook_callback`, `mcp_message`, sampling.
    case unansweredRequest
    /// A `system` line of a hook (`hook_…`) with no managed Claude Code
    /// settings on the Mac: read mode turns hooks off twice (CR-17), so one
    /// ran from somewhere Glint does not know.
    case hookLine
    /// Names a spawn switched off that its `init` still lists (CR-2, §5.1 d):
    /// the switch does not remove them on this version. Counts, never names.
    case unremovable(String)

    // MARK: Claude Code changed, since lane A (2026-11-27)

    /// A content block of a type Glint does not know (CR-16): that turn is
    /// refused, and nothing is paused.
    case unknownBlock(String)
    /// The CLI ended at start-up naming one of Glint's own flags that is not
    /// a comfort (CR-12a), or a comfort on a spawn that already dropped one.
    /// The flags are Glint's own constants.
    case startupFlagRefused([String])

    // MARK: A tool in a plain answer (sticky)

    /// A tool's block — `tool_use`, `server_tool_use`, `mcp_tool_use`, any
    /// `…_tool_result` — in an answer (CR-16). Records `ClaudePause`.
    case toolInAnswer(String)
    /// A turn on a version and build `ClaudePause` holds for.
    case paused(String)

    /// Whether this is "Claude Code changed" rather than a safety refusal.
    public var isCLIChange: Bool {
        switch self {
        case .unreadableInit, .clearNotAnsweredLocally, .noInit:
            true
        case let .lineDrift(drift):
            switch drift {
            // A request is the CLI asking Glint for something, not a shape
            // Glint failed to read: it is refused as one.
            case .unknownControlSubtype(direction: .request, _): false
            // An unreadable `init` with a tool or a server in it.
            case .undecodableInit(_, listsToolOrServer: true): false
            default: true
            }
        case .unknownBlock, .startupFlagRefused:
            true
        case .unreadableInitListingToolOrServer, .initFailed, .permissionRequest, .toolResult, .unansweredRequest,
             .hookLine, .unremovable, .toolInAnswer, .paused:
            false
        }
    }

    /// Whether this is a tool in a plain answer: its own words, whatever the
    /// version. A tool's result in the conversation's echo is one too — a
    /// tool ran.
    public var isToolInAnswer: Bool {
        switch self {
        case .toolInAnswer, .paused, .toolResult: true
        default: false
        }
    }

    /// What the turn ends with on a version that is the last that completed
    /// a turn and is no older than this build knows: the words it always had.
    public var engineError: EngineError {
        engineError(versionChanged: false, older: false)
    }

    /// What the turn ends with, and what the next turn is refused with. The
    /// message is diagnostic — the log and the Inspector — never the
    /// popover's words, which `Kind` alone decides (DESIGN §9.4).
    /// `versionChanged` (`ReadModeStop.versionChanged`) turns a safety
    /// refusal into the changed words; `older` (`ReadModeStop.isOlder`) turns
    /// a change or a safety refusal into "How to update". Every stop is a
    /// refusal (`EngineError.isRefusal`): nothing a refused turn streamed is
    /// kept, whatever its words — `.protocolDrift` included, whose text a
    /// turn that merely failed keeps (WORDS-OLDER).
    public func engineError(versionChanged: Bool, older: Bool) -> EngineError {
        let kind: EngineError.Kind = if isToolInAnswer {
            .toolInAnswer
        } else if older {
            .protocolDrift
        } else if isCLIChange || versionChanged {
            .cliChanged
        } else {
            .invariantFailed
        }
        return EngineError(kind: kind, message: message, isRefusal: true)
    }

    // MARK: - Versions, for the words only (G11)

    /// Whether the Claude Code a stop happened on is one the words should
    /// call changed: it differs from the last version that completed a turn
    /// — or, with no such history, it is not one this build was verified on.
    /// A version that is not known says nothing, and is not called changed.
    public static func versionChanged(_ version: String?, lastCompleted: String?,
                                      verified: [String] = ClaudeRecipe.verifiedVersions) -> Bool
    {
        StopVersionWords.changed(version, lastCompleted: lastCompleted, verified: verified)
    }

    /// Whether `version` is older than every version this build was verified
    /// on, read as dotted numbers. One that does not read as numbers, or no
    /// version at all, is not older. For the words only: "How to update"
    /// sends the user to the CLI, which is the fix only for an old one.
    public static func isOlder(_ version: String?, than verified: [String] = ClaudeRecipe.verifiedVersions) -> Bool {
        guard let version, let mine = numbers(version) else { return false }
        let known = verified.compactMap(numbers)
        guard !known.isEmpty else { return false }
        return known.allSatisfy { mine.lexicographicallyPrecedes($0) }
    }

    /// `2.1.323` as `[2, 1, 323]`; a suffix after the numbers (`-beta`) is
    /// dropped. `nil` for anything that does not start with a number.
    static func numbers(_ version: String) -> [Int]? {
        let core = version.prefix { $0.isNumber || $0 == "." }
        let parts = core.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, parts.allSatisfy({ $0 != nil }) else { return nil }
        return parts.compactMap { $0 }
    }

    var message: String {
        switch self {
        case .unreadableInit:
            "Claude Code changed: its init could not be read."
        case .clearNotAnsweredLocally:
            "Claude Code changed: it no longer answers /clear as a command."
        case .noInit:
            "Claude Code changed: no init was seen for this turn."
        case let .lineDrift(drift):
            if isCLIChange {
                "Claude Code changed: \(drift.diagnostic)."
            } else if case .undecodableInit = drift {
                Self.unreadableInitListingToolOrServer.message
            } else {
                "Claude engine needs attention: the CLI sent a request of a kind Read mode never answers."
            }
        case .unreadableInitListingToolOrServer:
            "Claude engine needs attention: its init lists a tool or a server and could not be read."
        case let .initFailed(failure):
            "Claude engine needs attention: \(failure)"
        case .permissionRequest:
            "Claude engine needs attention: the CLI sent a permission or server request, which Read mode never has."
        case .toolResult:
            "Claude engine needs attention: the CLI reported a tool result, and Read mode has no tool."
        case .unansweredRequest:
            "Claude engine needs attention: the CLI sent a request of a kind Read mode never answers."
        case .hookLine:
            "Claude engine needs attention: a hook ran, and Read mode turns hooks off."
        case let .unremovable(failure):
            "Claude engine needs attention: what Glint turned off is still listed (\(failure))"
        case let .unknownBlock(type):
            "Claude Code changed: a content block of a type Glint does not know (\(type))."
        case let .startupFlagRefused(flags):
            "Claude Code changed: it ended at start-up naming \(flags.joined(separator: ", "))."
        case let .toolInAnswer(what):
            "Claude engine needs attention: \(what) in a plain answer, which Read mode never runs."
        case let .paused(reason):
            "Claude engine needs attention: \(reason)."
        }
    }
}
