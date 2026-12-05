//  ActionsFile.swift — `actions.json`, read and written (PLAN §3.4, M5 lane
//  A1).
//
//      { "version": 1, "actions": [ { "id": "polish", "title": "Polish",
//        "symbol": "wand.and.stars", "modes": ["edit"],
//        "prompt": "Polish {selection}: …", "effect": "text" } ] }
//
//  The file is the user's, and it may have come from anywhere: a template is
//  put in front of the model on every run of its chip, and a `model` sends
//  the user's text to a provider of the file's choosing. So it is held to
//  what a voice is held to (THREAT-MODEL T15), and validated whole before any
//  of it is used:
//
//  * **Reserved keys first.** `tool`, `fields` and `extractionPrompt` belong
//    to act mode (M8); each is reported where it stands, before the typed
//    decode, so one is never hidden behind a broken action around it —
//    except an action's own `tool` and `fields`, which hold its act binding
//    (`ActBinding.read`): read strictly, passed through the binding rules
//    (`ActFields.bind`), and refused with every reason at its path.
//    `extractionPrompt` is refused everywhere: the values turn's instruction
//    is the action's own `prompt`. A file with no `tool` reads exactly as it
//    did in v1.
//  * **`effect` is `"text"`**, the only effect v1 has.
//  * **All or nothing.** One error loads nothing; the store keeps the last
//    good set (`ActionStore`).
//  * **The report holds paths, keys and positions, never a value**, so it is
//    as safe to export as the Inspector's reads (`ActionsIssue`).

import Foundation

public enum ActionsFile {
    public static let version = 1
    /// The keys act mode (M8) reserved. Refused wherever they appear, except
    /// an action's own `tool` and `fields`, which hold its binding
    /// (`ActBinding.read`).
    public static let reservedKeys: Set<String> = ["tool", "fields", "extractionPrompt"]
    public static let maxIDLength = 40
    public static let maxTitleCharacters = 40
    /// Counted in Unicode scalars, as a voice guide is (`VoiceLimits
    /// .guideLength`), so combining marks cannot stretch it.
    public static let maxPromptScalars = 4_000
    public static let maxSymbolLength = 64
    public static let maxModelIDLength = 64
    /// ⌘1–⌘5 address the first five chips; a sixth scrolls (DESIGN §5).
    public static let chipsBeforeScrolling = 5
    /// A chip is a one-to-three-word verb phrase (DESIGN §5).
    public static let maxTitleWords = 3

    static let topLevelKeys: Set<String> = ["version", "actions"]
    static let actionKeys: Set<String> = ["id", "title", "symbol", "modes", "prompt", "output", "model", "effect"]

    // MARK: - Parsing

    /// The actions in `data`, or none and every reason why.
    public static func parse(_ data: Data) -> ActionsParseResult {
        let root: Any
        do {
            root = try JSONSerialization.jsonObject(with: data, options: [])
        } catch {
            return ActionsParseResult(issues: [.error("$", .notJSON(location(of: error, in: data)))])
        }
        guard let object = root as? [String: Any] else {
            return ActionsParseResult(issues: [.error("$", .notAnObject)])
        }
        var reader = Reader()
        let actions = reader.read(object)
        let errors = reader.issues.filter { $0.severity == .error }
        guard errors.isEmpty else { return ActionsParseResult(issues: reader.issues) }
        return ActionsParseResult(actions: actions, issues: reader.issues + warnings(for: actions))
    }

    /// Foundation's position of a JSON syntax error, as a line and a column
    /// counted from 1 — computed from the byte offset it reports, never from
    /// its message, which can quote the file.
    static func location(of error: Error, in data: Data) -> JSONLocation? {
        guard let offset = (error as NSError).userInfo["NSJSONSerializationErrorIndex"] as? Int,
              offset >= 0, offset <= data.count
        else { return nil }
        let before = String(decoding: data.prefix(offset), as: UTF8.self)
        let lines = before.split(separator: "\n", omittingEmptySubsequences: false)
        return JSONLocation(line: lines.count, column: (lines.last?.count ?? 0) + 1)
    }

