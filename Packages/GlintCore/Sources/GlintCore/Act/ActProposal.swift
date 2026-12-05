//  ActProposal.swift — what Claude proposed in an act conversation, as a
//  binding (the owner's block of 2026-11-12; the build spec §1.3).
//
//  An act conversation has no table and no file to bind from: Claude saw the
//  selection, chose the tool and the place, and wrote the values itself; its
//  held call is the first anyone sees of the input. `held` reads that call
//  into an ordinary `ActBinding` — strings off the identity list editable,
//  everything else fixed — so the sanitiser, the card and `fit` at the commit
//  run unchanged. `ActBinding.typed` is internal to GlintCore, and only this
//  file calls it.
//
//  EACH ENGINE'S CARD (lane N of acting with ChatGPT; the owner's DC2 of
//  2026-12-01, OWNER-CHECKS 721). The engine is an input, and decides how much
//  of the call the card may edit (`Editing.of`): Claude's allow carries the
//  card's object as `updatedInput` (L1), so its strings off the identity list
//  are editable, as above. Codex's answer is accept or decline, and the tool
//  runs with the model's own arguments (the draft T44), so on ChatGPT EVERY
//  LEAF IS FIXED: nothing on the card can be edited, the card's object is the
//  call's arguments exactly, a hidden character anywhere refuses the call —
//  nothing is stripped, so nothing hidden may stand on the card — and the
//  sanitiser reads every leaf and rewrites none (`ActSanitiser.sanitise(_:
//  sentSelection:typedPrompt:)`). A change goes by typing, as on Claude. ChatGPT's
//  connection is Codex's connector name as it is, its tool Codex's name for
//  it (`ActToolRef`), and it has no known table in 1.0: its tools are learned
//  tools.

import Foundation

public struct ActProposal: Sendable, Equatable {
    public enum Problem: Error, Sendable, Equatable {
        case notAnObject, hiddenCharacters, cannotBind, connectionNameUnusable
    }

    /// The call's engine, the known table if the tool has one, the
    /// connection's name as the label, manual, no recipe lists.
    public let binding: ActBinding
    /// The editable leaves, in canonical leaf order (sorted keys, ascending
    /// indices). Empty when Claude wrote no string the card may edit, and
    /// always on ChatGPT, whose card edits nothing.
    public let contentPaths: [ActFieldPath]
    /// The tool's own name, after its server's prefix: `save_issue`. On
    /// ChatGPT, Codex's name for the tool.
    public let toolPart: String
    /// What Claude wrote in each editable leaf, before the sanitiser — the
    /// card's values go through `ActSanitiser.sanitise` first.
    public let values: ActValues

    // MARK: - A conversation's held call (the owner's block of 2026-11-12)

    /// What Claude proposed in a conversation, as a binding (the build spec
    /// §1.3) — or the first thing that rules it out. **Claude chose the tool,
    /// the place and the values**, so nothing is refused for where a value
    /// sits; what the rules decide is what the card lets the user EDIT and
    /// what it holds FIXED:
    ///
    ///   - a leaf that is a string, has a last key (`path.placeholder`) and is
    ///     off the identity deny-list (`ActFields.isOnIdentityDenyList`) is
    ///     editable: its text is in `values`, and the constant holds its
    ///     placeholder;
    ///   - every other leaf is fixed at what Claude wrote — numbers, booleans,
    ///     a string at an array index, and every identity-looking string (an
    ///     id, a team, a channel, an assignee, `to`, a url…) — shown read-only,
    ///     and changed only by typing a change.
    ///
    /// A hidden character in a fixed leaf, or in any key, refuses the call:
    /// the vendor would receive bytes the card cannot show. In an editable
    /// leaf it does not: the sanitiser strips it, and the card counts it. An
    /// empty object is a call with nothing to show but its tool.
    ///
    /// Claude's held call: `held(engine: .claude, …)`, which this has always
    /// been.
    public static func held(serverName: String, toolName: String, input: JSONValue)
        -> Result<ActProposal, Problem>
    {
        held(engine: .claude, serverName: serverName, toolName: toolName, input: input)
    }

    /// How much of a held call its card lets the user edit: the engine's
    /// alone, never a call's (`of`).
    public enum Editing: Sendable, Equatable {
        /// Claude's: every string off the identity list, as `held` says.
        case content
        /// ChatGPT's in 1.0 (DC2 of 2026-12-01): nothing. Every leaf is fixed
        /// at what ChatGPT wrote, and a hidden character anywhere refuses.
        case none

