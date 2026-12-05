//  MemoryStoreTests.swift — what is read from the folder, what is written to
//  it and what Forget removes, and the ledger that decides which notes are
//  Glint's (M9 lane M, THREAT-MODEL T31, T32, T35). Every rule decides what
//  is read from a folder or written to one: mutation-tested.

import Foundation
import Testing
@testable import GlintCore

/// A folder in memory: names to bytes, some of them iCloud placeholders, and
/// a log of every call that changed anything.
final class FakeVault: VaultFileSystem, @unchecked Sendable {
    private let lock = NSLock()
    private var files: [String: (data: Data, dataless: Bool)] = [:]
    private var notesFolder: NotesFolderState = .existing
    private(set) var reads: [String] = []
    private(set) var changes: [String] = []
    var failWrite: VaultFileError?

    init(_ files: [String: Data] = [:], dataless: Set<String> = [], notesFolder: NotesFolderState = .existing) {
        for (name, data) in files { self.files[name] = (data, dataless.contains(name)) }
        self.notesFolder = notesFolder
    }

    var names: [String] { lock.withLock { files.keys.sorted() } }
    var readNames: [String] { lock.withLock { reads } }
    var changeLog: [String] { lock.withLock { changes } }

    func data(_ name: String) -> Data? { lock.withLock { files[name]?.data } }

    func facts(of folder: URL) -> MemoryFolderFacts {
        MemoryFolderFacts(exists: true, isSymlink: false, isDirectory: true, ownedByUser: true, createsExclusively: true,
                          isUbiquitous: false, resolvedPath: folder.path)
    }

    func prepareNotesFolder(in _: URL, create _: Bool) throws -> NotesFolderState { lock.withLock { notesFolder } }

    func listNotes(in _: URL, limit: Int) throws -> (entries: [VaultEntry], truncated: Bool) {
        lock.withLock {
            let entries = files.keys.sorted().map {
                VaultEntry(name: $0, size: files[$0]?.data.count ?? 0, modified: Date(timeIntervalSince1970: 0),
                           isDataless: files[$0]?.dataless ?? false)
            }
            return (Array(entries.prefix(limit)), entries.count > limit)
        }
    }

    func readNote(_ name: String, in _: URL, cap: Int) throws -> Data {
        try lock.withLock {
            reads.append(name)
            guard let file = files[name] else { throw VaultFileError.notFound }
            guard !file.dataless else { throw VaultFileError.notDownloaded }
            guard file.data.count <= cap else { throw VaultFileError.tooLarge }
            return file.data
        }
    }

    func createNote(_ data: Data, candidates: [String], in _: URL, cancellation: VaultCancellation) throws -> String {
        try lock.withLock {
            if let failWrite { throw failWrite }
            if cancellation.isCancelled { throw VaultFileError.cancelled }
            guard let name = candidates.first(where: { files[$0] == nil }) else { throw VaultFileError.nameTaken }
            files[name] = (data, false)
            changes.append("create \(name)")
            return name
        }
    }

    func removeNote(_ name: String, in _: URL, cap _: Int, isTheNote: @Sendable (Data) -> Bool,
                    cancellation _: VaultCancellation) throws
    {
        try lock.withLock {
            guard let file = files[name] else { return }
            guard !file.dataless else { throw VaultFileError.notDownloaded }
            guard isTheNote(file.data) else { throw VaultFileError.notTheNote }
            files[name] = nil
            changes.append("unlink \(name)")
        }
    }

    func removeOrphanedTemporaries(in _: URL) throws -> Int {
        lock.withLock { changes.append("sweep") }
        return 0
    }
}

private let folder = URL(fileURLWithPath: "/Vault", isDirectory: true)

func noteBytes(_ id: UUID, body: String = "Ada wants the review moved to Monday.",
               people: [String] = ["Ada Lovelace"]) -> Data
{
    let note = try? MemoryCardText.note("Title\n" + body, links: MemoryLinks(people: people, projects: [], topics: []),
                                        source: "Mail", id: id, at: Date(timeIntervalSince1970: 1_792_757_100)).get()
    return note?.rendered(timeZone: TimeZone(identifier: "UTC") ?? .current) ?? Data()
}

private let mine = UUID()
private let theirs = UUID()
private let forgotten = UUID()

// MARK: - The ledger

@Test func onlyTheLedgersNotesAreGlintsAndATombstoneWins() {
    var ledger = MemoryLedger(written: [mine])
    #expect(ledger.standing(of: mine) == .saved)
    #expect(ledger.standing(of: theirs) == .notSavedHere)
    ledger.forget(mine)
    #expect(ledger.standing(of: mine) == .forgotten)
    let usedForgotten = ledger.use(mine)
    #expect(!usedForgotten, "a forgotten note is never used again, not even through Use")
    ledger.recordWritten(mine)
    #expect(ledger.standing(of: mine) == .forgotten)
    let usedTheirs = ledger.use(theirs)
    #expect(usedTheirs)
    #expect(ledger.standing(of: theirs) == .saved)
}

