//  ActEnginesApartTests.swift — each engine's tool rules and connections,
//  kept apart (lane N of acting with ChatGPT, 2026-12-01; THREAT-MODEL T29,
//  the draft T45 (3)): Claude's stored rules keep their meaning, and no rule
//  of one engine — Always allow above all — ever reaches the other's tool of
//  the same names.

import Foundation
import Testing
@testable import GlintCore

// The same names on both engines: the case T29 is about. Each is a name both
// engines' rules take, so only the engine tells the two tools apart.
private let sameConnection = "claude.ai Linear"
private let sameWrite = "mcp__claude_ai_Linear__save_issue"
private let sameRead = "mcp__claude_ai_Linear__list_issues"

private func ref(_ engine: EngineID, _ tool: String, _ connection: String = sameConnection) throws -> ActToolRef {
    try #require(ActToolRef(engine: engine, connection: connection, tool: tool))
}

@Suite("A tool of one engine")
struct ActToolRefTests {
    /// Claude's ref takes exactly the names its calls are routed by: a tool
    /// that is one of the connection's own.
    @Test func claudesRefIsTheToolPartRule() {
        let cases: [(String, String)] = [
            ("claude.ai Linear", "mcp__claude_ai_Linear__save_issue"),
            ("claude.ai Linear", "mcp__claude_ai_Notion__save_issue"),
            ("claude.ai Linear", "save_issue"),
            ("claude.ai Linear (2)", "mcp__claude_ai_Linear__2___save_issue"),
            ("", "mcp____save_issue"),
            ("claude.ai Notion", "mcp__claude_ai_Notion__notion-create-pages"),
        ]
        for (connection, tool) in cases {
            let made = ActToolRef(engine: .claude, connection: connection, tool: tool) != nil
            #expect(made == (ActFields.toolPart(of: tool, server: connection) != nil), "\(connection) \(tool)")
        }
    }

    /// ChatGPT's: Codex's connector name and its own tool name, no prefix and
    /// no id; a name that hides characters, or a tool off the rule, is none.
    @Test func chatGPTsRefIsCodexsNames() {
        #expect(ActToolRef(engine: .chatgpt, connection: "Linear", tool: "save_issue") != nil)
        #expect(ActToolRef(engine: .chatgpt, connection: "Notion", tool: "notion-create-pages") != nil)
        #expect(ActToolRef(engine: .chatgpt, connection: "Pets", tool: "pets.prepare_pet_upload") != nil)
        for (connection, tool) in [("", "save_issue"), ("Linear", ""), ("Linear", "save issue"), ("Linear", "save/issue"),
                                   ("Lin\u{200B}ear", "save_issue"), ("Lin\near", "save_issue"),
                                   ("Linear", String(repeating: "a", count: 129)),
                                   (String(repeating: "L", count: 129), "save_issue")]
        {
            #expect(ActToolRef(engine: .chatgpt, connection: connection, tool: tool) == nil, "\(connection) \(tool)")
        }
        #expect(ActToolRef(engine: .chatgpt, connection: "Linear", tool: String(repeating: "a", count: 128)) != nil)
    }

    /// What a tool is, on Claude, is exactly what it was by its full name.
    @Test func claudesKindIsUnchanged() throws {
        for part in ["list_issues", "get_issue", "save_issue", "fetch_url", "delete_issue", "get_or_create_x"] {
            let tool = ActFields.toolPrefix(of: sameConnection) + part
            #expect(try ref(.claude, tool).kind == ActToolRules.kind(toolName: tool, serverName: sameConnection), "\(part)")
        }
        let notion = "mcp__claude_ai_Notion__notion-fetch"
        #expect(try ref(.claude, notion, "claude.ai Notion").kind == .webRead)
    }

