//  RealProcessSupport.swift — real child processes, for what the in-memory
//  fakes cannot stand in for.
//
//  `ClaudeFakes` scripts the wire, so it cannot say whether the pipes, the
//  readability handlers, SIGPIPE, the signals or the quit sequence work: none
//  of them exist there. These helpers run the real `FoundationProcessHost`
//  against real executables — the system's own (`/bin/sh`, `/bin/cat`,
//  `/bin/sleep`) and `Tools/fake-claude.sh --protocol`, which answers like
//  the CLI from committed, scrubbed data at no cost.
//
//  Nothing here can reach the real `claude`. The locator `ClaudeProcessTestbed`
//  builds sees only wrapper scripts it wrote into a temporary folder: every
//  known path (`~/.local/bin/claude` and the rest) reads as absent to it.

import Darwin
import Foundation
import GlintCore
@testable import GlintEngines

enum RealProcess {
    // MARK: Bounds for a loaded machine

    // The real-process suites run beside the whole package, and on a busy
    // Mac a child's start is slow: a new script is assessed before its first
    // run, and Python starts after that. The M4 review ran the package at a
    // load average of about 30 on 8 cores and saw the first `fake-codex.sh`
    // log nothing within the rig's 10 s `initialize` timeout, and a turn in
    // each suite miss its 20 s collect bound. These bound waits for things
    // that do happen; a regression still fails, only later. Every one is the
    // tests' own — no product default changes.

    /// The rigs' command, request and turn-start timeouts, and their login
    /// shell's: a first answer from a child that has just started.
    static let firstAnswerBound: Duration = .seconds(30)
    /// A whole turn collected, from `start` to the stream's end.
    static let turnBound: Duration = .seconds(45)
    /// A child spawned, or a line it was sent seen to arrive.
    static let arrivalBound: Duration = .seconds(30)
    /// A child seen gone (reaped), after whatever ended it.
    static let goneBound: Duration = .seconds(10)

    /// Whether `pid` names a process. A zombie still does, so "gone" here
    /// means reaped, not merely dead.
    static func exists(_ pid: Int32) -> Bool {
        kill(pid, 0) == 0 || errno != ESRCH
    }

    /// Polls until `pid` is gone or the limit passes. Polling, because a child
    /// that was SIGKILLed is reaped a moment later, on Foundation's queue.
    static func isGone(_ pid: Int32, within limit: Duration = goneBound) async -> Bool {
        let clock = ContinuousClock()
        let deadline = clock.now + limit
        while clock.now < deadline {
            if !exists(pid) { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return !exists(pid)
    }

    static func temporaryFolder(_ label: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-\(label)-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// An executable `/bin/sh` script. Its first run is slow: macOS assesses
    /// a new executable before running it — 0.7–1.2 s on the dev Mac on
    /// 2026-10-04, then 70 ms a run — so a timeout that covers a first spawn
    /// must allow for it.
    static func script(_ body: String, named name: String, in folder: URL) throws -> URL {
        let url = folder.appendingPathComponent(name)
        try Data("#!/bin/sh\n\(body)\n".utf8).write(to: url)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        return url
    }

    /// Single-quoted for sh.
    static func quoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: #"'\''"#) + "'"
    }

    /// A shell line that starts a job and does not wait for it — a profile's
    /// update check, an agent — and writes the job's pid to `file`. Not
    /// `exec`'d: the shell stays the job's parent, as a profile leaves it, so
    /// killing the shell alone leaves the job running (`killGroup`).
    static func backgroundJob(writingPidTo file: URL) -> String {
        "/bin/sleep 30 & echo $! > \(quoted(file.path))"
    }

    /// The pid in `file`, once one has been written there.
    static func pid(writtenTo file: URL, within limit: Duration = .seconds(10)) async -> Int32? {
        let clock = ContinuousClock()
        let deadline = clock.now + limit
        repeat {
            if let text = try? String(contentsOf: file, encoding: .utf8),
               let pid = Int32(text.trimmingCharacters(in: .whitespacesAndNewlines))
            {
                return pid
            }
            try? await Task.sleep(for: .milliseconds(20))
        } while clock.now < deadline
        return nil
    }

    /// `isGone`, and a `pid` that is not is killed then — the one moment it
    /// was just seen alive — so a regression costs one red test, not a stray
    /// `sleep` for half a minute.
    static func isGoneElseKill(_ pid: Int32) async -> Bool {
        let gone = await isGone(pid)
        if !gone { kill(pid, SIGKILL) }
        return gone
    }

    static func spec(_ executable: String, _ arguments: [String] = [],
                     environment: [String: String] = ["PATH": "/usr/bin:/bin"],
                     in folder: URL = FileManager.default.temporaryDirectory,
                     keepsStartupError: Bool = false) -> SpawnSpec
    {
        SpawnSpec(executable: URL(fileURLWithPath: executable), arguments: arguments,
                  environment: environment, workingDirectory: folder, keepsStartupError: keepsStartupError)
    }

    /// `body`'s value, or `nil` if it has not finished within `limit`. Returns
    /// at the deadline even when `body` cannot be cancelled — awaiting an exit
    /// status, a blocked write — so a regression fails in seconds and names
    /// the step that hung, rather than reaching the one-minute limit.
    static func within<T: Sendable>(_ limit: Duration,
                                    _ body: @escaping @Sendable () async -> T) async -> T?
    {
        let once = ResumeOnce<T?>()
        return await withCheckedContinuation { continuation in
            let work = Task {
                once.resume(continuation, with: await body())
            }
            Task {
                try? await Task.sleep(for: limit)
                work.cancel()
                once.resume(continuation, with: nil)
            }
        }
    }
}

/// Resumes a continuation once, whichever of two racers gets there first.
final class ResumeOnce<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var resumed = false

    func resume(_ continuation: CheckedContinuation<T, Never>, with value: T) {
        let first = lock.withLock { () -> Bool in
            defer { resumed = true }
            return !resumed
        }
        if first { continuation.resume(returning: value) }
    }
}

/// The real host, remembering what it launched: the argv the engine chose, and
/// the pid a test expects gone.
final class RecordingHost: ProcessHost, @unchecked Sendable {
    private let real = FoundationProcessHost()
    private let lock = NSLock()
    private var launched: [(spec: SpawnSpec, process: any RunningProcess)] = []

