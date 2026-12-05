//  ActRecipe.swift — what `claude` is spawned with for act mode, as a value.
//
//  M8's design §0.1, after the act-mode threat-model review (S1, S2, S17, P5,
//  P13), in code so a test can assert every flag, every setting and every
//  variable. ENGINES §3.12 states it in words; if the two disagree, ENGINES is
//  right and this is a bug. It calls `ClaudeRecipe` for the Read-mode
//  environment it starts from, and changes nothing there.
//
//  **Fitted flag for flag to the lead's F7 (free) and L4 (paid) runs** (P1,
//  2026-10-26, ENGINES §4e): the parts were measured apart first (F2–F4,
//  L1–L3), then the whole recipe as one command — every vendor pattern held
//  the act invariant, the wildcard is slower to connect, and an act or a
//  learn ends after one model turn (`--max-turns 1`, L4b).
//
//  AN ACT CONVERSATION (the owner's block of 2026-11-12) is a purpose of its
//  own, fitted to M1 (2026-11-12, ENGINES §4e): streamed words
//  (`--include-partial-messages`), `sonnet` at low effort, twelve model calls
//  a message, the reads the user's rules allow in `permissions.allow` — never
//  a write — and every other tool not Never in `permissions.ask`.
//
//  THE NAMED EXCEPTION (PLAN §3.9 decision 2). Act needs the user's claude.ai
//  connectors, which `--safe-mode` and `--strict-mcp-config` remove, so this
//  recipe has neither; what keeps it to one tool instead is the URL-only
//  allowlist (no stdio server ever starts, S1), the deny lists, the ask rule,
//  `--restricted`, `--tools ""`, the act invariant on every `init`, and the
//  host gate at every `can_use_tool` (`ActInvariant`, `ActRules`).

import Darwin
import Foundation
import GlintCore

public enum ActRecipe {
    /// Which process this is: the free listing, the one-turn learn, or an act.
    public enum Purpose: Sendable, Equatable {
        /// `/clear` only, reading `init.mcp_servers` and `init.tools`.
        case discovery
        /// One golden message under `dontAsk`, so the CLI itself denies any
        /// call (P9); the fields are read from the model's `tool_use`.
        case learn(ActTarget)
        /// The act: one constant message, the host gate at `can_use_tool`.
        case act(ActTarget)
        /// An act conversation (the owner's block of 2026-11-12): the
        /// connections the words named, their reads in `permissions.allow`,
        /// everything else not Never in `permissions.ask`, held at
        /// `ActRules.conversationGate`; the process lives through follow-ups.
        case conversation(ActConversationScope)

        var target: ActTarget? {
            switch self {
            case .discovery, .conversation: nil
            case let .learn(target), let .act(target): target
            }
        }

        var conversationScope: ActConversationScope? {
            if case let .conversation(scope) = self { scope } else { nil }
        }

        /// The connections the process is for, sorted; empty in discovery.
        var serverNames: [String] {
            if let target { return [target.serverName] }
            return conversationScope?.servers ?? []
        }

        /// The first connection the process is for — what a first `/clear`
        /// that never came back names; `nil` in discovery.
        var serverName: String? {
            serverNames.first
        }

        /// The permission mode the recipe asks for, and the act invariant
        /// asserts.
        public var permissionMode: String {
            switch self {
            case .discovery, .act, .conversation: "default"
            case .learn: "dontAsk"
            }
        }
    }

    /// The model every bound act, learn and discovery process runs on — the
    /// smallest, at low effort (§6 defaults). The values turn runs on the
    /// user's own model in a Read-mode process; this one only repeats a
    /// constant.
    public static let model = "haiku"
    public static let effort = Effort.low

    /// An act conversation's model, a constant (the build spec §2): "add it to
    /// what's suitable" needs judgement across lookups, which haiku was never
    /// chosen for. `ActInvariant.modelMatches` takes `claude-sonnet-*`; there
    /// is no fallback model.
    public static let conversationModel = "sonnet"
    /// Low effort: the steps are shallow, and each extra thought multiplies
    /// over three to five steps in a popover.
    public static let conversationEffort = Effort.low
    /// One unit is one assistant API call (L4b), counted **per message** (M1
    /// e, 2026-11-12: the process takes the next message normally after
    /// `error_max_turns`). A typical act takes three; twelve leaves room for a
    /// search or two more, and bounds a selection steering Claude into a read
    /// loop to twelve calls a message.
    public static let conversationMaxTurns = 12

    /// The model a process of `purpose` runs on: a conversation's constant,
    /// or `configured` — the session's, `model` by default.
    public static func model(for purpose: Purpose, configured: String) -> String {
        if case .conversation = purpose { return conversationModel }
        return configured
    }

    // MARK: - Where it runs (S17, and the review's PROCESS-2)

