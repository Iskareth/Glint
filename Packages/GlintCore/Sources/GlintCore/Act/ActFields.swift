//  ActFields.swift — which tools may be bound, and which of their fields a
//  model may fill (M8 design §0.3; research §3.1 F1–F5, B3; the act-mode
//  threat-model review's S4, S5, S8, S18).
//
//  A field the model may fill is a field an injected selection may fill, and
//  a tool bound is a verb the user hands over (PLAN §3.9 constraints 1, 2).
//  So every rule here fails closed:
//
//    - A TOOL is bindable if it has a known table (known tables win), or —
//      learned — if its own name (the full name minus its server's prefix,
//      refused if that prefix is ambiguous) has a create or draft verb as
//      its FIRST WORD (`create`, `draft`, `add`, `comment`, `annotate`,
//      `post`) and contains none of the deny words (§0.3, S5, widened here
//      with update, edit, upsert, conversation, channel and a few more).
//      Words, not prefixes: `address_update` is not `add`, `postpone` not
//      `post`. And read strictly, as S5 wrote it: a vendor's own word in
//      front of the verb (`notion-create-…`, `clickup_create_task`) is the
//      first word, so such tools are not learned — known tables cover
//      Notion and Slack (OWNER-CHECKS asks whether to relax it).
//    - A FIELD may be model-filled only if it is a string (F2) and off the
//      identity deny-list (F3, matched on the whole name and on each word, so
//      `reply_broadcast` is `broadcast`); for a known table only where the
//      table says so (F1); for a learned tool only top-level and named in
//      the content allowlist (S4). Every other field is a literal the user
//      types, or absent.
//    - `id` is never sent (F5): on Linear's `save_issue` it turns create into
//      update, and no create needs one.
//    - A learned tool is manual only; the label is one visible line.
//
//  `bind` is the one way a binding is made outside GlintCore: a binding the
//  rules refuse never exists. The act session checks the result again at
//  every step (`ActTarget`, `ActRules` in GlintEngines); this is the first
//  gate, not the only one.

import Foundation

/// What is wrong with a binding — paths and names, never a value.
public enum ActFieldsProblem: Sendable, Equatable {
    /// The tool may not be bound at all (§0.3's name rule, B3).
    case toolNotBindable
    /// The engine runs no bound action (`ActFields.bindsActions`: Claude's
    /// alone, D1).
    case engineNotSupported
    /// A known table named for another server or tool — or a tool that has a
    /// known table, bound without it (known tables win).
    case tableMismatch
    /// This field may not be model-filled (F1, F3, §0.3's allowlist).
    case notModelFillable(ActFieldPath)
    /// A model-filled field that is not a string (F2).
    case notAString(ActFieldPath)
    /// `id` set: on a create-or-update tool it turns create into update (F5).
    case upsertID
    /// A field named twice.
    case fieldListedTwice(ActFieldPath)
    /// A field name outside `[A-Za-z0-9_.-]{1,64}` (S8), or a learned tool's
    /// field that is not one top-level key.
    case badFieldName(ActFieldPath)
    /// A required field of the table left unset: one the model fills, the
    /// team or channel the user must give, a fixed value.
    case missingField(ActFieldPath)
    /// Auto asked for a learned tool (§0.3, §0.6).
    case autoNotAllowed
    /// The label is empty, too long, more than one line, or hides characters.
    case badLabel
    /// A field a known table does not allow as given (F1): one the table does
    /// not name, a literal on a field that must be absent, a literal of
    /// another kind than the table's, another value than its fixed one.
    case fieldNotAllowed(ActFieldPath)
    /// A literal that holds characters a person cannot see
    /// (`ActFields.hidesCharacters(in:)`), at any depth: the destination
    /// would receive text nobody can read on the card.
    case hiddenCharacters(ActFieldPath)
}

