//  ActToolRulesTests.swift — what a tool is by its name, the user's rule for
//  it, and the lists an act conversation's process is set up with (the
//  owner's block of 2026-11-12; the build spec §7).

import Foundation
import Testing
@testable import GlintCore

private let linear = "claude.ai Linear"
private let slack = "claude.ai Slack"
private let notion = "claude.ai Notion"

private func kind(_ tool: String, _ server: String = linear) -> ActToolKind {
    ActToolRules.kind(toolName: ActFields.toolPrefix(of: server) + tool, serverName: server)
}

private func full(_ tool: String, _ server: String = linear) -> String {
    ActFields.toolPrefix(of: server) + tool
}

private func connection(_ server: String, _ tools: [String], status: String? = "connected") -> ActConnection {
    ActConnection(name: server, status: status, tools: tools.map { full($0, server) })
}

// Each store test's defaults domain is `PreferenceStoreTests`' `Suite`: a
// fixed name per test and per checkout, GlintCore's one maker of a defaults
// suite (`TestDefaultsGrepTests`).

@Suite("What a tool is, by its name")
struct ActToolKindTests {
    /// The spec's own examples, each way.
    @Test func theSpecsReads() {
        #expect(kind("list_issues") == .read)
        #expect(kind("get_issue") == .read)
        #expect(kind("list_teams") == .read)
        #expect(kind("slack_read_channel", slack) == .read, "the connection's own word comes first")
        #expect(kind("notion-search", notion) == .read)
    }

    @Test func theSpecsWebReads() {
        #expect(kind("notion-fetch", notion) == .webRead)
        #expect(kind("fetch_url") == .webRead)
        #expect(kind("get_issue_link") == .webRead)
        #expect(kind("search_web") == .webRead)
    }

    @Test func theSpecsWrites() {
        #expect(kind("save_issue") == .write)
        #expect(kind("get_or_create_x") == .write, "a write word anywhere")
        #expect(kind("resolve_diff_thread") == .write, "resolve is no read verb")
        #expect(kind("mark_notification") == .write)
        #expect(kind("slack_send_message", slack) == .write)
        #expect(kind("notion-create-pages", notion) == .write)
        #expect(kind("delete_issue") == .write)
    }

    /// A read verb first is not enough: a write word anywhere, as a whole
    /// word, makes it a write — `status_update` as two in a row.
    @Test func aWriteWordAnywhereIsAWrite() {
        for tool in ["find_and_replace", "get_and_update", "search_and_delete", "list_and_archive",
                     "get_status_update", "getOrCreateIssue", "read_and_mark", "query-then-send"]
        {
            #expect(kind(tool) == .write, "\(tool)")
        }
    }

    /// Whole words, so a plural or a longer word is not the write word.
    @Test func wordsAreWhole() {
        #expect(kind("list_updates") == .read)
        #expect(kind("get_settings") == .read, "settings is not set")
        #expect(kind("get_address") == .read, "address is not add")
        #expect(kind("search_posts") == .read, "posts is not post")
        #expect(kind("list_saved_views") == .read)
    }

