//  VaultFileSystem.swift — the one way a memory reaches, or leaves, the
//  user's folder (M9 lane M, PLAN §3.10; THREAT-MODEL T35).
//
//  The folder is the user's — an Obsidian vault, say, synced by iCloud,
//  Dropbox, Obsidian Sync or Git — not Glint's. So this is **not**
//  `OwnerOnlyFileSystem`, whose defaults (rename over an existing file, reset
//  a folder's mode, create missing parents) are the right ones for Glint's own
//  `<AppSupport>/Glint` and the wrong ones here. What it does, and nothing
//  else:
//
//  * **Everything relative to a `Glint/` descriptor, never by path.** The
//    chosen folder is opened `O_DIRECTORY | O_NOFOLLOW`, `Glint/` inside it
//    with `openat` the same way, and every note is created, read and removed
//    with `openat`, `renameatx_np` and `unlinkat` on that descriptor — so a
//    `Glint` symlink synced in from another Mac cannot redirect a write, and
//    a name is only ever one component inside `Glint/`.
//  * **Create-only.** A note is written whole to a fresh hidden name
//    (`.glint-<UUID>.glint-tmp`, which names nothing of the note — a sync
//    client may see it for the milliseconds it exists), synced, and renamed
//    into place with `RENAME_EXCL`, which fails with `EEXIST` rather than
//    replace anything; the next name (` 2`, ` 3`, …) is tried then. On a
//    volume without `RENAME_EXCL`, `linkat` does the same job (it too
//    refuses an existing name), and a volume with neither is refused when
//    the folder is chosen (`MemoryFolderRules`). Nothing ever overwrites,
//    edits or moves a file that is there.
//  * **Never chmod what Glint did not make.** `Glint/` is created 0700 when
//    it is missing; one that exists — the user's own folder of that name —
//    keeps its mode, and only Glint's notes in it (the ledger, `MemoryStore`)
//    are used. Notes are 0600. Neither stops Obsidian or a sync client, which
//    run as the same user (T17's reasoning); they keep other users out.
//  * **Never a download.** A file iCloud has evicted is a dataless
//    placeholder (`SF_DATALESS`); reading one makes the file provider fetch
//    it. So the listing and every read check `fstatat`'s flags first and skip
//    a placeholder — `Glint/` itself included — and the reading thread
//    refuses materialisation outright (`DatalessSafeThread`), so a file that
//    goes dataless between the check and the read fails rather than
//    downloads. Reads are not coordinated: a coordinated read waits for the
//    download it would cause.
//  * **Writes are coordinated** (`NSFileCoordinator`), which lets iCloud's
//    file provider see them coming, and cancellable (`VaultCancellation`).
//    Obsidian does not coordinate (LIKELY), so nothing relies on it against
//    Obsidian.
//  * **Read never follows a link, never recurses, never reads past a cap.**
//    Only `Glint/*.md`, regular files, opened `O_NOFOLLOW | O_NONBLOCK` (a
//    FIFO opens at once and `fstat` refuses it).
//
//  Errors carry no path and no name: a note's name is its title, which is
//  content (`MemoryLogGrepTests`).

import Darwin
import Foundation

/// Why a vault operation was refused or failed. Never a path or a name.
public enum VaultFileError: Error, Sendable, Equatable {
    /// The chosen folder is not there.
    case folderMissing
    case notAFolder
    /// The chosen folder, `Glint/` or a note is a symbolic link.
    case symlink
    /// `Glint/` belongs to another user.
    case notOwned
    /// The volume is read-only (`EROFS`).
    case readOnly
    /// `EACCES` or `EPERM`: macOS, or the folder's own permissions, said no.
    case permissionDenied
    /// `ENOSPC` or `EDQUOT`.
    case noSpace
    /// Every name `MemoryFileName.candidates` offered is taken.
    case nameTaken
    /// An iCloud placeholder: not read, so not downloaded.
    case notDownloaded
    case tooLarge
    /// A FIFO, a device, a socket or a folder where a note was expected.
    case notARegularFile
    case notFound
    /// Forget found a different note under the name: nothing was removed.
    case notTheNote
    /// A name that is not one plain component (never made by Glint).
    case invalidName
    case cancelled
    case system(call: String, errno: Int32)
}

