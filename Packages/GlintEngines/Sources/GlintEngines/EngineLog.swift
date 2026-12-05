//  EngineLog.swift — the module's loggers.
//
//  ARCHITECTURE §2 places `Logging` in GlintCore; it does not exist yet, so
//  this is the module-local stand-in and it is deliberately internal. When
//  GlintCore grows `Logging`, these become thin aliases of it.
//
//  Rule (CLAUDE.md): every piece of user text is interpolated `.private`.
//  Nothing in this module logs a selection, a prompt or a result in the clear
//  — the call sites below log shapes, counts and byte totals instead.

import Foundation
import os

enum EngineLog {
    private static let subsystem = "com.iskareth.glint"

    static let engine = Logger(subsystem: subsystem, category: "engines")
    static let stream = Logger(subsystem: subsystem, category: "engines.stream")
    static let locator = Logger(subsystem: subsystem, category: "engines.locator")
    static let fake = Logger(subsystem: subsystem, category: "engines.fake")
    static let process = Logger(subsystem: subsystem, category: "engines.process")
    static let claude = Logger(subsystem: subsystem, category: "engines.claude")
    /// The JSON-RPC client under the Codex engine: framing, ids, timeouts,
    /// server requests. Method names, ids, counts and error codes only —
    /// never params, results or an error's message in the clear, since any of
    /// them can carry the user's text.
    static let jsonrpc = Logger(subsystem: subsystem, category: "engines.jsonrpc")
    static let codex = Logger(subsystem: subsystem, category: "engines.codex")
    /// The act session (M8): phases, kinds, counts and timings in the clear;
    /// every value, field, input and reply `.private`, server and tool names
    /// too (`ActLoggingTests`).
    static let act = Logger(subsystem: subsystem, category: "engines.act")

    /// Whole milliseconds from `start` to now, for a timing in a log line.
    static func milliseconds(since start: ContinuousClock.Instant) -> Int64 {
        milliseconds(start.duration(to: .now))
    }

    static func milliseconds(_ duration: Duration) -> Int64 {
        let (seconds, attoseconds) = duration.components
        return seconds * 1000 + attoseconds / 1_000_000_000_000_000
    }
}
