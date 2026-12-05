//  VaultFileSystemTests.swift — the user's folder, through `Glint/`, on a real
//  file system in a fresh temporary folder per test, with synthetic content
//  only (M9 lane M, THREAT-MODEL T35). Every rule here decides what is
//  written to, read from or removed from the user's folder: mutation-tested.
//
//  An iCloud placeholder (`SF_DATALESS`) cannot be made by a test — only a
//  file provider sets the flag — so the skipping of one is held with a fake
//  in `MemoryStoreTests`, and on a real one by OWNER-CHECKS item 475.

import Darwin
import Foundation
import Testing
@testable import GlintCore

/// A fresh folder standing for the one the user chose, removed after.
private final class Vault {
    let root: URL

    init() {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-vault-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    var notes: URL { root.appendingPathComponent("Glint", isDirectory: true) }

    func note(_ name: String) -> URL { notes.appendingPathComponent(name, isDirectory: false) }

    func names() -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: notes.path)) ?? []).sorted()
    }
}

private func mode(of url: URL) -> mode_t {
    var info = stat()
    _ = lstat(url.path, &info)
    return info.st_mode & 0o7777
}

private let files = PosixVaultFileSystem()
private let candidates = ["2026-10-23 Q3 budget.md", "2026-10-23 Q3 budget 2.md", "2026-10-23 Q3 budget 3.md"]

@Test func aNoteIsCreatedOwnerOnlyInAGlintFolderGlintMade() throws {
    let vault = Vault()
    let name = try files.createNote(Data("first".utf8), candidates: candidates, in: vault.root,
                                    cancellation: VaultCancellation())
    #expect(name == candidates[0])
    #expect(mode(of: vault.notes) == 0o700)
    #expect(mode(of: vault.note(name)) == 0o600)
    #expect(try Data(contentsOf: vault.note(name)) == Data("first".utf8))
    #expect(vault.names() == [name], "no fresh file is left behind")
}

/// Create-only: a name that is taken is never written over — the next one is
/// used, and the file that was there is untouched.
@Test func aTakenNameIsNeverOverwritten() throws {
    let vault = Vault()
    try FileManager.default.createDirectory(at: vault.notes, withIntermediateDirectories: false)
    try Data("the user's own".utf8).write(to: vault.note(candidates[0]))
    let name = try files.createNote(Data("glint".utf8), candidates: candidates, in: vault.root,
                                    cancellation: VaultCancellation())
    #expect(name == candidates[1])
    #expect(try Data(contentsOf: vault.note(candidates[0])) == Data("the user's own".utf8))
    #expect(try Data(contentsOf: vault.note(candidates[1])) == Data("glint".utf8))
}

@Test func whenEveryNameIsTakenNothingIsWritten() throws {
    let vault = Vault()
    try FileManager.default.createDirectory(at: vault.notes, withIntermediateDirectories: false)
    for name in candidates { try Data("x".utf8).write(to: vault.note(name)) }
    #expect(throws: VaultFileError.nameTaken) {
        try files.createNote(Data("glint".utf8), candidates: candidates, in: vault.root,
                             cancellation: VaultCancellation())
    }
    #expect(vault.names() == candidates.sorted(), "the fresh file went with the refusal")
}

/// A volume without `RENAME_EXCL`: `linkat` keeps create-only.
@Test func withoutExclusiveRenameALinkStillRefusesATakenName() throws {
    let vault = Vault()
    let noExclusiveRename = PosixVaultFileSystem(renameExclusive: { _, _, _ in ENOTSUP })
    try FileManager.default.createDirectory(at: vault.notes, withIntermediateDirectories: false)
    try Data("kept".utf8).write(to: vault.note(candidates[0]))
    let name = try noExclusiveRename.createNote(Data("glint".utf8), candidates: candidates, in: vault.root,
                                                cancellation: VaultCancellation())
    #expect(name == candidates[1])
    #expect(try Data(contentsOf: vault.note(candidates[0])) == Data("kept".utf8))
    #expect(vault.names() == candidates.prefix(2).sorted(), "the fresh name was unlinked after the link")
}

/// A `Glint` link synced in from elsewhere never redirects a write.
@Test func aGlintSymlinkIsRefusedAndItsTargetUntouched() throws {
    let vault = Vault()
    let elsewhere = Vault()
    try FileManager.default.createSymbolicLink(at: vault.notes, withDestinationURL: elsewhere.root)
    #expect(throws: VaultFileError.symlink) {
        try files.createNote(Data("glint".utf8), candidates: candidates, in: vault.root,
                             cancellation: VaultCancellation())
    }
    #expect(((try? FileManager.default.contentsOfDirectory(atPath: elsewhere.root.path)) ?? []).isEmpty)
    #expect(throws: VaultFileError.symlink) { try files.listNotes(in: vault.root, limit: 10) }
}

