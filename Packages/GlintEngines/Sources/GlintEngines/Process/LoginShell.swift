//  LoginShell.swift — the user's login-shell environment, captured once and
//  again only when asked.
//
//  A GUI app does not inherit the shell's environment, and the engines need
//  it: `PATH` to find the CLI, and `CLAUDE_CONFIG_DIR`, proxies and custom CA
//  settings to keep working for the users who rely on them (ENGINES §3.2).
//  So the login shell is asked under a timeout, and a good answer reused for
//  every spawn and every status check, until the user asks for a fresh one
//  (`recapture`, a setup card's `Check again`, M6a).
//
//  A failed one is not kept. Glint runs for weeks, and one slow login — a
//  profile under load at startup — used to cost the whole run its `PATH`, so
//  a `claude` installed through nvm, volta or bun read as not installed, and
//  every spawn lost the profile's `CLAUDE_CONFIG_DIR`, until Glint restarted.
//  Now the shell is asked again once a back-off has passed — behind the
//  fallback, so the run's first capture is the only one a caller ever waits
//  for (`LoginShellCaptureTests`).

import Foundation

public actor LoginShell {
    public struct Configuration: Sendable {
        public var shell: URL
        public var timeout: Duration
        /// How long after a failed capture the fallback answers before the
        /// shell is asked again. Not at once: a profile slow enough to miss
        /// the timeout would cost every spawn and every status check the
        /// whole timeout, and start a shell each time.
        public var retryAfter: Duration

        /// `CLILocator`'s own timer is set past this, so the two never race.
        public static let defaultTimeout: Duration = .seconds(10)

        public init(shell: URL = URL(fileURLWithPath: "/bin/zsh"), timeout: Duration = Configuration.defaultTimeout,
                    retryAfter: Duration = .seconds(60))
        {
            self.shell = shell
            self.timeout = timeout
            self.retryAfter = retryAfter
        }
    }

    private let host: any ProcessHost
    private let configuration: Configuration
    private let base: [String: String]
    private let now: @Sendable () -> ContinuousClock.Instant
    /// A capture that answered: kept until a `recapture` answers.
    private var captured: [String: String]?
    /// The capture under way, one at a time. Callers that arrive together
    /// at launch — the status check and the warm spawn — share the first, so
    /// they cost the profile one shell, and a second that failed cannot
    /// overwrite a first that answered.
    private var capturing: Task<[String: String]?, Never>?
    /// The last capture's failure: when, for the back-off, and why, for
    /// `lookup`. Read only while nothing is `captured`.
    private var failure: (at: ContinuousClock.Instant, reason: Unavailable)?
    /// How many callers joined a capture already under way, and how many
    /// captures were started; the tests read these rather than a timing.
    private(set) var joinedCaptures = 0
    private(set) var capturesStarted = 0

    /// - Parameters:
    ///   - base: Glint's own environment, from which only the few variables a
    ///     login shell needs to start are passed on.
    ///   - now: the back-off's clock, so a test can move it.
    public init(host: any ProcessHost, configuration: Configuration = Configuration(),
                base: [String: String] = ProcessInfo.processInfo.environment,
                now: @escaping @Sendable () -> ContinuousClock.Instant = { ContinuousClock.now })
    {
        self.host = host
        self.configuration = configuration
        self.base = base
        self.now = now
    }

    /// The marker printed before the environment, so whatever an interactive
    /// profile prints first — a greeting, an update prompt — is not mistaken
    /// for a variable.
    static let marker = "GLINT-ENV-BEGIN"

    /// The variables the login shell starts from. **Not** Glint's whole
    /// environment: whatever launched Glint — Finder, a terminal, a development
    /// script — must not leak into what a provider CLI sees. The shell's own
    /// profile builds the rest, which is the point of asking it.
    var startingEnvironment: [String: String] {
        var environment: [String: String] = ["PATH": "/usr/bin:/bin:/usr/sbin:/sbin"]
        for key in ["HOME", "USER", "LOGNAME", "TMPDIR", "LANG", "__CF_USER_TEXT_ENCODING"] {
            if let value = base[key] { environment[key] = value }
        }
        environment["SHELL"] = configuration.shell.path
        return environment
    }

    /// Why `lookup` had only the fallback `PATH` to search: the shell has not
    /// answered this run. `CLILocator` reports it as that — a profile that did
    /// not answer is not a CLI that is not installed, and the Install card is
    /// the wrong thing to show for a `claude` the profile's `PATH` may hold.
    public enum Unavailable: Error, Sendable, Equatable {
        /// No answer within the capture's timeout.
        case timedOut(after: Duration)
        /// The shell could not be started, or printed no `PATH`. One
        /// sentence, which the setup card shows (DESIGN §9.4).
        case failed(reason: String)
    }

    /// What a call is answered with.
    enum Answer {
        case captured([String: String])
        /// The fallback, because the last capture failed.
        case fallback(Unavailable)
        /// The fallback, for a caller that gave up before the run's first
        /// capture had an answer.
        case gaveUp
    }

    /// The captured environment, or — if the shell does not answer in time —
    /// the starting environment with the usual CLI folders on `PATH`. Never
    /// throws: a slow profile must cost the user a working engine at worst,
    /// not a crash.
    ///
    /// A caller that is cancelled gets the fallback at once, and leaves the
    /// capture running for the others: it is not that caller's to stop, and
    /// its cancellation is not a shell that did not answer.
    public func environment() async -> [String: String] {
        if case let .captured(environment) = await current() { return environment }
        return fallbackEnvironment
    }

    func current() async -> Answer {
        if let captured { return .captured(captured) }
        if let failure {
            // Asked once and failed: no caller waits on the shell again this
            // run. A profile that is always slower than the timeout — one
            // that waits on the network while the Mac is offline — would
            // otherwise cost the first call after every back-off the whole
            // timeout: the first turn after each wake, 10 s before `claude`
            // is spawned, to end with this fallback anyway. So the fallback
            // answers at once, and past the back-off the shell is asked
            // again behind it; the next caller gets what it said.
            if capturing == nil, now() - failure.at >= configuration.retryAfter { _ = startCapture() }
            return .fallback(failure.reason)
        }
        // The run's first capture: the one wait a caller pays.
        let shared: Task<[String: String]?, Never>
        if let capturing {
            joinedCaptures += 1
            shared = capturing
        } else {
            shared = startCapture()
        }
        if let environment = await Self.answer(of: shared) { return .captured(environment) }
        return failure.map { .fallback($0.reason) } ?? .gaveUp
    }

    /// Asks the shell again, now: `Check again` on a setup card, after the
    /// user installed a CLI through npm, nvm, volta or bun whose folder only
    /// a fresh login shell puts on `PATH` (ENGINES §3.2, M6a D26).
    ///
    /// **Exactly one shell per call.** A capture already under way is joined
    /// rather than doubled — at launch the status check and the warm spawn may
    /// be waiting on it — and otherwise one new capture starts and is waited
    /// for. Returns when that capture has answered, or failed, or the caller
    /// gave up.
    ///
    /// The environment it replaces is forgotten **when the new one answers**,
    /// not before: callers in between keep the old one rather than waiting on
    /// the shell, and a re-capture that fails — a profile slow this once —
    /// leaves the last good environment in place rather than turning a working
    /// `PATH` into the fallback.
    public func recapture() async {
        let shared: Task<[String: String]?, Never>
        if let capturing {
            joinedCaptures += 1
            shared = capturing
        } else {
            shared = startCapture()
        }
        _ = await Self.answer(of: shared)
    }

    private func startCapture() -> Task<[String: String]?, Never> {
        capturesStarted += 1
        // Unstructured, so no caller's cancellation reaches the shell.
        let task = Task { await self.capture() }
        capturing = task
        return task
    }

    /// One shell, start to finish. Only an answer with a `PATH` is kept; any
    /// other outcome is the fallback until the back-off has passed.
    private func capture() async -> [String: String]? {
        defer { capturing = nil }
        let spec = SpawnSpec(
            executable: configuration.shell,
            arguments: ["-lic", "printf '\\0\(Self.marker)\\0'; env -0"],
            environment: startingEnvironment,
            workingDirectory: URL(fileURLWithPath: base["HOME"] ?? NSHomeDirectory())
        )
        let reason: Unavailable
        do {
            let result = try await host.run(spec, timeout: configuration.timeout)
            if let parsed = Self.parse(result.output), parsed["PATH"] != nil {
                EngineLog.engine.info("login-shell environment captured: \(parsed.count, privacy: .public) variables")
                captured = parsed
                return parsed
            }
            EngineLog.engine.error("the login shell printed no PATH after the marker")
            reason = .failed(reason: "Your login shell's environment couldn't be read.")
        } catch ProcessHostError.timedOut {
            EngineLog.engine.error("the login shell did not answer within its timeout")
            reason = .timedOut(after: configuration.timeout)
        } catch ProcessHostError.outputTooLarge {
            EngineLog.engine.error("the login shell printed more than run() reads")
            reason = .failed(reason: "Your login shell's environment couldn't be read.")
        } catch {
            EngineLog.engine.error("the login shell could not be run (\(String(describing: error), privacy: .public))")
            reason = .failed(reason: "Your login shell couldn't be started.")
        }
        let retry = configuration.retryAfter.components.seconds
        EngineLog.engine.error("""
        using a fallback environment; the login shell is asked again after \(retry, privacy: .public) s
        """)
        failure = (now(), reason)
        return nil
    }

    /// The shared capture's answer — or `nil` at once for a caller cancelled
    /// first. Awaiting the task's value alone would hold a cancelled caller
    /// until the shell ended: a task's value cannot be cancelled.
    private static func answer(of shared: Task<[String: String]?, Never>) async -> [String: String]? {
        let first = FirstGiven<[String: String]?>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                first.wait(with: continuation)
                Task { first.give(await shared.value) }
            }
        } onCancel: {
            first.give(nil)
        }
    }

    var fallbackEnvironment: [String: String] {
        var environment = startingEnvironment
        let home = environment["HOME"] ?? NSHomeDirectory()
        environment["PATH"] = ["\(home)/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", environment["PATH"] ?? ""]
            .filter { !$0.isEmpty }
            .joined(separator: ":")
        return environment
    }

    /// The `CLILocator` step 4 lookup: the tool on the captured `PATH`.
    /// Searching the captured `PATH` asks the shell nothing new, so it shares
    /// the one capture rather than starting a second shell.
    ///
    /// `nil` only when the shell answered and its `PATH` has no such tool:
    /// that alone is "not installed". With no answer in hand the fallback
    /// `PATH` is searched, and a tool found there is used; when it is not
    /// there either, `Unavailable` is thrown — that the shell has not
    /// answered is all that is known. A caller that gave up gets
    /// `CancellationError`.
    public func lookup(_ toolName: String, isExecutable: @Sendable (String) -> Bool) async throws -> URL? {
        let answer = await current()
        let environment = if case let .captured(environment) = answer { environment } else { fallbackEnvironment }
        for directory in (environment["PATH"] ?? "").split(separator: ":") where !directory.isEmpty {
            let candidate = "\(directory)/\(toolName)"
            if isExecutable(candidate) { return URL(fileURLWithPath: candidate) }
        }
        switch answer {
        case .captured: return nil
        case let .fallback(reason): throw reason
        case .gaveUp: throw CancellationError()
        }
    }

    /// `KEY=VALUE` pairs, NUL-separated, after the marker. Values may contain
    /// `=` and newlines; only the first `=` splits.
    ///
    /// Bytes, not one string, as in the spike it was ported from
    /// (`capture_login_shell_env`): decoded whole, a single byte that is not
    /// UTF-8 — in a profile's greeting, or in any one variable — threw the
    /// whole capture away. Each entry is decoded on its own, and one that
    /// does not decode, or whose name no shell could export, costs only
    /// itself (`LoginShellParseTests`).
    static func parse(_ output: Data) -> [String: String]? {
        let bytes = [UInt8](output)
        let start = [0] + Array(marker.utf8) + [0]
        guard let found = bytes.indices.first(where: { bytes[$0...].starts(with: start) }) else { return nil }
        var environment: [String: String] = [:]
        for entry in bytes[(found + start.count)...].split(separator: 0, omittingEmptySubsequences: true) {
            guard let text = String(bytes: entry, encoding: .utf8),
                  let equals = text.firstIndex(of: "=")
            else { continue }
            let key = String(text[..<equals])
            guard isVariableName(key) else { continue }
            environment[key] = String(text[text.index(after: equals)...])
        }
        return environment.isEmpty ? nil : environment
    }

    /// `^[A-Za-z_][A-Za-z0-9_]*$`, the spike's `ENV_KEY_RE`: what a shell can
    /// export. Anything else after the marker is not a variable — a bash
    /// function's `BASH_FUNC_name%%`, noise from a profile — and is skipped.
    static func isVariableName(_ key: String) -> Bool {
        guard let first = key.utf8.first, !digits.contains(first) else { return false }
        return key.utf8.allSatisfy { $0 == UInt8(ascii: "_") || digits.contains($0) || letters.contains($0) }
    }

    private static let digits = UInt8(ascii: "0") ... UInt8(ascii: "9")
    private static let letters = Set(UInt8(ascii: "A") ... UInt8(ascii: "Z"))
        .union(UInt8(ascii: "a") ... UInt8(ascii: "z"))
}

/// Resumes a continuation once, with the first value given — even one given
/// before the continuation is there to take it: a cancellation handler runs
/// at once for a caller that was cancelled before it asked.
private final class FirstGiven<Value: Sendable>: @unchecked Sendable {
    private enum State {
        case empty
        case waiting(CheckedContinuation<Value, Never>)
        case given(Value)
        case done
    }

    private let lock = NSLock()
    private var state = State.empty

    func wait(with continuation: CheckedContinuation<Value, Never>) {
        lock.lock()
        guard case let .given(value) = state else {
            state = .waiting(continuation)
            lock.unlock()
            return
        }
        state = .done
        lock.unlock()
        continuation.resume(returning: value)
    }

    func give(_ value: Value) {
        lock.lock()
        switch state {
        case .empty:
            state = .given(value)
            lock.unlock()
        case let .waiting(continuation):
            state = .done
            lock.unlock()
            continuation.resume(returning: value)
        case .given, .done:
            lock.unlock()
        }
    }
}