        /// What `engine`'s card edits. A switch with no `default`, so another
        /// engine decides this when it is added.
        public static func of(_ engine: EngineID) -> Editing {
            switch engine {
            case .claude: .content
            case .chatgpt: .none
            }
        }
    }

    /// `engine`'s held call, as a binding (the file's header): Claude's
    /// exactly as `held(serverName:toolName:input:)` reads it; ChatGPT's with
    /// every leaf fixed, Codex's connector name as the label, Codex's tool
    /// name, and no known table.
    public static func held(engine: EngineID, serverName: String, toolName: String, input: JSONValue)
        -> Result<ActProposal, Problem>
    {
        let editing = Editing.of(engine)
        guard input.objectValue != nil else { return .failure(.notAnObject) }
        guard !keysHideCharacters(input) else { return .failure(.hiddenCharacters) }
        var fields: [ActField] = []
        var editable: [ActFieldPath] = []
        var values = ActValues()
        for (path, value) in leaves(of: input) {
            if editing == .content, case let .string(text) = value, isContent(path) {
                editable.append(path)
                values[path] = text
                fields.append(ActField(path: path, fieldClass: .modelFilled, kind: .string))
                continue
            }
            guard !ActFields.hidesCharacters(value) else { return .failure(.hiddenCharacters) }
            fields.append(ActField(path: path, fieldClass: .frozen(value), kind: ActFields.kind(of: value)))
        }
        let label = connectionName(serverName, engine: engine)
        guard ActFields.isLabel(label) else { return .failure(.connectionNameUnusable) }
        guard let tool = ActToolRef(engine: engine, connection: serverName, tool: toolName) else {
            return .failure(.cannotBind)
        }
        let binding = ActBinding.typed(engine: engine, serverName: serverName, toolName: toolName,
                                       knownTable: knownTable(engine: engine, serverName: serverName,
                                                              toolName: toolName),
                                       fields: fields, label: label)
        guard binding.constantInput != nil else { return .failure(.cannotBind) }
        return .success(ActProposal(binding: binding, contentPaths: editable, toolPart: tool.toolPart, values: values))
    }

    /// What this call's card edits: its engine's (`Editing.of`).
    public var editing: Editing {
        Editing.of(binding.engine)
    }

    /// The strings Claude's card would let the user edit — a string leaf with
    /// a last key, off the identity list — where this card holds them FIXED:
    /// empty on Claude, whose card edits every one (they are `values`); with
    /// every leaf fixed, the text the caps still hold, refused and never cut
    /// (`ActSanitiser.sanitise(_:sentSelection:typedPrompt:)`).
    public var fixedContent: ActValues {
        var found = ActValues()
        for field in binding.fields where Self.isContent(field.path) {
            if case let .string(text)? = field.frozenValue { found[field.path] = text }
        }
        return found
    }

    /// A leaf whose string Claude's card edits: a last key, off the identity
    /// list.
    private static func isContent(_ path: ActFieldPath) -> Bool {
        path.placeholder != nil && !ActFields.isOnIdentityDenyList(path)
    }

    /// Claude's tables for Claude's names; none for ChatGPT in 1.0 — each
    /// engine's tables are after 1.0, and until then its tools are learned
    /// tools, which get the strictest card.
    private static func knownTable(engine: EngineID, serverName: String, toolName: String) -> ActKnownTable? {
        switch engine {
        case .claude: ActKnownTable(serverName: serverName, toolName: toolName)
        case .chatgpt: nil
        }
    }

    /// Every URL and address in the fixed string leaves, in leaf order, each
    /// once: what keeps a held write on the card however the user set its
    /// tool (the spec's §0.4 and §6, `ActAlways`) — a recipient, a link or a
    /// webhook the card shows read-only.
    public var frozenAddresses: [String] {
        var found: [String] = []
        for field in binding.fields {
            guard case let .string(text)? = field.frozenValue else { continue }
            for address in Self.addresses(in: text) where !found.contains(address) {
                found.append(address)
            }
        }
        return found
    }