@Test func theStoredLedgerIsNeverTrusted() {
    let stored: [Any] = [mine.uuidString, "Q3 budget with Ada", 42, mine.uuidString, theirs.uuidString.lowercased()]
    let ledger = MemoryLedger(storedWritten: stored, storedForgotten: "not a list")
    #expect(ledger.written == [mine, theirs])
    #expect(ledger.forgotten.isEmpty)
    #expect(MemoryLedger(storedWritten: [mine.uuidString], storedForgotten: [mine.uuidString]).standing(of: mine)
        == .forgotten)
}

@Test func theLedgerKeepsOnlyUUIDsAndACap() {
    let many = (0 ..< MemoryLedger.maxEntries + 5).map { _ in UUID() }
    let ledger = MemoryLedger(written: many)
    #expect(ledger.written.count == MemoryLedger.maxEntries)
    #expect(ledger.written.first == many[5], "the oldest went")
    #expect(ledger.storedWritten.allSatisfy { UUID(uuidString: $0) != nil })
}

// MARK: - Reading

@Test func onlyGlintsOwnNotesAreUsedAndTheRestAreSortedOut() throws {
    let vault = FakeVault([
        "2026-10-23 Mine.md": noteBytes(mine),
        "2026-10-23 Theirs.md": noteBytes(theirs),
        "2026-10-23 Back.md": noteBytes(forgotten),
        "2026-10-23 Copy.md": noteBytes(mine),
        "2026-10-23 Hidden.md": Data(String(decoding: noteBytes(UUID()), as: UTF8.self)
            .replacingOccurrences(of: "Monday", with: "Mon\u{200B}day").utf8),
        "Plain.md": Data("My own note, no properties.".utf8),
        "2026-10-23 Cloud.md": noteBytes(UUID()),
    ], dataless: ["2026-10-23 Cloud.md"])
    var ledger = MemoryLedger(written: [mine])
    ledger.forget(forgotten)
    let catalog = try MemoryStore.read(folder: folder, ledger: ledger, files: vault).get()
    // "Copy" sorts before "Mine": the first file with an id is used, and the
    // second is a duplicate.
    #expect(catalog.notes.map(\.fileName) == ["2026-10-23 Copy.md"])
    #expect(catalog.notes.first?.title == "Copy")
    #expect(catalog.notes.first?.links.people == ["Ada Lovelace"])
    #expect(catalog.notSavedHere.map(\.id) == [theirs])
    #expect(catalog.cameBack.map(\.id) == [forgotten])
    #expect(catalog.notDownloaded == ["2026-10-23 Cloud.md"])
    #expect(catalog.refused == [RefusedMemory(fileName: "2026-10-23 Hidden.md", reason: .hiddenCharacters),
                                RefusedMemory(fileName: "2026-10-23 Mine.md", reason: .duplicate)])
    #expect(!vault.readNames.contains("2026-10-23 Cloud.md"), "a placeholder is never read")
    #expect(vault.changeLog.isEmpty, "a read changes nothing")
}

/// The review of lane M, important finding 1: a note's file name is its
/// title, which the `<memory title=…>` attribute sends — and Obsidian's
/// rename, or a collaborator in a shared vault (T32), can put into it what
/// nobody sees, where the body's check never looks. Such a note is refused
/// like a body that hides characters, before the ledger is asked, so it is
/// neither used nor offered Use, and nothing hidden reaches the frame.
@Test func aNoteWhoseFileNameHidesCharactersIsRefusedAndNeverSent() throws {
    let hiding = [
        "2026-10-23 Budget\u{E0049}\u{E0047}\u{E004E}\u{E004F}\u{E0052}\u{E0045}\u{202E}.md",
        "2026-10-23 Plan\u{2066}review.md",
        "2026-10-23 Tab\there.md",
        "2026-10-23 Two\nlines.md",
        "2026-10-23 Carriage\rreturn.md",
        "2026-10-23 Line\u{2028}separator.md",
    ]
    let ids = hiding.map { _ in UUID() }
    var files = Dictionary(uniqueKeysWithValues: zip(hiding, ids.map { noteBytes($0) }))
    files["2026-10-23 Plain budget.md"] = noteBytes(mine)
    // A renamed copy that sorts first claims nothing: the note is still used.
    files["2026-10-23 A\u{200B}copy.md"] = noteBytes(mine)
    // Not in the ledger: refused too, never offered Use.
    let elsewhere = UUID()
    files["2026-10-23 Elsewhere\u{200B}.md"] = noteBytes(elsewhere)
    // What scripts and emoji need still passes (`InvisibleCharacters`).
    let joined = UUID()
    files["2026-10-23 \u{1F469}\u{200D}\u{1F4BB} setup \u{0645}\u{200C}\u{06CC}.md"] = noteBytes(joined)
    let vault = FakeVault(files)
    let ledger = MemoryLedger(written: ids + [mine, joined])
    let catalog = try MemoryStore.read(folder: folder, ledger: ledger, files: vault).get()
    #expect(Set(catalog.notes.map(\.id)) == [mine, joined])
    #expect(catalog.notSavedHere.isEmpty, "a hidden name is refused, never offered Use")
    let refused = catalog.refused.sorted { $0.fileName < $1.fileName }
    let expected = (hiding + ["2026-10-23 Elsewhere\u{200B}.md", "2026-10-23 A\u{200B}copy.md"]).sorted()
        .map { RefusedMemory(fileName: $0, reason: .hiddenCharacters) }
    #expect(refused == expected)

    // Every note names Ada Lovelace, so each one that is used is picked.
    let picked = MemoryIndex(catalog.notes).pick(for: "Ada Lovelace wants the budget plan")
    #expect(picked.count == 2)
    let frame = PromptBuilder.memoryBlock(picked.map(\.ref))
    #expect(InvisibleCharacters.scan(frame).isEmpty)
    #expect(!frame.contains("\t") && !frame.contains("\r") && !frame.contains("\u{2028}"))
}

