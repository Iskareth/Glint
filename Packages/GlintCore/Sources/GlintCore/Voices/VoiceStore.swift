//  VoiceStore.swift — the user's voices on disk (M5 lane B, PLAN §3.5).
//
//  `<AppSupport>/Glint/voices/`, one `<id>.md` per voice, the folder 0700 and
//  each file 0600, every read and write through `OwnerOnlyFileSystem` (S1):
//
//  * a voice is read with `readRegularFile`, which opens with `O_NOFOLLOW`
//    and `O_NONBLOCK` and refuses anything but a regular file — a symlink, a
//    FIFO or a folder planted under a `.md` name is a problem, never read;
//  * an import writes **the bytes the user previewed**, verbatim, as a fresh
//    regular file — a copy, never a link, and nothing of the skill's folder
//    beside it — so a later edit at the source changes nothing here (T15);
//  * a save renders the editor's fields (`VoiceDocument.render`) and writes
//    that, refused unless it parses;
//  * a removal goes to the Trash (`Trasher`): a voice is authored settings,
//    not content, and the user may want it back (DESIGN decision L16). It is
//    the only operation here that is not `OwnerOnlyFileSystem`'s, which has
//    no trash on purpose — Forget there means gone.
//
//  **There is no watcher.** The catalogue is read when Glint asks: at launch,
//  after each of its own writes, and on an explicit Reload. An edit made in
//  another editor is seen then and not before.
//
//  A write killed between creating its fresh file and renaming it leaves that
//  file behind (`OwnerOnlyFileSystem.removeOrphanedTemporaries`). The store
//  sweeps them when it loads and after every save, import and removal — each
//  under the store's one lock, so none of its own writes is in flight while it
//  sweeps. One store per folder per process: the App keeps one.

import Darwin
import Foundation

/// Moves a file to the Trash. A protocol so the store's tests record the call
/// and never touch `~/.Trash`.
public protocol Trasher: Sendable {
    func trash(_ file: URL) throws
}

/// `FileManager.trashItem`, the Finder's own Move to Trash.
public struct SystemTrasher: Trasher {
    public init() {}

    public func trash(_ file: URL) throws {
        try FileManager.default.trashItem(at: file, resultingItemURL: nil)
    }
}

/// A `.md` file in the voices folder that is not offered as a voice, and why.
/// The file's name and the reason only — never its text.
public struct VoiceProblem: Sendable, Equatable, Identifiable {
    public enum Reason: Sendable, Equatable {
        /// The parser refused it.
        case rejected(VoiceRejection)
        /// It could not be read as a regular file: a symlink, a FIFO, a
        /// folder, over the cap.
        case unreadable(OwnerOnlyFileError)
        /// Its name is not a voice id: lowercase letters, digits and hyphens.
        case badFileName
    }

    public let fileName: String
    public let reason: Reason

    public var id: String { fileName }

    public init(fileName: String, reason: Reason) {
        self.fileName = fileName
        self.reason = reason
    }
}

/// What the voices folder holds, as last read.
public struct VoiceCatalog: Sendable, Equatable {
    /// Every file that parsed, in file-name order.
    public var voices: [Voice]
    /// Every `.md` entry that did not, in file-name order.
    public var problems: [VoiceProblem]
    /// The folder itself was refused — a symlink, or not this user's — so
    /// nothing in it was read.
    public var folderProblem: OwnerOnlyFileError?

    public init(voices: [Voice] = [], problems: [VoiceProblem] = [], folderProblem: OwnerOnlyFileError? = nil) {
        self.voices = voices
        self.problems = problems
        self.folderProblem = folderProblem
    }

    public static let empty = VoiceCatalog()

    public func voice(_ id: VoiceID) -> Voice? {
        voices.first { $0.id == id }
    }
}

/// Why a save, an import or a removal did not happen.
public enum VoiceStoreError: Error, Sendable, Equatable {
    /// The text does not parse; nothing was written.
    case rejected(VoiceRejection)
    case file(OwnerOnlyFileError)
    /// No voice file of that id, or not a regular file.
    case notFound(VoiceID)
    /// The Trash refused it; the message is the system's.
    case trashFailed(String)
    /// Every suffix up to the limit is taken.
    case noFreeName
}

