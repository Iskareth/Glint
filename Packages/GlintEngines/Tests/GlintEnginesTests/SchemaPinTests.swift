//  SchemaPinTests.swift — the pinned codex app-server schema is the one the
//  binary wrote, byte for byte.
//
//  The conformance tests are only as good as the schema they validate
//  against. A schema file edited by hand — to make a fixture pass, say —
//  would turn the protocol-drift test (ENGINES §4.6, G11) into a test of
//  itself. `SHA256SUMS` pins every file as `codex app-server
//  generate-json-schema` wrote it (the folder's README); this checks every
//  pin, and that nothing unpinned has been added beside them.

import CryptoKit
import Foundation
import Testing

enum CodexSchema {
    static let version = "0.155.1"

    static let directory: URL = {
        var url = URL(fileURLWithPath: #filePath)
        // …/Packages/GlintEngines/Tests/GlintEnginesTests/SchemaPinTests.swift
        for _ in 0 ..< 5 { url.deleteLastPathComponent() }
        return url.appending(path: "Tools/fixtures/codex-schema/\(version)")
    }()

    /// The pinned files, relative to `directory`, with their SHA-256.
    static func pins(in directory: URL = directory) throws -> [String: String] {
        let text = try String(contentsOf: directory.appending(path: "SHA256SUMS"), encoding: .utf8)
        var pins: [String: String] = [:]
        for line in text.split(separator: "\n", omittingEmptySubsequences: true) {
            // `shasum` format: 64 hex digits, two spaces, the path.
            let parts = line.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: true)
            guard parts.count == 2 else { throw PinError.malformedLine(String(line)) }
            let path = parts[1].trimmingCharacters(in: .whitespaces)
            pins[path] = String(parts[0])
        }
        return pins
    }

    /// Every file under `directory`, relative to it, except the pin list, the
    /// README and hidden files.
    ///
    /// Hidden, because Finder writes a `.DS_Store` into any folder the owner
    /// opens, `.gitignore` keeps it out of the repo, and the pin went red over
    /// a file `git status` never showed (the 2026-10-05 review). Skipping one
    /// cannot hide an edit: `generate-json-schema` writes no hidden files,
    /// and the validators load schema files by name, never by listing.
    static func files(in directory: URL = directory) -> [String] {
        let root = directory.resolvingSymlinksInPath().path + "/"
        guard let walker = FileManager.default.enumerator(
            at: directory, includingPropertiesForKeys: [.isRegularFileKey]
        ) else { return [] }
        var files: [String] = []
        for case let url as URL in walker {
            guard !url.lastPathComponent.hasPrefix(".") else { continue }
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            let full = url.resolvingSymlinksInPath().path
            // Outside the root cannot happen; if it did, the absolute path
            // would be reported as unpinned rather than skipped.
            let path = full.hasPrefix(root) ? String(full.dropFirst(root.count)) : full
            if path == "SHA256SUMS" || path == "README.md" { continue }
            files.append(path)
        }
        return files.sorted()
    }

    static func sha256(of url: URL) throws -> String {
        let digest = SHA256.hash(data: try Data(contentsOf: url))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// What differs between the pins and the folder; empty when they agree.
    static func mismatches(in directory: URL = directory) throws -> [String] {
        let pins = try pins(in: directory)
        let present = Set(files(in: directory))
        var problems: [String] = []
        for (path, expected) in pins.sorted(by: { $0.key < $1.key }) {
            guard present.contains(path) else {
                problems.append("missing: \(path)")
                continue
            }
            let actual = try sha256(of: directory.appending(path: path))
            if actual != expected { problems.append("changed: \(path)") }
        }
        for path in present.subtracting(pins.keys).sorted() {
            problems.append("not pinned: \(path)")
        }
        return problems
    }

    enum PinError: Error {
        case malformedLine(String)
    }
}

@Suite("codex schema: the pin")
struct SchemaPinTests {
    @Test("every pinned file is present and unchanged, and nothing is unpinned")
    func pinsHold() throws {
        #expect(try CodexSchema.mismatches() == [])
    }

    @Test("the pin covers the subset the engine uses — not an empty folder that trivially agrees")
    func pinIsNotEmpty() throws {
        let pins = try CodexSchema.pins()
        #expect(pins.count == 70)
        for required in ["JSONRPCMessage.json", "RequestId.json", "ClientRequest.json", "ClientNotification.json",
                         "ServerNotification.json", "ServerRequest.json", "v1/InitializeParams.json",
                         "v1/InitializeResponse.json", "v2/ThreadStartParams.json", "v2/TurnStartParams.json",
                         "v2/AgentMessageDeltaNotification.json"]
        {
            #expect(pins[required] != nil, "\(required) is not pinned")
        }
    }

    @Test("a changed byte, a missing file and an unpinned one are each reported; Finder's .DS_Store is not")
    func theCheckCanFail() throws {
        // A copy, so the committed folder is never touched.
        let copy = FileManager.default.temporaryDirectory
            .appending(path: "glint-schema-pin-\(UUID().uuidString)")
        try FileManager.default.copyItem(at: CodexSchema.directory, to: copy)
        defer { try? FileManager.default.removeItem(at: copy) }
        // What Finder writes into any folder the owner opens: git ignores it
        // (`.gitignore`), so `git status` stays clean, and the pin must not
        // go red over it either.
        try Data([0]).write(to: copy.appending(path: ".DS_Store"))
        try Data([0]).write(to: copy.appending(path: "v2/.DS_Store"))
        #expect(try CodexSchema.mismatches(in: copy) == [])

        let edited = copy.appending(path: "v2/TurnStartParams.json")
        var bytes = try Data(contentsOf: edited)
        bytes[bytes.startIndex + 10] ^= 0x01
        try bytes.write(to: edited)
        try FileManager.default.removeItem(at: copy.appending(path: "RequestId.json"))
        try Data("{}".utf8).write(to: copy.appending(path: "v2/Extra.json"))

        #expect(try CodexSchema.mismatches(in: copy) == [
            "missing: RequestId.json",
            "changed: v2/TurnStartParams.json",
            "not pinned: v2/Extra.json",
        ])
    }
}