@Test func theCapsStopARead() throws {
    let files = Dictionary(uniqueKeysWithValues: (0 ..< 6).map { ("\($0).md", noteBytes(UUID())) })
    let size = noteBytes(UUID()).count
    let vault = FakeVault(files)
    let limits = MemoryLimits(perFileBytes: size, totalBytes: size * 3, files: 5)
    let catalog = try MemoryStore.read(folder: folder, ledger: MemoryLedger(), files: vault, limits: limits).get()
    #expect(catalog.overLimit)
    #expect(vault.readNames == ["0.md", "1.md", "2.md"], "the total cap stops the read")
    let small = MemoryLimits(perFileBytes: size - 1, totalBytes: .max, files: 10)
    let refused = try MemoryStore.read(folder: folder, ledger: MemoryLedger(), files: FakeVault(files), limits: small)
        .get()
    #expect(refused.refused.count == 6 && refused.refused.allSatisfy { $0.reason == .tooLarge })
    #expect(refused.notSavedHere.isEmpty)
}

@Test func aMissingOrUndownloadedGlintFolderReadsAsNothing() throws {
    let missing = try MemoryStore.read(folder: folder, ledger: MemoryLedger(),
                                       files: FakeVault(notesFolder: .missing)).get()
    #expect(missing == MemoryCatalog())
    let cloud = try MemoryStore.read(folder: folder, ledger: MemoryLedger(),
                                     files: FakeVault(["x.md": noteBytes(mine)], notesFolder: .notDownloaded)).get()
    #expect(cloud.folderNotDownloaded && cloud.notes.isEmpty)
}

@Test func aCancelledReadStops() {
    let vault = FakeVault(["a.md": noteBytes(mine)])
    #expect(MemoryStore.read(folder: folder, ledger: MemoryLedger(written: [mine]), files: vault,
                             isCancelled: { true }) == .failure(.cancelled))
    #expect(vault.readNames.isEmpty)
}

// MARK: - Writing and forgetting

@Test func aWriteSweepsThenCreatesUnderTheDatedTitle() throws {
    let vault = FakeVault()
    let note = try MemoryCardText.note("Q3 budget\nAda wants Monday.", links: .none, source: nil, id: mine,
                                       at: Date(timeIntervalSince1970: 1_792_757_100)).get()
    let name = try MemoryStore.write(note, folder: folder, files: vault, timeZone: TimeZone(identifier: "UTC") ?? .current,
                                     cancellation: VaultCancellation()).get()
    #expect(name == "2026-10-23 Q3 budget.md")
    #expect(vault.changeLog == ["sweep", "create 2026-10-23 Q3 budget.md"])
    let again = try MemoryStore.write(note, folder: folder, files: vault, timeZone: TimeZone(identifier: "UTC") ?? .current,
                                      cancellation: VaultCancellation()).get()
    #expect(again == "2026-10-23 Q3 budget 2.md")
}

@Test func aFailedWriteSaysWhy() throws {
    let vault = FakeVault()
    vault.failWrite = .noSpace
    let note = try MemoryCardText.note("Q3 budget\nAda wants Monday.", links: .none, source: nil).get()
    #expect(MemoryStore.write(note, folder: folder, files: vault, cancellation: VaultCancellation())
        == .failure(.noSpace))
}

@Test func forgetRemovesOnlyTheNoteWithItsID() {
    let vault = FakeVault(["a.md": noteBytes(mine), "b.md": noteBytes(theirs)])
    #expect(MemoryStore.forget(mine, fileName: "b.md", folder: folder, files: vault,
                               cancellation: VaultCancellation()) == .notTheNote)
    #expect(vault.names == ["a.md", "b.md"])
    #expect(MemoryStore.forget(mine, fileName: "a.md", folder: folder, files: vault,
                               cancellation: VaultCancellation()) == .removed)
    #expect(vault.names == ["b.md"])
    #expect(vault.changeLog == ["sweep", "unlink a.md", "sweep"])
}

@Test func forgettingANoteICloudHasNotDownloadedRemovesNothing() {
    let vault = FakeVault(["a.md": noteBytes(mine)], dataless: ["a.md"])
    #expect(MemoryStore.forget(mine, fileName: "a.md", folder: folder, files: vault,
                               cancellation: VaultCancellation()) == .notDownloaded)
    #expect(vault.names == ["a.md"])
}