public final class VoiceStore: @unchecked Sendable {
    /// `~/Library/Application Support/Glint/voices`.
    public static var defaultFolder: URL { SupportDirectory.subfolder("voices") }

    public let folder: URL
    private let files: any OwnerOnlyFileSystem
    private let trasher: any Trasher
    /// Serialises every operation, so a sweep never runs beside one of this
    /// store's own writes.
    private let lock = NSLock()

    public init(folder: URL = VoiceStore.defaultFolder,
                files: any OwnerOnlyFileSystem = PosixOwnerOnlyFileSystem(),
                trasher: any Trasher = SystemTrasher())
    {
        self.folder = folder
        self.files = files
        self.trasher = trasher
    }

    // MARK: - Reading

    /// Every voice in the folder, and every `.md` entry that is not one. A
    /// folder that does not exist yet is an empty catalogue: it is made on
    /// the first write, never by a read.
    public func load() -> VoiceCatalog {
        lock.withLock { loadLocked() }
    }

    private func loadLocked() -> VoiceCatalog {
        do {
            // Missing → 0, a symlink → refused: nothing in it is read.
            _ = try files.removeOrphanedTemporaries(in: folder)
            guard exists(folder) else { return .empty }
            // A real folder of this user's, 0700 (a wrong mode is reset).
            try files.ensureDirectory(folder)
        } catch let error as OwnerOnlyFileError {
            return VoiceCatalog(folderProblem: error)
        } catch {
            return VoiceCatalog(folderProblem: .system(path: folder.path, call: "load", errno: EIO))
        }

        let names: [String]
        do {
            names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
                .filter { !$0.hasPrefix(".") && $0.hasSuffix(".md") }
                .sorted()
        } catch {
            return VoiceCatalog(folderProblem: .system(path: folder.path, call: "contentsOfDirectory", errno: EIO))
        }

        var catalog = VoiceCatalog()
        for name in names {
            guard let id = VoiceID(String(name.dropLast(3))) else {
                catalog.problems.append(VoiceProblem(fileName: name, reason: .badFileName))
                continue
            }
            let data: Data
            do {
                data = try files.readRegularFile(file(id), cap: VoiceLimits.maxFileBytes)
            } catch let error as OwnerOnlyFileError {
                catalog.problems.append(VoiceProblem(fileName: name, reason: .unreadable(error)))
                continue
            } catch {
                catalog.problems.append(VoiceProblem(
                    fileName: name, reason: .unreadable(.system(path: name, call: "read", errno: EIO))
                ))
                continue
            }
            switch VoiceDocument.parse(data) {
            case let .success(parsed): catalog.voices.append(parsed.makeVoice(id: id))
            case let .failure(rejection):
                catalog.problems.append(VoiceProblem(fileName: name, reason: .rejected(rejection)))
            }
        }
        return catalog
    }

    // MARK: - Writing

    /// Imports a skill as a voice: `data` — the bytes the user previewed — is
    /// written verbatim as a new file, under an id made from its name, with
    /// `-2`, `-3` … when that is taken. Refused, writing nothing, unless it
    /// parses.
    @discardableResult
    public func importVerbatim(_ data: Data) throws -> VoiceID {
        try lock.withLock {
            let parsed = try Self.parsed(data)
            try prepareFolder()
            let id = try freeID(for: parsed.name)
            try write(data, to: id)
            sweep()
            return id
        }
    }

    /// Imports the skill the user previewed: the bytes the scan read and the
    /// preview showed — never a second read of its path, which may have
    /// changed since, and never a link to it.
    @discardableResult
    public func importSkill(_ skill: SkillFile) throws -> VoiceID {
        try importVerbatim(skill.bytes)
    }

    /// "Review to update" (M9): `data` — the source's new bytes, as the
    /// preview showed them — written verbatim over the file of `id`, so the
    /// skill keeps its id and with it whether it is on and its place in the
    /// order. Refused, writing nothing, unless it parses, and unless that
    /// skill's file is there as a regular file. Whether the skills on still
    /// fit the budget is the caller's to ask first (`SkillSelection`).
    public func replaceVerbatim(_ data: Data, of id: VoiceID) throws {
        try lock.withLock {
            _ = try Self.parsed(data)
            var info = stat()
            guard lstat(file(id).path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
                throw VoiceStoreError.notFound(id)
            }
            try prepareFolder()
            try write(data, to: id)
            sweep()
        }
    }