    /// How many act working folders there are. The CLI keeps a record for
    /// every working folder it runs in — an entry in the user's
    /// `~/.claude.json` (its last session id, start time, duration, cost and
    /// token counts) and a log folder in its cache — and removes neither
    /// (M8 review PROCESS-2, CROSSCUT-1). Glint never reads or edits
    /// `~/.claude.json`, the CLI's own file, which holds account details; so
    /// every act-recipe process runs in one of a few fixed folders instead of
    /// a fresh one, and the CLI's entries stay as few as the folders. One
    /// act runs at a time in a session (`ClaudeActSession`), so the first
    /// folder is the one used; the others are for a second Glint running
    /// beside it (a development build and a release one).
    public static let poolSize = 3

    /// One slot's folders: the working folder the CLI reports to every
    /// server through `roots/list`, so it carries no username, a folder
    /// beside it for the two files the recipe reads, and the lock that says
    /// the slot is in use.
    public struct Paths: Sendable, Equatable {
        /// Which of the pool's folders: `0 ..< ActRecipe.poolSize`.
        public let slot: Int
        /// The folder the slot lives in: `NSTemporaryDirectory()`.
        public let temporary: URL
        /// `<temporary>/glint-act-<slot>` — made fresh and asserted empty
        /// before each run, removed after it.
        public let workingDirectory: URL
        /// `<temporary>/glint-act-<slot>-config`: `settings.json` and the act
        /// system prompt. Owner-only; removed after the run.
        public let configFolder: URL
        /// `<temporary>/glint-act-<slot>.lock`: an empty, owner-only file
        /// whose exclusive `flock` is held while the slot is in use
        /// (`SlotLease`). It stays, empty, between runs.
        public let lockFile: URL

        public init(temporary: URL, slot: Int) {
            let name = ActRecipe.folderName(slot: slot)
            self.slot = slot
            self.temporary = temporary
            workingDirectory = temporary.appendingPathComponent(name, isDirectory: true)
            configFolder = temporary.appendingPathComponent(name + "-config", isDirectory: true)
            lockFile = temporary.appendingPathComponent(name + ".lock", isDirectory: false)
        }

        public var settingsFile: URL {
            configFolder.appendingPathComponent("settings.json", isDirectory: false)
        }

        public var systemPromptFile: URL {
            configFolder.appendingPathComponent("act-system.md", isDirectory: false)
        }
    }

    // MARK: - The vendors whose URL patterns Glint may write (decision D2b)

    /// A connector whose vendor publishes its MCP endpoint. The pattern is
    /// read from the vendor's own documentation (the spike's sources,
    /// 2026-10-23), never from a connector — Glint never receives a
    /// connector's url.
    public enum Vendor: String, Sendable, CaseIterable {
        case linear, notion, slack

        /// Its claude.ai connector's display name.
        public var serverName: String {
            switch self {
            case .linear: "claude.ai Linear"
            case .notion: "claude.ai Notion"
            case .slack: "claude.ai Slack"
            }
        }

        /// linear.app/docs/mcp; developers.notion.com/guides/mcp;
        /// docs.slack.dev/ai/slack-mcp-server.
        public var urlPattern: String {
            switch self {
            case .linear: "https://mcp.linear.app/*"
            case .notion: "https://mcp.notion.com/*"
            case .slack: "https://mcp.slack.com/*"
            }
        }

        /// Whether the pattern has been seen to leave that connector, and it
        /// alone, in `init` under the whole recipe — F7 (2026-10-26): Linear,
        /// Notion and Slack each held the act invariant, connected ~2.4 s
        /// from the spawn. Only a measured pattern is ever written (S18).
        public var measured: Bool {
            switch self {
            case .linear, .notion, .slack: true
            }
        }

        public init?(serverName: String) {
            guard let vendor = Self.allCases.first(where: { $0.serverName == serverName }) else { return nil }
            self = vendor
        }
    }

    /// The URL-only allowlist entry every process carries unless a measured
    /// vendor pattern narrows it: matching remote servers only, so no stdio
    /// server — the user's own local programs — ever starts (S1, P5;
    /// managed-mcp: a stdio server is blocked when the allowlist has no
    /// command or name entry).
    public static let anyRemoteServer = "https://*/*"

    /// The URL entries of the allowlist: the vendors' measured patterns, sorted,
    /// when **every** connection the process is for is a measured vendor's —
    /// `["https://mcp.linear.app/*", "https://mcp.slack.com/*"]` — else the
    /// wildcard alone: discovery, and any other connector. A conversation's
    /// connections are named before the spawn. One entry per connection is
    /// measured (F4a, F7); two or more in one list are not.
    public static func allowedServerURLs(_ purpose: Purpose) -> [String] {
        let servers = purpose.serverNames
        guard !servers.isEmpty else { return [anyRemoteServer] }
        var patterns: [String] = []
        for server in servers {
            guard let vendor = Vendor(serverName: server), vendor.measured else { return [anyRemoteServer] }
            if !patterns.contains(vendor.urlPattern) { patterns.append(vendor.urlPattern) }
        }
        return patterns.sorted()
    }

