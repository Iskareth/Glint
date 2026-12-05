//  ActLoggingTests.swift — nothing of an act's values reaches the log in the
//  clear (CLAUDE.md; THREAT-MODEL T26).
//
//  A source scan, as `CodexRedactionTests` is: every interpolation the act
//  files log with `privacy: .public` is one of a short list of counts, kinds
//  and pids. A value, a field, an input, a reply, a server's or a tool's name
//  — anything else — would have to be added here on purpose.

import Foundation
import Testing

@Suite("Act mode's log")
struct ActLoggingTests {
    static let files = [
        "Act/ActConversation.swift", "Act/ActInvariant.swift", "Act/ActMessage.swift", "Act/ActRules.swift",
        "Act/ActRules+Conversation.swift", "Act/ActSession.swift", "Act/ActTarget.swift",
        "Act/ReadModeProfileGuard.swift", "Claude/ActRecipe.swift", "Claude/ClaudeActSession.swift",
        "Claude/ClaudeActSession+Conversation.swift", "Fake/FakeActSession.swift",
        // Lane A part 2 (2026-11-27): act mode on a Claude Code it has not seen.
        "Act/ActStopWords.swift", "Claude/ClaudeActLearn.swift",
    ]

    /// What may be logged in the clear: kinds, counts, pids, timings, the CLI
    /// version, and the names — never the values — of inherited variables.
    /// `whose` is one of two fixed phrases; `word.label` a conversation end's
    /// kind and its refusal's or violation's. The built-in plugins' sources
    /// (ENGINES §4f) are the CLI's own `<name>@builtin` words, each one passed
    /// `ClaudeBuiltInPlugins.isBuiltInSource` before it is logged.
    static let allowed: Set<String> = [
        "refusal.label", "violation.label", "reason", "String(describing: purpose.kind)",
        "String(describing: event.kind)", "running.processIdentifier", "process.running.processIdentifier",
        #"event.cliVersion ?? "?""#, "event.servers.count", "event.tools.count",
        "EngineLog.milliseconds(since: process.spawnedAt)", #"names.isEmpty ? "none" : names.joined(separator: ",")"#,
        "scope.servers.count", "scope.allowed.count", "scope.asked.count", "whose", "word.label",
        "disabled.count", "builtIns.version", "builtIns.sources.count", #"builtIns.sources.joined(separator: ",")"#,
        // Lane A part 2: the version an init named; Glint's own capability
        // words and accepted built-ins; built-in tools' names, each passing
        // `ClaudeActLearn.isRememberedTool` (letters and digits, the CLI's
        // own) before it is joined; counts and switches.
        "shownVersion", "missingCapabilities", "acceptedBuiltIns", "warnings.modelUnread",
        "warnings.unknownStatuses", "removing.version", "removedNames", "refused.count", "builtInNames",
        "joined.count",
        // Lane A's fix round: how many built-ins were listed with no source
        // (CR-4) — a count.
        "builtIns.fromName",
    ]

    @Test func noActValueLoggedPublic() throws {
        let sources = LocalCaptures.repositoryRoot.appending(path: "Packages/GlintEngines/Sources/GlintEngines")
        var publicInterpolations = 0
        for file in Self.files {
            let text = try String(contentsOf: sources.appending(path: file), encoding: .utf8)
            let pattern = /\\\(([^\n]*?), privacy: \.public\)/
            for match in text.matches(of: pattern) {
                publicInterpolations += 1
                let expression = String(match.output.1)
                #expect(Self.allowed.contains(expression), "\(file) logs `\(expression)` in the clear")
            }
            // Every interpolation in a log line says its privacy.
            for line in text.split(separator: "\n") where line.contains("EngineLog.act.") || line.contains("\\(") {
                guard line.contains("EngineLog.act.") else { continue }
                if line.contains("\\(") {
                    #expect(line.contains("privacy:"), "\(file): a log interpolation with no privacy: \(line)")
                }
            }
        }
        #expect(publicInterpolations >= 8, "only \(publicInterpolations) found — the scan is not seeing the log calls")
    }
}
