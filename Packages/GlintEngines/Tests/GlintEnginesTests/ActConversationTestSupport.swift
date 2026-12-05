//  ActConversationTestSupport.swift — what the act conversation's tests share:
//  Linear's four tools as the conversation recipe splits them, its first
//  message, an event log read with a deadline, and a scripted `claude` in
//  memory that answers each user message and each control answer as a test
//  says.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

enum ActChat {
    static let linear = "claude.ai Linear"
    static let slack = "claude.ai Slack"
    static let listTeams = "mcp__claude_ai_Linear__list_teams"
    static let listIssues = "mcp__claude_ai_Linear__list_issues"
    static let saveIssue = "mcp__claude_ai_Linear__save_issue"
    static let deleteIssue = "mcp__claude_ai_Linear__delete_issue"
    static let sendMessage = "mcp__claude_ai_Slack__slack_send_message"
    static let readChannel = "mcp__claude_ai_Slack__slack_read_channel"
    static let others = ["claude.ai Notion", "claude.ai Slack", "claude.ai Gmail"]

    /// Linear as the default rules split it: the two reads run, `save_issue`
    /// asks, `delete_issue` is Never — `ActWireFixtures.chatInit`'s tools —
    /// every other server the fake discovery lists denied by name.
    static func scope(allowed: [String] = [listIssues, listTeams], asked: [String] = [saveIssue],
                      never: [String] = [deleteIssue], otherServers: [String] = others) -> ActConversationScope
    {
        // A test fixture: valid by construction.
        // swiftlint:disable:next force_try
        try! ActConversationScope(servers: [linear], allowed: allowed, asked: asked, never: never,
                                  otherServers: otherServers)
    }

    /// The selection the first message carries.
    static let selection = "The login page fails on Safari. SENTINEL-OF-THE-SELECTION"

    /// The first message, as App builds it: `PromptBuilder.actConversationMessage`.
    static let message: String = PromptBuilder.actConversationMessage(
        mode: .read, selection: TestSelections.mail(selection), context: .init(appName: "Mail"),
        typed: "create a linear issue out of this"
    ) ?? ""

    static func request(_ scope: ActConversationScope = scope()) -> ActConversationRequest {
        ActConversationRequest(scope: scope, message: message)
    }

    /// The card's values put back into the held call's input.
    static func values(of ready: ActReady) -> JSONValue? {
        ready.proposal.flatMap { $0.binding.input(with: $0.values) }
    }

    /// `line`, with `edit` applied to its JSON.
    static func edited(_ line: String, _ edit: (inout [String: Any]) -> Void) -> String {
        guard var object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else {
            return line
        }
        edit(&object)
        guard let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8)
        else { return line }
        return text
    }

    /// The fixture's write call and its request with another id, tool use and
    /// input — a second call of the same message.
    static func write(toolUse: String, request: String, input: [String: Any], tool: String = saveIssue)
        -> (call: String, ask: String)
    {
        let call = edited(ActWireFixtures.chatWriteToolUse[0]) { object in
            var message = object["message"] as? [String: Any] ?? [:]
            var block = (message["content"] as? [[String: Any]])?.first ?? [:]
            block["id"] = toolUse
            block["input"] = input
            block["name"] = tool
            message["content"] = [block]
            object["message"] = message
            object.removeValue(forKey: "tool_use_meta")
        }
        let ask = edited(ActWireFixtures.chatPermissionRequest[0]) { object in
            object["request_id"] = request
            var body = object["request"] as? [String: Any] ?? [:]
            body["tool_use_id"] = toolUse
            body["input"] = input
            body["tool_name"] = tool
            object["request"] = body
        }
        return (call, ask)
    }

    /// A text delta of `text`.
    static func delta(_ text: String) -> String {
        edited(ActWireFixtures.chatTextDelta[0]) { object in
            object["event"] = ["type": "content_block_delta", "index": 1,
                               "delta": ["type": "text_delta", "text": text]]
        }
    }

    /// An error result for `toolUse` carrying `text`, with `kind` as the
    /// CLI's meta (`nil`: none).
    static func errorResult(toolUse: String, text: String, kind: String?) -> String {
        edited(ActWireFixtures.chatChangeDenied[0]) { object in
            object["message"] = ["role": "user", "content": [
                ["type": "tool_result", "content": text, "is_error": true, "tool_use_id": toolUse],
            ]]
            object["tool_use_result"] = "Error: " + text
            if let kind {
                object["tool_result_meta"] = [["id": toolUse, "non_execution_kind": kind]]
            } else {
                object.removeValue(forKey: "tool_result_meta")
            }
        }
    }

    /// A successful result for `toolUse`.
    static func okResult(toolUse: String, text: String = "Created issue ENG-123 (fixture).") -> String {
        edited(ActWireFixtures.chatWriteResult[0]) { object in
            object["message"] = ["role": "user", "content": [
                ["tool_use_id": toolUse, "type": "tool_result", "content": [["type": "text", "text": text]]],
            ]]
            object["tool_use_result"] = [["type": "text", "text": text]]
        }
    }

    /// The conversation's turn starting, as every M1 turn did.
    static let turnStart = ActWireFixtures.chatMessageStart
}

