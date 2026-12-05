//  FoundationProcessHostTests.swift — the real host, against real processes.
//
//  Until these, `FoundationProcessHost` had never run: every engine test used
//  an in-memory process. These drive it with the system's own small tools, so
//  what they prove is the plumbing — pipes, handlers, signals, `run`'s bounds,
//  the login-shell capture — and nothing about a provider CLI.

import Darwin
import Foundation
import Testing
@testable import GlintEngines

@Suite("FoundationProcessHost against real processes")
struct FoundationProcessHostTests {
    let host = FoundationProcessHost()

    @Test(.timeLimit(.minutes(1)))
    func aCommandRunsToCompletion() async throws {
        let result = try await host.run(RealProcess.spec("/bin/echo", ["hello"]), timeout: .seconds(10))
        #expect(result.status == 0)
        #expect(String(decoding: result.output, as: UTF8.self) == "hello\n")
    }

    @Test(.timeLimit(.minutes(1)))
    func theExitStatusIsTheChilds() async throws {
        let result = try await host.run(RealProcess.spec("/bin/sh", ["-c", "exit 7"]), timeout: .seconds(10))
        #expect(result.status == 7)
    }

    /// The engine-spawn rule at the OS boundary (CLAUDE.md): the child sees
    /// the spec's environment and nothing of the process that launched it, and
    /// runs in the spec's folder, not the launcher's.
    @Test(.timeLimit(.minutes(1)))
    func theChildSeesOnlyTheSpecsEnvironmentAndFolder() async throws {
        let environment = try await host.run(
            RealProcess.spec("/usr/bin/env", environment: ["GLINT_ONLY": "1"]), timeout: .seconds(10)
        )
        #expect(String(decoding: environment.output, as: UTF8.self) == "GLINT_ONLY=1\n")

        let folder = try RealProcess.temporaryFolder("cwd")
        let directory = try await host.run(RealProcess.spec("/bin/pwd", ["-P"], in: folder), timeout: .seconds(10))
        let printed = String(decoding: directory.output, as: UTF8.self).trimmingCharacters(in: .newlines)
        // Both sides through the same resolution: `pwd -P` prints /private/var,
        // and `resolvingSymlinksInPath` deliberately strips /private again.
        #expect(URL(fileURLWithPath: printed).resolvingSymlinksInPath().path == folder.resolvingSymlinksInPath().path)
    }

    /// stdin to stdout and back with `/bin/cat`; then closing stdin is the end
    /// of file that makes the child exit — the CLI's own cue to finish
    /// (ENGINES §3.8). A host whose `closeInput` does nothing leaves `cat`
    /// waiting forever.
    @Test(.timeLimit(.minutes(1)))
    func closingInputIsTheEndOfFile() async throws {
        let process = try host.launch(RealProcess.spec("/bin/cat"))
        try process.write("one line\n")
        let finished = await RealProcess.within(.seconds(10)) { () -> (Data, Int32) in
            var collected = Data()
            var closed = false
            for await chunk in process.output {
                collected.append(chunk)
                if !closed, collected == Data("one line\n".utf8) {
                    closed = true
                    process.closeInput()
                }
            }
            return (collected, await process.exitStatus())
        }
        let (output, status) = try #require(finished, "cat did not finish after its stdin was closed")
        #expect(String(decoding: output, as: UTF8.self) == "one line\n")
        #expect(status == 0)
    }

