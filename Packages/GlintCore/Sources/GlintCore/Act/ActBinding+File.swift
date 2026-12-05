//  ActBinding+File.swift — an act binding in `actions.json`, read and
//  written (M8 design §0.3, §0.6; PLAN §3.4's reserved keys).
//
//  A binding lives on the action it belongs to, in two of the keys v1
//  reserved for act mode:
//
//      "tool": { "engine": "claude", "server": "claude.ai Linear",
//                "name": "mcp__claude_ai_Linear__save_issue",
//                "table": "linear.save_issue.create",
//                "label": "ENG triage", "mode": "manual" },
//      "fields": [
//        { "path": ["title"], "class": "modelFilled", "kind": "string" },
//        { "path": ["team"], "class": "frozen", "kind": "string",
//          "value": "ENG" } ]
//
//  `table` is absent for a learned tool; `mode` is `manual` when absent; a
//  path is keys and indices from the top (`["pages", 0, "content"]`). A
//  known table's absent and fixed rows need not be written: the table
//  supplies them, and Glint writes only the rest. `otherServers` and
//  `otherTools`, when there are any, are what the discovery that made the
//  binding listed besides it — names only, never a url or an id — which the
//  act process keeps out from its first spawn (M8 review PROCESS-1):
//
//      "tool": { …, "mode": "manual",
//                "otherServers": ["claude.ai Notion"],
//                "otherTools": ["mcp__claude_ai_Linear__list_issues"] }
//
//  The third reserved key, `extractionPrompt`, stays refused wherever it
//  stands: the values turn's instruction is the action's own `prompt`, held
//  to T15 like every template (`PromptBuilder.actValuesRequest`'s
//  `instruction`), so a second, unchecked one has no place.
//
//  The file is the user's and may have come from anywhere (T15), so what it
//  holds is read strictly and then passed through the same rules the
//  binding screen uses (`ActFields.bind`): a binding the rules refuse loads
//  nothing, and every reason is reported at its path. Like every load
//  report, it holds paths and plain key names, never a value: a field path
//  whose keys are not plain names is reported as no path at all. And `mode:
//  auto` in the file is only a request — auto needs an opt-in stored
//  outside it (`ActAutoOptIn`), so a copied or edited file is manual.

import Foundation

extension ActBinding {
    /// The keys of `tool`.
    static let toolKeys: Set<String> = ["engine", "server", "name", "table", "label", "mode", "otherServers",
                                        "otherTools"]
    /// The keys of one field.
    static let fieldKeys: Set<String> = ["path", "class", "kind", "value"]

    /// Reads the binding in `object`'s reserved keys at `path`: `.none` when
    /// the action has no `tool`, so every reserved key is refused where it
    /// stands, exactly as v1 refused it.
    static func read(_ object: [String: Any], at path: String) -> ActBindingRead {
        guard let tool = object["tool"] else { return .none }
        var file = ActBindingReader(actionPath: path)
        if object["extractionPrompt"] != nil {
            file.fail(path + ".extractionPrompt", .reservedKey("extractionPrompt"))
        }
        if let model = object["model"] as? String, !(model == "claude" || model.hasPrefix("claude:")) {
            file.fail(path + ".model", .actBinding(.engineNotSupported))
        }
        guard let read = file.binding(tool: tool, fields: object["fields"]) else { return .refused(file.issues) }
        let verdict = ActFields.bind(engine: read.engine, serverName: read.server, toolName: read.name,
                                     knownTable: read.table, fields: read.fields, label: read.label, mode: read.mode)
        switch verdict {
        case let .bindable(binding):
            // The lists are Glint's own, written at binding time: one name
            // the rules refuse refuses the binding, at its place, and never
            // in the report's words (`recipeListProblems`).
            for problem in ActBinding.recipeListProblems(serverName: binding.serverName, toolName: binding.toolName,
                                                         otherServers: read.otherServers,
                                                         otherTools: read.otherTools)
            {
                let list = file.toolPath + "." + problem.list
                file.fail(problem.index.map { "\(list)[\($0)]" } ?? list, .notARecipeName)
            }
            guard file.issues.isEmpty,
                  let listed = binding.withRecipeLists(otherServers: read.otherServers, otherTools: read.otherTools)
            else { return .refused(file.issues) }
            return .binding(listed)
        case let .refused(problems):
            for problem in problems {
                file.fail(file.issuePath(for: problem, read: read), .actBinding(Self.plain(problem)))
            }
            return .refused(file.issues)
        }
    }

