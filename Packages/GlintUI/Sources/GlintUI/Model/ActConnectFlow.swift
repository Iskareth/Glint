//  ActConnectFlow.swift — Settings › Actions' "Connect an action to a tool"
//  (M8 lane C; the design's §0.3; DESIGN decision 195).
//
//  The flow, step by step, each saying what it costs:
//
//    1. DISCOVERY — free, `/clear` only: the account connectors claude.ai
//       lists, each with its state; nothing the user did not connect there.
//    2. A CONNECTOR, then A TOOL — only tools Glint may bind: a known table's
//       (Linear's `save_issue`, Notion's `notion-create-pages`, Slack's two),
//       or a learned one whose name passes §0.3's rule (`ActFields
//       .toolMayBeBound`). The rest are counted, never offered.
//    3. LEARN THE FIELDS — for a tool with no table only, and only when the
//       user asks: the screen says first that it runs one small Claude turn
//       on their plan and that Glint refuses the call it makes.
//    4. THE FIELDS — each one: filled from the selection (only where
//       `ActFields.mayBeModelFilled` allows), a value the user types, or not
//       sent. A known table decides most of them itself.
//    5. THE LABEL and the chip's title.
//    6. THE MODE — manual, or auto for a known table only, with residue
//       sentence 6 beside it and, for a tool that sends at once, the second
//       confirmation "Sends without review to <label> as you".
//
//  Then `ActFields.bind` — the one way a binding is made — and the save.
//  Every rule here is GlintCore's or this value's; App only runs discovery
//  and learn on the act session and writes what is bound
//  (`ActConnectActions`). GlintEngines' `DiscoveredServer` and `ActRules
//  .LearnedField` reach this value as `Connector` and `ActToolField`.

import Foundation
import GlintCore

/// A field a learned tool's example call carried: its name and JSON type,
/// never its value (S8).
public struct ActToolField: Sendable, Equatable {
    public let name: String
    public let kind: ActFieldKind

    public init(name: String, kind: ActFieldKind) {
        self.name = name
        self.kind = kind
    }
}

public struct ActConnectFlow: Sendable, Equatable {
    /// One connector as discovery listed it (GlintEngines'
    /// `DiscoveredServer`).
    public struct Connector: Sendable, Equatable, Identifiable {
        public let name: String
        public let status: String?
        public let tools: [String]
        /// Connected, unambiguous, every tool name safe (S18).
        public let bindable: Bool

        public init(name: String, status: String?, tools: [String], bindable: Bool) {
            self.name = name
            self.status = status
            self.tools = tools
            self.bindable = bindable
        }

        public var id: String { name }
    }

    /// A tool the user may choose.
    public struct Tool: Sendable, Equatable, Identifiable {
        public let toolName: String
        /// The tool's own name, after its server's prefix.
        public let shortName: String
        /// Glint's table for it, if it has one: no learn step, and auto may
        /// be offered.
        public let knownTable: ActKnownTable?

        public var id: String { toolName }
    }

    /// How one field is sent.
    public enum Choice: Sendable, Equatable, Hashable {
        /// Written from the selection by the values turn, sanitised, shown
        /// editable on the card.
        case fromSelection
        /// A literal the user types now, sent exactly as typed every time.
        case value
        /// Never sent.
        case notSent
    }

    /// One field of the binding being made.
    public struct FieldRow: Sendable, Equatable, Identifiable {
        public let path: ActFieldPath
        public let kind: ActFieldKind
        /// What the user may choose for it.
        public let choices: [Choice]
        public var choice: Choice
        /// The literal typed for `.value`.
        public var value: String
        /// A known table's fixed literal: shown, never chosen.
        public let fixed: JSONValue?
        /// A known table's field that must be set (Linear's `team`).
        public let required: Bool

        public var id: String { path.description }
    }

    /// The binding being made.
    public struct Draft: Sendable, Equatable {
        public let serverName: String
        public let toolName: String
        public let knownTable: ActKnownTable?
        public var rows: [FieldRow]
        /// The destination's name, the user's own: `ENG triage`.
        public var label: String
        /// The chip's title: `File in Linear`.
        public var title: String
        public var mode: ActMode
        /// "Sends without review to <label> as you", for a tool that sends
        /// at once, in auto.
        public var sendConfirmed: Bool
        /// What the last save found wrong, as sentences.
        public var problems: [String]

