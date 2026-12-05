//  PinnedConversationStore.swift — the one place a conversation reaches the
//  disk, and only when the user pinned it (PLAN §3.10, M5 lane C).
//
//  `~/Library/Application Support/Glint/pinned/<uuid>.json`, through
//  `OwnerOnlyFileSystem` and nothing else, as the owner decided on
//  2026-10-07: the folder 0700 and excluded from Time Machine, each file 0600,
//  FileVault the only encryption — no app encryption, no Keychain. The folder
//  is made on the first pin, never before, with an empty
//  `.metadata_never_index` inside, which is believed to keep Spotlight from
//  indexing it (INFERRED; the owner's pass checks it with `mdfind`).
//
//  **Forget is gone at once**: one unlink, never the Trash
//  (`ConversationsGrepTests`). A write that arrives after its conversation
//  was forgotten — a save handed over just before the Forget — finds the
//  tombstone the Forget left and writes nothing, so nothing brings the file
//  back. Each write is whole or absent (`writeAtomically`); one a crash cut
//  short leaves a hidden fresh file, which the store removes when it loads
//  and after each Forget (`removeOrphanedTemporaries`) — at points where none
//  of its own writes is in flight, since every write runs to its end inside
//  this actor before anything else does.
//
//  A file this Glint cannot read — another version, damaged, with no turn,
//  over the 4 MiB cap — is listed as unreadable and kept until the user forgets it. Glint
//  never writes one over the cap: a conversation that outgrows it keeps its
//  newest turns that fit (`ConversationCodec.encode(_:fittingIn:)`).

import Darwin
import Foundation

public actor PinnedConversationStore {
    /// The most of one file that is read: 4 MiB.
    public static let readCap = 4 * 1024 * 1024
    /// The empty file that asks Spotlight not to index the folder.
    public static let neverIndexMarker = ".metadata_never_index"
    public static let fileExtension = "json"

    /// What a load found.
    public struct Loaded: Sendable, Equatable {
        public var conversations: [Conversation]
        /// Files named for a conversation that could not be read.
        public var unreadable: [UUID]
    }

    public let folder: URL
    /// The most of one file that is read, and so the most that is written.
    public let cap: Int
    private let files: any OwnerOnlyFileSystem
    /// Conversations forgotten in this run: a write for one of them is a
    /// write that lost the race with its Forget, and is dropped.
    private var forgotten: Set<UUID> = []
    private var folderPrepared = false

    /// `~/Library/Application Support/Glint/pinned`, named once: the store's
    /// default, and what Settings › Privacy reveals.
    public static var defaultFolder: URL { SupportDirectory.subfolder("pinned") }

    public init(folder: URL = PinnedConversationStore.defaultFolder,
                fileSystem: any OwnerOnlyFileSystem = PosixOwnerOnlyFileSystem(),
                readCap: Int = PinnedConversationStore.readCap)
    {
        self.folder = folder
        files = fileSystem
        cap = readCap
    }

    /// The file a conversation is kept in.
    public nonisolated func file(for id: UUID) -> URL {
        folder.appendingPathComponent("\(id.uuidString).\(Self.fileExtension)", isDirectory: false)
    }

    /// Every pinned conversation. Creates nothing: with no folder there is
    /// nothing pinned. A folder that is a symlink, or not the user's, is
    /// refused (`OwnerOnlyFileError`).
    public func load() throws -> Loaded {
        guard try folderExists() else { return Loaded(conversations: [], unreadable: []) }
        try files.ensureDirectory(folder)
        try files.setExcludedFromBackup(folder)
        _ = try files.removeOrphanedTemporaries(in: folder)

        var loaded = Loaded(conversations: [], unreadable: [])
        for url in try files.listRegularFiles(in: folder, extension: Self.fileExtension) {
            let stem = url.deletingPathExtension().lastPathComponent
            guard let id = UUID(uuidString: stem), id.uuidString == stem, !forgotten.contains(id) else { continue }
            guard let data = try? files.readRegularFile(url, cap: cap),
                  var conversation = try? ConversationCodec.decode(data),
                  conversation.id == id, !conversation.turns.isEmpty
            else {
                loaded.unreadable.append(id)
                continue
            }
            conversation.isPinned = true
            loaded.conversations.append(conversation)
        }
        return loaded
    }

    /// Writes `conversation`'s file, owner-only — unless it was forgotten —
    /// and never over the cap `load` reads: past it, the newest turns that
    /// fit, and the number of oldest turns left out is returned. A newest
    /// turn too large for any file is refused (`.tooLarge`), and the file
    /// already there is kept.
    @discardableResult
    public func save(_ conversation: Conversation) throws -> Int {
        guard !forgotten.contains(conversation.id) else { return 0 }
        var pinned = conversation
        pinned.isPinned = true
        let fitted = try ConversationCodec.encode(pinned, fittingIn: cap)
        try prepareFolder()
        try files.writeAtomically(fitted.data, to: file(for: conversation.id))
        return fitted.droppedTurns
    }

    /// Forget: the file unlinked at once, a tombstone left so no write still
    /// on its way can bring it back, and whatever a cut-short write left in
    /// the folder removed.
    public func forget(_ id: UUID) throws {
        forgotten.insert(id)
        guard try folderExists() else { return }
        try files.removeNow(file(for: id))
        _ = try files.removeOrphanedTemporaries(in: folder)
    }

    // MARK: - The folder

    /// Made on the first pin: 0700, out of Time Machine, with the marker
    /// that keeps Spotlight out.
    private func prepareFolder() throws {
        guard !folderPrepared else { return }
        try files.ensureDirectory(folder)
        try files.setExcludedFromBackup(folder)
        try files.writeAtomically(Data(), to: folder.appendingPathComponent(Self.neverIndexMarker, isDirectory: false))
        folderPrepared = true
    }

    /// Whether anything is at the folder's path. A symlink there is
    /// something: `ensureDirectory` refuses it, and `forget` refuses to
    /// unlink through it.
    private func folderExists() throws -> Bool {
        var info = stat()
        guard lstat(folder.path, &info) == 0 else {
            let error = errno
            guard error == ENOENT else {
                throw OwnerOnlyFileError.system(path: folder.path, call: "lstat", errno: error)
            }
            return false
        }
        guard info.st_mode & S_IFMT != S_IFLNK else { throw OwnerOnlyFileError.symlink(path: folder.path) }
        guard info.st_mode & S_IFMT == S_IFDIR else { throw OwnerOnlyFileError.notADirectory(path: folder.path) }
        return true
    }
}