    /// `problem` with any field path whose keys are not plain names emptied:
    /// the load report never carries text of the file's.
    static func plain(_ problem: ActFieldsProblem) -> ActFieldsProblem {
        func plain(_ path: ActFieldPath) -> ActFieldPath {
            let isPlain = path.components.allSatisfy { component in
                if case let .key(key) = component { return ActionsIssue.displayKey(key) != nil }
                return true
            }
            return isPlain ? path : ActFieldPath([])
        }
        switch problem {
        case let .notModelFillable(path): return .notModelFillable(plain(path))
        case let .notAString(path): return .notAString(plain(path))
        case let .fieldListedTwice(path): return .fieldListedTwice(plain(path))
        case let .badFieldName(path): return .badFieldName(plain(path))
        case let .missingField(path): return .missingField(plain(path))
        case let .fieldNotAllowed(path): return .fieldNotAllowed(plain(path))
        case let .hiddenCharacters(path): return .hiddenCharacters(plain(path))
        case .toolNotBindable, .engineNotSupported, .tableMismatch, .upsertID, .autoNotAllowed, .badLabel:
            return problem
        }
    }

    // MARK: - Writing

    /// The reserved keys `ActionsFile.encode` writes for this binding, in
    /// order, each value as JSON text: `tool` on one line, `fields` one field
    /// to a line. A known table's absent and fixed rows are left to the
    /// table.
    func encodedKeys(indent: String) -> [(String, String)] {
        var tool: [(String, String)] = [
            ("engine", Self.quoted(engine.rawValue)), ("server", Self.quoted(serverName)),
            ("name", Self.quoted(toolName)),
        ]
        if let knownTable { tool.append(("table", Self.quoted(knownTable.rawValue))) }
        tool += [("label", Self.quoted(label)), ("mode", Self.quoted(mode.rawValue))]
        for (key, names) in [("otherServers", otherServers), ("otherTools", otherTools)] where !names.isEmpty {
            tool.append((key, "[" + names.map(Self.quoted).joined(separator: ", ") + "]"))
        }
        let toolText = "{" + tool.map { "\(Self.quoted($0.0)): \($0.1)" }.joined(separator: ", ") + "}"

        let written = fields.filter { field in
            guard let row = knownTable?.rows.first(where: { $0.path == field.path }) else { return true }
            if case .fixed = row.rule { return false }
            return field.fieldClass != .absent
        }
        var lines: [String] = []
        for field in written {
            var parts = [("path", Self.encoded(field.path)), ("class", Self.quoted(Self.className(field.fieldClass))),
                         ("kind", Self.quoted(field.kind.rawValue))]
            if let value = field.frozenValue, let text = value.encoded() { parts.append(("value", text)) }
            lines.append(indent + "  {" + parts.map { "\(Self.quoted($0.0)): \($0.1)" }.joined(separator: ", ") + "}")
        }
        let fieldsText = lines.isEmpty ? "[]" : "[\n" + lines.joined(separator: ",\n") + "\n" + indent + "]"
        return [("tool", toolText), ("fields", fieldsText)]
    }

    static func className(_ fieldClass: ActFieldClass) -> String {
        switch fieldClass {
        case .modelFilled: "modelFilled"
        case .frozen: "frozen"
        case .absent: "absent"
        }
    }

    static func encoded(_ path: ActFieldPath) -> String {
        "[" + path.components.map { component in
            switch component {
            case let .key(key): quoted(key)
            case let .index(index): String(index)
            }
        }.joined(separator: ", ") + "]"
    }