    /// On ChatGPT, Codex's tool name read with the connector's own words.
    @Test func chatGPTsKindReadsCodexsNames() throws {
        #expect(try ref(.chatgpt, "list_issues", "Linear").kind == .read)
        #expect(try ref(.chatgpt, "save_issue", "Linear").kind == .write)
        #expect(try ref(.chatgpt, "notion-search", "Notion").kind == .read)
        #expect(try ref(.chatgpt, "notion-fetch", "Notion").kind == .webRead)
        #expect(try ref(.chatgpt, "notion-create-pages", "Notion").kind == .write)
        // `claude.ai` is a word of a ChatGPT connection's name like any other.
        #expect(ActFields.connectionWords("claude.ai Linear", engine: .chatgpt).isSuperset(of: ["claude", "ai", "linear"]))
        #expect(ActFields.connectionWords("claude.ai Linear", engine: .claude) == ActFields.connectionWords("claude.ai Linear"))
    }

    /// The key a rule is kept under names its engine: the same names are two
    /// keys.
    @Test func theSameNamesAreTwoKeys() throws {
        let claude = try ref(.claude, sameWrite)
        let chatgpt = try ref(.chatgpt, sameWrite)
        #expect(claude.key == .claude(tool: sameWrite))
        #expect(chatgpt.key == .chatgpt(connection: sameConnection, tool: sameWrite))
        #expect(claude.key != chatgpt.key)
        #expect(claude.key.engine == .claude)
        #expect(chatgpt.key.engine == .chatgpt)
    }
}