    /// The output stream ends when the child does, with its stdin still open:
    /// the path a CLI that dies mid-turn takes, and the only way the engine
    /// learns of it (`ended(generation:)`).
    @Test(.timeLimit(.minutes(1)))
    func theOutputEndsWhenTheChildExits() async throws {
        let process = try host.launch(RealProcess.spec("/bin/sh", ["-c", "echo bye"]))
        let output = await RealProcess.within(.seconds(10)) { () -> Data in
            var collected = Data()
            for await chunk in process.output { collected.append(chunk) }
            return collected
        }
        #expect(output.map { String(decoding: $0, as: UTF8.self) } == "bye\n",
                "the output stream did not end when the child exited")
        #expect(await RealProcess.within(.seconds(10)) { await process.exitStatus() } == 0)
    }

    /// 1 MB on stderr before one word on stdout. A host that does not drain
    /// stderr leaves the child blocked on a full pipe after 64 KB, and the
    /// word never comes. (Drained and counted, never kept: CLAUDE.md, logging.)
    @Test(.timeLimit(.minutes(1)))
    func aFloodOnStderrDoesNotBlockTheChild() async throws {
        let result = try await host.run(
            RealProcess.spec("/bin/sh", ["-c", "head -c 1048576 /dev/zero >&2; echo done"]), timeout: .seconds(15)
        )
        #expect(String(decoding: result.output, as: UTF8.self) == "done\n")
    }

    // MARK: The start-up window (XR-7, CR-12a)

    static let words = ["--strict-config", "web_search", "features.shell_tool"]

    /// A child that dies at start-up naming one of Glint's words — the last
    /// line it writes as it goes — is read for that word and no other.
    @Test(.timeLimit(.minutes(1)))
    func aStartupDeathIsReadForGlintsWords() async throws {
        let process = try host.launch(RealProcess.spec(
            "/bin/sh", ["-c", "printf \"error: unexpected argument '--strict-config' found\\n\" >&2; exit 2"],
            keepsStartupError: true
        ))
        #expect(await RealProcess.within(.seconds(10)) { await process.exitStatus() } == 2)
        let named = await RealProcess.within(.seconds(10)) { await process.startupErrorNames(among: Self.words) }
        #expect(named == ["--strict-config"])
    }

    /// What stderr said before the window closed is dropped with it, and
    /// nothing written after is kept. Mutation: keep the text on close, or
    /// keep reading after it — each goes red.
    @Test(.timeLimit(.minutes(1)))
    func closingTheWindowDropsWhatStderrSaid() async throws {
        let process = try host.launch(RealProcess.spec(
            "/bin/sh", ["-c", "printf 'web_search\\n' >&2; read line; printf 'features.shell_tool\\n' >&2; exit 1"],
            keepsStartupError: true
        ))
        // Read while it waits: the first line is held — so the drop below is
        // the close's doing, not a line that never arrived.
        var held: Set<String> = []
        for _ in 0 ..< 50 where held.isEmpty {
            held = await process.startupErrorNames(among: Self.words)
        }
        #expect(held == ["web_search"])
        process.closeStartupWindow()
        try process.write("go\n")
        #expect(await RealProcess.within(.seconds(10)) { await process.exitStatus() } == 1)
        let named = await RealProcess.within(.seconds(10)) { await process.startupErrorNames(among: Self.words) }
        #expect(named == [])
    }

    /// A spawn that does not ask keeps nothing: its stderr is counted and
    /// never kept — every Claude process (CLAUDE.md, logging). Mutation: keep
    /// for every spawn — this goes red.
    @Test(.timeLimit(.minutes(1)))
    func aSpawnThatDoesNotAskKeepsNothing() async throws {
        let process = try host.launch(RealProcess.spec("/bin/sh", ["-c", "printf 'web_search\\n' >&2; exit 1"]))
        #expect(await RealProcess.within(.seconds(10)) { await process.exitStatus() } == 1)
        let named = await RealProcess.within(.seconds(10)) { await process.startupErrorNames(among: Self.words) }
        #expect(named == [])
    }

    /// Only the first `startupErrorLimit` bytes are kept: a word past them is
    /// never read.
    @Test(.timeLimit(.minutes(1)), arguments: [(1000, true), (FoundationProcess.startupErrorLimit + 1000, false)])
    func onlyTheFirstBytesAreKept(padding: Int, read: Bool) async throws {
        let process = try host.launch(RealProcess.spec(
            "/bin/sh", ["-c", "head -c \(padding) /dev/zero | tr '\\0' x >&2; printf ' web_search\\n' >&2; exit 1"],
            keepsStartupError: true
        ))
        #expect(await RealProcess.within(.seconds(10)) { await process.exitStatus() } == 1)
        let named = await RealProcess.within(.seconds(10)) { await process.startupErrorNames(among: Self.words) }
        #expect(named == (read ? ["web_search"] : []))
    }

    @Test(.timeLimit(.minutes(1)))
    func aMegabyteOfOutputArrivesWhole() async throws {
        let result = try await host.run(
            RealProcess.spec("/bin/sh", ["-c", "head -c 1048576 /dev/zero"]), timeout: .seconds(15),
            outputLimit: 2 << 20
        )
        #expect(result.output.count == 1_048_576)
        #expect(result.output.allSatisfy { $0 == 0 })
    }

    /// Each signal is the one its name says. A death by signal reads as
    /// Foundation reports it — the signal's own number, not a shell's 128 + n
    /// (`FakeClaudeProcess` says 143 and 137; nothing in the engine reads it).
    @Test(.timeLimit(.minutes(1)), arguments: [
        (ProcessSignal.interrupt, SIGINT), (ProcessSignal.terminate, SIGTERM), (ProcessSignal.kill, SIGKILL),
    ])
    func eachSignalIsTheOneItsNameSays(signal: ProcessSignal, number: Int32) async throws {
        let process = try host.launch(RealProcess.spec("/bin/sleep", ["30"]))
        process.send(signal)
        #expect(await RealProcess.within(.seconds(10)) { await process.exitStatus() } == number)
        #expect(await RealProcess.isGone(process.processIdentifier))
    }

    /// A child that ignores SIGTERM outlives it, and SIGKILL still ends it:
    /// why the quit sequence has a third step (ENGINES §3.8).
    @Test(.timeLimit(.minutes(1)))
    func sigkillEndsWhatSigtermCannot() async throws {
        // SIG_IGN survives `exec`, so `sleep` itself ignores SIGTERM. It says
        // when the trap is in place, so the signal cannot arrive before it.
        let process = try host.launch(RealProcess.spec("/bin/sh", ["-c", "trap '' TERM; echo ready; exec /bin/sleep 30"]))
        var iterator = process.output.makeAsyncIterator()
        let ready = await iterator.next()
        #expect(ready.map { String(decoding: $0, as: UTF8.self) } == "ready\n")

        process.send(.terminate)
        try await Task.sleep(for: .milliseconds(300))
        #expect(process.isRunning, "SIGTERM ended a child that ignores it: this test proves nothing")

        process.send(.kill)
        #expect(await RealProcess.within(.seconds(10)) { await process.exitStatus() } == SIGKILL)
    }

    /// A write to a child that has exited throws, never traps: SIGPIPE's
    /// default action would end the writer — Glint, here the test runner —
    /// instead of letting the engine report `.processDied`.
    @Test(.timeLimit(.minutes(1)))
    func writingToAChildThatHasExitedThrows() async throws {
        let process = try host.launch(RealProcess.spec("/usr/bin/true"))
        #expect(await RealProcess.within(.seconds(10)) { await process.exitStatus() } == 0)

        // More than a pipe buffer, so that if the write end were still
        // connected to a reader the loop would block rather than pass.
        let outcome = await RealProcess.within(.seconds(10)) { () -> String in
            do {
                for _ in 0 ..< 32 { try process.write(String(repeating: "x", count: 4096)) }
                return "every write succeeded"
            } catch {
                return "threw"
            }
        }
        #expect(outcome == "threw")
    }

    @Test(.timeLimit(.minutes(1)))
    func aMissingExecutableThrowsRatherThanTraps() {
        #expect(throws: (any Error).self) {
            _ = try host.launch(RealProcess.spec("/nonexistent/glint-test/claude"))
        }
    }

    /// `run` gives up at its timeout and kills what it gave up on: a status
    /// command that hangs must neither take its caller with it nor linger.
    @Test(.timeLimit(.minutes(1)))
    func runKillsACommandThatOutlivesItsTimeout() async throws {
        let recording = RecordingHost()
        let clock = ContinuousClock()
        let start = clock.now
        await #expect(throws: ProcessHostError.timedOut) {
            _ = try await recording.run(RealProcess.spec("/bin/sleep", ["30"]), timeout: .milliseconds(300))
        }
        #expect(clock.now - start < .seconds(5))
        let pid = try #require(recording.processes.first?.processIdentifier)
        #expect(await RealProcess.isGone(pid), "the timed-out command was left running")
    }

    /// A caller that gives up gets its answer at once, and the command is
    /// killed rather than awaited. `CLILocator`'s own timeout around the login
    /// shell cancels exactly this; without the kill, a shell that hangs holds
    /// the cancelled lookup open until it exits by itself. The answer is the
    /// cancellation, not what the killed command printed: status 9 and an
    /// empty output would read as a command that ran and said nothing.
    @Test(.timeLimit(.minutes(1)))
    func cancellingRunKillsTheCommand() async throws {
        let recording = RecordingHost()
        let running = Task {
            try await recording.run(RealProcess.spec("/bin/sleep", ["30"]), timeout: .seconds(30))
        }
        let process = try #require(await recording.first())
        running.cancel()
        let ended = await RealProcess.within(.seconds(5)) { await running.result }
        let result = try #require(ended, "a cancelled run() waited for its command to exit by itself")
        switch result {
        case let .failure(error):
            #expect(error is CancellationError, "a cancelled run() threw \(error), not the cancellation")
        case let .success(value):
            Issue.record("a cancelled run() returned its killed command's status \(value.status) as a result")
        }
        #expect(await RealProcess.isGone(process.processIdentifier), "the abandoned command was left running")
    }

    /// `exits(within:)` answers by its deadline even for a process that never
    /// exits — the case it exists for — and at once for one that does.
    @Test(.timeLimit(.minutes(1)))
    func waitingForAnExitIsBoundedByItsTimeout() async throws {
        let stubborn = try host.launch(RealProcess.spec("/bin/sleep", ["30"]))
        let answer = await RealProcess.within(.seconds(5)) { await stubborn.exits(within: .milliseconds(300)) }
        #expect(answer == false, "exits(within:) outlived its timeout")
        stubborn.send(.kill)

        let quick = try host.launch(RealProcess.spec("/usr/bin/true"))
        #expect(await RealProcess.within(.seconds(5)) { await quick.exits(within: .seconds(5)) } == true)
    }

    /// …and at its output limit, the same way.
    @Test(.timeLimit(.minutes(1)))
    func runKillsACommandThatFloodsPastItsLimit() async throws {
        let recording = RecordingHost()
        await #expect(throws: ProcessHostError.outputTooLarge) {
            _ = try await recording.run(RealProcess.spec("/usr/bin/yes"), timeout: .seconds(10), outputLimit: 64 << 10)
        }
        let pid = try #require(recording.processes.first?.processIdentifier)
        #expect(await RealProcess.isGone(pid), "the flooding command was left running")
    }

    // MARK: The process group

    /// What `killGroup` stands on: Foundation's `Process` starts the child in
    /// a group of its own, which a job it starts joins. Measured on macOS
    /// 15.7 on 2026-10-04 — and pinned here, so a Foundation that stops doing
    /// it fails this test rather than leaving `killGroup` to kill the child
    /// alone without a word.
    @Test(.timeLimit(.minutes(1)))
    func aChildLeadsAProcessGroupItsJobsJoin() async throws {
        let folder = try RealProcess.temporaryFolder("group")
        let pidFile = folder.appendingPathComponent("job.pid")
        let shell = try host.launch(RealProcess.spec(
            "/bin/sh", ["-c", "\(RealProcess.backgroundJob(writingPidTo: pidFile)); wait"]
        ))
        let job = try #require(await RealProcess.pid(writtenTo: pidFile), "the shell never started its job")
        #expect(getpgid(shell.processIdentifier) == shell.processIdentifier)
        #expect(getpgid(job) == shell.processIdentifier)
        #expect(getpgrp() != shell.processIdentifier, "the child shares the test runner's group")
        shell.killGroup()
        #expect(await RealProcess.isGoneElseKill(job), "killGroup left the shell's job running")
    }

    /// The test above runs `/bin/sh -c`, which never has job control. The
    /// real login shell is `zsh -lic`, and an interactive zsh turns job
    /// control on when it can reach a terminal, putting each job in a group
    /// of its own, out of `-pid`'s reach. Glint, started by launchd, has no
    /// terminal to give it, and then zsh cannot turn it on — not even for a
    /// profile that asks with `setopt monitor` — so the profile's `&` jobs
    /// stay in the shell's group. Measured on macOS 15.7 on 2026-10-04.
    ///
    /// zsh runs here in a session of its own, so it has no terminal whatever
    /// the test runner has. Run from Terminal (measured under `script`), a
    /// zsh that could reach one either stopped trying to take it and never
    /// ran its job — started by Foundation, in a group of its own — or, in
    /// the terminal's own group, took it and put the job in another group,
    /// which killing the shell's group left running. `-f` reads no profile,
    /// so nothing of the user's runs.
    @Test(.timeLimit(.minutes(1)))
    func anInteractiveZshWithNoTerminalKeepsItsJobsInItsGroup() async throws {
        let folder = try RealProcess.temporaryFolder("zsh")
        let pidFile = folder.appendingPathComponent("job.pid")
        let monitor = folder.appendingPathComponent("monitor")
        let script = """
        setopt monitor 2>/dev/null
        if [[ -o monitor ]]; then print on > \(RealProcess.quoted(monitor.path)); \
        else print off > \(RealProcess.quoted(monitor.path)); fi
        \(RealProcess.backgroundJob(writingPidTo: pidFile)); wait
        """
        let shell = try spawnWithNoTerminal("/bin/zsh", ["-f", "-i", "-c", script],
                                            environment: ["PATH": "/usr/bin:/bin", "HOME": folder.path])
        guard let job = await RealProcess.pid(writtenTo: pidFile) else {
            endWithItsGroup(shell)
            Issue.record("zsh never started its job")
            return
        }
        // Read before the kill; the job is checked after it, so a regression
        // costs one red test rather than a stray `sleep`.
        let monitorWas = try? String(contentsOf: monitor, encoding: .utf8)
        let (shellGroup, jobGroup) = (getpgid(shell), getpgid(job))
        endWithItsGroup(shell)

        #expect(monitorWas == "off\n", "zsh with no terminal has job control")
        #expect(shellGroup == shell)
        #expect(jobGroup == shell, "zsh put its job in a group of its own")
        #expect(await RealProcess.isGoneElseKill(job), "killing zsh's group left its job running")
    }

    /// `kill(2)` with `-pid` names a whole group; `0` names the caller's own
    /// and `-1` every process the user owns. So: the group only when the
    /// child leads it, the child alone otherwise, and never those two.
    @Test(arguments: [
        (pid: Int32(4242), group: Int32(4242), target: Int32?(-4242)),
        (pid: 4242, group: 77, target: 4242),
        (pid: 4242, group: -1, target: 4242),
        (pid: 0, group: 0, target: nil),
        (pid: 1, group: 1, target: nil),
        (pid: -5, group: -5, target: nil),
    ])
    func theGroupIsSignalledOnlyWhenTheChildLeadsIt(pid: Int32, group: Int32, target: Int32?) {
        #expect(FoundationProcess.groupKillTarget(pid: pid, group: group) == target)
    }

    /// A command that started a job: a caller that gives up kills the job as
    /// well. Killing the command alone left the job holding the output pipe,
    /// and its read handler, open for as long as it ran.
    @Test(.timeLimit(.minutes(1)))
    func cancellingRunKillsTheCommandsJobsToo() async throws {
        let folder = try RealProcess.temporaryFolder("group")
        let pidFile = folder.appendingPathComponent("job.pid")
        let running = Task {
            try await host.run(RealProcess.spec(
                "/bin/sh", ["-c", "\(RealProcess.backgroundJob(writingPidTo: pidFile)); wait"]
            ), timeout: .seconds(30))
        }
        let job = try #require(await RealProcess.pid(writtenTo: pidFile), "the shell never started its job")
        running.cancel()
        #expect(await RealProcess.within(.seconds(5)) { await running.result } != nil)
        #expect(await RealProcess.isGoneElseKill(job), "a cancelled run() left its command's job running")
    }

    /// …and so does the output limit. The job's pid is written before the
    /// flood starts, so the limit cannot be reached before there is a job.
    @Test(.timeLimit(.minutes(1)))
    func theOutputLimitKillsTheCommandsJobsToo() async throws {
        let folder = try RealProcess.temporaryFolder("group")
        let pidFile = folder.appendingPathComponent("job.pid")
        await #expect(throws: ProcessHostError.outputTooLarge) {
            _ = try await host.run(RealProcess.spec(
                "/bin/sh", ["-c", "\(RealProcess.backgroundJob(writingPidTo: pidFile)); exec /usr/bin/yes"]
            ), timeout: .seconds(10), outputLimit: 64 << 10)
        }
        let job = try #require(await RealProcess.pid(writtenTo: pidFile, within: .zero),
                               "the shell never started its job")
        #expect(await RealProcess.isGoneElseKill(job), "run() at its output limit left its command's job running")
    }
}

