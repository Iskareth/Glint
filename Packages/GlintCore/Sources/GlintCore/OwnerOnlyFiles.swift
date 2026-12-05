//  OwnerOnlyFiles.swift — the one way Glint's own files reach the disk (M5).
//
//  Three M5 stores keep files of the user's: `actions.json`, the voices
//  folder and pinned conversations (PLAN §3.4, §3.5, §3.10). Each is
//  owner-only — folders 0700, files 0600 — whatever the umask, and none may
//  be redirected: a symlink planted where Glint writes would send a pinned
//  conversation somewhere else, and one planted where it reads would let a
//  FIFO hang the app or a device feed it. So every read and write goes
//  through this protocol, and `PosixOwnerOnlyFileSystem` does them with the
//  POSIX calls that close each hole:
//
//  * a folder is opened with `O_NOFOLLOW | O_DIRECTORY`, checked to be ours,
//    and set to 0700 through its descriptor;
//  * a file is written to a fresh name in the same folder (`O_EXCL`,
//    `O_NOFOLLOW`, mode 0600 set again with `fchmod`), synced, then renamed
//    over the old one — never `Data.write(options: .atomic)`, which was
//    measured to leave 0644;
//  * a file is read only when `fstat` says it is a regular file, and never
//    past its cap;
//  * a write killed before its rename leaves its fresh file behind, under a
//    name `removeOrphanedTemporaries` recognises: each store removes them
//    when it loads and after a Forget, so no copy outlives the file.
//
//  Writing is only ever what a caller asks for: nothing here writes on its
//  own (PLAN §4.10, "never store prompts or results on disk" except a pinned
//  conversation). And there is deliberately **no operation that moves a file
//  to the Trash**: Forget means gone at once (`removeNow`), never a copy kept
//  somewhere the user did not ask for. `noTrashInOwnerOnlyFiles` keeps it so.

import Darwin
import Foundation

/// Why an owner-only operation was refused. Paths are Glint's own folders and
/// file names, never content.
public enum OwnerOnlyFileError: Error, Equatable, Sendable {
    /// The path is a symbolic link, which is never followed.
    case symlink(path: String)
    case notADirectory(path: String)
    /// Owned by another user.
    case notOwned(path: String)
    /// A FIFO, a device, a socket or a folder where a file was expected.
    case notARegularFile(path: String)
    /// Over the read cap; nothing of it is returned.
    case tooLarge(path: String, cap: Int)
    case notFound(path: String)
    /// Any other failure, with the call and its `errno`.
    case system(path: String, call: String, errno: Int32)
}

/// Owner-only folders and files. A protocol so a store's tests can record or
/// fail what it does; production uses `PosixOwnerOnlyFileSystem`.
public protocol OwnerOnlyFileSystem: Sendable {
    /// Makes `directory` an owner-only folder: created when missing (any
    /// missing parent too), then set to 0700 explicitly, umask or not. An
    /// existing one must be a real folder — not a symlink — owned by this
    /// user; a wrong mode is reset to 0700, anything else is refused.
    func ensureDirectory(_ directory: URL) throws

    /// Creates `directory` as an owner-only folder only when it is missing.
    /// An existing one must be a real folder owned by this user, and its mode
    /// is left as it is — for a folder Glint shares with others of its own,
    /// such as `<AppSupport>/Glint` itself.
    func createDirectoryIfMissing(_ directory: URL) throws

    /// Replaces `file` with `data`, 0600, all or nothing: a fresh name in the
    /// same folder is written, synced and renamed over it. A symlink at
    /// `file` is replaced by the new file; its target is untouched. The
    /// folder must have been made with `ensureDirectory` first.
    func writeAtomically(_ data: Data, to file: URL) throws

    /// The bytes of `file`, which must be a regular file — not a symlink, a
    /// FIFO or a device — of at most `cap` bytes (`.tooLarge` otherwise).
    func readRegularFile(_ file: URL, cap: Int) throws -> Data

    /// Unlinks `file` at once — nothing else. Already gone counts as done.
    func removeNow(_ file: URL) throws

