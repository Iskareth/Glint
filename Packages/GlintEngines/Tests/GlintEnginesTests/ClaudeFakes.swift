//  ClaudeFakes.swift — a scripted `claude`, for `ClaudeCodeEngine`'s tests.
//
//  It answers what it is written with **scrubbed lines from the live M0
//  capture** (`WireFixtures`), so the engine is tested against the wire's real
//  shape and the real parser, not against a hand-written idea of it. Nothing
//  here spawns anything.

import Foundation
@testable import GlintCore
@testable import GlintEngines

/// One fake `claude` process.
final class FakeClaudeProcess: RunningProcess, @unchecked Sendable {
    let processIdentifier: Int32 = 4242
    let output: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation
    private let lock = NSLock()
    private var running = true
    private var status: Int32?
    private var waiters: [CheckedContinuation<Int32, Never>] = []
    private var writtenLines: [String] = []
    private var sentSignals: [ProcessSignal] = []
    private var events: [Logged] = []
    /// Answers waiting for `release()`, in the order they were given; `nil`
    /// while answers go out at once.
    private var held: [[String]]?
    /// Called with each line written, after it is recorded.
    var onWrite: (@Sendable (FakeClaudeProcess, FakeClaudeProcess.Written) -> Void)?
    /// Called on SIGINT, after it is recorded.
    var onInterruptSignal: (@Sendable (FakeClaudeProcess) -> Void)?
    /// Whether closing stdin ends the process, as it ends the real CLI
    /// (ENGINES §4a L4). Off for a stand-in shell that must outlive
    /// `ProcessHost.run` closing its input at once.
    var exitsWhenInputCloses = true
    /// What the process wrote to stderr, as `FoundationProcess` keeps it for
    /// a spec that `keepsStartupError`: matched against the engine's words
    /// while the start-up window is open, dropped when it closes.
    private var stderrText = ""
    private var startupWindowOpen = true
    /// How many times the engine closed the start-up window.
    private(set) var startupWindowCloses = 0
    /// Whether the window was still open when the first line of the user's
    /// — a user message that is not one of the two fixed commands — was
    /// written; `nil` before one was.
    private(set) var windowOpenAtFirstUserLine: Bool?

    // What the engine's lines meet on their way in (`useWrites`); none of it
    // unless a test asks. Set once, before the engine has the process.
    private var offActor: SerialLineWriter?
    private var stallsLine: (@Sendable (String) -> Bool)?
    private var failsLine: (@Sendable (String) -> Bool)?
    private var dropsLine: (@Sendable (String) -> Bool)?
    /// Stalled writes wait on this until `releaseStall()` or the process's
    /// end; `exit` wakes them.
    private let stall = NSCondition()
    private var stallReleased = false
    private var stalledNow = 0

    init() {
        (output, continuation) = AsyncStream<Data>.makeStream(bufferingPolicy: .unbounded)
    }

    /// What the engine wrote, decoded.
    enum Written: Equatable {
        case user(String)
        /// A user message whose content is blocks: `images` image blocks,
        /// then one text block holding `text` — the shape a screenshot turn
        /// is sent in.
        case userWithImages(text: String, images: Int)
        case control(subtype: String)
        case other(String)
    }

    /// From now on — before the engine has the process — its lines go
    /// through a real `SerialLineWriter` when `offActor`, off the engine's
    /// actor as a real process's do; a line `stalls` matches blocks in the
    /// write until `releaseStall()` or the process's end, which fails it
    /// with `EPIPE`; one `fails` matches fails with `EPIPE` while the
    /// process runs on; and one `drops` matches is never written — the
    /// writer reports it `.dropped`, as when the input closed before its
    /// turn came.
    func useWrites(offActor: Bool, stalls: (@Sendable (String) -> Bool)?, fails: (@Sendable (String) -> Bool)?,
                   drops: (@Sendable (String) -> Bool)?)
    {
        let writer = offActor ? SerialLineWriter(
            label: "glint.tests.fake-claude.stdin",
            write: { [weak self] text in
                guard let self else { throw POSIXError(.EPIPE) }
                try self.write(text)
            },
            close: { [weak self] in self?.inputClosed() }
        ) : nil
        lock.withLock {
            self.offActor = writer
            stallsLine = stalls
            failsLine = fails
            dropsLine = drops
        }
    }