/// The rules' answer on a binding.
public enum ActFieldsVerdict: Sendable, Equatable {
    /// Bindable, and the binding.
    case bindable(ActBinding)
    /// Refused, with every reason found.
    case refused([ActFieldsProblem])
}

public enum ActFields {
    /// The longest label, in characters: one short line on the card.
    public static let maxLabelCharacters = 60

    /// The binding the binding screen asks for — or every reason why not.
    /// A known table's binding comes back with the table's every row in its
    /// order: a row the user left out is absent if the table allows that,
    /// and missing if not.
    public static func bind(engine: EngineID, serverName: String, toolName: String,
                            knownTable: ActKnownTable?, fields: [ActField], label: String,
                            mode: ActMode) -> ActFieldsVerdict
    {
        var found: [ActFieldsProblem] = []
        func add(_ problem: ActFieldsProblem) {
            if !found.contains(problem) { found.append(problem) }
        }

        if !bindsActions(engine) { add(.engineNotSupported) }

        var bound = fields
        if let knownTable {
            if knownTable.serverName != serverName || knownTable.toolName != toolName {
                add(.tableMismatch)
            } else {
                let checked = tableFields(fields, of: knownTable)
                checked.problems.forEach(add)
                bound = checked.fields
            }
        } else {
            if ActKnownTable(serverName: serverName, toolName: toolName) != nil {
                add(.tableMismatch)
            } else if !toolMayBeBound(serverName: serverName, toolName: toolName) {
                add(.toolNotBindable)
            }
            learnedProblems(fields).forEach(add)
            if mode == .auto { add(.autoNotAllowed) }
        }

        let trimmed = label.trimmingCharacters(in: .whitespaces)
        if !isLabel(trimmed) { add(.badLabel) }

        guard found.isEmpty else { return .refused(found) }
        let binding = ActBinding(engine: engine, serverName: serverName, toolName: toolName, knownTable: knownTable,
                                 fields: bound, label: trimmed, mode: mode)
        // Every rule above makes a constant possible; this is the one place
        // that proves it, so no binding exists whose act message cannot be
        // built.
        guard binding.constantInput != nil else { return .refused([.fieldNotAllowed(ActFieldPath([]))]) }
        return .bindable(binding)
    }

    /// Whether a bound action — a chip with a binding, hidden since DESIGN
    /// decision 234 — may run on `engine`: Claude's alone (D1). ChatGPT acts
    /// only in a conversation, and its bound chips, learned fields and auto
    /// are never built (the act design's §3). A switch with no `default`, so
    /// another engine decides this when it is added.
    public static func bindsActions(_ engine: EngineID) -> Bool {
        switch engine {
        case .claude: true
        case .chatgpt: false
        }
    }

    /// Whether a discovered tool may be bound at all — a known table's, or a
    /// learned one passing §0.3's name rule (S5, B3). The binding screen asks
    /// before it offers the tool, and before it spends a learn turn on it.
    public static func toolMayBeBound(serverName: String, toolName: String) -> Bool {
        if ActKnownTable(serverName: serverName, toolName: toolName) != nil { return true }
        guard let part = toolPart(of: toolName, server: serverName) else { return false }
        let words = words(of: part)
        guard let first = words.first, createVerbs.contains(first) else { return false }
        let joined = words.joined(separator: "_")
        let squashed = words.joined()
        return !denyWords.contains { word in
            joined.contains(word) || squashed.contains(word.replacingOccurrences(of: "_", with: ""))
        }
    }

    /// Whether the field at `path`, of `kind`, may be model-filled — for a
    /// known table's tool, or a learned one when `knownTable` is `nil`
    /// (F1–F3, §0.3). The binding screen offers "Filled from the selection"
    /// only where this is true.
    public static func mayBeModelFilled(_ path: ActFieldPath, kind: ActFieldKind, knownTable: ActKnownTable?) -> Bool {
        mayBeModelFilled(path, kind: kind, rows: knownTable?.rows, contentNames: contentNames)
    }

