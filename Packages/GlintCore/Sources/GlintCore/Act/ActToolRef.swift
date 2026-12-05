//  ActToolRef.swift — one tool of one connection, on one engine (lane N of
//  acting with ChatGPT, 2026-12-01; the act design's §3; THREAT-MODEL T29,
//  and the draft T45 (3)).
//
//  The same "Linear" connected at claude.ai and in ChatGPT is two accounts,
//  each with its own sign-in, workspace and tools, and a name is all Glint
//  ever has of either (T29). So a rule the user sets — Always allow above
//  all — is for a tool OF ONE ENGINE: a ref names the engine, the connection
//  as that engine lists it and the tool as that engine names it, and nothing
//  kept for one engine's ref is ever read for another's
//  (`ActToolRuleSet.rule(for:)`, `ActToolRuleStore.rules(_:)`).
//
//    · CLAUDE: the connection is claude.ai's display name (`claude.ai
//      Linear`), the tool the CLI's full name (`mcp__claude_ai_Linear__
//      save_issue`), one of the connection's own (`ActFields.toolPart`). Its
//      rule is kept under the full name, in `act.toolRules`, as it always
//      has been: nothing stored changes meaning.
//    · CHATGPT: the connection is Codex's connector name (`Linear`) and the
//      tool Codex's own name for it (`save_issue`) — never an id (the
//      design's §4.1; PLAN §3.9 constraint 3). Its rule is kept under both,
//      in a key of its own (`GlintPreferenceKey.actToolRulesKey(_:)`).
//
//  Nothing here is content: an engine, and two names.

import Foundation

public struct ActToolRef: Sendable, Hashable {
    public let engine: EngineID
    /// The connection as `engine` lists it.
    public let connection: String
    /// The tool as `engine` names it.
    public let tool: String

    /// `nil` when the names are not ones `engine` writes: on Claude, a tool
    /// that is not one of the connection's own (`ActFields.toolPart`, the
    /// rule every Claude call is routed by); on ChatGPT, a connection name
    /// that is empty, over 128 scalars or holds a control or hidden
    /// character, or a tool name off `ActToolRules.isToolName(_:engine:)`.
    public init?(engine: EngineID, connection: String, tool: String) {
        switch engine {
        case .claude:
            guard ActFields.toolPart(of: tool, server: connection) != nil else { return nil }
        case .chatgpt:
            guard ActConnectionsCache.isName(connection), ActToolRules.isToolName(tool, engine: .chatgpt) else {
                return nil
            }
        }
        self.engine = engine
        self.connection = connection
        self.tool = tool
    }

    /// What a rule is kept under, inside its engine's own key: Claude's by
    /// the full tool name alone — `act.toolRules`' key, byte for byte —
    /// ChatGPT's by the connection and the tool. The case names the engine,
    /// so no key of one engine is ever another's.
    public enum Key: Sendable, Hashable {
        case claude(tool: String)
        case chatgpt(connection: String, tool: String)

        public var engine: EngineID {
            switch self {
            case .claude: .claude
            case .chatgpt: .chatgpt
            }
        }
    }

    public var key: Key {
        switch engine {
        case .claude: .claude(tool: tool)
        case .chatgpt: .chatgpt(connection: connection, tool: tool)
        }
    }

    /// The tool's own name, as `ActToolRules.kind` reads it: Claude's after
    /// the connection's prefix (`save_issue`); ChatGPT's as Codex names it.
    public var toolPart: String {
        switch engine {
        case .claude: ActFields.toolPart(of: tool, server: connection) ?? tool
        case .chatgpt: tool
        }
    }

    /// The connection's words, as `ActToolRules.kind` reads them
    /// (`ActFields.connectionWords(_:engine:)`).
    public var connectionWords: Set<String> {
        ActFields.connectionWords(connection, engine: engine)
    }

    /// What the tool is, by its name (`ActToolRules.kind`): on Claude exactly
    /// `ActToolRules.kind(toolName:serverName:)`; on ChatGPT Codex's tool
    /// name read with the connector's words (the design's §5.3).
    public var kind: ActToolKind {
        ActToolRules.kind(toolPart: toolPart, connectionWords: connectionWords)
    }
}
