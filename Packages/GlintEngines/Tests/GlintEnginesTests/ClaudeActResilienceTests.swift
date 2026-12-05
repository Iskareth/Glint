//  ClaudeActResilienceTests.swift — acting with Claude on a Claude Code Glint
//  has not seen (lane A part 2; the resilience design's CA-1 to CA-15 and the
//  owner's R8, docs/handoff/research/2026-11-26-cli-resilience/).
//
//  The rules as values first, then the act session on a scripted `claude` in
//  memory whose every `init` a test edits: what is reported and goes on, what
//  is switched off and remembered per version, and what refuses — in which
//  words.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

/// A scripted act-recipe `claude`: every `init` is the act fixture's, edited
/// by `edit` — given the spawn's index from 0, its argv and the `init`'s JSON
/// — and the act message is answered with that `init` and `answer`.
final class DriftingActHost: ProcessHost, @unchecked Sendable {
    typealias Edit = @Sendable (_ spawn: Int, _ arguments: [String], _ object: inout [String: Any]) -> Void

    struct Script: Sendable {
        var edit: Edit = { _, _, _ in }
        /// What answers `/clear` after the reset and the `init`: the measured
        /// local result.
        var clearResult: [String] = [ActWireFixtures.clearAnswer[1]]
        var answer: [String] = ActWireFixtures.toolUse + ActWireFixtures.permissionRequest
        var afterAllow: [String] = ActWireFixtures.toolResult + ActWireFixtures.maxTurnsResult
    }

    private let lock = NSLock()
    private var made: [FakeClaudeProcess] = []
    private var specs: [SpawnSpec] = []
    let script: Script

    init(_ script: Script = Script()) { self.script = script }

    var processes: [FakeClaudeProcess] { lock.withLock { made } }
    var launches: [SpawnSpec] { lock.withLock { specs } }

    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        let process = FakeClaudeProcess()
        let index = lock.withLock { () -> Int in
            made.append(process)
            specs.append(spec)
            return made.count - 1
        }
        let cwd = spec.workingDirectory.resolvingSymlinksInPath().path
        let mode = spec.arguments.drop { $0 != "--permission-mode" }.dropFirst().first ?? "default"
        let arguments = spec.arguments
        let script = script
        let base = ActWireFixtures.actInit[0].replacingOccurrences(of: ActWireFixtures.cwdPlaceholder, with: cwd)
            .replacingOccurrences(of: #""permissionMode":"default""#, with: #""permissionMode":"\#(mode)""#)
        let initLine = ActChat.edited(base) { script.edit(index, arguments, &$0) }
        process.onWrite = { process, written in
            switch written {
            case let .user(text) where text == ClaudeRecipe.clear:
                process.answer([ActWireFixtures.clearAnswer[0], initLine] + script.clearResult)
            case .user:
                process.answer([initLine] + script.answer)
            case let .other(line):
                guard let answer = JSONValue(parsing: line)?["response"]?["response"] else { return }
                if answer["behavior"] == "allow" {
                    process.answer(script.afterAllow)
                } else if answer["behavior"] == "deny" {
                    process.answer(ActWireFixtures.denied)
                    process.exit(1)
                }
            default:
                break
            }
        }
        return process
    }

    /// The names a spawn's `--disallowedTools` carries.
    static func disallowed(in arguments: [String]) -> Set<String> {
        ChatHost.disallowed(in: arguments)
    }

    /// The servers a spawn's settings file denies by name.
    static func denied(in arguments: [String]) -> Set<String> {
        guard let index = arguments.firstIndex(of: "--settings"), index + 1 < arguments.count,
              let text = try? String(contentsOf: URL(fileURLWithPath: arguments[index + 1]), encoding: .utf8),
              let settings = JSONValue(parsing: text)
        else { return [] }
        return Set((settings["deniedMcpServers"]?.arrayValue ?? []).compactMap { $0["serverName"]?.stringValue })
    }

    /// An edit that lists `tool` — unless the spawn disallowed it and the CLI
    /// honours that (`removable`).
    static func listing(_ tool: String, removable: Bool) -> Edit {
        { _, arguments, object in
            guard !(removable && disallowed(in: arguments).contains(tool)) else { return }
            object["tools"] = (object["tools"] as? [String] ?? []) + [tool]
        }
    }
}

enum ActResilienceTestbed {
    /// A session on `host` with `store`, every timer short, this Mac's own
    /// managed policy never asked, its act folders the test's own.
    static func session(_ host: any ProcessHost, store: any ClaudeActLearnStore = InMemoryClaudeActLearnStore())
        -> ClaudeActSession
    {
        var configuration = ClaudeActSession.Configuration(commandTimeout: .seconds(5),
                                                           connectorPolls: [.milliseconds(50)],
                                                           wildcardPolls: [.milliseconds(50)],
                                                           beforeCommit: .seconds(60), quitGrace: .milliseconds(100),
                                                           temporaryDirectory: ActSessionTestbed.temporary(),
                                                           actLearned: store)
        configuration.managedPolicyPresent = { false }
        return ClaudeActSession(
            host: host,
            locator: CLILocator(fileProbe: CLILocator.FileProbe { $0.hasSuffix("/.local/bin/claude") }),
            shell: LoginShell(host: FakeShellHost()),
            configuration: configuration
        )
    }

    /// One act to its Ready, or to its end.
    static func act(_ session: ClaudeActSession) async -> [ActEvent] {
        await ActSessionTestbed.until(await session.start(ActProcessTestbed.request), ActSessionTestbed.isReady)
    }

    static func ready(_ events: [ActEvent]) -> Bool {
        events.contains(where: ActSessionTestbed.isReady)
    }