    /// Whether the process runs on the wildcard. Every account connector then
    /// starts connecting, and the bound one can take longer: F7x found Linear
    /// still `pending` at the last `/clear` (~10 s) on the wildcard with the
    /// others denied, where its own pattern had it connected in ~2.4 s.
    public static func allowsAnyRemoteServer(_ purpose: Purpose) -> Bool {
        allowedServerURLs(purpose) == [anyRemoteServer]
    }

    /// When, from the spawn, `/clear` is sent again for a connector still
    /// absent or `pending` (free, local — P4): on a known vendor's pattern…
    public static let vendorPolls: [Duration] = [.seconds(3), .seconds(10)]
    /// …and on the wildcard, which F7x showed can take past ten seconds.
    /// After the last, the act refuses with a sentence
    /// (`ActRefusal.connectorNotReady`).
    public static let wildcardPolls: [Duration] = [.seconds(3), .seconds(10), .seconds(20), .seconds(30)]

    /// The built-in browser server, which skips the allowlist (managed-mcp):
    /// denied by name in every process, and `--no-chrome` besides (P5).
    public static let chromeServer = "claude-in-chrome"

    /// A slot's working folder's name.
    static func folderName(slot: Int) -> String {
        "glint-act-\(slot)"
    }

    /// One slot of the pool, held: an exclusive `flock` on its lock file, so
    /// no other act — of this session, another session, or another Glint —
    /// runs in its folders meanwhile, and nothing sweeps them. The kernel
    /// lets go of it when Glint ends, however it ends, so a crash never
    /// leaves a slot taken. Opened close-on-exec: the CLI never inherits it.
    public final class SlotLease: @unchecked Sendable {
        public let paths: Paths
        private let lock = NSLock()
        private var descriptor: Int32

        init(paths: Paths, descriptor: Int32) {
            self.paths = paths
            self.descriptor = descriptor
        }

        /// Lets the slot go. Once is enough; again does nothing.
        public func release() {
            lock.withLock {
                guard descriptor >= 0 else { return }
                _ = flock(descriptor, LOCK_UN)
                _ = close(descriptor)
                descriptor = -1
            }
        }

        public var isHeld: Bool { lock.withLock { descriptor >= 0 } }

        deinit { release() }
    }

    /// The first slot under `temporary` no one holds — `nil` when every one
    /// is held.
    public static func leaseSlot(temporary: URL) -> SlotLease? {
        for slot in 0 ..< poolSize {
            if let lease = leaseSlot(slot, temporary: temporary) { return lease }
        }
        return nil
    }

    /// `slot`, if no one holds it. The lock file is never followed (a link
    /// is refused), must be a plain file, and is opened without blocking, so
    /// nothing planted at its name can hold Glint.
    static func leaseSlot(_ slot: Int, temporary: URL) -> SlotLease? {
        let paths = Paths(temporary: temporary, slot: slot)
        let descriptor = open(paths.lockFile.path, O_RDWR | O_CREAT | O_NOFOLLOW | O_CLOEXEC | O_NONBLOCK, 0o600)
        guard descriptor >= 0 else { return nil }
        var info = stat()
        guard fstat(descriptor, &info) == 0, info.st_mode & S_IFMT == S_IFREG, flock(descriptor, LOCK_EX | LOCK_NB) == 0
        else {
            _ = close(descriptor)
            return nil
        }
        return SlotLease(paths: paths, descriptor: descriptor)
    }

    // MARK: - The first answer's budget (the review's PROCESS-3)

    /// 2.1.278's own deadline for the blocking MCP start-up its first `init`
    /// waits on (read from the binary): `MCP_CONNECT_TIMEOUT_MS`
    /// when it is a positive number, else 5,000 ms. Glint keeps the shell's
    /// value (P13); it is read here only to know how long the first answer
    /// may take.
    public static func connectDeadline(captured: [String: String]) -> Duration {
        let text = captured["MCP_CONNECT_TIMEOUT_MS"]?.trimmingCharacters(in: .whitespaces) ?? ""
        guard let milliseconds = Double(text), milliseconds.isFinite, milliseconds > 0 else { return .seconds(5) }
        return .milliseconds(Int(min(milliseconds, 1_000 * 120)))
    }

