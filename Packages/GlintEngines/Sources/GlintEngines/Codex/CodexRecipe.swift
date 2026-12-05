//  CodexRecipe.swift — what `codex app-server` is spawned with, as a value.
//
//  PLAN §4.4 and ENGINES §4 are the source; this file only states them in
//  code, so a test can assert every flag, every config key and every
//  environment rule rather than trust that they are there. If the two ever
//  disagree, the docs are right and this is a bug.
//
//  Auth layout (b), the owner's choice of 2026-10-05 (PLAN §4.4): Codex runs
//  with an isolated, app-owned `CODEX_HOME` holding a `config.toml` Glint
//  writes itself, and with an app-owned empty `HOME`, so the user's own Codex
//  configuration, MCP servers, hooks and skills (`~/.agents/skills`, which an
//  isolated `CODEX_HOME` alone did not hide — ENGINES §4.8) are never found.
//  The config is the first of T19's layers: it switches every tool-like
//  feature off, and `--strict-config` makes a key the binary does not know an
//  error at start-up instead of a silent no-op (S19's fail-open). The other
//  layers — the pre-flight that checks all of it on the live server, and the
//  tripwires — are `CodexPreflight` and `CodexEngine`.

import Foundation
import GlintCore

public enum CodexRecipe {
    /// The version every fact here was read from (ENGINES §4.6 item 1): its
    /// schema is pinned in `Tools/fixtures/codex-schema/`, and its own
    /// no-usage probe (ENGINES §4.8) is where the feature names and the
    /// pre-flight's expectations come from.
    public static let testedVersion = "0.155.1"

    /// Whether a thread's `cliVersion` is `testedVersion`. Nothing is refused
    /// on it: Homebrew and npm update Codex whenever the user's own sessions
    /// do, and what keeps a later version honest is the pre-flight — an
    /// enabled flag off the allow-list, or a switched-off flag no longer
    /// reported off, refuses (`CodexPreflight.features`). A version other
    /// than this one is logged on every thread, so a refusal after an update
    /// can be read against it (ENGINES §4.6 item 1; whether to refuse it
    /// outright is the owner's call).
    public static func isTested(cliVersion: String?) -> Bool { cliVersion == testedVersion }

    /// The versions this build was verified on: with no passing history, a
    /// stop on any other gets the changed words (`CodexStop.versionChanged`,
    /// the resilience design's EP-2). Words only — never what runs (G11).
    public static let verifiedVersions = [testedVersion]

    /// Where Glint keeps what Codex needs on disk. Nothing in here is a
    /// prompt or a result of Glint's (PLAN §4.10); what Codex itself writes
    /// into `codexHome` — its state stores, its sign-in — is the owner's
    /// final-pass measurement (ENGINES §4.8, hard rule 6).
    public struct Paths: Sendable, Equatable {
        public let support: URL

        public init(support: URL) { self.support = support }

        /// `CODEX_HOME`: Codex's own folder, and the one `config.toml` it
        /// reads. Created before every spawn ("must exist", ENGINES §4.3).
        /// The three names are GlintCore's (`SupportDirectory`), which
        /// Settings › Privacy reveals too.
        public var codexHome: URL { support.appendingPathComponent(SupportDirectory.codexHome, isDirectory: true) }

        /// Empty and app-owned, like Claude's: no `AGENTS.md`, `.codex/` or
        /// repository a project layer could be read from (CLAUDE.md, the
        /// engine-spawn rule).
        public var workingDirectory: URL {
            support.appendingPathComponent(SupportDirectory.codexWorkingFolder, isDirectory: true)
        }

        /// The app-owned `HOME`: the user's skills under `~/.agents/skills`
        /// were found through the real one even with an isolated
        /// `CODEX_HOME` (ENGINES §4.8).
        public var home: URL { support.appendingPathComponent(SupportDirectory.codexRoot, isDirectory: true) }

        /// The config Glint writes, and the only user layer the pre-flight
        /// accepts (`CodexPreflight.config`).
        public var configFile: URL { codexHome.appendingPathComponent("config.toml") }

        public static var applicationSupport: Paths {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            return Paths(support: base.appendingPathComponent("Glint", isDirectory: true))
        }
    }

    // MARK: - The spawn