    /// Lets every stalled write, and every one to come, go in.
    func releaseStall() {
        stall.lock()
        stallReleased = true
        stall.broadcast()
        stall.unlock()
    }

    /// How many writes are blocked in a stall at this moment.
    var stalledWrites: Int { stall.withLock { stalledNow } }

    /// Lines handed to the real writer and not yet begun.
    var waitingLines: Int { lock.withLock { offActor }?.waitingCount ?? 0 }

    /// The lines the engine wrote, verbatim.
    var rawLines: [String] { lock.withLock { writtenLines } }

    /// Writes `text` to the process's stderr.
    func writeError(_ text: String) {
        lock.withLock { if startupWindowOpen { stderrText += text } }
    }

    func startupErrorNames(among words: [String]) async -> Set<String> {
        let text = lock.withLock { stderrText }
        return Set(words.filter { !$0.isEmpty && text.contains($0) })
    }

    func closeStartupWindow() {
        lock.withLock {
            startupWindowOpen = false
            stderrText = ""
            startupWindowCloses += 1
        }
    }

    var isStartupWindowOpen: Bool { lock.withLock { startupWindowOpen } }

    func enqueue(_ line: String, completion: @escaping @Sendable (WriteOutcome) -> Void) {
        let (writer, drops) = lock.withLock { (offActor, dropsLine) }
        if drops?(line) == true {
            // As a writer whose input has closed reports it: before
            // `enqueue` returns. The engine hops back to its actor either
            // way, so this is the same path as a drop reported later — and
            // it needs no thread of the pool, which a loaded run can starve.
            completion(.dropped)
            return
        }
        guard let writer else {
            do {
                try write(line)
                completion(.written)
            } catch {
                completion(.failed(error))
            }
            return
        }
        writer.enqueue(line, completion: completion)
    }

    /// What the process saw, in order: the lines written and the signals sent.
    enum Logged: Equatable {
        case line(Written)
        case signal(ProcessSignal)
    }

    var written: [Written] { lock.withLock { writtenLines.map(Self.decode) } }
    var signals: [ProcessSignal] { lock.withLock { sentSignals } }
    var log: [Logged] { lock.withLock { events } }
    var userTexts: [String] {
        written.compactMap { if case let .user(text) = $0 { text } else { nil } }
    }

    func write(_ text: String) throws {
        let (stalls, fails) = lock.withLock { (stallsLine, failsLine) }
        if stalls?(text) == true { try waitOutStall() }
        if fails?(text) == true { throw POSIXError(.EPIPE) }
        let alive = lock.withLock { () -> Bool in
            guard running else { return false }
            writtenLines.append(text)
            let decoded = Self.decode(text)
            events.append(.line(decoded))
            let fixed: Set<String> = [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff]
            let usersLine = switch decoded {
            case let .user(line): !fixed.contains(line)
            case .userWithImages: true
            default: false
            }
            if usersLine, windowOpenAtFirstUserLine == nil { windowOpenAtFirstUserLine = startupWindowOpen }
            return true
        }
        guard alive else { throw POSIXError(.EPIPE) }
        onWrite?(self, Self.decode(text))
    }

    /// Blocks, as a write into a pipe nobody reads does, until the stall is
    /// released — or the process ends, which fails the write.
    private func waitOutStall() throws {
        stall.lock()
        stalledNow += 1
        while !stallReleased, isRunning {
            stall.wait()
        }
        stalledNow -= 1
        stall.unlock()
        guard isRunning else { throw POSIXError(.EPIPE) }
    }

    /// The writer has closed the input, behind the line it was writing.
    private func inputClosed() {
        if exitsWhenInputCloses { exit(0) }
    }

    func emit(_ lines: [String]) {
        for line in lines {
            continuation.yield(Data((line + "\n").utf8))
        }
    }

    /// `text` exactly, with no newline after it: a last line the process
    /// wrote without one before it exited.
    func emitUnterminated(_ text: String) {
        continuation.yield(Data(text.utf8))
    }

