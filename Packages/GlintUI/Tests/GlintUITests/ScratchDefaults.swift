//  ScratchDefaults.swift — a defaults suite of a test's own, under a name
//  that stays the same from run to run.

import Foundation
import Testing

/// The name of a test's own defaults suite: fixed per test and per checkout.
/// `cfprefsd` keeps a suite's plist in ~/Library/Preferences after its domain
/// is removed, so a fresh name each run (a UUID) left one more file there on
/// every run — 1,495 of them by 2026-10-16 (the seam review's finding 1). A
/// fixed name reuses its file. The test file's path is in the name, hashed,
/// so one test running at once in two worktrees never shares a suite; and it
/// is one name per test, because tests run in parallel. GlintCore's
/// `PreferenceStoreTests` keep a copy of this function, and GlintEngines'
/// `UserDefaultsThinkingVerdictStoreTests` fixed names of their own
/// (`TestDefaultsGrepTests`).
func scratchSuiteName(test: String, file: String) -> String {
    // FNV-1a, 64 bits: the same on every run, which `hashValue` is not.
    var hash: UInt64 = 0xCBF2_9CE4_8422_2325
    for byte in file.utf8 {
        hash = (hash ^ UInt64(byte)) &* 0x0100_0000_01B3
    }
    return "com.iskareth.glint.tests.\(String(hash, radix: 16)).\(test.filter { $0.isLetter || $0.isNumber })"
}

/// Runs `body` over the calling test's own suite, emptied before — a run cut
/// off may have left something in it — and after. `test` is the calling
/// test's name; a helper that wraps this one passes its own caller's on.
@MainActor
func withScratchDefaults(test: String = #function, file: String = #filePath,
                         _ body: (UserDefaults) throws -> Void) rethrows
{
    let name = scratchSuiteName(test: test, file: file)
    guard let defaults = UserDefaults(suiteName: name) else {
        Issue.record("no defaults suite \(name)")
        return
    }
    defaults.removePersistentDomain(forName: name)
    defer { defaults.removePersistentDomain(forName: name) }
    try body(defaults)
}
