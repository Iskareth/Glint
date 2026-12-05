//  OwnerOnlyFilesTests.swift — owner-only folders and files, on a real file
//  system, in a fresh temporary folder per test, with synthetic content only.
//
//  `~/.Trash` is never listed: it is TCC-protected (INFERRED), and "a
//  forgotten file is not in the Trash" is the owner's check, not this one's.

import Darwin
import Foundation
import Testing
@testable import GlintCore

/// A fresh folder under the temporary directory, removed when the test ends.
private final class Scratch {
    let root: URL

    init() {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-owner-only-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    func url(_ path: String, directory: Bool = false) -> URL {
        root.appendingPathComponent(path, isDirectory: directory)
    }
}

/// The paths a `PosixOwnerOnlyFileSystem` asked its unlink seam to remove,
/// answered with `result` and never passed on to the disk.
private final class UnlinkRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    private let result: Int32

    init(answering result: Int32 = 0) {
        self.result = result
    }

    var paths: [String] { lock.withLock { recorded } }

    func unlink(_ path: String) -> Int32 {
        lock.withLock { recorded.append(path) }
        return result
    }
}

private func mode(of url: URL) throws -> mode_t {
    var info = stat()
    #expect(lstat(url.path, &info) == 0)
    return info.st_mode & 0o7777
}

private func isRegularFile(_ url: URL) -> Bool {
    var info = stat()
    return lstat(url.path, &info) == 0 && info.st_mode & S_IFMT == S_IFREG
}

private let files = PosixOwnerOnlyFileSystem()

@Test func theFolderIs0700AndFilesAre0600AfterCreateAndReplace() throws {
    let scratch = Scratch()
    let folder = scratch.url("Glint/pinned", directory: true)
    try files.ensureDirectory(folder)
    #expect(try mode(of: folder) == 0o700)

    let file = folder.appendingPathComponent("a.json")
    try files.writeAtomically(Data("first".utf8), to: file)
    #expect(try mode(of: file) == 0o600)
    try files.writeAtomically(Data("second".utf8), to: file)
    #expect(try mode(of: file) == 0o600)
    #expect(try files.readRegularFile(file, cap: 100) == Data("second".utf8))
    // Nothing of the write's own is left behind.
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path) == ["a.json"])
}

@Test func aWrongModeIsResetAndAMissingParentIsMadeOwnerOnly() throws {
    let scratch = Scratch()
    let folder = scratch.url("open", directory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false,
                                            attributes: [.posixPermissions: 0o755])
    try files.ensureDirectory(folder)
    #expect(try mode(of: folder) == 0o700)

    let nested = scratch.url("new/inner", directory: true)
    try files.ensureDirectory(nested)
    #expect(try mode(of: nested) == 0o700)
    #expect(try mode(of: scratch.url("new", directory: true)) == 0o700)
}

/// For a folder Glint shares, such as `<AppSupport>/Glint`: made 0700 when
/// missing, left as it is when not.
@Test func createDirectoryIfMissingNeverChangesAnExistingFolder() throws {
    let scratch = Scratch()
    let shared = scratch.url("Glint", directory: true)
    try files.createDirectoryIfMissing(shared)
    #expect(try mode(of: shared) == 0o700)
    #expect(chmod(shared.path, 0o750) == 0)
    try files.createDirectoryIfMissing(shared)
    #expect(try mode(of: shared) == 0o750)
}

@Test func aSymlinkAtTheFolderPathIsRefused() throws {
    let scratch = Scratch()
    let elsewhere = scratch.url("elsewhere", directory: true)
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: false)
    let link = scratch.url("pinned", directory: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: elsewhere)

    #expect(throws: OwnerOnlyFileError.symlink(path: link.path)) { try files.ensureDirectory(link) }
    #expect(throws: OwnerOnlyFileError.symlink(path: link.path)) { try files.createDirectoryIfMissing(link) }
}

@Test func aFileAtTheFolderPathIsRefused() throws {
    let scratch = Scratch()
    let file = scratch.url("pinned")
    try Data("x".utf8).write(to: file)
    #expect(throws: OwnerOnlyFileError.notADirectory(path: file.path)) { try files.ensureDirectory(file) }
}

