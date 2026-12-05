//  LoginShellTests.swift — the capture's retry, its sharing, a caller that
//  gives up, and what `CLILocator` makes of a shell that has not answered.
//
//  In memory: the shell is a stub that answers when the test says, or never,
//  and the back-off runs on a clock the test moves. Nothing here spawns a
//  process; `LoginShellProcessTests` covers the real shell and its group.

import Foundation
import Testing
@testable import GlintEngines

/// One in-memory login shell: it prints and exits when told to, and until
/// then hangs — the slow profile the timeout is for.
private final class StubShell: RunningProcess, @unchecked Sendable {
    let processIdentifier: Int32
    let output: AsyncStream<Data>
    private let continuation: AsyncStream<Data>.Continuation
    private let lock = NSLock()
    private var status: Int32?
    private var waiters: [CheckedContinuation<Int32, Never>] = []
    private var sent: [ProcessSignal] = []

    init(pid: Int32) {
        processIdentifier = pid
        (output, continuation) = AsyncStream<Data>.makeStream(bufferingPolicy: .unbounded)
    }

    var signals: [ProcessSignal] { lock.withLock { sent } }

    func answer(_ data: Data) {
        continuation.yield(data)
        end(0)
    }

    private func end(_ code: Int32) {
        let waiting = lock.withLock { () -> [CheckedContinuation<Int32, Never>]? in
            guard status == nil else { return nil }
            status = code
            let waiting = waiters
            waiters = []
            return waiting
        }
        guard let waiting else { return }
        continuation.finish()
        for waiter in waiting { waiter.resume(returning: code) }
    }

    func write(_: String) throws {}
    func closeInput() {}

    func send(_ signal: ProcessSignal) {
        lock.withLock { sent.append(signal) }
        end(signal == .kill ? 9 : 15)
    }

    var isRunning: Bool { lock.withLock { status == nil } }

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
}

/// How one stub shell behaves.
enum StubShellBehaviour: Sendable, CustomTestStringConvertible {
    case answers(Data)
    /// Hangs until the test answers it, or `run` kills it.
    case hangs
    /// The launch itself fails: a missing or unlaunchable shell.
    case cannotLaunch

    var testDescription: String {
        switch self {
        case let .answers(data): "answers \(data.count) bytes"
        case .hangs: "hangs"
        case .cannotLaunch: "cannot launch"
        }
    }
}

/// Launches one `StubShell` per call, each behaving as the next in the
/// queue (the last repeats).
private final class StubShellHost: ProcessHost, @unchecked Sendable {
    private let lock = NSLock()
    private var queue: [StubShellBehaviour]
    private var made: [StubShell] = []
    private var attempts = 0

    init(_ behaviours: [StubShellBehaviour]) { queue = behaviours }

    /// Every launch asked for, those that failed included.
    var launches: Int { lock.withLock { attempts } }
    var shells: [StubShell] { lock.withLock { made } }

    func launch(_: SpawnSpec) throws -> any RunningProcess {
        let (behaviour, shell) = lock.withLock { () -> (StubShellBehaviour, StubShell) in
            attempts += 1
            let behaviour = queue.count > 1 ? queue.removeFirst() : queue[0]
            let shell = StubShell(pid: Int32(1000 + attempts))
            if case .cannotLaunch = behaviour {} else { made.append(shell) }
            return (behaviour, shell)
        }
        switch behaviour {
        case let .answers(data): shell.answer(data)
        case .hangs: break
        case .cannotLaunch: throw POSIXError(.ENOENT)
        }
        return shell
    }
}

/// The back-off's clock, moved by the test rather than by waiting.
private final class MovableClock: @unchecked Sendable {
    private let lock = NSLock()
    private let start = ContinuousClock.now
    private var elapsed: Duration = .zero

    func now() -> ContinuousClock.Instant { lock.withLock { start + elapsed } }
    func advance(by duration: Duration) { lock.withLock { elapsed += duration } }
}

/// The production back-off, never one of the test's own: the 59 s and 61 s
/// the tests move the clock by are what pin it.
private func makeShell(_ host: StubShellHost, clock: MovableClock = MovableClock(),
                       timeout: Duration = .milliseconds(50)) -> LoginShell
{
    LoginShell(host: host,
               configuration: .init(timeout: timeout),
               base: ["HOME": "/Users/tester"],
               now: { clock.now() })
}

