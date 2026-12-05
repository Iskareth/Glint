//  DesignCopyTests.swift — the words this package puts on Choose your AI,
//  recorded in DESIGN §9.5, which records them "so that §11 step 8 covers
//  them too" (every visible string verbatim in DESIGN §9).
//
//  GlintUI's cross-checks (`EngineSetupTests`, `DeviceCodeSetupTests`) can
//  only read GlintUI's own constants: it may not import this package. So the
//  setup guides' captions and assurances, and the sentences an engine's
//  sign-in ends with, reached the card unchecked — the M4 review found both
//  (findings 9 and 11). These tests read the same section from here.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

enum DesignCopy {
    /// DESIGN §9.5's text, from `### 9.5` to `## 10.`, read from the
    /// repository this file is in: …/Packages/GlintEngines/Tests/GlintEnginesTests/.
    static func section95() throws -> Substring {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 5 { root.deleteLastPathComponent() }
        let design = try String(contentsOf: root.appendingPathComponent("docs/DESIGN.md"), encoding: .utf8)
        let start = try #require(design.range(of: "### 9.5"))
        let end = try #require(design.range(of: "## 10.", range: start.upperBound ..< design.endIndex))
        return design[start.upperBound ..< end.lowerBound]
    }

    /// The folders whose engines report an in-app sign-in.
    static let signInFolders = ["Codex", "Fake"]

    /// Every `.failed("…")` literal in `text`: the sentences a sign-in can
    /// end with in Glint's own words (`SignInEvent.failed`). The provider's
    /// own sentence is passed through a variable, so it is not one of them.
    static func failureLiterals(in text: String) -> [String] {
        let pattern = #"\.failed\("((?:[^"\\]|\\.)*)"\)"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let source = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).map {
            source.substring(with: $0.range(at: 1))
        }
    }

    static func sources(in folder: String) throws -> [(name: String, text: String)] {
        let url = CodexSources.folder.deletingLastPathComponent().appending(path: folder)
        let names = try FileManager.default.contentsOfDirectory(atPath: url.path).filter { $0.hasSuffix(".swift") }
        return try names.sorted().map { ($0, try String(contentsOf: url.appending(path: $0), encoding: .utf8)) }
    }
}

@Suite("DESIGN §9.5 records this package's words")
struct DesignCopyTests {
    /// Every caption above a command and every sign-in assurance a guide
    /// carries is drawn on the engine's card as it is (`EngineSetupCard`).
    @Test("every setup guide's captions and assurance")
    func everyGuidesWords() throws {
        let section = try DesignCopy.section95()
        var checked = 0
        for engine in EngineID.allCases {
            guard let guide = engine.setupGuide else { continue }
            var captions = guide.install.map(\.caption)
            if case let .terminal(command) = guide.connect { captions.append(command.caption) }
            for string in captions + [guide.signInAssurance] {
                checked += 1
                let recorded = section.contains("`\(string)`")
                #expect(recorded, "DESIGN §9.5 does not record `\(string)` (\(engine))")
            }
        }
        // Not vacuous: both engines' guides were read.
        #expect(checked >= 7, "only \(checked) strings checked")
    }

    /// A sign-in that ends in Glint's own words ends in words DESIGN records:
    /// the card draws a `.failed` sentence as it comes (`failureLine`).
    @Test("every sentence an engine's sign-in ends with")
    func everySignInSentence() throws {
        let section = try DesignCopy.section95()
        var found = 0
        for folder in DesignCopy.signInFolders {
            for (name, text) in try DesignCopy.sources(in: folder) {
                // An empty one is "no reason given": the card says its own
                // sentence then, which GlintUI's tests hold to DESIGN.
                for sentence in DesignCopy.failureLiterals(in: text) where !sentence.isEmpty {
                    found += 1
                    let recorded = section.contains("`\(sentence)`")
                    #expect(recorded, "\(folder)/\(name): DESIGN §9.5 does not record `\(sentence)`")
                }
            }
        }
        // Not vacuous: the Codex engine still has sentences of its own.
        #expect(found > 0, "the scan found no sentence")
    }

    @Test("the scan sees what it is for")
    func theScanWorks() {
        let text = #"x.yield(a ? .failed("One \"two\".") : .cancelled); end(id, with: .failed(reason)); .failed("")"#
        #expect(DesignCopy.failureLiterals(in: text) == [#"One \"two\"."#, ""])
    }
}
