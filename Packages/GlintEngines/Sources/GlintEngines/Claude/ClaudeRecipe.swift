//  ClaudeRecipe.swift — what `claude` is spawned with, as a value.
//
//  ENGINES §3.2–§3.3 is the source; this file only states it in code, so a
//  test can assert every flag rather than trust that it is there. If the two
//  ever disagree, ENGINES is right and this is a bug.

import Foundation
import GlintCore

public enum ClaudeRecipe {
    /// The settings that are fixed for the life of one process. A change to
    /// any of them is a respawn (ARCHITECTURE §3.3). The system prompt is not
    /// here: it lives in a file the process re-reads per conversation, so it
    /// changes with a `/clear`.
    public struct Settings: Sendable, Equatable {
        public var profile: EngineProfile
        public var model: String
        public var effort: Effort

        public init(profile: EngineProfile = .readOnly, model: String = "sonnet", effort: Effort = .low) {
            self.profile = profile
            self.model = model
            self.effort = effort
        }
    }

    /// Where Glint keeps what the engine needs on disk. Nothing in here is a
    /// prompt or a result (PLAN §4.10): one empty folder and one system prompt.
    public struct Paths: Sendable, Equatable {
        public let support: URL

        public init(support: URL) { self.support = support }

        /// Empty and app-owned: no `CLAUDE.md`, `.claude/` or `.mcp.json`
        /// from a real project can ever be picked up (CLAUDE.md).
        /// The names are GlintCore's (`SupportDirectory`), which Settings ›
        /// Privacy reveals too.
        public var workingDirectory: URL {
            support.appendingPathComponent(SupportDirectory.claudeWorkingFolder, isDirectory: true)
        }

        public var systemPrompt: URL {
            support.appendingPathComponent(SupportDirectory.promptsFolder, isDirectory: true)
                .appendingPathComponent(SupportDirectory.systemPromptFile, isDirectory: false)
        }

        public static var applicationSupport: Paths {
            let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
            return Paths(support: base.appendingPathComponent("Glint", isDirectory: true))
        }
    }

    /// The next cheaper model, for `--fallback-model`; `nil` for the cheapest,
    /// where the flag is omitted rather than pointed back at itself.
    static func fallback(for model: String) -> String? {
        switch model {
        case "opus": "sonnet"
        case "sonnet": "haiku"
        default: nil
        }
    }

    /// The versions this build was verified on (the resilience design's
    /// EP-2): 2.1.278, the M0 capture (ENGINES §4a), and 2.1.323, measured on
    /// 2026-11-16 and 2026-11-17 (§4f, §3.13). With no turn completed yet, a
    /// safety stop on any other gets the changed words, and one older than
    /// all of them "How to update" (`ReadModeStop`). Words only — never what
    /// runs (G11). Add the version a release was checked on.
    public static let verifiedVersions = ["2.1.278", "2.1.323"]