    static func quoted(_ text: String) -> String {
        JSONValue.string(text).encoded() ?? "\"\""
    }
}

/// What the file's `tool` and `fields` hold, typed, before the rules.
struct ActBindingFile {
    let engine: EngineID
    let server: String
    let name: String
    let table: ActKnownTable?
    let label: String
    let mode: ActMode
    let fields: [ActField]
    let otherServers: [String]
    let otherTools: [String]
}

/// Reads `tool` and `fields`, collecting every issue on the way.
struct ActBindingReader {
    let actionPath: String
    var issues: [ActionsIssue] = []

    var toolPath: String { actionPath + ".tool" }
    var fieldsPath: String { actionPath + ".fields" }

    mutating func fail(_ path: String, _ problem: ActionsProblem) {
        issues.append(ActionsIssue(severity: .error, path: path, problem: problem))
    }

    /// The typed binding, or `nil` with the issues recorded.
    mutating func binding(tool: Any, fields: Any?) -> ActBindingFile? {
        let before = issues.count
        guard let toolObject = tool as? [String: Any] else {
            fail(toolPath, .wrongType(expected: .object))
            _ = readFields(fields)
            return nil
        }
        for key in toolObject.keys.sorted() where !ActBinding.toolKeys.contains(key) {
            fail(ActionsIssue.path(toolPath, key: key), .unknownKey(ActionsIssue.displayKey(key)))
        }
        var engine: EngineID?
        if let engineName = string(toolObject, "engine", at: toolPath, required: true) {
            engine = EngineID(rawValue: engineName)
            if engine == nil { fail(toolPath + ".engine", .unknownEngine) }
        }
        let server = string(toolObject, "server", at: toolPath, required: true)
        let name = string(toolObject, "name", at: toolPath, required: true)
        let label = string(toolObject, "label", at: toolPath, required: true)
        var table: ActKnownTable?
        if let id = string(toolObject, "table", at: toolPath, required: false) {
            table = ActKnownTable(rawValue: id)
            if table == nil { fail(toolPath + ".table", .actBinding(.tableMismatch)) }
        }
        var mode = ActMode.manual
        if let raw = string(toolObject, "mode", at: toolPath, required: false) {
            if let parsed = ActMode(rawValue: raw) {
                mode = parsed
            } else {
                fail(toolPath + ".mode", .unknownActValue(expected: ActMode.allCases.map(\.rawValue)))
            }
        }
        let otherServers = names(toolObject, "otherServers")
        let otherTools = names(toolObject, "otherTools")
        let fieldList = readFields(fields)
        guard issues.count == before, let engine, let server, let name, let label, let fieldList, let otherServers,
              let otherTools
        else { return nil }
        return ActBindingFile(engine: engine, server: server, name: name, table: table, label: label, mode: mode,
                              fields: fieldList, otherServers: otherServers, otherTools: otherTools)
    }

    /// `otherServers` or `otherTools`: absent is none; otherwise an array of
    /// strings, each checked by the rules once the binding is (`read`).
    private mutating func names(_ object: [String: Any], _ key: String) -> [String]? {
        guard let value = object[key] else { return [] }
        let path = toolPath + "." + key
        guard let list = value as? [Any] else {
            fail(path, .wrongType(expected: .array))
            return nil
        }
        var names: [String] = []
        for (index, element) in list.enumerated() {
            guard let name = element as? String else {
                fail("\(path)[\(index)]", .wrongType(expected: .string))
                return nil
            }
            names.append(name)
        }
        return names
    }

    private mutating func string(_ object: [String: Any], _ key: String, at path: String, required: Bool) -> String? {
        guard let value = object[key] else {
            if required { fail(path, .missingKey(key)) }
            return nil
        }
        guard let text = value as? String else {
            fail(path + "." + key, .wrongType(expected: .string))
            return nil
        }
        return text
    }

