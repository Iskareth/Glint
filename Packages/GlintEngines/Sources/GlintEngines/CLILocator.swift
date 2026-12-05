//  CLILocator.swift — finding a provider binary the way the spikes do.
//
//  A GUI application does not inherit the shell `PATH`, so discovery is
//  explicit and ordered (ENGINES §3.1, ported from `Tools/spike-claude.py`
//  `locate_claude()`):
//
//    1. ~/.local/bin/<tool>
//    2. /opt/homebrew/bin/<tool>
//    3. /usr/local/bin/<tool>
//    4. The login shell's `PATH`. The spike asks `/bin/zsh -lic 'command -v
//       <tool>'`; the engines search the `PATH` `LoginShell` captured, which
//       asks the shell nothing new, under the capture's 10 s timeout — a slow
//       shell profile blocks a GUI app the same way it blocks the spike. This
//       locator's own timer is a backstop past it, for a lookup with none.
//
//  **Nothing here spawns a process in M1.** Step 4 is behind a seam that is
//  `nil` by default; M3 injects the implementation over `ProcessHost`. The
//  ordering, the tilde expansion, the timeout and the failure text are real
//  and unit-tested now, so M3 wires a closure rather than re-deriving a
//  policy.
//
//  The resolved path and the CLI version are re-read and logged on **every**
//  spawn: the user's own interactive sessions update `~/.local/bin/claude` at
//  any time (ENGINES §3.1, G11).

import Foundation
import GlintCore

public struct CLILocator: Sendable {
    // MARK: What is being looked for

    public struct Tool: Sendable, Equatable {
        public let name: String
        public let knownPaths: [String]

        public init(name: String, knownPaths: [String]) {
            self.name = name
            self.knownPaths = knownPaths
        }

        public static let claude = Tool(
            name: "claude",
            knownPaths: ["~/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
        )

        /// Codex uses the same ordered strategy (ENGINES §4.1). Locating the
        /// binary reads the filesystem and **never executes it**; only
        /// `CodexEngine`'s spawn does. (The dialog an execution once raised
        /// on the dev Mac was quarantine on `codex-code-mode-host`, cleared
        /// with the owner's approval on 2026-10-05 — ENGINES §4.8; a new
        /// Homebrew version may carry it again.)
        public static let codex = Tool(
            name: "codex",
            knownPaths: ["~/.local/bin/codex", "/opt/homebrew/bin/codex", "/usr/local/bin/codex"]
        )
    }

    // MARK: What comes back

    public enum Source: String, Sendable, Equatable {
        case knownPath
        case loginShell
    }

    public struct Located: Sendable, Equatable {
        public let url: URL
        public let source: Source

        public init(url: URL, source: Source) {
            self.url = url
            self.source = source
        }
    }

    public enum Failure: Error, Sendable, Equatable {
        /// Neither a known path nor the login shell produced an executable.
        case notFound(tool: String, searched: [String])
        /// The login shell did not answer within the timeout. A slow shell
        /// profile is the cause we expect, and it is worth saying so: it is
        /// the same thing that makes the user's Terminal slow to open.
        case loginShellTimedOut(tool: String, seconds: Double)
        /// The lookup itself failed (missing shell, spawn refused).
        case loginShellFailed(tool: String, reason: String)
        /// No login-shell lookup is wired. This is M1's normal state — the
        /// milestone spawns nothing — and it is reported rather than hidden so
        /// a caller cannot mistake it for "the CLI is not installed".
        case loginShellNotWired(tool: String, searched: [String])

        public var engineStatus: EngineStatus {
            switch self {
            case .notFound, .loginShellNotWired:
                .notInstalled
            case let .loginShellTimedOut(tool, seconds):
                .error("Your login shell didn't answer within \(Int(seconds)) s, "
                    + "so Glint couldn't look for \(tool) on its PATH.")
            case let .loginShellFailed(_, reason):
                .error(reason)
            }
        }
    }

    // MARK: Seams

    /// The filesystem boundary, so the ordering can be tested without a real
    /// `~/.local/bin` (CLAUDE.md: every OS boundary goes through a protocol).
    public struct FileProbe: Sendable {
        public let isExecutableFile: @Sendable (String) -> Bool

        public init(isExecutableFile: @escaping @Sendable (String) -> Bool) {
            self.isExecutableFile = isExecutableFile
        }

        public static let real = FileProbe { path in
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory),
                  !isDirectory.boolValue
            else { return false }
            return FileManager.default.isExecutableFile(atPath: path)
        }
    }

    /// Step 4. M3 wires `LoginShell.lookup`: the tool on the captured `PATH`.
    /// Returns `nil` when the shell answered but named nothing usable, and
    /// throws `LoginShell.Unavailable` when it has not answered, which is
    /// reported as that rather than as a CLI that is not installed.
    public typealias LoginShellLookup = @Sendable (_ toolName: String) async throws -> URL?

