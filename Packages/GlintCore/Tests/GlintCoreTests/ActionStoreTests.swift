//  ActionStoreTests.swift — `actions.json` on a real file system, in a fresh
//  temporary folder per test, with synthetic content only (M5 lane A1).

import Darwin
import Foundation
import Testing
@testable import GlintCore

/// A fresh folder under the temporary directory, removed when the test ends.
/// `glint` is where the store keeps its file — not created until a test or
/// Reveal makes it.
private final class StoreScratch {
    let root: URL
    let glint: URL

    init() {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-actions-\(UUID().uuidString)", isDirectory: true)
        glint = root.appendingPathComponent("Glint", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    var file: URL { glint.appendingPathComponent("actions.json", isDirectory: false) }

    func makeFolder(mode: mode_t = 0o700) throws {
        try FileManager.default.createDirectory(at: glint, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: mode])
    }

    func write(_ data: Data) throws {
        try makeFolder()
        try data.write(to: file)
    }
}

/// The real file system, with every call the store makes written down in
/// order.
private final class RecordingFiles: OwnerOnlyFileSystem, @unchecked Sendable {
    private let real = PosixOwnerOnlyFileSystem()
    private let lock = NSLock()
    private var recorded: [String] = []

    var calls: [String] { lock.withLock { recorded } }

    private func note(_ call: String) { lock.withLock { recorded.append(call) } }

    func ensureDirectory(_ directory: URL) throws {
        note("ensureDirectory")
        try real.ensureDirectory(directory)
    }

    func createDirectoryIfMissing(_ directory: URL) throws {
        note("createDirectoryIfMissing")
        try real.createDirectoryIfMissing(directory)
    }

    func writeAtomically(_ data: Data, to file: URL) throws {
        note("write")
        try real.writeAtomically(data, to: file)
    }

    func readRegularFile(_ file: URL, cap: Int) throws -> Data {
        note("read")
        return try real.readRegularFile(file, cap: cap)
    }

    func removeNow(_ file: URL) throws {
        note("removeNow")
        try real.removeNow(file)
    }

    func removeOrphanedTemporaries(in directory: URL) throws -> Int {
        note("sweep")
        return try real.removeOrphanedTemporaries(in: directory)
    }

    func setExcludedFromBackup(_ item: URL) throws {
        note("setExcludedFromBackup")
        try real.setExcludedFromBackup(item)
    }

    func isExcludedFromBackup(_ item: URL) throws -> Bool {
        try real.isExcludedFromBackup(item)
    }

    func listRegularFiles(in directory: URL, extension fileExtension: String) throws -> [URL] {
        note("list")
        return try real.listRegularFiles(in: directory, extension: fileExtension)
    }
}

private func mode(of url: URL) throws -> mode_t {
    var info = stat()
    #expect(lstat(url.path, &info) == 0)
    return info.st_mode & 0o7777
}

/// A file of the user's own, unlike the defaults.
private let custom = ActionsJSON.file([
    ActionsJSON.action(id: "mine", title: "Mine"),
    ActionsJSON.action(id: "theirs", title: "Theirs", modes: ["read"], prompt: "Say {selection}."),
])

private let broken = ActionsJSON.file([ActionsJSON.action(extra: ["effect": "act"])])

private let instant = Date(timeIntervalSince1970: 1_800_000_000)

private func store(_ scratch: StoreScratch,
                   files: any OwnerOnlyFileSystem = PosixOwnerOnlyFileSystem()) -> ActionStore
{
    ActionStore(folder: scratch.glint, files: files, now: { instant })
}

// MARK: - Loading

@Test func noFileIsTheDefaults() {
    let scratch = StoreScratch()
    let actions = store(scratch)
    let report = actions.load()
    #expect(actions.actions == ActionDefaults.actions)
    #expect(report == ActionsLoadReport(source: .builtInDefaults, loaded: ActionDefaults.actions.count, issues: [],
                                        at: instant))
}

@Test func aGoodFileLoads() throws {
    let scratch = StoreScratch()
    try scratch.write(custom)
    let actions = store(scratch)
    let report = actions.load()
    #expect(actions.actions.map(\.id) == ["mine", "theirs"])
    #expect(report.source == .file)
    #expect(report.loaded == 2)
    #expect(report.issues.isEmpty)
    #expect(!report.keptPreviousSet)
}

/// A Reload of a file with an error keeps the set that was in effect, and
/// says so. Mutation: let a refused load fall back to the defaults.
@Test func theLastGoodSetIsKeptAfterABadReload() throws {
    let scratch = StoreScratch()
    try scratch.write(custom)
    let actions = store(scratch)
    actions.load()
    try broken.write(to: scratch.file)
    let report = actions.load()
    #expect(actions.actions.map(\.id) == ["mine", "theirs"])
    #expect(report.keptPreviousSet)
    #expect(report.source == .file)
    #expect(report.loaded == 2)
    #expect(report.errors == [ActionsIssue(severity: .error, path: "$.actions[0].effect", problem: .effectNotText)])
}