    /// The rule against given rows (a known table's) or a given allowlist (a
    /// learned tool's), so a test can hold the identity deny-list as the
    /// second guard it is: no shipped row or allowlisted name is on it, by
    /// design (`everyModelFilledRowIsAStringOffTheDenyList`).
    static func mayBeModelFilled(_ path: ActFieldPath, kind: ActFieldKind, rows: [ActKnownTable.Row]?,
                                 contentNames: Set<String>) -> Bool
    {
        guard kind == .string, path.placeholder != nil, !isOnIdentityDenyList(path) else { return false }
        if let rows {
            return rows.contains { $0.path == path && $0.rule == .modelFilled && $0.kind == .string }
        }
        guard path.components.count == 1, let name = path.placeholder, isFieldName(name) else { return false }
        return contentNames.contains(squashed(name))
    }

    /// `mcp__<normalised server>__`: the CLI's prefix for a server's tools —
    /// every character but `[A-Za-z0-9_-]` becomes `_` (GlintEngines'
    /// `ActNames.prefix(of:)`, the same rule; its tests compare the two).
    public static func toolPrefix(of serverName: String) -> String {
        "mcp__\(normalised(serverName))__"
    }

    // MARK: - Caps (F4, S13, P8)

    /// All model-filled text of one act together, in Unicode scalars —
    /// GlintEngines' `ActRules.modelFilledScalarCap`, the same number: well
    /// under the 50,000 characters past which the CLI saves a result to disk.
    public static let totalScalarCap = 20_000
    /// A title-like field — `title`, `name`, `summary` — one line in the
    /// destination's lists.
    public static let shortFieldScalarCap = 500
    /// Slack's message: under the about 5,000 characters Slack documents per
    /// text element (research brief 4, §3.2, verified).
    public static let slackMessageScalarCap = 4_000

    static let shortFieldNames: Set<String> = ["title", "name", "summary"]

    /// The most one model-filled field of `binding` may hold, in Unicode
    /// scalars — refused, never cut.
    public static func scalarCap(for path: ActFieldPath, in binding: ActBinding) -> Int {
        if binding.isSlack, path == ActFieldPath(key: "message") { return slackMessageScalarCap }
        guard let name = path.placeholder, shortFieldNames.contains(squashed(name)) else { return totalScalarCap }
        return shortFieldScalarCap
    }

    /// Every cap `values` goes over: a model-filled field over its own, and
    /// all of them over `totalScalarCap` together. Empty when they fit.
    public static func capsHit(_ values: ActValues, binding: ActBinding) -> [ActSanitiserReport.Cap] {
        capsHit(values, paths: binding.modelFilledPaths, binding: binding)
    }

    /// The same over `paths` — the model-filled ones, or, for a held call
    /// with every leaf fixed, the strings Claude's card would have let the
    /// user edit (`ActProposal.fixedContent`), held to the caps all the same.
    static func capsHit(_ values: ActValues, paths: [ActFieldPath], binding: ActBinding) -> [ActSanitiserReport.Cap] {
        var hit: [ActSanitiserReport.Cap] = []
        var total = 0
        for path in paths {
            guard let text = values[path] else { continue }
            let count = text.unicodeScalars.count
            total += count
            let cap = scalarCap(for: path, in: binding)
            if count > cap { hit.append(.field(path, cap: cap)) }
        }
        if total > totalScalarCap { hit.append(.total(cap: totalScalarCap)) }
        return hit
    }

    // MARK: - The words

    /// The verbs a learned tool's name may start with (§0.3, S5).
    static let createVerbs: Set<String> = ["create", "draft", "add", "comment", "annotate", "post"]

