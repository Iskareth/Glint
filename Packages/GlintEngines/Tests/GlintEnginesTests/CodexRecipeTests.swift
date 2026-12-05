//  CodexRecipeTests.swift — PLAN §4.4's spawn recipe, flag for flag, key for
//  key, variable for variable.
//
//  The config is pinned against the text the owner-approved no-usage probe of
//  2026-10-05 started `codex app-server --strict-config` with (ENGINES §4.8):
//  that text, and only that text, is known to be accepted whole by the
//  pinned binary. Nothing here executes anything.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

enum CodexRecipeFixture {
    /// The probe's `config.toml`, byte for byte (ENGINES §4.8). `--strict-config`
    /// accepted every key in it; `config/read` reported each one back from it.
    static let probeConfig = """
    web_search = "disabled"

    [features]
    shell_tool = false
    view_image = false
    sleep_tool = false
    unified_exec = false
    unified_exec_tty = false
    shell_snapshot = false
    code_mode_host = false
    hooks = false
    multi_agent = false
    apps = false
    tool_suggest = false
    plugins = false
    in_app_browser = false
    in_app_chat = false
    in_app_dictation = false
    in_app_local_automation = false
    in_app_updates = false
    browser_use = false
    browser_use_full_cdp_access = false
    browser_use_external = false
    computer_use = false
    remote_plugin = false
    plugin_sharing = false
    image_generation = false
    skill_mcp_dependency_install = false
    skill_search = false
    guardian_approval = false
    goals = false
    tool_call_mcp_elicitation = false
    workspace_dependencies = false
    memories = false
    skip_host_skill_discovery = true

    [[skills.config]]
    name = "imagegen"
    enabled = false

    [[skills.config]]
    name = "openai-docs"
    enabled = false

    [[skills.config]]
    name = "plugin-creator"
    enabled = false

    [[skills.config]]
    name = "review-agent"
    enabled = false

    [[skills.config]]
    name = "skill-creator"
    enabled = false

    [[skills.config]]
    name = "skill-installer"
    enabled = false

    """

