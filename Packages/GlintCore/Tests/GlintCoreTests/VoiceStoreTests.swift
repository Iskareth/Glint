//  VoiceStoreTests.swift — the voices folder, on a real file system in a
//  fresh temporary folder per test, with synthetic voices. Removal goes
//  through a recording Trasher; `~/.Trash` is never touched or listed.

import Darwin
import Foundation
import Testing
@testable import GlintCore

private final class Scratch {
    let root: URL
    var voices: URL { root.appendingPathComponent("Glint/voices", isDirectory: true) }

    init() {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-voices-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }
}

/// Records what it was asked to trash and moves nothing.
private final class RecordingTrasher: Trasher, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [URL] = []
    var trashed: [URL] { lock.withLock { recorded } }

    func trash(_ file: URL) throws {
        lock.withLock { recorded.append(file) }
    }
}

/// The real owner-only file system, recording every sweep and whether one ran
/// while a write of the same store was in flight. Writes can be slowed down
/// to widen that window.
private final class RecordingFiles: OwnerOnlyFileSystem, @unchecked Sendable {
    private let real = PosixOwnerOnlyFileSystem()
    private let lock = NSLock()
    private var writesInFlight = 0
    private var sweepCount = 0
    private var sweepsBesideAWrite = 0
    var writeDelay: TimeInterval = 0
    /// Called once a write is in flight, before its delay.
    var onWriteStarted: (@Sendable () -> Void)?

    var sweeps: Int { lock.withLock { sweepCount } }
    var overlaps: Int { lock.withLock { sweepsBesideAWrite } }

    func ensureDirectory(_ directory: URL) throws { try real.ensureDirectory(directory) }
    func createDirectoryIfMissing(_ directory: URL) throws { try real.createDirectoryIfMissing(directory) }

    func writeAtomically(_ data: Data, to file: URL) throws {
        lock.withLock { writesInFlight += 1 }
        defer { lock.withLock { writesInFlight -= 1 } }
        onWriteStarted?()
        if writeDelay > 0 { Thread.sleep(forTimeInterval: writeDelay) }
        try real.writeAtomically(data, to: file)
    }

    func readRegularFile(_ file: URL, cap: Int) throws -> Data { try real.readRegularFile(file, cap: cap) }
    func removeNow(_ file: URL) throws { try real.removeNow(file) }

    func removeOrphanedTemporaries(in directory: URL) throws -> Int {
        lock.withLock {
            sweepCount += 1
            if writesInFlight > 0 { sweepsBesideAWrite += 1 }
        }
        return try real.removeOrphanedTemporaries(in: directory)
    }

    func setExcludedFromBackup(_ item: URL) throws { try real.setExcludedFromBackup(item) }
    func isExcludedFromBackup(_ item: URL) throws -> Bool { try real.isExcludedFromBackup(item) }

    func listRegularFiles(in directory: URL, extension fileExtension: String) throws -> [URL] {
        try real.listRegularFiles(in: directory, extension: fileExtension)
    }
}

private func voiceFile(_ name: String, guide: String = "Short sentences.") -> Data {
    Data(VoiceDocument.render(name: name, summary: "Synthetic", guide: guide).utf8)
}

private func mode(of url: URL) -> mode_t {
    var info = stat()
    _ = lstat(url.path, &info)
    return info.st_mode & 0o7777
}

private func kind(of url: URL) -> mode_t {
    var info = stat()
    _ = lstat(url.path, &info)
    return info.st_mode & S_IFMT
}

private func id(_ raw: String) throws -> VoiceID {
    try #require(VoiceID(raw))
}

// MARK: - Import

@Test func importIsAVerbatimCopy() throws {
    let scratch = Scratch()
    let source = scratch.root.appendingPathComponent("skills/mine/SKILL.md")
    try FileManager.default.createDirectory(at: source.deletingLastPathComponent(), withIntermediateDirectories: true)
    // Frontmatter Glint would never write — extra keys, a comment, CRLF —
    // so a store that re-rendered instead of copying is caught too.
    let original = Data("---\r\nname: Work email # mine\r\nlicense: MIT\r\n---\r\nKeep it short.\r\n".utf8)
    try original.write(to: source)
    let skill = SkillFile(path: source.path, bytes: original, otherEntries: 0)

    let store = VoiceStore(folder: scratch.voices, trasher: RecordingTrasher())
    let imported = try store.importSkill(skill)
    let stored = scratch.voices.appendingPathComponent("\(imported.rawValue).md")

    #expect(imported.rawValue == "work-email")
    #expect(kind(of: stored) == S_IFREG, "a regular file, never a link")
    #expect(try Data(contentsOf: stored) == original)
    #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.voices.path) == ["work-email.md"],
            "no sibling files")

    // An edit at the source afterwards changes nothing here.
    try Data("---\nname: Hijacked\n---\nSomething else.\n".utf8).write(to: source)
    #expect(try Data(contentsOf: stored) == original)
    #expect(store.load().voice(imported)?.name == "Work email")
}