    func launch(_ spec: SpawnSpec) throws -> any RunningProcess {
        let process = try real.launch(spec)
        lock.withLock { launched.append((spec, process)) }
        return process
    }

    var specs: [SpawnSpec] { lock.withLock { launched.map(\.spec) } }
    var processes: [any RunningProcess] { lock.withLock { launched.map(\.process) } }

    /// The first process, once there is one.
    func first(within limit: Duration = RealProcess.arrivalBound) async -> (any RunningProcess)? {
        let clock = ContinuousClock()
        let deadline = clock.now + limit
        while clock.now < deadline {
            if let process = processes.first { return process }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return processes.first
    }
}

/// `Tools/fake-claude.sh --protocol`, as the engine's `claude`.
struct FakeClaudeCLI: Sendable {
    static var script: URL {
        LocalCaptures.repositoryRoot.appending(path: "Tools").appending(path: "fake-claude.sh")
    }

    static var fixture: URL {
        LocalCaptures.fixturesDirectory.appending(path: "fake-claude-protocol.jsonl")
    }

    let folder: URL

    init() throws {
        folder = try RealProcess.temporaryFolder("fake-claude")
    }

    /// A `claude` that runs the fake in `mode` and has it append every line it
    /// receives to `received-<pid>.jsonl` here. `exec` all the way down — this
    /// wrapper, then the fake's own `exec python3` — so that pid is the one the
    /// host reports, and the one a signal reaches.
    func binary(_ mode: String, extra: [String] = []) throws -> URL {
        let received = RealProcess.quoted(folder.path + "/received-") + #""$$.jsonl""#
        let options = extra.map(RealProcess.quoted).joined(separator: " ")
        return try RealProcess.script(
            "exec \(RealProcess.quoted(Self.script.path)) --protocol \(mode) \(options) --quiet "
                + "--received \(received) \"$@\"",
            named: "claude-\(mode)", in: folder
        )
    }

    /// Every line the fake running as `pid` read, as it noted it — an image
    /// block's data as its digest (`fake-claude.sh --received`).
    func rawLines(by pid: Int32) -> [String] {
        let url = folder.appendingPathComponent("received-\(pid).jsonl")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map(String.init).filter { !$0.contains("fake_claude_event") }
    }

    /// One line of the `--received` file: a line the fake read on stdin, or a
    /// note of its own — stdin closing, a signal `wedged` outlived.
    enum Noted: Equatable {
        case line(FakeClaudeProcess.Written)
        case event(String)
    }

    /// Everything the fake running as `pid` read or noted, in order: the
    /// only place a signal it outlived can be seen.
    func log(by pid: Int32) -> [Noted] {
        let url = folder.appendingPathComponent("received-\(pid).jsonl")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return [] }
        return text.split(separator: "\n").map { line in
            let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any]
            if let event = object?["fake_claude_event"] as? String { return .event(event) }
            return .line(FakeClaudeProcess.decode(String(line)))
        }
    }

    /// What the fake running as `pid` was sent, in order.
    func received(by pid: Int32) -> [FakeClaudeProcess.Written] {
        log(by: pid).compactMap { if case let .line(written) = $0 { written } else { nil } }
    }

    func userTexts(by pid: Int32) -> [String] {
        received(by: pid).compactMap { if case let .user(text) = $0 { text } else { nil } }
    }

    /// Polls until the fake has received the user message `text`. The engine
    /// marks a turn written before it writes it, so once the fake has it, the
    /// engine counts the turn as live in the CLI.
    func waitForUserText(_ text: String, by pid: Int32,
                         within limit: Duration = RealProcess.arrivalBound) async -> Bool
    {
        let clock = ContinuousClock()
        let deadline = clock.now + limit
        while clock.now < deadline {
            if userTexts(by: pid).contains(text) { return true }
            try? await Task.sleep(for: .milliseconds(20))
        }
        return userTexts(by: pid).contains(text)
    }
}