/// A conversation's events, read in the background; a test waits for what it
/// needs with a deadline, so a regression fails in seconds rather than at the
/// suite's time limit.
final class ConversationLog: @unchecked Sendable {
    private let lock = NSLock()
    private var seen: [ActConversationEvent] = []
    private var done = false

    init(_ stream: AsyncStream<ActConversationEvent>) {
        Task {
            for await event in stream {
                self.lock.withLock { self.seen.append(event) }
            }
            self.lock.withLock { self.done = true }
        }
    }

    var events: [ActConversationEvent] { lock.withLock { seen } }
    var isFinished: Bool { lock.withLock { done } }

    /// Every event so far, once `ready` holds of them or the deadline passes.
    @discardableResult
    func wait(within limit: Duration = .seconds(10), until ready: ([ActConversationEvent]) -> Bool)
        async -> [ActConversationEvent]
    {
        _ = await ClaudeTestbed.until(limit) { ready(self.events) }
        return events
    }

    /// Every event, once the stream has finished.
    @discardableResult
    func end(within limit: Duration = .seconds(10)) async -> [ActConversationEvent] {
        _ = await ClaudeTestbed.until(limit) { self.isFinished }
        return events
    }

    /// The holds so far, in order.
    var holds: [ActReady] {
        events.compactMap { if case let .hold(ready) = $0 { ready } else { nil } }
    }

    /// Waits for the `count`th hold.
    func hold(_ count: Int = 1, within limit: Duration = .seconds(10)) async -> ActReady? {
        await wait(within: limit) { events in
            events.filter { if case .hold = $0 { true } else { false } }.count >= count
        }
        let all = holds
        return all.count >= count ? all[count - 1] : nil
    }

    /// Waits for the `count`th turn end.
    @discardableResult
    func turnEnded(_ count: Int = 1, within limit: Duration = .seconds(10)) async -> [ActConversationEvent] {
        await wait(within: limit) { events in
            events.filter { if case .turnEnded = $0 { true } else { false } }.count >= count
        }
    }

    /// The last word, if the stream said one.
    var last: ActConversationEnd? {
        for event in events.reversed() {
            if case let .ended(word) = event { return word }
        }
        return nil
    }
}

/// A scripted act-conversation `claude`, in memory: `/clear` answered with the
/// chat fixture's init, an init after every user message (M1 c), and the rest
/// as the test's script says.
final class ChatHost: ProcessHost, @unchecked Sendable {
    /// What the script hears.
    enum Heard: Sendable {
        /// A user message: its index from 0, after the pre-flight's
        /// `/clear`, and its text.
        case message(Int, String)
        /// A control answer of Glint's (`allow`, `deny`): its body.
        case answer(JSONValue)
        /// A control request of Glint's (`interrupt`).
        case control(String)
    }

    typealias Script = @Sendable (FakeClaudeProcess, Heard) -> Void

    private let lock = NSLock()
    private var made: [FakeClaudeProcess] = []
    private var specs: [SpawnSpec] = []
    private let script: Script
    /// Whether every message is answered with the fixture's init first.
    let initOnMessage: Bool
    /// Whether the process outlives its input closing.
    let outlivesInput: Bool