    /// The warnings of a file that loads: they never block it.
    static func warnings(for actions: [Action]) -> [ActionsIssue] {
        var issues: [ActionsIssue] = []
        for mode in Mode.allCases {
            let count = actions.count { $0.modes.contains(mode) }
            if count > chipsBeforeScrolling {
                issues.append(.warning("$.actions", .moreThanFiveInMode(mode, count: count)))
            }
        }
        for (index, action) in actions.enumerated() {
            let words = action.title.split(whereSeparator: \.isWhitespace).count
            if words > maxTitleWords {
                issues.append(.warning("$.actions[\(index)].title", .titleOverThreeWords))
            }
            if action.template.usesContext {
                issues.append(.warning("$.actions[\(index)].prompt", .contextNeverRead))
            }
        }
        return issues
    }

    // MARK: - Writing

    /// The file Reveal writes for `actions`: the keys in the order PLAN §3.4
    /// lists them, two-space indented, ending in a newline.
    public static func encode(_ actions: [Action]) -> Data {
        var out = "{\n  \"version\": \(version),\n  \"actions\": ["
        for (index, action) in actions.enumerated() {
            out += index == 0 ? "\n" : ",\n"
            var fields: [(String, String)] = [
                ("id", quoted(action.id)),
                ("title", quoted(action.title)),
            ]
            if let symbol = action.symbol { fields.append(("symbol", quoted(symbol))) }
            fields.append(("modes", "[" + action.modes.map { quoted($0.rawValue) }.joined(separator: ", ") + "]"))
            fields.append(("prompt", quoted(action.template.source)))
            if let output = action.output { fields.append(("output", quoted(output.rawValue))) }
            if let pin = action.pin { fields.append(("model", quoted(pin.rawValue))) }
            fields.append(("effect", quoted(action.effect.rawValue)))
            // An act binding goes in two of the keys v1 reserved for it (M8,
            // `ActBinding+File`).
            if let binding = action.actBinding { fields += binding.encodedKeys(indent: "      ") }
            out += "    {\n"
            out += fields.map { "      \(quoted($0.0)): \($0.1)" }.joined(separator: ",\n")
            out += "\n    }"
        }
        out += actions.isEmpty ? "]\n}\n" : "\n  ]\n}\n"
        return Data(out.utf8)
    }

    /// A JSON string literal: quotes, backslashes and control characters
    /// escaped, everything else as it is.
    static func quoted(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\t": out += "\\t"
            case "\r": out += "\\r"
            case _ where scalar.value < 0x20:
                out += String(format: "\\u%04x", scalar.value)
            default: out.unicodeScalars.append(scalar)
            }
        }
        return out + "\""
    }
}

/// Where Foundation stopped reading a file that is not JSON.
public struct JSONLocation: Sendable, Equatable {
    public let line: Int
    public let column: Int
}

/// What `ActionsFile.parse` found. `actions` is empty whenever any issue is
/// an error.
public struct ActionsParseResult: Sendable, Equatable {
    public let actions: [Action]
    public let issues: [ActionsIssue]

    init(actions: [Action] = [], issues: [ActionsIssue]) {
        self.actions = actions
        self.issues = issues
    }

    public var errors: [ActionsIssue] { issues.filter { $0.severity == .error } }
    public var warnings: [ActionsIssue] { issues.filter { $0.severity == .warning } }
}

/// One problem with the file, where it is. `path` is a JSON path
/// (`$.actions[2].modes[0]`; `$` is the whole file). A key the file names is
/// shown only when it is a plain name; nothing else of the file is kept, so
/// a report is safe to export.
public struct ActionsIssue: Sendable, Equatable {
    public enum Severity: String, Sendable, Equatable {
        /// The file is refused.
        case error
        /// The file loads; worth a look.
        case warning
    }

    public let severity: Severity
    public let path: String
    public let problem: ActionsProblem

    public init(severity: Severity, path: String, problem: ActionsProblem) {
        self.severity = severity
        self.path = path
        self.problem = problem
    }