/// Hands the locator one binary per spawn, in order; the last one repeats.
final class BinaryQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var queue: [URL]
    private let all: Set<String>

    init(_ binaries: [URL]) {
        queue = binaries
        all = Set(binaries.map(\.path))
    }

    func next() -> URL? {
        lock.withLock { queue.count > 1 ? queue.removeFirst() : queue.first }
    }

    func contains(_ path: String) -> Bool { all.contains(path) }
}

enum ClaudeProcessTestbed {
    struct Rig {
        let engine: ClaudeCodeEngine
        let host: RecordingHost
        let cli: FakeClaudeCLI
        let paths: ClaudeRecipe.Paths
    }

    /// An engine on the real host whose `claude` is the fake, one `mode` per
    /// spawn in order (the last repeats), with a real login shell that loads
    /// no profile.
    static func rig(
        _ modes: [String],
        defaultSettings: ClaudeRecipe.Settings = .init(),
        commandTimeout: Duration = RealProcess.firstAnswerBound,
        receiptTimeout: Duration = .seconds(1),
        quitGrace: Duration = .seconds(1),
        extraArguments: [String] = [],
        learnStore: any ClaudeLearnStore = InMemoryClaudeLearnStore(),
        managedPolicyPresent: Bool = false
    ) throws -> Rig {
        let cli = try FakeClaudeCLI()
        let binaries = BinaryQueue(try modes.map { try cli.binary($0, extra: extraArguments) })
        let host = RecordingHost()
        let paths = ClaudeTestbed.paths()
        var configuration = ClaudeCodeEngine.Configuration(
            paths: paths,
            defaultSettings: defaultSettings,
            commandTimeout: commandTimeout,
            receiptTimeout: receiptTimeout,
            quitGrace: quitGrace,
            statusTimeout: RealProcess.firstAnswerBound,
            respawnBackoff: [.zero],
            learnStore: learnStore
        )
        // The Mac running the tests has no say in a hook's verdict, and a
        // pause is kept for the same build throughout.
        configuration.managedPolicyPresent = { managedPolicyPresent }
        configuration.glintBuild = ClaudeTestbed.glintBuild
        let engine = ClaudeCodeEngine(
            host: host,
            // The probe answers yes only for the wrappers: every known path
            // reads as absent, so the search always falls through to the
            // "login shell" step, which is the queue.
            locator: CLILocator(
                fileProbe: CLILocator.FileProbe { path in
                    binaries.contains(path) && CLILocator.FileProbe.real.isExecutableFile(path)
                },
                loginShell: { _ in binaries.next() }
            ),
            shell: try loginShell(timeout: RealProcess.firstAnswerBound),
            configuration: configuration
        )
        return Rig(engine: engine, host: host, cli: cli, paths: paths)
    }

    /// Stands in for `/bin/zsh`: called as `zsh -lic COMMAND`, it runs COMMAND
    /// and loads no profile, so the captured environment is `LoginShell`'s
    /// starting one and nothing depends on whoever runs the tests. (The real
    /// `/bin/zsh -lic` capture took 0.22–0.42 s on the dev Mac on 2026-10-04,
    /// but that is the owner's profile, not a test fixture.) `prelude` plays
    /// the part of a profile.
    static func shellBody(prelude: String = "") -> String {
        """
        \(prelude)
        [ "$1" = "-lic" ] || exit 64
        exec /bin/sh -c "$2"
        """
    }

    static func loginShell(prelude: String = "", host: any ProcessHost = FoundationProcessHost(),
                           timeout: Duration = .seconds(10),
                           base: [String: String] = ProcessInfo.processInfo.environment) throws -> LoginShell
    {
        let folder = try RealProcess.temporaryFolder("shell")
        return loginShell(at: try shellScript(prelude: prelude, in: folder), host: host, timeout: timeout, base: base)
    }

    /// The stand-in shell as a script in `folder`, for a test that runs it
    /// more than once.
    static func shellScript(prelude: String = "", in folder: URL) throws -> URL {
        try RealProcess.script(shellBody(prelude: prelude), named: "zsh", in: folder)
    }

    static func loginShell(at shell: URL, host: any ProcessHost = FoundationProcessHost(),
                           timeout: Duration = .seconds(10),
                           base: [String: String] = ProcessInfo.processInfo.environment) -> LoginShell
    {
        LoginShell(host: host, configuration: .init(shell: shell, timeout: timeout), base: base)
    }

    /// Everything a stream yields, or `nil` if it has not ended within `limit`.
    static func collect(_ stream: AsyncThrowingStream<EngineEvent, Error>,
                        within limit: Duration = RealProcess.turnBound) async -> [EngineEvent]?
    {
        await RealProcess.within(limit) { await ClaudeTestbed.collect(stream) }
    }
}
