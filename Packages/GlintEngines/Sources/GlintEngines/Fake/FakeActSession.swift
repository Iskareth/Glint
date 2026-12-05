//  FakeActSession.swift — the act session, simulated, for UI work at no cost.
//
//  It spawns nothing and spends no usage: it plays a script — connecting, a
//  Ready card, then the act's last word on the commit — and holds a commit to
//  the same rules the real session does (`ActRules.mayCommit`, `ActRules.fit`),
//  so a card built against it commits exactly what the real one would accept.
//  `Tools/run.sh --simulated` puts it in the act slot as it puts `FakeEngine`
//  in the engines' (lane C wires it).
//
//  AN ACT CONVERSATION (the owner's block of 2026-11-12; the build spec §9) is
//  a script too: connected; "I'll look up your teams."; a lookup (Linear's
//  `list_teams`, when the scope lets it run); "Creating it in ENG."; a held
//  `save_issue` of the selection's first line and the selection, through
//  `ActRules.conversationGate` like a real one; on an allow the call's end and
//  "Created ENG-123 (simulated)."; the turn's end. A typed change holds the
//  same call again, its title plus " (revised)"; a decline ends the call; a
//  follow-up gets one line of text. A decision is held to the rules the real
//  session will hold it to (`ActRules.mayCommit`, `ActRules.fit`).
//
//  ACTING WITH CHATGPT (lane C of the ChatGPT act build) is a script of its
//  own, `Script.chatgpt`, played by FakeActSession+ChatGPT.swift: the same
//  session type with ChatGPT's breaker, ChatGPT's connections, the
//  Experimental switch read before every start, and the held call read and
//  sanitised as `CodexActSession` will read it. Claude's scripts are as they
//  were.

import Foundation
import GlintCore

