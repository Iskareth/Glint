//  MemoryLogGrepTests.swift — nothing of a memory reaches the unified log in
//  the clear (M9 lane M; CLAUDE.md's logging rule).
//
//  A memory's file name is its title, its folder's path can name a client
//  or a project, and a file error's `localizedDescription` quotes the path
//  it failed on. So in every memory file — GlintCore's `Memory/`, the App's
//  holder and section, GlintUI's memory model, copy and views — no line
//  says `localizedDescription`, and every `.public` interpolation names a
//  count, a switch or an error value that carries no path
//  (`VaultFileError` holds a call's name and an errno, never a path —
//  checked here too). `UpdateController`'s `error.localizedDescription,
//  privacy: .public` is the shape this keeps out.
//
//  Read from the sources through this file's own path; comment lines are
//  skipped.

import Foundation
import Testing

private let repositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()

/// Every memory source file, repository-relative.
private func memoryFiles() throws -> [String] {
    let core = "Packages/GlintCore/Sources/GlintCore/Memory"
    let coreFiles = try FileManager.default.contentsOfDirectory(atPath: repositoryRoot.appendingPathComponent(core).path)
        .filter { $0.hasSuffix(".swift") }
        .map { "\(core)/\($0)" }
    return coreFiles.sorted() + [
        "Packages/GlintCore/Sources/GlintCore/PromptBuilder+Memory.swift",
        "App/Wiring/MemoryWiring.swift",
        "App/Companion/MemorySettings.swift",
        "Packages/GlintUI/Sources/GlintUI/Model/MemoryCard.swift",
        "Packages/GlintUI/Sources/GlintUI/Model/MemoryRules.swift",
        "Packages/GlintUI/Sources/GlintUI/Model/MemoryPaneState.swift",
        "Packages/GlintUI/Sources/GlintUI/Model/SessionModel+Memory.swift",
        "Packages/GlintUI/Sources/GlintUI/Model/Copy+Memory.swift",
        "Packages/GlintUI/Sources/GlintUI/Views/MemoryCardView.swift",
        "Packages/GlintUI/Sources/GlintUI/Views/Companion/Memory/MemoryPane.swift",
    ]
}

private func code(_ path: String) throws -> [String] {
    let text = try String(contentsOf: repositoryRoot.appendingPathComponent(path), encoding: .utf8)
    return text.components(separatedBy: .newlines).filter {
        !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
    }
}

/// The `\(…, privacy: .public)` interpolations on a line, without the
/// privacy argument.
func publicInterpolations(in line: String) -> [String] {
    line.matches(of: /\\\(([^()]*(?:\([^()]*\)[^()]*)*), privacy: \.public\)/).map { String($0.1) }
}

/// Words a public interpolation may not name: what carries a path, a name
/// or a note's words.
private let contentWords = ["path", "url", "URL", "title", "fileName", "name", "text", "body", "note", "folder",
                            "display", "localizedDescription", "reply", "draft", "query", "selection"]

/// Whether `expression` names one of `contentWords` as a word.
func namesContent(_ expression: String) -> Bool {
    let words = expression.split { !($0.isLetter || $0.isNumber || $0 == "_") }.map(String.init)
    return words.contains { word in contentWords.contains { word == $0 || word.hasSuffix($0.capitalized) } }
}

@Test func noMemoryFileLogsAPathANameOrAFileErrorsDescription() throws {
    let files = try memoryFiles()
    #expect(files.count > 15, "the memory files were not found: \(files)")
    var publicCount = 0
    for path in files {
        for line in try code(path) {
            #expect(!line.contains("localizedDescription"), "\(path): \(line)")
            for expression in publicInterpolations(in: line) {
                publicCount += 1
                #expect(!namesContent(expression), "\(path) logs \(expression) in the clear: \(line)")
            }
        }
    }
    #expect(publicCount > 3, "only \(publicCount) public interpolations seen — the scan is not reading them")
}

/// What a public `String(describing: error)` prints is a case, a call's name
/// and an errno: `VaultFileError` has no case that holds a path or a name.
@Test func aVaultErrorCarriesNoPath() throws {
    let source = try code("Packages/GlintCore/Sources/GlintCore/Memory/VaultFileSystem.swift").joined(separator: "\n")
    let body = try #require(source.components(separatedBy: "public enum VaultFileError").dropFirst().first)
    let enumBody = try #require(body.components(separatedBy: "\n}").first)
    let cases = enumBody.components(separatedBy: .newlines).filter { $0.contains("case ") }
    #expect(cases.count > 10)
    for line in cases {
        #expect(!line.contains("path") && !line.contains("name:") && !line.contains("String") || line
            .contains("call: String, errno: Int32"), "a vault error case carries content: \(line)")
    }
}

/// The scan sees what it is looking for.
@Test func theLogScanFindsAPublicPath() {
    let bad = #"log.error("not saved: \(url.path, privacy: .public)")"#
    #expect(publicInterpolations(in: bad) == ["url.path"])
    #expect(namesContent("url.path"))
    #expect(namesContent("note.fileName"))
    #expect(namesContent("error.localizedDescription"))
    #expect(!namesContent("read.notes.count"), "a count of notes is not a note")
    #expect(!namesContent("String(describing: error)"))
    let good = #"log.info("read: \(read.notes.count, privacy: .public) notes, \(flag, privacy: .public)")"#
    #expect(publicInterpolations(in: good) == ["read.notes.count", "flag"])
}
