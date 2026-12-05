//  CodexLogReadTests.swift — what the engine logs for the owner's log read
//  (OWNER-CHECKS item 37; ENGINES §4.9 items 2, 6, 7 and 8).
//
//  That read is one `log show` after the signed-in ChatGPT turns of the
//  final pass, and it can settle only what the engine wrote down. The M4
//  review found it promised timings, settings, a `jsonrpc` count and the
//  removed-stage flags that nothing logged. These pin the values each line
//  is made of — schema words and counts, never a server's string in the
//  clear — and that every line item 37 names is one the engine writes, at a
//  level `log show` shows, so neither the item nor the code can drift from
//  the other unnoticed.
//
//  Reading the lines back from this process's own log (`OSLogStore`) was
//  tried and dropped: a single read took about 40 s inside the test runner.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

private let values = [
    "THREAD_ID": "thread-1", "TURN_ID": "turn-1", "CWD": "/tmp/glint-cwd",
    "MODEL": CodexWireFixtures.defaultModel, "CODEX_HOME": "/tmp/glint-home",
    "CONFIG_FILE": "/tmp/glint-home/config.toml", "LOGIN_ID": "l", "USER_CODE": "c",
]

@Suite("codex log read (OWNER-CHECKS item 37)", .timeLimit(.minutes(5)))
struct CodexLogReadTests {
    @Test("a thread's settings read as the schema's words: sandbox, network, policy, reviewer, mode")
    func settingsSummary() throws {
        func summary(_ line: String) throws -> String {
            let params = try #require(JSONValue(parsing: CodexWireFixtures.filled(line, values))?["params"])
            return CodexProtocol.settingsSummary(params["threadSettings"])
        }
        #expect(try summary(CodexTripwireTests.settings()) == "sandbox readOnly, network off, "
            + "approvalPolicy untrusted, approvalsReviewer user, collaborationMode default")
        #expect(try summary(CodexTripwireTests.settings(sandbox: #"{"type":"dangerFullAccess"}"#, policy: "never",
                                                        reviewer: "auto_review"))
            == "sandbox dangerFullAccess, network off, approvalPolicy never, approvalsReviewer auto_review, "
            + "collaborationMode default")
        // A granular policy, network on, a plan mode, and a reviewer that is
        // no schema word: a stand-in, never the server's string.
        let odd: JSONValue = [
            "sandboxPolicy": ["type": "readOnly", "networkAccess": true],
            "approvalPolicy": ["granular": ["rules": true, "mcp_elicitations": true, "sandbox_approval": true]],
            "approvalsReviewer": "someone at /Users/tester",
            "collaborationMode": ["mode": "plan", "settings": ["model": "m"]],
        ]
        #expect(CodexProtocol.settingsSummary(odd) == "sandbox readOnly, network on, approvalPolicy granular, "
            + "approvalsReviewer something it did not name, collaborationMode plan")
        #expect(CodexProtocol.settingsSummary(nil) == "sandbox absent, network off, approvalPolicy absent, "
            + "approvalsReviewer absent, collaborationMode absent")
    }

    @Test("the probe's features: the enabled ones by name, the nine at stage removed among them")
    func enabledFeatures() throws {
        let entries = try #require(CodexWireFixtures.result(for: "experimentalFeature/list", values)?["data"]?
            .arrayValue)
        let reported = CodexPreflight.enabledFeatures(entries)
        #expect(reported.removed == CodexRecipe.removedFeaturesKnownEnabled.sorted())
        #expect(Set(reported.enabled) == CodexRecipe.allowedEnabledFeatures
            .union(CodexRecipe.removedFeaturesKnownEnabled).union([CodexRecipe.shellGatedFeature]))
        #expect(reported.enabled == reported.enabled.sorted())
        // A name that is no schema word is not repeated.
        let odd = CodexPreflight.enabledFeatures([["name": "a name with spaces", "enabled": true, "stage": "removed"]])
        #expect(odd.enabled == ["something it did not name"])
        #expect(odd.removed == ["something it did not name"])
    }

    @Test("a turn's census names a notification by its method, and an item by its type")
    func censusKeys() {
        #expect(CodexProtocol.censusKey("item/agentMessage/delta", params: ["delta": "the user's words"])
            == "item/agentMessage/delta")
        #expect(CodexProtocol.censusKey("item/started", params: ["item": ["type": "agentMessage"]])
            == "item/started(agentMessage)")
        #expect(CodexProtocol.censusKey("item/completed", params: [:]) == "item/completed(untyped)")
        #expect(CodexProtocol.censusKey("item/started", params: ["item": ["type": "rm -rf ~"]])
            == "item/started(something it did not name)")
        #expect(CodexProtocol.censusKey("a method, with spaces", params: [:]) == "something it did not name")
    }

    /// How a written turn ends: on its own, by an interrupt the server
    /// answers, by the interrupt ladder's last rung when it does not, or by
    /// its process's death.
    enum TurnEnding: String, CaseIterable, CustomTestStringConvertible {
        case completed, interruptAnswered, ladderGaveUp, processDied
        var testDescription: String { rawValue }
    }

    /// Item 37 reads `receiptTimeout` from the end line of an interrupted
    /// turn, and the bound being too short is exactly the case the shared
    /// core ends: the ladder's last rung, which wrote no end line, and a
    /// process's death, which wrote none either (the third M4 review). Every
    /// way a written turn ends goes through the core's `finishTurn`, which
    /// now hands the turn to the engine first (`turnEnding`). The pid is the
    /// turn's own: by the time a dead process's turn ends, its connection
    /// has gone.
    @Test("every written turn's end is logged once, naming its process — however it ends",
          .timeLimit(.minutes(5)), arguments: TurnEnding.allCases)
    func everyTurnEndIsLogged(_ ending: TurnEnding) async throws {
        var behaviour = CodexBehaviour.standard
        switch ending {
        case .completed: break
        case .interruptAnswered: behaviour.turn = .hold(lines: 6)
        case .ladderGaveUp:
            behaviour.turn = .hold(lines: 6)
            behaviour.interruptCompletes = false
        case .processDied: behaviour.turn = .dieMidTurn(lines: 6)
        }
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let stream = await engine.start(CodexTestbed.request())
        let consumer = Task { await ClaudeTestbed.collect(stream) }
        let process = try #require(await host.first())
        if ending == .interruptAnswered || ending == .ladderGaveUp {
            #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.written.contains { $0.contains("\"turn/start\"") } })
            #expect(await ClaudeTestbed.until(CodexTestbed.wait) { await engine.liveTurnID != nil && process.isRunning })
            await engine.interrupt()
        }
        let events = await consumer.value
        #expect(await engine.loggedTurnEnds == 1, "one end line for the one turn")
        let logged = try #require(await engine.lastLoggedTurnEnd, "no end line was written")
        #expect(logged.pid == "\(process.processIdentifier)", "the turn's own process, not \"?\"")
        #expect(logged.timings.first?.hasSuffix("ms after it was written") == true)
        let interrupted = logged.timings.contains { $0.hasSuffix("ms after turn/interrupt was sent") }
        switch ending {
        case .completed:
            #expect(events.last?.isDone == true)
            #expect(logged.ending == "done")
            #expect(!interrupted)
        case .interruptAnswered:
            #expect(events.last?.isDone == true)
            #expect(logged.ending == "done")
            #expect(interrupted)
            #expect(process.isRunning)
        case .ladderGaveUp:
            #expect(events.last?.isDone == true)
            #expect(logged.ending == "done")
            #expect(interrupted, "the time after turn/interrupt is item 37's reading of receiptTimeout")
            #expect(await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning })
        case .processDied:
            #expect(events.last?.errorKind == .processDied)
            #expect(logged.ending == "an error (processDied)")
            #expect(!interrupted)
        }
        await engine.shutdown()
        await conforms(host)
    }

    /// Item 37 names each line it reads as the line reads in the log, every
    /// value as "…"; each must be a log call in the engine's sources — the
    /// Codex engine's, or the shared core's — at notice or error, which
    /// `log show` shows without `--info`. A line the item names that nothing
    /// writes, or a log call removed that the item reads, fails here.
    @Test("every line OWNER-CHECKS item 37 reads is one the engine writes, at a level log show shows",
          .enabled(if: LocalCaptures.hasOwnerChecks, "a private working file, not in the public repository"))
    func item37NamesLinesTheEngineWrites() throws {
        let checks = try String(contentsOf: LocalCaptures.repositoryRoot.appending(path: "docs/OWNER-CHECKS.md"),
                                encoding: .utf8)
        let item = try #require(Self.item(37, in: checks), "OWNER-CHECKS has no item 37")
        let named = Self.backticked(in: item).filter { $0.contains("…") }
        #expect(named.count >= 12, "item 37 names \(named.count) log lines")

        var written: Set<String> = []
        for folder in ["Codex", "Core"] {
            let url = LocalCaptures.repositoryRoot.appending(path: "Packages/GlintEngines/Sources/GlintEngines")
                .appending(path: folder)
            for name in try FileManager.default.contentsOfDirectory(atPath: url.path) where name.hasSuffix(".swift") {
                let text = try String(contentsOf: url.appending(path: name), encoding: .utf8)
                for call in CodexSources.logCalls(in: text) where Self.isShownWithoutInfo(call) {
                    written.insert(Self.template(of: call))
                }
            }
        }
        for line in named {
            #expect(written.contains(line), "item 37 reads \"\(line)\", which no notice or error writes")
        }
    }

    @Test("a log call reads as its template: the literal joined, every value as …")
    func templates() {
        let call = "EngineLog.codex.notice(\"\"\"\n        turn/start for turn \\(turnID, privacy: .public) on pid \\\n"
            + "        \\(pid(of: x), privacy: .public): \\(a ? \"b\" : \"c\", privacy: .public) ms\n        \"\"\")"
        #expect(Self.template(of: call) == "turn/start for turn … on pid …: … ms")
        #expect(Self.template(of: #"log.notice("tearing down the warm \(self.processName, privacy: .public) now")"#)
            == "tearing down the warm … now")
        #expect(Self.isShownWithoutInfo("EngineLog.codex.notice(\"x\")"))
        #expect(Self.isShownWithoutInfo("log.error(\"x\")"))
        #expect(!Self.isShownWithoutInfo("EngineLog.codex.info(\"x\")"))
    }

    // MARK: - Reading the item and the sources

    /// Item `number` of OWNER-CHECKS: from its number to the next item's,
    /// or to the decisions that follow the last live check.
    static func item(_ number: Int, in text: String) -> String? {
        guard let start = text.range(of: "\n\(number). ") else { return nil }
        let rest = text[start.upperBound...]
        let end = [rest.range(of: "\n\(number + 1). "), rest.range(of: "\n**Decisions")]
            .compactMap { $0?.lowerBound }.min() ?? rest.endIndex
        return String(rest[..<end])
    }

    /// The `code spans` in `text`, with any line break inside one read as a
    /// space — Markdown's own reading.
    static func backticked(in text: String) -> [String] {
        let parts = text.components(separatedBy: "`")
        return stride(from: 1, to: parts.count, by: 2).map {
            parts[$0].split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
    }

    static func isShownWithoutInfo(_ call: String) -> Bool {
        call.contains(".notice(") || call.contains(".error(") || call.contains(".fault(")
    }

    /// What a log call's message reads as, every interpolation as "…": the
    /// literal's lines joined as Swift joins them — a line that ends in a
    /// backslash runs on into the next — with the indentation dropped.
    static func template(of call: String) -> String {
        guard let open = call.firstIndex(of: "(") else { return "" }
        var literal = String(call[call.index(after: open)...].dropLast())
            .trimmingCharacters(in: .whitespacesAndNewlines)
        for quote in ["\"\"\"", "\""] where literal.hasPrefix(quote) && literal.hasSuffix(quote) {
            literal = String(literal.dropFirst(quote.count).dropLast(quote.count))
            break
        }
        var joined = ""
        var runsOn = true
        for raw in literal.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty { continue }
            if !runsOn { joined += "\n" }
            runsOn = line.hasSuffix("\\")
            joined += runsOn ? String(line.dropLast()) : line
        }
        var template = ""
        var rest = Substring(joined)
        while let open = rest.range(of: "\\(") {
            template += rest[..<open.lowerBound]
            var depth = 1
            var index = open.upperBound
            while index < rest.endIndex, depth > 0 {
                if rest[index] == "(" { depth += 1 }
                if rest[index] == ")" { depth -= 1 }
                index = rest.index(after: index)
            }
            template += "…"
            rest = rest[index...]
        }
        return (template + rest).trimmingCharacters(in: .whitespaces)
    }
}