    /// Every URL and email address in `text`, as the sanitiser's bare
    /// scanners find them (`ActScan.urlRanges`, `ActScan.emailEnd`) — which
    /// err towards finding too much: `notes.txt` is a domain to them. In order,
    /// each once. A lookup's step shows what this finds in its input.
    public static func addresses(in text: String) -> [String] {
        let s = Array(text.unicodeScalars)
        var found: [String] = []
        func add(_ range: Range<Int>) {
            let address = ActScan.text(s[range])
            if !found.contains(address) { found.append(address) }
        }
        let urls = ActScan.urlRanges(s)
        var inURL = [Bool](repeating: false, count: s.count)
        for range in urls {
            for index in range { inURL[index] = true }
        }
        var items: [Range<Int>] = urls
        let localEnds = ActScan.localPartEnds(s)
        var index = 0
        while index < s.count {
            if !inURL[index], let end = ActScan.emailEnd(s, at: index, localEnds: localEnds) {
                items.append(index ..< end)
                index = end
            } else {
                index += 1
            }
        }
        for range in items.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            add(range)
        }
        return found
    }

    /// Whether any key of `value`, at any depth, holds a hidden character.
    private static func keysHideCharacters(_ value: JSONValue) -> Bool {
        switch value {
        case let .object(members):
            members.contains { ActFields.hidesCharacters(in: $0.key) || keysHideCharacters($0.value) }
        case let .array(elements):
            elements.contains(where: keysHideCharacters)
        case .string, .null, .bool, .int, .double:
            false
        }
    }

    /// Every leaf of `input`, in canonical order: sorted keys, ascending
    /// indices. An empty object or array below the top is itself a leaf.
    public static func leaves(of input: JSONValue) -> [(path: ActFieldPath, value: JSONValue)] {
        var found: [(path: ActFieldPath, value: JSONValue)] = []
        func walk(_ value: JSONValue, at path: [ActFieldPath.Component]) {
            switch value {
            case let .object(members) where !members.isEmpty:
                for key in members.keys.sorted() {
                    if let member = members[key] { walk(member, at: path + [.key(key)]) }
                }
            case let .array(elements) where !elements.isEmpty:
                for (index, element) in elements.enumerated() { walk(element, at: path + [.index(index)]) }
            default:
                if !path.isEmpty { found.append((ActFieldPath(path), value)) }
            }
        }
        walk(input, at: [])
        return found
    }

    /// `Linear` for `claude.ai Linear`: the connection as the user says it. A
    /// server not named for an account connector is shown as it is.
    public static func connectionName(_ serverName: String) -> String {
        let prefix = "claude.ai "
        guard serverName.hasPrefix(prefix), serverName.count > prefix.count else { return serverName }
        return String(serverName.dropFirst(prefix.count))
    }

    /// The connection as the user says it, as `engine` lists it: Claude's
    /// less `claude.ai ` (`connectionName(_:)`); ChatGPT's connector name as
    /// Codex gives it.
    public static func connectionName(_ connection: String, engine: EngineID) -> String {
        switch engine {
        case .claude: connectionName(connection)
        case .chatgpt: connection
        }
    }
}

extension ActBinding {
    /// Slack's message rules hold for a held call as for a bound one, with or
    /// without a table for the tool — on each engine by its own names (the
    /// build plan's D3): Claude's account connector `claude.ai Slack`, as it
    /// always has been; ChatGPT's connector name `Slack`, in any case, since
    /// Codex lists it as the app names itself and no table says more. A
    /// switch with no `default`, so another engine decides this when it is
    /// added. It decides the sanitiser's reading (Slack's entities, S0 and
    /// S5), Slack's message cap, and on ChatGPT the withheld line's Slack
    /// reason (`ActSanitiserReport.Withheld.slack`).
    public var isSlack: Bool {
        switch engine {
        case .claude:
            knownTable?.serverName == ActKnownTable.slackSendMessage.serverName
                || serverName == ActKnownTable.slackSendMessage.serverName
        case .chatgpt:
            serverName.lowercased() == Self.chatGPTSlackConnection.lowercased()
        }
    }

    /// Slack's connector, as ChatGPT names it (the act fake's and the act
    /// probe's listing; OWNER-CHECKS 705).
    public static let chatGPTSlackConnection = "Slack"

    /// A binding from a held call. Only `ActProposal.held` makes one: it holds
    /// the input to its own rules rather than `ActFields.bind`'s, which refuse
    /// nested paths and names off the content allowlist.
    static func typed(engine: EngineID, serverName: String, toolName: String, knownTable: ActKnownTable?,
                      fields: [ActField], label: String) -> ActBinding
    {
        ActBinding(engine: engine, serverName: serverName, toolName: toolName, knownTable: knownTable, fields: fields,
                   label: label, mode: .manual)
    }
}