    /// The sleep boundary, so the timeout is testable without waiting 10 s.
    /// `nil` is real time, through `TaskSleep`.
    public typealias Sleeper = @Sendable (Duration) async throws -> Void

    public let fileProbe: FileProbe
    public let loginShell: LoginShellLookup?
    /// A backstop for a lookup with no bound of its own. The engines' lookup
    /// is `LoginShell`'s, whose capture has a timeout of its own and says
    /// when the shell missed it (`LoginShell.Unavailable`); this one is set
    /// past it, so that capture's timeout decides. When both were 10 s they
    /// raced, and a lookup this timer cancelled was taken for a shell that
    /// did not answer.
    public let loginShellTimeout: Duration
    private let sleeper: Sleeper

    public init(
        fileProbe: FileProbe = .real,
        loginShell: LoginShellLookup? = nil,
        loginShellTimeout: Duration = LoginShell.Configuration.defaultTimeout + .seconds(5),
        sleeper: Sleeper? = nil
    ) {
        self.fileProbe = fileProbe
        self.loginShell = loginShell
        self.loginShellTimeout = loginShellTimeout
        // The real sleep is built here, never as the parameter's default
        // (`TaskSleep.swift` has the measurement).
        self.sleeper = sleeper ?? { try await TaskSleep.sleepThrowing(for: $0) }
    }

    // MARK: Locating

    public func locate(_ tool: Tool = .claude) async -> Result<Located, Failure> {
        let searched = tool.knownPaths.map { ($0 as NSString).expandingTildeInPath }

        for path in searched where fileProbe.isExecutableFile(path) {
            EngineLog.locator.info(
                "\(tool.name, privacy: .public) found on a known path (\(Source.knownPath.rawValue, privacy: .public))"
            )
            return .success(Located(url: URL(fileURLWithPath: path), source: .knownPath))
        }

        guard let loginShell else {
            EngineLog.locator.info(
                "\(tool.name, privacy: .public) is not on a known path and no login-shell lookup is wired (M1)"
            )
            return .failure(.loginShellNotWired(tool: tool.name, searched: searched))
        }

        do {
            guard let url = try await withTimeout(loginShellTimeout, operation: { try await loginShell(tool.name) })
            else {
                EngineLog.locator.info("\(tool.name, privacy: .public) was not found by the login shell either")
                return .failure(.notFound(tool: tool.name, searched: searched))
            }
            guard fileProbe.isExecutableFile(url.path) else {
                // The shell can print noise, or name something that is not
                // executable. Verify rather than trust the string.
                EngineLog.locator.error(
                    "the login shell named a \(tool.name, privacy: .public) that is not an executable file"
                )
                return .failure(.notFound(tool: tool.name, searched: searched))
            }
            return .success(Located(url: url, source: .loginShell))
        } catch let LoginShell.Unavailable.timedOut(after) {
            EngineLog.locator.error(
                "the login shell has not answered; \(tool.name, privacy: .public) is not on the fallback PATH"
            )
            return .failure(.loginShellTimedOut(tool: tool.name, seconds: after.inSeconds))
        } catch let LoginShell.Unavailable.failed(reason) {
            EngineLog.locator.error(
                "the login shell failed; \(tool.name, privacy: .public) is not on the fallback PATH"
            )
            return .failure(.loginShellFailed(tool: tool.name, reason: reason))
        } catch is TimedOut {
            let seconds = Double(loginShellTimeout.components.seconds)
            EngineLog.locator.error(
                "the login shell did not answer within \(seconds, privacy: .public) s"
            )
            return .failure(.loginShellTimedOut(tool: tool.name, seconds: seconds))
        } catch {
            return .failure(.loginShellFailed(tool: tool.name, reason: String(describing: error)))
        }
    }

    // MARK: Timeout

    private struct TimedOut: Error {}

    private func withTimeout(
        _ duration: Duration,
        operation: @escaping @Sendable () async throws -> URL?
    ) async throws -> URL? {
        try await withThrowingTaskGroup(of: URL?.self) { group in
            group.addTask { try await operation() }
            group.addTask { [sleeper] in
                try await sleeper(duration)
                throw TimedOut()
            }
            defer { group.cancelAll() }
            // The first task to finish decides; the other is cancelled on the
            // way out. A cancelled `Task.sleep` throws immediately, so nothing
            // here waits out the timeout after a fast answer.
            let first = try await group.next()
            return first ?? nil
        }
    }
}

private extension Duration {
    /// Whole and fractional: a capture's timeout is not always whole seconds.
    var inSeconds: Double {
        Double(components.seconds) + Double(components.attoseconds) / 1e18
    }
}