    /// ENGINES §3.3, flag for flag, in its order. `disabledPlugins` are the
    /// built-in plugins `--settings` turns off (ENGINES §4f): the measured
    /// three by default, and what the engine has learned since
    /// (`ClaudeBuiltInPlugins.disabled(learned:)`). They go inside one JSON
    /// argument, as keys set to `false` — never an argv element of their own.
    /// `disallowedTools` are the leftover built-in tools learned since
    /// (CR-1), each its own argv element after `mcp__*` and each passing
    /// `ClaudeLearn.isBuiltInToolName` again here. `comforts` are the comfort
    /// flags a version refused at start-up (CR-12b), left out.
    public static func arguments(_ settings: Settings, paths: Paths,
                                 disabledPlugins: [String] = ClaudeBuiltInPlugins.measured,
                                 disallowedTools: [String] = [], comforts: ClaudeComforts = []) -> [String]
    {
        var arguments = [
            "-p", "--safe-mode",
            "--input-format", "stream-json",
            "--output-format", "stream-json",
            "--verbose",
        ]
        if !comforts.contains(.noPartialMessages) { arguments.append("--include-partial-messages") }
        arguments += ["--model", settings.model]
        if !comforts.contains(.noEffort) { arguments += ["--effort", settings.effort.rawValue] }
        arguments += [
            "--tools", "",
            // `mcp__*` first, then every learned built-in by its exact name:
            // a deny rule removes a built-in `--tools ""` left (CR-1,
            // code.claude.com/docs/en/tools-reference). Never a glob of its
            // own, never a specifier, never a flag (`isBuiltInToolName`).
            "--disallowedTools", "mcp__*",
        ]
        arguments += Array(Set(disallowedTools.filter(ClaudeLearn.isBuiltInToolName))).sorted()
        arguments += [
            "--permission-prompts", "none",
            "--setting-sources", "",
            "--strict-mcp-config",
            "--no-session-persistence",
            // Claude Code 2.1.323 loads built-in plugins under `--safe-mode`
            // and `--setting-sources ""`; only `enabledPlugins` turns them off
            // (ENGINES §4f). Inline JSON, the shape the 2026-11-16 probe ran:
            // no file to write, and `--setting-sources ""` still loads no
            // settings file of the user's. `disableAllHooks` is hooks' second
            // switch beside `--safe-mode` (CR-17), as the act recipe has it.
            "--settings", settingsArgument(disabling: disabledPlugins),
        ]
        if !comforts.contains(.noFallbackModel), let fallback = fallback(for: settings.model) {
            arguments += ["--fallback-model", fallback]
        }
        arguments += ["--system-prompt-file", paths.systemPrompt.path]
        return arguments
    }

    /// The read-only recipe's `--settings`: `{"disableAllHooks": true,
    /// "enabledPlugins": {"<source>": false, …}}`, keys sorted, compact.
    /// Every plugin key passes `ClaudeBuiltInPlugins.isBuiltInSource`.
    public static func settingsArgument(disabling sources: [String]) -> String {
        var settings = ClaudeBuiltInPlugins.settings(disabling: sources).objectValue ?? [:]
        settings["disableAllHooks"] = true
        // Encoding booleans and a map of strings to `false` cannot fail; the
        // fallback is still valid and still turns hooks off.
        return JSONValue.object(settings).encoded() ?? #"{"disableAllHooks":true,"enabledPlugins":{}}"#
    }

    /// The flags a start-up death's stderr is read for (CR-12a, CR-12b), and
    /// the only thing it is ever read for: every flag `arguments` passes, as
    /// Claude Code's argument parser (commander.js) quotes one it does not
    /// take — "error: unknown option '--effort'" (**INFERRED** from
    /// commander's message; no Claude Code has refused one of Glint's flags
    /// yet). Quoted, so `--settings` is never found inside `--setting-sources`
    /// nor `-p` inside `--permission-prompts`. `[(word, flag)]`.
    public static func startupErrorWords(_ arguments: [String]) -> [(word: String, flag: String)] {
        Array(Set(arguments.filter { $0.hasPrefix("-") && $0.count > 1 })).sorted().map { ("'\($0)'", $0) }
    }

    /// `claude --version`, in the engine's environment and folder: asked only
    /// to word a start-up death that named a safety flag — "How to update" on
    /// a CLI older than this build knows (`ReadModeStop.isOlder`), the
    /// changed words otherwise. Local and free.
    public static func versionCommand(executable: URL, paths: Paths, captured: [String: String]) -> SpawnSpec {
        SpawnSpec(executable: executable, arguments: ["--version"],
                  environment: environment(from: captured), workingDirectory: paths.workingDirectory)
    }