    static func error(_ path: String, _ problem: ActionsProblem) -> ActionsIssue {
        ActionsIssue(severity: .error, path: path, problem: problem)
    }

    static func warning(_ path: String, _ problem: ActionsProblem) -> ActionsIssue {
        ActionsIssue(severity: .warning, path: path, problem: problem)
    }

    /// `name` when it is a plain key — letters, digits, `_` and `-`, at most
    /// 40 — and `nil` otherwise, so a key that holds anything else is never
    /// copied into a report.
    public static func displayKey(_ name: String) -> String? {
        let plain = name.unicodeScalars.allSatisfy {
            ("a" ... "z").contains($0) || ("A" ... "Z").contains($0) || ("0" ... "9").contains($0)
                || $0 == "_" || $0 == "-"
        }
        return plain && !name.isEmpty && name.count <= 40 ? name : nil
    }

    /// The path of `key` inside the object at `path`.
    static func path(_ path: String, key: String) -> String {
        guard let shown = displayKey(key) else { return path + "[…]" }
        return path + "." + shown
    }
}

/// The kinds of JSON value a key can be required to hold.
public enum JSONKind: String, Sendable, Equatable {
    case string, number, array, object
}

/// What is wrong, in values that hold no text of the file's.
public enum ActionsProblem: Sendable, Equatable {
    // The file
    case notJSON(JSONLocation?)
    /// The read itself failed (`ActionStore`).
    case unreadable(ActionsReadFailure)
    case notAnObject
    case unsupportedVersion
    // Keys
    /// A key the format does not have, shown when it is a plain name.
    case unknownKey(String?)
    /// `tool`, `fields` or `extractionPrompt` (act mode, M8) where no binding
    /// holds it: `tool` and `fields` anywhere but an action's own top level,
    /// `fields` with no `tool`, and `extractionPrompt` everywhere.
    case reservedKey(String)
    /// An action's act binding the rules refuse (`ActFields`, M8): the
    /// reason, with any field path that is not plain names left out.
    case actBinding(ActFieldsProblem)
    /// A value of an act binding that is none of the words its key takes —
    /// `mode`, a field's `class` or `kind` — and the words it does take.
    case unknownActValue(expected: [String])
    /// A name in an act binding's `otherServers` or `otherTools` the rules
    /// refuse (`ActBinding.recipeListProblems`): not another tool of the
    /// bound server, not another server, or listed twice. Its text is never
    /// in the report.
    case notARecipeName
    case missingKey(String)
    case wrongType(expected: JSONKind)
    // Values
    case effectNotText
    case invalidID
    case duplicateID(firstAt: String)
    case emptyTitle
    case titleTooLong(max: Int)
    case titleNotOneLine
    case invalidSymbol
    case noModes
    case unknownMode
    case modeListedTwice
    case emptyPrompt
    case promptTooLong(max: Int)
    case template(ActionTemplateProblem)
    /// `{selection}` in an action offered where nothing is selected.
    case selectionInMode(Mode)
    case unknownOutput
    /// An `output` that would write more than a listed mode's own ⏎.
    case outputWiderThanMode(Mode)
    /// A model with no engine before it (`"opus"`).
    case modelWithoutEngine
    case unknownEngine
    case emptyModelID
    /// A model id that does not start with a letter or digit, or holds
    /// anything but letters, digits, `.`, `_`, `-`, `:`, `[` and `]`.
    case invalidModelID
    case hiddenCharacters
    // Warnings
    case moreThanFiveInMode(Mode, count: Int)
    case titleOverThreeWords
    /// `{context}` in any action: no text around the selection is read or
    /// sent from M10a (D1), so the action is never offered
    /// (`ActionAvailability.offers`). Read and Ask never read it before.
    case contextNeverRead
    // Found while running, not by the validator
    /// The action pinned a model its engine, once it listed its models, did
    /// not offer; the engine's own default ran (`EngineChoice.requestModel`
    /// [UI]).
    case modelNotOffered(EngineID)
}