/// A symlink planted where Glint writes is replaced, never written through.
@Test func aSymlinkAtTheFilePathIsReplacedAndItsTargetUntouched() throws {
    let scratch = Scratch()
    let folder = scratch.url("pinned", directory: true)
    try files.ensureDirectory(folder)
    let target = scratch.url("target.txt")
    try Data("the target's own".utf8).write(to: target)
    let file = folder.appendingPathComponent("a.json")
    try FileManager.default.createSymbolicLink(at: file, withDestinationURL: target)

    try files.writeAtomically(Data("pinned".utf8), to: file)
    #expect(isRegularFile(file))
    #expect(try files.readRegularFile(file, cap: 100) == Data("pinned".utf8))
    #expect(try Data(contentsOf: target) == Data("the target's own".utf8))
}

@Test func aSymlinkIsNeverRead() throws {
    let scratch = Scratch()
    let target = scratch.url("target.txt")
    try Data("x".utf8).write(to: target)
    let link = scratch.url("link.md")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)
    #expect(throws: OwnerOnlyFileError.symlink(path: link.path)) { try files.readRegularFile(link, cap: 100) }
}

/// A FIFO planted where Glint reads would hang a blocking open forever.
@Test(.timeLimit(.minutes(1))) func aFIFOIsRefusedWithoutHanging() throws {
    let scratch = Scratch()
    let fifo = scratch.url("voice.md")
    #expect(mkfifo(fifo.path, 0o600) == 0)
    #expect(throws: OwnerOnlyFileError.notARegularFile(path: fifo.path)) { try files.readRegularFile(fifo, cap: 100) }
}

@Test func theReadCapIsInclusive() throws {
    let scratch = Scratch()
    let file = scratch.url("actions.json")
    try Data(repeating: 0x41, count: 10).write(to: file)
    #expect(try files.readRegularFile(file, cap: 10).count == 10)
    #expect(throws: OwnerOnlyFileError.tooLarge(path: file.path, cap: 9)) { try files.readRegularFile(file, cap: 9) }
    #expect(throws: OwnerOnlyFileError.notFound(path: scratch.url("missing").path)) {
        try files.readRegularFile(scratch.url("missing"), cap: 9)
    }
}

/// Forget is gone at once: one `unlink`, and nothing else.
///
/// The seam is a fake and the path has never existed, so a `removeNow` that
/// did anything but call the seam — moved the file to the Trash, say — fails
/// here without touching a real file. Mutations of the removing path are run
/// against this test, never against a real file.
@Test func removeNowCallsUnlinkOnceAndNothingElse() throws {
    let scratch = Scratch()
    let file = scratch.url("never-written.json")
    let recorder = UnlinkRecorder()
    try PosixOwnerOnlyFileSystem(unlink: recorder.unlink).removeNow(file)
    #expect(recorder.paths == [file.path])
    #expect(!FileManager.default.fileExists(atPath: file.path))

    // Already gone is done; any other failure is reported.
    try PosixOwnerOnlyFileSystem(unlink: UnlinkRecorder(answering: ENOENT).unlink).removeNow(file)
    #expect(throws: OwnerOnlyFileError.system(path: file.path, call: "unlink", errno: EACCES)) {
        try PosixOwnerOnlyFileSystem(unlink: UnlinkRecorder(answering: EACCES).unlink).removeNow(file)
    }
}

/// What `removeNow` calls in production removes the path, and says when it
/// is already gone.
@Test func theUnlinkSeamLeavesThePathGone() throws {
    let scratch = Scratch()
    let file = scratch.url("a.json")
    try Data("synthetic".utf8).write(to: file)
    #expect(PosixOwnerOnlyFileSystem.systemUnlink(file.path) == 0)
    #expect(!FileManager.default.fileExists(atPath: file.path))
    #expect(PosixOwnerOnlyFileSystem.systemUnlink(file.path) == ENOENT)
}