@Suite("LoginShell over a real shell process")
struct LoginShellProcessTests {
    /// The capture end to end: a real shell process, a real `env -0`, the
    /// real parser. The shell loads no profile (`ClaudeProcessTestbed`), so
    /// the result is the starting environment — and a profile's greeting,
    /// printed before the marker, is not read as a variable, nor does a byte
    /// in it that is not UTF-8 (octal 351, Latin-1 é) cost the capture.
    @Test(.timeLimit(.minutes(1)))
    func theEnvironmentIsCapturedFromARealShell() async throws {
        let home = try RealProcess.temporaryFolder("home")
        let shell = try ClaudeProcessTestbed.loginShell(
            prelude: #"echo 'GREETING=from a profile'; printf 'Caf\351\n'"#,
            base: ["HOME": home.path, "LANG": "sv_SE.UTF-8", "SECRET_FROM_A_DEV_TERMINAL": "x"]
        )
        let environment = await shell.environment()

        #expect(environment["PATH"] == "/usr/bin:/bin:/usr/sbin:/sbin")
        #expect(environment["HOME"] == home.path)
        #expect(environment["LANG"] == "sv_SE.UTF-8")
        #expect(environment["SHELL"]?.hasSuffix("/zsh") == true)
        #expect(environment["SECRET_FROM_A_DEV_TERMINAL"] == nil)
        #expect(environment["GREETING"] == nil)
    }

