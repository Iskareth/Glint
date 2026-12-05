//  VoiceTypeTests.swift — a voice's id and the one count its guide is held to.

import Foundation
import Testing
@testable import GlintCore

/// The parser and the editor's counter use this count, so it must count what
/// the cap is stated in: Unicode scalars.
@Test func guideLengthCountsScalars() {
    let family = "👨‍👩‍👧‍👦"
    #expect(family.count == 1)
    #expect(VoiceLimits.guideLength(family) == 7)
    #expect(VoiceLimits.guideLength(String(repeating: "a", count: 19_993) + family) == VoiceLimits.maxGuideScalars)
}

/// The owner's caps of 2026-10-23 (PLAN §3.5) — 20,000 scalars a skill,
/// 30,000 for the skills on — Claude Code's 1,536-character description, and
/// a file cap that lets a guide at the cap in four-byte scalars through.
@Test func theLimitsAreTheOwnersOf20261023() {
    #expect(VoiceLimits.maxGuideScalars == 20_000)
    #expect(VoiceLimits.maxEnabledScalars == 30_000)
    #expect(VoiceLimits.maxNameCharacters == 64)
    #expect(VoiceLimits.maxSummaryCharacters == 1_536)
    #expect(VoiceLimits.maxFileBytes == 131_072)
    #expect(VoiceLimits.maxGuideScalars * 4 + VoiceDocument.maxFrontmatterBytes < VoiceLimits.maxFileBytes)
}

@Test(arguments: ["work-email", "a", "0", String(repeating: "x", count: 64), "voice-2"])
func validIDs(_ raw: String) {
    #expect(VoiceID(raw)?.rawValue == raw)
}

@Test(arguments: ["", String(repeating: "x", count: 65), "Work", "work email", "work_email", "../etc",
                  "voice.md", "é", "a/b"])
func invalidIDs(_ raw: String) {
    #expect(VoiceID(raw) == nil)
}

@Test func anIDDecodesOnlyWhenValid() throws {
    let decoder = JSONDecoder()
    #expect(try decoder.decode([VoiceID].self, from: Data(#"["work-email"]"#.utf8)) == [VoiceID("work-email")])
    #expect(throws: DecodingError.self) { try decoder.decode([VoiceID].self, from: Data(#"["../x"]"#.utf8)) }
    let encoded = try JSONEncoder().encode([VoiceID("work-email")])
    #expect(String(decoding: encoded, as: UTF8.self) == #"["work-email"]"#)
}