    /// The removed list's web words are web reads, never writes: the spec's
    /// own examples need it (`notion-fetch`, `fetch_url`).
    @Test func theWebWordsAreNotWriteWords() {
        #expect(ActToolRules.writeWords.isDisjoint(with: ActToolRules.webWords))
        #expect(ActToolRules.writeWords.isSuperset(of: Set(ActFields.removedToolWords).subtracting(ActToolRules.webWords)))
        #expect(ActToolRules.writeWords.isSuperset(of: ["create", "save", "update", "set", "add", "send", "post", "mark",
                                                         "resolve", "upsert", "edit", "merge"]))
    }

    /// Every doubt is a write: no read verb first, no words, a name that is
    /// not the server's.
    @Test func anythingElseIsAWrite() {
        #expect(kind("issue_get") == .write)
        #expect(kind("whatever") == .write)
        #expect(ActToolRules.kind(toolPart: "", connectionWords: []) == .write)
        #expect(ActToolRules.kind(toolName: "mcp__claude_ai_Slack__list_channels", serverName: linear) == .write,
                "not this server's tool")
        #expect(ActToolRules.kind(toolName: "list_issues", serverName: linear) == .write, "not a full name")
    }

    /// The connection's name comes off the front however it is written, so a
    /// read behind it is still a read — and only from the front (moved here
    /// from the typed design's word tests).
    @Test func theConnectionsNameComesOffTheFrontWholeOrInWords() {
        #expect(kind("clickup_list_tasks", "claude.ai ClickUp") == .read)
        #expect(kind("google_calendar_list_events", "claude.ai Google Calendar") == .read)
        #expect(kind("google_calendar_create_event", "claude.ai Google Calendar") == .write)
        #expect(kind("create_list") == .write, "a read verb later in the name is not the verb")
        #expect(ActFields.ownWords(of: "linear", connectionWords: ["linear"]) == ["linear"])
        #expect(ActFields.connectionWords("claude.ai ClickUp") == ["click", "up", "clickup"])
        #expect(ActFields.connectionWords("claude.ai Google Calendar") == ["google", "calendar"])
    }

    /// The typed design's removed words, pinned: each makes a write of a
    /// read, but for the web words, which make a web read.
    @Test func theRemovedWordsArePinned() {
        #expect(ActFields.removedToolWords == [
            "delete", "remove", "trash", "purge", "destroy", "archive", "restore", "duplicate", "merge", "move", "cancel",
            "close", "share", "unshare", "permission", "access", "grant", "revoke", "invite", "member", "role", "user",
            "group", "forward", "broadcast", "exec", "run", "spawn", "agent", "session", "skill", "call", "invoke",
            "dispatch", "proxy", "deploy", "release", "rollout", "launch", "flag", "approve", "review", "submit", "convert",
            "publish", "schedule", "status_update", "notify", "url", "fetch", "download", "upload", "attachment", "file",
            "import", "export", "sync", "webhook", "payment", "pay", "transfer", "refund", "charge", "purchase", "billing",
            "subscribe", "bulk", "password", "token", "secret", "credential", "production",
        ])
    }

    @Test func theDefaults() {
        #expect(ActToolRules.defaultRule(for: .read, webReadsUnasked: false) == .allow)
        #expect(ActToolRules.defaultRule(for: .read, webReadsUnasked: true) == .allow)
        #expect(ActToolRules.defaultRule(for: .webRead, webReadsUnasked: false) == .ask)
        #expect(ActToolRules.defaultRule(for: .webRead, webReadsUnasked: true) == .allow)
        #expect(ActToolRules.defaultRule(for: .write, webReadsUnasked: false) == .ask)
        #expect(ActToolRules.defaultRule(for: .write, webReadsUnasked: true) == .ask)
    }
}

@Suite("The lists an act conversation is set up with")
struct ActToolListsTests {
    private let connections = [
        connection(linear, ["list_teams", "get_issue", "save_issue", "delete_issue", "fetch_url"]),
        connection(slack, ["slack_read_channel", "slack_send_message"]),
    ]