@Suite("Each engine's tool rules, apart (T29)")
@MainActor
struct ActToolRulesApartTests {
    /// THE MIGRATION RULE: there is none, because nothing moves. Claude's rules
    /// as stored today — `act.toolRules`, a flat map by full tool name, and
    /// `act.webReadsUnasked` — read through the per-engine way give exactly
    /// the rules the old way gives, tool for tool; reading writes nothing; and
    /// ChatGPT starts with no rule and its web reads asking.
    @Test func todaysStoredRulesKeepTheirMeaning() throws {
        let domain = try Suite()
        defer { domain.remove() }
        let stored: [String: Any] = [
            sameWrite: "allow", sameRead: "never", "mcp__claude_ai_Notion__notion-fetch": "ask",
            "mcp__claude_ai_Slack__slack_send_message": "allow", "Bash": "allow", "mcp__claude_ai_Linear__x": "maybe",
        ]
        domain.defaults.set(stored, forKey: "act.toolRules")
        domain.defaults.set(true, forKey: "act.webReadsUnasked")
        let before = try #require(domain.defaults.dictionary(forKey: "act.toolRules") as NSDictionary?)
        let store = ActToolRuleStore(defaults: domain.defaults, writes: true)
        let rules = store.rules(.claude)
        #expect(rules.engine == .claude)
        #expect(rules.webReadsUnasked)
        #expect(rules.overrides == [
            .claude(tool: sameWrite): .allow, .claude(tool: sameRead): .never,
            .claude(tool: "mcp__claude_ai_Notion__notion-fetch"): .ask,
            .claude(tool: "mcp__claude_ai_Slack__slack_send_message"): .allow,
        ])
        #expect(Dictionary(uniqueKeysWithValues: store.overrides.map { (ActToolRef.Key.claude(tool: $0.key), $0.value) })
            == rules.overrides, "the old way and the new agree")
        #expect(rules.rule(for: try ref(.claude, sameWrite)) == .allow)
        #expect(rules.rule(for: try ref(.claude, sameRead)) == .never)
        #expect(rules.rule(for: try ref(.claude, "mcp__claude_ai_Notion__notion-fetch", "claude.ai Notion")) == .ask)
        #expect(rules.rule(for: try ref(.claude, "mcp__claude_ai_Linear__get_issue")) == .allow, "a read's default")
        #expect(rules.rule(for: try ref(.claude, "mcp__claude_ai_Linear__delete_issue")) == .ask, "a write's default")
        // Tool for tool, the rule each runs under is the old way's.
        let corpus: [(String, String)] = [
            (sameConnection, sameWrite), (sameConnection, sameRead), (sameConnection, "mcp__claude_ai_Linear__get_issue"),
            (sameConnection, "mcp__claude_ai_Linear__fetch_url"), (sameConnection, "mcp__claude_ai_Linear__delete_issue"),
            ("claude.ai Notion", "mcp__claude_ai_Notion__notion-fetch"),
            ("claude.ai Slack", "mcp__claude_ai_Slack__slack_send_message"),
        ]
        for (connection, tool) in corpus {
            let old = ActToolRules.rule(for: tool, kind: ActToolRules.kind(toolName: tool, serverName: connection),
                                        overrides: store.overrides, webReadsUnasked: store.webReadsUnasked)
            #expect(rules.rule(for: try ref(.claude, tool, connection)) == old, "\(tool)")
        }
        // Nothing was rewritten, and ChatGPT starts with nothing.
        #expect(domain.defaults.dictionary(forKey: "act.toolRules") as NSDictionary? == before)
        #expect(store.rules(.chatgpt).overrides.isEmpty)
        #expect(!store.rules(.chatgpt).webReadsUnasked)
        #expect(domain.defaults.object(forKey: "act.chatgpt.toolRules") == nil)
    }

    /// A Claude Always allow never sends ChatGPT's tool of the same names,
    /// and a Claude Never never stops ChatGPT's: each runs under ChatGPT's
    /// own default — by the very same strings, and by the same service as
    /// each engine names it. Simulated mode keeps them apart in memory too.
    @Test(arguments: [true, false])
    func aClaudeRuleNeverReachesChatGPT(writes: Bool) throws {
        let domain = try Suite()
        defer { domain.remove() }
        let store = ActToolRuleStore(defaults: domain.defaults, writes: writes)
        store.set(.allow, for: try ref(.claude, sameWrite))
        store.set(.never, for: try ref(.claude, sameRead))
        store.setWebReadsUnasked(true, engine: .claude)
        let chatgpt = store.rules(.chatgpt)
        // The very same strings: on ChatGPT `mcp__…` is no read verb, so both
        // are writes, and ask.
        #expect(chatgpt.rule(for: try ref(.chatgpt, sameWrite)) == .ask, "Claude's Always allow is not ChatGPT's")
        #expect(chatgpt.rule(for: try ref(.chatgpt, sameRead)) == .ask, "Claude's Never is not ChatGPT's")
        #expect(chatgpt.override(for: try ref(.chatgpt, sameWrite)) == nil)
        #expect(chatgpt.override(for: try ref(.chatgpt, sameRead)) == nil)
        // The same service, as Codex names it.
        #expect(chatgpt.rule(for: try ref(.chatgpt, "save_issue", "Linear")) == .ask)
        #expect(chatgpt.rule(for: try ref(.chatgpt, "list_issues", "Linear")) == .allow, "a read runs by its default")
        #expect(chatgpt.rule(for: try ref(.chatgpt, "fetch_url", "Linear")) == .ask, "web reads ask: Claude's switch is not ChatGPT's")
        #expect(!store.webReadsUnasked(.chatgpt))
        #expect(store.rules(.claude).rule(for: try ref(.claude, sameWrite)) == .allow)
        #expect(store.rules(.claude).rule(for: try ref(.claude, sameRead)) == .never)
    }

    /// And the other way: ChatGPT's Always allow and Never touch neither
    /// Claude's rules nor what `act.toolRules` holds, byte for byte.
    @Test(arguments: [true, false])
    func aChatGPTRuleNeverReachesClaude(writes: Bool) throws {
        let domain = try Suite()
        defer { domain.remove() }
        let store = ActToolRuleStore(defaults: domain.defaults, writes: writes)
        store.set(.ask, for: sameWrite)
        let before = domain.defaults.object(forKey: "act.toolRules") as? NSDictionary
        store.set(.allow, for: try ref(.chatgpt, sameWrite))
        store.set(.never, for: try ref(.chatgpt, sameRead))
        store.setWebReadsUnasked(true, engine: .chatgpt)
        #expect(store.overrides == [sameWrite: .ask], "Claude's own, as Settings reads them")
        let claude = store.rules(.claude)
        #expect(claude.rule(for: try ref(.claude, sameWrite)) == .ask)
        #expect(claude.rule(for: try ref(.claude, sameRead)) == .allow, "a read runs by its default")
        #expect(!store.webReadsUnasked)
        #expect(!store.webReadsUnasked(.claude))
        #expect(domain.defaults.object(forKey: "act.toolRules") as? NSDictionary == before)
        #expect(store.rules(.chatgpt).rule(for: try ref(.chatgpt, sameWrite)) == .allow)
        #expect(store.rules(.chatgpt).rule(for: try ref(.chatgpt, sameRead)) == .never)
        #expect(store.webReadsUnasked(.chatgpt))
    }

    /// ChatGPT's web reads switch, turned on and then off, is off — in the
    /// store and in the rules an act keeps — so a web read asks again; and in
    /// writes mode what is stored is `false`, not merely something (the lane N
    /// review's important 1, its MU28 and MU29). Claude's switch never moves.
    @Test(arguments: [true, false])
    func chatGPTsWebReadsSwitchTurnsOff(writes: Bool) throws {
        let domain = try Suite()
        defer { domain.remove() }
        let store = ActToolRuleStore(defaults: domain.defaults, writes: writes)
        let fetch = try ref(.chatgpt, "fetch_url", "Linear")
        #expect(fetch.kind == .webRead)
        #expect(store.rules(.chatgpt).rule(for: fetch) == .ask, "absent is off")
        store.setWebReadsUnasked(true, engine: .chatgpt)
        #expect(store.webReadsUnasked(.chatgpt))
        #expect(store.rules(.chatgpt).rule(for: fetch) == .allow)
        store.setWebReadsUnasked(false, engine: .chatgpt)
        #expect(!store.webReadsUnasked(.chatgpt))
        #expect(!store.rules(.chatgpt).webReadsUnasked)
        #expect(store.rules(.chatgpt).rule(for: fetch) == .ask, "off again: a web read asks")
        #expect(!store.webReadsUnasked(.claude))
        if writes {
            #expect(domain.defaults.object(forKey: "act.chatgpt.webReadsUnasked") as? Bool == false)
        } else {
            #expect(domain.defaults.object(forKey: "act.chatgpt.webReadsUnasked") == nil, "simulated writes nothing")
        }
    }

    /// What is stored under ChatGPT's switch is on only when it is the Bool
    /// `true`: a literal `false` is off, and so is a string `bool(forKey:)`
    /// would read as on — a forged "YES" never lets a web read go unasked.
    @Test func chatGPTsWebReadsSwitchIsOnOnlyForAStoredTrue() throws {
        let domain = try Suite()
        defer { domain.remove() }
        let store = ActToolRuleStore(defaults: domain.defaults, writes: true)
        let key = "act.chatgpt.webReadsUnasked"
        let fetch = try ref(.chatgpt, "fetch_url", "Linear")
        let cases: [(Any, Bool)] = [(false, false), (true, true), ("YES", false), ("true", false), ("1", false),
                                    (0, false), ([true], false)]
        for (value, on) in cases {
            domain.defaults.set(value, forKey: key)
            #expect(store.webReadsUnasked(.chatgpt) == on, "\(value)")
            #expect(store.rules(.chatgpt).rule(for: fetch) == (on ? .allow : .ask), "\(value)")
        }
        domain.defaults.removeObject(forKey: key)
        #expect(!store.webReadsUnasked(.chatgpt))
    }

    /// The cap is on every rule together, across connections: two
    /// connections of 3,000 each are over it, and none of them is read —
    /// not the first 3,000, not each connection's own (the review's MU1, MU2).
    @Test func chatGPTsCapIsOnEveryConnectionTogether() {
        let each = 3_000
        #expect(each <= ActToolRulesCodec.maxEntries && 2 * each > ActToolRulesCodec.maxEntries)
        let tools = Dictionary(uniqueKeysWithValues: (0 ..< each).map { ("tool_\($0)", "allow") })
        #expect(ActToolRulesCodec.decode(["Linear": tools], engine: .chatgpt).count == each, "one is under the cap")
        #expect(ActToolRulesCodec.decode(["Linear": tools, "Notion": tools], engine: .chatgpt).isEmpty)
    }

    /// A rule set never answers for another engine's tool with its own rule
    /// or its kind's default: Ask, every time.
    @Test func aRuleSetAsksForAnotherEnginesTool() throws {
        let claude = ActToolRuleSet(engine: .claude, overrides: [.claude(tool: sameRead): .never], webReadsUnasked: true)
        #expect(claude.rule(for: try ref(.chatgpt, sameRead)) == .ask)
        #expect(claude.override(for: try ref(.chatgpt, sameRead)) == nil)
        #expect(claude.rule(for: try ref(.chatgpt, "list_issues", "Linear")) == .ask, "not even a read's default")
        let chatgpt = ActToolRuleSet(engine: .chatgpt, overrides: [.chatgpt(connection: sameConnection, tool: sameRead): .never],
                                     webReadsUnasked: true)
        #expect(chatgpt.rule(for: try ref(.claude, sameRead)) == .ask)
        #expect(chatgpt.override(for: try ref(.claude, sameRead)) == nil)
        // Another engine's keys are not kept at all.
        let mixed = ActToolRuleSet(engine: .chatgpt, overrides: [.claude(tool: sameWrite): .allow], webReadsUnasked: false)
        #expect(mixed.overrides.isEmpty)
    }

    /// A held call's rule by the names it came with (what App asks): Claude's
    /// exactly the old flat lookup's for every name that makes a ref; Ask for
    /// names that make none, and for another engine's call — even a ChatGPT
    /// call whose tool is literally a Claude full name with Claude's Always
    /// allow on it (the review's important 3, its probe).
    @Test func aHeldCallsRuleByItsNamesFailsClosed() throws {
        let claude = ActToolRuleSet(engine: .claude, overrides: [.claude(tool: sameWrite): .allow,
                                                                 .claude(tool: sameRead): .never],
                                    webReadsUnasked: true)
        let flat: [String: ActToolRule] = [sameWrite: .allow, sameRead: .never]
        let corpus: [(String, String)] = [
            (sameConnection, sameWrite), (sameConnection, sameRead), (sameConnection, "mcp__claude_ai_Linear__get_issue"),
            (sameConnection, "mcp__claude_ai_Linear__fetch_url"), (sameConnection, "mcp__claude_ai_Linear__delete_issue"),
            ("claude.ai Notion", "mcp__claude_ai_Notion__notion-fetch"),
        ]
        for (connection, tool) in corpus {
            let old = ActToolRules.rule(for: tool, kind: ActToolRules.kind(toolName: tool, serverName: connection),
                                        overrides: flat, webReadsUnasked: true)
            #expect(claude.rule(engine: .claude, connection: connection, tool: tool) == old, "\(tool)")
        }
        // Names that make no ref: a tool not of the connection, a bare name.
        #expect(claude.rule(engine: .claude, connection: sameConnection, tool: "mcp__claude_ai_Notion__list_pages") == .ask)
        #expect(claude.rule(engine: .claude, connection: sameConnection, tool: "list_issues") == .ask)
        #expect(claude.rule(engine: .claude, connection: "", tool: "") == .ask)
        // Another engine's call, of the very same strings: Ask, not Claude's allow.
        #expect(claude.rule(engine: .chatgpt, connection: sameConnection, tool: sameWrite) == .ask)
        #expect(claude.rule(engine: .chatgpt, connection: "Linear", tool: "list_issues") == .ask, "not a read's default")
        let chatgpt = ActToolRuleSet.byDefault(.chatgpt)
        #expect(chatgpt.rule(engine: .chatgpt, connection: sameConnection, tool: sameWrite) == .ask)
        #expect(chatgpt.rule(engine: .chatgpt, connection: "Linear", tool: "list_issues") == .allow, "a read's default")
        #expect(chatgpt.rule(engine: .chatgpt, connection: "Linear", tool: "save issue") == .ask, "no ref")
        #expect(chatgpt.rule(engine: .chatgpt, connection: "Lin\u{200B}ear", tool: "list_issues") == .ask, "no ref")
        #expect(chatgpt.rule(engine: .claude, connection: sameConnection, tool: "mcp__claude_ai_Linear__get_issue") == .ask)
        // With no store: every kind by its default, web reads asking — App's
        // empty overrides and `false`, as before.
        #expect(ActToolRuleSet.byDefault(.claude) == ActToolRuleSet(engine: .claude, overrides: [:], webReadsUnasked: false))
        #expect(ActToolRuleSet.byDefault(.claude).rule(engine: .claude, connection: sameConnection,
                                                        tool: "mcp__claude_ai_Linear__fetch_url") == .ask)
        #expect(ActToolRuleSet.byDefault(.claude).rule(engine: .claude, connection: sameConnection, tool: sameRead) == .allow)
    }

    /// ChatGPT's rules round-trip under their own key, as a map of
    /// connections to tools — names and rules only.
    @Test func chatGPTsRulesAreKeptByConnectionAndTool() throws {
        let domain = try Suite()
        defer { domain.remove() }
        let store = ActToolRuleStore(defaults: domain.defaults, writes: true)
        store.set(.allow, for: try ref(.chatgpt, "save_issue", "Linear"))
        store.set(.never, for: try ref(.chatgpt, "save_issue", "Notion"))
        let stored = try #require(domain.defaults.dictionary(forKey: "act.chatgpt.toolRules") as? [String: [String: String]])
        #expect(stored == ["Linear": ["save_issue": "allow"], "Notion": ["save_issue": "never"]])
        store.set(nil, for: try ref(.chatgpt, "save_issue", "Linear"))
        #expect(store.rules(.chatgpt).overrides == [.chatgpt(connection: "Notion", tool: "save_issue"): .never])
    }

    /// Read back strictly: a connection that is no name, a tool off Codex's
    /// rule, a rule that is none of the three or a shape that is not the
    /// map is dropped; more than the cap in all drops every one.
    @Test func chatGPTsRulesAreReadBackStrictly() throws {
        let read = { (value: Any?) in ActToolRulesCodec.decode(value, engine: .chatgpt) }
        let stored: [String: Any] = [
            "Linear": ["save_issue": "allow", "list_issues": "sometimes", "bad tool": "never", "get_issue": 1],
            "": ["save_issue": "never"], "Lin\u{200B}ear": ["save_issue": "never"], "Notion": "allow",
        ]
        #expect(read(stored) == [.chatgpt(connection: "Linear", tool: "save_issue"): .allow])
        #expect(read(nil).isEmpty)
        #expect(read(["allow"]).isEmpty)
        #expect(read([sameWrite: "allow"]).isEmpty, "Claude's flat shape is no ChatGPT rule")
        let tooMany: [String: Any] = ["Linear": Dictionary(uniqueKeysWithValues: (0 ... ActToolRulesCodec.maxEntries).map {
            ("tool_\($0)", "ask")
        })]
        #expect(read(tooMany).isEmpty)
        // Claude's per-engine read is its old one.
        #expect(ActToolRulesCodec.decode([sameWrite: "allow", "Bash": "allow"], engine: .claude) == [.claude(tool: sameWrite): .allow])
        #expect(ActToolRulesCodec.decode(stored, engine: .claude).isEmpty)
        // And writing leaves another engine's keys out.
        let mixed: [ActToolRef.Key: ActToolRule] = [.claude(tool: sameWrite): .allow,
                                                    .chatgpt(connection: "Linear", tool: "save_issue"): .never]
        #expect(ActToolRulesCodec.encode(mixed, engine: .claude) as? [String: String] == [sameWrite: "allow"])
        #expect(ActToolRulesCodec.encode(mixed, engine: .chatgpt) as? [String: [String: String]]
            == ["Linear": ["save_issue": "never"]])
    }

    /// Reset and prune are each engine's: ChatGPT's reach none of Claude's
    /// rules, and Claude's none of ChatGPT's — and, as on Claude, a prune
    /// drops Always allow only.
    @Test func resetAndPruneStayWithTheirEngine() throws {
        let domain = try Suite()
        defer { domain.remove() }
        let store = ActToolRuleStore(defaults: domain.defaults, writes: true)
        store.set(.allow, for: try ref(.claude, sameWrite))
        store.set(.allow, for: try ref(.chatgpt, sameWrite))
        store.set(.never, for: try ref(.chatgpt, sameRead))
        store.set(.allow, for: try ref(.chatgpt, "save_issue", "Notion"))
        store.pruneAllows(.chatgpt, stillConnected: ["Notion"])
        #expect(store.rules(.chatgpt).overrides == [.chatgpt(connection: sameConnection, tool: sameRead): .never,
                                                    .chatgpt(connection: "Notion", tool: "save_issue"): .allow])
        #expect(store.overrides == [sameWrite: .allow])
        store.resetRules(.chatgpt, connection: "Notion")
        #expect(store.rules(.chatgpt).overrides == [.chatgpt(connection: sameConnection, tool: sameRead): .never])
        store.pruneAllows(.claude, stillConnected: [])
        #expect(store.overrides.isEmpty)
        #expect(store.rules(.chatgpt).overrides == [.chatgpt(connection: sameConnection, tool: sameRead): .never])
        store.resetRules(.claude, connection: sameConnection)
        #expect(store.rules(.chatgpt).overrides.count == 1)
        store.resetRules(.chatgpt, connection: sameConnection)
        #expect(store.rules(.chatgpt).overrides.isEmpty)
    }
}