    /// The version `claude --version` printed — "2.1.323 (Claude Code)" — as
    /// its first word, when that word is a version (`EnginePause.isCLIVersion`).
    public static func version(fromVersionOutput output: Data) -> String? {
        let text = String(decoding: output.prefix(256), as: UTF8.self)
        guard let first = text.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).first else {
            return nil
        }
        let word = String(first)
        return EnginePause.isCLIVersion(word) ? word : nil
    }

    /// ENGINES §3.2: the captured login-shell environment, plus
    /// `CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC=1` (it removes a ~10 s delay
    /// before `result` and stops the auto-updater changing the binary under a
    /// running app), minus the two API-key variables — subscription auth is
    /// the only auth Glint uses, which is the product's promise.
    ///
    /// Minus, too, what would undo a hard rule from the shell (M8's act-mode
    /// threat-model review, S2's note on T5): `DEBUG` and every
    /// `CLAUDE_CODE_DEBUG_*` (a debug log on disk), every `OTEL_LOG_*`
    /// (request bodies, tool inputs and outputs, exported or written to a
    /// folder) and `CLAUDE_CODE_PLUGIN_DIRS` (plugins, as `--plugin-dir` loads
    /// them); and `CLAUDE_CODE_DISABLE_AUTO_MEMORY` pinned to 1, since `0`
    /// forces the CLI's own memory on, and `CLAUDE_CODE_SKIP_PROMPT_HISTORY`
    /// pinned to 1 (CR-17).
    public static func environment(from captured: [String: String]) -> [String: String] {
        var environment = captured
        environment.removeValue(forKey: "ANTHROPIC_API_KEY")
        environment.removeValue(forKey: "ANTHROPIC_AUTH_TOKEN")
        for name in environment.keys where strippedNames.contains(name)
            || strippedPrefixes.contains(where: { name.hasPrefix($0) })
        {
            environment.removeValue(forKey: name)
        }
        environment["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] = "1"
        environment["CLAUDE_CODE_DISABLE_AUTO_MEMORY"] = "1"
        // Prompt history's second switch beside `--no-session-persistence`
        // (CR-17): "skip writing prompt history and session transcripts"
        // (code.claude.com/docs/en/env-vars), as the act recipe pins it.
        environment["CLAUDE_CODE_SKIP_PROMPT_HISTORY"] = "1"
        return environment
    }

    /// Removed by name from every spawn's environment (`environment(from:)`).
    static let strippedNames: Set<String> = ["DEBUG", "CLAUDE_CODE_PLUGIN_DIRS"]
    /// Removed by prefix from every spawn's environment.
    static let strippedPrefixes = ["CLAUDE_CODE_DEBUG_", "OTEL_LOG_"]

    /// Its start-up stderr is kept in memory until the pre-flight's `init`
    /// arrives or a line of the user's is written — whichever is first — to
    /// tell a death on Glint's own flags from any other (`startupErrorWords`).
    public static func spawn(_ settings: Settings, executable: URL, paths: Paths,
                             captured: [String: String],
                             disabledPlugins: [String] = ClaudeBuiltInPlugins.measured,
                             disallowedTools: [String] = [], comforts: ClaudeComforts = []) -> SpawnSpec
    {
        SpawnSpec(executable: executable,
                  arguments: arguments(settings, paths: paths, disabledPlugins: disabledPlugins,
                                       disallowedTools: disallowedTools, comforts: comforts),
                  environment: environment(from: captured), workingDirectory: paths.workingDirectory,
                  keepsStartupError: true)
    }

    /// `claude auth status`, in the same environment and the same empty
    /// folder as the engine — so it reports on the sign-in the engine will use.
    public static func authStatus(executable: URL, paths: Paths, captured: [String: String]) -> SpawnSpec {
        SpawnSpec(executable: executable, arguments: ["auth", "status"],
                  environment: environment(from: captured), workingDirectory: paths.workingDirectory)
    }

    /// The two fixed slash commands — the only messages that deliberately
    /// begin with "/", and never built from user text (ENGINES §3.6, G8).
    public static let thinkingOff = "/config thinking=false"
    public static let clear = "/clear"

    /// How the CLI answered one of those commands, read off its `result`.
    enum CommandAnswer: Equatable {
        /// Answered by the CLI itself: no model turn, no quota. `/clear` is
        /// measured to answer this way (`local_command`, `num_turns: 0`,
        /// `duration_api_ms: 0`, ENGINES §4a L7, §5.1 Q11).
        case local
        /// Answered by the CLI itself, with an error — a command it no
        /// longer knows, or a setting it rejects.
        case refused
        /// It reached the model: a turn was spent on it.
        case modelTurn
        /// No `result` in time, or the process died on its own first.
        case unanswered
        /// Glint ended the process while the command waited — `shutdown()`,
        /// or an `init` that failed G1 — or never got to write it. Nothing
        /// was learnt about the command, so nothing is concluded from it: a
        /// setting is not dropped and a process is not replaced for it.
        case abandoned

        init(_ result: ResultEvent) {
            let reachedTheModel = result.localCommand == nil
                && ((result.numTurns ?? 0) > 0 || (result.durationAPIMilliseconds ?? 0) > 0)
            if reachedTheModel {
                self = .modelTurn
            } else {
                self = result.isError ? .refused : .local
            }
        }
    }

    /// Readies the folders: creates them, owner-only, and checks the working
    /// folder is still empty — a folder that is not is a refusal, not
    /// something to tidy, because Glint did not put anything there.
    public static func prepare(_ paths: Paths, systemPrompt: String) throws {
        let files = FileManager.default
        let ownerOnly: [FileAttributeKey: Any] = [.posixPermissions: 0o700]
        try files.createDirectory(at: paths.workingDirectory, withIntermediateDirectories: true, attributes: ownerOnly)
        try files.createDirectory(at: paths.systemPrompt.deletingLastPathComponent(),
                                  withIntermediateDirectories: true, attributes: ownerOnly)
        let contents = try files.contentsOfDirectory(atPath: paths.workingDirectory.path)
        guard contents.isEmpty else {
            throw EngineError(kind: .invariantFailed, message: """
            Claude's working folder is not empty (\(contents.count) items in \(paths.workingDirectory.path)); \
            it must stay empty so no project configuration is picked up.
            """)
        }
        try writeSystemPrompt(systemPrompt, to: paths)
    }

    /// Owner-only: the system prompt carries the user's voice (PLAN §3.5).
    public static func writeSystemPrompt(_ systemPrompt: String, to paths: Paths) throws {
        try Data(systemPrompt.utf8).write(to: paths.systemPrompt, options: [.atomic])
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: paths.systemPrompt.path)
    }
}