    /// An answer, in the order the CLI gives them: at once, unless answers are
    /// held — then after every answer held before it, on `release()`. The real
    /// CLI answers stdin in order, so holding one answer holds the rest.
    func answer(_ lines: [String]) {
        let now = lock.withLock { () -> Bool in
            guard held != nil else { return true }
            held?.append(lines)
            return false
        }
        if now { emit(lines) }
    }

    /// From now on, answers wait for `release()`.
    func hold() {
        lock.withLock { if held == nil { held = [] } }
    }

    /// Gives every held answer in order — and any that arrive meanwhile, so
    /// none overtakes another — then answers at once again.
    func release() {
        while true {
            let next = lock.withLock { () -> [String]? in
                guard let queue = held, let first = queue.first else {
                    held = nil
                    return nil
                }
                held = Array(queue.dropFirst())
                return first
            }
            guard let next else { return }
            emit(next)
        }
    }

    /// The process ends: its output closes and its status resolves.
    func exit(_ code: Int32) {
        let waiting = lock.withLock { () -> [CheckedContinuation<Int32, Never>]? in
            guard running else { return nil }
            running = false
            status = code
            let waiting = waiters
            waiters = []
            return waiting
        }
        guard let waiting else { return }
        // A write stalled in the pipe fails once the reader has gone.
        stall.lock()
        stall.broadcast()
        stall.unlock()
        continuation.finish()
        for waiter in waiting { waiter.resume(returning: code) }
    }

    /// With the real writer, as `FoundationProcess`: lines not yet begun are
    /// dropped and the input closes behind the one being written. Without
    /// it, at once.
    func closeInput() {
        if let writer = lock.withLock({ offActor }) {
            writer.close()
            return
        }
        inputClosed()
    }

    func send(_ signal: ProcessSignal) {
        lock.withLock {
            sentSignals.append(signal)
            events.append(.signal(signal))
        }
        switch signal {
        case .interrupt: onInterruptSignal?(self)
        case .terminate: exit(143)
        case .kill: exit(137)
        }
    }

    var isRunning: Bool { lock.withLock { running } }

    func exitStatus() async -> Int32 {
        await withCheckedContinuation { continuation in
            let done = lock.withLock { () -> Int32? in
                if let status { return status }
                waiters.append(continuation)
                return nil
            }
            if let done { continuation.resume(returning: done) }
        }
    }

    /// Shared with the real-process tests, which read what `fake-claude.sh`
    /// received back from its `--received` file.
    static func decode(_ line: String) -> Written {
        guard let data = line.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        else { return .other(line) }
        if object["type"] as? String == "user",
           let message = object["message"] as? [String: Any], let content = message["content"] as? String
        {
            return .user(content)
        }
        if object["type"] as? String == "user",
           let message = object["message"] as? [String: Any],
           let blocks = message["content"] as? [[String: Any]], let last = blocks.last,
           last["type"] as? String == "text", let text = last["text"] as? String,
           blocks.dropLast().allSatisfy({ $0["type"] as? String == "image" })
        {
            return .userWithImages(text: text, images: blocks.count - 1)
        }
        if object["type"] as? String == "control_request",
           let request = object["request"] as? [String: Any], let subtype = request["subtype"] as? String
        {
            return .control(subtype: subtype)
        }
        return .other(line)
    }
}