    /// `codex app-server --strict-config` (PLAN §4.4): one long-lived server
    /// over stdio, and an unknown or mistyped config key an error rather than
    /// a key silently ignored.
    public static let arguments = ["app-server", strictConfigFlag]

    /// A comfort flag, not a safety one (XR-7; S2-5): the live checks hold
    /// what Glint's config says — every flag it switches off reported off,
    /// web search reported disabled, the skills reported disabled — with it
    /// or without it. Left off for a Codex version that dies at start-up
    /// with it and passes every server check without it.
    public static let strictConfigFlag = "--strict-config"

    /// What a start-up death's stderr is read for (XR-7, CR-12a), and the
    /// only thing it is ever read for: Glint's own words. The flag, as a CLI
    /// that no longer takes it names it (clap: "unexpected argument
    /// '--strict-config'"), and every key the spawn's `config.toml` holds,
    /// as `--strict-config` names one it refuses ("unknown configuration
    /// field `features.x`", the key path joined with dots, an array's index
    /// as a segment — config/src/strict_config.rs at rust-v0.172.0, read as
    /// text). Every one of those keys has a live check — `web_search`
    /// reported disabled, each flag reported off, the skills reported
    /// disabled (and `skip_host_skill_discovery` backed by the skills check)
    /// — so dropping the flag for any of them lets the checks decide; a key
    /// added here without one must refuse instead (the design's XR-7).
    public static func startupErrorWords(learned: CodexLearned) -> [String] {
        let learned = learned.validated()
        let features = (disabledFeatures + learned.features + enabledFeatures).map { "features.\($0)" }
        return [strictConfigFlag, "web_search", "skills.bundled", "skills.config"] + features
    }

    public static func spawn(executable: URL, paths: Paths, captured: [String: String],
                             strictConfig: Bool = true) -> SpawnSpec
    {
        // Its start-up stderr is kept until `initialize` is answered, to tell
        // a death on Glint's words from any other (`startupErrorWords`).
        SpawnSpec(executable: executable, arguments: strictConfig ? arguments : arguments.filter { $0 != strictConfigFlag },
                  environment: environment(from: captured, paths: paths), workingDirectory: paths.workingDirectory,
                  keepsStartupError: true)
    }

    /// The captured login-shell environment — so proxies and custom CA
    /// settings keep working, as for Claude (ENGINES §3.2, THREAT-MODEL T7) —
    /// with `HOME` and `CODEX_HOME` pointed at Glint's folders and every
    /// credential Codex could bill or sign in with other than the ChatGPT
    /// sign-in removed: subscription auth is the only auth Glint uses
    /// (PLAN §5). Nothing of Glint's own environment is added.
    public static func environment(from captured: [String: String], paths: Paths) -> [String: String] {
        var environment = captured.filter { !isRemoved($0.key) }
        environment["HOME"] = paths.home.path
        environment["CODEX_HOME"] = paths.codexHome.path
        return environment
    }

    /// Every variable named `…_API_KEY`: `OPENAI_API_KEY` and `CODEX_API_KEY`
    /// are the two the 0.155.1 binary reads to authenticate (static
    /// `strings`, 2026-10-06; nothing executed), and any other provider's
    /// key is one Codex has no use for under a ChatGPT sign-in.
    static let removedSuffix = "_API_KEY"

    /// Every variable of Codex's own (`CODEX_…`) and of OpenAI's
    /// (`OPENAI_…`), but the custom-CA one. The 0.155.1 binary reads some
    /// thirty of each (the same static `strings`; what each does is
    /// **INFERRED** from its name), and what they name is exactly what Glint
    /// must not let a login shell decide: credentials (`CODEX_ACCESS_TOKEN`,
    /// `CODEX_CONNECTORS_TOKEN`, `CODEX_GITHUB_PERSONAL_ACCESS_TOKEN`, the
    /// `OPENAI_…` workload-identity federation); where requests and the
    /// sign-in go (`OPENAI_BASE_URL`, `CODEX_APP_SERVER_CHATGPT_BASE_URL`,
    /// `CODEX_AUTHAPI_BASE_URL`, `CODEX_REFRESH_TOKEN_URL_OVERRIDE`,
    /// `CODEX_REVOKE_TOKEN_URL_OVERRIDE`, `CODEX_APP_SERVER_LOGIN_ISSUER` and
    /// `…_CLIENT_ID`, the agent-identity and cloud-task URLs); a remote exec
    /// server (`CODEX_EXEC_SERVER_…`); a permission profile; and folders
    /// outside Glint's (`CODEX_SQLITE_HOME`, `CODEX_ROLLOUT_TRACE_ROOT`).
    /// By prefix, so one a later Codex adds is removed before it is known.
    ///
    /// `OPENAI_BASE_URL` is the one a user may have set on purpose — for
    /// another tool, a gateway or a local model — and it is removed all the
    /// same (decided 2026-10-06, the owner's to reverse): under a ChatGPT
    /// sign-in it would send the signed-in request, the selection in it, to
    /// that address (**INFERRED** from Codex's provider code, not run).
    /// Claude keeps `ANTHROPIC_BASE_URL` (PLAN §4.3); a proxy belongs in
    /// `HTTPS_PROXY`, which both keep.
    static let removedPrefixes = ["CODEX_", "OPENAI_"]