/// `claude auth status` → an `EngineStatus` (ENGINES §3.9). Reads the CLI's
/// own answer and nothing else: never a token, a keychain item or a file
/// (G3, PLAN §5).
///
/// Since lane A (CR-14): only `loggedIn` as the JSON boolean `false` is "not
/// signed in". An answer Glint cannot read — not JSON, no `loggedIn`, a value
/// of another type — is unknown (`.error`), never signed out: a Claude Code
/// that reshaped its answer must not lose the spark, and a turn still has its
/// own `init` checked before anything of the user's. Marked as such
/// (`EngineStatus.isUnreadableSignIn` [Core]), so the popover opens its
/// prompt for it rather than the Engine missing card (READ-3).
enum ClaudeAuthStatus {
    static func status(from output: Data, exitStatus: Int32) -> EngineStatus {
        guard let object = try? JSONSerialization.jsonObject(with: output) as? [String: Any],
              let value = object["loggedIn"] as? NSNumber, CFGetTypeID(value) == CFBooleanGetTypeID()
        else {
            // Never the CLI's text: Glint's sentence and the exit status.
            return .unreadableSignIn(exitStatus: exitStatus)
        }
        guard value.boolValue else { return .notSignedIn }
        return .ready(Account(email: object["email"] as? String, plan: object["subscriptionType"] as? String))
    }
}
