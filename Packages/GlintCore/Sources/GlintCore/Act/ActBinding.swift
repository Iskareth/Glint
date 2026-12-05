//  ActBinding.swift — an action bound to one tool of one claude.ai connector
//  (M8 design §0, §0.3, §0.6; PLAN §3.9).
//
//  A binding names the one tool an act may reach — by the connector's display
//  name and the tool's full name, never by a url or an id, which Glint never
//  receives (decision 3's narrowing unused) — and says, field by field, what
//  is sent: a model-filled string, a frozen literal, or nothing. It lives in
//  `actions.json`, in the keys v1 reserved for it (`ActionsFile
//  .reservedKeys`), on the action it belongs to (`Action.actBinding`).
//
//  **Only GlintCore makes one**, after `ActFields` has passed it — through
//  `ActFields.bind`, which the binding screen calls, or the `actions.json`
//  read, which calls the same rules — so a binding anywhere else is one the
//  rules allowed, as an `Action` is one the validator allowed (THREAT-MODEL
//  T15). The act session checks it again at every step (`ActTarget`,
//  `ActRules` in GlintEngines); this is the first gate, not the only one.
//
//  **The mode is a request.** `auto` in the file is what the user asked
//  for; it takes effect only while an opt-in stored outside `actions.json`
//  covers this exact binding (`ActAutoOptIn`), so an edited or copied file
//  is manual.
//

import Foundation

/// How an act on a binding runs (owner decision 4, narrowed by §0.6).
public enum ActMode: String, Sendable, Equatable, CaseIterable {
    /// The Review card, every time.
    case manual
    /// No card — only on a known table, with an opt-in that covers the
    /// binding, and every guard of §0.6 holding at the moment of the act.
    case auto
}

public struct ActBinding: Sendable, Equatable {
    /// The engine that runs the act: `.claude`, the only one in 1.0 (D1).
    public let engine: EngineID
    /// The connector's display name as `init` reports it: `claude.ai Linear`.
    public let serverName: String
    /// The full `tool_name`: `mcp__claude_ai_Linear__save_issue`.
    public let toolName: String
    /// The table the binding was made from, `nil` for a learned tool —
    /// which is manual only (§0.3).
    public let knownTable: ActKnownTable?
    /// Every field the binding names, each with its class.
    public let fields: [ActField]
    /// The user's own name for the destination ("ENG triage"): what the card,
    /// What's sent and "may have happened — check …" say. Never sent.
    public let label: String
    /// What the user asked for; see the file header.
    public let mode: ActMode
    /// Every other server the discovery that made the binding listed, by
    /// name: the act process's first `deniedMcpServers` (M8 review
    /// PROCESS-1). Only a first guess — the act invariant still checks every
    /// `init`, and one free respawn refreshes the list from the process's own
    /// (P5) — so it only ever keeps more out. Empty for a binding made
    /// before the lists were kept, which then spends that respawn.
    public let otherServers: [String]
    /// Every other tool of the bound server that discovery listed, by exact
    /// name: the act process's first `--disallowedTools`, so its first
    /// `init` lists the bound tool alone (F7) and P5's respawn is left for
    /// drift. Each is a tool of the bound server, passing the CLI's naming
    /// rule (`recipeListProblems`).
    public let otherTools: [String]

    /// Internal: a binding outside GlintCore comes from `ActFields.bind` or
    /// the `actions.json` read, both after the rules.
    init(engine: EngineID, serverName: String, toolName: String, knownTable: ActKnownTable?,
         fields: [ActField], label: String, mode: ActMode, otherServers: [String] = [], otherTools: [String] = [])
    {
        self.engine = engine
        self.serverName = serverName
        self.toolName = toolName
        self.knownTable = knownTable
        self.fields = fields
        self.label = label
        self.mode = mode
        self.otherServers = otherServers
        self.otherTools = otherTools
    }

    // MARK: - What the act process keeps out (PROCESS-1)

    /// The most names a list holds: F7w's whole `init` had 216 tools across
    /// seven connectors.
    public static let maxRecipeListCount = 256
    /// The longest server name kept, in Unicode scalars.
    public static let maxServerNameScalars = 128

    /// The same binding with the lists the connect flow's discovery saw —
    /// `nil` when a name breaks `recipeListProblems`. The rules a field
    /// answers to are not touched, and neither is the auto opt-in's digest
    /// (`ActAutoOptIn.digest`), which covers what is sent and to whom: the
    /// lists only narrow what the act process loads.
    public func withRecipeLists(otherServers: [String], otherTools: [String]) -> ActBinding? {
        guard Self.recipeListProblems(serverName: serverName, toolName: toolName, otherServers: otherServers,
                                      otherTools: otherTools).isEmpty
        else { return nil }
        return ActBinding(engine: engine, serverName: serverName, toolName: toolName, knownTable: knownTable,
                          fields: fields, label: label, mode: mode, otherServers: otherServers,
                          otherTools: otherTools)
    }

