//  ActToolRules.swift — the user's own rule for each tool of a connection, and
//  what a tool is by its name (the owner's block of 2026-11-12, PLAN §3.9; the
//  build spec §7).
//
//  "The limits are the user's": Settings › Connections sets any tool to Always
//  allow, Ask or Never, as Claude does. Where the user has said nothing, the
//  tool's NAME decides the default, and every doubt is one more question:
//
//    - A READ is a tool whose own first word — after any words of the
//      connection's name — is a read verb (`list`, `get`, `search`, …), and
//      whose name holds no write word anywhere as a whole word. Its default is
//      Always allow: Claude looks things up without asking.
//    - A WEB READ is a read whose words name the web (`fetch`, `url`, `link`,
//      …): it could carry the selection to an address the selection names, so
//      it asks by default unless the user switched that off (`webReadsUnasked`).
//    - Everything else is a WRITE, and asks. A write set to Always allow still
//      sits in `permissions.ask`: Glint answers its call itself, with the
//      sanitised input (the spec's §0.3), so it never goes in the CLI's allow
//      list (`ActToolLists`).
//
//  Only the user's overrides are stored (`act.toolRules`, sparse, by full tool
//  name), and they are read back strictly: an entry that is not a tool's name
//  and one of the three rules is dropped. Nothing here is content: a tool's
//  name, a rule and a switch. Those are Claude's; ChatGPT's are kept apart,
//  by connection and tool, under keys of their own (lane N of acting with
//  ChatGPT, T29: `ActToolRules+Engines.swift`).

import Foundation

/// What the user set a tool to — or, absent, its kind's default.
public enum ActToolRule: String, Sendable, Equatable, CaseIterable {
    /// Runs without a preview: a read through the CLI's allow list, a write
    /// through Glint's own answer (still never unread past `ActAlways`).
    case allow
    /// The preview every time.
    case ask
    /// Never loaded: `--disallowedTools`, by exact name.
    case never
}

/// What a tool is, by its name.
public enum ActToolKind: Sendable, Equatable, CaseIterable {
    case read, webRead, write
}

public enum ActToolRules {
    /// The first own words that make a tool a read (spec §7). `resolve` is not
    /// one: `resolve_diff_thread` changes a thread.
    public static let readVerbs: Set<String> = [
        "list", "get", "search", "find", "read", "fetch", "lookup", "query", "describe", "whoami", "view", "show",
    ]

    /// The words that make a read a web read (spec §7).
    public static let webWords: Set<String> = [
        "fetch", "url", "uri", "download", "browse", "navigate", "http", "href", "link", "web", "crawl", "scrape",
    ]

    /// A whole word of these anywhere in a tool's name makes it a write: the
    /// typed design's removed words, the spec's write verbs, and a few more
    /// verbs that change things wherever they stand in a name
    /// (`find_and_replace`, `get_or_assign`). **Less the web words**: the
    /// removed list holds `fetch`, `url` and `download`, which would make
    /// `notion-fetch` and `fetch_url` writes, where the spec has them as the
    /// web reads they are; a web read asks by default either way.
    public static let writeWords: Set<String> = Set(ActFields.removedToolWords)
        .union([
            // The spec's §7.
            "create", "save", "update", "set", "add", "send", "post", "mark", "resolve", "upsert", "edit", "merge",
            // Glint's: verbs that are seldom a thing's name.
            "replace", "overwrite", "modify", "write", "insert", "append", "assign", "unassign", "rename", "reset",
            "apply", "attach", "detach", "enable", "disable", "toggle", "revert", "rollback", "increment",
            "decrement", "reopen", "unsubscribe", "unfollow", "unpin", "untag",
        ])
        .subtracting(webWords)

    /// What a tool is: `toolPart` is its own name after its server's prefix
    /// (`save_issue`), `connectionWords` the connection's
    /// (`ActFields.connectionWords`). A name with no words is a write.
    public static func kind(toolPart: String, connectionWords: Set<String>) -> ActToolKind {
        let all = ActFields.words(of: toolPart)
        let own = ActFields.ownWords(of: toolPart, connectionWords: connectionWords)
        guard let first = own.first, readVerbs.contains(first) else { return .write }
        // Whole words, and `status_update` as two in a row.
        let joined = "_" + all.joined(separator: "_") + "_"
        guard !writeWords.contains(where: { joined.contains("_" + $0 + "_") }) else { return .write }
        return all.contains(where: webWords.contains) ? .webRead : .read
    }