@Suite("Each engine's connections, apart (T29)")
@MainActor
struct ActConnectionsApartTests {
    private static let linear = ActConnection(name: "claude.ai Linear", status: "connected",
                                              tools: ["mcp__claude_ai_Linear__save_issue",
                                                      "mcp__claude_ai_Linear__list_teams"])

    /// Claude's cache as stored today reads the same the per-engine way, and
    /// ChatGPT's starts empty under its own key.
    @Test(arguments: [true, false])
    func todaysStoredConnectionsKeepTheirMeaning(writes: Bool) throws {
        let domain = try Suite()
        defer { domain.remove() }
        let stored: [[String: Any]] = [
            ["name": "claude.ai Linear", "status": "connected",
             "tools": ["mcp__claude_ai_Linear__save_issue", "mcp__claude_ai_Linear__list_teams"]],
            ["name": "claude.ai Notion", "tools": ["save_issue"]],
        ]
        domain.defaults.set(stored, forKey: "act.connections")
        let store = ActConnectionsStore(defaults: domain.defaults, writes: writes)
        #expect(store.connections == [Self.linear])
        #expect(store.connections(.claude) == [Self.linear])
        #expect(store.connections(.chatgpt).isEmpty)
        #expect(ActConnectionsCache.decode(stored, engine: .claude) == ActConnectionsCache.decode(stored))
    }