public actor FakeActSession: ActSession {
    public nonisolated let isSimulated = true

    /// How the simulated act ends once committed.
    public enum Script: Sendable, Equatable {
        /// The call ran; the vendor's reply.
        case sends(reply: String)
        /// The call came back an error.
        case vendorError(reply: String)
        /// Refused at the gate, before Ready.
        case refusesBeforeReady(ActRefusal)
        /// The commit is written and the process then ends unseen.
        case mayHaveHappened(ActViolation)
        /// The card waits past its timeout.
        case expires
        /// An act with ChatGPT (FakeActSession+ChatGPT.swift): the session is
        /// ChatGPT's, its breaker ChatGPT's, and it starts nothing while the
        /// Experimental switch is off.
        case chatgpt(ChatGPTScript)
    }

    public typealias Sleeper = @Sendable (Duration) async throws -> Void

    /// One act in progress.
    private struct Live {
        /// The call it will hold: a bound act's constant.
        let call: Call
        /// What a commit answers to.
        let target: ActTarget
        var ready: ActReady?
        let events: AsyncStream<ActEvent>.Continuation
        var committed = false
    }

    private struct Call {
        let serverName: String
        let toolName: String
        let input: JSONValue
    }

    let script: Script
    /// Whose act this plays: ChatGPT's for `Script.chatgpt`, Claude's for
    /// every other script.
    public nonisolated let engine: EngineID
    /// What it lists: the defaults, and from the Connect card's
    /// `simulateConnection` on, the service connected there.
    var servers: [DiscoveredServer]
    private let fields: [ActRules.LearnedField]
    let readyAfter: Duration
    let sleeper: Sleeper
    private let reasonFields: [String: JSONValue]
    private let managedPolicyPresent: Bool
    /// The breaker, held to the real session's rule (`ActBreakerGuard`), for
    /// `engine` alone. The App gives it a store that forgets with the
    /// process: a breaker tripped over a replayed act never follows the owner
    /// into a live launch (D37).
    let breaker: ActBreakerGuard
    /// Whether acting with ChatGPT is on (`ActExperimental`), read before
    /// every start of a ChatGPT script and again after each wait before it
    /// (CLAUDE.md pattern 5). Claude's scripts never read it: acting with
    /// Claude has no switch.
    let experimental: @Sendable () -> Bool

    var epoch = 0
    private var live: Live?
    private var conversation: Conversation?
    /// A ChatGPT act in progress (FakeActSession+ChatGPT.swift).
    var chat: ChatGPTChat?

    /// What the tests read.
    public internal(set) var commits: [JSONValue] = []
    /// The processes a real session would have started — a discovery, a
    /// learn, an act, a conversation — counted once each passed every gate.
    /// Nothing refused is counted: with ChatGPT's switch off it stays 0.
    public internal(set) var starts = 0

    /// `servers` and `breakerGeneration` default to the script's engine's:
    /// Claude's `defaultServers` and generation, or ChatGPT's
    /// `chatGPTServers` and generation. `experimental` is read only by a
    /// ChatGPT script; `nil` reads the user's switch
    /// (`ActExperimental.isOn(.chatgpt, in: .standard)`).
    public init(script: Script = .sends(reply: "Created (simulated)."),
                servers: [DiscoveredServer]? = nil,
                fields: [ActRules.LearnedField] = FakeActSession.defaultFields,
                reasonFields: [String: JSONValue] = ActRules.measuredOwnAskReason,
                managedPolicyPresent: Bool = false,
                readyAfter: Duration = .milliseconds(600),
                sleeper: Sleeper? = nil,
                breakers: any ActBreakerStore = InMemoryActBreakerStore(),
                breakerGeneration: Int? = nil,
                experimental: (@Sendable () -> Bool)? = nil)
    {
        let engine: EngineID = if case .chatgpt = script { .chatgpt } else { .claude }
        self.engine = engine
        breaker = ActBreakerGuard(engine: engine, store: breakers,
                                  generation: breakerGeneration ?? ActBreaker.generation(engine),
                                  glintBuild: GlintBuild.current, date: { Date() })
        self.script = script
        self.servers = servers ?? (engine == .chatgpt ? Self.chatGPTServers : Self.defaultServers)
        self.fields = fields
        self.reasonFields = reasonFields
        self.managedPolicyPresent = managedPolicyPresent
        self.readyAfter = readyAfter
        // Real time when nil — built here, never as the parameter's default.
        self.sleeper = sleeper ?? { try await TaskSleep.sleepThrowing(for: $0) }
        // The user's switch when nil — built here too, never as a default.
        self.experimental = experimental ?? { ActExperimental.isOn(.chatgpt, in: .standard) }
    }

    public static let defaultServers = [
        DiscoveredServer(name: "claude.ai Linear", status: "connected",
                         tools: ["mcp__claude_ai_Linear__list_teams", "mcp__claude_ai_Linear__save_comment",
                                 "mcp__claude_ai_Linear__save_issue"],
                         bindable: true),
        DiscoveredServer(name: "claude.ai Notion", status: "connected",
                         tools: ["mcp__claude_ai_Notion__notion-create-pages"], bindable: true),
        DiscoveredServer(name: "claude.ai Gmail", status: "needs-auth", tools: [], bindable: false),
    ]

    public static let defaultFields = [
        ActRules.LearnedField(name: "description", kind: .string),
        ActRules.LearnedField(name: "team", kind: .string),
        ActRules.LearnedField(name: "title", kind: .string),
    ]

    public func discover() async -> ActDiscoveryOutcome {
        if engine == .chatgpt { return await chatgptDiscover() }
        EngineLog.fake.notice("FakeActSession listed its connectors — no process spawned, no quota spent")
        starts += 1
        return .servers(servers, otherServers: [])
    }

    /// The Connect card's `Connect` under `Tools/run.sh --simulated`: from the
    /// next listing, `claude.ai <service>` is connected with one tool that
    /// changes things, so carrying on reaches a held card — a service listed
    /// already, `needs-auth` or not, is connected in its place. No process, no
    /// sign-in, no page read.
    public func simulateConnection(_ service: String) async {
        // ChatGPT offers no Connect button in 1.0: nothing to simulate.
        guard engine == .claude else { return }
        let name = "claude.ai \(service)"
        let prefix = ActNames.prefix(of: name)
        let connected = DiscoveredServer(name: name, status: "connected", tools: [prefix + "create_item"],
                                         bindable: !ActNames.isAmbiguous(name))
        if let index = servers.firstIndex(where: { $0.name == name }) {
            servers[index] = connected
        } else {
            servers.append(connected)
        }
        EngineLog.fake.notice("FakeActSession connected a service for the simulation — nothing signed in")
    }

    /// The simulated session makes no folder, so nothing is ever left.
    public func sweepLeftovers() async -> ActLeftovers {
        .none
    }

    public func learnFields(_: ActTarget) async -> ActLearnOutcome {
        if engine == .chatgpt { return .refused(chatgptBoundRefusal()) }
        // Learn runs a model turn with the connector's tools: acting, held to
        // the breaker as the real session is.
        if let refusal = breaker.refusal() { return .refused(refusal) }
        starts += 1
        return .fields(fields)
    }

    public func start(_ request: ActRequest) -> AsyncStream<ActEvent> {
        if engine == .chatgpt {
            let (stream, events) = AsyncStream<ActEvent>.makeStream()
            events.yield(.refused(chatgptBoundRefusal()))
            events.finish()
            return stream
        }
        let target = request.target
        return begin(call: Call(serverName: target.serverName, toolName: target.toolName, input: target.constantInput),
                     target: target)
    }

    private func begin(call: Call, target: ActTarget) -> AsyncStream<ActEvent> {
        let (stream, events) = AsyncStream<ActEvent>.makeStream()
        guard live == nil, conversation == nil else {
            events.yield(.refused(.busy))
            events.finish()
            return stream
        }
        if let refusal = breaker.refusal() {
            events.yield(.refused(refusal))
            events.finish()
            return stream
        }
        epoch += 1
        starts += 1
        live = Live(call: call, target: target, ready: nil, events: events)
        events.yield(.connecting)
        let epoch = epoch
        Task { await self.becomeReady(epoch: epoch) }
        return stream
    }

    private func becomeReady(epoch: Int) async {
        do { try await sleeper(readyAfter) } catch { return }
        guard var current = live, self.epoch == epoch, current.ready == nil else { return }
        if case let .refusesBeforeReady(refusal) = script {
            end(.refused(refusal))
            return
        }
        if case .expires = script {
            end(.expired)
            return
        }
        let request = PermissionRequest(requestID: "fake-request-\(epoch)", toolName: current.call.toolName,
                                        toolUseID: "fake-tool-use-\(epoch)",
                                        serverName: current.call.serverName, serverSource: "claudeai",
                                        input: current.call.input,
                                        keys: ActRules.measuredRequestKeys.subtracting(PermissionRequest.reasonKeys)
                                            .union(reasonFields.keys),
                                        reasonFields: reasonFields)
        let ready = ActReady(epoch: epoch, requestID: "fake-request-\(epoch)", toolUseID: "fake-tool-use-\(epoch)",
                             requestKeys: request.keys, reasonFields: reasonFields,
                             autoVerdict: ActRules.autoVerdict(request, managedPolicyPresent: managedPolicyPresent),
                             readyAt: .now)
        current.ready = ready
        live = current
        current.events.yield(.ready(ready))
    }

    public func commit(_ token: ActRules.CommitToken, values: JSONValue) async -> ActCommitAnswer {
        guard let current = live, let ready = current.ready, !current.committed else {
            return .notReady
        }
        guard ActRules.mayCommit(token, values: values, epoch: epoch, waiting: ready.requestID) else { return .stale }
        if let refusal = ActRules.fit(values, target: current.target) { return .rejected(refusal) }
        commits.append(values)
        live?.committed = true
        switch script {
        case let .sends(reply):
            end(.sent(ActSent(reply: reply, tooLongToShow: false, sentInput: values)))
        case let .vendorError(reply):
            end(.vendorError(reply: reply))
        case let .mayHaveHappened(violation):
            end(.mayHaveHappened(violation))
        case .refusesBeforeReady, .expires, .chatgpt:
            end(.refused(.processDied))
        }
        return .allowed
    }

    public func cancel() async {
        if engine == .chatgpt {
            chatgptCancel()
            return
        }
        if let current = conversation {
            // Idle with nothing held, Esc closes; otherwise nothing held was
            // sent. An allowed call ends at once here, so none is outstanding.
            finish(current.phase == .idle && current.held == nil ? .closed : .refused(.cancelled))
            return
        }
        guard let current = live else { return }
        end(current.committed ? .mayHaveHappened(.endedAfterAllow("closed")) : .refused(.cancelled))
    }

    public func shutdown() async {
        await cancel()
    }

    private func end(_ event: ActEvent) {
        guard let current = live else { return }
        if case let .mayHaveHappened(violation) = event { breaker.observe(violation, cliVersion: nil) }
        live = nil
        current.events.yield(event)
        current.events.finish()
    }
}