    /// The act fixture's `tool_use` line, for the built-in `EndConversation`.
    static let endConversationCall = ActChat.edited(ActWireFixtures.toolUse[0]) { object in
        var message = object["message"] as? [String: Any] ?? [:]
        message["content"] = [["type": "tool_use", "id": "toolu_glint_end_1", "name": "EndConversation", "input": [:]]]
        message["id"] = "msg_glint_end_1"
        object["message"] = message
        object.removeValue(forKey: "tool_use_meta")
    }

    /// What its result could be: a success, as the CLI writes any.
    static let endConversationResult = ActChat.edited(ActWireFixtures.toolResult[0]) { object in
        object["message"] = ["role": "user", "content": [
            ["tool_use_id": "toolu_glint_end_1", "type": "tool_result", "content": [["type": "text", "text": "Ended."]]],
        ]]
        object["tool_use_result"] = [["type": "text", "text": "Ended."]]
    }
}

// MARK: - The rules, as values

@Suite("Acting with Claude on an unseen Claude Code: the rules")
struct ClaudeActResilienceRuleTests {
    // MARK: R8, the words

    /// A setup refusal keeps its own words only on the version an act last
    /// completed on, or with no such history on one this build was verified
    /// on; on any other it is Claude Code having changed. Other refusals and
    /// an unknown version keep theirs. Mutation: drop a case from
    /// `isSetupRefusal`, or ignore `lastCompleted` — red.
    @Test func setupRefusalsAreWordedByTheVersion() {
        let setups: [ActRefusal] = [.unexpectedSetup("permission mode"), .modeChanged, .invariant("cwd"),
                                    .unexpectedRequest("hook_callback"), .notAnAccountConnector(server: "s")]
        for refusal in setups {
            #expect(ActStopWords.isSetupRefusal(refusal), "\(refusal.label)")
            #expect(ActStopWords.worded(refusal, version: "2.1.278", lastCompleted: nil) == refusal, "verified")
            #expect(ActStopWords.worded(refusal, version: "2.1.999", lastCompleted: "2.1.999") == refusal, "completed")
            let changed = ActStopWords.worded(refusal, version: "2.1.999", lastCompleted: nil)
            #expect(changed == .cliShape(ActStopWords.changedPrefix + refusal.label), "\(refusal.label)")
            #expect(changed.isCLIChange)
            #expect(ActStopWords.worded(refusal, version: "2.1.278", lastCompleted: "2.1.999").isCLIChange,
                    "a verified version that is not the last completed")
            #expect(ActStopWords.worded(refusal, version: nil, lastCompleted: "2.1.278") == refusal, "no version")
        }
        let others: [ActRefusal] = [.busy, .couldNotStart("x"), .connectorNotReady(server: "s"),
                                    .reconnect(server: "s", status: "needs-auth"), .collision(server: "s"),
                                    .toolMissing(tool: "t"), .protocolDrift("p"), .stalled, .wrongCall("w"), .deviation,
                                    .parallelCalls, .noCall, .cancelled, .withdrawn, .processDied, .inputRejected("i"),
                                    .cliShape("c"), .cliChanged, .connectorStatus(server: "s", status: nil)]
        for refusal in others {
            #expect(!ActStopWords.isSetupRefusal(refusal), "\(refusal.label)")
            #expect(ActStopWords.worded(refusal, version: "2.1.999", lastCompleted: nil) == refusal, "\(refusal.label)")
        }
    }

    // MARK: CA-13, what "did not run" is read from

    /// A `non_execution_kind` Glint has not measured never says "did not
    /// run", whatever the text says: it may have happened. Measured kinds and
    /// none read as before. Mutation: drop the unknown-kind guard from any
    /// one of the four readers — red.
    @Test func anUnmeasuredNonExecutionKindMayHaveHappened() {
        let denial = ActRules.measuredDenialText
        func result(_ text: String?, kind: String?) -> ToolResult {
            ToolResult(toolUseID: "t1", isError: true, text: text, nonExecutionKind: kind)
        }
        #expect(ActRules.knownNonExecutionKinds == ["user-rejected", "permission-rule"])
        #expect(!ActRules.nonExecutionKindIsUnknown(result(denial, kind: nil)))
        #expect(!ActRules.nonExecutionKindIsUnknown(result(denial, kind: "user-rejected")))
        #expect(ActRules.nonExecutionKindIsUnknown(result(denial, kind: "user-rejected-v2")))
        // The measured denial.
        #expect(ActRules.isMeasuredDenial(result(denial, kind: nil)))
        #expect(ActRules.isMeasuredDenial(result("other words", kind: "user-rejected")))
        #expect(!ActRules.isMeasuredDenial(result(denial, kind: "hook-denied")))
        // A deny of Glint's, confirmed.
        #expect(ActRules.isConfirmedDenial(result("Glint said no", kind: nil), message: "Glint said no"))
        #expect(!ActRules.isConfirmedDenial(result("Glint said no", kind: "new-kind"), message: "Glint said no"))
        #expect(ActRules.isConfirmedDenial(result("x", kind: "permission-rule"), message: "Glint said no"))
        // Learn's denial: its text alone until a kind is measured.
        let learn = ActRules.dontAskDenial(for: ActWireFixtures.toolName)
        #expect(ActRules.isLearnDenial(result(learn, kind: nil), tool: ActWireFixtures.toolName))
        #expect(ActRules.isLearnDenial(result(learn, kind: "permission-rule"), tool: ActWireFixtures.toolName))
        #expect(!ActRules.isLearnDenial(result(learn, kind: "dont-ask"), tool: ActWireFixtures.toolName))
        #expect(!ActRules.isLearnDenial(result("x", kind: "permission-rule"), tool: ActWireFixtures.toolName))
        // No such tool: its text, and no meta, until a kind is measured.
        let noSuch = ActRules.noSuchToolPrefix + "mcp__x__y" + ActRules.noSuchToolSuffix
        #expect(ActRules.isNoSuchTool(result(noSuch, kind: nil), name: "mcp__x__y"))
        #expect(!ActRules.isNoSuchTool(result(noSuch, kind: "no-such-tool"), name: "mcp__x__y"))
        #expect(ActRules.measuredNoSuchToolKind == nil && ActRules.measuredLearnDenialKind == nil)
        // A bound act's last word on a result for a call Glint never allowed.
        #expect(ActRules.lastWord(on: [result(denial, kind: nil)], allowed: nil) == .refused(.withdrawn))
        #expect(ActRules.lastWord(on: [result(denial, kind: "user-rejected-v2")], allowed: nil)
            == .mayHaveHappened(.unknownNonExecutionKind))
        #expect(ActRules.lastWord(on: [ToolResult(toolUseID: "t1", isError: nil, text: "ok")], allowed: nil)
            == .mayHaveHappened(.resultWithoutAllow))
        #expect(ActViolation.unknownNonExecutionKind.label == "unknownNonExecutionKind")
    }

    /// The ledger names the same: a call Glint denied, asked about or never
    /// loaded, come back with a kind Glint has not measured.
    @Test func theLedgerNamesAnUnmeasuredKind() throws {
        var ledger = CallLedger(scope: ActChat.scope())
        let call = ToolUse(id: "t1", name: ActChat.saveIssue, input: ["title": "x"])
        _ = ledger.saw(AssistantMessage(model: "claude-sonnet-5", text: "", toolUses: [call]))
        ledger.denied(toolUseID: "t1", requestID: "r1", message: ActRules.declineMessage)
        #expect(ledger.result(ToolResult(toolUseID: "t1", isError: true, text: ActRules.declineMessage,
                                         nonExecutionKind: "declined-v2")) == .end(.unknownNonExecutionKind))
        var asked = CallLedger(scope: ActChat.scope())
        _ = asked.saw(AssistantMessage(model: "claude-sonnet-5", text: "", toolUses: [call]))
        #expect(asked.result(ToolResult(toolUseID: "t1", isError: true, text: ActRules.measuredDenialText,
                                        nonExecutionKind: "x")) == .end(.unknownNonExecutionKind))
        var unasked = CallLedger(scope: ActChat.scope())
        _ = unasked.saw(AssistantMessage(model: "claude-sonnet-5", text: "", toolUses: [call]))
        #expect(unasked.result(ToolResult(toolUseID: "t1", isError: nil, text: "ran")) == .end(.resultWithoutAllow))
    }

    // MARK: CA-9, EndConversation's call

    /// A call of `EndConversation` reaches no connector and needs no one's
    /// approval: neither it nor its result says anything about an act — not a
    /// call out, not a result without an allow, not learn's example call.
    /// Mutation: drop the accepted check from any one watch — red.
    @Test func endConversationsCallSaysNothingAboutTheAct() {
        let end = ToolUse(id: "e1", name: "EndConversation", input: [:])
        let message = AssistantMessage(model: "claude-haiku-4-5", text: "", toolUses: [end])
        let ran = ToolResult(toolUseID: "e1", isError: nil, text: "Ended.")
        // The bound act's watch.
        var calls = ActRules.CallWatch()
        calls.saw(message)
        #expect(!calls.hasACallOut)
        #expect(calls.judged([ran]).isEmpty)
        #expect(ActRules.lastWord(after: .refused(.noCall), calls: calls, late: [.user(UserLine(toolResults: [ran]))])
            == .refused(.noCall))
        // A name that is not exactly it is a call out.
        var other = ActRules.CallWatch()
        other.saw(AssistantMessage(model: nil, text: "", toolUses: [ToolUse(id: "e2", name: "EndConversations", input: nil)]))
        #expect(other.hasACallOut)
        // Learn's watch.
        var learn = ActRules.LearnWatch(tool: ActWireFixtures.toolName)
        learn.saw(message)
        #expect(!learn.sawACall)
        #expect(learn.saw([ran]) == .wait)
        // A conversation's ledger.
        var ledger = CallLedger(scope: ActChat.scope())
        #expect(ledger.saw(message).isEmpty)
        #expect(!ledger.hasUnaskedCallOut)
        #expect(ledger.result(ran) == .accepted(toolUseID: "e1"))
        #expect(ledger.atTurnEnd() == .ok(withdrawn: []))
    }

    // MARK: CA-5, CA-6 in discovery

    /// Discovery refuses a listing whose source word or tool prefix Glint no
    /// longer reads (CA-5), so the popover never says "isn't connected" of a
    /// connector that is; a user's own servers alone, of another source, are
    /// listed as before.
    @Test func discoveryRefusesAChangedSourceOrPrefix() throws {
        let discovery = ActInitTests.expectation(.discovery)
        func verdict(_ edit: @escaping (inout [String: Any]) -> Void) throws -> ActInvariant.Verdict {
            let line = ActChat.edited(ActWireFixtures.discoveryInit[0], edit)
            let event = try #require(parseAll([line]).inits.first)
            return ActInvariant.check(event, ActInvariant.Expectation(purpose: .discovery,
                                                                       workingDirectory: event.cwd ?? "",
                                                                       model: discovery.model))
        }
        #expect(try verdict { _ in } == .pass)
        #expect(try verdict { object in
            object["mcp_servers"] = (object["mcp_servers"] as? [[String: Any]] ?? []).map { entry in
                var entry = entry
                entry["source"] = "claude.ai"
                return entry
            }
        } == .refuse(.cliShape(ActInvariant.sourceChanged)))
        #expect(try verdict { object in
            object["mcp_servers"] = (object["mcp_servers"] as? [[String: Any]] ?? []).map { entry in
                var entry = entry
                entry.removeValue(forKey: "source")
                return entry
            }
        } == .refuse(.cliShape(ActInvariant.sourceChanged)))
        #expect(try verdict { object in
            object["tools"] = (object["tools"] as? [String] ?? []).map { $0.replacingOccurrences(of: "claude_ai_", with: "claudeai-") }
        } == .refuse(.cliShape(ActInvariant.prefixChanged)))
        // No entry says any source, and none is named as an account
        // connector: the word is gone, not changed.
        #expect(try verdict { object in
            object["mcp_servers"] = [["name": "Linear", "status": "connected"]]
            object["tools"] = ["mcp__Linear__save_issue"]
        } == .refuse(.cliShape(ActInvariant.sourceChanged)))
        // A user's own remote servers alone: listed, nothing offered.
        #expect(try verdict { object in
            object["mcp_servers"] = [["name": "my-remote", "status": "connected", "source": "user"]]
            object["tools"] = ["mcp__my-remote__search", "EndConversation"]
        } == .pass)
        // One server's tools under a prefix Glint does not read, beside others it does: no change.
        #expect(try verdict { object in
            object["tools"] = (object["tools"] as? [String] ?? []) + ["mcp__claude_ai_Gone__x"]
        } == .pass)
    }

    /// Discovery waits on a status word it does not know as on `pending`.
    @Test func anUnknownStatusIsNotSettled() {
        func event(_ statuses: [String?]) -> InitEvent {
            InitEvent(sessionID: nil, model: nil, cliVersion: "2.1.278", apiKeySource: "none", tools: [],
                      mcpServers: statuses.indices.map { "claude.ai S\($0)" }, plugins: [], capabilities: [],
                      servers: statuses.enumerated().map { MCPServerEntry(name: "claude.ai S\($0.offset)",
                                                                          status: $0.element, source: "claudeai") })
        }
        #expect(ClaudeActSession.settled(event(["connected", "needs-auth", "failed", "disabled"])))
        #expect(!ClaudeActSession.settled(event(["connected", "pending"])))
        #expect(!ClaudeActSession.settled(event(["connected", "warming"])))
        #expect(!ClaudeActSession.settled(event(["connected", nil])))
    }

    // MARK: CA-8, the store

    /// What act mode keeps per version is read back through the same rules:
    /// a forged value can only ever make an act switch a built-in off or
    /// refuse sooner, and `EndConversation` is never kept to switch off.
    @Test func theStoreKeepsOnlyWhatTheRulesTake() {
        let forged = ClaudeActLearned(tools: ["ListMcpResourcesTool", "EndConversation", "--x", "mcp__*", "Bash(rm:*)",
                                              "mcp__claude_ai_Linear__save_issue"],
                                      unremovable: ["ListMcpResourcesTool", "mcp__claude_ai_Linear__save_issue",
                                                    "claude.ai Asana", "line\nbreak", "", "mcp__*",
                                                    String(repeating: "s", count: 257)])
            .validated()
        #expect(forged.tools == ["ListMcpResourcesTool"])
        #expect(forged.unremovable == ["ListMcpResourcesTool", "claude.ai Asana", "mcp__claude_ai_Linear__save_issue",
                                       "mcp__*"].sorted())
        let store = InMemoryClaudeActLearnStore()
        store.record(ClaudeActLearned(tools: ["ListMcpResourcesTool"]), forCLIVersion: "2.1.400")
        store.record(ClaudeActLearned(tools: ["ReadMcpResourceTool"], marks: .clearNotLocal), forCLIVersion: "2.1.401")
        store.record(ClaudeActLearned(tools: ["Nope"]), forCLIVersion: "../x")
        #expect(store.allLearnedTools() == ["ListMcpResourcesTool", "ReadMcpResourceTool"])
        #expect(store.learned(forCLIVersion: "2.1.401").marks == .clearNotLocal)
        #expect(store.learned(forCLIVersion: "2.1.400").marks == [])
        store.recordCompleted(cliVersion: "not a version!")
        #expect(store.lastCompleted() == nil)
        store.recordCompleted(cliVersion: "2.1.401")
        #expect(store.lastCompleted() == "2.1.401")
    }

    /// The App's store, across launches: `engines.claude.actLearned`, every
    /// value read back strictly; the suite is the test's own and removed.
    @Test func theUserDefaultsStoreOutlivesALaunch() throws {
        try withScratchDefaults("claudeActLearnStore") { defaults in
            let first = UserDefaultsClaudeActLearnStore(defaults: defaults)
            first.record(ClaudeActLearned(tools: ["ListMcpResourcesTool"], unremovable: ["claude.ai Asana"],
                                          marks: .clearNotLocal), forCLIVersion: "2.1.400")
            first.recordCompleted(cliVersion: "2.1.400")
            first.record(ClaudeActLearned(tools: ["ReadMcpResourceTool"]), forCLIVersion: "2.1.400")
            let again = UserDefaultsClaudeActLearnStore(defaults: defaults)
            #expect(again.learned(forCLIVersion: "2.1.400")
                == ClaudeActLearned(tools: ["ListMcpResourcesTool", "ReadMcpResourceTool"],
                                    unremovable: ["claude.ai Asana"], marks: .clearNotLocal))
            #expect(again.lastCompleted() == "2.1.400")
            let raw = try #require(defaults.dictionary(forKey: GlintPreferenceKey.claudeActLearned.rawValue))
            #expect(Set(raw.keys) == ["versions", "lastCompleted"])
            // Forged by hand: dropped, never trusted.
            let entry: [String: Any] = ["tools": ["--dangerously-skip-permissions", "EndConversation", "Grep"],
                                        "unremovable": ["a\u{0}b"], "marks": ["clearNotLocal", "lifted"]]
            let versions: [String: Any] = ["2.1.500": entry, "bad version": ["tools": ["Grep"]]]
            let plist: [String: Any] = ["versions": versions, "lastCompleted": "$(rm)"]
            defaults.set(plist, forKey: GlintPreferenceKey.claudeActLearned.rawValue)
            let forged = UserDefaultsClaudeActLearnStore(defaults: defaults)
            #expect(forged.learned(forCLIVersion: "2.1.500") == ClaudeActLearned(tools: ["Grep"], marks: .clearNotLocal))
            #expect(forged.allLearnedTools() == ["Grep"])
            #expect(forged.lastCompleted() == nil)
        }
    }

    // MARK: CA-8, the purpose's lists

    /// Remembered built-ins join a spawn's `--disallowedTools` from the
    /// first, never a name its rules refuse and never in discovery.
    @Test func rememberedBuiltInsJoinTheFirstSpawnsLists() {
        let target = ActTestTargets.linear()
        let widened = ClaudeActSession.remembering(["ListMcpResourcesTool", "EndConversation", "--x"], in: .act(target))
        #expect(widened.switchedOffTools == Set(target.otherTools + ["ListMcpResourcesTool"]))
        #expect(ClaudeActSession.remembering(["ListMcpResourcesTool"], in: .discovery) == .discovery)
        let scope = ClaudeActSession.remembering(["ListMcpResourcesTool"], in: .conversation(ActChat.scope()))
        #expect(scope.conversationScope?.otherTools == ["ListMcpResourcesTool"])
        #expect(scope.conversationScope?.allowed == ActChat.scope().allowed)
        #expect(ActRecipe.Purpose.act(target).switchedOffServers.contains(ActRecipe.chromeServer))
    }
}