    /// Kept despite its prefix: the custom CA a corporate proxy needs, as for
    /// Claude (ENGINES §3.2, THREAT-MODEL T7). `CODEX_HOME` is set afresh.
    static let keptDespitePrefix: Set<String> = ["CODEX_CA_CERTIFICATE"]

    /// Other credentials the binary reads, each a way to bill or sign in
    /// that is not the ChatGPT sign-in in Glint's `CODEX_HOME` — Bedrock's,
    /// AWS's, Azure's, Google's, a Node REPL's token — a config folder
    /// beside `HOME`, and `RUST_LOG`: a log level from the user's shell
    /// could make Codex write prompts and answers to its log (the act
    /// threat-model draft's T40 (6) and A13, owed to read mode too; the
    /// act probe removes it as well). `account/read` refusing anything but
    /// a ChatGPT account is the check behind every credential here
    /// (`CodexPreflight.account`).
    static let removedVariables: Set<String> = [
        "AWS_BEARER_TOKEN_BEDROCK", "AWS_ACCESS_KEY_ID", "AWS_SECRET_ACCESS_KEY", "AWS_SESSION_TOKEN",
        "AWS_CONTAINER_AUTHORIZATION_TOKEN", "AWS_CONTAINER_AUTHORIZATION_TOKEN_FILE", "AWS_WEB_IDENTITY_TOKEN_FILE",
        "AZURE_CLIENT_SECRET", "AZURE_FEDERATED_TOKEN_FILE", "GOOGLE_APPLICATION_CREDENTIALS",
        "NODE_REPL_AUTH_TOKEN",
        "XDG_CONFIG_HOME",
        "RUST_LOG",
    ]

    static func isRemoved(_ name: String) -> Bool {
        if keptDespitePrefix.contains(name) { return false }
        return name.hasSuffix(removedSuffix) || removedVariables.contains(name)
            || removedPrefixes.contains { name.hasPrefix($0) }
    }

    // MARK: - The config Glint writes

    /// Every tool-like feature the 0.155.1 probe found on by default, and
    /// `memories`, switched off (ENGINES §4.8; PLAN §4.4 layer 1). In the
    /// order the probe's `config.toml` gave them, which `--strict-config`
    /// accepted whole.
    public static let disabledFeatures = [
        "shell_tool", "view_image", "sleep_tool", "unified_exec", "unified_exec_tty", "shell_snapshot",
        "code_mode_host", "hooks", "multi_agent", "apps", "tool_suggest", "plugins", "in_app_browser",
        "in_app_chat", "in_app_dictation", "in_app_local_automation", "in_app_updates", "browser_use",
        "browser_use_full_cdp_access", "browser_use_external", "computer_use", "remote_plugin", "plugin_sharing",
        "image_generation", "skill_mcp_dependency_install", "skill_search", "guardian_approval", "goals",
        "tool_call_mcp_elicitation", "workspace_dependencies", "memories",
    ]

    /// Switched on: host skill discovery skipped. The probe saw no visible
    /// effect (ENGINES §4.8); the empty `HOME` is what keeps the user's
    /// skills out, and this is a second say-so.
    public static let enabledFeatures = ["skip_host_skill_discovery"]

