//  PinnedConversationStoreTests.swift — a pinned conversation on a real file
//  system, in a fresh temporary folder per test, with synthetic text only
//  (M5 lane C). `~/.Trash` is never listed: "a forgotten file is not in the
//  Trash" is the owner's check.

import Darwin
import Foundation
import Testing
@testable import GlintCore

private typealias Fixture = ConversationFixture

/// A fresh folder under the temporary directory, removed when the test ends.
private final class Scratch {
    let root: URL

    init() {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-pinned-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    var pinned: URL { root.appendingPathComponent("pinned", isDirectory: true) }
}

/// The real file system, with every call written down first.
private final class RecordingFileSystem: OwnerOnlyFileSystem, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [String] = []
    private let real = PosixOwnerOnlyFileSystem()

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
        note("write \(file.lastPathComponent)")
        try real.writeAtomically(data, to: file)
    }

    func readRegularFile(_ file: URL, cap: Int) throws -> Data {
        note("read \(file.lastPathComponent)")
        return try real.readRegularFile(file, cap: cap)
    }

    func removeNow(_ file: URL) throws {
        note("unlink \(file.lastPathComponent)")
        try real.removeNow(file)
    }

    func removeOrphanedTemporaries(in directory: URL) throws -> Int {
        note("sweep")
        return try real.removeOrphanedTemporaries(in: directory)
    }

    func setExcludedFromBackup(_ item: URL) throws {
        note("exclude")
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

private func mode(of url: URL) -> mode_t {
    var info = stat()
    #expect(lstat(url.path, &info) == 0)
    return info.st_mode & 0o7777
}

private func exists(_ url: URL) -> Bool {
    var info = stat()
    return lstat(url.path, &info) == 0
}

/// The default folder is named once, as `VoiceStore`'s is, so Settings ›
/// Privacy reveals the folder the store writes to without building it again
/// (lane H's seam request 2): `<AppSupport>/Glint/pinned`, and the store's
/// own default.
@Test func theDefaultFolderIsGlintsPinnedFolder() async {
    #expect(PinnedConversationStore.defaultFolder
        == SupportDirectory.glint.appendingPathComponent("pinned", isDirectory: true))
    #expect(await PinnedConversationStore().folder == PinnedConversationStore.defaultFolder)
}

@Test func thePinnedFolderIs0700AndItsFiles0600AfterCreateAndReplace() async throws {
    let scratch = Scratch()
    let store = PinnedConversationStore(folder: scratch.pinned)
    var conversation = Fixture.conversation()
    try await store.save(conversation)
    let file = store.file(for: conversation.id)
    #expect(mode(of: scratch.pinned) == 0o700)
    #expect(mode(of: file) == 0o600)

    conversation.turns.append(Fixture.turn(asked: "Warmer"))
    try await store.save(conversation)
    #expect(mode(of: scratch.pinned) == 0o700)
    #expect(mode(of: file) == 0o600)
    let loaded = try await store.load()
    #expect(loaded.conversations.first?.turns.count == 2)
    #expect(loaded.conversations.first?.isPinned == true)
}

/// The folder appears on the first pin, never before: a load creates
/// nothing.
@Test func loadingWithNothingPinnedCreatesNothing() async throws {
    let scratch = Scratch()
    let store = PinnedConversationStore(folder: scratch.pinned)
    #expect(try await store.load() == PinnedConversationStore.Loaded(conversations: [], unreadable: []))
    try await store.forget(UUID())
    #expect(!exists(scratch.pinned))
}

@Test func aSymlinkedPinnedFolderIsRefused() async throws {
    let scratch = Scratch()
    let elsewhere = scratch.root.appendingPathComponent("elsewhere", isDirectory: true)
    try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: false)
    try FileManager.default.createSymbolicLink(at: scratch.pinned, withDestinationURL: elsewhere)
    let store = PinnedConversationStore(folder: scratch.pinned)
    let conversation = Fixture.conversation()
    // A file where the link points, named as Forget would name it.
    let target = elsewhere.appendingPathComponent("\(conversation.id.uuidString).json")
    #expect(FileManager.default.createFile(atPath: target.path, contents: Data("not Glint's".utf8)))

    await #expect(throws: OwnerOnlyFileError.self) { try await store.save(conversation) }
    await #expect(throws: OwnerOnlyFileError.self) { try await store.load() }
    await #expect(throws: OwnerOnlyFileError.self) { try await store.forget(conversation.id) }
    #expect(try FileManager.default.contentsOfDirectory(atPath: elsewhere.path) == [target.lastPathComponent],
            "nothing written through the link, and nothing unlinked through it")
}

@Test func forgetLeavesNoFile() async throws {
    let scratch = Scratch()
    let files = RecordingFileSystem()
    let store = PinnedConversationStore(folder: scratch.pinned, fileSystem: files)
    let conversation = Fixture.conversation()
    try await store.save(conversation)
    let file = store.file(for: conversation.id)
    #expect(exists(file))

    try await store.forget(conversation.id)
    #expect(!exists(file))
    #expect(files.calls.suffix(2) == ["unlink \(file.lastPathComponent)", "sweep"],
            "one unlink, then what a cut-short write left")
    #expect(try await store.load().conversations.isEmpty)
}