    /// A learned tool whose name contains any of these is never bound: the
    /// review's list (§0.3, S5), then Glint's widening — an update or upsert
    /// in a create's clothes, a conversation, channel, team or workspace
    /// made (people added to it), money, and secrets.
    static let denyWords: [String] = [
        // §0.3, S5
        "agent", "session", "spawn", "skill", "run", "exec", "call", "invoke", "forward", "proxy", "dispatch",
        "merge", "deploy", "release", "publish", "launch", "rollout", "flag", "approve", "review", "submit",
        "invite", "member", "user", "group", "role", "access", "grant", "revoke", "calendar", "event", "email",
        "mail", "notify", "status_update", "attachment", "upload", "file", "import", "export", "sync", "webhook",
        "url", "fetch", "restore", "duplicate", "archive", "remove", "trash", "convert", "transfer", "close",
        "cancel", "payment", "delete", "move", "share", "permission", "bulk", "schedule",
        // Glint's widening (lane B)
        "production", "update", "edit", "upsert", "replace", "overwrite", "modify", "conversation", "channel",
        "workspace", "organization", "team", "invoice", "refund", "charge", "purchase", "billing", "subscribe",
        "password", "token", "secret", "credential",
    ]

    /// The typed design's removed words: a tool with any of these as a whole
    /// word of its own name is a write (`ActToolRules.writeWords`, less the
    /// web words); `status_update` is two words in a row.
    public static let removedToolWords: [String] = [
        "delete", "remove", "trash", "purge", "destroy", "archive", "restore", "duplicate", "merge", "move", "cancel",
        "close", "share", "unshare", "permission", "access", "grant", "revoke", "invite", "member", "role", "user",
        "group", "forward", "broadcast", "exec", "run", "spawn", "agent", "session", "skill", "call", "invoke",
        "dispatch", "proxy", "deploy", "release", "rollout", "launch", "flag", "approve", "review", "submit", "convert",
        "publish", "schedule", "status_update", "notify", "url", "fetch", "download", "upload", "attachment", "file",
        "import", "export", "sync", "webhook", "payment", "pay", "transfer", "refund", "charge", "purchase", "billing",
        "subscribe", "bulk", "password", "token", "secret", "credential", "production",
    ]

    /// The words of a connection's name, minus `claude.ai`, as a tool's own
    /// name may start with them: `claude.ai Google Calendar` → google, calendar;
    /// `claude.ai ClickUp` → click, up, and clickup whole, since
    /// `clickup_list_tasks` writes the name as one word.
    public static func connectionWords(_ serverName: String) -> Set<String> {
        words(ofConnection: ActProposal.connectionName(serverName))
    }

    /// The same for a connection as `engine` lists it: Claude's less
    /// `claude.ai` (`connectionWords(_:)`); ChatGPT's connector name whole,
    /// every word its own (lane N).
    public static func connectionWords(_ connection: String, engine: EngineID) -> Set<String> {
        switch engine {
        case .claude: connectionWords(connection)
        case .chatgpt: words(ofConnection: connection)
        }
    }

    private static func words(ofConnection name: String) -> Set<String> {
        let whole = name.split(whereSeparator: \.isWhitespace).map { squashed(String($0)) }
        return Set(words(of: name) + whole).subtracting([""])
    }

    /// A tool's words, the connection's name dropped from the front while others
    /// follow: `notion-create-pages` in Notion → create, pages;
    /// `google_calendar_list_events` in Google Calendar → list, events.
    static func ownWords(of toolPart: String, connectionWords: Set<String>) -> [String] {
        var own = words(of: toolPart)[...]
        while own.count > 1, let first = own.first, connectionWords.contains(first) { own = own.dropFirst() }
        return Array(own)
    }

    /// S4's content allowlist, compared without case or separators: the only
    /// names a learned tool's field may be model-filled under.
    static let contentNames: Set<String> = [
        "title", "name", "summary", "description", "body", "content", "text", "message", "comment", "note",
        "markdowndescription",
    ]