/// A skill with no name (M9): the store writes what the preview showed — the
/// folder's name in the frontmatter Glint added, then the file's own bytes —
/// and reads it back under that name.
@Test func aNamelessSkillIsImportedAsThePreviewShowedIt() throws {
    let scratch = Scratch()
    let skill = SkillFile(path: "/Users/u/.claude/skills/plain/SKILL.md", bytes: Data("Write plainly.\n".utf8),
                          otherEntries: 0)
    let store = VoiceStore(folder: scratch.voices, trasher: RecordingTrasher())
    let imported = try store.importSkill(skill)
    let stored = scratch.voices.appendingPathComponent("\(imported.rawValue).md")
    #expect(imported.rawValue == "plain")
    #expect(try Data(contentsOf: stored) == skill.bytes)
    #expect(String(decoding: try Data(contentsOf: stored), as: UTF8.self) == "---\nname: \"plain\"\n---\n\nWrite plainly.\n")
    #expect(store.load().voice(imported)?.guide == "Write plainly.")
}

/// "Review to update" (M9): the source's new bytes, as previewed, written
/// verbatim over the skill's own file — its id kept, so whether it is on and
/// where it stands in the order are kept too. Refused, writing nothing,
/// unless they parse; and only over a skill file that is there.
@Test func anUpdateReplacesTheSkillsFileVerbatimAndKeepsItsID() throws {
    let scratch = Scratch()
    let store = VoiceStore(folder: scratch.voices, trasher: RecordingTrasher())
    let imported = try store.importVerbatim(voiceFile("Mail"))
    let stored = scratch.voices.appendingPathComponent("\(imported.rawValue).md")

    let newer = Data("---\r\nname: Mail\r\nlicense: MIT\r\n---\r\nNow warmer.\r\n".utf8)
    try store.replaceVerbatim(newer, of: imported)
    #expect(try Data(contentsOf: stored) == newer)
    #expect(store.load().voice(imported)?.guide == "Now warmer.")
    #expect(try FileManager.default.contentsOfDirectory(atPath: scratch.voices.path) == ["mail.md"])

    #expect(throws: VoiceStoreError.rejected(.emptyGuide)) {
        try store.replaceVerbatim(Data("---\nname: Mail\n---\n".utf8), of: imported)
    }
    #expect(try Data(contentsOf: stored) == newer, "a refused update writes nothing")
    let missing = try id("missing")
    #expect(throws: VoiceStoreError.notFound(missing)) { try store.replaceVerbatim(newer, of: missing) }
    #expect(!FileManager.default.fileExists(atPath: scratch.voices.appendingPathComponent("missing.md").path))
}

@Test func anImportThatDoesNotParseWritesNothing() {
    let scratch = Scratch()
    let store = VoiceStore(folder: scratch.voices, trasher: RecordingTrasher())
    #expect(throws: VoiceStoreError.rejected(.missingName)) {
        try store.importVerbatim(Data("---\ndescription: x\n---\nBody\n".utf8))
    }
    #expect(!FileManager.default.fileExists(atPath: scratch.voices.path), "not even the folder")
}

@Test func collisionsGetNumberedSuffixes() throws {
    let scratch = Scratch()
    let store = VoiceStore(folder: scratch.voices, trasher: RecordingTrasher())
    let ids = try (1 ... 3).map { _ in try store.importVerbatim(voiceFile("Work email")).rawValue }
    #expect(ids == ["work-email", "work-email-2", "work-email-3"])
    #expect(try store.save(name: "Work email", summary: "", guide: "G", as: nil).rawValue == "work-email-4")
    #expect(store.load().voices.count == 4)
}