/// How a scripted `claude` answers.
struct ClaudeBehaviour: Sendable {
    /// The `init` a conversation reports — the place G1 is asserted.
    var initLine = WireFixtures.rewriteTurn[0]
    /// Answers to `/config thinking=false`. The real answer is unmeasured
    /// (ENGINES §4a L3); this uses the shape every measured local command has:
    /// an `init`, a synthetic assistant message, a `local_command` result.
    var configAnswer: [String]?
    /// Answers to every `/config` after a process's first, when they should
    /// differ from it.
    var laterConfigAnswer: [String]?
    /// Answers to `/clear` — by default the measured one (§4a L7):
    /// `conversation_reset`, a fresh `init`, a `local_command` result.
    var clearAnswer: [String]?
    /// Answers to every `/clear` after the first — the spawn's pre-flight —
    /// when they should differ from it.
    var laterClearAnswer: [String]?
    /// Lines for a user turn. Defaults to the rewrite turn, `init` and all.
    var turn = WireFixtures.rewriteTurn
    /// How many lines of `turn` to emit before stopping — to model a turn that
    /// is still streaming, or a process about to die.
    var emitFirst: Int?
    /// Exit right after emitting, mid-turn.
    var dieMidTurn = false
    /// Lines to emit on an interrupt control request.
    var interruptAnswer: [String]?
    /// How many `/clear`s each process answers; `nil` answers all of them.
    /// The first is the spawn's pre-flight, so `1` gives a process that starts
    /// and then leaves its next reset unconfirmed — what makes the engine give
    /// up on the process and respawn — and `0` one that never starts.
    var clearsAnswered: Int?
    /// Holds the first `/config`'s answer, and every answer after it, until
    /// the test calls `release()`: a setting answered locally, but late.
    var holdsFromConfig = false
    /// Each process dies, on its own, when its first `/config` arrives —
    /// before answering it.
    var diesOnConfig = false
    /// Lines to emit on SIGINT — the interrupted turn's end, when the control
    /// request got no receipt.
    var sigintAnswer: [String]?
    /// Holds `sigintAnswer` until `release()`: a SIGINT that ends the turn,
    /// but not at once.
    var holdsSigintAnswer = false
    /// SIGINT ends the process, not just the turn — unmeasured for the real
    /// CLI (ENGINES §3.7), so the engine must survive it either way.
    var exitsOnSigint = false
    /// Deaf to stdin closing: only SIGTERM or SIGKILL ends it — the quit
    /// sequence's later steps (§3.8).
    var ignoresInputClosing = false
    /// Lines go through a real `SerialLineWriter`, off the engine's actor,
    /// as a real process's do (`FakeClaudeProcess.useWrites`).
    var writesOffActor = false
    /// A line this matches blocks in the write — a reader that has stopped
    /// reading — until the test calls `releaseStall()`, or the process ends.
    var stallsLine: (@Sendable (String) -> Bool)?
    /// A line this matches fails in the write (`EPIPE`) while the process
    /// runs on: an input closed under a process still answering.
    var failsLine: (@Sendable (String) -> Bool)?
    /// A line this matches is never written: its writer reports it
    /// `.dropped`.
    var dropsLine: (@Sendable (String) -> Bool)?

    /// Answer as **Claude Code 2.1.323** does (ENGINES §4f): `/clear` with its
    /// four lines and every `init` its own, whose `plugins` lists — as
    /// objects — each of these built-ins that the spawn's `--settings` does
    /// not set false in `enabledPlugins`. `nil`: the 2.1.278 lines, as before.
    var builtIns: [String]?
    /// One more plugin every 2.1.323 `init` lists, as an installed one: not a
    /// built-in.
    var installedPlugin: String?
    /// `enabledPlugins` is ignored: every listed plugin stays listed.
    var stickyPlugins = false
    /// Each built-in is listed as `{"name", "path": "builtin"}`, with no
    /// `source` (CR-4) — still turned off by its `<name>@builtin` key.
    var sourcelessBuiltIns = false
    /// Every 2.1.323 `init` reports a tool, `Bash`, besides its plugins.
    var toolInInit = false
    /// Built-in tools every `init` lists that `--tools ""` left behind
    /// (CR-1), each left out when the spawn's `--disallowedTools` names it —
    /// unless `stickyTools`, a CLI the deny rule does not reach.
    var leftoverTools: [String] = []
    var stickyTools = false
    /// Each built-in plugin a 2.1.323 `init` lists brings a server of its own
    /// and that server's tool, gone with the plugin (§5.1 a).
    var pluginsBringServers = false
    /// Every 2.1.323 `init` lists a server that is no plugin's, whatever
    /// `--settings` says.
    var serverThatStays = false
    /// A flag the CLI no longer takes: a spawn passing it writes commander's
    /// line for it to stderr and exits 1 at once, before reading anything
    /// (CR-12a, CR-12b).
    var rejectsFlag: String?
    /// More such flags, each named in turn: the first of them a spawn passes
    /// is the one it dies naming, as commander stops at the first.
    var rejectsFlags: [String] = []

    static let standard = ClaudeBehaviour()

    /// The measured 2.1.323: its three built-ins, turned off by the recipe.
    static var cli2_1_323: ClaudeBehaviour {
        var behaviour = ClaudeBehaviour()
        behaviour.builtIns = ClaudeBuiltInPlugins.measured
        return behaviour
    }