    /// The skills Codex seeds into `CODEX_HOME/skills/.system/` itself, each
    /// disabled by name; `skills/list` then reports `enabled: false` (ENGINES
    /// §4.8), which the pre-flight asserts.
    public static let disabledSkills = [
        "imagegen", "openai-docs", "plugin-creator", "review-agent", "skill-creator", "skill-installer",
    ]

    /// `[skills.bundled] enabled = false`: Codex's own switch for the skills
    /// it ships (`BundledSkillsConfig`, in the config schema of both 0.155.1
    /// and 0.172.0; the owner's rule of 2026-11-26, O2). Each one is also
    /// switched off by name, since a later Codex may seed one this switch
    /// does not reach; whether `--strict-config` takes it is the owner's
    /// free probe (O13 2).
    public static let bundledSkillsLines = ["[skills.bundled]", "enabled = false"]

    /// `config.toml` as written with nothing learned (`configTOML(learned:)`).
    public static var configTOML: String { configTOML(learned: .none) }

    /// `config.toml`, exactly as written: top-level `web_search` — the
    /// current, typed key, not the deprecated `[features] web_search` (S19) —
    /// then the features, the bundled skills' switch, then the skills. Nothing
    /// Glint cannot cite: any other key is an owner's decision, and under
    /// `--strict-config` an unverified one could stop the server starting at
    /// all.
    ///
    /// `learned` is what unseen Codex versions taught (`CodexLearn`): each
    /// flag a bare key set to `false` after Glint's own, each skill one more
    /// `[[skills.config]]` entry after Glint's six. Every name passes the rule
    /// again here (`CodexLearned.validated`), so a forged one is left out and
    /// none can duplicate or flip a key of Glint's.
    public static func configTOML(learned: CodexLearned) -> String {
        let learned = learned.validated()
        var lines = [#"web_search = "disabled""#, "", "[features]"]
        lines += disabledFeatures.map { "\($0) = false" }
        lines += learned.features.map { "\($0) = false" }
        lines += enabledFeatures.map { "\($0) = true" }
        lines += [""] + bundledSkillsLines
        for skill in disabledSkills + learned.skills {
            lines += ["", "[[skills.config]]", #"name = "\#(skill)""#, "enabled = false"]
        }
        return lines.joined(separator: "\n") + "\n"
    }

    /// Readies the folders before every spawn: creates them owner-only,
    /// checks the working folder is still empty — a folder that is not is a
    /// refusal, not something to tidy, because Glint did not put anything
    /// there — and writes `config.toml` afresh, owner-only, so a stale or
    /// edited one never survives into a spawn (PLAN §4.4).
    public static func prepare(_ paths: Paths, learned: CodexLearned = .none) throws {
        let files = FileManager.default
        let ownerOnly: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        for folder in [paths.codexHome, paths.workingDirectory, paths.home] {
            try files.createDirectory(at: folder, withIntermediateDirectories: true, attributes: ownerOnly)
        }
        let contents = try files.contentsOfDirectory(atPath: paths.workingDirectory.path)
        guard contents.isEmpty else {
            throw EngineError(kind: .invariantFailed, message: """
            ChatGPT engine needs attention: Codex's working folder is not empty (\(contents.count) items); \
            it must stay empty so no project configuration is picked up.
            """)
        }
        // Atomic: a rename over whatever was there, a symlink included, so
        // what Codex reads is this text and nothing it pointed at.
        try Data(configTOML(learned: learned).utf8).write(to: paths.configFile, options: [.atomic])
        try files.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.configFile.path)
    }

    // MARK: - What the pre-flight allows

    /// The features that may be reported **enabled** on a thread, beyond
    /// those `disabledFeatures` turns off (ENGINES §4.8: "left enabled and
    /// harmless by name"), plus the one Glint turns on. Any other enabled
    /// feature is refused: a new default-on tool in a later Codex is not
    /// trusted (THREAT-MODEL T19).
    public static let allowedEnabledFeatures: Set<String> = [
        "content_item_kinds", "enable_request_compression", "unbounded_connection_retries",
        "skip_host_skill_discovery", "mentions_v2", "auth_elicitation", "personality", "fast_mode",
        "compaction_image_budget",
    ]

    /// Flags at stage `removed` that the 0.155.1 probe reported enabled
    /// (`experimentalFeature/list`, both calls, 2026-10-05). A removed flag no
    /// longer switches anything — the behaviour it named is now fixed, on or
    /// off — so config cannot turn these off, and refusing them would refuse
    /// every 0.155.1 server. Allowed **by name and only at that stage**, so a
    /// flag a later Codex removes while enabled is refused until it is looked
    /// at. **INFERRED** harmless from the stage alone; what they gate is the
    /// owner's final pass (ENGINES §4.9 item 2).
    public static let removedFeaturesKnownEnabled: Set<String> = [
        "unified_exec_zsh_fork", "terminal_resize_reflow", "sqlite", "tool_search_always_defer_mcp_tools",
        "resize_all_images", "item_ids", "steer", "collaboration_modes", "tui_app_server",
    ]

    /// `unified_exec` stays enabled with every flag above off: the model
    /// catalog's `shell_type` for the default model is `unified_exec`. It is
    /// allowed **only while `shell_tool` is reported disabled**, which is
    /// believed to gate it — **INFERRED**, the owner's adversarial live turn
    /// is what verifies it (ENGINES §4.8 and §4.9 item 1, THREAT-MODEL T19
    /// residual risk).
    public static let shellGatedFeature = "unified_exec"
    public static let shellFeature = "shell_tool"

    // MARK: - The act profile (ChatGPT acting; the build plan's X0.3)

    /// One `-c key=value` session flag of an act. The value is a boolean or
    /// a string, written as TOML (`tomlValue`), so no flag can add a table
    /// or a second key — with exactly one exception, an array, and only of
    /// one form under one key: the direct namespaces
    /// (`directNamespaces(_:)`, the only builder of that case), a TOML array
    /// of basic strings each of the pinned form
    /// (`CodexDirectNamespaces.List`), under
    /// `features.code_mode.direct_only_tool_namespaces` (707-2). An act's
    /// arguments are refused (`arguments(for:strictConfig:)`) if that value
    /// is carried under any other key.
    public struct SessionFlag: Sendable, Equatable {
        public let key: String
        public let value: Value

        public enum Value: Sendable, Equatable {
            case bool(Bool)
            case string(String)
            /// The direct namespaces: only under `directNamespacesKey`.
            case namespaces(CodexDirectNamespaces.List)

            /// As `config/read` reports it.
            public var json: JSONValue {
                switch self {
                case let .bool(flag): .bool(flag)
                case let .string(text): .string(text)
                case let .namespaces(list): .array(list.namespaces.map(JSONValue.string))
                }
            }
        }

        init(_ key: String, _ value: Value) {
            self.key = key
            self.value = value
        }

        /// The one flag whose value is an array: the direct namespaces, under
        /// their one key.
        static func directNamespaces(_ list: CodexDirectNamespaces.List) -> SessionFlag {
            SessionFlag(CodexRecipe.directNamespacesKey, .namespaces(list))
        }

        /// The TOML text `-c` takes: `true`, `false`, a basic string, or —
        /// for the direct namespaces alone — an array of basic strings.
        public var tomlValue: String {
            switch value {
            case let .bool(flag): flag ? "true" : "false"
            case let .string(text): CodexRecipe.tomlBasicString(text)
            case let .namespaces(list): "[" + list.namespaces.map(CodexRecipe.tomlBasicString).joined(separator: ",") + "]"
            }
        }

        /// `key=value`, the argument after `-c`.
        public var argument: String { "\(key)=\(tomlValue)" }

        /// Whether the value may go under this key: an array only under the
        /// direct namespaces' key.
        var isWellFormed: Bool {
            if case .namespaces = value { return key == CodexRecipe.directNamespacesKey }
            return true
        }
    }

    /// `features.code_mode.enabled`: code mode in its table form, sent
    /// `false` — never the boolean `features.code_mode`, never both (707-2).
    static let codeModeEnabledKey = CodexActWire.CodeMode.enabledKey

    /// The one key an array may go under (`SessionFlag.directNamespaces`).
    static let directNamespacesKey = CodexActWire.CodeMode.directNamespacesKey

    /// Newer tool-like or MCP-surface flags an act switches off on top of
    /// read mode's list, in the act probe's order (`ACT_SWITCHED_OFF`,
    /// rust-v0.172.0 features/src/lib.rs; 706 recorded which the server
    /// lists). `daemon_auto_start` is the last: a daemon could outlive the
    /// act on Glint's `CODEX_HOME`.
    public static let actSwitchedOffFeatures = [
        "codex_apps_mcp_2026_07_28", "enable_mcp_apps", "mcp_2026_07_28", "apps_early_resource_discovery",
        "default_mode_request_user_input", "request_permissions_tool", "code_mode",
        "connector_tool_result_passthrough", "in_app_voice", "browser_annotation_api", "multi_agent_v2",
        "daemon_auto_start",
        // Run 707: the apps reach a code_mode_only model only as direct
        // tools, which these three under-development flags (default off at
        // rust-v0.172.0) would undo: the first two change the namespace
        // Codex computes, the third puts every direct third-party tool back
        // behind code mode. The probe's list, in its order.
        "non_prefixed_mcp_tool_names", "multi_environment_mcp", "code_mode_only_strict_3p_tools",
    ]

    /// The flags an act requires `experimentalFeature/list` to **list** and
    /// report off: unlisted refuses as surely as on (the probe's
    /// `ACT_REQUIRED_OFF`). `code_mode_host` is the only guard against
    /// model-written JavaScript once code mode is a `code_mode_only` model's
    /// way to tools, and Codex's default for it is on.
    public static let actRequiredListedOff = [
        "code_mode", "non_prefixed_mcp_tool_names", "multi_environment_mcp", "code_mode_only_strict_3p_tools",
        "code_mode_host",
    ]

    /// Read mode learns these two off on 0.172.0 (each names MCP, which read
    /// mode switches off and an act keeps at default, O2 d), and the act
    /// shares read mode's `config.toml` (DC6): so an act sets them back to
    /// Codex's default, on (the threat-model draft's T40 (3)). 706 reviewed
    /// both harmless in an act (`ACT_ALLOWED_AFTER_706` in the probe):
    /// `mcp_lazy_stdio_startup` defers optional stdio servers, of which an
    /// act has none, and `mcp_oauth_refresh_coordination` coordinates an
    /// OAuth refresh Glint never starts.
    public static let actSwitchedOnFeatures = ["mcp_lazy_stdio_startup", "mcp_oauth_refresh_coordination"]

    /// The flag an act turns on: Codex's apps, the ChatGPT connections.
    public static let appsFeature = "apps"

    /// The two folders an act's Codex writes into, inside the act's own
    /// slot (`ActRecipe.leaseSlot(temporary:)`, unchanged, D14): its state
    /// databases and its logs. Never `CODEX_HOME`, which read mode keeps.
    public static func actStateFolder(slot: URL) -> URL { slot.appendingPathComponent("sqlite", isDirectory: true) }
    public static func actLogFolder(slot: URL) -> URL { slot.appendingPathComponent("log", isDirectory: true) }

    /// Every `-c` an act's `codex app-server` is spawned with, in order: the
    /// act probe's `act_settings` as 706 and 707-2 measured it, plus the two
    /// flags read mode's learned config switches off
    /// (`actSwitchedOnFeatures`).
    ///
    /// - `features.apps` on, `tool_call_mcp_elicitation` off: Codex asks
    ///   about an app call on the flag-off channel, by item id (A4).
    /// - `apps._default` in prompt mode, reviewed by the user, and the
    ///   top-level reviewer the user: every app call asks, and only Glint
    ///   answers. Never an `apps.<id>` key: an id is never written.
    /// - The model's own `request_user_input` tool off: registered unless
    ///   switched off (rust-v0.172.0 core/src/config/mod.rs).
    /// - History `none` and analytics off; Codex's state and logs in the
    ///   act's slot.
    /// - The newer tool-like flags off, and the two reviewed ones on.
    ///   `code_mode` goes in its table form, `features.code_mode.enabled =
    ///   false`, in its place in the list; with `namespaces` (only on the
    ///   process that takes the turns), the direct namespaces come right
    ///   after it (the probe's `check_code_mode_pairs`).
    ///
    /// Every key here is one the act pre-flight reads back from
    /// `config/read`'s session-flag layer, exactly (`CodexPreflight
    /// .actConfig`); read mode's own `config.toml` switches the rest off.
    public static func actSessionFlags(slot: URL, namespaces: CodexDirectNamespaces.List? = nil) -> [SessionFlag] {
        var flags: [SessionFlag] = [
            SessionFlag("features.\(appsFeature)", .bool(true)),
            SessionFlag("features.tool_call_mcp_elicitation", .bool(false)),
            SessionFlag("apps._default.default_tools_approval_mode", .string("prompt")),
            SessionFlag("apps._default.approvals_reviewer", .string("user")),
            SessionFlag("approvals_reviewer", .string("user")),
            SessionFlag("tools.experimental_request_user_input.enabled", .bool(false)),
            SessionFlag("history.persistence", .string("none")),
            SessionFlag("analytics.enabled", .bool(false)),
            SessionFlag("sqlite_home", .string(actStateFolder(slot: slot).path)),
            SessionFlag("log_dir", .string(actLogFolder(slot: slot).path)),
        ]
        for name in actSwitchedOffFeatures {
            guard name == "code_mode" else {
                flags.append(SessionFlag("features.\(name)", .bool(false)))
                continue
            }
            flags.append(SessionFlag(codeModeEnabledKey, .bool(false)))
            if let namespaces { flags.append(.directNamespaces(namespaces)) }
        }
        flags += actSwitchedOnFeatures.map { SessionFlag("features.\($0)", .bool(true)) }
        return flags
    }

    /// Read mode's `arguments` — `app-server` and, unless a version dropped
    /// it, `--strict-config` — then one `-c key=value` per session flag.
    /// `nil` when a flag is not well formed (an array under any key but the
    /// direct namespaces'): no such spawn is ever built.
    public static func actArguments(slot: URL, namespaces: CodexDirectNamespaces.List? = nil,
                                    strictConfig: Bool = true) -> [String]?
    {
        arguments(for: actSessionFlags(slot: slot, namespaces: namespaces), strictConfig: strictConfig)
    }

    /// `flags` as an act's arguments, or `nil` when any is not well formed.
    static func arguments(for flags: [SessionFlag], strictConfig: Bool = true) -> [String]? {
        guard flags.allSatisfy(\.isWellFormed) else { return nil }
        let base = strictConfig ? arguments : arguments.filter { $0 != strictConfigFlag }
        return base + flags.flatMap { ["-c", $0.argument] }
    }

    /// An act's spawn: read mode's `CODEX_HOME`, its app-owned `HOME` and its
    /// empty working folder (DC6), read mode's environment rule — `RUST_LOG`,
    /// every `CODEX_…`, `OPENAI_…` and `…_API_KEY` removed, the CA file kept
    /// — and the act's session flags. `slot` is the act's own folder, from
    /// `ActRecipe.leaseSlot(temporary:)`; `namespaces`, the direct list, only
    /// on the process that takes the turns. `nil` when the flags are refused.
    public static func actSpawn(executable: URL, paths: Paths, captured: [String: String], slot: URL,
                                namespaces: CodexDirectNamespaces.List? = nil, strictConfig: Bool = true) -> SpawnSpec?
    {
        guard let arguments = actArguments(slot: slot, namespaces: namespaces, strictConfig: strictConfig) else {
            return nil
        }
        return SpawnSpec(executable: executable, arguments: arguments,
                         environment: environment(from: captured, paths: paths),
                         workingDirectory: paths.workingDirectory, keepsStartupError: true)
    }

    /// `startupErrorWords`, plus every session flag's key — and, always, the
    /// direct namespaces' key, which only the process that takes the turns
    /// carries (keys only, never a value): `--strict-config` names a key it
    /// refuses by its dotted path, a `-c` key as well as a `config.toml` one.
    /// Each has a live check (`CodexPreflight.actConfig`).
    public static func actStartupErrorWords(learned: CodexLearned, slot: URL) -> [String] {
        var words = startupErrorWords(learned: learned) + actSessionFlags(slot: slot).map(\.key)
        for key in [codeModeEnabledKey, directNamespacesKey] where !words.contains(key) {
            words.append(key)
        }
        return words
    }

    /// A TOML basic string: quotes, backslashes and control characters
    /// escaped, everything else as it is. Not JSON's encoding, whose `\/`
    /// TOML does not take.
    static func tomlBasicString(_ text: String) -> String {
        var out = "\""
        for scalar in text.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\t": out += "\\t"
            case "\r": out += "\\r"
            default:
                if scalar.value < 0x20 || scalar.value == 0x7F {
                    out += String(format: "\\u%04X", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out + "\""
    }
}