/// One `Glint/*.md` entry, as the listing found it — from `fstatat`, nothing
/// read.
public struct VaultEntry: Sendable, Equatable {
    public let name: String
    public let size: Int
    public let modified: Date
    /// An iCloud placeholder (`SF_DATALESS`): listed, never read.
    public let isDataless: Bool

    public init(name: String, size: Int, modified: Date, isDataless: Bool) {
        self.name = name
        self.size = size
        self.modified = modified
        self.isDataless = isDataless
    }
}

/// What `prepareNotesFolder` found or did.
public enum NotesFolderState: Sendable, Equatable {
    /// Glint made it, 0700, just now.
    case created
    /// It was there: Glint's from before, or the user's own of that name.
    case existing
    /// Not there, and not to be made (`create: false`).
    case missing
    /// `Glint/` itself is an iCloud placeholder: nothing in it is read.
    case notDownloaded
}

/// What the chosen folder is, as `MemoryFolderRules` needs it.
public struct MemoryFolderFacts: Sendable, Equatable {
    public var exists: Bool
    public var isSymlink: Bool
    public var isDirectory: Bool
    public var ownedByUser: Bool
    /// The volume can create a name without replacing one: `RENAME_EXCL`, or
    /// hard links for `linkat`.
    public var createsExclusively: Bool
    /// iCloud says the folder is in a ubiquity container.
    public var isUbiquitous: Bool
    /// The folder's real path, links resolved — what the "inside Glint's own
    /// folders" refusal compares.
    public var resolvedPath: String

    public init(exists: Bool, isSymlink: Bool, isDirectory: Bool, ownedByUser: Bool, createsExclusively: Bool,
                isUbiquitous: Bool, resolvedPath: String)
    {
        self.exists = exists
        self.isSymlink = isSymlink
        self.isDirectory = isDirectory
        self.ownedByUser = ownedByUser
        self.createsExclusively = createsExclusively
        self.isUbiquitous = isUbiquitous
        self.resolvedPath = resolvedPath
    }
}

/// A write or a Forget the user can still cancel — the popover closing under
/// it. Thread-safe: cancelled from the main actor while the work runs on
/// another thread.
public final class VaultCancellation: @unchecked Sendable {
    private let lock = NSLock()
    private var cancelled = false
    private var coordinator: NSFileCoordinator?

    public init() {}

    public var isCancelled: Bool { lock.withLock { cancelled } }

    /// Stops what has not happened yet: a coordinated write waiting for its
    /// turn is cancelled, and nothing after it starts. A rename already made
    /// stays made — the note is then written, and the caller is told so.
    public func cancel() {
        let waiting: NSFileCoordinator? = lock.withLock {
            cancelled = true
            return coordinator
        }
        waiting?.cancel()
    }

    func track(_ coordinator: NSFileCoordinator?) {
        lock.withLock { self.coordinator = coordinator }
    }
}

/// The user's folder, through `Glint/` (file header). A protocol so the
/// store's tests can fail what it does; production uses
/// `PosixVaultFileSystem`.
public protocol VaultFileSystem: Sendable {
    /// What the chosen folder is. Never creates or changes anything.
    func facts(of folder: URL) -> MemoryFolderFacts

    /// `Glint/` inside `folder`: checked, and created 0700 when missing and
    /// `create` — never chmodded when it exists, never with a missing parent.
    func prepareNotesFolder(in folder: URL, create: Bool) throws -> NotesFolderState

    /// `Glint/*.md`, regular files only, no hidden name, sorted by name, at
    /// most `limit` (and whether there were more). Nothing is read.
    func listNotes(in folder: URL, limit: Int) throws -> (entries: [VaultEntry], truncated: Bool)

    /// The bytes of `Glint/<name>`: a regular file, not a placeholder, at
    /// most `cap` bytes (`.tooLarge` otherwise).
    func readNote(_ name: String, in folder: URL, cap: Int) throws -> Data

    /// Writes `data` as a new note under the first of `candidates` that is
    /// free, and returns that name. Create-only (file header).
    func createNote(_ data: Data, candidates: [String], in folder: URL, cancellation: VaultCancellation) throws
        -> String

