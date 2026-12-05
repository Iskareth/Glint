//  ActHeldCall.swift — a call an engine holds for Glint's answer, in no
//  engine's words (lane N of acting with ChatGPT, 2026-12-01; the act
//  design's §3 `HeldCall`, the act map's §7 C).
//
//  Each engine's adapter makes one from its own wire — Claude's from a
//  `can_use_tool` (`claude(_:askedByGlint:managedPolicyPresent:)`), ChatGPT's
//  from Codex's approval request and the `mcpToolCall` item it names (lane X)
//  — after its own routing checks, which stay its own: on Claude the account
//  connector's `source`, the scope's servers and the loaded tools. From here
//  the rules are neutral: the input read as a proposal, every leaf fixed on
//  ChatGPT (`ActRules.heldInput`), the ready the card is drawn from
//  (`ActReady.init(epoch:held:readyAt:proposal:)`), and the request's shape
//  (`ActRequestShape`) for Always allow and constraint 4.
//
//  It holds names, ids and the call's input in memory for one hold; nothing of
//  it is stored, logged in the clear or sent (CLAUDE.md, T25).

import Foundation
import GlintCore

public struct ActHeldCall: Sendable, Equatable {
    public let engine: EngineID
    /// The request Glint's answer goes to: Claude's `can_use_tool`
    /// `request_id`; on ChatGPT, Codex's approval request.
    public let requestID: String
    /// The call's own id: Claude's `tool_use_id`; on ChatGPT, the
    /// `mcpToolCall` item's.
    public let itemID: String
    /// The connection as the engine lists it (`ActToolRef.connection`).
    public let connection: String
    /// The tool as the engine names it (`ActToolRef.tool`).
    public let tool: String
    /// The call's input as the model wrote it: on ChatGPT, the item's
    /// `arguments`, what Codex runs — never an approval's own rendering.
    public let input: JSONValue
    /// Whether Glint's own rules asked for this call (`ActReady.askedByGlint`):
    /// `false` is someone else's ask, never sent without a press (PLAN §3.9
    /// constraint 4).
    public let askedByGlint: Bool
    /// How the engine asked, in no engine's words.
    public let requestShape: ActRequestShape

    public init(engine: EngineID, requestID: String, itemID: String, connection: String, tool: String,
                input: JSONValue, askedByGlint: Bool, requestShape: ActRequestShape)
    {
        self.engine = engine
        self.requestID = requestID
        self.itemID = itemID
        self.connection = connection
        self.tool = tool
        self.input = input
        self.askedByGlint = askedByGlint
        self.requestShape = requestShape
    }

    /// The tool, as the user's rules know it — `nil` when the names are not
    /// ones its engine writes.
    public var ref: ActToolRef? {
        ActToolRef(engine: engine, connection: connection, tool: tool)
    }

    /// Claude's adapter: a `can_use_tool`, read as a held call — its own
    /// ids, `mcp_server.name`, `tool_name` and `input` as written, and its
    /// shape exactly as the session's Ready carries it
    /// (`ActRules.autoVerdict(_:managedPolicyPresent:)`, mapped by
    /// `ActRules.requestShape`). `nil` when any of them is absent: a request
    /// Glint cannot read (`ActRules.unreadable`).
    public static func claude(_ request: PermissionRequest, askedByGlint: Bool, managedPolicyPresent: Bool)
        -> ActHeldCall?
    {
        guard let requestID = request.requestID, !requestID.isEmpty, let itemID = request.toolUseID, !itemID.isEmpty,
              let connection = request.serverName, let tool = request.toolName, let input = request.input
        else { return nil }
        let verdict = ActRules.autoVerdict(request, managedPolicyPresent: managedPolicyPresent)
        return ActHeldCall(engine: .claude, requestID: requestID, itemID: itemID, connection: connection, tool: tool,
                           input: input, askedByGlint: askedByGlint, requestShape: ActRules.requestShape(verdict))
    }
}

extension ActRules {
    /// Claude's request shape in no engine's words: what App's
    /// `ActWiring.shape` has always made of an `AutoVerdict`, case for case —
    /// `.mayAllow` to `.measured` and nothing else to it.
    public static func requestShape(_ verdict: AutoVerdict) -> ActRequestShape {
        switch verdict {
        case .mayAllow: .measured
        case let .showCard(reason): .showCard(reason: reason)
        case let .managedPolicy(reason): .managedPolicy(reason: reason)
        }
    }

    /// The other way, for a Ready made from another engine's held call: the
    /// verdict that maps back to `shape`, so a Ready's `autoVerdict` and its
    /// `requestShape` always agree.
    public static func autoVerdict(of shape: ActRequestShape) -> AutoVerdict {
        switch shape {
        case .measured: .mayAllow
        case let .showCard(reason): .showCard(reason: reason)
        case let .managedPolicy(reason): .managedPolicy(reason: reason)
        }
    }

    /// The input half of every engine's gate: what to make of a held call's
    /// input once the engine's own routing has passed it.
    public enum HeldInput: Sendable, Equatable {
        /// Hold it: the card is drawn from this — on ChatGPT, every leaf fixed.
        case proposal(ActProposal)
        /// Turn it down, with `message` for the model, and go on.
        case refuse(ActRefusal, message: String)
    }

    /// The call's input read as its engine's proposal (`ActProposal.held(
    /// engine:…)`): not an object, or no binding — `deviationMessage`; a
    /// character a person cannot see where the card would have to show it —
    /// `hiddenMessage`. Claude's conversation gate reads its calls through
    /// this.
    public static func heldInput(_ call: ActHeldCall) -> HeldInput {
        heldInput(engine: call.engine, connection: call.connection, tool: call.tool, input: call.input)
    }

    static func heldInput(engine: EngineID, connection: String, tool: String, input: JSONValue) -> HeldInput {
        guard input.objectValue != nil else { return .refuse(.deviation, message: deviationMessage) }
        switch ActProposal.held(engine: engine, serverName: connection, toolName: tool, input: input) {
        case .failure(.hiddenCharacters):
            return .refuse(.inputRejected("hidden"), message: hiddenMessage)
        case .failure:
            return .refuse(.deviation, message: deviationMessage)
        case let .success(proposal):
            return .proposal(proposal)
        }
    }
}

extension ActReady {
    /// How the engine asked, in no engine's words: Claude's `autoVerdict`, as
    /// App maps it (`ActRules.requestShape`).
    public var requestShape: ActRequestShape {
        ActRules.requestShape(autoVerdict)
    }

    /// A Ready for an engine's held call: its request and its call by their
    /// own ids, the shape its engine mapped, and whether Glint's own rules
    /// asked. Claude's request keys and reason fields are Claude's alone —
    /// empty here; they matter only to `ActRules.mayRecommit`, a bound
    /// act's, which no other engine has.
    public init(epoch: Int, held: ActHeldCall, readyAt: ContinuousClock.Instant, proposal: ActProposal) {
        self.init(epoch: epoch, requestID: held.requestID, toolUseID: held.itemID, requestKeys: [], reasonFields: [:],
                  autoVerdict: ActRules.autoVerdict(of: held.requestShape), readyAt: readyAt, proposal: proposal,
                  askedByGlint: held.askedByGlint)
    }
}