    /// The kind of a full tool name on `serverName` — a write when the name is
    /// not one of the server's (`ActFields.toolPart`).
    public static func kind(toolName: String, serverName: String) -> ActToolKind {
        guard let part = ActFields.toolPart(of: toolName, server: serverName) else { return .write }
        return kind(toolPart: part, connectionWords: ActFields.connectionWords(serverName))
    }

    /// A kind's rule when the user has set none.
    public static func defaultRule(for kind: ActToolKind, webReadsUnasked: Bool) -> ActToolRule {
        switch kind {
        case .read: .allow
        case .webRead: webReadsUnasked ? .allow : .ask
        case .write: .ask
        }
    }

    /// The rule a tool runs under: the user's, or its kind's default.
    public static func rule(for toolName: String, kind: ActToolKind, overrides: [String: ActToolRule],
                            webReadsUnasked: Bool) -> ActToolRule
    {
        overrides[toolName] ?? defaultRule(for: kind, webReadsUnasked: webReadsUnasked)
    }

    /// A full tool name as the CLI writes one: `mcp__<server>__<tool>` (S8).
    public static func isToolName(_ name: String) -> Bool {
        name.wholeMatch(of: /mcp__[A-Za-z0-9_-]+__[A-Za-z0-9_.-]{1,64}/) != nil
    }
}

/// The three lists an act conversation's process is set up with, every name
/// exact and sorted (spec §7): what runs without asking, what asks, what is
/// never loaded.
public struct ActToolLists: Sendable, Equatable {
    /// `permissions.allow`: reads (and web reads) the rule lets run. Never a
    /// write, whatever its rule.
    public let allowed: [String]
    /// `permissions.ask`: every tool set to Ask, and every write set to Always
    /// allow, which Glint answers itself.
    public let asked: [String]
    /// `--disallowedTools`.
    public let never: [String]

    public init(allowed: [String], asked: [String], never: [String]) {
        self.allowed = allowed
        self.asked = asked
        self.never = never
    }

    /// The lists for `connections` under `overrides`. A tool that is not one
    /// of its connection's own (`ActFields.toolPart`) is in none of them: it
    /// is not loaded, and the act invariant keeps it out by name.
    public static func make(connections: [ActConnection], overrides: [String: ActToolRule],
                            webReadsUnasked: Bool) -> ActToolLists
    {
        var allowed: Set<String> = []
        var asked: Set<String> = []
        var never: Set<String> = []
        for connection in connections {
            let words = ActFields.connectionWords(connection.name)
            for tool in connection.tools {
                guard let part = ActFields.toolPart(of: tool, server: connection.name) else { continue }
                let kind = ActToolRules.kind(toolPart: part, connectionWords: words)
                switch ActToolRules.rule(for: tool, kind: kind, overrides: overrides,
                                         webReadsUnasked: webReadsUnasked)
                {
                case .allow where kind == .write: asked.insert(tool)
                case .allow: allowed.insert(tool)
                case .ask: asked.insert(tool)
                case .never: never.insert(tool)
                }
            }
        }
        return ActToolLists(allowed: allowed.sorted(), asked: asked.sorted(), never: never.sorted())
    }

    /// The same, under what `store` holds now.
    @MainActor
    public static func make(connections: [ActConnection], store: ActToolRuleStore) -> ActToolLists {
        make(connections: connections, overrides: store.overrides, webReadsUnasked: store.webReadsUnasked)
    }
}

/// `act.toolRules` as stored: `[full tool name: raw rule]`.
public enum ActToolRulesCodec {
    /// The most overrides read back; past it, none are (a file that size is
    /// not one Glint wrote).
    public static let maxEntries = 4_096