/// Polls `condition` until it holds or `limit` passes: what a test waits on
/// instead of a sleep that happens to be long enough.
private func eventually(within limit: Duration = .seconds(10),
                        _ condition: @Sendable () async -> Bool) async -> Bool
{
    let clock = ContinuousClock()
    let deadline = clock.now + limit
    while clock.now < deadline {
        if await condition() { return true }
        try? await Task.sleep(for: .milliseconds(10))
    }
    return await condition()
}

private let answered = ShellOutput.text(ShellOutput.captured)
private let capturedEnvironment = ShellOutput.capturedEnvironment
/// Where the profile in `answered` puts the CLI: on its `PATH`, on no known path.
private let nvmClaude = "/Users/tester/.nvm/bin/claude"

/// Step 4 over `shell`, with a filesystem on which only `executables` exist.
private func locator(over shell: LoginShell, executables: Set<String> = [nvmClaude]) -> CLILocator {
    CLILocator(
        fileProbe: CLILocator.FileProbe { executables.contains($0) },
        loginShell: { name in try await shell.lookup(name, isExecutable: { executables.contains($0) }) }
    )
}

@Suite("LoginShell: retry and sharing")
struct LoginShellCaptureTests {
    /// Every way a capture can fail used to be kept for the whole app run,
    /// so one slow login cost a weeks-long run its `PATH` and
    /// `CLAUDE_CONFIG_DIR`. Now the fallback stands until the back-off has
    /// passed — during it no shell is started, so a slow profile is not
    /// started again on every call — and then the shell is asked again,
    /// behind the fallback, which answers the call that asked.
    @Test(.timeLimit(.minutes(1)), arguments: [
        StubShellBehaviour.hangs,
        .cannotLaunch,
        .answers(Data("a profile that printed no marker".utf8)),
        .answers(ShellOutput.text(["HOME=/Users/tester", "CLAUDE_CONFIG_DIR=/x"])),
    ])
    func aFailedCaptureIsAskedAgainAfterTheBackOff(failure: StubShellBehaviour) async {
        let host = StubShellHost([failure, .answers(answered)])
        let clock = MovableClock()
        let shell = makeShell(host, clock: clock)
        let fallback = await shell.fallbackEnvironment

        #expect(await shell.environment() == fallback)
        clock.advance(by: .seconds(59))
        #expect(await shell.environment() == fallback)
        #expect(await shell.capturesStarted == 1, "the shell was asked again inside the back-off")

        clock.advance(by: .seconds(2))
        #expect(await shell.environment() == fallback, "a call waited for the shell to be asked again")
        #expect(await shell.capturesStarted == 2, "the shell was not asked again after the back-off")
        #expect(await eventually { await shell.environment() == capturedEnvironment },
                "a failed capture was kept past its back-off")
        #expect(host.launches == 2)