@Test func aBadFileAtLaunchKeepsTheDefaults() throws {
    let scratch = StoreScratch()
    try scratch.write(broken)
    let actions = store(scratch)
    let report = actions.load()
    #expect(actions.actions == ActionDefaults.actions)
    #expect(report.source == .builtInDefaults)
    #expect(report.keptPreviousSet)
}

/// Removing the file is going back to the defaults.
@Test func aRemovedFileIsTheDefaultsAgain() throws {
    let scratch = StoreScratch()
    try scratch.write(custom)
    let actions = store(scratch)
    actions.load()
    try FileManager.default.removeItem(at: scratch.file)
    #expect(actions.load().source == .builtInDefaults)
    #expect(actions.actions == ActionDefaults.actions)
}

/// `O_NOFOLLOW`: a symlink in the file's place is never read, whatever it
/// points at.
@Test func aSymlinkedFileIsRefused() throws {
    let scratch = StoreScratch()
    try scratch.makeFolder()
    let elsewhere = scratch.root.appendingPathComponent("elsewhere.json")
    try custom.write(to: elsewhere)
    try FileManager.default.createSymbolicLink(at: scratch.file, withDestinationURL: elsewhere)
    let actions = store(scratch)
    let report = actions.load()
    #expect(report.errors == [ActionsIssue(severity: .error, path: "$", problem: .unreadable(.symlink))])
    #expect(actions.actions == ActionDefaults.actions)
}

@Test func aFileOverTheCapIsRefusedUnread() throws {
    let scratch = StoreScratch()
    try scratch.write(Data(repeating: 0x20, count: ActionStore.maxFileBytes + 1))
    let report = store(scratch).load()
    #expect(report.errors == [ActionsIssue(severity: .error, path: "$",
                                           problem: .unreadable(.tooLarge(cap: ActionStore.maxFileBytes)))])
}

@Test(.timeLimit(.minutes(1)))
func aFIFOInTheFilesPlaceIsRefusedWithoutHanging() throws {
    let scratch = StoreScratch()
    try scratch.makeFolder()
    #expect(mkfifo(scratch.file.path, 0o600) == 0)
    let report = store(scratch).load()
    #expect(report.errors == [ActionsIssue(severity: .error, path: "$", problem: .unreadable(.notARegularFile))])
}

/// A write cut short leaves a fresh name behind; the store removes it when
/// it loads, before it reads.
@Test func loadSweepsWhatACutShortWriteLeft() throws {
    let scratch = StoreScratch()
    try scratch.write(custom)
    let orphan = scratch.glint.appendingPathComponent(".actions.json.\(UUID().uuidString).glint-tmp")
    try Data("{}".utf8).write(to: orphan)
    let files = RecordingFiles()
    store(scratch, files: files).load()
    #expect(!FileManager.default.fileExists(atPath: orphan.path))
    #expect(FileManager.default.fileExists(atPath: scratch.file.path))
    #expect(files.calls == ["sweep", "read"])
}

// MARK: - Reveal

/// With no file, Reveal writes the defaults — owner-only, in a folder it
/// makes owner-only — and the file it wrote is the one in effect.
@Test func revealWritesTheDefaultsWhenThereIsNoFile() throws {
    let scratch = StoreScratch()
    let files = RecordingFiles()
    let actions = store(scratch, files: files)
    let revealed = try actions.reveal()
    #expect(revealed == scratch.file)
    #expect(try mode(of: scratch.glint) == 0o700)
    #expect(try mode(of: scratch.file) == 0o600)
    let written = ActionsFile.parse(try Data(contentsOf: scratch.file))
    #expect(written.errors.isEmpty)
    #expect(written.actions == ActionDefaults.actions)
    #expect(actions.report.source == .file)
    // The one write is followed by a sweep, with no write of the store's in
    // flight.
    #expect(files.calls == ["createDirectoryIfMissing", "read", "write", "sweep", "read"])
}

@Test func revealNeverWritesOverAFile() throws {
    let scratch = StoreScratch()
    try scratch.write(custom)
    let files = RecordingFiles()
    try store(scratch, files: files).reveal()
    #expect(try Data(contentsOf: scratch.file) == custom)
    #expect(!files.calls.contains("write"))
}

/// Nor over a symlink in its place: only a path with nothing at it is
/// written.
@Test func revealLeavesASymlinkAlone() throws {
    let scratch = StoreScratch()
    try scratch.makeFolder()
    let elsewhere = scratch.root.appendingPathComponent("elsewhere.json")
    try custom.write(to: elsewhere)
    try FileManager.default.createSymbolicLink(at: scratch.file, withDestinationURL: elsewhere)
    let files = RecordingFiles()
    try store(scratch, files: files).reveal()
    #expect(!files.calls.contains("write"))
    #expect(try Data(contentsOf: elsewhere) == custom)
}

/// `<AppSupport>/Glint` holds the engines' folders too: Reveal makes it only
/// when it is missing, and never changes one that exists.
@Test func revealNeverChangesAnExistingFolder() throws {
    let scratch = StoreScratch()
    try scratch.makeFolder(mode: 0o755)
    #expect(chmod(scratch.glint.path, 0o755) == 0)
    try store(scratch).reveal()
    #expect(try mode(of: scratch.glint) == 0o755)
    #expect(try mode(of: scratch.file) == 0o600)
}