    /// Unlinks what writes cut short left in `directory` — a write's own
    /// fresh names, regular files only — and returns how many. A write that
    /// is killed between creating its fresh file and renaming it leaves that
    /// file behind, holding everything the write held; nothing else lists or
    /// removes it, so Forget alone would leave a copy.
    ///
    /// Each store calls it when it loads and after a Forget, at points where
    /// no write of its own to `directory` is in flight: the fresh file of a
    /// write still running would be removed under it, and that write would
    /// fail. A missing folder has nothing to remove; a symlink is refused.
    func removeOrphanedTemporaries(in directory: URL) throws -> Int

    /// Excludes `item` from Time Machine.
    func setExcludedFromBackup(_ item: URL) throws
    func isExcludedFromBackup(_ item: URL) throws -> Bool

    /// The regular files in `directory` named `*.<extension>`, sorted by
    /// name: no symlink, no folder, no hidden name (a write's own fresh
    /// names start with a dot, and `removeOrphanedTemporaries` is what finds
    /// them).
    func listRegularFiles(in directory: URL, extension: String) throws -> [URL]
}

/// `OwnerOnlyFileSystem` on the POSIX calls (file header).
public struct PosixOwnerOnlyFileSystem: OwnerOnlyFileSystem {
    /// The one call that removes a file: `unlink(2)`, answering 0 or the
    /// `errno` of its failure. A seam so a test sees what was actually
    /// called, not what was meant — and so a mutation of the removing path
    /// runs against a fake, never against a real file
    /// (`removeNowCallsUnlinkOnceAndNothingElse`).
    let unlinkFile: @Sendable (_ path: String) -> Int32

    public init() {
        unlinkFile = Self.systemUnlink
    }

    init(unlink: @escaping @Sendable (_ path: String) -> Int32) {
        unlinkFile = unlink
    }

    static let systemUnlink: @Sendable (_ path: String) -> Int32 = { path in
        Darwin.unlink(path) == 0 ? 0 : errno
    }

    /// The fresh name a write goes to before it is renamed over `name`:
    /// hidden, so no listing shows it, and recognisable, so what a write cut
    /// short leaves behind can be found again (`removeOrphanedTemporaries`).
    static func temporaryName(for name: String) -> String {
        ".\(name).\(UUID().uuidString)\(temporarySuffix)"
    }

    static let temporarySuffix = ".glint-tmp"

    /// Whether `name` is one `temporaryName(for:)` makes: `.<name>.<UUID>.glint-tmp`.
    static func isTemporaryName(_ name: String) -> Bool {
        guard name.hasPrefix("."), name.hasSuffix(temporarySuffix) else { return false }
        let stem = name.dropLast(temporarySuffix.count)
        guard let dot = stem.lastIndex(of: "."), dot > stem.index(after: stem.startIndex) else { return false }
        return UUID(uuidString: String(stem[stem.index(after: dot)...])) != nil
    }

    private static let folderMode: mode_t = 0o700
    private static let fileMode: mode_t = 0o600

    // MARK: Folders

    public func ensureDirectory(_ directory: URL) throws {
        try makeDirectory(directory, resettingMode: true)
    }

    public func createDirectoryIfMissing(_ directory: URL) throws {
        try makeDirectory(directory, resettingMode: false)
    }

    private func makeDirectory(_ directory: URL, resettingMode: Bool) throws {
        let path = directory.path
        var created = false
        var info = stat()
        if lstat(path, &info) != 0 {
            let error = errno
            guard error == ENOENT else { throw OwnerOnlyFileError.system(path: path, call: "lstat", errno: error) }
            try createParents(of: directory)
            if mkdir(path, Self.folderMode) != 0, errno != EEXIST {
                throw OwnerOnlyFileError.system(path: path, call: "mkdir", errno: errno)
            }
            created = true
        }
        // Through a descriptor from here on, so what is checked is what is
        // changed: a folder swapped for a symlink after the `lstat` is not
        // followed.
        let descriptor = open(path, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard descriptor >= 0 else {
            let error = errno
            switch error {
            case ELOOP, ENOTDIR:
                // macOS reports a symlink refused by `O_NOFOLLOW` as ENOTDIR
                // when `O_DIRECTORY` is set too: which one it was is read
                // from the path, only to name the refusal.
                var link = stat()
                if lstat(path, &link) == 0, link.st_mode & S_IFMT == S_IFLNK {
                    throw OwnerOnlyFileError.symlink(path: path)
                }
                throw OwnerOnlyFileError.notADirectory(path: path)
            default:
                throw OwnerOnlyFileError.system(path: path, call: "open", errno: error)
            }
        }
        defer { close(descriptor) }
        guard fstat(descriptor, &info) == 0 else {
            throw OwnerOnlyFileError.system(path: path, call: "fstat", errno: errno)
        }
        guard info.st_mode & S_IFMT == S_IFDIR else { throw OwnerOnlyFileError.notADirectory(path: path) }
        guard info.st_uid == getuid() else { throw OwnerOnlyFileError.notOwned(path: path) }
        guard created || resettingMode, info.st_mode & 0o7777 != Self.folderMode else { return }
        guard fchmod(descriptor, Self.folderMode) == 0 else {
            throw OwnerOnlyFileError.system(path: path, call: "fchmod", errno: errno)
        }
    }

    /// Missing parents, made 0700; parents that exist are left as they are.
    private func createParents(of directory: URL) throws {
        let parent = directory.deletingLastPathComponent()
        var info = stat()
        guard lstat(parent.path, &info) != 0 else { return }
        do {
            try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true,
                                                    attributes: [.posixPermissions: Self.folderMode])
        } catch {
            throw OwnerOnlyFileError.system(path: parent.path, call: "mkdir", errno: EIO)
        }
    }