// MARK: - The act conversation (the owner's block of 2026-11-12; the build spec §9)

extension FakeActSession {
    /// One conversation in progress.
    struct Conversation {
        enum Phase { case turn, idle }

        let epoch: Int
        let scope: ActConversationScope
        let events: AsyncStream<ActConversationEvent>.Continuation
        /// What the message's `<selection>` held: the held call's words.
        let selection: String
        var phase: Phase = .turn
        var held: Held?
        /// Holds so far: each request's own id.
        var holds = 0
    }

    /// A call waiting for the user.
    struct Held {
        let ready: ActReady
        let target: ActTarget
        let serverName: String
        let toolName: String
        let title: String
    }

    /// How long the script waits between its steps.
    var step: Duration {
        readyAfter / 2
    }

    public func startConversation(_ request: ActConversationRequest) -> AsyncStream<ActConversationEvent> {
        if engine == .chatgpt { return chatgptStartConversation(request) }
        let (stream, events) = AsyncStream<ActConversationEvent>.makeStream()
        guard live == nil, conversation == nil else {
            events.yield(.ended(.refused(.busy)))
            events.finish()
            return stream
        }
        if let refusal = breaker.refusal() {
            events.yield(.ended(.refused(refusal)))
            events.finish()
            return stream
        }
        let message = request.message
        // The real session's own rules: only `PromptBuilder.actConversationMessage`'s,
        // and only a Claude act — a ChatGPT act is a ChatGPT script's.
        let requested: ActConversationScope? = if case let .claude(scope) = request.scope { scope } else { nil }
        guard let requested, ActMessage.opensConversation(message) else {
            events.yield(.ended(.refused(.invariant("the act message could not be built"))))
            events.finish()
            return stream
        }
        epoch += 1
        starts += 1
        conversation = Conversation(epoch: epoch, scope: requested, events: events,
                                    selection: Self.selection(in: message))
        events.yield(.connecting)
        let epoch = epoch
        Task { await self.firstTurn(epoch: epoch) }
        return stream
    }