    static func paths() -> CodexRecipe.Paths {
        CodexRecipe.Paths(support: FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-codex-recipe-\(UUID().uuidString)", isDirectory: true))
    }
}

@Suite("codex recipe")
struct CodexRecipeTests {
    @Test("the spawn is `codex app-server --strict-config` in the empty, app-owned folder")
    func theSpawn() {
        let paths = CodexRecipeFixture.paths()
        let executable = URL(fileURLWithPath: "/usr/local/bin/codex")
        let spec = CodexRecipe.spawn(executable: executable, paths: paths, captured: ["PATH": "/usr/bin"])
        #expect(spec.executable == executable)
        #expect(spec.arguments == ["app-server", "--strict-config"])
        #expect(spec.workingDirectory == paths.workingDirectory)
        #expect(paths.workingDirectory.lastPathComponent == "codex-cwd")
        #expect(paths.codexHome.lastPathComponent == "codex-home")
        #expect(paths.home.lastPathComponent == "codex-root")
        #expect(paths.configFile == paths.codexHome.appendingPathComponent("config.toml"))
        // Three folders side by side under one support folder, none inside
        // another: the cwd must hold nothing, and `HOME` is not `CODEX_HOME`.
        #expect(Set([paths.workingDirectory, paths.codexHome, paths.home].map {
            $0.deletingLastPathComponent().standardizedFileURL
        }) == [paths.support.standardizedFileURL])
    }

    @Test("config.toml is the probe's, byte for byte, with the bundled skills' own switch before the skills")
    func theConfigIsTheProbes() throws {
        // `[skills.bundled] enabled = false` (O2, 2026-11-26): in both pinned
        // versions' config schema, not yet started under `--strict-config`
        // (the owner's probe O13 2). Everything else is the probe's text.
        let marker = "\n[[skills.config]]\n"
        let range = try #require(CodexRecipeFixture.probeConfig.range(of: marker))
        var expected = CodexRecipeFixture.probeConfig
        expected.insert(contentsOf: "\n[skills.bundled]\nenabled = false\n", at: range.lowerBound)
        #expect(CodexRecipe.configTOML == expected)
        #expect(CodexRecipe.configTOML(learned: .none) == expected)
    }

    @Test("what a version taught is written after Glint's own: each flag false, each skill named off")
    func learnedNamesAreWritten() throws {
        let learned = CodexLearned(features: ["cli_daybreak", "api_key_model_discovery"], skills: ["create-statusline"])
        let text = CodexRecipe.configTOML(learned: learned)
        let lines = text.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let memories = try #require(lines.firstIndex(of: "memories = false"))
        let skip = try #require(lines.firstIndex(of: "skip_host_skill_discovery = true"))
        // Sorted, after Glint's own, before the one Glint turns on.
        #expect(Array(lines[memories + 1 ..< skip]) == ["api_key_model_discovery = false", "cli_daybreak = false"])
        #expect(text.hasSuffix("""
        [[skills.config]]
        name = "skill-installer"
        enabled = false

        [[skills.config]]
        name = "create-statusline"
        enabled = false

        """))
    }

    /// A store value is checked as strictly as a name off the wire: one that
    /// would switch off a protection, duplicate or flip a key of Glint's, or
    /// add a table is left out, and the text is Glint's own.
    @Test("a flag the rule refuses is never written, whatever the store held",
          arguments: ["write_stdin_approval", "brand_new_guard", "shell_tool", "skip_host_skill_discovery",
                      "fast_mode", "steer", "x = true\n[mcp_servers.evil]", "Cli_Daybreak", "",
                      String(repeating: "a", count: 65)])
    func forgedFlagsAreLeftOut(name: String) {
        #expect(CodexRecipe.configTOML(learned: CodexLearned(features: [name])) == CodexRecipe.configTOML, "\(name)")
    }

    @Test("a skill the rule refuses is never written, whatever the store held",
          arguments: ["imagegen", "-x", "a\"b", "Create-Statusline", "", "../evil", "a_b",
                      String(repeating: "a", count: 65)])
    func forgedSkillsAreLeftOut(name: String) {
        #expect(CodexRecipe.configTOML(learned: CodexLearned(skills: [name])) == CodexRecipe.configTOML, "\(name)")
    }

    @Test("every tool-like flag ENGINES §4.8 found on is switched off, and web search is disabled")
    func everyFlag() {
        // The list in the M4 brief and PLAN §4.4, written out again rather
        // than read from the recipe, so a flag dropped from the recipe fails
        // here and not only against a text the same edit could change.
        let expected = [
            "shell_tool", "view_image", "sleep_tool", "unified_exec", "unified_exec_tty", "shell_snapshot",
            "code_mode_host", "hooks", "multi_agent", "apps", "tool_suggest", "plugins", "in_app_browser",
            "in_app_chat", "in_app_dictation", "in_app_local_automation", "in_app_updates", "browser_use",
            "browser_use_full_cdp_access", "browser_use_external", "computer_use", "remote_plugin",
            "plugin_sharing", "image_generation", "skill_mcp_dependency_install", "skill_search",
            "guardian_approval", "goals", "tool_call_mcp_elicitation", "workspace_dependencies", "memories",
        ]
        #expect(Set(CodexRecipe.disabledFeatures) == Set(expected))
        #expect(CodexRecipe.disabledFeatures.count == expected.count, "a flag listed twice")
        let lines = Set(CodexRecipe.configTOML.split(separator: "\n").map(String.init))
        for flag in expected {
            #expect(lines.contains("\(flag) = false"), "\(flag)")
            #expect(!lines.contains("\(flag) = true"), "\(flag)")
        }
        #expect(lines.contains("skip_host_skill_discovery = true"))
        // The typed, top-level key — not `[features] web_search`, the
        // deprecated spelling of the wrong type (S19).
        #expect(CodexRecipe.configTOML.hasPrefix(#"web_search = "disabled""# + "\n"))
        #expect(!lines.contains("web_search = false"))
    }

    @Test("the six bundled skills are each disabled by name")
    func theSkills() {
        #expect(CodexRecipe.disabledSkills == [
            "imagegen", "openai-docs", "plugin-creator", "review-agent", "skill-creator", "skill-installer",
        ])
        let text = CodexRecipe.configTOML
        for skill in CodexRecipe.disabledSkills {
            #expect(text.contains("[[skills.config]]\nname = \"\(skill)\"\nenabled = false\n"), "\(skill)")
        }
    }

    @Test("the environment is the shell's, with Glint's HOME and CODEX_HOME, and no other way to bill or sign in")
    func theEnvironment() {
        let paths = CodexRecipeFixture.paths()
        let captured = [
            "PATH": "/usr/bin:/bin:/usr/local/bin",
            "HOME": "/Users/tester",
            "CODEX_HOME": "/Users/tester/.codex",
            "HTTPS_PROXY": "http://proxy.example:8080",
            "SSL_CERT_FILE": "/etc/ssl/corp.pem",
            "LANG": "en_US.UTF-8",
            // Kept on purpose: the proxies and every custom-CA setting the
            // 0.155.1 binary reads, `CODEX_CA_CERTIFICATE` despite its prefix.
            "HTTP_PROXY": "http://proxy.example:8080",
            "ALL_PROXY": "socks5://proxy.example:1080",
            "NO_PROXY": "localhost",
            "CODEX_CA_CERTIFICATE": "/etc/ssl/corp.pem",
            "REQUESTS_CA_BUNDLE": "/etc/ssl/corp.pem",
            "CURL_CA_BUNDLE": "/etc/ssl/corp.pem",
            "NODE_EXTRA_CA_CERTS": "/etc/ssl/corp.pem",
            "AWS_REGION": "eu-north-1",
            "AWS_PROFILE": "work",
            // Removed: every *_API_KEY …
            "OPENAI_API_KEY": "sk-not-a-real-key",
            "CODEX_API_KEY": "not-a-real-key",
            "ANTHROPIC_API_KEY": "not-a-real-key",
            "AZURE_OPENAI_API_KEY": "not-a-real-key",
            // … every CODEX_ and OPENAI_ variable: credentials …
            "CODEX_ACCESS_TOKEN": "not-a-real-token",
            "CODEX_CONNECTORS_TOKEN": "not-a-real-token",
            "CODEX_GITHUB_PERSONAL_ACCESS_TOKEN": "not-a-real-token",
            "OPENAI_IDENTITY_TOKEN_FILE": "/tmp/token",
            "OPENAI_FEDERATION_RULE_ID": "rule",
            "OPENAI_WORKLOAD_IDENTITY_CONTEXT": "context",
            // … where requests and the sign-in go (the review's finding) …
            "OPENAI_BASE_URL": "https://gateway.example/v1",
            "CODEX_APP_SERVER_CHATGPT_BASE_URL": "https://elsewhere.example",
            "CODEX_AUTHAPI_BASE_URL": "https://elsewhere.example",
            "CODEX_REFRESH_TOKEN_URL_OVERRIDE": "https://elsewhere.example",
            "CODEX_REVOKE_TOKEN_URL_OVERRIDE": "https://elsewhere.example",
            "CODEX_AGENT_IDENTITY_JWKS_BASE_URL": "https://elsewhere.example",
            "CODEX_APP_SERVER_LOGIN_ISSUER": "https://elsewhere.example",
            "CODEX_APP_SERVER_LOGIN_CLIENT_ID": "someone-else",
            "CODEX_EXEC_SERVER_URL": "wss://elsewhere.example",
            "CODEX_PERMISSION_PROFILE": ":workspace",
            // … folders outside Glint's, and one a later Codex might add …
            "CODEX_SQLITE_HOME": "/Users/tester/.codex-state",
            "CODEX_ROLLOUT_TRACE_ROOT": "/Users/tester/traces",
            "CODEX_SOMETHING_NEW": "x",
            // … and other providers' credentials, and a config folder.
            "AWS_BEARER_TOKEN_BEDROCK": "not-a-real-token",
            "AWS_ACCESS_KEY_ID": "not-a-real-key-id",
            "AWS_SECRET_ACCESS_KEY": "not-a-real-secret",
            "AWS_SESSION_TOKEN": "not-a-real-token",
            "AZURE_CLIENT_SECRET": "not-a-real-secret",
            "GOOGLE_APPLICATION_CREDENTIALS": "/Users/tester/gcp.json",
            "NODE_REPL_AUTH_TOKEN": "not-a-real-token",
            "XDG_CONFIG_HOME": "/Users/tester/.config",
        ]
        let environment = CodexRecipe.environment(from: captured, paths: paths)
        #expect(environment == [
            "PATH": "/usr/bin:/bin:/usr/local/bin",
            "HOME": paths.home.path,
            "CODEX_HOME": paths.codexHome.path,
            "HTTPS_PROXY": "http://proxy.example:8080",
            "SSL_CERT_FILE": "/etc/ssl/corp.pem",
            "LANG": "en_US.UTF-8",
            "HTTP_PROXY": "http://proxy.example:8080",
            "ALL_PROXY": "socks5://proxy.example:1080",
            "NO_PROXY": "localhost",
            "CODEX_CA_CERTIFICATE": "/etc/ssl/corp.pem",
            "REQUESTS_CA_BUNDLE": "/etc/ssl/corp.pem",
            "CURL_CA_BUNDLE": "/etc/ssl/corp.pem",
            "NODE_EXTRA_CA_CERTS": "/etc/ssl/corp.pem",
            "AWS_REGION": "eu-north-1",
            "AWS_PROFILE": "work",
        ])
        // Whatever else the shell had passes untouched — that is why it is
        // asked (ENGINES §3.2) — and nothing is added.
        #expect(CodexRecipe.environment(from: ["PATH": "/bin"], paths: paths)
            == ["PATH": "/bin", "HOME": paths.home.path, "CODEX_HOME": paths.codexHome.path])
    }

    /// A log level from the user's shell could make Codex write prompts and
    /// answers to its log (the act threat-model draft's T40 (6), A13). Read
    /// mode removes it as an act does: the one `environment(from:paths:)`.
    @Test("RUST_LOG from the shell never reaches Codex")
    func rustLogIsRemoved() {
        let paths = CodexRecipeFixture.paths()
        let captured = ["PATH": "/bin", "RUST_LOG": "codex_core=trace"]
        #expect(CodexRecipe.environment(from: captured, paths: paths)
            == ["PATH": "/bin", "HOME": paths.home.path, "CODEX_HOME": paths.codexHome.path])
        let spec = CodexRecipe.spawn(executable: URL(fileURLWithPath: "/usr/local/bin/codex"), paths: paths,
                                     captured: captured)
        #expect(spec.environment["RUST_LOG"] == nil)
    }

    @Test("prepare makes the three folders owner-only and writes config.toml owner-only")
    func prepareMakesTheFolders() throws {
        let paths = CodexRecipeFixture.paths()
        try CodexRecipe.prepare(paths)
        let files = FileManager.default
        for folder in [paths.codexHome, paths.workingDirectory, paths.home] {
            let mode = try files.attributesOfItem(atPath: folder.path)[.posixPermissions] as? Int
            #expect(mode == 0o700, "\(folder.lastPathComponent)")
        }
        let mode = try files.attributesOfItem(atPath: paths.configFile.path)[.posixPermissions] as? Int
        #expect(mode == 0o600)
        #expect(try String(contentsOf: paths.configFile, encoding: .utf8) == CodexRecipe.configTOML)
        #expect(try files.contentsOfDirectory(atPath: paths.workingDirectory.path).isEmpty)
    }

    @Test("an edited config.toml, or a symlink in its place, never survives a spawn")
    func prepareRewritesTheConfig() throws {
        let paths = CodexRecipeFixture.paths()
        try CodexRecipe.prepare(paths)
        try Data("web_search = \"live\"\n".utf8).write(to: paths.configFile)
        try CodexRecipe.prepare(paths)
        #expect(try String(contentsOf: paths.configFile, encoding: .utf8) == CodexRecipe.configTOML)

        let elsewhere = paths.support.appendingPathComponent("elsewhere.toml")
        try Data("web_search = \"live\"\n".utf8).write(to: elsewhere)
        try FileManager.default.removeItem(at: paths.configFile)
        try FileManager.default.createSymbolicLink(at: paths.configFile, withDestinationURL: elsewhere)
        try CodexRecipe.prepare(paths)
        let kind = try FileManager.default.attributesOfItem(atPath: paths.configFile.path)[.type] as? FileAttributeType
        #expect(kind == .typeRegular)
        #expect(try String(contentsOf: paths.configFile, encoding: .utf8) == CodexRecipe.configTOML)
        #expect(try String(contentsOf: elsewhere, encoding: .utf8) == "web_search = \"live\"\n",
                "the file a symlink pointed at is not Glint's to rewrite")
    }

    @Test("a working folder that is not empty is a refusal, not something to tidy")
    func aWorkingFolderThatIsNotEmptyIsARefusal() throws {
        let paths = CodexRecipeFixture.paths()
        try CodexRecipe.prepare(paths)
        try Data("x".utf8).write(to: paths.workingDirectory.appendingPathComponent("AGENTS.md"))
        #expect(throws: EngineError.self) { try CodexRecipe.prepare(paths) }
        do {
            try CodexRecipe.prepare(paths)
        } catch let error as EngineError {
            #expect(error.kind == .invariantFailed)
            #expect(!error.message.contains(paths.support.path), "a path can name the user; the message names none")
        }
        #expect(FileManager.default.fileExists(atPath: paths.workingDirectory.appendingPathComponent("AGENTS.md").path))
    }

    @Test("the pre-flight's allow-list is ENGINES §4.8's harmless set, and unified_exec is not in it")
    func theAllowList() {
        #expect(CodexRecipe.allowedEnabledFeatures == [
            "content_item_kinds", "enable_request_compression", "unbounded_connection_retries",
            "skip_host_skill_discovery", "mentions_v2", "auth_elicitation", "personality", "fast_mode",
            "compaction_image_budget",
        ])
        // unified_exec is allowed only through its own rule (shell_tool off);
        // nothing Glint switches off may sit in either allow-list.
        for flag in CodexRecipe.disabledFeatures {
            #expect(!CodexRecipe.allowedEnabledFeatures.contains(flag), "\(flag)")
            #expect(!CodexRecipe.removedFeaturesKnownEnabled.contains(flag), "\(flag)")
        }
    }
}