    /// Unlinks `Glint/<name>` at once — never to the Trash — if the note
    /// there is the one `isTheNote` recognises from its bytes; `.notTheNote`
    /// otherwise, and nothing is removed. A placeholder is not read, so it
    /// is `.notDownloaded` and stays. Already gone counts as done.
    func removeNote(_ name: String, in folder: URL, cap: Int, isTheNote: @Sendable (Data) -> Bool,
                    cancellation: VaultCancellation) throws

    /// Unlinks the fresh files a write cut short left in `Glint/` — its own
    /// `.glint-<UUID>.glint-tmp` names, regular files only — and returns how
    /// many. Called before a write and after a Forget, when no write is in
    /// flight.
    func removeOrphanedTemporaries(in folder: URL) throws -> Int
}

public struct PosixVaultFileSystem: VaultFileSystem {
    /// The folder Glint makes inside the chosen one (the owner, 2026-10-23).
    public static let notesFolderName = "Glint"

    /// The two calls that change the vault, as seams so a test sees what was
    /// actually called — and so the fallback for a volume without
    /// `RENAME_EXCL` can be run on one that has it.
    let renameExclusive: @Sendable (_ directory: Int32, _ from: String, _ to: String) -> Int32
    let unlinkAt: @Sendable (_ directory: Int32, _ name: String) -> Int32
    /// Whether writes and removals go through `NSFileCoordinator`.
    let coordinates: Bool

    public init() {
        renameExclusive = Self.systemRenameExclusive
        unlinkAt = Self.systemUnlinkAt
        coordinates = true
    }

    init(renameExclusive: @escaping @Sendable (Int32, String, String) -> Int32 = Self.systemRenameExclusive,
         unlinkAt: @escaping @Sendable (Int32, String) -> Int32 = Self.systemUnlinkAt,
         coordinates: Bool = true)
    {
        self.renameExclusive = renameExclusive
        self.unlinkAt = unlinkAt
        self.coordinates = coordinates
    }

    /// `renameatx_np(…, RENAME_EXCL)`: 0, or the `errno`.
    static let systemRenameExclusive: @Sendable (Int32, String, String) -> Int32 = { directory, from, to in
        renameatx_np(directory, from, directory, to, UInt32(RENAME_EXCL)) == 0 ? 0 : errno
    }

    /// `unlinkat(…, 0)`: 0, or the `errno`.
    static let systemUnlinkAt: @Sendable (Int32, String) -> Int32 = { directory, name in
        Darwin.unlinkat(directory, name, 0) == 0 ? 0 : errno
    }

    private static let folderMode: mode_t = 0o700
    private static let fileMode: mode_t = 0o600
    static let temporaryPrefix = ".glint-"
    static let temporarySuffix = ".glint-tmp"

    /// A write's fresh name: hidden, content-free, recognisable.
    static func temporaryName() -> String {
        temporaryPrefix + UUID().uuidString + temporarySuffix
    }

    static func isTemporaryName(_ name: String) -> Bool {
        guard name.hasPrefix(temporaryPrefix), name.hasSuffix(temporarySuffix) else { return false }
        let middle = name.dropFirst(temporaryPrefix.count).dropLast(temporarySuffix.count)
        return UUID(uuidString: String(middle)) != nil
    }

    /// One plain component Glint would write: not empty, not hidden, no
    /// separator and no NUL.
    static func isPlainName(_ name: String) -> Bool {
        !name.isEmpty && !name.hasPrefix(".") && !name.contains("/") && !name.contains("\u{0}")
            && name.utf8.count <= 255
    }

    // MARK: Facts

    public func facts(of folder: URL) -> MemoryFolderFacts {
        let path = folder.path
        var link = stat()
        guard lstat(path, &link) == 0 else {
            return MemoryFolderFacts(exists: false, isSymlink: false, isDirectory: false, ownedByUser: false,
                                     createsExclusively: false, isUbiquitous: false, resolvedPath: path)
        }
        let isSymlink = link.st_mode & S_IFMT == S_IFLNK
        let isDirectory = link.st_mode & S_IFMT == S_IFDIR
        let resolved = folder.resolvingSymlinksInPath().standardizedFileURL.path
        var fresh = folder
        fresh.removeAllCachedResourceValues()
        let ubiquitous = (try? fresh.resourceValues(forKeys: [.isUbiquitousItemKey]))?.isUbiquitousItem ?? false
        return MemoryFolderFacts(
            exists: true, isSymlink: isSymlink, isDirectory: isDirectory, ownedByUser: link.st_uid == getuid(),
            createsExclusively: isDirectory && Self.createsExclusively(path), isUbiquitous: ubiquitous,
            resolvedPath: resolved
        )
    }