    private mutating func readFields(_ value: Any?) -> [ActField]? {
        guard let value else {
            fail(actionPath, .missingKey("fields"))
            return nil
        }
        guard let list = value as? [Any] else {
            fail(fieldsPath, .wrongType(expected: .array))
            return nil
        }
        var fields: [ActField] = []
        var broken = false
        for (index, element) in list.enumerated() {
            if let field = readField(element, at: "\(fieldsPath)[\(index)]") {
                fields.append(field)
            } else {
                broken = true
            }
        }
        return broken ? nil : fields
    }

    private mutating func readField(_ element: Any, at path: String) -> ActField? {
        guard let object = element as? [String: Any] else {
            fail(path, .wrongType(expected: .object))
            return nil
        }
        let before = issues.count
        for key in object.keys.sorted() where !ActBinding.fieldKeys.contains(key) {
            fail(ActionsIssue.path(path, key: key), .unknownKey(ActionsIssue.displayKey(key)))
        }
        let fieldPath = readPath(object["path"], at: path)
        let classValues = ["modelFilled", "frozen", "absent"]
        let className = string(object, "class", at: path, required: true)
        if let className, !classValues.contains(className) {
            fail(path + ".class", .unknownActValue(expected: classValues))
        }
        let kindName = string(object, "kind", at: path, required: true)
        let kind = kindName.flatMap(ActFieldKind.init(rawValue:))
        if kindName != nil, kind == nil {
            fail(path + ".kind", .unknownActValue(expected: ActFieldKind.allCases.map(\.rawValue)))
        }
        var fieldClass: ActFieldClass?
        switch className {
        case "frozen":
            if let raw = object["value"] {
                if let value = JSONValue(foundation: raw) {
                    fieldClass = .frozen(value)
                } else {
                    fail(path + ".value", .wrongType(expected: .object))
                }
            } else {
                fail(path, .missingKey("value"))
            }
        case "modelFilled", "absent":
            if object["value"] != nil { fail(path + ".value", .unknownKey("value")) }
            fieldClass = className == "modelFilled" ? .modelFilled : .absent
        default:
            break
        }
        guard issues.count == before, let fieldPath, let kind, let fieldClass else { return nil }
        return ActField(path: fieldPath, fieldClass: fieldClass, kind: kind)
    }

    /// A path: keys and non-negative indices, at least one.
    private mutating func readPath(_ value: Any?, at path: String) -> ActFieldPath? {
        guard let value else {
            fail(path, .missingKey("path"))
            return nil
        }
        guard let list = value as? [Any], !list.isEmpty else {
            fail(path + ".path", .wrongType(expected: .array))
            return nil
        }
        var components: [ActFieldPath.Component] = []
        for (index, element) in list.enumerated() {
            if let key = element as? String {
                components.append(.key(key))
            } else if let number = element as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
                      !CFNumberIsFloatType(number), number.intValue >= 0, number.intValue < 1_000
            {
                components.append(.index(number.intValue))
            } else {
                fail("\(path).path[\(index)]", .wrongType(expected: .string))
                return nil
            }
        }
        return ActFieldPath(components)
    }

    /// Where in the file a rule's refusal belongs.
    func issuePath(for problem: ActFieldsProblem, read: ActBindingFile) -> String {
        func field(_ path: ActFieldPath) -> String {
            guard let index = read.fields.firstIndex(where: { $0.path == path }) else { return fieldsPath }
            return "\(fieldsPath)[\(index)]"
        }
        switch problem {
        case .toolNotBindable: return toolPath + ".name"
        case .engineNotSupported: return toolPath + ".engine"
        case .tableMismatch: return read.table == nil ? toolPath + ".name" : toolPath + ".table"
        case .autoNotAllowed: return toolPath + ".mode"
        case .badLabel: return toolPath + ".label"
        case .upsertID: return field(ActFieldPath(key: "id"))
        case let .notModelFillable(path), let .notAString(path), let .fieldListedTwice(path),
             let .badFieldName(path), let .missingField(path), let .fieldNotAllowed(path),
             let .hiddenCharacters(path):
            return field(path)
        }
    }
}