        // A good capture is kept: the shell is not asked a third time.
        clock.advance(by: .seconds(3600))
        #expect(await shell.environment() == capturedEnvironment)
        #expect(host.launches == 2)
    }

    /// Only the run's first capture is ever waited for. A profile that is
    /// always slower than the timeout — one that waits on the network while
    /// the Mac is offline — would otherwise cost the first call after every
    /// back-off the whole timeout: the first turn after each wake, 10 s
    /// before `claude` is even spawned, to end with the fallback anyway.
    /// The retry hangs for 30 s here, so a call that waited for it is seen.
    @Test(.timeLimit(.minutes(1)), arguments: [
        StubShellBehaviour.cannotLaunch,
        .answers(Data("a profile that printed no marker".utf8)),
    ])
    func afterAFailureNoCallWaitsForTheShell(failure: StubShellBehaviour) async throws {
        let host = StubShellHost([failure, .hangs])
        let clock = MovableClock()
        let shell = makeShell(host, clock: clock, timeout: .seconds(30))
        let fallback = await shell.fallbackEnvironment
        #expect(await shell.environment() == fallback)

        clock.advance(by: .seconds(61))
        for call in ["the call that asks again", "a call while it is asked"] {
            let answer = await RealProcess.within(.seconds(5)) { await shell.environment() }
            #expect(answer == fallback, "\(call) waited for a shell that did not answer")
        }
        // One shell at a time: the second call did not start another.
        #expect(await shell.capturesStarted == 2)

        // What the shell says when it does answer is the next call's.
        #expect(await eventually { host.launches == 2 && host.shells.last?.isRunning == true })
        try #require(host.shells.last).answer(answered)
        #expect(await eventually { await shell.environment() == capturedEnvironment })
        #expect(host.launches == 2)
    }

    /// At launch the status check and the warm spawn both reach the shell.
    /// They share one: two shells cost the profile twice, and a second that
    /// failed could overwrite a first that had answered.
    @Test(.timeLimit(.minutes(1)))
    func concurrentCallersShareOneShell() async throws {
        let host = StubShellHost([.hangs])
        let shell = makeShell(host, timeout: .seconds(30))
        let first = Task { await shell.environment() }
        let second = Task { await shell.environment() }

        // Both are in: one is waiting on the other's shell, or — the bug —
        // each has started its own.
        #expect(await eventually { await shell.joinedCaptures == 1 || host.launches >= 2 })
        for stub in host.shells { stub.answer(answered) }

        #expect(await first.value == capturedEnvironment)
        #expect(await second.value == capturedEnvironment)
        #expect(host.launches == 1)
    }

    /// A caller that gives up — a cancelled status check, the locator's
    /// backstop — is answered at once with the fallback, and leaves the shell
    /// running for everyone else: its cancellation is not a shell that did
    /// not answer, and must not be remembered as one.
    @Test(.timeLimit(.minutes(1)))
    func aCancelledCallerDoesNotSpoilTheCapture() async throws {
        let host = StubShellHost([.hangs])
        let shell = makeShell(host, timeout: .seconds(30))
        let fallback = await shell.fallbackEnvironment
        let impatient = Task { await shell.environment() }
        #expect(await eventually { host.launches == 1 })

        impatient.cancel()
        let gaveUp = await RealProcess.within(.seconds(5)) { await impatient.value }
        #expect(gaveUp == fallback, "a cancelled caller was kept waiting for a shell it had given up on")

        let stub = try #require(host.shells.first)
        #expect(stub.signals.isEmpty, "one caller's cancellation killed the shell everyone shares")
        stub.answer(answered)
        #expect(await shell.environment() == capturedEnvironment)
        #expect(host.launches == 1)
    }

    /// The same for a caller that was cancelled before it asked: its
    /// cancellation handler runs before it waits.
    @Test(.timeLimit(.minutes(1)))
    func aCallerCancelledBeforeItAsksIsAnsweredAtOnce() async throws {
        let host = StubShellHost([.hangs])
        let shell = makeShell(host, timeout: .seconds(30))
        let fallback = await shell.fallbackEnvironment
        let answer = await RealProcess.within(.seconds(5)) { () -> [String: String] in
            withUnsafeCurrentTask { $0?.cancel() }
            return await shell.environment()
        }
        #expect(answer == fallback)

        // The shell it started runs on, and serves the next caller.
        #expect(await eventually { host.shells.count == 1 })
        let stub = try #require(host.shells.first)
        stub.answer(answered)
        #expect(await shell.environment() == capturedEnvironment)
        #expect(host.launches == 1)
    }

    /// The production defaults ENGINES §3.2 states. Every test above builds
    /// on them, but one that reads them back is what fails, by name, if
    /// either moves: a back-off of zero would start a slow profile's shell
    /// again on every spawn and every status check.
    @Test func theDefaultsAreTheDocumentedOnes() {
        #expect(LoginShell.Configuration().timeout == .seconds(10))
        #expect(LoginShell.Configuration().retryAfter == .seconds(60))
    }
}