    public func send(_ followUp: FollowUp) async -> ActSendAnswer {
        if engine == .chatgpt { return chatgptSend(followUp) }
        guard let current = conversation else { return .ended }
        guard current.phase == .idle, current.held == nil else { return .busy }
        guard followUp.images.isEmpty, ActMessage.isFollowUp(followUp.user) else {
            finish(.refused(.invariant("a follow-up Glint will not send")))
            return .ended
        }
        conversation?.phase = .turn
        let epoch = current.epoch
        Task { await self.reply(epoch: epoch) }
        return .sent
    }

    public func decide(_ decision: ActDecision) async -> ActDecisionAnswer {
        if engine == .chatgpt { return chatgptDecide(decision) }
        guard let current = conversation, let held = current.held else { return .notReady }
        switch decision {
        case let .allow(token, values):
            guard token.requestID == held.ready.requestID else { return .notReady }
            guard ActRules.mayCommit(token, values: values, epoch: current.epoch, waiting: held.ready.requestID) else {
                return .stale
            }
            if let refusal = ActRules.fit(values, target: held.target) { return .rejected(refusal) }
            commits.append(values)
            conversation?.held = nil
            let epoch = current.epoch
            Task { await self.afterAllow(held, values: values, epoch: epoch) }
            return .written
        case let .change(requestID, words):
            guard requestID == held.ready.requestID else { return .notReady }
            guard ActRules.changeMessage(words) != nil else {
                let blank = words.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                return .rejected(.inputRejected(blank ? "no change" : "over the cap"))
            }
            conversation?.held = nil
            current.events.yield(.callEnded(toolUseID: held.ready.toolUseID, .changed))
            let epoch = current.epoch
            Task { await self.revise(held, epoch: epoch) }
            return .written
        case let .decline(requestID):
            guard requestID == held.ready.requestID else { return .notReady }
            conversation?.held = nil
            current.events.yield(.callEnded(toolUseID: held.ready.toolUseID, .declined))
            let epoch = current.epoch
            Task { await self.afterDecline(epoch: epoch) }
            return .written
        }
    }