    /// The start-up beside that deadline: F7 measured the first `init` at
    /// 2.2–2.5 s on a vendor's pattern, 5.27 s on the wildcard, and 7.45 s
    /// with a connector still pending (ENGINES §4e) — about 2.4 s of boot.
    /// Ten times that, for a busy Mac.
    public static let firstAnswerMargin: Duration = .seconds(25)
    /// The longest the first answer is ever waited for.
    public static let firstAnswerCap: Duration = .seconds(120)

    /// How long the first `/clear` of a fresh process may take to be
    /// answered: the CLI's connect deadline plus `margin`, never less than
    /// `floor` (a later `/clear`'s budget) and never more than
    /// `firstAnswerCap`. Past it, a bound connector "didn't connect in time"
    /// — never "set up differently", which nothing showed.
    public static func firstAnswerBudget(captured: [String: String], margin: Duration = firstAnswerMargin,
                                         floor: Duration) -> Duration
    {
        min(max(floor, connectDeadline(captured: captured) + margin), max(floor, firstAnswerCap))
    }

    // MARK: - argv

    /// ENGINES §3.12, flag for flag. `model` is the bound act's, learn's and
    /// discovery's; a conversation runs on `conversationModel` whatever it
    /// says.
    public static func arguments(_ purpose: Purpose, paths: Paths, model: String = model) -> [String] {
        let isConversation = purpose.conversationScope != nil
        var arguments = [
            "-p",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--verbose",
        ]
        if isConversation {
            // Claude's words, streamed as it writes them; M1 f measured the
            // `init` unchanged by it, its capabilities included.
            arguments.append("--include-partial-messages")
        }
        arguments += [
            "--model", Self.model(for: purpose, configured: model),
            "--effort", (isConversation ? conversationEffort : effort).rawValue,
            "--no-session-persistence",
            "--tools", "",
            "--setting-sources", "",
            "--restricted",
            "--permission-mode", purpose.permissionMode,
            "--permission-prompt-tool", "stdio",
            "--no-chrome",
        ]
        if isConversation {
            // Twelve model calls a message (M1 e: counted per message).
            arguments += ["--max-turns", String(conversationMaxTurns)]
        } else if purpose.serverName != nil {
            // One model turn (L4b): the allowed call still runs and its
            // `tool_result` comes, then the turn ends `error_max_turns` — so
            // the act model never reads the vendor's reply, and learn's never
            // reads `dontAsk`'s denial or makes a second call. Discovery sends
            // no model message (F7 measured it without).
            arguments += ["--max-turns", "1"]
        }
        let disallowed = disallowedTools(purpose)
        if !disallowed.isEmpty {
            // Exact names, never a glob: a collision suffix makes a per-server
            // glob over-match (permissions doc). Each name passed
            // `ActNames.isToolName` or `isSafeToolName` when the target or the
            // scope was made, so none can be read as a flag.
            arguments.append("--disallowedTools")
            arguments += disallowed
        }
        arguments += [
            "--settings", paths.settingsFile.path,
            "--system-prompt-file", paths.systemPromptFile.path,
        ]
        return arguments
    }

    /// The tools the process must not load: a target's others, or a
    /// conversation's Never tools and whatever its one respawn added.
    private static func disallowedTools(_ purpose: Purpose) -> [String] {
        if let scope = purpose.conversationScope { return scope.never + scope.otherTools }
        return purpose.target?.otherTools ?? []
    }

    /// Never in any act-recipe argv (§0.1): `--safe-mode`,
    /// `--strict-mcp-config` and `--bare` drop every connector; the allow
    /// flags pre-approve a call, so the host is never asked;
    /// `--permission-prompts` (`none`) denies before Glint is asked;
    /// `--mcp-config` and `--plugin-dir` load what the recipe keeps out; the
    /// debug flags write a log that carries connector ids and urls (N3); a
    /// resumed session is a persisted one.
    public static let neverFlags = [
        "--safe-mode", "--strict-mcp-config", "--bare", "--allowedTools", "--allowed-tools",
        "--dangerously-skip-permissions", "--permission-prompts", "--mcp-config", "--plugin-dir", "--debug",
        "--debug-file", "-d", "--resume", "-r", "--continue", "-c",
    ]

    // MARK: - --settings