/// Why the file could not be read at all.
public enum ActionsReadFailure: Sendable, Equatable {
    /// A symbolic link, which is never followed.
    case symlink
    /// A folder, a FIFO, a device.
    case notARegularFile
    case tooLarge(cap: Int)
    /// Any other failure, with the call and its `errno`.
    case system(call: String, errno: Int32)
}

// MARK: - The typed decode

/// Reads the parsed tree into actions, collecting every issue on the way.
private struct Reader {
    var issues: [ActionsIssue] = []

    mutating func read(_ root: [String: Any]) -> [Action] {
        // The top level's own keys, and anything under them but the actions,
        // which are scanned one by one below.
        reportReservedKeys(in: root.filter { $0.key != "actions" }, at: "$")
        for key in root.keys.sorted() where !ActionsFile.topLevelKeys.contains(key)
            && !ActionsFile.reservedKeys.contains(key)
        {
            issues.append(.error(ActionsIssue.path("$", key: key), .unknownKey(ActionsIssue.displayKey(key))))
        }
        readVersion(root["version"])
        guard let value = root["actions"] else {
            issues.append(.error("$", .missingKey("actions")))
            return []
        }
        guard let list = value as? [Any] else {
            reportReservedKeys(in: value, at: "$.actions")
            issues.append(.error("$.actions", .wrongType(expected: .array)))
            return []
        }

        var actions: [Action] = []
        var firstPathOfID: [String: String] = [:]
        for (index, element) in list.enumerated() {
            let path = "$.actions[\(index)]"
            guard let object = element as? [String: Any] else {
                issues.append(.error(path, .wrongType(expected: .object)))
                continue
            }
            // M8: the action's own `tool` and `fields` may hold an act binding
            // (`ActBinding.read`). Where there is no `tool`, every reserved key
            // is reported on sight, before anything else about the action is
            // known, even where the action around it is broken
            // (`reservedKeyReportedInsideABrokenAction`). Where there is one —
            // a binding, or one the rules refuse — a reserved key anywhere
            // else in the action is still reported.
            var actBinding: ActBinding?
            switch ActBinding.read(object, at: path) {
            case .none:
                reportReservedKeys(in: object, at: path)
            case let .binding(binding):
                actBinding = binding
                reportReservedKeys(in: object.filter { !ActionsFile.reservedKeys.contains($0.key) }, at: path)
            case let .refused(found):
                issues.append(contentsOf: found)
                reportReservedKeys(in: object.filter { !ActionsFile.reservedKeys.contains($0.key) }, at: path)
            }
            guard let fields = decode(object, at: path) else { continue }
            if let first = firstPathOfID[fields.id] {
                issues.append(.error(path + ".id", .duplicateID(firstAt: first)))
            } else {
                firstPathOfID[fields.id] = path + ".id"
            }
            if let action = validate(fields, at: path, actBinding: actBinding) { actions.append(action) }
        }
        return actions
    }

    private mutating func readVersion(_ value: Any?) {
        guard let value else {
            issues.append(.error("$", .missingKey("version")))
            return
        }
        guard let number = Self.number(value) else {
            issues.append(.error("$.version", .wrongType(expected: .number)))
            return
        }
        if number != Double(ActionsFile.version) {
            issues.append(.error("$.version", .unsupportedVersion))
        }
    }

    /// Every reserved key in `value`, at any depth.
    private mutating func reportReservedKeys(in value: Any, at path: String) {
        if let object = value as? [String: Any] {
            for key in object.keys.sorted() {
                let child = ActionsIssue.path(path, key: key)
                if ActionsFile.reservedKeys.contains(key) {
                    issues.append(.error(child, .reservedKey(key)))
                }
                if let nested = object[key], !(object[key] is String) {
                    reportReservedKeys(in: nested, at: child)
                }
            }
        } else if let list = value as? [Any] {
            for (index, element) in list.enumerated() {
                reportReservedKeys(in: element, at: "\(path)[\(index)]")
            }
        }
    }