    // MARK: The script

    private func firstTurn(epoch: Int) async {
        guard await pause(epoch) else { return }
        say(.connected, epoch)
        guard await pause(epoch) else { return }
        say(.text("I'll look up your teams."), epoch)
        if let current = conversation, let read = Self.lookup(in: current.scope) {
            let id = "fake-read-\(epoch)"
            say(.looking(ActLookup(toolUseID: id, serverName: read.server, toolName: read.tool, addresses: [])), epoch)
            guard await pause(epoch) else { return }
            say(.callEnded(toolUseID: id, .lookedUp), epoch)
        }
        guard await pause(epoch) else { return }
        say(.text("\n\nCreating it in ENG."), epoch)
        guard await pause(epoch), let current = conversation else { return }
        hold(title: Self.firstLine(of: current.selection), epoch: epoch)
    }

    /// Holds the scripted write: Linear's `save_issue` when the scope asks
    /// about it, otherwise the first asked tool; none, and the turn ends in
    /// words.
    private func hold(title: String, epoch: Int) {
        guard var current = conversation, current.epoch == epoch else { return }
        if case let .refusesBeforeReady(refusal) = script {
            finish(.refused(refusal))
            return
        }
        guard let write = Self.write(in: current.scope) else {
            say(.text("\n\nThere is nothing here I can change (simulated)."), epoch)
            endTurn(.answered, epoch)
            return
        }
        current.holds += 1
        let requestID = "fake-request-\(epoch)-\(current.holds)"
        let toolUseID = "fake-tool-use-\(epoch)-\(current.holds)"
        let input: JSONValue = ["description": .string(current.selection), "team": "ENG", "title": .string(title)]
        let request = PermissionRequest(requestID: requestID, toolName: write.tool, toolUseID: toolUseID,
                                        serverName: write.server, serverSource: "claudeai", input: input,
                                        keys: ActRules.measuredRequestKeys.subtracting(PermissionRequest.reasonKeys)
                                            .union(reasonFields.keys),
                                        reasonFields: reasonFields)
        switch ActRules.conversationGate(request, scope: current.scope) {
        case let .hold(target, proposal, askedByGlint):
            let ready = ActReady(epoch: epoch, requestID: requestID, toolUseID: toolUseID, requestKeys: request.keys,
                                 reasonFields: reasonFields,
                                 autoVerdict: ActRules.autoVerdict(request, managedPolicyPresent: managedPolicyPresent),
                                 readyAt: .now, proposal: proposal, askedByGlint: askedByGlint)
            current.held = Held(ready: ready, target: target, serverName: write.server, toolName: write.tool,
                                title: title)
            conversation = current
            current.events.yield(.hold(ready))
            if case .expires = script {
                Task { await self.expire(requestID: requestID, epoch: epoch) }
            }
        case let .refuseCall(refusal, _):
            conversation = current
            say(.callEnded(toolUseID: toolUseID, .refused(refusal)), epoch)
            endTurn(.answered, epoch)
        case let .end(refusal):
            conversation = current
            finish(.refused(refusal))
        }
    }

