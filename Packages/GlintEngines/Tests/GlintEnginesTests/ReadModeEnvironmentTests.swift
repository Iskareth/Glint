//  ReadModeEnvironmentTests.swift — what Read mode's `claude` inherits, and
//  what it never does (M8's act-mode threat-model review, S2's note on T5).
//
//  The login-shell environment is inherited on purpose (ENGINES §3.2): it is
//  what keeps `CLAUDE_CONFIG_DIR`, proxies and custom CA settings working. The
//  review found four kinds of variable in it that undo hard rules instead:
//  `DEBUG` (the same as `--debug`: a log file on disk that can carry connector
//  ids and urls), `CLAUDE_CODE_DEBUG_*`, `OTEL_LOG_*` (whole request bodies, tool
//  inputs and outputs, exported or written to a folder), and
//  `CLAUDE_CODE_PLUGIN_DIRS` (plugins, the way `--plugin-dir` loads them). And
//  `CLAUDE_CODE_DISABLE_AUTO_MEMORY=0` forces the CLI's auto-memory on, so it is
//  pinned to 1. Each rule is held by its own expectation, so a mutation that
//  drops one fails here.

import Foundation
import Testing
@testable import GlintEngines

@Suite("Read mode's spawn environment")
struct ReadModeEnvironmentTests {
    /// What a user's login shell might hold: the variables kept on purpose,
    /// and one of each kind the review found.
    static let captured: [String: String] = [
        "PATH": "/usr/bin:/bin",
        "HOME": "/Users/tester",
        "CLAUDE_CONFIG_DIR": "/Users/tester/.claude-work",
        "HTTPS_PROXY": "http://proxy.invalid:3128",
        "NODE_EXTRA_CA_CERTS": "/Users/tester/ca.pem",
        "ANTHROPIC_API_KEY": "sk-not-a-real-key",
        "ANTHROPIC_AUTH_TOKEN": "not-a-real-token",
        "DEBUG": "1",
        "CLAUDE_CODE_DEBUG_LOGS_DIR": "/tmp/glint-debug",
        "CLAUDE_CODE_DEBUG_LOG_LEVEL": "verbose",
        "OTEL_LOG_RAW_API_BODIES": "file:/tmp/glint-bodies",
        "OTEL_LOG_TOOL_DETAILS": "1",
        "OTEL_LOG_TOOL_CONTENT": "1",
        "OTEL_LOG_USER_PROMPTS": "1",
        "CLAUDE_CODE_PLUGIN_DIRS": "/Users/tester/plugins",
        "CLAUDE_CODE_DISABLE_AUTO_MEMORY": "0",
    ]

    @Test func dropsDebugLogging() {
        let environment = ClaudeRecipe.environment(from: Self.captured)
        #expect(environment["DEBUG"] == nil)
    }

    @Test func dropsEveryClaudeCodeDebugVariable() {
        let environment = ClaudeRecipe.environment(from: Self.captured)
        #expect(environment.keys.filter { $0.hasPrefix("CLAUDE_CODE_DEBUG_") }.isEmpty)
    }

    @Test func dropsEveryTelemetryLogVariable() {
        let environment = ClaudeRecipe.environment(from: Self.captured)
        #expect(environment.keys.filter { $0.hasPrefix("OTEL_LOG_") }.isEmpty)
    }

    @Test func dropsPluginDirectories() {
        let environment = ClaudeRecipe.environment(from: Self.captured)
        #expect(environment["CLAUDE_CODE_PLUGIN_DIRS"] == nil)
    }

    /// Pinned, not merely removed: the CLI's own default is to keep memory on.
    @Test func pinsAutoMemoryOff() {
        #expect(ClaudeRecipe.environment(from: Self.captured)["CLAUDE_CODE_DISABLE_AUTO_MEMORY"] == "1")
        #expect(ClaudeRecipe.environment(from: ["PATH": "/bin"])["CLAUDE_CODE_DISABLE_AUTO_MEMORY"] == "1")
    }

    /// The point of inheriting the shell: everything else stays, the API keys
    /// still go, and the nonessential-traffic switch is still added.
    @Test func keepsWhatTheShellIsInheritedFor() {
        let environment = ClaudeRecipe.environment(from: Self.captured)
        #expect(environment["CLAUDE_CONFIG_DIR"] == "/Users/tester/.claude-work")
        #expect(environment["HTTPS_PROXY"] == "http://proxy.invalid:3128")
        #expect(environment["NODE_EXTRA_CA_CERTS"] == "/Users/tester/ca.pem")
        #expect(environment["PATH"] == "/usr/bin:/bin")
        #expect(environment["ANTHROPIC_API_KEY"] == nil)
        #expect(environment["ANTHROPIC_AUTH_TOKEN"] == nil)
        #expect(environment["CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC"] == "1")
        // Exactly the four kept, plus the three Glint sets — prompt history
        // off since lane A (CR-17): nothing else of the capture survives by
        // accident.
        #expect(Set(environment.keys) == [
            "PATH", "HOME", "CLAUDE_CONFIG_DIR", "HTTPS_PROXY", "NODE_EXTRA_CA_CERTS",
            "CLAUDE_CODE_DISABLE_NONESSENTIAL_TRAFFIC", "CLAUDE_CODE_DISABLE_AUTO_MEMORY",
            "CLAUDE_CODE_SKIP_PROMPT_HISTORY",
        ])
    }

    /// The prefixes are prefixes, not substrings: a variable that only
    /// contains one is the user's and is kept.
    @Test func matchesPrefixesOnly() {
        let environment = ClaudeRecipe.environment(from: ["MY_OTEL_LOG_DIR": "/x", "XDEBUG": "1", "PATH": "/bin"])
        #expect(environment["MY_OTEL_LOG_DIR"] == "/x")
        #expect(environment["XDEBUG"] == "1")
    }
}
