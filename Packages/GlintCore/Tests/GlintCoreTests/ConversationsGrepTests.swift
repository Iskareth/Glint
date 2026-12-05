//  ConversationsGrepTests.swift — Forget is gone at once, never the Trash;
//  and no conversation file names the screenshot type (M5 lane C).
//
//  Read from the sources through this file's own path. The forbidden tokens
//  are built by concatenation so this file does not match itself.

import Foundation
import Testing

/// The repository root: `Packages/GlintCore/Tests/GlintCoreTests/<this>`.
private let repositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintCoreTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintCore
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent()

private let conversationsFolder = repositoryRoot
    .appendingPathComponent("Packages/GlintCore/Sources/GlintCore/Conversations")

/// Every Swift file under `Conversations/`, and the App holder that hands
/// their effects to the store.
private func sources() throws -> [(name: String, text: String)] {
    let names = try FileManager.default.contentsOfDirectory(atPath: conversationsFolder.path)
        .filter { $0.hasSuffix(".swift") }
        .sorted()
    var files = try names.map { name in
        (name, try String(contentsOf: conversationsFolder.appendingPathComponent(name), encoding: .utf8))
    }
    let book = repositoryRoot.appendingPathComponent("App/Wiring/ConversationBook.swift")
    files.append(("ConversationBook.swift", try String(contentsOf: book, encoding: .utf8)))
    return files
}

@Test func noTrashUnderConversations() throws {
    let files = try sources()
    #expect(files.map(\.name).contains("PinnedConversationStore.swift"), "the grep reads the right folder")
    #expect(files.count >= 6)
    for (name, text) in files {
        for token in ["trash" + "Item", "re" + "cycle", "Trash" + "Item"] {
            #expect(!text.contains(token), "\(name) names \(token)")
        }
    }
}

/// Lane D's rule (b) holds a file that names the screenshot type to writing
/// nothing; the store writes, so nothing here may name it — a turn keeps a
/// placeholder, made from `inputs.images` without naming their type.
@Test func noConversationFileNamesTheScreenshotType() throws {
    let token = "Image" + "Attachment"
    for (name, text) in try sources() where name != "ConversationBook.swift" {
        #expect(!text.contains(token), "\(name) names \(token)")
    }
}