    // MARK: Files

    public func writeAtomically(_ data: Data, to file: URL) throws {
        let path = file.path
        let fresh = file.deletingLastPathComponent()
            .appendingPathComponent(Self.temporaryName(for: file.lastPathComponent)).path
        let descriptor = open(fresh, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, Self.fileMode)
        guard descriptor >= 0 else { throw OwnerOnlyFileError.system(path: fresh, call: "open", errno: errno) }
        var renamed = false
        var isOpen = true
        defer {
            if isOpen { close(descriptor) }
            if !renamed { _ = unlinkFile(fresh) }
        }
        guard fchmod(descriptor, Self.fileMode) == 0 else {
            throw OwnerOnlyFileError.system(path: fresh, call: "fchmod", errno: errno)
        }
        if let error = writeAll(data, to: descriptor) {
            throw OwnerOnlyFileError.system(path: fresh, call: "write", errno: error)
        }
        guard fsync(descriptor) == 0 else { throw OwnerOnlyFileError.system(path: fresh, call: "fsync", errno: errno) }
        isOpen = false
        guard close(descriptor) == 0 else { throw OwnerOnlyFileError.system(path: fresh, call: "close", errno: errno) }
        guard rename(fresh, path) == 0 else { throw OwnerOnlyFileError.system(path: path, call: "rename", errno: errno) }
        renamed = true
    }

    /// Every byte, through short writes and interruptions; the `errno` of a
    /// failure, or `nil`.
    private func writeAll(_ data: Data, to descriptor: Int32) -> Int32? {
        data.withUnsafeBytes { buffer -> Int32? in
            guard let base = buffer.baseAddress else { return nil }
            var offset = 0
            while offset < buffer.count {
                let written = write(descriptor, base + offset, buffer.count - offset)
                if written < 0 {
                    if errno == EINTR { continue }
                    return errno
                }
                offset += written
            }
            return nil
        }
    }

