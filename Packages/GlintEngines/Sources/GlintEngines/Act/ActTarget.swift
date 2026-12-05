//  ActTarget.swift — the one tool an act may reach, as the engine holds it.
//
//  M8's design (the act-mode threat-model review's record, §0): an action is
//  bound to exactly one tool of exactly one claude.ai connector, by the tool's
//  full `tool_name` and the server's display name — never by a url or an id,
//  which Glint never receives (PLAN §3.9, decision 3's narrowing unused). The
//  binding the user makes lives in `actions.json` (lane B's `ActBinding`);
//  what the act session needs of it is this value, and it travels in the act
//  session's own request, never in `Request` (P10).
//
//  The act message carries a CONSTANT per binding (S7, P3): the frozen fields
//  with their literal values, and each model-filled field as a fixed
//  placeholder — its own name. The act model never sees the selection or a
//  value; the card's complete object replaces the model's input wholesale
//  through `updatedInput` (ENGINES §4e L1). `constantInput` is that object, and
//  the gate's equality check is against it.
//
//  NAME RULES. A tool's name and a server's prefix are checked here, once, so
//  nothing hostile reaches argv (`--disallowedTools`) and no two servers can be
//  mistaken for each other (S18, P6): the CLI names a server's tools
//  `mcp__<normalised server name>__<tool>`, normalising every character but
//  `[A-Za-z0-9_-]` to `_`; a collision gets ` (2)`, ` (3)` on the display name,
//  which normalises to `…__2_`, an ambiguous prefix. Such a binding is refused.
//
//  `ActFieldPath`, the places `modelFilled` names, is GlintCore's since M8's
//  seam for lanes B and C: `ActBinding`'s fields and the Review card name the
//  same places (`GlintCore/Act/ActFieldPath.swift`).

import Foundation
import GlintCore

/// Why a binding cannot become an `ActTarget`.
public enum ActTargetProblem: Error, Sendable, Equatable {
    /// The tool name fails `^mcp__[A-Za-z0-9_-]+__[A-Za-z0-9_.-]{1,64}$` (S8).
    case badToolName
    /// The tool is not under the server's own prefix.
    case toolNotOfServer
    /// The server's normalised name contains `__` or ends in `_`, or the
    /// display name carries a ` (N)` collision suffix (P6).
    case ambiguousServerName
    /// The constant input is not an object.
    case inputNotAnObject
    /// A model-filled path does not hold its placeholder in the constant.
    case placeholderMissing(String)
    /// Two model-filled paths are the same, or one has no field name.
    case badModelFilledPath(String)
    /// A tool named for `--disallowedTools` fails the safe-name rule, or is
    /// the bound tool itself.
    case badOtherTool
    /// A server named for `deniedMcpServers` is empty or the bound server
    /// itself — which would deny the one the act needs.
    case badOtherServer
}

/// The one tool an act may reach, its constant input, and what the recipe
/// must keep out.
public struct ActTarget: Sendable, Equatable {
    /// The connector's display name as `init` and `can_use_tool` report it:
    /// `claude.ai Linear`.
    public let serverName: String
    /// The full `tool_name`: `mcp__claude_ai_Linear__save_issue`.
    public let toolName: String
    /// The act message's input: frozen literals, and a placeholder at each
    /// model-filled path.
    public let constantInput: JSONValue
    /// Where the model-filled fields are; the card's values go there.
    public let modelFilled: [ActFieldPath]
    /// Every other server seen, denied by name in the recipe's settings.
    public let otherServers: [String]
    /// Every other tool of the bound server seen, removed by exact name
    /// (`--disallowedTools`).
    public let otherTools: [String]

    public init(serverName: String, toolName: String, constantInput: JSONValue, modelFilled: [ActFieldPath],
                otherServers: [String] = [], otherTools: [String] = []) throws(ActTargetProblem)
    {
        guard ActNames.isToolName(toolName) else { throw .badToolName }
        guard !ActNames.isAmbiguous(serverName) else { throw .ambiguousServerName }
        guard toolName.hasPrefix(ActNames.prefix(of: serverName)),
              ActNames.isToolPart(String(toolName.dropFirst(ActNames.prefix(of: serverName).count)))
        else { throw .toolNotOfServer }
        guard constantInput.objectValue != nil else { throw .inputNotAnObject }
        var seen: Set<ActFieldPath> = []
        for path in modelFilled {
            guard let placeholder = path.placeholder, seen.insert(path).inserted else {
                throw .badModelFilledPath(path.description)
            }
            guard path.value(in: constantInput) == .string(placeholder) else {
                throw .placeholderMissing(path.description)
            }
        }
        for tool in otherTools {
            guard ActNames.isSafeToolName(tool), tool != toolName else { throw .badOtherTool }
        }
        for server in otherServers {
            guard !server.isEmpty, server != serverName else { throw .badOtherServer }
        }
        self.serverName = serverName
        self.toolName = toolName
        self.constantInput = constantInput
        self.modelFilled = modelFilled
        self.otherServers = otherServers
        self.otherTools = otherTools
    }