// MARK: - The session

@Suite("Acting with Claude on an unseen Claude Code: the session", .timeLimit(.minutes(1)))
struct ClaudeActResilienceSessionTests {
    /// CA-1 (O3): a measured capability gone is reported, and the act holds
    /// for its card on the one spawn.
    @Test func aMissingCapabilityIsReportedAndTheActHolds() async {
        let host = DriftingActHost(.init(edit: { _, _, object in
            object["capabilities"] = ["interrupt_receipt_v1", "interrupt_cancel_queued_v1"]
        }))
        let session = ActResilienceTestbed.session(host)
        #expect(ActResilienceTestbed.ready(await ActResilienceTestbed.act(session)))
        #expect(host.launches.count == 1)
        #expect(await session.lastAdaptation.missingCapabilities == ["msg_lifecycle_v1"])
        #expect(await session.lastAdaptation.adapted)
        await session.cancel()
    }

    /// CA-2: `/clear` answered with no model turn passes without
    /// `local_command`; refused, it is the changed words.
    @Test func clearFollowsReadModesRule() async {
        let unmarked = ActChat.edited(ActWireFixtures.clearAnswer[1]) { $0.removeValue(forKey: "local_command") }
        let local = ActResilienceTestbed.session(DriftingActHost(.init(clearResult: [unmarked])))
        #expect(ActResilienceTestbed.ready(await ActResilienceTestbed.act(local)))
        await local.cancel()
        let refused = ActChat.edited(ActWireFixtures.clearAnswer[1]) { $0["is_error"] = true }
        let host = DriftingActHost(.init(clearResult: [refused]))
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(host))
            == [.connecting, .refused(.cliShape("/clear was refused by the CLI"))])
    }

    /// CA-2 with O6 (a): a `/clear` the model answers is the changed words,
    /// kept for the version; the next act on it is ended at its `init`,
    /// before the model can answer again — no usage spent to find out more.
    /// Mutation: skip the mark, or the check at the `init` — red.
    @Test func aClearTheModelAnswersStopsActsOnThatVersion() async throws {
        // A model turn's result, `num_turns` 2 and no `local_command`.
        let store = InMemoryClaudeActLearnStore()
        let host = DriftingActHost(.init(clearResult: [ActWireFixtures.closingText[1]]))
        let session = ActResilienceTestbed.session(host, store: store)
        #expect(await ActResilienceTestbed.act(session) == [.connecting, .refused(.cliShape(ClaudeActSession.clearNotLocal))])
        #expect(store.learned(forCLIVersion: "2.1.278").marks == .clearNotLocal)
        // The model's whole message, and no result after it: refused at it,
        // and marked too.
        let earlyStore = InMemoryClaudeActLearnStore()
        let early = DriftingActHost(.init(clearResult: [ActWireFixtures.closingText[0]]))
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(early, store: earlyStore))
            == [.connecting, .refused(.cliShape(ClaudeActSession.clearNotLocal))])
        #expect(earlyStore.learned(forCLIVersion: "2.1.278").marks == .clearNotLocal)
        // A later act on the marked version, with a local `/clear`: ended at
        // its `init`, its `/clear` the only line written.
        let later = DriftingActHost()
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(later, store: store))
            == [.connecting, .refused(.cliShape(ClaudeActSession.clearNotLocal))])
        #expect(later.processes.first?.userTexts == [ClaudeRecipe.clear])
        // Another version is not marked.
        let other = DriftingActHost(.init(edit: { _, _, object in object["claude_code_version"] = "2.1.400" }))
        let otherSession = ActResilienceTestbed.session(other, store: store)
        #expect(ActResilienceTestbed.ready(await ActResilienceTestbed.act(otherSession)))
        await otherSession.cancel()
    }

    /// CA-6: a connector still not `connected` in a status word Glint does
    /// not know, after the polls, is Claude Code having changed — never
    /// "didn't connect in time" — and nothing was called.
    @Test func anUnknownStatusAfterThePollsIsTheChangedWords() async {
        let host = DriftingActHost(.init(edit: { _, _, object in
            object["mcp_servers"] = [["name": ActWireFixtures.serverName, "status": "warming", "source": "claudeai"]]
            object["tools"] = [] as [String]
        }))
        let session = ActResilienceTestbed.session(host)
        #expect(await ActResilienceTestbed.act(session)
            == [.connecting, .refused(.cliShape("a connector status Glint does not know"))])
        #expect(host.processes.first?.userTexts.allSatisfy { $0 == ClaudeRecipe.clear } == true)
        #expect(await session.lastAdaptation.unknownStatuses == 1)
    }

    /// CA-8: a built-in the respawn removes is kept for the version, so the
    /// next act's first spawn turns it off and spends no respawn.
    @Test func aBuiltInTheRespawnRemovedIsRememberedPerVersion() async throws {
        let store = InMemoryClaudeActLearnStore()
        let host = DriftingActHost(.init(edit: DriftingActHost.listing("ListMcpResourcesTool", removable: true)))
        let session = ActResilienceTestbed.session(host, store: store)
        let first = await session.start(ActProcessTestbed.request)
        #expect(ActResilienceTestbed.ready(await ActSessionTestbed.until(first, ActSessionTestbed.isReady)))
        #expect(host.launches.count == 2)
        #expect(store.learned(forCLIVersion: "2.1.278").tools == ["ListMcpResourcesTool"])
        await session.cancel()
        _ = await ActSessionTestbed.until(first)
        let second = await session.start(ActProcessTestbed.request)
        #expect(ActResilienceTestbed.ready(await ActSessionTestbed.until(second, ActSessionTestbed.isReady)))
        #expect(host.launches.count == 3, "the second act spent a respawn")
        let third = try #require(host.launches.last)
        #expect(DriftingActHost.disallowed(in: third.arguments).contains("ListMcpResourcesTool"))
        #expect(await session.lastAdaptation.rememberedTools == ["ListMcpResourcesTool"])
        await session.cancel()
        _ = await ActSessionTestbed.until(second)
    }

    /// CA-8, CA-9: a built-in the respawn cannot remove refuses in the
    /// changed words and is marked for the version; the next act refuses at
    /// once, on one spawn. Mutation: skip the mark, or the check of the marks
    /// — red.
    @Test func aBuiltInTheRespawnCannotRemoveRefusesAtOnceNextTime() async throws {
        let store = InMemoryClaudeActLearnStore()
        let host = DriftingActHost(.init(edit: DriftingActHost.listing("ListMcpResourcesTool", removable: false)))
        let session = ActResilienceTestbed.session(host, store: store)
        let refusal = ActRefusal.cliShape("a built-in tool Glint cannot turn off")
        #expect(await ActResilienceTestbed.act(session) == [.connecting, .refused(refusal)])
        #expect(host.launches.count == 2)
        #expect(store.learned(forCLIVersion: "2.1.278").unremovable == ["ListMcpResourcesTool"])
        #expect(store.learned(forCLIVersion: "2.1.278").tools.isEmpty, "a name the respawn did not remove was kept off")
        #expect(await ActResilienceTestbed.act(session) == [.connecting, .refused(refusal)])
        #expect(host.launches.count == 3, "the second act spent its respawn again")
    }

    /// CA-8: a server no deny removes is marked too, and refused as a setup
    /// that differed — at once on the next act.
    @Test func aServerTheRespawnCannotDenyRefusesAtOnceNextTime() async {
        let store = InMemoryClaudeActLearnStore()
        let host = DriftingActHost(.init(edit: { _, _, object in
            object["mcp_servers"] = (object["mcp_servers"] as? [[String: Any]] ?? [])
                + [["name": "claude.ai Asana", "status": "connected", "source": "claudeai"]]
            object["tools"] = (object["tools"] as? [String] ?? []) + ["mcp__claude_ai_Asana__create_task"]
        }))
        let session = ActResilienceTestbed.session(host, store: store)
        let refusal = ActRefusal.unexpectedSetup("what Glint turned off is still listed")
        #expect(await ActResilienceTestbed.act(session) == [.connecting, .refused(refusal)])
        #expect(host.launches.count == 2)
        #expect(store.learned(forCLIVersion: "2.1.278").unremovable == ["claude.ai Asana"])
        #expect(await ActResilienceTestbed.act(session) == [.connecting, .refused(refusal)])
        #expect(host.launches.count == 3)
    }

    /// CA-8: a server is never taken for a built-in, whatever its name — one
    /// the respawn denies is not kept as a tool to switch off, and one no deny
    /// removes refuses as a setup that differed, never in a built-in's words.
    /// Mutation: take the built-ins from the servers' names too — red.
    @Test func aServersNameIsNeverTakenForABuiltIn() async {
        func listingServer(honoured: Bool) -> DriftingActHost.Edit {
            { _, arguments, object in
                if honoured, DriftingActHost.denied(in: arguments).contains("Asana") { return }
                object["mcp_servers"] = (object["mcp_servers"] as? [[String: Any]] ?? [])
                    + [["name": "Asana", "status": "connected", "source": "user"]]
            }
        }
        let store = InMemoryClaudeActLearnStore()
        let removed = DriftingActHost(.init(edit: listingServer(honoured: true)))
        let session = ActResilienceTestbed.session(removed, store: store)
        let stream = await session.start(ActProcessTestbed.request)
        #expect(ActResilienceTestbed.ready(await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)))
        #expect(removed.launches.count == 2)
        #expect(store.allLearnedTools().isEmpty, "a server's name was kept as a tool")
        await session.cancel()
        _ = await ActSessionTestbed.until(stream)
        let sticky = DriftingActHost(.init(edit: listingServer(honoured: false)))
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(sticky, store: store))
            == [.connecting, .refused(.unexpectedSetup("what Glint turned off is still listed"))])
        #expect(store.learned(forCLIVersion: "2.1.278").unremovable == ["Asana"])
        #expect(store.allLearnedTools().isEmpty)
    }

    /// CA-9 (O7): `EndConversation`, which no switch removes while connector
    /// tools remain, is accepted and reported — never put in argv — and a
    /// call of it says nothing about the act, which holds and sends.
    @Test func endConversationIsAcceptedAndItsCallSaysNothing() async throws {
        let host = DriftingActHost(.init(
            edit: DriftingActHost.listing("EndConversation", removable: false),
            answer: [ActResilienceTestbed.endConversationCall, ActResilienceTestbed.endConversationResult]
                + ActWireFixtures.toolUse + ActWireFixtures.permissionRequest
        ))
        let session = ActResilienceTestbed.session(host)
        let stream = await session.start(ActProcessTestbed.request)
        let events = await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)
        let ready = try #require(ActProcessTestbed.ready(events))
        #expect(host.launches.count == 1)
        #expect(!DriftingActHost.disallowed(in: host.launches[0].arguments).contains("EndConversation"))
        #expect(await session.lastAdaptation.acceptedBuiltIns == ["EndConversation"])
        let token = try #require(ActRules.token(for: ready, values: ActProcessTestbed.values))
        #expect(await session.commit(token, values: ActProcessTestbed.values) == .allowed)
        guard case .sent = await ActSessionTestbed.until(stream).first else {
            Issue.record("the act did not send")
            return
        }
    }

    /// CA-10: an inbound request of a kind Glint has never seen, or a
    /// `can_use_tool` it cannot read, ends the act in the changed words — and
    /// one it knows and never answers stays a setup that differed.
    @Test func aRequestGlintCannotReadIsTheChangedWords() async {
        let unseen = ActWireFixtures.hookCallback[0].replacingOccurrences(of: "hook_callback", with: "glint_never_seen")
        let host = DriftingActHost(.init(answer: [unseen]))
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(host))
            == [.connecting, .refused(.cliShape("an inbound request of a kind Glint has never seen"))])
        let known = DriftingActHost(.init(answer: ActWireFixtures.hookCallback))
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(known))
            == [.connecting, .refused(.unexpectedRequest("hook_callback"))])
        let unnamed = ActChat.edited(ActWireFixtures.permissionRequest[0]) { object in
            var request = object["request"] as? [String: Any] ?? [:]
            request.removeValue(forKey: "tool_use_id")
            object["request"] = request
        }
        let undecodable = DriftingActHost(.init(answer: ActWireFixtures.toolUse + [unnamed]))
        // Denied; the CLI's own denial of the call comes back, so nothing ran.
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(undecodable))
            == [.connecting, .refused(.cliShape("a can_use_tool with no tool use id"))])
    }

    /// CA-10 on every path: an unseen request while `/clear` is answered, in
    /// learn-the-fields and in a conversation — the changed words each time.
    @Test func anUnseenRequestIsTheChangedWordsOnEveryPath() async {
        let unseen = ActWireFixtures.hookCallback[0].replacingOccurrences(of: "hook_callback", with: "glint_never_seen")
        let words = ActRefusal.cliShape("an inbound request of a kind Glint has never seen")
        let idle = DriftingActHost(.init(clearResult: [unseen]))
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(idle)) == [.connecting, .refused(words)])
        let learn = DriftingActHost(.init(answer: [unseen]))
        #expect(await ActResilienceTestbed.session(learn).learnFields(ActTestTargets.linear()) == .refused(words))
        let chat = ChatHost { process, heard in
            if case .message = heard { process.answer([unseen]) }
        }
        let log = ConversationLog(await ActChatTestbed.session(chat).startConversation(ActChat.request()))
        #expect(await log.end().last == .ended(.refused(words)))
    }

    /// CA-2: the model's first event on `/clear`, partial messages on: ended
    /// there, before it says more.
    @Test func theModelsMessageStartOnClearEndsIt() async {
        let host = DriftingActHost(.init(clearResult: ActWireFixtures.chatMessageStart))
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(host))
            == [.connecting, .refused(.cliShape(ClaudeActSession.clearNotLocal))])
    }

    /// R8 in discovery and a conversation: a setup refusal is the changed
    /// words on a version no act completed on, and its own words on one this
    /// build was verified on.
    @Test func discoveryAndAConversationAreWordedByTheVersion() async {
        func host(_ version: String, _ edit: @escaping @Sendable (inout [String: Any]) -> Void) -> DriftingActHost {
            DriftingActHost(.init(edit: { _, _, object in
                edit(&object)
                object["claude_code_version"] = version
            }))
        }
        let mode: @Sendable (inout [String: Any]) -> Void = { $0["permissionMode"] = "acceptEdits" }
        #expect(await ActResilienceTestbed.session(host("2.1.278", mode)).discover() == .refused(.modeChanged))
        #expect(await ActResilienceTestbed.session(host("2.1.999", mode)).discover()
            == .refused(.cliShape(ActStopWords.changedPrefix + "modeChanged")))
        let opus: @Sendable (inout [String: Any]) -> Void = { $0["model"] = "claude-opus-5" }
        let verified = ConversationLog(await ActResilienceTestbed.session(host("2.1.278", opus))
            .startConversation(ActChat.request()))
        #expect(await verified.end().last == .ended(.refused(.invariant("the model is not the one asked for"))))
        let changed = ConversationLog(await ActResilienceTestbed.session(host("2.1.999", opus))
            .startConversation(ActChat.request()))
        #expect(await changed.end().last == .ended(.refused(.cliShape(ActStopWords.changedPrefix + "invariant"))))
    }

    /// R8: a setup refusal — here the wrong permission mode, still there
    /// after the respawn (CA-7) — reads as a setup that differed on a version
    /// this build was verified on with no history, as Claude Code having
    /// changed on any other, and as itself again on the version an act last
    /// completed on, which a sent act records.
    @Test func aSetupRefusalIsWordedByTheVersionItHappenedOn() async throws {
        func mode(_ version: String) -> DriftingActHost {
            DriftingActHost(.init(edit: { _, _, object in
                object["permissionMode"] = "acceptEdits"
                object["claude_code_version"] = version
            }))
        }
        let store = InMemoryClaudeActLearnStore()
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(mode("2.1.278"), store: store))
            == [.connecting, .refused(.unexpectedSetup("permission mode"))])
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(mode("2.1.999"), store: store))
            == [.connecting, .refused(.cliShape(ActStopWords.changedPrefix + "unexpectedSetup"))])
        // An act completes on 2.1.999: its stops keep their own words there.
        let good = DriftingActHost(.init(edit: { _, _, object in object["claude_code_version"] = "2.1.999" }))
        let session = ActResilienceTestbed.session(good, store: store)
        let stream = await session.start(ActProcessTestbed.request)
        let ready = try #require(ActProcessTestbed.ready(await ActSessionTestbed.until(stream, ActSessionTestbed.isReady)))
        let token = try #require(ActRules.token(for: ready, values: ActProcessTestbed.values))
        #expect(await session.commit(token, values: ActProcessTestbed.values) == .allowed)
        _ = await ActSessionTestbed.until(stream)
        #expect(store.lastCompleted() == "2.1.999")
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(mode("2.1.999"), store: store))
            == [.connecting, .refused(.unexpectedSetup("permission mode"))])
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(mode("2.1.278"), store: store))
            == [.connecting, .refused(.cliShape(ActStopWords.changedPrefix + "unexpectedSetup"))])
    }

    /// CA-5: in an act, a source word or tool prefix the CLI no longer names
    /// its connectors with is the changed words, never "connect it again".
    @Test func aChangedSourceOrPrefixIsTheChangedWords() async {
        let source = DriftingActHost(.init(edit: { _, _, object in
            object["mcp_servers"] = [["name": ActWireFixtures.serverName, "status": "connected", "source": "account"]]
        }))
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(source))
            == [.connecting, .refused(.cliShape(ActInvariant.sourceChanged))])
        let prefix = DriftingActHost(.init(edit: { _, _, object in
            object["tools"] = ["mcp__claude-ai-Linear__save_issue"]
        }))
        #expect(await ActResilienceTestbed.act(ActResilienceTestbed.session(prefix))
            == [.connecting, .refused(.cliShape(ActInvariant.prefixChanged))])
    }
}