/// The race Forget must win: a save handed over before the Forget, which
/// reaches the store after it. The tombstone drops it.
@Test func forgetRacingWriteLeavesNoFile() async throws {
    let scratch = Scratch()
    let store = PinnedConversationStore(folder: scratch.pinned)
    var conversation = Fixture.conversation()
    try await store.save(conversation)

    // The ConversationBook's order: a turn finished (save queued), then
    // Forget at once — and the actor takes the Forget first.
    conversation.turns.append(Fixture.turn(asked: "late"))
    let late = conversation
    try await store.forget(conversation.id)
    try await store.save(late)

    #expect(!exists(store.file(for: conversation.id)))
    #expect(try await store.load().conversations.isEmpty)
}

@Test func theFolderIsOutOfBackupsAndOutOfSpotlight() async throws {
    let scratch = Scratch()
    let store = PinnedConversationStore(folder: scratch.pinned)
    try await store.save(Fixture.conversation())
    #expect(try PosixOwnerOnlyFileSystem().isExcludedFromBackup(scratch.pinned))
    let marker = scratch.pinned.appendingPathComponent(PinnedConversationStore.neverIndexMarker)
    #expect(exists(marker))
    #expect(try Data(contentsOf: marker).isEmpty)
    #expect(mode(of: marker) == 0o600)
}