@Suite("LoginShell: CLILocator step 4")
struct LoginShellLookupTests {
    /// A shell that has not answered is said to be one: `claude` installed
    /// through nvm, volta or bun is on no known path, only on the profile's
    /// `PATH`, and calling it not installed showed the Install card for a
    /// CLI the user has. The fallback answers while the shell is asked
    /// again, and the tool is found once it has answered.
    @Test(.timeLimit(.minutes(1)))
    func aShellThatHasNotAnsweredIsSaidToBeOneUntilItAnswers() async throws {
        let host = StubShellHost([.hangs, .answers(answered)])
        let clock = MovableClock()
        let shell = makeShell(host, clock: clock)
        let locator = locator(over: shell)
        let didNotAnswer = CLILocator.Failure.loginShellTimedOut(tool: "claude", seconds: 0.05)

        #expect(await locator.locate(.claude) == .failure(didNotAnswer))
        #expect(didNotAnswer.engineStatus != .notInstalled)

        clock.advance(by: .seconds(61))
        #expect(await locator.locate(.claude) == .failure(didNotAnswer),
                "the call that asked the shell again was not answered from the fallback")
        let found = CLILocator.Located(url: URL(fileURLWithPath: nvmClaude), source: .loginShell)
        #expect(await eventually { await locator.locate(.claude) == .success(found) })
        #expect(host.launches == 2)
    }

    /// A shell that cannot start, prints no `PATH`, or floods past what
    /// `run` reads, is the same: an error that says what happened, not "not
    /// installed".
    @Test(.timeLimit(.minutes(1)), arguments: [
        (StubShellBehaviour.cannotLaunch, "Your login shell couldn't be started."),
        (.answers(Data("a profile that printed no marker".utf8)), "Your login shell's environment couldn't be read."),
        (.answers(Data(count: (1 << 20) + 1)), "Your login shell's environment couldn't be read."),
    ])
    func aShellThatFailedIsAnErrorNotAMissingCLI(failure: StubShellBehaviour, sentence: String) async {
        let shell = makeShell(StubShellHost([failure]))
        let result = await locator(over: shell).locate(.claude)
        #expect(result == .failure(.loginShellFailed(tool: "claude", reason: sentence)))
        if case let .failure(failure) = result {
            #expect(failure.engineStatus == .error(sentence))
        }
    }

    /// The fallback `PATH` is still searched, and what it finds is used: a
    /// shell that did not answer costs only the tools that are on no folder
    /// the fallback knows.
    @Test(.timeLimit(.minutes(1)))
    func aToolOnTheFallbackPathIsStillFound() async throws {
        let shell = makeShell(StubShellHost([.cannotLaunch]))
        let found = try await locator(over: shell, executables: ["/usr/bin/claude"]).locate(.claude).get()
        #expect(found == CLILocator.Located(url: URL(fileURLWithPath: "/usr/bin/claude"), source: .loginShell))
    }

    /// A shell that answered and has no `claude` on its `PATH` is the one
    /// case that is "not installed".
    @Test(.timeLimit(.minutes(1)))
    func aToolTheAnsweredPathLacksIsNotInstalled() async {
        let shell = makeShell(StubShellHost([.answers(answered)]))
        let result = await locator(over: shell, executables: []).locate(.claude)
        guard case let .failure(failure) = result, case .notFound = failure else {
            Issue.record("expected .notFound, got \(result)")
            return
        }
        #expect(failure.engineStatus == .notInstalled)
    }

    /// A lookup whose caller gave up before the first capture answered is
    /// told it was cancelled: nothing is known about the tool yet, and `nil`
    /// would read as "not installed".
    @Test(.timeLimit(.minutes(1)))
    func aLookupThatGaveUpIsCancelledNotNotFound() async {
        let host = StubShellHost([.hangs])
        let shell = makeShell(host, timeout: .seconds(30))
        let outcome = await RealProcess.within(.seconds(5)) { () -> String in
            withUnsafeCurrentTask { $0?.cancel() }
            do {
                let found = try await shell.lookup("claude", isExecutable: { _ in false })
                return "returned \(String(describing: found))"
            } catch is CancellationError {
                return "cancelled"
            } catch {
                return "threw \(error)"
            }
        }
        #expect(outcome == "cancelled")
        #expect(await eventually { host.shells.count == 1 })
        host.shells.first?.answer(answered)
    }

    /// The two timers must not race: when the locator's fired first, a lookup
    /// it cancelled was taken for a shell that did not answer. The capture's
    /// own timeout decides; the locator's is a backstop past it.
    @Test func theLocatorsTimerOutlastsTheCaptures() {
        #expect(CLILocator().loginShellTimeout > LoginShell.Configuration().timeout)
    }
}
