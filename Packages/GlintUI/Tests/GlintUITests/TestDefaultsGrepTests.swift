//  TestDefaultsGrepTests.swift — no test names a defaults suite afresh on
//  every run (the seam review's finding 1).
//
//  `cfprefsd` keeps a suite's plist in ~/Library/Preferences once it exists,
//  even after the domain is removed, so a suite named from a UUID left a file
//  behind on every run of every package. A test's suite is made in one of
//  three places, each under a name that stays the same from run to run.

import Foundation
import Testing

/// The repository root, from this file's own path:
/// `Packages/GlintUI/Tests/GlintUITests/TestDefaultsGrepTests.swift`.
private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintUITests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintUI
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

/// Every test file of the four packages, repository-relative, with its code
/// lines.
private func testFiles() throws -> [(path: String, lines: [String])] {
    var files: [(path: String, lines: [String])] = []
    for package in ["GlintCore", "GlintAccess", "GlintEngines", "GlintUI"] {
        let tests = root.appendingPathComponent("Packages/\(package)/Tests")
        guard let walk = FileManager.default.enumerator(at: tests, includingPropertiesForKeys: nil) else {
            Issue.record("\(package) has no Tests folder")
            continue
        }
        for case let file as URL in walk where file.pathExtension == "swift" {
            let source = try String(contentsOf: file, encoding: .utf8)
            files.append((String(file.path.dropFirst(root.path.count + 1)), codeLines(of: source)))
        }
    }
    return files.sorted { $0.path < $1.path }
}

/// A suite is made in three places only, and none of them names one from a
/// UUID.
@Test func noTestNamesADefaultsSuiteAfreshEachRun() throws {
    let files = try testFiles()
    #expect(files.count > 100, "the test files were not read: \(files.count)")
    // Built in two halves so this file does not count as a maker itself.
    let maker = "UserDefaults(" + "suiteName:"
    let makers = files.filter { $0.lines.contains { $0.contains(maker) } }
    #expect(makers.map(\.path) == [
        "Packages/GlintCore/Tests/GlintCoreTests/PreferenceStoreTests.swift",
        "Packages/GlintEngines/Tests/GlintEnginesTests/UserDefaultsThinkingVerdictStoreTests.swift",
        "Packages/GlintUI/Tests/GlintUITests/ScratchDefaults.swift",
    ], "a test makes its own defaults suite past the three that keep one name")
    for file in makers {
        for line in file.lines where line.contains("UUID") {
            Issue.record("\(file.path) names a defaults suite afresh each run: \(line)")
        }
    }
    let oldPrefix = "\"glint" + "-test-"
    let leftovers = files.filter { $0.lines.contains { $0.contains(oldPrefix) } }.map(\.path)
    #expect(leftovers.isEmpty, "a suite is still named the old way: \(leftovers)")

    // GlintCore's tests cannot see GlintUI's, so they keep a copy of the
    // name; it is this one, word for word, which the test below holds.
    let namer = { (path: String) in
        functionBody("scratchSuiteName", in: files.first { $0.path == path }?.lines ?? [])
            .map { $0.line.replacingOccurrences(of: "private func", with: "func") }
    }
    let core = namer("Packages/GlintCore/Tests/GlintCoreTests/PreferenceStoreTests.swift")
    #expect(core.count > 5 && core == namer("Packages/GlintUI/Tests/GlintUITests/ScratchDefaults.swift"),
            "GlintCore's tests name a suite another way: \(core)")
}

/// The name is the same on every call for one test in one file, differs for
/// another test or another file — another worktree — and holds nothing but
/// the domain's characters.
@Test func aScratchSuiteNameIsOneTestsInOneCheckout() {
    let name = scratchSuiteName(test: "aTest()", file: "/a/Packages/GlintUI/Tests/X.swift")
    #expect(name == scratchSuiteName(test: "aTest()", file: "/a/Packages/GlintUI/Tests/X.swift"))
    #expect(name != scratchSuiteName(test: "another()", file: "/a/Packages/GlintUI/Tests/X.swift"))
    #expect(name != scratchSuiteName(test: "aTest()", file: "/b/Packages/GlintUI/Tests/X.swift"))
    #expect(name.hasPrefix("com.iskareth.glint.tests.") && name.hasSuffix(".aTest"), "\(name)")
    #expect(name.allSatisfy { $0.isLetter || $0.isNumber || $0 == "." }, "\(name)")
}