    /// The tools `spec`'s `--disallowedTools` names: every argv element
    /// after it up to the next flag.
    static func disallowedTools(_ spec: SpawnSpec) -> Set<String> {
        guard let index = spec.arguments.firstIndex(of: "--disallowedTools") else { return [] }
        return Set(spec.arguments[(index + 1)...].prefix { !$0.hasPrefix("--") })
    }

    /// This behaviour for one spawn: with `builtIns` set, 2.1.323's lines,
    /// `plugins` filled from what `spec`'s `--settings` leaves on; with
    /// `leftoverTools`, `tools` filled from what its `--disallowedTools`
    /// leaves on.
    func forSpawn(_ spec: SpawnSpec) -> ClaudeBehaviour {
        let denied = stickyTools ? [] : Self.disallowedTools(spec)
        let leftover = leftoverTools.filter { !denied.contains($0) }
        guard let builtIns else {
            guard !leftover.isEmpty else { return self }
            var behaviour = self
            let tools = #""tools":["# + leftover.map { "\"\($0)\"" }.joined(separator: ",") + "]"
            behaviour.initLine = initLine.replacingOccurrences(of: #""tools":[]"#, with: tools)
            behaviour.turn = [behaviour.initLine] + Array(turn.dropFirst())
            return behaviour
        }
        var off: Set<String> = []
        if !stickyPlugins, let index = spec.arguments.firstIndex(of: "--settings"), index + 1 < spec.arguments.count,
           let settings = JSONValue(parsing: spec.arguments[index + 1]),
           let enabled = settings["enabledPlugins"]?.objectValue
        {
            off = Set(enabled.filter { $0.value == false }.keys)
        }
        let on = builtIns.filter { !off.contains($0) }
        var entries = on.map { source in
            sourcelessBuiltIns ? #"{"name":"\#(source.dropLast("@builtin".count))","path":"builtin"}"#
                : #"{"name":"\#(source.dropLast("@builtin".count))","path":"builtin","source":"\#(source)"}"#
        }
        if let installedPlugin, !off.contains(installedPlugin) {
            let name = installedPlugin.split(separator: "@").first.map(String.init) ?? installedPlugin
            entries.append(#"{"name":"\#(name)","path":"/glint-fixture/plugins/\#(name)","source":"\#(installedPlugin)"}"#)
        }
        var line = entries.isEmpty ? WireFixtures.clear2_1_323[2] : WireFixtures.init2_1_323(plugins: entries)
        var tools = leftover
        if toolInInit { tools.insert("Bash", at: 0) }
        var servers: [String] = []
        if pluginsBringServers {
            for source in on {
                let name = String(source.dropLast("@builtin".count))
                servers.append(#"{"name":"plugin:\#(name):helper","status":"connected"}"#)
                tools.append("mcp__plugin_\(name)_helper__run")
            }
        }
        if !tools.isEmpty {
            line = line.replacingOccurrences(of: #""tools":[]"#,
                                             with: #""tools":["# + tools.map { "\"\($0)\"" }.joined(separator: ",") + "]")
        }
        if serverThatStays { servers.append(#"{"name":"stays","status":"connected"}"#) }
        if !servers.isEmpty {
            line = line.replacingOccurrences(of: #""mcp_servers":[]"#,
                                             with: #""mcp_servers":["# + servers.joined(separator: ",") + "]")
        }
        var behaviour = self
        behaviour.initLine = line
        if clearAnswer == nil {
            behaviour.clearAnswer = [WireFixtures.clear2_1_323[0], WireFixtures.clear2_1_323[1], line,
                                     WireFixtures.clear2_1_323[3]]
        }
        behaviour.turn = [line] + Array(turn.dropFirst())
        return behaviour
    }

    /// A line longer than `bytes`: what a screenshot's message is, and no
    /// fixed command ever.
    static func longerThan(_ bytes: Int) -> @Sendable (String) -> Bool {
        { $0.utf8.count > bytes }
    }

    var resolvedConfigAnswer: [String] { configAnswer ?? [initLine] + WireFixtures.slashModelProbe }
    var resolvedClearAnswer: [String] {
        clearAnswer ?? [WireFixtures.clearResponse[0], initLine, WireFixtures.clearResponse[1]]
    }

    func respond(_ process: FakeClaudeProcess, _ written: FakeClaudeProcess.Written) {
        switch written {
        case let .user(text) where text == ClaudeRecipe.thinkingOff:
            let received = process.userTexts.filter { $0 == ClaudeRecipe.thinkingOff }.count
            if diesOnConfig, received == 1 {
                process.exit(1)
                return
            }
            if holdsFromConfig, received == 1 { process.hold() }
            process.answer(received > 1 ? laterConfigAnswer ?? resolvedConfigAnswer : resolvedConfigAnswer)
        case let .user(text) where text == ClaudeRecipe.clear:
            let received = process.userTexts.filter { $0 == ClaudeRecipe.clear }.count
            if let clearsAnswered, received > clearsAnswered { return }
            process.answer(received > 1 ? laterClearAnswer ?? resolvedClearAnswer : resolvedClearAnswer)
        case .user, .userWithImages:
            let lines = emitFirst.map { Array(turn.prefix($0)) } ?? turn
            process.answer(lines)
            if dieMidTurn { process.exit(1) }
        case .control(subtype: "interrupt"):
            if let interruptAnswer { process.answer(interruptAnswer) }
        case .control, .other:
            break
        }
    }

    func signalled(_ process: FakeClaudeProcess) {
        if exitsOnSigint {
            process.exit(130)
            return
        }
        guard let sigintAnswer else { return }
        if holdsSigintAnswer { process.hold() }
        process.answer(sigintAnswer)
    }

    /// An `init` reporting a tool — the G1 failure. `Bash` is a built-in's
    /// name, so since lane A a pre-flight learns it once (CR-1); this fake
    /// keeps listing it, so the respawn refuses it.
    static var initWithATool: String {
        WireFixtures.rewriteTurn[0].replacingOccurrences(of: #""tools":[]"#, with: #""tools":["Bash"]"#)
    }

    /// An `init` reporting a server's tool: never learnable (`mcp__`), so
    /// refused at once, with no respawn.
    static var initWithAServerTool: String {
        WireFixtures.rewriteTurn[0].replacingOccurrences(of: #""tools":[]"#, with: #""tools":["mcp__fixture__run"]"#)
    }

    /// The rewrite turn with its text block's start replaced by a block of
    /// `blockType`, and the whole `assistant` message carrying one too — a
    /// turn that used a tool, or sent a block Glint does not know (CR-16).
    static func turnWithBlock(_ blockType: String, inAssistant: Bool = true) -> [String] {
        let block = #"{"type":"\#(blockType)","id":"toolu_glint_fixture","name":"WebSearch","input":{}}"#
        return WireFixtures.rewriteTurn.map { line in
            if line.contains(#""type":"content_block_start""#) {
                return line.replacingOccurrences(of: #"{"type":"text","text":""}"#, with: block)
            }
            if inAssistant, line.hasPrefix(#"{"type":"assistant""#) {
                return line.replacingOccurrences(of: #""content":[{"type":"text""#,
                                                 with: #""content":["# + block + #",{"type":"text""#)
            }
            return line
        }
    }

    /// A `system` line of a hook: what a hook that ran would print (CR-17).
    /// DERIVED: the subtype is Claude Code's `hook_started`; the other keys
    /// are the 2.1.323 `background_tasks_changed` line's.
    static var hookLine: String {
        WireFixtures.clear2_1_323[1].replacingOccurrences(of: #""subtype":"background_tasks_changed","tasks":[]"#,
                                                          with: #""subtype":"hook_started","hook_name":"SessionStart""#)
    }

    /// A local command's `result` with an error: the CLI's own refusal.
    static var refusedResult: String {
        WireFixtures.clearResponse[1].replacingOccurrences(of: #""is_error":false"#, with: #""is_error":true"#)
    }

    /// The rewrite turn's answer as one whole `assistant` line — what stands
    /// in for the deltas when none came.
    static var wholeAnswer: String {
        WireFixtures.rewriteTurn.first { $0.hasPrefix(#"{"type":"assistant""#) } ?? ""
    }
}

/// Launches fake `claude` processes and remembers what it was asked to run.
final class FakeClaudeHost: ProcessHost, @unchecked Sendable {
    private let lock = NSLock()
    private var specs: [SpawnSpec] = []
    private var made: [FakeClaudeProcess] = []
    /// The behaviour of the next process, and of every one after it.
    var behaviour: ClaudeBehaviour
    /// What `claude auth status` prints.
    var authStatusOutput = #"{"loggedIn":true,"email":"owner@example.com","subscriptionType":"max"}"#
    /// What `claude --version` prints.
    var versionOutput = "2.1.323 (Claude Code)"
    /// Every `claude` launched from now on holds its answers until the test
    /// calls `release()` on it.
    var holdsAnswers = false

    init(_ behaviour: ClaudeBehaviour = .standard) { self.behaviour = behaviour }

    var launches: [SpawnSpec] { lock.withLock { specs } }
    var processes: [FakeClaudeProcess] { lock.withLock { made } }
    var last: FakeClaudeProcess? { processes.last }

    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        let process = FakeClaudeProcess()
        lock.withLock {
            specs.append(spec)
            made.append(process)
        }
        if spec.arguments == ["auth", "status"] {
            process.emit([authStatusOutput])
            process.exit(0)
            return process
        }
        if spec.arguments == ["--version"] {
            process.emit([versionOutput])
            process.exit(0)
            return process
        }
        let (configured, holds) = lock.withLock { (self.behaviour, holdsAnswers) }
        if let flag = ([configured.rejectsFlag].compactMap { $0 } + configured.rejectsFlags)
            .first(where: spec.arguments.contains)
        {
            // commander's line, then exit 1 before reading stdin.
            process.writeError("error: unknown option '\(flag)'\n")
            process.exit(1)
            return process
        }
        let behaviour = configured.forSpawn(spec)
        if holds { process.hold() }
        process.exitsWhenInputCloses = !behaviour.ignoresInputClosing
        process.useWrites(offActor: behaviour.writesOffActor, stalls: behaviour.stallsLine,
                          fails: behaviour.failsLine, drops: behaviour.dropsLine)
        process.onWrite = { process, written in behaviour.respond(process, written) }
        process.onInterruptSignal = { process in behaviour.signalled(process) }
        return process
    }
}

/// A login shell that answers at once with a fixed environment — including an
/// API key, so the tests can see it removed.
final class FakeShellHost: ProcessHost, @unchecked Sendable {
    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        let process = FakeClaudeProcess()
        Self.answer(process)
        return process
    }

    static func answer(_ process: FakeClaudeProcess) {
        let entries = ["PATH=/usr/bin:/bin", "HOME=/Users/tester", "ANTHROPIC_API_KEY=sk-not-a-real-key",
                       "ANTHROPIC_AUTH_TOKEN=not-a-real-token", "CLAUDE_CONFIG_DIR=/Users/tester/.claude-work"]
        // `env -0` ends every entry, the last included, with a NUL.
        let body = "greeting from a profile\u{0}\(LoginShell.marker)\u{0}" + entries.joined(separator: "\u{0}") + "\u{0}"
        process.emit([body])
        process.exit(0)
    }
}

/// A slow login shell: it answers like `FakeShellHost`, but only once the
/// test calls `open()` — the first capture at launch, a `zsh -lic` that takes
/// its time.
final class GatedShellHost: ProcessHost, @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [FakeClaudeProcess] = []
    private var isOpen = false
    private var launched = 0

    var launches: Int { lock.withLock { launched } }

    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        let process = FakeClaudeProcess()
        process.exitsWhenInputCloses = false
        let now = lock.withLock { () -> Bool in
            launched += 1
            if !isOpen { waiting.append(process) }
            return isOpen
        }
        if now { FakeShellHost.answer(process) }
        return process
    }

    func open() {
        let answering = lock.withLock { () -> [FakeClaudeProcess] in
            isOpen = true
            defer { waiting = [] }
            return waiting
        }
        for process in answering { FakeShellHost.answer(process) }
    }
}

/// The timers of an engine's waits on a turn's end, fired by the test: a wait
/// times out when the test says, and not before — so an interleaving of two
/// waits is the test's to set, never the scheduler's.
final class ManualTimers: @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [Int: CheckedContinuation<Void, Never>] = [:]
    private var begun = 0

    /// How many timers have begun, fired or not; the next to begin is this
    /// number.
    var started: Int { lock.withLock { begun } }

    /// The engine's timer: it runs until the test fires it.
    func sleep(_: Duration) async {
        await withCheckedContinuation { continuation in
            lock.withLock {
                waiting[begun] = continuation
                begun += 1
            }
        }
    }

    /// Times out the timer that began `index`th, from 0.
    func fire(_ index: Int) {
        lock.withLock { waiting.removeValue(forKey: index) }?.resume()
    }

    /// Fires every timer still running, so no task is left waiting on one.
    func fireAll() {
        for continuation in lock.withLock({ () -> [CheckedContinuation<Void, Never>] in
            defer { waiting = [:] }
            return Array(waiting.values)
        }) {
            continuation.resume()
        }
    }
}

enum ClaudeTestbed {
    /// The Glint build every test engine reports.
    static let glintBuild = "1.0 (1)"

    /// A fresh, empty support folder per test.
    static func paths() -> ClaudeRecipe.Paths {
        ClaudeRecipe.Paths(support: FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-claude-tests-\(UUID().uuidString)", isDirectory: true))
    }

    static func engine(_ host: FakeClaudeHost, paths: ClaudeRecipe.Paths = paths(),
                       commandTimeout: Duration = .seconds(2),
                       settingTimeout: Duration = .milliseconds(300),
                       shell: any ProcessHost = FakeShellHost(),
                       thinkingVerdicts: any ThinkingVerdictStore = InMemoryThinkingVerdictStore(),
                       builtInPlugins: any BuiltInPluginStore = InMemoryBuiltInPluginStore(),
                       learnStore: any ClaudeLearnStore = InMemoryClaudeLearnStore(),
                       managedPolicyPresent: Bool = false,
                       quitGrace: Duration = .milliseconds(200),
                       turnWaitTimers: ManualTimers? = nil) -> ClaudeCodeEngine
    {
        var configuration = ClaudeCodeEngine.Configuration(
            paths: paths,
            commandTimeout: commandTimeout,
            settingTimeout: settingTimeout,
            receiptTimeout: .milliseconds(300),
            quitGrace: quitGrace,
            statusTimeout: .seconds(2),
            respawnBackoff: [.zero],
            thinkingVerdicts: thinkingVerdicts,
            builtInPlugins: builtInPlugins,
            learnStore: learnStore
        )
        // Fixed, so a pause recorded in a test holds for the same build and
        // the Mac running the tests has no say in a hook's verdict.
        configuration.glintBuild = glintBuild
        configuration.managedPolicyPresent = { managedPolicyPresent }
        if let turnWaitTimers {
            configuration.turnWaitTimer = { await turnWaitTimers.sleep($0) }
        }
        return ClaudeCodeEngine(
            host: host,
            locator: CLILocator(fileProbe: CLILocator.FileProbe { $0.hasSuffix("/.local/bin/claude") }),
            shell: LoginShell(host: shell),
            configuration: configuration
        )
    }

    /// Polls until `condition` holds, for at most `limit`: waiting on what can
    /// be observed rather than on a sleep being long enough. Whether it held.
    @discardableResult
    static func until(_ limit: Duration = .seconds(10), _ condition: () async -> Bool) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + limit
        while clock.now < deadline {
            if await condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return await condition()
    }

    static func request(user: String = "Rewrite the text inside <selection>.\n\n<selection>hi</selection>",
                        system: String = "System A", model: String = "sonnet") -> Request
    {
        Request(profile: .readOnly, system: system, user: user, model: model, effort: .low)
    }

    /// Everything a stream yields, in order, until it ends.
    static func collect(_ stream: AsyncThrowingStream<EngineEvent, Error>) async -> [EngineEvent] {
        var events: [EngineEvent] = []
        do {
            for try await event in stream { events.append(event) }
        } catch {
            events.append(.error(EngineError(kind: .processDied, message: "threw \(error)")))
        }
        return events
    }

    static func text(_ events: [EngineEvent]) -> String {
        events.compactMap { if case let .textDelta(text) = $0 { text } else { nil } }.joined()
    }
}

extension EngineEvent {
    var errorKind: EngineError.Kind? { if case let .error(error) = self { error.kind } else { nil } }
    var isDone: Bool { if case .done = self { true } else { false } }
}