    /// Whether the volume `path` is on offers `RENAME_EXCL` or hard links.
    static func createsExclusively(_ path: String) -> Bool {
        var attributes = attrlist()
        attributes.bitmapcount = u_short(ATTR_BIT_MAP_COUNT)
        attributes.volattr = attrgroup_t(ATTR_VOL_INFO) | attrgroup_t(ATTR_VOL_CAPABILITIES)
        struct Reply {
            var length: UInt32 = 0
            var capabilities = vol_capabilities_attr_t()
        }
        var reply = Reply()
        guard getattrlist(path, &attributes, &reply, MemoryLayout<Reply>.size, 0) == 0 else { return false }
        let interfaces = reply.capabilities.capabilities.1 & reply.capabilities.valid.1
        let format = reply.capabilities.capabilities.0 & reply.capabilities.valid.0
        return interfaces & UInt32(VOL_CAP_INT_RENAME_EXCL) != 0 || format & UInt32(VOL_CAP_FMT_HARDLINKS) != 0
    }

    // MARK: The folders

    /// The chosen folder's descriptor: a real folder, never a link.
    private func openChosen(_ folder: URL) throws -> Int32 {
        let descriptor = open(folder.path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else {
            let error = errno
            switch error {
            case ENOENT: throw VaultFileError.folderMissing
            case ELOOP: throw VaultFileError.symlink
            case ENOTDIR:
                // `O_NOFOLLOW` with `O_DIRECTORY` reports a link as ENOTDIR.
                var link = stat()
                if lstat(folder.path, &link) == 0, link.st_mode & S_IFMT == S_IFLNK { throw VaultFileError.symlink }
                throw VaultFileError.notAFolder
            default: throw Self.mapped(error, call: "open")
            }
        }
        return descriptor
    }

    /// `Glint/`'s descriptor inside `chosen`, or nil when it is missing and
    /// `create` is false. A placeholder is `.notDownloaded`.
    private func openNotes(in chosen: Int32, create: Bool) throws -> (descriptor: Int32, created: Bool)? {
        var created = false
        var entry = stat()
        if fstatat(chosen, Self.notesFolderName, &entry, AT_SYMLINK_NOFOLLOW) != 0 {
            let error = errno
            guard error == ENOENT else { throw Self.mapped(error, call: "fstatat") }
            guard create else { return nil }
            if mkdirat(chosen, Self.notesFolderName, Self.folderMode) != 0 {
                let error = errno
                guard error == EEXIST else { throw Self.mapped(error, call: "mkdirat") }
            } else {
                created = true
            }
        } else {
            switch entry.st_mode & S_IFMT {
            case S_IFLNK: throw VaultFileError.symlink
            case S_IFDIR: break
            default: throw VaultFileError.notAFolder
            }
            if entry.st_flags & UInt32(SF_DATALESS) != 0 { throw VaultFileError.notDownloaded }
        }
        let descriptor = openat(chosen, Self.notesFolderName, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else {
            let error = errno
            if error == ELOOP || error == ENOTDIR {
                var link = stat()
                if fstatat(chosen, Self.notesFolderName, &link, AT_SYMLINK_NOFOLLOW) == 0,
                   link.st_mode & S_IFMT == S_IFLNK
                {
                    throw VaultFileError.symlink
                }
                throw VaultFileError.notAFolder
            }
            throw Self.mapped(error, call: "openat")
        }
        // Checked through the descriptor: what is checked is what is used.
        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            let error = errno
            close(descriptor)
            throw Self.mapped(error, call: "fstat")
        }
        guard info.st_mode & S_IFMT == S_IFDIR else {
            close(descriptor)
            throw VaultFileError.notAFolder
        }
        guard info.st_uid == getuid() else {
            close(descriptor)
            throw VaultFileError.notOwned
        }
        // Only a folder Glint made just now is set to 0700 — through its
        // descriptor, whatever the umask made of `mkdirat`'s mode.
        if created, info.st_mode & 0o7777 != Self.folderMode, fchmod(descriptor, Self.folderMode) != 0 {
            let error = errno
            close(descriptor)
            throw Self.mapped(error, call: "fchmod")
        }
        return (descriptor, created)
    }

    /// Runs `body` with `Glint/`'s descriptor, closing both descriptors
    /// after. Nil-returning when `Glint/` is missing and not to be made.
    private func withNotes<T>(in folder: URL, create: Bool, _ body: (Int32, Bool) throws -> T) throws -> T? {
        let chosen = try openChosen(folder)
        defer { close(chosen) }
        guard let notes = try openNotes(in: chosen, create: create) else { return nil }
        defer { close(notes.descriptor) }
        return try body(notes.descriptor, notes.created)
    }

    public func prepareNotesFolder(in folder: URL, create: Bool) throws -> NotesFolderState {
        do {
            guard let created = try withNotes(in: folder, create: create, { _, created in created }) else {
                return .missing
            }
            return created ? .created : .existing
        } catch VaultFileError.notDownloaded {
            return .notDownloaded
        }
    }

    // MARK: Listing and reading

    public func listNotes(in folder: URL, limit: Int) throws -> (entries: [VaultEntry], truncated: Bool) {
        let listed = try withNotes(in: folder, create: false) { notes, _ -> ([VaultEntry], Bool) in
            let names = try Self.names(in: notes)
            var entries: [VaultEntry] = []
            var truncated = false
            for name in names.sorted() where !name.hasPrefix(".") && name.hasSuffix(".md") {
                var info = stat()
                guard fstatat(notes, name, &info, AT_SYMLINK_NOFOLLOW) == 0,
                      info.st_mode & S_IFMT == S_IFREG
                else { continue }
                guard entries.count < limit else {
                    truncated = true
                    break
                }
                let modified = Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec)
                    + TimeInterval(info.st_mtimespec.tv_nsec) / 1_000_000_000)
                entries.append(VaultEntry(name: name, size: Int(info.st_size), modified: modified,
                                          isDataless: info.st_flags & UInt32(SF_DATALESS) != 0))
            }
            return (entries, truncated)
        }
        return listed ?? ([], false)
    }

    /// Every name in the folder `descriptor` is open on, one level, read
    /// through a duplicate so the caller's descriptor stays its own.
    private static func names(in descriptor: Int32) throws -> [String] {
        let copy = dup(descriptor)
        guard copy >= 0 else { throw mapped(errno, call: "dup") }
        guard let directory = fdopendir(copy) else {
            let error = errno
            close(copy)
            throw mapped(error, call: "fdopendir")
        }
        defer { closedir(directory) }
        var names: [String] = []
        while let entry = readdir(directory) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) { pointer in
                pointer.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) {
                    String(cString: $0)
                }
            }
            guard name != ".", name != ".." else { continue }
            names.append(name)
        }
        return names
    }

    public func readNote(_ name: String, in folder: URL, cap: Int) throws -> Data {
        guard Self.isPlainName(name) else { throw VaultFileError.invalidName }
        guard let data = try withNotes(in: folder, create: false, { notes, _ in
            try Self.read(name, in: notes, cap: cap)
        }) else { throw VaultFileError.notFound }
        return data
    }

    private static func read(_ name: String, in notes: Int32, cap: Int) throws -> Data {
        var entry = stat()
        guard fstatat(notes, name, &entry, AT_SYMLINK_NOFOLLOW) == 0 else {
            let error = errno
            throw error == ENOENT ? VaultFileError.notFound : mapped(error, call: "fstatat")
        }
        switch entry.st_mode & S_IFMT {
        case S_IFLNK: throw VaultFileError.symlink
        case S_IFREG: break
        default: throw VaultFileError.notARegularFile
        }
        // Before it is opened, and again after: a placeholder is never read.
        if entry.st_flags & UInt32(SF_DATALESS) != 0 { throw VaultFileError.notDownloaded }
        let descriptor = openat(notes, name, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            let error = errno
            switch error {
            case ELOOP: throw VaultFileError.symlink
            case ENOENT: throw VaultFileError.notFound
            default: throw mapped(error, call: "openat")
            }
        }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else { throw mapped(errno, call: "fstat") }
        guard info.st_mode & S_IFMT == S_IFREG else { throw VaultFileError.notARegularFile }
        if info.st_flags & UInt32(SF_DATALESS) != 0 { throw VaultFileError.notDownloaded }
        guard Int(info.st_size) <= cap else { throw VaultFileError.tooLarge }

        let limit = max(0, cap) + 1
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while data.count < limit {
            let wanted = min(chunk.count, limit - data.count)
            let count = chunk.withUnsafeMutableBytes { Darwin.read(descriptor, $0.baseAddress, wanted) }
            if count < 0 {
                if errno == EINTR { continue }
                // With materialisation refused on this thread, a file that
                // went dataless after the check fails here, and is not
                // fetched (`DatalessSafeThread`).
                throw mapped(errno, call: "read")
            }
            if count == 0 { break }
            data.append(contentsOf: chunk[0 ..< count])
        }
        if data.count > cap { throw VaultFileError.tooLarge }
        return data
    }

    // MARK: Writing

    public func createNote(_ data: Data, candidates: [String], in folder: URL,
                           cancellation: VaultCancellation) throws -> String
    {
        guard !candidates.isEmpty, candidates.allSatisfy(Self.isPlainName) else {
            throw VaultFileError.invalidName
        }
        // Before `Glint/` is made: a write cancelled first leaves no trace.
        if cancellation.isCancelled { throw VaultFileError.cancelled }
        guard let name = try withNotes(in: folder, create: true, { notes, _ in
            try write(data, candidates: candidates, notes: notes, folder: folder, cancellation: cancellation)
        }) else { throw VaultFileError.folderMissing }
        return name
    }

    private func write(_ data: Data, candidates: [String], notes: Int32, folder: URL,
                       cancellation: VaultCancellation) throws -> String
    {
        if cancellation.isCancelled { throw VaultFileError.cancelled }
        let fresh = Self.temporaryName()
        let descriptor = openat(notes, fresh, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, Self.fileMode)
        guard descriptor >= 0 else { throw Self.mapped(errno, call: "openat") }
        var placed = false
        var isOpen = true
        defer {
            if isOpen { close(descriptor) }
            if !placed { _ = unlinkAt(notes, fresh) }
        }
        guard fchmod(descriptor, Self.fileMode) == 0 else { throw Self.mapped(errno, call: "fchmod") }
        if let error = Self.writeAll(data, to: descriptor) { throw Self.mapped(error, call: "write") }
        guard fsync(descriptor) == 0 else { throw Self.mapped(errno, call: "fsync") }
        isOpen = false
        guard close(descriptor) == 0 else { throw Self.mapped(errno, call: "close") }

        let notesURL = folder.appendingPathComponent(Self.notesFolderName, isDirectory: true)
        for name in candidates {
            if cancellation.isCancelled { throw VaultFileError.cancelled }
            let outcome = try coordinatedWrite(at: notesURL.appendingPathComponent(name, isDirectory: false),
                                               options: [], cancellation: cancellation) {
                place(fresh, as: name, in: notes)
            }
            switch outcome {
            case 0:
                placed = true
                return name
            case EEXIST:
                continue
            default:
                throw Self.mapped(outcome, call: "renameatx_np")
            }
        }
        throw VaultFileError.nameTaken
    }

    /// The fresh file under `name`, only if nothing is there: `RENAME_EXCL`,
    /// or `linkat` and then the fresh name's unlink on a volume without it.
    /// 0, or the `errno` — `EEXIST` when the name is taken.
    private func place(_ fresh: String, as name: String, in notes: Int32) -> Int32 {
        let renamed = renameExclusive(notes, fresh, name)
        guard renamed == ENOTSUP || renamed == EINVAL else { return renamed }
        guard linkat(notes, fresh, notes, name, 0) == 0 else { return errno }
        _ = unlinkAt(notes, fresh)
        return 0
    }

    /// Every byte, through short writes and interruptions; the `errno` of a
    /// failure, or nil.
    private static func writeAll(_ data: Data, to descriptor: Int32) -> Int32? {
        data.withUnsafeBytes { buffer -> Int32? in
            guard let base = buffer.baseAddress else { return nil }
            var offset = 0
            while offset < buffer.count {
                let written = Darwin.write(descriptor, base + offset, buffer.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    return errno
                }
                offset += written
            }
            return nil
        }
    }

    // MARK: Removing

    public func removeNote(_ name: String, in folder: URL, cap: Int, isTheNote: @Sendable (Data) -> Bool,
                           cancellation: VaultCancellation) throws
    {
        guard Self.isPlainName(name) else { throw VaultFileError.invalidName }
        let notesURL = folder.appendingPathComponent(Self.notesFolderName, isDirectory: true)
        _ = try withNotes(in: folder, create: false) { notes, _ -> Bool in
            let data: Data
            do {
                data = try Self.read(name, in: notes, cap: cap)
            } catch VaultFileError.notFound {
                return true
            }
            guard isTheNote(data) else { throw VaultFileError.notTheNote }
            if cancellation.isCancelled { throw VaultFileError.cancelled }
            let outcome = try coordinatedWrite(at: notesURL.appendingPathComponent(name, isDirectory: false),
                                               options: .forDeleting, cancellation: cancellation) {
                unlinkAt(notes, name)
            }
            guard outcome == 0 || outcome == ENOENT else { throw Self.mapped(outcome, call: "unlinkat") }
            return true
        }
    }

    public func removeOrphanedTemporaries(in folder: URL) throws -> Int {
        let removed = try withNotes(in: folder, create: false) { notes, _ -> Int in
            var removed = 0
            for name in try Self.names(in: notes) where Self.isTemporaryName(name) {
                var info = stat()
                guard fstatat(notes, name, &info, AT_SYMLINK_NOFOLLOW) == 0, info.st_mode & S_IFMT == S_IFREG
                else { continue }
                let error = unlinkAt(notes, name)
                guard error == 0 || error == ENOENT else { throw Self.mapped(error, call: "unlinkat") }
                if error == 0 { removed += 1 }
            }
            return removed
        }
        return removed ?? 0
    }

    // MARK: Coordination

    /// `body` inside a coordinated write of `url` — or directly, when this
    /// file system does not coordinate. A cancelled coordination is
    /// `.cancelled`, and `body` never ran.
    private func coordinatedWrite(at url: URL, options: NSFileCoordinator.WritingOptions,
                                  cancellation: VaultCancellation, _ body: () -> Int32) throws -> Int32
    {
        guard coordinates else { return body() }
        let coordinator = NSFileCoordinator(filePresenter: nil)
        cancellation.track(coordinator)
        defer { cancellation.track(nil) }
        if cancellation.isCancelled { throw VaultFileError.cancelled }
        var outcome: Int32?
        var failure: NSError?
        coordinator.coordinate(writingItemAt: url, options: options, error: &failure) { _ in
            outcome = cancellation.isCancelled ? nil : body()
        }
        guard let outcome else { throw VaultFileError.cancelled }
        return outcome
    }

    // MARK: Errors

    static func mapped(_ error: Int32, call: String) -> VaultFileError {
        switch error {
        case EROFS: .readOnly
        case EACCES, EPERM: .permissionDenied
        case ENOSPC, EDQUOT: .noSpace
        case ENOENT: .notFound
        case ELOOP: .symlink
        // What a read or an open answers on a thread that refuses to
        // materialise a dataless file (`DatalessSafeThread`).
        case EDEADLK: .notDownloaded
        default: .system(call: call, errno: error)
        }
    }
}

/// A thread of its own for reading the folder, with **materialisation of
/// dataless files refused** for that thread (`setiopolicy_np`,
/// `IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES` off): a read that reaches an
/// iCloud placeholder fails instead of downloading it (file header). A
/// thread, not a task: the policy is per thread, and a cooperative thread
/// would carry it to whatever runs there next.
public enum DatalessSafeThread {
    public static func run<T: Sendable>(_ body: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            let thread = Thread {
                _ = setiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD,
                                   IOPOL_MATERIALIZE_DATALESS_FILES_OFF)
                continuation.resume(returning: body())
            }
            thread.qualityOfService = .utility
            thread.start()
        }
    }

    /// The policy as the calling thread has it — for the test that the
    /// reading thread refuses materialisation.
    static func materialisationPolicy() -> Int32 {
        getiopolicy_np(IOPOL_TYPE_VFS_MATERIALIZE_DATALESS_FILES, IOPOL_SCOPE_THREAD)
    }
}