        /// Auto is offered for a known table only (§0.3, §0.6).
        public var offersAuto: Bool { knownTable != nil }
        /// The second confirmation is asked for a tool that posts at once.
        public var needsSendConfirmation: Bool { mode == .auto && knownTable?.sendsAtOnce == true }
    }

    public enum Step: Sendable, Equatable {
        /// Discovery is running: free, `/clear` only.
        case discovering
        /// Discovery or learning failed, or a tool cannot be bound: one
        /// sentence, and the way back.
        case failed(String)
        /// The connectors, and how many other servers loaded (never offered).
        case connectors([Connector], otherServers: Int)
        /// The tools of one connector Glint may bind, and how many it may
        /// not.
        case tools(Connector, [Tool], notBindable: Int)
        /// A tool with no table: the cost said before anything is spent.
        case learnOffer(Connector, Tool)
        /// The one small turn is running.
        case learning(Connector, Tool)
        /// Claude may have run the tool with example values (§0.3): the
        /// sentence, and nothing more from this learn.
        case learnViolation(String)
        /// The fields, the label, the title and the mode.
        case draft(Draft)
        /// `ActFields.bind` passed and the action is being written.
        case saving
        /// Written: `actions.json` holds it, the chips have it.
        case saved(title: String)
    }

    public var step: Step

    public init(step: Step = .discovering) {
        self.step = step
    }

    // MARK: - Steps

    /// Discovery answered.
    public mutating func showConnectors(_ connectors: [Connector], otherServers: Int) {
        step = .connectors(connectors, otherServers: otherServers)
    }

    /// The user chose a connector: the tools Glint may bind on it. A
    /// connector that is not bindable offers nothing.
    public mutating func choose(_ connector: Connector) {
        guard connector.bindable else {
            step = .failed(Copy.ActConnect.connectorNotBindable(connector))
            return
        }
        var tools: [Tool] = []
        var refused = 0
        for name in connector.tools {
            let table = ActKnownTable(serverName: connector.name, toolName: name)
            if table != nil || ActFields.toolMayBeBound(serverName: connector.name, toolName: name) {
                tools.append(Tool(toolName: name, shortName: Copy.Act.toolPart(name, serverName: connector.name),
                                  knownTable: table))
            } else {
                refused += 1
            }
        }
        // Known tables first: they need no learn turn.
        tools.sort { ($0.knownTable == nil ? 1 : 0, $0.shortName) < ($1.knownTable == nil ? 1 : 0, $1.shortName) }
        step = .tools(connector, tools, notBindable: refused)
    }

    /// The user chose a tool: a known table goes straight to its fields; a
    /// learned one says what learning costs first.
    public mutating func choose(_ tool: Tool, of connector: Connector) {
        if let table = tool.knownTable {
            step = .draft(Self.draft(table: table))
        } else {
            step = .learnOffer(connector, tool)
        }
    }

    /// The user asked to learn: the turn runs.
    public mutating func learning() {
        guard case let .learnOffer(connector, tool) = step else { return }
        step = .learning(connector, tool)
    }

    /// The learn answered with the example call's fields.
    public mutating func learned(_ fields: [ActToolField]) {
        guard case let .learning(connector, tool) = step else { return }
        step = .draft(Self.draft(serverName: connector.name, toolName: tool.toolName, learned: fields))
    }

    /// The learn refused, or may have run the tool.
    public mutating func learnEnded(_ sentence: String, violation: Bool) {
        guard case .learning = step else { return }
        step = violation ? .learnViolation(sentence) : .failed(sentence)
    }

    // MARK: - The draft

    /// A known table's draft: its rows, each with the choices its rule
    /// allows (`ActKnownTable.Row.Rule`).
    public static func draft(table: ActKnownTable) -> Draft {
        let rows = table.rows.map { row -> FieldRow in
            switch row.rule {
            case .modelFilled:
                FieldRow(path: row.path, kind: row.kind, choices: [.fromSelection], choice: .fromSelection,
                         value: "", fixed: nil, required: true)
            case let .userFrozen(required):
                FieldRow(path: row.path, kind: row.kind, choices: required ? [.value] : [.value, .notSent],
                         choice: required ? .value : .notSent, value: "", fixed: nil, required: required)
            case let .fixed(literal):
                FieldRow(path: row.path, kind: row.kind, choices: [], choice: .value, value: "",
                         fixed: literal, required: true)
            case .absent:
                FieldRow(path: row.path, kind: row.kind, choices: [.notSent], choice: .notSent, value: "",
                         fixed: nil, required: false)
            }
        }
        return Draft(serverName: table.serverName, toolName: table.toolName, knownTable: table, rows: rows,
                     label: "", title: "", mode: .manual, sendConfirmed: false, problems: [])
    }