    private func afterAllow(_ held: Held, values: JSONValue, epoch: Int) async {
        guard await pause(epoch) else { return }
        switch script {
        case let .sends(reply):
            say(.callEnded(toolUseID: held.ready.toolUseID,
                           .sent(ActSent(reply: reply, tooLongToShow: false, sentInput: values))), epoch)
            guard await pause(epoch) else { return }
            say(.text("\n\nCreated ENG-123 (simulated)."), epoch)
            endTurn(.answered, epoch)
        case let .vendorError(reply):
            say(.callEnded(toolUseID: held.ready.toolUseID, .vendorError(reply: reply)), epoch)
            guard await pause(epoch) else { return }
            say(.text("\n\nIt did not go through (simulated)."), epoch)
            endTurn(.answered, epoch)
        case let .mayHaveHappened(violation):
            finish(.mayHaveHappened(violation))
        case .refusesBeforeReady, .expires, .chatgpt:
            finish(.refused(.processDied))
        }
    }

    private func revise(_ held: Held, epoch: Int) async {
        guard await pause(epoch) else { return }
        say(.text("\n\nRevising it."), epoch)
        guard await pause(epoch) else { return }
        hold(title: held.title + " (revised)", epoch: epoch)
    }

    private func afterDecline(epoch: Int) async {
        guard await pause(epoch) else { return }
        say(.text("\n\nOK, nothing was sent."), epoch)
        endTurn(.answered, epoch)
    }

    private func expire(requestID: String, epoch: Int) async {
        do { try await sleeper(readyAfter) } catch { return }
        guard let current = conversation, current.epoch == epoch, let held = current.held,
              held.ready.requestID == requestID
        else { return }
        conversation?.held = nil
        say(.callEnded(toolUseID: held.ready.toolUseID, .expired), epoch)
        endTurn(.answered, epoch)
    }

    private func reply(epoch: Int) async {
        guard await pause(epoch) else { return }
        say(.text("Simulated reply: there is nothing more to do here."), epoch)
        endTurn(.answered, epoch)
    }

    // MARK: Running it

    /// One step's wait; whether the conversation is still this one after it.
    private func pause(_ epoch: Int) async -> Bool {
        do { try await sleeper(step) } catch { return false }
        return conversation?.epoch == epoch
    }

    private func say(_ event: ActConversationEvent, _ epoch: Int) {
        guard let current = conversation, current.epoch == epoch else { return }
        current.events.yield(event)
    }

    private func endTurn(_ end: ActTurnEnd, _ epoch: Int) {
        guard let current = conversation, current.epoch == epoch else { return }
        conversation?.phase = .idle
        current.events.yield(.turnEnded(end))
    }

    private func finish(_ word: ActConversationEnd) {
        guard let current = conversation else { return }
        if case let .mayHaveHappened(violation) = word { breaker.observe(violation, cliVersion: nil) }
        conversation = nil
        current.events.yield(.ended(word))
        current.events.finish()
    }

    // MARK: Reading the scope and the message

    /// Linear's `list_teams` when the scope lets it run; otherwise none.
    static func lookup(in scope: ActConversationScope) -> (server: String, tool: String)? {
        guard let tool = scope.allowed.first(where: { $0.hasSuffix("__list_teams") }),
              let server = scope.servers.first(where: { tool.hasPrefix(ActNames.prefix(of: $0)) })
        else { return nil }
        return (server, tool)
    }

    /// Linear's `save_issue` when the scope asks about it; otherwise the first
    /// tool it asks about.
    static func write(in scope: ActConversationScope) -> (server: String, tool: String)? {
        guard let tool = scope.asked.first(where: { $0.hasSuffix("__save_issue") }) ?? scope.asked.first,
              let server = scope.servers.first(where: { tool.hasPrefix(ActNames.prefix(of: $0)) })
        else { return nil }
        return (server, tool)
    }

    /// The text of the message's `<selection>` frame — simulated mode only
    /// reads a message back, as `FakeEngine` does — or a stand-in.
    static func selection(in message: String) -> String {
        guard let open = message.range(of: "<selection>\n"),
              let close = message.range(of: "\n</selection>", range: open.upperBound ..< message.endIndex)
        else { return "A simulated issue" }
        let text = String(message[open.upperBound ..< close.lowerBound])
        return text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "A simulated issue" : text
    }

    /// The first line with words, at most 80 characters.
    static func firstLine(of text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .first { !$0.isEmpty } ?? "A simulated issue"
        return String(line.prefix(80))
    }
}
