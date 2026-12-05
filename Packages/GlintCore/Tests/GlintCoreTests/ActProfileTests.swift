//  ActProfileTests.swift — the act profile is never a Read-mode request.
//
//  M8 adds `EngineProfile.act` (PLAN §3.9 decision 2). Its binding travels in
//  the act session's own request value, and its one turn is written by the act
//  session, never by `PromptBuilder` (M8's act-mode threat-model review, P10).
//  So every request `PromptBuilder` builds is `.readOnly`, whatever it is
//  built from, and no file of GlintCore but the one that declares the case
//  names it.

import Foundation
import Testing
@testable import GlintCore

@Suite("The act profile and PromptBuilder")
struct ActProfileTests {
    /// Every mode, with and without a screenshot and a typed prompt, on both
    /// engines: `.readOnly`, never `.act`.
    @Test func promptBuilderNeverBuildsAnActRequest() {
        var built = 0
        for mode in [Mode.edit, .compose, .read, .ask] {
            for images in [[], [TurnFixture.image()]] {
                for prompt in ["", "Make a Linear issue of this"] {
                    for route in [TurnFixture.claude, TurnFixture.chatgpt] {
                        let inputs = TurnInputs(mode: mode, selection: TurnFixture.selection("Ship it on Friday."),
                                                context: TurnFixture.mail, typedPrompt: prompt, images: images)
                        #expect(PromptBuilder.request(inputs, route: route).profile == .readOnly)
                        built += 1
                    }
                }
            }
        }
        #expect(built == 32)
    }

    /// A source scan: only `EngineTypes.swift` names the act profile in
    /// GlintCore. A builder that started making `.act` requests would have
    /// to name it.
    @Test func onlyEngineTypesNamesTheActProfile() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/GlintCore", isDirectory: true)
        let files = try #require(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
        let pattern = try Regex(#"\.act\b"#)
        var scanned = 0
        var naming: [String] = []
        for case let url as URL in files where url.pathExtension == "swift" {
            scanned += 1
            let text = try String(contentsOf: url, encoding: .utf8)
            if text.contains(pattern) { naming.append(url.lastPathComponent) }
        }
        #expect(scanned > 20, "only \(scanned) files scanned — the scan is not seeing GlintCore")
        #expect(naming == ["EngineTypes.swift"])
    }
}