    public static func encode(_ overrides: [String: ActToolRule]) -> [String: String] {
        overrides.mapValues(\.rawValue)
    }

    /// What was stored, every entry checked: a key that is not a full tool
    /// name, or a value that is not one of the three rules, drops that entry.
    public static func decode(_ value: Any?) -> [String: ActToolRule] {
        guard let entries = value as? [String: Any], entries.count <= maxEntries else { return [:] }
        var out: [String: ActToolRule] = [:]
        for (tool, raw) in entries {
            guard ActToolRules.isToolName(tool), let text = raw as? String, let rule = ActToolRule(rawValue: text)
            else { continue }
            out[tool] = rule
        }
        return out
    }
}

/// The user's tool rules, in `UserDefaults` — or, in simulated mode, in memory
/// only, so `Tools/run.sh --simulated` never writes the user's own.
@MainActor
public final class ActToolRuleStore {
    public static let rulesKey = GlintPreferenceKey.actToolRules.rawValue
    public static let webReadsKey = GlintPreferenceKey.actWebReadsUnasked.rawValue

    private let defaults: UserDefaults
    private let writes: Bool
    private var memoryRules: [String: ActToolRule] = [:]
    private var memoryWebReads = false
    /// ChatGPT's, in simulated mode (lane N): never Claude's maps above.
    private var memoryChatGPTRules: [ActToolRef.Key: ActToolRule] = [:]
    private var memoryChatGPTWebReads = false

    public init(defaults: UserDefaults = .standard, writes: Bool) {
        self.defaults = defaults
        self.writes = writes
    }

    /// The user's overrides, by full tool name.
    public var overrides: [String: ActToolRule] {
        writes ? ActToolRulesCodec.decode(defaults.object(forKey: Self.rulesKey)) : memoryRules
    }

    /// Whether web reads run without asking; absent is off.
    public var webReadsUnasked: Bool {
        writes ? defaults.bool(forKey: Self.webReadsKey) : memoryWebReads
    }

    /// The user's override for `tool`, if any.
    public func override(for tool: String) -> ActToolRule? {
        overrides[tool]
    }

    /// Sets `tool`'s override; `nil` returns it to its default. A name that is
    /// not a full tool name is ignored.
    public func set(_ rule: ActToolRule?, for tool: String) {
        guard ActToolRules.isToolName(tool) else { return }
        var next = overrides
        next[tool] = rule
        store(next)
    }

    public func setWebReadsUnasked(_ on: Bool) {
        if writes {
            defaults.set(on, forKey: Self.webReadsKey)
        } else {
            memoryWebReads = on
        }
    }

    /// Every override of `serverName`'s tools removed: Settings' "Reset to
    /// defaults".
    public func resetRules(serverName: String) {
        let prefix = ActFields.toolPrefix(of: serverName)
        store(overrides.filter { !$0.key.hasPrefix(prefix) })
    }

    /// After a listing (T29): every **Always allow** override of a tool whose
    /// connection is not among `stillConnected` (`ActConnectionsCache
    /// .stillConnected`) is dropped — the display name is all Glint has, and
    /// what comes back under it may be another account's. Ask and Never stay:
    /// dropping them would loosen.
    public func pruneAllows(stillConnected: Set<String>) {
        let prefixes = stillConnected.map(ActFields.toolPrefix(of:))
        store(overrides.filter { tool, rule in
            rule != .allow || prefixes.contains(where: tool.hasPrefix)
        })
    }

    private func store(_ overrides: [String: ActToolRule]) {
        if writes {
            defaults.set(ActToolRulesCodec.encode(overrides), forKey: Self.rulesKey)
        } else {
            memoryRules = overrides
        }
    }

    // MARK: - Each engine's (lane N of acting with ChatGPT, 2026-12-01; T29)

    // Claude's go through the methods above, unchanged, under `act.toolRules`;
    // ChatGPT's under a key of their own. No method here reads one engine's
    // rules for another's tool (`ActToolRules+Engines.swift`).