    /// A learned tool's draft: every field may be a typed value or not sent;
    /// only the ones `ActFields.mayBeModelFilled` allows may come from the
    /// selection, and those start there. Every other starts not sent — a
    /// learned example never pre-fills a value (S8).
    public static func draft(serverName: String, toolName: String, learned: [ActToolField]) -> Draft {
        let rows = learned.map { field -> FieldRow in
            let path = ActFieldPath(key: field.name)
            let fillable = ActFields.mayBeModelFilled(path, kind: field.kind, knownTable: nil)
            return FieldRow(path: path, kind: field.kind,
                            choices: (fillable ? [.fromSelection] : []) + [.value, .notSent],
                            choice: fillable ? .fromSelection : .notSent, value: "", fixed: nil, required: false)
        }
        return Draft(serverName: serverName, toolName: toolName, knownTable: nil, rows: rows, label: "",
                     title: "", mode: .manual, sendConfirmed: false, problems: [])
    }

    /// Changes the draft in place, if the flow is on it.
    public mutating func editDraft(_ change: (inout Draft) -> Void) {
        guard case var .draft(draft) = step else { return }
        change(&draft)
        // Auto is never kept for a learned tool, and the send confirmation
        // never outlives the auto it was for.
        if !draft.offersAuto { draft.mode = .manual }
        if draft.mode == .manual { draft.sendConfirmed = false }
        step = .draft(draft)
    }
}

extension ActConnectFlow.Draft {
    /// The fields `ActFields.bind` is asked for, or the sentences saying why
    /// a typed value is not one the field can take. A choice the row does
    /// not offer is refused, never taken.
    public func bindingFields() -> Result<[ActField], ActDraftProblems> {
        var fields: [ActField] = []
        var problems: [String] = []
        for row in rows {
            if let fixed = row.fixed {
                fields.append(ActField(path: row.path, fieldClass: .frozen(fixed), kind: row.kind))
                continue
            }
            guard row.choices.contains(row.choice) else {
                problems.append(Copy.ActConnect.choiceNotOffered(row.path))
                continue
            }
            switch row.choice {
            case .fromSelection:
                fields.append(ActField(path: row.path, fieldClass: .modelFilled, kind: row.kind))
            case .notSent:
                fields.append(ActField(path: row.path, fieldClass: .absent, kind: row.kind))
            case .value:
                guard let literal = ActConnectFlow.literal(row.value, kind: row.kind) else {
                    problems.append(Copy.ActConnect.valueNotOfKind(row.path, kind: row.kind))
                    continue
                }
                fields.append(ActField(path: row.path, fieldClass: .frozen(literal), kind: row.kind))
            }
        }
        if mode == .auto, knownTable?.sendsAtOnce == true, !sendConfirmed {
            problems.append(Copy.ActConnect.sendNotConfirmed(label))
        }
        return problems.isEmpty ? .success(fields) : .failure(ActDraftProblems(sentences: problems))
    }
}

/// Why a draft's fields cannot be bound as they are: one sentence each.
public struct ActDraftProblems: Error, Sendable, Equatable {
    public let sentences: [String]

    public init(sentences: [String]) {
        self.sentences = sentences
    }
}

extension ActConnectFlow {
    /// A typed literal as the JSON the field takes: a string as typed; a
    /// number, `true` or `false`, or JSON for an object, an array or null.
    /// `nil` when the text is not one; an empty string is never a value.
    public static func literal(_ text: String, kind: ActFieldKind) -> JSONValue? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch kind {
        case .string:
            return text.isEmpty || ActFields.hidesCharacters(in: text) ? nil : .string(text)
        case .number:
            if let integer = Int64(trimmed) { return .int(integer) }
            if let double = Double(trimmed), double.isFinite { return .double(double) }
            return nil
        case .boolean:
            switch trimmed {
            case "true": return .bool(true)
            case "false": return .bool(false)
            default: return nil
            }
        case .object, .array, .null:
            guard let data = trimmed.data(using: .utf8),
                  let parsed = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]),
                  let value = JSONValue(foundation: parsed)
            else { return nil }
            switch (kind, value) {
            case (.object, .object), (.array, .array), (.null, .null): return value
            default: return nil
            }
        }
    }
}