    /// A shell that never answers costs its timeout, then the fallback — and
    /// is not left running.
    @Test(.timeLimit(.minutes(1)))
    func aShellThatNeverAnswersFallsBackAndIsKilled() async throws {
        let recording = RecordingHost()
        let shell = try ClaudeProcessTestbed.loginShell(prelude: "exec /bin/sleep 30", host: recording,
                                                        timeout: .milliseconds(500))
        let clock = ContinuousClock()
        let start = clock.now
        let environment = await shell.environment()

        #expect(clock.now - start < .seconds(5))
        #expect(environment == (await shell.fallbackEnvironment))
        let pid = try #require(recording.processes.first?.processIdentifier)
        #expect(await RealProcess.isGone(pid), "the silent shell was left running")
    }

    /// A profile that starts a job and then hangs on it, so the shell never
    /// answers. The timeout's kill takes the job too: killing the shell alone
    /// left the job running, holding the output pipe open. (The test above
    /// `exec`s its sleep, which replaces the shell and so cannot see this.)
    ///
    /// The timeout must outlast the shell's start, or the shell is killed
    /// before it starts its job and the run proves nothing. How long a start
    /// takes is the machine's business — a new script's first run is slow
    /// (`RealProcess.script`) — so each try doubles it rather than guessing.
    @Test(.timeLimit(.minutes(1)))
    func aShellThatHangsOnAJobLeavesNoJobBehind() async throws {
        let folder = try RealProcess.temporaryFolder("profile-job")
        let pidFile = folder.appendingPathComponent("job.pid")
        let script = try ClaudeProcessTestbed.shellScript(
            prelude: "\(RealProcess.backgroundJob(writingPidTo: pidFile)); wait", in: folder
        )
        for seconds in [1, 2, 4, 8] {
            let shell = ClaudeProcessTestbed.loginShell(at: script, timeout: .seconds(seconds),
                                                        base: ["HOME": folder.path])
            let environment = await shell.environment()
            #expect(environment == (await shell.fallbackEnvironment))
            guard let job = await RealProcess.pid(writtenTo: pidFile, within: .zero) else { continue }
            #expect(await RealProcess.isGoneElseKill(job), "the timed-out shell's job was left running")
            return
        }
        Issue.record("the shell never started its job within 8 s")
    }