    /// Saves the editor's fields: rendered, checked by the parser, written.
    /// `id` nil is a new voice, named from `name` like an import; otherwise
    /// the file of that id is replaced, so renaming a voice keeps its id and
    /// with it whether it is the active one.
    @discardableResult
    public func save(name: String, summary: String, guide: String, as id: VoiceID?) throws -> VoiceID {
        let data = Data(VoiceDocument.render(name: name, summary: summary, guide: guide).utf8)
        return try lock.withLock {
            let parsed = try Self.parsed(data)
            try prepareFolder()
            let target = try id ?? freeID(for: parsed.name)
            try write(data, to: target)
            sweep()
            return target
        }
    }

    /// Moves the voice's file to the Trash (L16).
    public func remove(_ id: VoiceID) throws {
        try lock.withLock {
            let url = file(id)
            var info = stat()
            guard lstat(url.path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else {
                throw VoiceStoreError.notFound(id)
            }
            do {
                try trasher.trash(url)
            } catch {
                throw VoiceStoreError.trashFailed(error.localizedDescription)
            }
            sweep()
        }
    }

    // MARK: - Ids

    /// The id a voice named `name` gets: its letters and digits, lowercased
    /// and folded to ASCII, words joined by hyphens — `Work email` →
    /// `work-email` — or `voice` when nothing is left. At most 60 scalars, so
    /// a `-NNN` suffix still fits in 64.
    public static func baseID(for name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive],
                                  locale: Locale(identifier: "en_US_POSIX")).lowercased()
        var slug = ""
        var pendingHyphen = false
        for scalar in folded.unicodeScalars {
            let isWordScalar = ("a" ... "z").contains(scalar) || ("0" ... "9").contains(scalar)
            guard isWordScalar else {
                pendingHyphen = true
                continue
            }
            let hyphen = pendingHyphen && !slug.isEmpty
            guard slug.unicodeScalars.count + (hyphen ? 2 : 1) <= 60 else { break }
            if hyphen { slug += "-" }
            slug.unicodeScalars.append(scalar)
            pendingHyphen = false
        }
        return slug.isEmpty ? "voice" : slug
    }

    /// The first of `base`, `base-2`, `base-3` … that names nothing in the
    /// folder — no file, no link, nothing — so a write never replaces one.
    private func freeID(for name: String) throws -> VoiceID {
        let base = Self.baseID(for: name)
        for number in 1 ... 999 {
            let raw = number == 1 ? base : "\(base)-\(number)"
            guard let id = VoiceID(raw) else { continue }
            if !exists(file(id)) { return id }
        }
        throw VoiceStoreError.noFreeName
    }

    // MARK: - Plumbing

    private func file(_ id: VoiceID) -> URL {
        folder.appendingPathComponent("\(id.rawValue).md", isDirectory: false)
    }

    private func prepareFolder() throws {
        do {
            try files.ensureDirectory(folder)
        } catch let error as OwnerOnlyFileError {
            throw VoiceStoreError.file(error)
        }
    }

    private func write(_ data: Data, to id: VoiceID) throws {
        do {
            try files.writeAtomically(data, to: file(id))
        } catch let error as OwnerOnlyFileError {
            throw VoiceStoreError.file(error)
        }
    }

    /// What a write cut short left behind. A failure here costs nothing the
    /// user asked for — the write it follows has landed — so it is not
    /// reported; the next load sweeps again.
    private func sweep() {
        _ = try? files.removeOrphanedTemporaries(in: folder)
    }

    /// Whether anything — a file, a folder, a link, dangling or not — is at
    /// `url`, without following it.
    private func exists(_ url: URL) -> Bool {
        var info = stat()
        return lstat(url.path, &info) == 0
    }

    private static func parsed(_ data: Data) throws -> ParsedVoice {
        switch VoiceDocument.parse(data) {
        case let .success(parsed): return parsed
        case let .failure(rejection): throw VoiceStoreError.rejected(rejection)
        }
    }
}