    /// `engine`'s rules now, as the value an act keeps for its whole life:
    /// Claude's exactly as `overrides` and `webReadsUnasked` read them.
    public func rules(_ engine: EngineID) -> ActToolRuleSet {
        switch engine {
        case .claude:
            var keyed: [ActToolRef.Key: ActToolRule] = [:]
            for (tool, rule) in overrides {
                keyed[.claude(tool: tool)] = rule
            }
            return ActToolRuleSet(engine: .claude, overrides: keyed, webReadsUnasked: webReadsUnasked)
        case .chatgpt:
            return ActToolRuleSet(engine: .chatgpt, overrides: chatGPTOverrides, webReadsUnasked: webReadsUnasked(.chatgpt))
        }
    }

    /// Sets `ref`'s override in its own engine's rules; `nil` returns it to
    /// its default. Claude's through `set(_:for:)`, as Settings sets it.
    public func set(_ rule: ActToolRule?, for ref: ActToolRef) {
        switch ref.engine {
        case .claude:
            set(rule, for: ref.tool)
        case .chatgpt:
            var next = chatGPTOverrides
            next[ref.key] = rule
            storeChatGPT(next)
        }
    }

    /// Whether `engine`'s web reads run without asking; absent is off.
    /// ChatGPT's is on only for a stored Bool `true`: a string such as "YES"
    /// or "1", which `bool(forKey:)` would read as on, is off (the lane N
    /// review's minor). Claude's reads as it always has.
    public func webReadsUnasked(_ engine: EngineID) -> Bool {
        switch engine {
        case .claude: webReadsUnasked
        case .chatgpt:
            writes
                ? (defaults.object(forKey: GlintPreferenceKey.actWebReadsUnaskedKey(.chatgpt)) as? Bool) == true
                : memoryChatGPTWebReads
        }
    }

    public func setWebReadsUnasked(_ on: Bool, engine: EngineID) {
        switch engine {
        case .claude:
            setWebReadsUnasked(on)
        case .chatgpt:
            if writes {
                defaults.set(on, forKey: GlintPreferenceKey.actWebReadsUnaskedKey(.chatgpt))
            } else {
                memoryChatGPTWebReads = on
            }
        }
    }

    /// Every override of `connection`'s tools on `engine` removed: that
    /// engine's "Reset to defaults".
    public func resetRules(_ engine: EngineID, connection: String) {
        switch engine {
        case .claude:
            resetRules(serverName: connection)
        case .chatgpt:
            storeChatGPT(chatGPTOverrides.filter { key, _ in
                guard case let .chatgpt(name, _) = key else { return false }
                return name != connection
            })
        }
    }

    /// After `engine`'s listing (T29): its Always allow overrides of every
    /// connection not in `stillConnected` dropped — Ask and Never stay, since
    /// dropping them would loosen.
    public func pruneAllows(_ engine: EngineID, stillConnected: Set<String>) {
        switch engine {
        case .claude:
            pruneAllows(stillConnected: stillConnected)
        case .chatgpt:
            storeChatGPT(chatGPTOverrides.filter { key, rule in
                guard rule == .allow else { return true }
                guard case let .chatgpt(name, _) = key else { return false }
                return stillConnected.contains(name)
            })
        }
    }

    private var chatGPTOverrides: [ActToolRef.Key: ActToolRule] {
        writes
            ? ActToolRulesCodec.decode(defaults.object(forKey: GlintPreferenceKey.actToolRulesKey(.chatgpt)),
                                       engine: .chatgpt)
            : memoryChatGPTRules
    }

    private func storeChatGPT(_ overrides: [ActToolRef.Key: ActToolRule]) {
        if writes {
            defaults.set(ActToolRulesCodec.encode(overrides, engine: .chatgpt),
                         forKey: GlintPreferenceKey.actToolRulesKey(.chatgpt))
        } else {
            memoryChatGPTRules = overrides.filter { $0.key.engine == .chatgpt }
        }
    }
}

/// What earlier act designs kept and this one does not (spec §7): removed at a
/// live launch, never read and never converted.
public enum ActRetiredPreferences {
    public static func remove(from defaults: UserDefaults) {
        for key in GlintPreferenceKey.retired {
            defaults.removeObject(forKey: key)
        }
    }
}