// MARK: - A conversation

/// The conversation host's spawn folder, as the CLI reports it: what an
/// `init` the script writes itself must carry.
private final class SpawnedFolder: @unchecked Sendable {
    var host: ChatHost?
    var path: String {
        host?.launches.last?.workingDirectory.resolvingSymlinksInPath().path ?? ActWireFixtures.cwdPlaceholder
    }
}

private let lateTool = "mcp__claude_ai_Linear__save_project"
private let lateID = "toolu_glint_late_1"
private let lateRequest = "cccccccc-0000-4000-8000-0000000000a1"

@Suite("An act conversation on an unseen Claude Code", .timeLimit(.minutes(1)))
struct ClaudeActResilienceConversationTests {
    /// CA-15: an `init` after the message lists a tool of the connection,
    /// new since the pre-flight: it joins the scope, and a call to it is held
    /// at the card as someone else's ask — never sent without a press.
    @Test func aLateToolJoinsAndIsHeld() async throws {
        let spawned = SpawnedFolder()
        let host = ChatHost(initOnMessage: false) { process, heard in
            guard case let .message(index, _) = heard, index == 0 else { return }
            let late = ActChat.edited(ChatHost.initLine(cwd: spawned.path)) { object in
                object["tools"] = ActConversationInitTests.loaded + [lateTool]
            }
            let write = ActChat.write(toolUse: lateID, request: lateRequest, input: ["name": "Q4"], tool: lateTool)
            process.answer([late] + ActChat.turnStart + [write.call, write.ask])
        }
        spawned.host = host
        let session = ActChatTestbed.session(host)
        let log = ConversationLog(await session.startConversation(ActChat.request()))
        let ready = try #require(await log.hold())
        #expect(ready.toolUseID == lateID)
        #expect(!ready.askedByGlint)
        #expect(await session.lastAdaptation.lateTools == 1)
        await session.cancel()
        _ = await log.end()
    }