    init(initOnMessage: Bool = true, outlivesInput: Bool = false, _ script: @escaping Script) {
        self.initOnMessage = initOnMessage
        self.outlivesInput = outlivesInput
        self.script = script
    }

    var processes: [FakeClaudeProcess] { lock.withLock { made } }
    var launches: [SpawnSpec] { lock.withLock { specs } }

    /// The fixture's init as the process would report it: its own folder,
    /// and the tools `--disallowedTools` named gone (F4d).
    static func initLine(cwd: String, disallowed: Set<String> = []) -> String {
        let line = ActWireFixtures.chatInit[0].replacingOccurrences(of: ActWireFixtures.cwdPlaceholder, with: cwd)
        guard !disallowed.isEmpty else { return line }
        return ActChat.edited(line) { object in
            object["tools"] = (object["tools"] as? [String] ?? []).filter { !disallowed.contains($0) }
        }
    }

    /// The names a spawn's `--disallowedTools` carries.
    static func disallowed(in arguments: [String]) -> Set<String> {
        Set(arguments.drop { $0 != "--disallowedTools" }.dropFirst().prefix { !$0.hasPrefix("--") })
    }

    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        let process = FakeClaudeProcess()
        if outlivesInput { process.exitsWhenInputCloses = false }
        lock.withLock {
            made.append(process)
            specs.append(spec)
        }
        let initLine = Self.initLine(cwd: spec.workingDirectory.resolvingSymlinksInPath().path,
                                     disallowed: Self.disallowed(in: spec.arguments))
        let script = script
        let initOnMessage = initOnMessage
        let counter = MessageCounter()
        process.onWrite = { process, written in
            switch written {
            case let .user(text) where text == ClaudeRecipe.clear:
                process.answer([ActWireFixtures.clearAnswer[0], initLine, ActWireFixtures.clearAnswer[1]])
            case let .user(text):
                if initOnMessage { process.answer([initLine]) }
                script(process, .message(counter.next(), text))
            case let .control(subtype):
                script(process, .control(subtype))
            case let .other(line):
                guard let body = JSONValue(parsing: line)?["response"]?["response"] else { return }
                script(process, .answer(body))
            case .userWithImages:
                break
            }
        }
        return process
    }
}

/// Counts a process's user messages.
final class MessageCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0

    func next() -> Int {
        lock.withLock {
            defer { count += 1 }
            return count
        }
    }
}

enum ActChatTestbed {
    /// A session on `host`, every timer the test's. This Mac's own managed
    /// policy is never asked; the act folders are in a folder of the test's
    /// own.
    static func session(_ host: any ProcessHost, beforeCommit: Duration = .seconds(60),
                        afterAllow: Duration = .seconds(60), afterWithdrawal: Duration = .seconds(60),
                        turnSilence: Duration = .seconds(60), idle: Duration = .seconds(60),
                        quitGrace: Duration = .milliseconds(100), managedPolicy: Bool = false,
                        breakers: any ActBreakerStore = InMemoryActBreakerStore(),
                        breakerGeneration: Int = 1) -> ClaudeActSession
    {
        var configuration = ClaudeActSession.Configuration(commandTimeout: .seconds(5),
                                                           connectorPolls: [.milliseconds(50)],
                                                           wildcardPolls: [.milliseconds(50)],
                                                           beforeCommit: beforeCommit, afterAllow: afterAllow,
                                                           afterWithdrawal: afterWithdrawal,
                                                           turnSilence: turnSilence, conversationIdle: idle,
                                                           quitGrace: quitGrace,
                                                           temporaryDirectory: ActSessionTestbed.temporary(),
                                                           actBreakers: breakers)
        configuration.breakerGeneration = breakerGeneration
        configuration.glintBuild = "1.0 (7)"
        configuration.managedPolicyPresent = { managedPolicy }
        return ClaudeActSession(
            host: host,
            locator: CLILocator(fileProbe: CLILocator.FileProbe { $0.hasSuffix("/.local/bin/claude") }),
            shell: LoginShell(host: FakeShellHost()),
            configuration: configuration
        )
    }

    /// The control answers `process` was written, as JSON bodies.
    static func answers(_ process: FakeClaudeProcess?) -> [JSONValue] {
        ActSessionTestbed.answers(process).compactMap { $0["response"] }
    }
}
