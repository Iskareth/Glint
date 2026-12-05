//  ReleaseKit.swift — what the release-pipeline tests share (M7, lane R):
//  the repository's files, a bash to run the scripts in, scratch folders and
//  scratch git repositories.
//
//  The tests that run `Tools/release.sh` or `Tools/sbom.sh` never let either
//  reach a real signing, notarization, keychain or Sparkle tool: the stand-ins
//  are in `ReleaseStubs.swift`, and its guard refuses to call anything until
//  every tool the script names resolves inside the stand-ins' folder.

import Foundation
import Testing

enum ReleaseKit {
    /// The repository root: `Packages/GlintCore/Tests/GlintCoreTests/<this>`.
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent() // GlintCoreTests
        .deletingLastPathComponent() // Tests
        .deletingLastPathComponent() // GlintCore
        .deletingLastPathComponent() // Packages
        .deletingLastPathComponent()

    static func url(_ path: String) -> URL { root.appendingPathComponent(path) }

    /// Whether `path` is in this checkout. The owner's working files — his
    /// checklist, the release and beta checklists, the CI workflows — stay
    /// private until 1.0, so the public repository has none of them, and a
    /// test that reads one is skipped there (`privateFile`) rather than red.
    static func has(_ path: String) -> Bool {
        FileManager.default.fileExists(atPath: url(path).path)
    }

    /// Why a test that reads a private working file did not run.
    static let privateFile: Comment = "a private working file, not in the public repository"

    /// Whether the checkout is a git one: a folder unpacked from GitHub's
    /// Download ZIP has no `.git`, and a test that asks git about the tree
    /// is skipped there (`gitCheckout`) rather than red. A worktree's `.git`
    /// is a file, which counts.
    static var isGitCheckout: Bool { has(".git") }

    /// Why a test that asks git about the tree did not run.
    static let gitCheckout: Comment = "needs a git checkout"

    static func text(_ path: String) throws -> String {
        try String(contentsOf: url(path), encoding: .utf8)
    }

    struct Run {
        let status: Int32
        let output: String
    }

    /// Runs `command` in a non-interactive `/bin/bash` in `directory`, stdin
    /// closed, git's user and system configuration left out, `environment`
    /// laid over the test's own.
    static func bash(_ command: String, in directory: URL, arguments: [String] = [],
                     environment overrides: [String: String] = [:]) throws -> Run
    {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", command, "bash"] + arguments
        process.currentDirectoryURL = directory
        var environment = ProcessInfo.processInfo.environment
        environment["GIT_CONFIG_GLOBAL"] = "/dev/null"
        environment["GIT_CONFIG_NOSYSTEM"] = "1"
        environment["GIT_AUTHOR_NAME"] = "Glint tests"
        environment["GIT_AUTHOR_EMAIL"] = "tests@glint.invalid"
        environment["GIT_COMMITTER_NAME"] = "Glint tests"
        environment["GIT_COMMITTER_EMAIL"] = "tests@glint.invalid"
        // Whatever the shell running the tests has set for a real release
        // never reaches a script under test; a test that wants one sets it.
        for name in ["GLINT_RELEASE_TEAM", "GLINT_NOTARY_PROFILE", "GLINT_SPARKLE_PUBLIC_KEY",
                     "SBOM_CREATED", "SBOM_NAMESPACE"]
        {
            environment[name] = nil
        }
        for (name, value) in overrides { environment[name] = value }
        process.environment = environment
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return Run(status: process.terminationStatus, output: String(decoding: data, as: UTF8.self))
    }

    static func scratch(_ label: String) throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-\(label)-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        // The real path: `/var` is a link to `/private/var`, and a script
        // that prints `pwd -P` must agree with the test's own paths
        // (Foundation's `resolvingSymlinksInPath` drops `/private` instead).
        guard let real = realpath(url.path, nil) else { return url }
        defer { free(real) }
        return URL(fileURLWithPath: String(cString: real), isDirectory: true)
    }

    static func write(_ text: String, to path: String, in directory: URL, executable: Bool = false) throws {
        let url = directory.appendingPathComponent(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        if executable {
            try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        }
    }

    /// A git repository in `directory` with everything in it committed once.
    @discardableResult
    static func commitAll(in directory: URL, message: String = "base") throws -> String {
        let run = try bash("git init -q 2>/dev/null; git add -A && git commit -q --allow-empty -m \"$1\" && git rev-parse HEAD",
                           in: directory, arguments: [message])
        try #require(run.status == 0, "the scratch repository was not committed: \(run.output)")
        return run.output.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// A property list file from `dictionary`, written as XML.
    static func writePlist(_ dictionary: [String: Any], to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try PropertyListSerialization.data(fromPropertyList: dictionary, format: .xml, options: 0)
        try data.write(to: url)
    }
}

extension String {
    /// The text of the shell function `name` in this script — from its
    /// `name() {` line to the brace that closes it, counting braces outside
    /// quotes and comments — or nil when it is not defined.
    func shellFunction(_ name: String) -> String? {
        let lines = components(separatedBy: "\n")
        guard let start = lines.firstIndex(where: { $0.hasPrefix("\(name)() {") }) else { return nil }
        var depth = 0
        var body: [String] = []
        for line in lines[start...] {
            body.append(line)
            depth += line.braceBalance
            if depth == 0 { return body.joined(separator: "\n") }
        }
        return nil
    }

    /// `{` less `}` in one line of shell, outside quotes, `${…}` expansions
    /// and comments.
    var braceBalance: Int {
        var balance = 0
        var quote: Character?
        var previous: Character = " "
        var expansion = 0
        for character in self {
            if let open = quote {
                if character == open, previous != "\\" { quote = nil }
            } else if character == "#", previous == " " || previous == "\t" {
                break
            } else if character == "'" || character == "\"" {
                quote = character
            } else if character == "{", previous == "$" {
                expansion += 1
            } else if character == "}", expansion > 0 {
                expansion -= 1
            } else if character == "{" {
                balance += 1
            } else if character == "}" {
                balance -= 1
            }
            previous = character
        }
        return balance
    }

    /// The lines that are not shell comments.
    var withoutShellComments: String {
        components(separatedBy: "\n")
            .filter { !$0.trimmingCharacters(in: .whitespaces).hasPrefix("#") }
            .joined(separator: "\n")
    }
}