    /// An action's keys as their types, or `nil` when one is missing or of
    /// the wrong type — an action too broken to say more about.
    private mutating func decode(_ object: [String: Any], at path: String) -> Fields? {
        for key in object.keys.sorted() where !ActionsFile.actionKeys.contains(key)
            && !ActionsFile.reservedKeys.contains(key)
        {
            issues.append(.error(ActionsIssue.path(path, key: key), .unknownKey(ActionsIssue.displayKey(key))))
        }
        var broken = false
        func required<T>(_ key: String, _ kind: JSONKind, as _: T.Type) -> T? {
            guard let value = object[key] else {
                issues.append(.error(path, .missingKey(key)))
                broken = true
                return nil
            }
            return typed(value, key, kind)
        }
        func optional<T>(_ key: String, _ kind: JSONKind, as _: T.Type) -> T? {
            guard let value = object[key] else { return nil }
            return typed(value, key, kind)
        }
        func typed<T>(_ value: Any, _ key: String, _ kind: JSONKind) -> T? {
            guard let typed = value as? T, !Self.isBoolean(value) else {
                issues.append(.error(path + "." + key, .wrongType(expected: kind)))
                broken = true
                return nil
            }
            return typed
        }

        let id = required("id", .string, as: String.self)
        let title = required("title", .string, as: String.self)
        let symbol = optional("symbol", .string, as: String.self)
        let modes = required("modes", .array, as: [Any].self)
        let prompt = required("prompt", .string, as: String.self)
        let output = optional("output", .string, as: String.self)
        let model = optional("model", .string, as: String.self)
        let effect = required("effect", .string, as: String.self)
        var modeNames: [String] = []
        for (index, mode) in (modes ?? []).enumerated() {
            guard let name = mode as? String else {
                issues.append(.error("\(path).modes[\(index)]", .wrongType(expected: .string)))
                broken = true
                continue
            }
            modeNames.append(name)
        }
        guard !broken, let id, let title, let prompt, let effect else { return nil }
        return Fields(id: id, title: title, symbol: symbol, modes: modeNames, prompt: prompt, output: output,
                      model: model, effect: effect)
    }

    /// The action, or `nil` with its errors reported. `actBinding` is what
    /// its reserved keys held, already passed by the rules.
    private mutating func validate(_ fields: Fields, at path: String, actBinding: ActBinding?) -> Action? {
        let before = issues.count
        func fail(_ key: String, _ problem: ActionsProblem) {
            issues.append(.error(key.isEmpty ? path : path + "." + key, problem))
        }

        if !Self.isValidID(fields.id) { fail("id", .invalidID) }

        let title = fields.title
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { fail("title", .emptyTitle) }
        if title.count > ActionsFile.maxTitleCharacters {
            fail("title", .titleTooLong(max: ActionsFile.maxTitleCharacters))
        }
        if title.contains(where: \.isNewline) || title.contains("\t") { fail("title", .titleNotOneLine) }
        if InvisibleCharacters.containsHidden(title) { fail("title", .hiddenCharacters) }

        if let symbol = fields.symbol, !Self.isValidSymbol(symbol) { fail("symbol", .invalidSymbol) }

        var modes: [Mode] = []
        if fields.modes.isEmpty { fail("modes", .noModes) }
        for (index, name) in fields.modes.enumerated() {
            guard let mode = Mode(rawValue: name) else {
                fail("modes[\(index)]", .unknownMode)
                continue
            }
            if modes.contains(mode) {
                fail("modes[\(index)]", .modeListedTwice)
            } else {
                modes.append(mode)
            }
        }

        var template: ActionTemplate?
        if fields.prompt.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { fail("prompt", .emptyPrompt) }
        if fields.prompt.unicodeScalars.count > ActionsFile.maxPromptScalars {
            fail("prompt", .promptTooLong(max: ActionsFile.maxPromptScalars))
        }
        switch ActionTemplate.parse(fields.prompt) {
        case let .success(parsed):
            template = parsed
            for mode in modes where parsed.usesSelection && (mode == .compose || mode == .ask) {
                fail("prompt", .selectionInMode(mode))
            }
        case let .failure(problems):
            for problem in problems.problems { fail("prompt", .template(problem)) }
        }

        var output: Destination?
        if let name = fields.output {
            if let destination = Destination(rawValue: name) {
                output = destination
                for mode in modes where !Destination.allows(destination, in: mode) {
                    fail("output", .outputWiderThanMode(mode))
                }
            } else {
                fail("output", .unknownOutput)
            }
        }

        var pin: EnginePin?
        if let model = fields.model {
            switch Self.pin(model) {
            case let .success(parsed): pin = parsed
            case let .failure(problem): fail("model", problem.problem)
            }
        }

        if fields.effect != ActionEffect.text.rawValue { fail("effect", .effectNotText) }

        guard issues.count == before, let template else { return nil }
        return Action(id: fields.id, title: title, symbol: fields.symbol, modes: modes, template: template,
                      output: output, pin: pin, effect: .text, actBinding: actBinding)
    }