    /// ChatGPT's listing goes under its own key, with Codex's tool names;
    /// Claude's stays byte for byte, and neither engine reads the other's.
    @Test(arguments: [true, false])
    func chatGPTsListingIsItsOwn(writes: Bool) throws {
        let domain = try Suite()
        defer { domain.remove() }
        let store = ActConnectionsStore(defaults: domain.defaults, writes: writes)
        store.replace([Self.linear])
        let before = domain.defaults.object(forKey: "act.connections") as? NSArray
        let chatgpt = [ActConnection(name: "Linear", status: "connected", tools: ["save_issue", "list_teams"])]
        store.replace(chatgpt, engine: .chatgpt)
        #expect(store.connections(.chatgpt) == chatgpt)
        #expect(store.connections == [Self.linear])
        #expect(store.connections(.claude) == [Self.linear])
        #expect(domain.defaults.object(forKey: "act.connections") as? NSArray == before)
        if writes {
            #expect(domain.defaults.object(forKey: "act.chatgpt.connections.2") != nil)
        } else {
            #expect(domain.defaults.object(forKey: "act.chatgpt.connections.2") == nil)
        }
        // The key before decision A (2026-12-04), which held Codex's own
        // apps too, is never written again.
        #expect(domain.defaults.object(forKey: "act.chatgpt.connections") == nil)
        store.replace([], engine: .claude)
        #expect(store.connections(.chatgpt) == chatgpt)
    }