    /// A profile that leaves a background job holding the shell's stdout: the
    /// shell has printed its environment and exited, but the pipe stays open
    /// until the job ends. The job outlives the timeout, so waiting for end of
    /// file falls back; the timeout leaves room for a new script's slow first
    /// run (`RealProcess.script`) — 2 s did not, under the full suite's load.
    @Test(.timeLimit(.minutes(1)))
    func aProfileThatLeavesAJobRunningStillCaptures() async throws {
        let shell = try ClaudeProcessTestbed.loginShell(prelude: "/bin/sleep 20 &", timeout: .seconds(10))
        let environment = await shell.environment()
        #expect(environment["PATH"] == "/usr/bin:/bin:/usr/sbin:/sbin", "fell back: \(environment["PATH"] ?? "-")")
    }
}

/// `executable` in a session of its own, with no controlling terminal — the
/// state an app launchd started is in — whatever terminal the test runner
/// has; stdin, stdout and stderr are `/dev/null`. Foundation's `Process`
/// cannot start a session, which is why this is not `FoundationProcessHost`.
private func spawnWithNoTerminal(_ executable: String, _ arguments: [String],
                                 environment: [String: String]) throws -> pid_t
{
    var attributes: posix_spawnattr_t?
    posix_spawnattr_init(&attributes)
    defer { posix_spawnattr_destroy(&attributes) }
    posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID))
    var actions: posix_spawn_file_actions_t?
    posix_spawn_file_actions_init(&actions)
    defer { posix_spawn_file_actions_destroy(&actions) }
    for descriptor: Int32 in [0, 1, 2] {
        posix_spawn_file_actions_addopen(&actions, descriptor, "/dev/null", descriptor == 0 ? O_RDONLY : O_WRONLY, 0)
    }
    let argv: [UnsafeMutablePointer<CChar>?] = ([executable] + arguments).map { strdup($0) } + [nil]
    let envp: [UnsafeMutablePointer<CChar>?] = environment.map { strdup("\($0.key)=\($0.value)") } + [nil]
    defer { for pointer in argv + envp { free(pointer) } }
    var pid: pid_t = 0
    let status = posix_spawn(&pid, executable, &actions, &attributes, argv, envp)
    guard status == 0 else { throw POSIXError(POSIXErrorCode(rawValue: status) ?? .EINVAL) }
    return pid
}

/// SIGKILL to `leader`'s group, then reaps it: no `Process` is there to.
private func endWithItsGroup(_ leader: pid_t) {
    guard leader > 1 else { return }
    kill(-leader, SIGKILL)
    var status: Int32 = 0
    waitpid(leader, &status, 0)
}