    @Test func byDefaultReadsRunAndEverythingElseAsks() {
        let lists = ActToolLists.make(connections: connections, overrides: [:], webReadsUnasked: false)
        #expect(lists.allowed == [full("get_issue"), full("list_teams"), full("slack_read_channel", slack)])
        #expect(lists.asked == [full("delete_issue"), full("fetch_url"), full("save_issue"),
                                full("slack_send_message", slack)])
        #expect(lists.never.isEmpty)
    }

    @Test func webReadsRunWhenTheUserSaysSo() {
        let lists = ActToolLists.make(connections: connections, overrides: [:], webReadsUnasked: true)
        #expect(lists.allowed.contains(full("fetch_url")))
        #expect(!lists.asked.contains(full("fetch_url")))
    }

    /// The one rule the CLI's allow list never breaks: a write set to Always
    /// allow stays in `permissions.ask`, and Glint answers it.
    @Test func anAlwaysAllowedWriteStaysAsked() {
        let lists = ActToolLists.make(connections: connections,
                                      overrides: [full("save_issue"): .allow], webReadsUnasked: false)
        #expect(lists.asked.contains(full("save_issue")))
        #expect(!lists.allowed.contains(full("save_issue")))
        for tool in lists.allowed {
            let server = tool.contains("Slack") ? slack : linear
            #expect(ActToolRules.kind(toolName: tool, serverName: server) != .write, "\(tool)")
        }
    }

    @Test func theUsersRulesWin() {
        let lists = ActToolLists.make(connections: connections,
                                      overrides: [full("list_teams"): .ask, full("delete_issue"): .never,
                                                  full("fetch_url"): .allow, full("get_issue"): .never],
                                      webReadsUnasked: false)
        #expect(lists.asked.contains(full("list_teams")))
        #expect(lists.never == [full("delete_issue"), full("get_issue")])
        #expect(lists.allowed.contains(full("fetch_url")))
    }

    /// Every tool in exactly one list; a tool not of its connection in none.
    @Test func everyToolInOneListAndAStrangerInNone() {
        let stranger = ActConnection(name: linear, status: "connected",
                                     tools: [full("list_teams"), "mcp__claude_ai_Slack__slack_send_message", "Bash"])
        let lists = ActToolLists.make(connections: connections + [stranger], overrides: [:], webReadsUnasked: false)
        let all = lists.allowed + lists.asked + lists.never
        #expect(Set(all).count == all.count, "a tool in two lists")
        #expect(!all.contains("Bash"))
        #expect(all.filter { $0 == "mcp__claude_ai_Slack__slack_send_message" }.count == 1, "listed once, by Slack")
    }
}

@Suite("The user's tool rules, kept")
@MainActor
struct ActToolRuleStoreTests {
    @Test func rulesRoundTripAndHoldNamesOnly() throws {
        let domain = try Suite()
        defer { domain.remove() }
        let store = ActToolRuleStore(defaults: domain.defaults, writes: true)
        store.set(.never, for: full("delete_issue"))
        store.set(.allow, for: full("save_issue"))
        store.setWebReadsUnasked(true)
        #expect(store.overrides == [full("delete_issue"): .never, full("save_issue"): .allow])
        #expect(store.webReadsUnasked)
        let stored = try #require(domain.defaults.dictionary(forKey: ActToolRuleStore.rulesKey) as? [String: String])
        #expect(stored == [full("delete_issue"): "never", full("save_issue"): "allow"])
        #expect(domain.defaults.object(forKey: ActToolRuleStore.webReadsKey) as? Bool == true)
        // Back to the default removes the entry: the store is sparse.
        store.set(nil, for: full("save_issue"))
        #expect(store.overrides == [full("delete_issue"): .never])
    }

    @Test func aNameThatIsNoToolIsIgnored() throws {
        let domain = try Suite()
        defer { domain.remove() }
        let store = ActToolRuleStore(defaults: domain.defaults, writes: true)
        for name in ["", "Bash", "save_issue", "mcp__x", "--allowedTools", "mcp__a__b c"] {
            store.set(.allow, for: name)
        }
        #expect(store.overrides.isEmpty)
    }

    /// Read back strictly: an entry that is not a tool's name and one of the
    /// three rules is dropped; anything but a dictionary is nothing.
    @Test func readBackStrictly() throws {
        let domain = try Suite()
        defer { domain.remove() }
        domain.defaults.set([full("save_issue"): "allow", full("list_teams"): "sometimes", "Bash": "allow",
                             full("delete_issue"): 1, full("get_issue"): "never"] as [String: Any],
                            forKey: ActToolRuleStore.rulesKey)
        let store = ActToolRuleStore(defaults: domain.defaults, writes: true)
        #expect(store.overrides == [full("save_issue"): .allow, full("get_issue"): .never])
        domain.defaults.set(["allow"], forKey: ActToolRuleStore.rulesKey)
        #expect(store.overrides.isEmpty)
        #expect(ActToolRulesCodec.decode(nil).isEmpty)
        let tooMany = Dictionary(uniqueKeysWithValues: (0 ... ActToolRulesCodec.maxEntries).map {
            (full("tool_\($0)"), "ask")
        })
        #expect(ActToolRulesCodec.decode(tooMany).isEmpty)
    }