    /// The app-written settings — the only settings file the process reads,
    /// under `--setting-sources ""` (F4). Hooks off, and auto-memory off
    /// beside its variable (CA-3). `disabledPlugins` are the built-in
    /// plugins `enabledPlugins` turns off: Claude Code 2.1.323 loads them under
    /// this recipe too, and only this setting turns them off (ENGINES §4f) —
    /// the measured three by default, and every one learned since.
    public static func settings(_ purpose: Purpose,
                                disabledPlugins: [String] = ClaudeBuiltInPlugins.measured) -> JSONValue
    {
        let allowed = allowedServerURLs(purpose)
        var denied = purpose.target?.otherServers ?? purpose.conversationScope?.otherServers ?? []
        if !denied.contains(chromeServer) { denied.append(chromeServer) }
        var settings: [String: JSONValue] = [
            "allowedMcpServers": .array(allowed.map { ["serverUrl": .string($0)] }),
            "deniedMcpServers": .array(denied.map { ["serverName": .string($0)] }),
            "disableAllHooks": true,
            // Auto-memory's second switch, beside `CLAUDE_CODE_DISABLE_AUTO_MEMORY`
            // (CA-3, code.claude.com/docs/en/memory): a Claude Code that stops
            // reading the variable still reads the setting. With both gone,
            // `memory_paths` is not empty and the act invariant refuses.
            "autoMemoryEnabled": false,
        ]
        // The same map the read-only recipe passes inline: only keys that
        // pass `ClaudeBuiltInPlugins.isBuiltInSource`, each set to `false`.
        settings["enabledPlugins"] = ClaudeBuiltInPlugins.settings(disabling: disabledPlugins)["enabledPlugins"]
        if let target = purpose.target {
            settings["permissions"] = ["ask": [.string(target.toolName)]]
        } else if let scope = purpose.conversationScope {
            // Reads by the user's rules run without asking: an exact-name
            // `permissions.allow` under `--setting-sources ""` brings no
            // `can_use_tool` (M1 a). Everything else not Never asks, a write
            // set to Always allow among it, which Glint answers itself — so
            // **no write is ever in `allow`** (`ActConversationScope` refuses
            // one). Every name exact, never a glob.
            settings["permissions"] = [
                "allow": .array(scope.allowed.map { .string($0) }),
                "ask": .array(scope.asked.map { .string($0) }),
            ]
        }
        return .object(settings)
    }

    // MARK: - The environment (S2, P13)

    /// Removed by name beyond what Read mode removes (`ClaudeRecipe`): beta
    /// tracing, background tasks, a raised MCP output limit.
    static let strippedNames: Set<String> = [
        "ENABLE_BETA_TRACING_DETAILED", "BETA_TRACING_ENDPOINT", "CLAUDE_AUTO_BACKGROUND_TASKS",
        "MAX_MCP_OUTPUT_TOKENS",
    ]

    /// Set whatever the shell had: connectors in the first `init` (F1), no
    /// cached tool lists from an earlier session, no auto-memory, no
    /// background tasks, no prompt history.
    static let pinned: [String: String] = [
        "MCP_CONNECTION_NONBLOCKING": "0",
        "MCP_DISCOVERY_CACHE": "0",
        "CLAUDE_CODE_DISABLE_AUTO_MEMORY": "1",
        "CLAUDE_CODE_DISABLE_BACKGROUND_TASKS": "1",
        "CLAUDE_CODE_SKIP_PROMPT_HISTORY": "1",
    ]

    /// The Read-mode environment, minus `strippedNames`, plus `pinned`.
    /// Managed settings' own `env` cannot be stripped from here (T26).
    public static func environment(from captured: [String: String]) -> [String: String] {
        var environment = ClaudeRecipe.environment(from: captured)
        for name in strippedNames { environment.removeValue(forKey: name) }
        for (name, value) in pinned { environment[name] = value }
        return environment
    }

    /// The names — never the values — of inherited variables that bear on
    /// what connects, logged on every spawn (P13).
    public static func namesToLog(in captured: [String: String]) -> [String] {
        captured.keys.filter { name in
            (name.hasPrefix("MCP_") && pinned[name] == nil) || name == "ENABLE_CLAUDEAI_MCP_SERVERS"
                || name == "ENABLE_TOOL_SEARCH"
        }.sorted()
    }

    // MARK: - The spawn

    public static func spawn(_ purpose: Purpose, executable: URL, paths: Paths, captured: [String: String],
                             model: String = model) -> SpawnSpec
    {
        SpawnSpec(executable: executable, arguments: arguments(purpose, paths: paths, model: model),
                  environment: environment(from: captured), workingDirectory: paths.workingDirectory)
    }