@Test func idsComeFromTheName() {
    #expect(VoiceStore.baseID(for: "Work email") == "work-email")
    #expect(VoiceStore.baseID(for: "  Ärligt — talat!  ") == "arligt-talat")
    #expect(VoiceStore.baseID(for: "❤️") == "voice")
    #expect(VoiceStore.baseID(for: String(repeating: "abc ", count: 40)).count <= 60)
    #expect(VoiceID(VoiceStore.baseID(for: String(repeating: "x", count: 200))) != nil)
}

// MARK: - Modes and links

@Test func theFolderIs0700AndFilesAre0600() throws {
    let scratch = Scratch()
    let store = VoiceStore(folder: scratch.voices, trasher: RecordingTrasher())
    let saved = try store.save(name: "A", summary: "", guide: "G", as: nil)
    let file = scratch.voices.appendingPathComponent("\(saved.rawValue).md")
    #expect(mode(of: scratch.voices) == 0o700)
    #expect(mode(of: file) == 0o600)
    _ = try store.save(name: "A again", summary: "", guide: "G2", as: saved)
    #expect(mode(of: file) == 0o600)
    _ = try store.importVerbatim(voiceFile("B"))
    #expect(mode(of: scratch.voices.appendingPathComponent("b.md")) == 0o600)
}

@Test func aPlantedSymlinkIsRefused() throws {
    let scratch = Scratch()
    let elsewhere = scratch.root.appendingPathComponent("elsewhere.md")
    try voiceFile("Planted").write(to: elsewhere)
    try FileManager.default.createDirectory(at: scratch.voices, withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: scratch.voices.appendingPathComponent("planted.md"),
                                               withDestinationURL: elsewhere)
    let catalog = VoiceStore(folder: scratch.voices, trasher: RecordingTrasher()).load()
    #expect(catalog.voices.isEmpty)
    #expect(catalog.problems.map(\.fileName) == ["planted.md"])
    guard case .unreadable(.symlink) = catalog.problems.first?.reason else {
        Issue.record("a link is refused as one: \(catalog.problems)")
        return
    }
}

@Test func aSymlinkedVoicesFolderIsRefused() throws {
    let scratch = Scratch()
    let elsewhere = scratch.root.appendingPathComponent("elsewhere", isDirectory: true)
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
    try voiceFile("Planted").write(to: elsewhere.appendingPathComponent("planted.md"))
    try FileManager.default.createDirectory(at: scratch.voices.deletingLastPathComponent(),
                                            withIntermediateDirectories: true)
    try FileManager.default.createSymbolicLink(at: scratch.voices, withDestinationURL: elsewhere)
    let catalog = VoiceStore(folder: scratch.voices, trasher: RecordingTrasher()).load()
    #expect(catalog.voices.isEmpty)
    #expect(catalog.folderProblem == .symlink(path: scratch.voices.path))
}

// MARK: - Loading

@Test func anInvalidFileLandsInProblemsAndIsNeverOffered() throws {
    let scratch = Scratch()
    let store = VoiceStore(folder: scratch.voices, trasher: RecordingTrasher())
    _ = try store.save(name: "Good", summary: "", guide: "G", as: nil)
    try Data("---\nname: Bad\n---\n".utf8).write(to: scratch.voices.appendingPathComponent("bad.md"))
    try voiceFile("Upper").write(to: scratch.voices.appendingPathComponent("Upper Case.md"))
    try Data("not a voice".utf8).write(to: scratch.voices.appendingPathComponent("notes.txt"))
    let catalog = store.load()
    #expect(catalog.voices.map(\.name) == ["Good"])
    #expect(catalog.problems == [
        VoiceProblem(fileName: "Upper Case.md", reason: .badFileName),
        VoiceProblem(fileName: "bad.md", reason: .rejected(.emptyGuide)),
    ])
}

@Test func anOutsideEditIsSeenOnlyAfterReload() throws {
    let scratch = Scratch()
    let store = VoiceStore(folder: scratch.voices, trasher: RecordingTrasher())
    let saved = try store.save(name: "Before", summary: "", guide: "G", as: nil)
    let shown = store.load()
    try voiceFile("After").write(to: scratch.voices.appendingPathComponent("\(saved.rawValue).md"))
    // Nothing tells the holder of a catalogue that the file changed: there
    // is no watcher and no callback, only `load`.
    #expect(shown.voice(saved)?.name == "Before")
    #expect(store.load().voice(saved)?.name == "After")
}