    /// F3, widened (research §3.1, brief 2's F2, the review's S4): a field
    /// whose whole name, or any of whose words, matches one of these is never
    /// model-filled. A second guard behind the allowlist and the tables, and,
    /// for a conversation's held call, what keeps a place, a person or an
    /// address fixed on the card (`ActProposal.held`; owner, 2026-11-05 and
    /// 2026-11-12), so what names a place is here too, from `calendar` on.
    static let identityExact: Set<String> = [
        "id", "ids", "to", "cc", "bcc", "cover", "from", "public", "private", "silent", "people", "key", "keys",
        "url", "uri", "urls", "ref", "path", "by", "as",
        "calendar", "folder", "database", "queue", "cycle", "milestone", "board", "repo",
    ]
    static let identityPrefixes: [String] = [
        "user", "member", "owner", "assign", "delegate", "watcher", "subscriber", "follower", "mention",
        "recipient", "email", "channel", "thread", "conversation", "parent", "team", "project", "list", "space",
        "workspace", "org", "link", "notify", "broadcast", "share", "permission", "visibility", "createas",
        "reporter", "attendee", "invitee", "reviewer", "target", "audience", "sender", "scope", "status", "state",
        "mode", "draft", "author", "creator", "group", "guest", "person", "contact", "address", "account", "role",
        "domain", "host", "destination", "webhook", "callback", "redirect", "tenant", "site", "cloud", "label",
        "tag", "confirm",
    ]
    static let identitySuffixes: [String] = ["id", "ids", "url", "uri", "user", "users", "email", "emails", "mode"]
    static let identityContains: [String] = ["icon", "confirm"]

    /// Whether any key of `path` is on the identity deny-list.
    static func isOnIdentityDenyList(_ path: ActFieldPath) -> Bool {
        path.components.contains { component in
            guard case let .key(name) = component else { return false }
            return isIdentity(name)
        }
    }

    static func isIdentity(_ name: String) -> Bool {
        let parts = words(of: name)
        return ([squashed(name)] + parts).contains { word in
            identityExact.contains(word) || identityPrefixes.contains(where: word.hasPrefix)
                || identitySuffixes.contains(where: word.hasSuffix) || identityContains.contains(where: word.contains)
        }
    }

    /// `name` lowercased with `_`, `-`, `.` and spaces removed.
    static func squashed(_ name: String) -> String {
        String(name.lowercased().unicodeScalars.filter { !"_-. ".unicodeScalars.contains($0) })
    }

    /// The words of a tool or field name, lowercased: split at `_`, `-`, `.`
    /// and spaces, and where case turns from lower to upper (`createAsUser` →
    /// create, as, user; `HTTPServer` → http, server).
    static func words(of name: String) -> [String] {
        var words: [String] = []
        var current: [Character] = []
        let characters = Array(name)
        func flush() {
            if !current.isEmpty { words.append(String(current).lowercased()) }
            current = []
        }
        for (index, character) in characters.enumerated() {
            if "_-. ".contains(character) {
                flush()
                continue
            }
            if character.isUppercase, let previous = current.last {
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                if previous.isLowercase || previous.isNumber || (previous.isUppercase && next?.isLowercase == true) {
                    flush()
                }
            }
            current.append(character)
        }
        flush()
        return words
    }

    // MARK: - Names

    /// The CLI's own rule for an input schema's property names (S8).
    static func isFieldName(_ name: String) -> Bool {
        !name.isEmpty && name.count <= 64 && name.unicodeScalars.allSatisfy(isNameScalar)
    }