    /// Simulated mode writes nothing to the user's defaults.
    @Test func simulatedKeepsItInMemory() throws {
        let domain = try Suite()
        defer { domain.remove() }
        let store = ActToolRuleStore(defaults: domain.defaults, writes: false)
        store.set(.never, for: full("delete_issue"))
        store.setWebReadsUnasked(true)
        #expect(store.overrides == [full("delete_issue"): .never])
        #expect(store.webReadsUnasked)
        #expect(domain.defaults.object(forKey: ActToolRuleStore.rulesKey) == nil)
        #expect(domain.defaults.object(forKey: ActToolRuleStore.webReadsKey) == nil)
    }

    @Test func resetRemovesOneConnectionsRules() throws {
        let domain = try Suite()
        defer { domain.remove() }
        let store = ActToolRuleStore(defaults: domain.defaults, writes: true)
        store.set(.never, for: full("delete_issue"))
        store.set(.allow, for: full("slack_send_message", slack))
        store.resetRules(serverName: linear)
        #expect(store.overrides == [full("slack_send_message", slack): .allow])
    }

    /// T29: only Always allow goes for a connection no longer connected; Ask
    /// and Never stay, since dropping them would loosen.
    @Test func pruneDropsOnlyAllowsOfConnectionsGone() throws {
        let domain = try Suite()
        defer { domain.remove() }
        let store = ActToolRuleStore(defaults: domain.defaults, writes: true)
        store.set(.allow, for: full("save_issue"))
        store.set(.never, for: full("delete_issue"))
        store.set(.ask, for: full("list_teams"))
        store.set(.allow, for: full("slack_send_message", slack))
        store.pruneAllows(stillConnected: [slack])
        #expect(store.overrides == [full("delete_issue"): .never, full("list_teams"): .ask,
                                    full("slack_send_message", slack): .allow])
        store.pruneAllows(stillConnected: [])
        #expect(store.overrides == [full("delete_issue"): .never, full("list_teams"): .ask])
    }

    @Test func theListsReadTheStore() throws {
        let domain = try Suite()
        defer { domain.remove() }
        let store = ActToolRuleStore(defaults: domain.defaults, writes: true)
        store.set(.never, for: full("list_teams"))
        let lists = ActToolLists.make(connections: [connection(linear, ["list_teams", "save_issue"])], store: store)
        #expect(lists == ActToolLists(allowed: [], asked: [full("save_issue")], never: [full("list_teams")]))
    }
}

@Suite("What earlier act designs kept")
@MainActor
struct ActRetiredPreferencesTests {
    @Test func theRetiredKeysAreRemovedAndNothingElse() throws {
        let domain = try Suite()
        defer { domain.remove() }
        #expect(GlintPreferenceKey.retired == ["act.places", "act.alwaysAllow", "act.chatgpt.connections"])
        for key in GlintPreferenceKey.retired {
            domain.defaults.set(["anything"], forKey: key)
        }
        domain.defaults.set(["kept"], forKey: GlintPreferenceKey.actConnections.rawValue)
        domain.defaults.set(["kept"], forKey: GlintPreferenceKey.actConnectionsKey(.chatgpt))
        domain.defaults.set(true, forKey: GlintPreferenceKey.actWebReadsUnasked.rawValue)
        ActRetiredPreferences.remove(from: domain.defaults)
        for key in GlintPreferenceKey.retired {
            #expect(domain.defaults.object(forKey: key) == nil, "\(key)")
        }
        #expect(domain.defaults.object(forKey: GlintPreferenceKey.actConnections.rawValue) != nil)
        #expect(domain.defaults.object(forKey: GlintPreferenceKey.actConnectionsKey(.chatgpt)) != nil)
        #expect(domain.defaults.bool(forKey: GlintPreferenceKey.actWebReadsUnasked.rawValue))
    }
}