    /// An act's target, as production makes it: the binding's constant, its
    /// model-filled places, and the lists its discovery saw (M8 review
    /// PROCESS-1) — so the first process denies every other server and
    /// disallows every other tool of the bound one, and its `init` lists the
    /// bound tool alone (F7), leaving P5's one free respawn for drift. Every
    /// name is checked again here (`ActNames.isSafeToolName`).
    public init(binding: ActBinding) throws(ActTargetProblem) {
        guard let constant = binding.constantInput else { throw .inputNotAnObject }
        try self.init(serverName: binding.serverName, toolName: binding.toolName, constantInput: constant,
                      modelFilled: binding.modelFilledPaths, otherServers: binding.otherServers,
                      otherTools: binding.otherTools)
    }

    /// The same target with the recipe's lists refreshed from a later `init`
    /// (P5's one free respawn).
    func refreshed(otherServers: [String], otherTools: [String]) -> ActTarget? {
        try? ActTarget(serverName: serverName, toolName: toolName, constantInput: constantInput,
                       modelFilled: modelFilled, otherServers: otherServers, otherTools: otherTools)
    }
}

/// The CLI's naming of servers and their tools, and Glint's rules on it.
public enum ActNames {
    /// S8's rule for a whole `tool_name`.
    public static func isToolName(_ name: String) -> Bool {
        name.wholeMatch(of: /mcp__[A-Za-z0-9_-]+__[A-Za-z0-9_.-]{1,64}/) != nil
    }

    /// A name `--disallowedTools` may carry in argv: a letter first, so it is
    /// never read as a flag, and no space or punctuation beyond `_ . -` —
    /// a bound server's other tools, and a tool no server owns, such as
    /// `ListMcpResourcesTool` (S18).
    public static func isSafeToolName(_ name: String) -> Bool {
        name.wholeMatch(of: /[A-Za-z][A-Za-z0-9_.-]{0,127}/) != nil
    }

    /// The part of a tool's name after its server's prefix.
    static func isToolPart(_ part: String) -> Bool {
        part.wholeMatch(of: /[A-Za-z0-9_.-]{1,64}/) != nil
    }

    /// A field name the learn step may report: the CLI's own rule for an
    /// input schema's property names (S8).
    public static func isFieldName(_ name: String) -> Bool {
        name.wholeMatch(of: /[A-Za-z0-9_.-]{1,64}/) != nil
    }

    /// 2.1.278's tool-prefix form of a server's name: every character but
    /// `[A-Za-z0-9_-]` becomes `_` (the spike's `normalise_server`, from the
    /// CLI's own naming).
    public static func normalised(_ serverName: String) -> String {
        String(serverName.unicodeScalars.map { scalar -> Character in
            let allowed = (scalar.value >= 0x30 && scalar.value <= 0x39) || (scalar.value >= 0x41 && scalar.value <= 0x5A)
                || (scalar.value >= 0x61 && scalar.value <= 0x7A) || scalar == "_" || scalar == "-"
            return allowed ? Character(scalar) : "_"
        })
    }

    /// `mcp__<normalised>__`.
    public static func prefix(of serverName: String) -> String {
        "mcp__\(normalised(serverName))__"
    }

    /// A display name without its ` (N)` collision suffix (C5).
    public static func base(_ serverName: String) -> String {
        guard let match = serverName.wholeMatch(of: /(.*) \([0-9]+\)/) else { return serverName }
        return String(match.output.1)
    }

    /// Whether a server's name makes its tools' prefix ambiguous: a ` (N)`
    /// suffix, or a normalised form containing `__` or ending in `_` (P6), or
    /// nothing at all.
    public static func isAmbiguous(_ serverName: String) -> Bool {
        let normal = normalised(serverName)
        return serverName.isEmpty || base(serverName) != serverName || normal.contains("__") || normal.hasSuffix("_")
    }

    /// Whether `other` collides with `bound`: the same name once each loses
    /// its ` (N)` suffix (P6).
    public static func collides(_ other: String, with bound: String) -> Bool {
        other != bound && base(other) == base(bound)
    }

    /// `server`'s tools among `tools`, by its prefix — `nil` when another
    /// listed server's prefix overlaps it, so a tool could be either's (P6).
    public static func tools(of server: String, in tools: [String], servers: [String]) -> [String]? {
        let prefix = prefix(of: server)
        for other in servers where other != server {
            let otherPrefix = Self.prefix(of: other)
            if otherPrefix.hasPrefix(prefix) || prefix.hasPrefix(otherPrefix) { return nil }
        }
        return tools.filter { $0.hasPrefix(prefix) }
    }
}