@Test func aMissingFolderIsAnEmptyCatalogueAndIsNotCreated() {
    let scratch = Scratch()
    let catalog = VoiceStore(folder: scratch.voices, trasher: RecordingTrasher()).load()
    #expect(catalog == .empty)
    #expect(!FileManager.default.fileExists(atPath: scratch.voices.path))
}

@Test func savingKeepsTheIDWhenTheNameChanges() throws {
    let scratch = Scratch()
    let store = VoiceStore(folder: scratch.voices, trasher: RecordingTrasher())
    let saved = try store.save(name: "Work", summary: "", guide: "G", as: nil)
    #expect(try store.save(name: "Renamed", summary: "s", guide: "G2", as: saved) == saved)
    #expect(store.load().voice(saved)?.name == "Renamed")
    #expect(throws: VoiceStoreError.rejected(.emptyGuide)) {
        try store.save(name: "Renamed", summary: "", guide: "  \n", as: saved)
    }
    #expect(store.load().voice(saved)?.guide == "G2", "a refused save leaves the file as it was")
}

// MARK: - Removal and the sweep

@Test func removalGoesThroughTheTrasher() throws {
    let scratch = Scratch()
    let trasher = RecordingTrasher()
    let store = VoiceStore(folder: scratch.voices, trasher: trasher)
    let saved = try store.save(name: "Going", summary: "", guide: "G", as: nil)
    try store.remove(saved)
    let file = scratch.voices.appendingPathComponent("\(saved.rawValue).md")
    #expect(trasher.trashed == [file])
    // The store unlinked nothing itself: the recording fake moved nothing.
    #expect(FileManager.default.fileExists(atPath: file.path))
    #expect(throws: VoiceStoreError.notFound(try id("never-was"))) { try store.remove(id("never-was")) }
}

@Test func theStoreSweepsOnLoadAndAfterEveryWrite() throws {
    let scratch = Scratch()
    let files = RecordingFiles()
    let store = VoiceStore(folder: scratch.voices, files: files, trasher: RecordingTrasher())
    _ = store.load()
    #expect(files.sweeps == 1)
    let saved = try store.save(name: "A", summary: "", guide: "G", as: nil)
    #expect(files.sweeps == 2)
    _ = try store.importVerbatim(voiceFile("B"))
    #expect(files.sweeps == 3)
    try store.remove(saved)
    #expect(files.sweeps == 4)

    // What a killed write leaves is gone after the next load.
    let orphan = scratch.voices.appendingPathComponent(".a.md.\(UUID().uuidString).glint-tmp")
    FileManager.default.createFile(atPath: orphan.path, contents: Data("half a voice".utf8))
    _ = store.load()
    #expect(!FileManager.default.fileExists(atPath: orphan.path))
}

/// The sweep removes a write's fresh file; run beside one of the store's own
/// writes it would remove that file under it, and the write would fail. The
/// interleaving, reproduced: a save's write is held open on another thread,
/// and a load and an import are asked for meanwhile. Each waits for the
/// write, so no sweep runs beside it.
@Test(.timeLimit(.minutes(3))) func aSweepNeverRunsBesideTheStoresOwnWrite() throws {
    let scratch = Scratch()
    let files = RecordingFiles()
    // Wide enough that a load not held back reaches its sweep long before
    // the write ends, on a loaded machine too.
    files.writeDelay = 0.3
    let started = DispatchSemaphore(value: 0)
    files.onWriteStarted = { started.signal() }
    let store = VoiceStore(folder: scratch.voices, files: files, trasher: RecordingTrasher())
    let saved = DispatchSemaphore(value: 0)
    // A thread of its own, not the global queue: in a full parallel run the
    // global pool can be held by other tests' blocking waits, and the save
    // then never started within the wait (twice on 2026-10-26, load ~47).
    let writer = Thread {
        _ = try? store.save(name: "Slow", summary: "", guide: "G", as: nil)
        saved.signal()
    }
    writer.start()
    #expect(started.wait(timeout: .now() + 60) == .success)
    _ = store.load()
    _ = try store.importVerbatim(voiceFile("Second"))
    #expect(saved.wait(timeout: .now() + 60) == .success)
    #expect(files.sweeps == 3)
    #expect(files.overlaps == 0)
    #expect(store.load().voices.map(\.name).sorted() == ["Second", "Slow"])
}