/// Another version's file — or a damaged one — is listed for Forget and
/// never removed on its own.
@Test func anUnknownVersionIsUnreadableAndKept() async throws {
    let scratch = Scratch()
    let store = PinnedConversationStore(folder: scratch.pinned)
    let good = Fixture.conversation()
    try await store.save(good)

    let newer = UUID()
    let encoded = try ConversationCodec.encode(Fixture.conversation(id: newer))
    let text = try #require(String(data: encoded, encoding: .utf8))
        .replacingOccurrences(of: #""version":1"#, with: #""version":2"#)
    try PosixOwnerOnlyFileSystem().writeAtomically(Data(text.utf8), to: store.file(for: newer))

    let damaged = UUID()
    try PosixOwnerOnlyFileSystem().writeAtomically(Data("{".utf8), to: store.file(for: damaged))

    // A file whose name and content disagree is not the conversation it
    // names.
    let misnamed = UUID()
    try PosixOwnerOnlyFileSystem().writeAtomically(ConversationCodec.encode(Fixture.conversation()),
                                                    to: store.file(for: misnamed))

    // Not a conversation's name at all: not Glint's, left alone.
    try PosixOwnerOnlyFileSystem().writeAtomically(Data("x".utf8),
                                                    to: scratch.pinned.appendingPathComponent("notes.json"))

    let loaded = try await store.load()
    #expect(loaded.conversations.map(\.id) == [good.id])
    #expect(Set(loaded.unreadable) == [newer, damaged, misnamed])
    for id in [newer, damaged, misnamed] {
        #expect(exists(store.file(for: id)), "kept until the user forgets it")
    }
    try await store.forget(newer)
    #expect(!exists(store.file(for: newer)))
}

/// A file with no turn — Glint never writes one — would be a row that opens
/// nothing: it is listed as unreadable, for Forget.
@Test func aFileWithNoTurnsIsUnreadable() async throws {
    let scratch = Scratch()
    let store = PinnedConversationStore(folder: scratch.pinned)
    try await store.save(Fixture.conversation())
    let empty = Fixture.conversation(turns: [])
    try PosixOwnerOnlyFileSystem().writeAtomically(ConversationCodec.encode(empty), to: store.file(for: empty.id))
    let loaded = try await store.load()
    #expect(loaded.unreadable == [empty.id])
    #expect(loaded.conversations.count == 1)
}

/// A file over the cap — Glint never writes one (below) — is listed, not
/// read.
@Test func aFileOverTheCapIsUnreadable() async throws {
    let scratch = Scratch()
    let store = PinnedConversationStore(folder: scratch.pinned)
    try await store.save(Fixture.conversation())
    let big = Fixture.conversation(turns: [
        Fixture.turn(answer: String(repeating: "a", count: PinnedConversationStore.readCap)),
    ])
    try PosixOwnerOnlyFileSystem().writeAtomically(ConversationCodec.encode(big), to: store.file(for: big.id))
    #expect(try await store.load().unreadable == [big.id])
}

/// The review's case (2026-10-08, finding 2): a pinned conversation that
/// grew past the read cap was written whole, then listed at the next launch
/// as one Glint cannot read — offered Forget only. Every file the store
/// writes it reads back: past the cap, the newest turns that fit are kept
/// and the oldest leave the file.
@Test func everyFileTheStoreWritesItReadsBack() async throws {
    let scratch = Scratch()
    let store = PinnedConversationStore(folder: scratch.pinned)
    // About 5.4 MB of turns, at the real cap.
    let turns = (0 ..< 6).map { index in
        Fixture.turn(asked: "Turn \(index)", answer: String(repeating: "\(index)", count: 900_000),
                     at: Fixture.t0 + Double(index))
    }
    let conversation = Fixture.conversation(turns: turns)
    #expect(try ConversationCodec.encode(conversation).count > PinnedConversationStore.readCap)

    try await store.save(conversation)
    let size = try Data(contentsOf: store.file(for: conversation.id)).count
    #expect(size <= PinnedConversationStore.readCap)
    let loaded = try await store.load()
    #expect(loaded.unreadable.isEmpty)
    let kept = try #require(loaded.conversations.first)
    #expect(kept.turns == Array(turns.suffix(kept.turns.count)), "the newest turns, as they were")
    #expect(kept.turns.count == 4, "as many as fit")
}

/// Only the oldest go, and no more than must.
@Test func aConversationOverTheCapKeepsItsNewestTurnsThatFit() async throws {
    let scratch = Scratch()
    let cap = 8 * 1_024
    let store = PinnedConversationStore(folder: scratch.pinned, readCap: cap)
    let turns = (0 ..< 20).map { index in
        Fixture.turn(asked: "Turn \(index)", answer: String(repeating: "x", count: 700), at: Fixture.t0 + Double(index))
    }
    let conversation = Fixture.conversation(turns: turns)
    #expect(try ConversationCodec.encode(conversation).count > cap)

    try await store.save(conversation)
    let kept = try #require(try await store.load().conversations.first)
    #expect(!kept.turns.isEmpty)
    #expect(kept.turns == Array(turns.suffix(kept.turns.count)))
    #expect(kept.title == conversation.title)
    var oneMore = conversation
    oneMore.turns = Array(turns.suffix(kept.turns.count + 1))
    #expect(try ConversationCodec.encode(oneMore).count > cap, "one turn more would not have fitted")
}

/// A newest turn too large for any file is not written, and the file
/// already there — the conversation as it last fitted — is kept.
@Test func aTurnOverTheCapAloneIsRefusedAndTheFileKept() async throws {
    let scratch = Scratch()
    let cap = 8 * 1_024
    let store = PinnedConversationStore(folder: scratch.pinned, readCap: cap)
    var conversation = Fixture.conversation()
    try await store.save(conversation)

    conversation.turns.append(Fixture.turn(asked: "Huge", answer: String(repeating: "y", count: cap)))
    await #expect(throws: ConversationCodec.Failure.tooLarge) { try await store.save(conversation) }
    let kept = try #require(try await store.load().conversations.first)
    #expect(kept.turns.count == 1)
    #expect(kept.turns.first?.asked == "Shorter")
}

/// A write a crash cut short left its fresh file; the store removes it when
/// it loads.
@Test func loadingSweepsWhatACutShortWriteLeft() async throws {
    let scratch = Scratch()
    let files = RecordingFileSystem()
    let store = PinnedConversationStore(folder: scratch.pinned, fileSystem: files)
    let conversation = Fixture.conversation()
    try await store.save(conversation)
    let leftover = scratch.pinned
        .appendingPathComponent(".\(conversation.id.uuidString).json.\(UUID().uuidString).glint-tmp")
    #expect(FileManager.default.createFile(atPath: leftover.path, contents: Data("whole conversation".utf8)))

    let loaded = try await store.load()
    #expect(loaded.conversations.map(\.id) == [conversation.id])
    #expect(!exists(leftover))
    #expect(files.calls.contains("sweep"))
}

/// The file holds what replay needs of a screenshot — its size and app —
/// and never a byte of the image.
@Test func pinnedFileNeverHoldsImageBytes() async throws {
    let scratch = Scratch()
    let store = PinnedConversationStore(folder: scratch.pinned)
    let image = TurnFixture.image(app: "FL Studio", width: 1_280, height: 800)
    let inputs = TurnInputs(mode: .ask, selection: TurnFixture.selection(""), context: TurnFixture.mail,
                            typedPrompt: "What is this?", images: [image])
    let turn = ConversationTurn.sent(inputs, isFollowUp: false, engine: .claude, model: "sonnet",
                                     answer: "A mixer.", outcome: .complete, at: Fixture.t0)
    let conversation = Fixture.conversation(turns: [turn])
    try await store.save(conversation)

    let bytes = try Data(contentsOf: store.file(for: conversation.id))
    let text = try #require(String(data: bytes, encoding: .utf8))
    #expect(bytes.range(of: image.data) == nil, "the image's own bytes")
    #expect(!text.contains(image.base64))
    #expect(!text.contains("data:image"))
    #expect(!text.contains("iVBORw0KGgo"))
    #expect(text.contains(#""pixelWidth":1280"#))
    #expect(try await store.load().conversations.first?.turns.first?.screenshots
        == [ScreenshotPlaceholder(pixelWidth: 1_280, pixelHeight: 800, appName: "FL Studio")])
}
