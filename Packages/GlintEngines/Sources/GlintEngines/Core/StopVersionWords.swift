//  StopVersionWords.swift — which words a stop is said in, by the CLI version
//  it happened on: the one rule both engines' stops share (the owner's R8 of
//  2026-11-27 and the resilience design's EP-2 and §5.7,
//  docs/handoff/research/2026-11-26-cli-resilience/).
//
//  A safety refusal keeps "needs attention · Run self-test" only on the
//  version that last completed a turn — or, with no such history, on one the
//  build was verified on. On any other it is most likely the CLI that
//  changed, and says so. Claude's read mode (`ReadModeStop`), Claude's acting
//  (`ActStopWords`) and Codex (`CodexStop`) each pass their own verified
//  list. Versions pick words only, never what runs (ARCHITECTURE G11).

import Foundation

enum StopVersionWords {
    /// Whether a stop on `version` should be worded as the CLI having
    /// changed, given the version that last completed a turn and the
    /// versions the build was verified on. A version that is not known says
    /// nothing, and is not called changed.
    static func changed(_ version: String?, lastCompleted: String?, verified: [String]) -> Bool {
        guard let version else { return false }
        if let lastCompleted { return version != lastCompleted }
        return !verified.contains(version)
    }
}