@Test func theChosenFolderMayNotBeALinkEither() throws {
    let vault = Vault()
    let link = vault.root.appendingPathComponent("link", isDirectory: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: vault.root)
    #expect(throws: VaultFileError.symlink) {
        try files.createNote(Data("glint".utf8), candidates: candidates, in: link, cancellation: VaultCancellation())
    }
}

/// The user's own `Glint` folder keeps its mode: Glint never chmods what it
/// did not make.
@Test func anExistingGlintFolderKeepsItsMode() throws {
    let vault = Vault()
    try FileManager.default.createDirectory(at: vault.notes, withIntermediateDirectories: false,
                                            attributes: [.posixPermissions: 0o755])
    #expect(try files.prepareNotesFolder(in: vault.root, create: true) == .existing)
    _ = try files.createNote(Data("glint".utf8), candidates: candidates, in: vault.root,
                             cancellation: VaultCancellation())
    #expect(mode(of: vault.notes) == 0o755)
}

@Test func preparingWithoutCreateMakesNothing() throws {
    let vault = Vault()
    #expect(try files.prepareNotesFolder(in: vault.root, create: false) == .missing)
    #expect(!FileManager.default.fileExists(atPath: vault.notes.path))
    #expect(try files.listNotes(in: vault.root, limit: 10).entries.isEmpty)
    #expect(try files.prepareNotesFolder(in: vault.root, create: true) == .created)
    #expect(mode(of: vault.notes) == 0o700)
}

@Test func aMissingChosenFolderIsNeverCreated() throws {
    let vault = Vault()
    let gone = vault.root.appendingPathComponent("not-there", isDirectory: true)
    #expect(throws: VaultFileError.folderMissing) {
        try files.createNote(Data("glint".utf8), candidates: candidates, in: gone, cancellation: VaultCancellation())
    }
    #expect(!FileManager.default.fileExists(atPath: gone.path))
}

/// One level, regular `.md` files, no hidden names, no links, no folders —
/// and a cap on how many.
@Test func theListingIsGlintsFolderOnlyAndFollowsNothing() throws {
    let vault = Vault()
    let outside = Vault()
    try FileManager.default.createDirectory(at: vault.notes.appendingPathComponent("Sub"), withIntermediateDirectories: true)
    try Data("a".utf8).write(to: vault.note("b.md"))
    try Data("a".utf8).write(to: vault.note("a.md"))
    try Data("a".utf8).write(to: vault.note("notes.txt"))
    try Data("a".utf8).write(to: vault.note(".hidden.md"))
    try Data("a".utf8).write(to: vault.notes.appendingPathComponent("Sub/deep.md"))
    try Data("secret".utf8).write(to: outside.root.appendingPathComponent("target.md"))
    try FileManager.default.createSymbolicLink(at: vault.note("link.md"),
                                               withDestinationURL: outside.root.appendingPathComponent("target.md"))
    #expect(mkfifo(vault.note("fifo.md").path, 0o600) == 0)
    let listing = try files.listNotes(in: vault.root, limit: 10)
    #expect(listing.entries.map(\.name) == ["a.md", "b.md"])
    #expect(!listing.truncated)
    let capped = try files.listNotes(in: vault.root, limit: 1)
    #expect(capped.entries.map(\.name) == ["a.md"] && capped.truncated)
}

@Test func aReadNeverFollowsALinkOrPassesItsCap() throws {
    let vault = Vault()
    let outside = Vault()
    try FileManager.default.createDirectory(at: vault.notes, withIntermediateDirectories: false)
    try Data(repeating: 0x61, count: 100).write(to: vault.note("big.md"))
    try Data("secret".utf8).write(to: outside.root.appendingPathComponent("t.md"))
    try FileManager.default.createSymbolicLink(at: vault.note("link.md"),
                                               withDestinationURL: outside.root.appendingPathComponent("t.md"))
    #expect(mkfifo(vault.note("fifo.md").path, 0o600) == 0)
    #expect(try files.readNote("big.md", in: vault.root, cap: 100).count == 100)
    #expect(throws: VaultFileError.tooLarge) { try files.readNote("big.md", in: vault.root, cap: 99) }
    #expect(throws: VaultFileError.symlink) { try files.readNote("link.md", in: vault.root, cap: 100) }
    #expect(throws: VaultFileError.notARegularFile) { try files.readNote("fifo.md", in: vault.root, cap: 100) }
    #expect(throws: VaultFileError.invalidName) { try files.readNote("../x.md", in: vault.root, cap: 100) }
    #expect(throws: VaultFileError.notFound) { try files.readNote("gone.md", in: vault.root, cap: 100) }
}