    public func readRegularFile(_ file: URL, cap: Int) throws -> Data {
        let path = file.path
        // `O_NONBLOCK` so a FIFO planted here opens at once instead of
        // waiting for a writer; `fstat` then refuses it.
        let descriptor = open(path, O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard descriptor >= 0 else {
            let error = errno
            switch error {
            case ELOOP: throw OwnerOnlyFileError.symlink(path: path)
            case ENOENT: throw OwnerOnlyFileError.notFound(path: path)
            default: throw OwnerOnlyFileError.system(path: path, call: "open", errno: error)
            }
        }
        defer { close(descriptor) }
        var info = stat()
        guard fstat(descriptor, &info) == 0 else {
            throw OwnerOnlyFileError.system(path: path, call: "fstat", errno: errno)
        }
        guard info.st_mode & S_IFMT == S_IFREG else { throw OwnerOnlyFileError.notARegularFile(path: path) }

        // One byte past the cap is enough to know it is over.
        let limit = max(0, cap) + 1
        var data = Data()
        var chunk = [UInt8](repeating: 0, count: 64 * 1024)
        while data.count < limit {
            let wanted = min(chunk.count, limit - data.count)
            let count = chunk.withUnsafeMutableBytes { read(descriptor, $0.baseAddress, wanted) }
            if count < 0 {
                if errno == EINTR { continue }
                throw OwnerOnlyFileError.system(path: path, call: "read", errno: errno)
            }
            if count == 0 { break }
            data.append(contentsOf: chunk[0 ..< count])
        }
        if data.count > cap { throw OwnerOnlyFileError.tooLarge(path: path, cap: cap) }
        return data
    }

    public func removeNow(_ file: URL) throws {
        let path = file.path
        let error = unlinkFile(path)
        guard error == 0 || error == ENOENT else {
            throw OwnerOnlyFileError.system(path: path, call: "unlink", errno: error)
        }
    }

    public func removeOrphanedTemporaries(in directory: URL) throws -> Int {
        let path = directory.path
        var info = stat()
        guard lstat(path, &info) == 0 else {
            let error = errno
            guard error == ENOENT else { throw OwnerOnlyFileError.system(path: path, call: "lstat", errno: error) }
            return 0
        }
        guard info.st_mode & S_IFMT != S_IFLNK else { throw OwnerOnlyFileError.symlink(path: path) }
        guard info.st_mode & S_IFMT == S_IFDIR else { throw OwnerOnlyFileError.notADirectory(path: path) }
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: path)
        } catch {
            throw OwnerOnlyFileError.system(path: path, call: "contentsOfDirectory", errno: EIO)
        }
        var removed = 0
        for name in names where Self.isTemporaryName(name) {
            let file = directory.appendingPathComponent(name, isDirectory: false).path
            var entry = stat()
            guard lstat(file, &entry) == 0, entry.st_mode & S_IFMT == S_IFREG else { continue }
            let error = unlinkFile(file)
            guard error == 0 || error == ENOENT else {
                throw OwnerOnlyFileError.system(path: file, call: "unlink", errno: error)
            }
            if error == 0 { removed += 1 }
        }
        return removed
    }

    // MARK: Backups

    public func setExcludedFromBackup(_ item: URL) throws {
        var target = item
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        do {
            try target.setResourceValues(values)
        } catch {
            throw OwnerOnlyFileError.system(path: item.path, call: "setResourceValues", errno: EIO)
        }
    }

    public func isExcludedFromBackup(_ item: URL) throws -> Bool {
        var fresh = item
        fresh.removeAllCachedResourceValues()
        do {
            return try fresh.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup ?? false
        } catch {
            throw OwnerOnlyFileError.system(path: item.path, call: "resourceValues", errno: EIO)
        }
    }

    // MARK: Listing

    public func listRegularFiles(in directory: URL, extension fileExtension: String) throws -> [URL] {
        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: directory.path)
        } catch {
            throw OwnerOnlyFileError.system(path: directory.path, call: "contentsOfDirectory", errno: EIO)
        }
        return names
            .filter { !$0.hasPrefix(".") && $0.hasSuffix("." + fileExtension) }
            .sorted()
            .compactMap { name in
                let file = directory.appendingPathComponent(name, isDirectory: false)
                var info = stat()
                guard lstat(file.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
                return file
            }
    }
}

/// Where Glint keeps its own files: `~/Library/Application Support/Glint`,
/// the folder the engines' working directories are already in.
public enum SupportDirectory {
    public static var glint: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library/Application Support")
        return base.appendingPathComponent("Glint", isDirectory: true)
    }

    /// A folder inside it: `voices`, `pinned`.
    public static func subfolder(_ name: String) -> URL {
        glint.appendingPathComponent(name, isDirectory: true)
    }

    // What the engines keep in it, named once, so the recipes [Engines] and
    // Settings › Privacy's `On this Mac` [UI] name the same places.

    /// Claude Code's working folder: empty, and a refusal if it is not.
    public static let claudeWorkingFolder = "claude-cwd"
    /// The folder of the system prompt Claude Code is handed…
    public static let promptsFolder = "prompts"
    /// …and the file: `prompts/system.md`, the voice in it.
    public static let systemPromptFile = "system.md"
    /// `CODEX_HOME`: Codex's own files, its sign-in among them.
    public static let codexHome = "codex-home"
    /// Codex's working folder: empty, and a refusal if it is not.
    public static let codexWorkingFolder = "codex-cwd"
    /// Codex's `HOME`, app-owned, so the user's own is never read.
    public static let codexRoot = "codex-root"
}