    private static func isNameScalar(_ scalar: Unicode.Scalar) -> Bool {
        ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar) || ("0" ... "9").contains(scalar)
            || scalar == "_" || scalar == "." || scalar == "-"
    }

    /// 2.1.278's tool-prefix form of a server's name.
    static func normalised(_ serverName: String) -> String {
        String(String.UnicodeScalarView(serverName.unicodeScalars.map { scalar -> Unicode.Scalar in
            let allowed = ("a" ... "z").contains(scalar) || ("A" ... "Z").contains(scalar)
                || ("0" ... "9").contains(scalar) || scalar == "_" || scalar == "-"
            return allowed ? scalar : "_"
        }))
    }

    /// Whether a server's name makes its tools' prefix ambiguous (P6): empty,
    /// or a normalised form with `__` or a trailing `_` — which every ` (N)`
    /// collision suffix is, ` (` and `)` normalising to `__` and `_`
    /// (GlintEngines' `ActNames.isAmbiguous` says the same; the two are held
    /// equal by `ActBindingTargetTests`).
    static func isAmbiguous(_ serverName: String) -> Bool {
        let normal = normalised(serverName)
        return serverName.isEmpty || normal.contains("__") || normal.hasSuffix("_")
    }

    /// The tool's own name: `toolName` minus `serverName`'s prefix — `nil`
    /// when the server's name is ambiguous, the tool is not under its prefix,
    /// or either fails the CLI's rule (S8, S18).
    static func toolPart(of toolName: String, server serverName: String) -> String? {
        guard !isAmbiguous(serverName),
              toolName.wholeMatch(of: /mcp__[A-Za-z0-9_-]+__[A-Za-z0-9_.-]{1,64}/) != nil
        else { return nil }
        let prefix = toolPrefix(of: serverName)
        guard toolName.hasPrefix(prefix) else { return nil }
        let part = String(toolName.dropFirst(prefix.count))
        guard part.wholeMatch(of: /[A-Za-z0-9_.-]{1,64}/) != nil else { return nil }
        return part
    }

    /// One visible line of at most `maxLabelCharacters`.
    static func isLabel(_ label: String) -> Bool {
        !label.isEmpty && label.count <= maxLabelCharacters && !label.contains(where: \.isNewline)
            && !label.contains("\t") && !InvisibleCharacters.containsHidden(label)
            && !label.unicodeScalars.contains { $0.properties.isDefaultIgnorableCodePoint && $0 != "\u{200D}" }
    }

    // MARK: - The checks

    /// A learned tool's fields: each one top-level key the CLI allows, listed
    /// once, `id` never sent, model-filled only where the rules allow, and a
    /// literal that hides nothing.
    private static func learnedProblems(_ fields: [ActField]) -> [ActFieldsProblem] {
        var found: [ActFieldsProblem] = []
        var seen: Set<ActFieldPath> = []
        for field in fields {
            if !seen.insert(field.path).inserted { found.append(.fieldListedTwice(field.path)) }
            guard field.path.components.count == 1, let name = field.path.placeholder, isFieldName(name) else {
                found.append(.badFieldName(field.path))
                continue
            }
            if name.lowercased() == "id", field.fieldClass != .absent {
                found.append(.upsertID)
                continue
            }
            found += classProblems(field, knownTable: nil)
        }
        return found
    }

    /// A field's class against the rules every binding shares.
    private static func classProblems(_ field: ActField, knownTable: ActKnownTable?) -> [ActFieldsProblem] {
        switch field.fieldClass {
        case .modelFilled:
            guard !mayBeModelFilled(field.path, kind: field.kind, knownTable: knownTable) else { return [] }
            return field.kind == .string ? [.notModelFillable(field.path)] : [.notAString(field.path)]
        case let .frozen(value):
            return hidesCharacters(value) ? [.hiddenCharacters(field.path)] : []
        case .absent:
            return []
        }
    }

    /// The fields of a binding made from `table`: one per row, in the
    /// table's order, and every problem with what was given.
    private static func tableFields(_ given: [ActField], of table: ActKnownTable)
        -> (fields: [ActField], problems: [ActFieldsProblem])
    {
        var found: [ActFieldsProblem] = []
        var byPath: [ActFieldPath: ActField] = [:]
        for field in given {
            if byPath[field.path] != nil {
                found.append(.fieldListedTwice(field.path))
                continue
            }
            byPath[field.path] = field
            guard let row = table.rows.first(where: { $0.path == field.path }) else {
                found.append(.fieldNotAllowed(field.path))
                continue
            }
            found += rowProblems(field, row: row, table: table)
        }

        var fields: [ActField] = []
        for row in table.rows {
            if let field = byPath[row.path] {
                fields.append(field)
                continue
            }
            switch row.rule {
            case .absent, .userFrozen(required: false):
                fields.append(ActField(path: row.path, fieldClass: .absent, kind: row.kind))
            case let .fixed(value):
                fields.append(ActField(path: row.path, fieldClass: .frozen(value), kind: row.kind))
            case .modelFilled, .userFrozen(required: true):
                found.append(.missingField(row.path))
            }
        }
        return (fields, found)
    }

    /// One given field against its row.
    private static func rowProblems(_ field: ActField, row: ActKnownTable.Row, table: ActKnownTable)
        -> [ActFieldsProblem]
    {
        let isID = row.path == ActFieldPath(key: "id")
        switch (row.rule, field.fieldClass) {
        case (.absent, .absent), (.userFrozen(required: false), .absent), (.modelFilled, .modelFilled):
            return field.isModelFilled ? classProblems(field, knownTable: table) : []
        case (.absent, _):
            return [isID ? .upsertID : .fieldNotAllowed(field.path)]
        case (.modelFilled, .absent), (.userFrozen(required: true), .absent), (.fixed, .absent):
            return [.missingField(field.path)]
        case (.modelFilled, .frozen):
            return [.fieldNotAllowed(field.path)]
        case (.userFrozen, .modelFilled), (.fixed, .modelFilled):
            return classProblems(field, knownTable: table)
        case let (.userFrozen, .frozen(value)):
            guard kind(of: value) == row.kind, field.kind == row.kind else { return [.fieldNotAllowed(field.path)] }
            return classProblems(field, knownTable: table)
        case let (.fixed(fixed), .frozen(value)):
            guard fixed.encoded() == value.encoded(), field.kind == row.kind else {
                return [.fieldNotAllowed(field.path)]
            }
            return []
        }
    }

    /// A JSON value's kind.
    static func kind(of value: JSONValue) -> ActFieldKind {
        switch value {
        case .null: .null
        case .bool: .boolean
        case .int, .double: .number
        case .string: .string
        case .array: .array
        case .object: .object
        }
    }

    /// Whether any string in `value` — a key or a value, at any depth —
    /// holds a hidden character (`hidesCharacters(in:)`).
    static func hidesCharacters(_ value: JSONValue) -> Bool {
        switch value {
        case let .string(text):
            hidesCharacters(in: text)
        case let .array(values):
            values.contains(where: hidesCharacters)
        case let .object(members):
            members.contains { hidesCharacters(in: $0.key) || hidesCharacters($0.value) }
        case .null, .bool, .int, .double:
            false
        }
    }

    /// Whether `text` holds a character a person cannot see on the card: the
    /// rule the sanitiser strips model-filled text by (S1,
    /// `ActSanitiser.isInvisible`) — `InvisibleCharacters`' set and every
    /// other default-ignorable scalar but the joiners scripts and emoji need
    /// and a variation selector doing its job. A frozen literal is held to
    /// it (the full M8 review's BINDINGS-4), so an LRM, a soft hyphen or a
    /// Hangul filler cannot make the vendor receive other bytes than the
    /// card shows; the binding screen and the card may ask it too.
    public static func hidesCharacters(in text: String) -> Bool {
        var previous: Unicode.Scalar?
        for (index, scalar) in text.unicodeScalars.enumerated() {
            if ActSanitiser.isInvisible(scalar, at: index, after: previous) { return true }
            previous = scalar
        }
        return false
    }
}