@Test func aNameThatIsNotOneComponentIsNeverWritten() throws {
    let vault = Vault()
    for bad in ["../escape.md", "sub/x.md", ".hidden.md", ""] {
        #expect(throws: VaultFileError.invalidName) {
            try files.createNote(Data("x".utf8), candidates: [bad], in: vault.root, cancellation: VaultCancellation())
        }
    }
    #expect(!FileManager.default.fileExists(atPath: vault.root.deletingLastPathComponent()
            .appendingPathComponent("escape.md").path))
}

/// Forget removes only the note it was asked to — read again first — and at
/// once: no Trash.
@Test func removingANoteChecksItFirst() throws {
    let vault = Vault()
    try FileManager.default.createDirectory(at: vault.notes, withIntermediateDirectories: false)
    try Data("mine".utf8).write(to: vault.note("a.md"))
    #expect(throws: VaultFileError.notTheNote) {
        try files.removeNote("a.md", in: vault.root, cap: 64, isTheNote: { _ in false },
                             cancellation: VaultCancellation())
    }
    #expect(vault.names() == ["a.md"])
    try files.removeNote("a.md", in: vault.root, cap: 64, isTheNote: { $0 == Data("mine".utf8) },
                         cancellation: VaultCancellation())
    #expect(vault.names().isEmpty)
    // Already gone is done.
    try files.removeNote("a.md", in: vault.root, cap: 64, isTheNote: { _ in true }, cancellation: VaultCancellation())
}

@Test func removingNeverFollowsALink() throws {
    let vault = Vault()
    let outside = Vault()
    try FileManager.default.createDirectory(at: vault.notes, withIntermediateDirectories: false)
    let target = outside.root.appendingPathComponent("t.md")
    try Data("theirs".utf8).write(to: target)
    try FileManager.default.createSymbolicLink(at: vault.note("link.md"), withDestinationURL: target)
    #expect(throws: VaultFileError.symlink) {
        try files.removeNote("link.md", in: vault.root, cap: 64, isTheNote: { _ in true },
                             cancellation: VaultCancellation())
    }
    #expect(FileManager.default.fileExists(atPath: target.path))
}

@Test func aCancelledWriteWritesNothing() throws {
    let vault = Vault()
    let cancellation = VaultCancellation()
    cancellation.cancel()
    #expect(throws: VaultFileError.cancelled) {
        try files.createNote(Data("x".utf8), candidates: candidates, in: vault.root, cancellation: cancellation)
    }
    #expect(vault.names().isEmpty)
}

/// What a write cut short left — its own fresh names only — is swept; a
/// user's hidden file of a similar shape is not.
@Test func onlyGlintsOwnFreshFilesAreSwept() throws {
    let vault = Vault()
    try FileManager.default.createDirectory(at: vault.notes, withIntermediateDirectories: false)
    let orphan = PosixVaultFileSystem.temporaryName()
    try Data("cut short".utf8).write(to: vault.note(orphan))
    try Data("theirs".utf8).write(to: vault.note(".glint-notmine.glint-tmp"))
    try Data("theirs".utf8).write(to: vault.note("note.md"))
    #expect(try files.removeOrphanedTemporaries(in: vault.root) == 1)
    #expect(vault.names() == [".glint-notmine.glint-tmp", "note.md"])
}

@Test func theFactsSayWhatTheFolderIs() throws {
    let vault = Vault()
    let facts = files.facts(of: vault.root)
    #expect(facts.exists && facts.isDirectory && !facts.isSymlink && facts.ownedByUser)
    #expect(facts.createsExclusively, "APFS has RENAME_EXCL")
    let link = vault.root.appendingPathComponent("link", isDirectory: true)
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: vault.root)
    #expect(files.facts(of: link).isSymlink)
    #expect(!files.facts(of: vault.root.appendingPathComponent("none")).exists)
}

/// The reading thread refuses to materialise a dataless file — and the
/// policy stays on that thread, not on the caller's.
@Test func theReadingThreadRefusesDownloads() async {
    let inside = await DatalessSafeThread.run { DatalessSafeThread.materialisationPolicy() }
    #expect(inside == IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
    #expect(DatalessSafeThread.materialisationPolicy() != IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
}
