//  AccessLog.swift — the module's loggers.
//
//  CLAUDE.md: `os.Logger`, and **every** piece of user content interpolated as
//  `.private`. Nothing in this module ever logs a selection, a prompt or a
//  result in the clear — not even a prefix of one. Lengths, roles, strategy
//  names, AX error names and pids are structure, not content, and are logged
//  publicly so a trace is readable.
//
//  These live here rather than in GlintCore because GlintCore's `Logging` type
//  does not exist yet and adding one is not this module's call (ARCHITECTURE
//  §2). When it arrives, these categories move behind it.

import os

enum AccessLog {
    static let subsystem = "com.iskareth.glint"

    /// The selection pipeline: guards, the strategy chain, the 80 ms race.
    static let read = Logger(subsystem: subsystem, category: "access.read")
    /// The insertion pipeline: handoff, pasteboard, paste, verification.
    static let insert = Logger(subsystem: subsystem, category: "access.insert")
    /// Global event monitors, debounce and dwell.
    static let observe = Logger(subsystem: subsystem, category: "access.observe")
    /// Per-app profile resolution and AX preparation.
    static let profile = Logger(subsystem: subsystem, category: "access.profile")
}