    /// CA-15: a new server after the message still ends the conversation.
    @Test func aLateServerStillEnds() async throws {
        let spawned = SpawnedFolder()
        let host = ChatHost(initOnMessage: false) { process, heard in
            guard case .message = heard else { return }
            let late = ActChat.edited(ChatHost.initLine(cwd: spawned.path)) { object in
                object["tools"] = ActConversationInitTests.loaded + ["mcp__claude_ai_Asana__create_task"]
                object["mcp_servers"] = (object["mcp_servers"] as? [[String: Any]] ?? [])
                    + [["name": "claude.ai Asana", "status": "connected", "source": "claudeai"]]
            }
            process.answer([late])
        }
        spawned.host = host
        let session = ActChatTestbed.session(host)
        let log = ConversationLog(await session.startConversation(ActChat.request()))
        #expect(await log.end().last == .ended(.refused(.unexpectedSetup("an init after the message"))))
    }

    /// CA-13: a call Glint declined, come back with a `non_execution_kind`
    /// Glint has not measured, may have happened — the seam lane W's
    /// breaker reads.
    @Test func aDeclineReadInAnUnmeasuredKindMayHaveHappened() async throws {
        let host = ChatHost { process, heard in
            switch heard {
            case .message:
                process.answer(ActChat.turnStart + ActWireFixtures.chatWriteToolUse + ActWireFixtures.chatPermissionRequest)
            case let .answer(answer):
                process.answer([ActChat.errorResult(toolUse: "toolu_glint_fixture_3",
                                                    text: answer["message"]?.stringValue ?? "", kind: "declined-v2")])
            default:
                break
            }
        }
        let session = ActChatTestbed.session(host)
        let log = ConversationLog(await session.startConversation(ActChat.request()))
        let ready = try #require(await log.hold())
        #expect(await session.decide(.decline(requestID: ready.requestID)) == .written)
        #expect(await log.end().last == .ended(.mayHaveHappened(.unknownNonExecutionKind)))
    }
}