    // MARK: Values

    static func isValidID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= ActionsFile.maxIDLength && id.unicodeScalars.allSatisfy {
            ("a" ... "z").contains($0) || ("0" ... "9").contains($0) || $0 == "." || $0 == "_" || $0 == "-"
        }
    }

    /// An SF Symbol name: letters, digits and dots.
    static func isValidSymbol(_ symbol: String) -> Bool {
        !symbol.isEmpty && symbol.count <= ActionsFile.maxSymbolLength && symbol.unicodeScalars.allSatisfy {
            ("a" ... "z").contains($0) || ("A" ... "Z").contains($0) || ("0" ... "9").contains($0) || $0 == "."
        }
    }

    struct PinProblem: Error {
        let problem: ActionsProblem
    }

    /// `"claude"`, `"chatgpt"`, `"claude:<id>"` or `"chatgpt:<id>"`.
    static func pin(_ value: String) -> Result<EnginePin, PinProblem> {
        let parts = value.split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false)
        let engineName = String(parts[0])
        guard let engine = EngineID(rawValue: engineName) else {
            // "opus" names a model and no engine; "grok" and "grok:x" name an
            // engine Glint does not have.
            return .failure(PinProblem(problem: parts.count == 1 ? .modelWithoutEngine : .unknownEngine))
        }
        guard parts.count == 2 else { return .success(EnginePin(engine: engine, model: nil)) }
        let model = String(parts[1])
        guard !model.isEmpty else { return .failure(PinProblem(problem: .emptyModelID)) }
        guard isValidModelID(model) else { return .failure(PinProblem(problem: .invalidModelID)) }
        return .success(EnginePin(engine: engine, model: model))
    }

    /// A model id reaches an engine as a spawn argument (`--model`) or a JSON
    /// field, so it may not look like an option, and holds only what model
    /// ids are made of (`opus`, `claude-opus-4-1`, `sonnet[1m]`, `gpt-5.5`).
    static func isValidModelID(_ model: String) -> Bool {
        guard let first = model.unicodeScalars.first, model.count <= ActionsFile.maxModelIDLength else { return false }
        func isAlphanumeric(_ scalar: Unicode.Scalar) -> Bool {
            ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar) || ("0" ... "9").contains(scalar)
        }
        return isAlphanumeric(first) && model.unicodeScalars.allSatisfy {
            isAlphanumeric($0) || $0 == "." || $0 == "_" || $0 == "-" || $0 == ":" || $0 == "[" || $0 == "]"
        }
    }

    /// A JSON number that is not `true` or `false`.
    static func number(_ value: Any) -> Double? {
        guard let number = value as? NSNumber, !isBoolean(value) else { return nil }
        return number.doubleValue
    }

    /// `true` and `false` arrive as `NSNumber`s and would pass as `1` and `0`.
    static func isBoolean(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return false }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }
}

/// An action's keys, typed and not yet validated.
private struct Fields {
    let id: String
    let title: String
    let symbol: String?
    let modes: [String]
    let prompt: String
    let output: String?
    let model: String?
    let effect: String
}