    /// Each engine's tools are read by its own names: Codex's are no Claude
    /// tool, and Claude's full names are no Codex connection's.
    @Test func eachEnginesToolsAreItsOwnNames() {
        let codex: [[String: Any]] = [["name": "Linear", "status": "connected", "tools": ["save_issue"]]]
        #expect(ActConnectionsCache.decode(codex, engine: .chatgpt)
            == [ActConnection(name: "Linear", status: "connected", tools: ["save_issue"])])
        #expect(ActConnectionsCache.decode(codex, engine: .claude).isEmpty)
        let bad: [[String: Any]] = [["name": "Linear", "tools": ["save issue"]], ["name": "", "tools": ["x"]],
                                    ["name": "Notion", "status": "gone", "tools": ["x"]]]
        #expect(ActConnectionsCache.decode(bad, engine: .chatgpt).isEmpty)
    }
}

@Suite("Each engine's preference keys")
@MainActor
struct ActPreferenceKeysPerEngineTests {
    /// Claude's are the table's own, byte for byte; ChatGPT's are its own,
    /// none of them a case of the table and none sounding like content.
    @Test func claudesAreTheTablesAndChatGPTsAreApart() {
        #expect(GlintPreferenceKey.actToolRulesKey(.claude) == GlintPreferenceKey.actToolRules.rawValue)
        #expect(GlintPreferenceKey.actConnectionsKey(.claude) == GlintPreferenceKey.actConnections.rawValue)
        #expect(GlintPreferenceKey.actWebReadsUnaskedKey(.claude) == GlintPreferenceKey.actWebReadsUnasked.rawValue)
        #expect(ActToolRuleStore.rulesKey == GlintPreferenceKey.actToolRulesKey(.claude))
        #expect(ActConnectionsStore.key == GlintPreferenceKey.actConnectionsKey(.claude))
        let chatgpt = [GlintPreferenceKey.actToolRulesKey(.chatgpt), GlintPreferenceKey.actConnectionsKey(.chatgpt),
                       GlintPreferenceKey.actWebReadsUnaskedKey(.chatgpt)]
        #expect(chatgpt == ["act.chatgpt.toolRules", "act.chatgpt.connections.2", "act.chatgpt.webReadsUnasked"])
        let all = Set(GlintPreferenceKey.allCases.map(\.rawValue))
        for key in chatgpt {
            #expect(!all.contains(key), "\(key)")
            for word in ["prompt", "selection", "result", "answer", "history", "text", "image"] {
                #expect(!key.lowercased().contains(word), "\(key) sounds like content")
            }
        }
        #expect(!GlintPreferenceKey.retired.contains { chatgpt.contains($0) })
        // Decision A (2026-12-04): the first ChatGPT key listed Codex's own
        // apps beside the user's; it is retired, so a launch drops it.
        #expect(GlintPreferenceKey.retired.contains("act.chatgpt.connections"))
    }
}
