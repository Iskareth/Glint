//  CodexActGrepTests.swift — what acting with ChatGPT never writes, held by
//  reading the product's own source (the ChatGPT act build plan's X1 tests):
//  no remembering label (M6), no direct tool call or OAuth login and no
//  `config` in `thread/start` (T41), and the act session touches Claude's
//  act recipe only through its slot lease and its paths (D14).

import Foundation
import Testing
@testable import GlintEngines

@Suite("codex act session: what its source never says")
struct CodexActGrepTests {
    /// The act session's own files (lane X1).
    static func sessionFiles() throws -> [(name: String, text: String)] {
        let folder = LocalCaptures.repositoryRoot.appending(path: "Packages/GlintEngines/Sources/GlintEngines/Codex")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
            .filter { $0.hasPrefix("CodexActSession") && $0.hasSuffix(".swift") }.sorted()
        return try names.map { ($0, try String(contentsOf: folder.appending(path: $0), encoding: .utf8)) }
    }

    /// The text without `//` comments, so a rule may name what it forbids.
    static func code(_ text: String) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { line in
            guard let range = line.range(of: "//") else { return String(line) }
            return String(line[..<range.lowerBound])
        }.joined(separator: "\n")
    }

    @Test("the session's files are the five the plan names")
    func theFiles() throws {
        #expect(try Self.sessionFiles().map(\.name) == [
            "CodexActSession+Call.swift", "CodexActSession+Conversation.swift", "CodexActSession+Discovery.swift",
            "CodexActSession+Map.swift", "CodexActSession.swift",
        ])
    }

    @Test("neverTheRememberingLabels: no product source names one; the session writes Allow or Cancel only")
    func neverTheRememberingLabels() throws {
        for file in ProductSources.swiftFiles() {
            let text = try String(contentsOf: file, encoding: .utf8)
            for label in CodexActWireFixture.rememberingLabels {
                #expect(!text.contains(label), "\(file.lastPathComponent) names \(label)")
            }
        }
        // Every answer the session builds goes through the one constructor
        // of Allow or Cancel.
        for (name, text) in try Self.sessionFiles() {
            let code = Self.code(text)
            #expect(!code.contains("\"Allow\"") && !code.contains("\"Cancel\""), "\(name) spells a label")
            #expect(!code.contains("\"answers\""), "\(name) builds an answer by hand")
        }
    }

    @Test("noToolCallOrOAuthLogin: no direct tool call, no OAuth login, no thread/start config in product code")
    func noToolCallOrOAuthLogin() throws {
        for file in ProductSources.swiftFiles() {
            let code = Self.code(try String(contentsOf: file, encoding: .utf8))
            #expect(!code.contains("mcpServer/tool/call"), "\(file.lastPathComponent)")
            #expect(!code.contains("mcpServer/oauth/login"), "\(file.lastPathComponent)")
        }
        // `thread/start`'s parameters are built in one place, with no config.
        let protocolSource = try String(contentsOf: LocalCaptures.repositoryRoot.appending(
            path: "Packages/GlintEngines/Sources/GlintEngines/Codex/CodexProtocol.swift"), encoding: .utf8)
        let start = try #require(protocolSource.range(of: "static func threadStart("))
        let body = protocolSource[start.upperBound...].prefix { $0 != "}" }
        #expect(!body.contains("\"config\""))
        #expect(CodexProtocol.threadStart(cwd: URL(fileURLWithPath: "/tmp/x"), developerInstructions: "d",
                                          model: nil)["config"] == nil)
    }

    @Test("noActRecipeEdit: the session names ActRecipe only for leaseSlot and Paths")
    func noActRecipeEdit() throws {
        var uses = 0
        for (name, text) in try Self.sessionFiles() {
            let code = Self.code(text)
            var rest = code[...]
            while let found = rest.range(of: "ActRecipe") {
                let after = rest[found.upperBound...]
                let next = after.prefix { $0.isLetter || $0.isNumber || $0 == "." || $0 == "_" }
                #expect(next.hasPrefix(".leaseSlot") || next.hasPrefix(".Paths"), "\(name): ActRecipe\(next)")
                uses += 1
                rest = after
            }
        }
        #expect(uses > 0, "the session leases no slot")
    }
}