/// A write killed between creating its fresh file and renaming it leaves that
/// file — everything it was writing — where no listing shows it. The next
/// load, or a Forget, removes it; nothing else in the folder is touched.
@Test func whatAnInterruptedWriteLeavesIsRemovedLater() throws {
    let scratch = Scratch()
    let folder = scratch.url("pinned", directory: true)
    try files.ensureDirectory(folder)
    // A folder where the file should go makes the rename fail, and a seam
    // that removes nothing stands in for the cleanup a killed process never
    // runs.
    let target = folder.appendingPathComponent("b.json")
    try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
    let killed = PosixOwnerOnlyFileSystem(unlink: UnlinkRecorder().unlink)
    #expect(throws: OwnerOnlyFileError.system(path: target.path, call: "rename", errno: EISDIR)) {
        try killed.writeAtomically(Data("pinned".utf8), to: target)
    }
    let orphans = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        .filter(PosixOwnerOnlyFileSystem.isTemporaryName)
    #expect(orphans.count == 1)
    #expect(try files.listRegularFiles(in: folder, extension: "json").isEmpty, "a listing never shows one")

    // Hidden and temporary-looking names that are not a write's own stay.
    let kept = [".hidden.md", ".notes.tmp", "a.md.\(UUID().uuidString).glint-tmp",
                ".a.md.not-a-uuid.glint-tmp", "b.json"]
    for name in kept where name != "b.json" {
        try Data("kept".utf8).write(to: folder.appendingPathComponent(name))
    }
    #expect(try files.removeOrphanedTemporaries(in: folder) == 1)
    #expect(try FileManager.default.contentsOfDirectory(atPath: folder.path).sorted() == kept.sorted())
    #expect(try files.removeOrphanedTemporaries(in: folder) == 0)
    #expect(try files.removeOrphanedTemporaries(in: scratch.url("missing", directory: true)) == 0)
}

@Test func aSymlinkedFolderIsNotCleaned() throws {
    let scratch = Scratch()
    let elsewhere = scratch.url("elsewhere", directory: true)
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: false)
    let orphan = elsewhere.appendingPathComponent(PosixOwnerOnlyFileSystem.temporaryName(for: "a.json"))
    try Data("kept".utf8).write(to: orphan)
    let link = scratch.url("pinned", directory: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: elsewhere)
    #expect(throws: OwnerOnlyFileError.symlink(path: link.path)) { try files.removeOrphanedTemporaries(in: link) }
    #expect(FileManager.default.fileExists(atPath: orphan.path))
}

@Test func theBackupFlagReadsBack() throws {
    let scratch = Scratch()
    let folder = scratch.url("pinned", directory: true)
    try files.ensureDirectory(folder)
    #expect(try files.isExcludedFromBackup(folder) == false)
    try files.setExcludedFromBackup(folder)
    #expect(try files.isExcludedFromBackup(folder) == true)
}

@Test func listingFindsOnlyRegularFilesWithTheExtension() throws {
    let scratch = Scratch()
    let folder = scratch.url("voices", directory: true)
    try files.ensureDirectory(folder)
    try files.writeAtomically(Data("b".utf8), to: folder.appendingPathComponent("b.md"))
    try files.writeAtomically(Data("a".utf8), to: folder.appendingPathComponent("a.md"))
    try files.writeAtomically(Data("x".utf8), to: folder.appendingPathComponent("notes.txt"))
    try files.writeAtomically(Data("h".utf8), to: folder.appendingPathComponent(".hidden.md"))
    try FileManager.default.createDirectory(at: folder.appendingPathComponent("folder.md"),
                                            withIntermediateDirectories: false)
    try FileManager.default.createSymbolicLink(at: folder.appendingPathComponent("link.md"),
                                               withDestinationURL: folder.appendingPathComponent("a.md"))
    #expect(mkfifo(folder.appendingPathComponent("fifo.md").path, 0o600) == 0)

    let listed = try files.listRegularFiles(in: folder, extension: "md").map(\.lastPathComponent)
    #expect(listed == ["a.md", "b.md"])
}

/// There is no way to move a file to the Trash from here: Forget is gone at
/// once. The tokens are built so this file does not match itself.
@Test func noTrashInOwnerOnlyFiles() throws {
    let source = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/GlintCore/OwnerOnlyFiles.swift")
    let text = try String(contentsOf: source, encoding: .utf8)
    #expect(text.contains("func removeNow"), "the grep reads the right file")
    for token in ["trash" + "Item", "re" + "cycle"] {
        #expect(!text.contains(token), "OwnerOnlyFiles.swift names \(token)")
    }
}

@Test func theSupportFolderIsGlintsOwn() {
    #expect(SupportDirectory.glint.path.hasSuffix("/Library/Application Support/Glint"))
    #expect(SupportDirectory.subfolder("pinned").path.hasSuffix("/Library/Application Support/Glint/pinned"))
}