    /// Which list, and where in it, breaks the rules: a list longer than
    /// `maxRecipeListCount` (index `nil`); a server name that is empty,
    /// longer than `maxServerNameScalars`, holds a control or hidden
    /// character, is the bound server's or is listed twice; a tool that is
    /// not one of the bound server's own (its prefix, the CLI's naming —
    /// `ActFields.toolPart`), is the bound tool or is listed twice. A tool
    /// that passes starts `mcp__`, so argv never reads it as a flag;
    /// GlintEngines' `ActTarget` checks each again (`ActNames
    /// .isSafeToolName`).
    public static func recipeListProblems(serverName: String, toolName: String, otherServers: [String],
                                          otherTools: [String]) -> [(list: String, index: Int?)]
    {
        var found: [(list: String, index: Int?)] = []
        if otherServers.count > maxRecipeListCount { found.append(("otherServers", nil)) }
        var servers: Set<String> = []
        for (index, name) in otherServers.enumerated() {
            let fits = !name.isEmpty && name.unicodeScalars.count <= maxServerNameScalars
                && !name.unicodeScalars.contains { $0.properties.generalCategory == .control }
                && !InvisibleCharacters.containsHidden(name) && name != serverName
            if !fits || !servers.insert(name).inserted { found.append(("otherServers", index)) }
        }
        if otherTools.count > maxRecipeListCount { found.append(("otherTools", nil)) }
        var tools: Set<String> = []
        for (index, name) in otherTools.enumerated() {
            let fits = ActFields.toolPart(of: name, server: serverName) != nil && name != toolName
            if !fits || !tools.insert(name).inserted { found.append(("otherTools", index)) }
        }
        return found
    }

    /// The model-filled fields' paths, in the binding's order: the keys the
    /// values turn must return, and `ActTarget.modelFilled`.
    public var modelFilledPaths: [ActFieldPath] {
        fields.filter(\.isModelFilled).map(\.path)
    }

    /// The fields left unset, for the card's "Not set: …".
    public var absentPaths: [ActFieldPath] {
        fields.filter { $0.fieldClass == .absent }.map(\.path)
    }

    /// The act message's constant input (S7, P3): every frozen literal at its
    /// path, each model-filled field's placeholder — its own name — at its
    /// path, nothing for an absent one. GlintEngines' `ActTarget` is made from
    /// it, and the gate holds the model's call to it byte for byte. `nil`
    /// only for fields whose paths cannot make one object — two at one place,
    /// or an array with a gap — which `ActFields.bind` never lets through.
    public var constantInput: JSONValue? {
        var root: JSONValue? = .object([:])
        for field in fields {
            let value: JSONValue
            switch field.fieldClass {
            case .modelFilled:
                guard let placeholder = field.path.placeholder else { return nil }
                value = .string(placeholder)
            case let .frozen(literal):
                value = literal
            case .absent:
                continue
            }
            root = Self.placing(value, at: field.path.components[...], in: root)
            guard root != nil else { return nil }
        }
        return root
    }

    /// The card's complete object for `values` — the constant with each
    /// placeholder replaced by its value — which `allow` sends as
    /// `updatedInput` and which replaces the model's input wholesale (L4a).
    /// `nil` unless `values` holds exactly the model-filled fields: one
    /// missing would reach the vendor as no field at all (P1), and one more
    /// has no place to go.
    public func input(with values: ActValues) -> JSONValue? {
        let filled = modelFilledPaths
        guard Set(values.strings.keys) == Set(filled), var object = constantInput else { return nil }
        for path in filled {
            guard let text = values[path], let next = path.replacing(in: object, with: .string(text)) else {
                return nil
            }
            object = next
        }
        return object
    }

    /// `tree` with `value` placed at `components`, making the objects and
    /// arrays on the way — `nil` when the place is taken, the way is not an
    /// object or array, or an index would leave a gap.
    private static func placing(_ value: JSONValue, at components: ArraySlice<ActFieldPath.Component>,
                                in tree: JSONValue?) -> JSONValue?
    {
        guard let first = components.first else {
            if case .none = tree { return value }
            return nil
        }
        let rest = components.dropFirst()
        switch first {
        case let .key(key):
            var members: [String: JSONValue]
            switch tree {
            case .none: members = [:]
            case let .object(existing)?: members = existing
            default: return nil
            }
            guard let placed = placing(value, at: rest, in: members[key]) else { return nil }
            members[key] = placed
            return .object(members)
        case let .index(index):
            var elements: [JSONValue]
            switch tree {
            case .none: elements = []
            case let .array(existing)?: elements = existing
            default: return nil
            }
            guard index >= 0, index <= elements.count else { return nil }
            // Typed, and `.none`: `JSONValue` is `ExpressibleByNilLiteral`, so an
            // untyped `… : nil` here is `.null` — a place taken, not a free one.
            let existing: JSONValue? = index < elements.count ? elements[index] : .none
            guard let placed = placing(value, at: rest, in: existing) else { return nil }
            if index < elements.count { elements[index] = placed } else { elements.append(placed) }
            return .array(elements)
        }
    }
}

// MARK: - In `actions.json`

/// What an action's reserved keys hold (`ActionsFile`).
enum ActBindingRead: Sendable, Equatable {
    /// No binding: every reserved key in the action is refused where it
    /// stands, as before M8.
    case none
    /// A binding, read from the action's reserved keys and passed by
    /// `ActFields`. A reserved key anywhere else in the action is still
    /// refused.
    case binding(ActBinding)
    /// The reserved keys hold a binding the rules refuse: every reason, at
    /// its path, never a value.
    case refused([ActionsIssue])
}

// `ActBinding.read`, which `ActionsFile` calls, and the writing back are in
// `ActBinding+File.swift`.