    /// Run with the slot's lease held. What an earlier run left in the slot
    /// — Glint could not end it: a crash, a force quit, a power cut — is
    /// removed first, by `lstat`, a link unlinked and never followed,
    /// nothing opened: the lease says no act is using it. Then the two
    /// folders are made fresh, owner-only — made, never reused, so neither
    /// can be a link planted at its name — the working folder must resolve
    /// to its own name and be empty, and the settings and the system prompt
    /// are written owner-only. True when there was something to remove.
    @discardableResult
    public static func prepare(_ paths: Paths, purpose: Purpose, systemPrompt: String,
                               disabledPlugins: [String] = ClaudeBuiltInPlugins.measured) throws -> Bool
    {
        let files = FileManager.default
        let ownerOnly: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        let leftover = kind(of: paths.workingDirectory.path) != .absent || kind(of: paths.configFolder.path) != .absent
        guard removeTree(paths.workingDirectory.path), removeTree(paths.configFolder.path) else {
            throw EngineError(kind: .invariantFailed, message: "An earlier act's folders could not be removed.")
        }
        try files.createDirectory(at: paths.workingDirectory, withIntermediateDirectories: false, attributes: ownerOnly)
        try files.createDirectory(at: paths.configFolder, withIntermediateDirectories: false, attributes: ownerOnly)
        let name = paths.workingDirectory.lastPathComponent
        guard kind(of: paths.workingDirectory.path) == .folder, kind(of: paths.configFolder.path) == .folder,
              existingRealPath(paths.workingDirectory)?.hasSuffix("/" + name) == true
        else {
            throw EngineError(kind: .invariantFailed, message: "The act's folders are not its own.")
        }
        guard try files.contentsOfDirectory(atPath: paths.workingDirectory.path).isEmpty else {
            throw EngineError(kind: .invariantFailed, message: "The act's working folder is not empty.")
        }
        guard let settings = settings(purpose, disabledPlugins: disabledPlugins).encoded() else {
            throw EngineError(kind: .invariantFailed, message: "The act's settings could not be encoded.")
        }
        for (contents, file) in [(settings, paths.settingsFile), (systemPrompt, paths.systemPromptFile)] {
            try Data(contents.utf8).write(to: file, options: [.atomic])
            try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file.path)
        }
        return leftover
    }

    /// Whether the working folder is still empty after a run.
    public static func workingDirectoryIsEmpty(_ paths: Paths) -> Bool {
        ((try? FileManager.default.contentsOfDirectory(atPath: paths.workingDirectory.path)) ?? []).isEmpty
    }

    /// Removes both folders — by `lstat`, never following a link. The lock
    /// file stays; the lease is the caller's to let go.
    public static func cleanUp(_ paths: Paths) {
        _ = removeTree(paths.workingDirectory.path)
        _ = removeTree(paths.configFolder.path)
    }

    // MARK: - Spills (§0.7, as L4a measured them)

    /// The CLI's configuration folder — `CLAUDE_CONFIG_DIR`, or `~/.claude`:
    /// the user's own, which the act keeps (its login is there). `nil` when
    /// `CLAUDE_CONFIG_DIR` is set to anything but an absolute path, which
    /// names no folder Glint can be sure is the CLI's.
    public static func configDirectory(captured: [String: String]) -> URL? {
        if let configured = captured["CLAUDE_CONFIG_DIR"], !configured.isEmpty {
            guard configured.hasPrefix("/") else { return nil }
            return URL(fileURLWithPath: configured, isDirectory: true)
        }
        let home = captured["HOME"].flatMap { $0.isEmpty ? nil : $0 } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home, isDirectory: true).appendingPathComponent(".claude", isDirectory: true)
    }

    /// The CLI's cache folder: `<HOME>/Library/Caches/claude-cli-nodejs`
    /// (2.1.278, read from the binary: `env-paths("claude-cli")` on macOS,
    /// under the spawn's own `HOME`). It keeps a log folder per working
    /// folder there — `<that folder's name>/mcp-logs-<server>/<time>.jsonl`,
    /// and `errors/` — named as the project folder is: which
    /// connector ran which tool, when, with the session id (CROSSCUT-1).
    public static func cacheDirectory(captured: [String: String]) -> URL {
        let home = captured["HOME"].flatMap { $0.isEmpty || !$0.hasPrefix("/") ? nil : $0 } ?? NSHomeDirectory()
        return URL(fileURLWithPath: home, isDirectory: true)
            .appendingPathComponent("Library/Caches/claude-cli-nodejs", isDirectory: true)
    }

    /// Where 2.1.278 keeps a session's files for a working folder —
    /// `<config>/projects/<the folder's path, every non-alphanumeric
    /// character a dash>` (the CLI's own rule; the 200-character truncation never
    /// applies to an act's short path) — and so where it saves a tool result
    /// over 50,000 characters, `--no-session-persistence` or not: L4a found
    /// it at `<that folder>/<session>/tool-results/<tool use id>.json`.
    public static func projectFolder(configDirectory: URL, workingDirectory: URL) -> URL {
        projectFolder(configDirectory: configDirectory, resolvedWorkingDirectory: realPath(workingDirectory))
    }

    static func projectFolder(configDirectory: URL, resolvedWorkingDirectory resolved: String) -> URL {
        configDirectory.appendingPathComponent("projects", isDirectory: true)
            .appendingPathComponent(slug(resolved), isDirectory: true)
    }

    /// The act's log folder in the CLI's cache, named as its project folder.
    public static func cacheFolder(cacheDirectory: URL, workingDirectory: URL) -> URL {
        cacheDirectory.appendingPathComponent(slug(realPath(workingDirectory)), isDirectory: true)
    }

    /// The CLI's name for a folder's path: every non-alphanumeric character
    /// a dash (2.1.278's rule; past 200 characters it shortens it and adds
    /// a hash, which an act's short path never reaches).
    static func slug(_ resolved: String) -> String {
        String(resolved.unicodeScalars.map { scalar -> Character in
            let alphanumeric = (scalar.value >= 0x30 && scalar.value <= 0x39)
                || (scalar.value >= 0x41 && scalar.value <= 0x5A) || (scalar.value >= 0x61 && scalar.value <= 0x7A)
            return alphanumeric ? Character(scalar) : "-"
        })
    }

    /// A folder's path as the CLI sees its working folder: `realpath(3)`,
    /// which keeps `/private` — `/private/var/folders/…` for
    /// `NSTemporaryDirectory()`'s `/var/folders/…`. Foundation's
    /// `resolvingSymlinksInPath()` strips that `/private` again, so it names
    /// another project folder than the CLI's. A path that does not exist is
    /// its standardised self.
    public static func realPath(_ url: URL) -> String {
        existingRealPath(url) ?? url.standardizedFileURL.path
    }

    static func existingRealPath(_ url: URL) -> String? {
        guard let resolved = Darwin.realpath(url.path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }

    /// What became of an act's own project folder — or its log folder in the
    /// CLI's cache — after its run.
    public enum ProjectFolderRemoval: Sendable, Equatable {
        /// The CLI wrote nothing there.
        case absent
        /// It wrote there, and the folder is gone: removed without following
        /// a link, nothing in it opened.
        case removed
        /// Glint did not remove it, and why — a link, a name that is not
        /// this act's, a configuration folder it cannot be sure of. The act
        /// raises `.spilled`.
        case kept(String)

        var wasKept: Bool {
            if case .kept = self { true } else { false }
        }
    }

    /// An act's working folder's name: `glint-act-<slot>`, one of the pool's
    /// as `Paths` makes it — so a project folder named after it is an act's,
    /// and, while its slot's lease is held, this act's alone.
    static func isActFolderName(_ name: String) -> Bool {
        (0 ..< poolSize).contains { folderName(slot: $0) == name }
    }

    /// After every run of an act-recipe process (L4a: a result over 50,000
    /// characters is saved there): removes **that act's own project folder**
    /// and nothing else — only the folder whose name derives from the act's
    /// `glint-act-<slot>` working folder (resolved, it must still end in that
    /// name; its slot's lease held, so no other act's), only directly under
    /// the configuration folder's `projects/` (the name is letters, digits
    /// and dashes alone, so it can name no other place), never through a link
    /// (the folder and `projects` must be real folders), never following one
    /// inside it (a link is removed as a link), and never opening a file.
    /// Run while the working folder still exists: its `realpath` names the
    /// folder.
    public static func removeProjectFolder(configDirectory: URL?, workingDirectory: URL) -> ProjectFolderRemoval {
        let name = workingDirectory.lastPathComponent
        guard isActFolderName(name) else { return .kept("the working folder is not an act's own") }
        guard let configDirectory else { return .kept("the configuration folder is not an absolute path") }
        guard let resolved = existingRealPath(workingDirectory), resolved.hasSuffix("/" + name) else {
            return .kept("the working folder does not resolve to the act's own")
        }
        return removeOwnFolder(in: configDirectory.appendingPathComponent("projects", isDirectory: true),
                               resolvedWorkingDirectory: resolved)
    }

    /// The same for the act's log folder in the CLI's cache (CROSSCUT-1):
    /// only the folder named after the act's own working folder, directly
    /// under `claude-cli-nodejs/`, never through a link, never following one,
    /// never opening a file.
    public static func removeCacheFolder(cacheDirectory: URL, workingDirectory: URL) -> ProjectFolderRemoval {
        let name = workingDirectory.lastPathComponent
        guard let resolved = existingRealPath(workingDirectory), resolved.hasSuffix("/" + name) else {
            return .kept("the working folder does not resolve to the act's own")
        }
        return removeOwnFolder(in: cacheDirectory, resolvedWorkingDirectory: resolved)
    }

    /// The folder named after `resolved` directly under `base` — `projects/`
    /// or the cache — removed by `lstat`, under every rule above. `base`
    /// must be a real folder; so must the folder, or it is left.
    static func removeOwnFolder(in base: URL, resolvedWorkingDirectory resolved: String) -> ProjectFolderRemoval {
        guard let name = resolved.split(separator: "/").last.map(String.init), isActFolderName(name) else {
            return .kept("the working folder is not an act's own")
        }
        let folder = base.appendingPathComponent(slug(resolved), isDirectory: true)
        // Past 200 characters the CLI shortens the name and adds a hash: the
        // folder it wrote is not this one, so Glint cannot say it is gone.
        guard folder.lastPathComponent.count <= 200 else { return .kept("the folder's name is too long") }
        switch kind(of: folder.path) {
        case .absent: return .absent
        case .folder: break
        case .other: return .kept("the folder is a link or not a folder")
        }
        guard kind(of: base.path) == .folder else { return .kept("the folder above it is a link or not a folder") }
        return removeTree(folder.path) ? .removed : .kept("the folder could not be removed")
    }

    // MARK: - What a crash left (the review's PROCESS-6, CROSSCUT-6)

    /// Whether any slot's folders are still under `temporary`: what a run
    /// leaves only when Glint could not end it — a crash, a force quit, a
    /// power cut — since every run Glint ends removes its own. Read by
    /// `lstat` alone, so a launch with nothing left asks no login shell.
    public static func hasLeftovers(temporary: URL) -> Bool {
        (0 ..< poolSize).contains { slot in
            let paths = Paths(temporary: temporary, slot: slot)
            return kind(of: paths.workingDirectory.path) != .absent || kind(of: paths.configFolder.path) != .absent
        }
    }

    /// At launch, before any act: for every slot no one holds — a held one is
    /// a live act's, in this Glint or another, whose own end cleans up — its
    /// project folder and its log folder in the cache, named after the slot's
    /// working folder as the CLI would have resolved it, then its two
    /// folders, each under the rules above. Nothing is opened, no link is
    /// followed, and nothing but a slot's own names is touched.
    public static func sweep(temporary: URL, configDirectory: URL?, cacheDirectory: URL) -> ActLeftovers {
        guard let base = existingRealPath(temporary) else { return .none }
        var removed = false
        var kept = false
        for slot in 0 ..< poolSize {
            guard let lease = leaseSlot(slot, temporary: temporary) else { continue }
            defer { lease.release() }
            let resolved = base + "/" + folderName(slot: slot)
            var removals = [removeOwnFolder(in: cacheDirectory, resolvedWorkingDirectory: resolved)]
            if let configDirectory {
                removals.append(removeOwnFolder(in: configDirectory.appendingPathComponent("projects", isDirectory: true),
                                                resolvedWorkingDirectory: resolved))
            } else {
                removals.append(.kept("the configuration folder is not an absolute path"))
            }
            let paths = lease.paths
            let folders = kind(of: paths.workingDirectory.path) != .absent || kind(of: paths.configFolder.path) != .absent
            cleanUp(paths)
            let cleaned = kind(of: paths.workingDirectory.path) == .absent && kind(of: paths.configFolder.path) == .absent
            removed = removed || folders || removals.contains(.removed)
            kept = kept || !cleaned || removals.contains { $0.wasKept }
        }
        return kept ? .kept : removed ? .removed : .none
    }

    enum PathKind: Equatable {
        case absent, folder, other
    }

    /// By `lstat`: a link is `other`, never what it points at.
    static func kind(of path: String) -> PathKind {
        var info = stat()
        guard lstat(path, &info) == 0 else { return errno == ENOENT || errno == ENOTDIR ? .absent : .other }
        return info.st_mode & S_IFMT == S_IFDIR ? .folder : .other
    }

    /// Removes `path` and, for a real folder, everything in it — depth
    /// first, by `lstat`, so a link is unlinked and never followed, and no
    /// file is opened.
    static func removeTree(_ path: String) -> Bool {
        switch kind(of: path) {
        case .absent:
            return true
        case .other:
            return unlink(path) == 0
        case .folder:
            guard let entries = try? FileManager.default.contentsOfDirectory(atPath: path) else { return false }
            for entry in entries {
                guard removeTree(path + "/" + entry) else { return false }
            }
            return rmdir(path) == 0
        }
    }

    // MARK: - The CLI-capability re-check

    /// The `init` capabilities measured on the act recipe, on 2.1.278
    /// (ENGINES §4e) and again on 2.1.323 (§4f). A CLI that lacks any of them
    /// is reported, logged and amber in the watch, and acting goes on: the
    /// act invariant warns and never refuses on it (`ActInvariant.warnings`,
    /// the owner's O3 of 2026-11-26, CA-1; act mode relies on none of the
    /// three, THREAT-MODEL §9). One that adds others is allowed (owner,
    /// 2026-11-17) — feature detection on the capability list, never a
    /// version comparison (CLAUDE.md).
    public static let measuredCapabilities: Set<String> = [
        "interrupt_receipt_v1", "interrupt_cancel_queued_v1", "msg_lifecycle_v1",
    ]
}
