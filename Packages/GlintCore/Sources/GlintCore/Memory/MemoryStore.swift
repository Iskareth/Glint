//  MemoryStore.swift — reading the memories in the folder, writing one,
//  forgetting one (M9 lane M, PLAN §3.10; THREAT-MODEL T31, T32, T35).
//
//  Every rule about what is read and what is written is here, over a
//  `VaultFileSystem`, as values: the App runs a read on a
//  `DatalessSafeThread` and a write or a Forget off the main actor, and
//  decides nothing.
//
//  **Reading** lists `<folder>/Glint/*.md` — one level, regular files, no
//  link followed — and reads each note under a per-file cap, a total cap and
//  a file-count cap (`MemoryLimits`), skipping iCloud placeholders. What it
//  finds is sorted by the ledger (`MemoryLedger`): Glint's own notes are the
//  only ones retrieval ever sees; a note with a `glint-id` Glint did not
//  write on this Mac is listed for **Use**; one whose id was forgotten is
//  listed as having come back; a note with a hidden character — in its
//  words or in its file name, which is its title — too large, or a second
//  copy of an id is listed as refused. A file with no `glint-id` is
//  not a Glint note and is not listed at all (groundwork §9 item 5). No index
//  is written anywhere: the catalog lives in memory and is read again when
//  it is needed.
//
//  **Writing** happens only on ⏎ on the card (`MemoryCardText.note`), and
//  only creates: `VaultFileSystem.createNote`, after sweeping what an earlier
//  write cut short.
//
//  **Forget** unlinks the note at once — never the Trash — after reading it
//  again and finding its `glint-id`, and the caller keeps a tombstone either
//  way. A note iCloud has not downloaded is not read, so it is not removed:
//  the tombstone keeps it from ever being used, and the sentence says so.

import Foundation

/// The caps every read of the folder keeps.
public struct MemoryLimits: Sendable, Equatable {
    /// One note, at most. A Glint note is a few hundred bytes; this leaves a
    /// note the user grew in Obsidian room, and no more.
    public var perFileBytes: Int
    /// Everything read in one pass.
    public var totalBytes: Int
    /// Notes listed in one pass.
    public var files: Int

    public init(perFileBytes: Int, totalBytes: Int, files: Int) {
        self.perFileBytes = perFileBytes
        self.totalBytes = totalBytes
        self.files = files
    }

    public static let `default` = MemoryLimits(perFileBytes: 64 * 1024, totalBytes: 16 * 1024 * 1024, files: 5_000)
}

/// One of Glint's own notes, read back: what retrieval and the lists use.
public struct StoredMemory: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let fileName: String
    /// The file name without the date and `.md` (`MemoryFileName.title`).
    public let title: String
    public let created: Date?
    public let body: String
    public let links: MemoryLinks

    public init(id: UUID, fileName: String, created: Date?, body: String, links: MemoryLinks) {
        self.id = id
        self.fileName = fileName
        title = MemoryFileName.title(of: fileName)
        self.created = created
        self.body = body
        self.links = links
    }
}

/// A note Settings › Memory lists but retrieval does not use.
public struct MemoryListing: Sendable, Equatable, Identifiable {
    public let id: UUID
    public let fileName: String
    public var title: String { MemoryFileName.title(of: fileName) }

    public init(id: UUID, fileName: String) {
        self.id = id
        self.fileName = fileName
    }
}

/// A file in `Glint/` that is not used, and why.
public struct RefusedMemory: Sendable, Equatable {
    public enum Reason: Sendable, Equatable {
        case hiddenCharacters
        case tooLarge
        case notText
        /// Another file already has its `glint-id`: a copy, or a sync
        /// service's conflict file.
        case duplicate
        /// It could not be read: a permission, a FIFO, a link.
        case unreadable
    }

    public let fileName: String
    public let reason: Reason
    public var title: String { MemoryFileName.title(of: fileName) }

    public init(fileName: String, reason: Reason) {
        self.fileName = fileName
        self.reason = reason
    }
}

/// Everything one read of the folder found.
public struct MemoryCatalog: Sendable, Equatable {
    /// Glint's notes: the only ones retrieval uses.
    public var notes: [StoredMemory] = []
    /// Glint-looking notes not written on this Mac: each offered Use.
    public var notSavedHere: [MemoryListing] = []
    /// Forgotten notes found again: never used.
    public var cameBack: [MemoryListing] = []
    /// iCloud placeholders, by file name: not read, so not used.
    public var notDownloaded: [String] = []
    public var refused: [RefusedMemory] = []
    /// A cap stopped the read: some notes were not read.
    public var overLimit = false
    /// `Glint/` is itself an iCloud placeholder: nothing in it was read.
    public var folderNotDownloaded = false

    public init() {}

    /// Whether `id` is one of the notes retrieval may use now.
    public func isUsable(_ id: UUID) -> Bool { notes.contains { $0.id == id } }
}

/// How a Forget went. The tombstone is the caller's, whatever the outcome.
public enum MemoryForgetOutcome: Sendable, Equatable {
    /// Unlinked, or already gone.
    case removed
    /// An iCloud placeholder: not read, not removed — never used again.
    case notDownloaded
    /// A different note is under that name now: nothing was removed.
    case notTheNote
    case failed(VaultFileError)
}

public enum MemoryStore {
    /// The folder, read: `catalog` of everything in `<folder>/Glint`, sorted by
    /// `ledger`. `isCancelled` is asked between files.
    public static func read(folder: URL, ledger: MemoryLedger, files: VaultFileSystem,
                            limits: MemoryLimits = .default,
                            isCancelled: (() -> Bool)? = nil) -> Result<MemoryCatalog, VaultFileError>
    {
        var catalog = MemoryCatalog()
        do {
            switch try files.prepareNotesFolder(in: folder, create: false) {
            case .missing:
                return .success(catalog)
            case .notDownloaded:
                catalog.folderNotDownloaded = true
                return .success(catalog)
            case .created, .existing:
                break
            }
            let listing = try files.listNotes(in: folder, limit: limits.files)
            catalog.overLimit = listing.truncated
            var bytes = 0
            var seen: Set<UUID> = []
            for entry in listing.entries {
                if isCancelled?() == true { return .failure(.cancelled) }
                if entry.isDataless {
                    catalog.notDownloaded.append(entry.name)
                    continue
                }
                guard entry.size <= limits.perFileBytes else {
                    catalog.refused.append(RefusedMemory(fileName: entry.name, reason: .tooLarge))
                    continue
                }
                guard bytes + entry.size <= limits.totalBytes else {
                    catalog.overLimit = true
                    break
                }
                let data: Data
                do {
                    data = try files.readNote(entry.name, in: folder, cap: limits.perFileBytes)
                } catch VaultFileError.notDownloaded {
                    catalog.notDownloaded.append(entry.name)
                    continue
                } catch VaultFileError.tooLarge {
                    catalog.refused.append(RefusedMemory(fileName: entry.name, reason: .tooLarge))
                    continue
                } catch VaultFileError.notFound {
                    continue
                } catch {
                    catalog.refused.append(RefusedMemory(fileName: entry.name, reason: .unreadable))
                    continue
                }
                bytes += data.count
                let note: MemoryNote.Read
                switch MemoryNote.parse(data) {
                case let .success(read): note = read
                case .failure(.noGlintID), .failure(.noProperties): continue
                case .failure(.hiddenCharacters):
                    catalog.refused.append(RefusedMemory(fileName: entry.name, reason: .hiddenCharacters))
                    continue
                case .failure(.notText):
                    catalog.refused.append(RefusedMemory(fileName: entry.name, reason: .notText))
                    continue
                }
                // The name is the title the frame sends: one that hides
                // characters is refused before the id is claimed, so a
                // renamed copy neither shadows the note nor is offered Use.
                guard !MemoryFileName.hidesCharacters(entry.name) else {
                    catalog.refused.append(RefusedMemory(fileName: entry.name, reason: .hiddenCharacters))
                    continue
                }
                guard seen.insert(note.id).inserted else {
                    catalog.refused.append(RefusedMemory(fileName: entry.name, reason: .duplicate))
                    continue
                }
                switch ledger.standing(of: note.id) {
                case .saved:
                    catalog.notes.append(StoredMemory(
                        id: note.id, fileName: entry.name, created: note.created, body: note.body,
                        links: MemoryLinks(people: note.people, projects: note.projects, topics: note.topics)
                    ))
                case .notSavedHere:
                    catalog.notSavedHere.append(MemoryListing(id: note.id, fileName: entry.name))
                case .forgotten:
                    catalog.cameBack.append(MemoryListing(id: note.id, fileName: entry.name))
                }
            }
            return .success(catalog)
        } catch let error as VaultFileError {
            return .failure(error)
        } catch {
            return .failure(.system(call: "read", errno: EIO))
        }
    }

    /// Writes `note` as a new file in `<folder>/Glint` — created 0700 when
    /// missing — and returns its file name. Create-only.
    public static func write(_ note: MemoryNote, folder: URL, files: VaultFileSystem, timeZone: TimeZone = .current,
                             cancellation: VaultCancellation) -> Result<String, VaultFileError>
    {
        do {
            // What an earlier write cut short goes first. This assumes no
            // other write is in flight, which nothing enforces: a write held
            // in `NSFileCoordinator` while another write or a Forget sweeps
            // loses its temporary file, and its note is not written (the M9
            // review, minor finding 1 — listed for after 1.0).
            _ = try? files.removeOrphanedTemporaries(in: folder)
            let name = try files.createNote(
                note.rendered(timeZone: timeZone),
                candidates: MemoryFileName.candidates(title: note.title, created: note.created, timeZone: timeZone),
                in: folder, cancellation: cancellation
            )
            return .success(name)
        } catch let error as VaultFileError {
            return .failure(error)
        } catch {
            return .failure(.system(call: "write", errno: EIO))
        }
    }

    /// Unlinks the note `id` names, at `fileName` in `<folder>/Glint`, only
    /// after reading it again and finding that id.
    public static func forget(_ id: UUID, fileName: String, folder: URL, files: VaultFileSystem,
                              limits: MemoryLimits = .default, cancellation: VaultCancellation) -> MemoryForgetOutcome
    {
        let outcome: MemoryForgetOutcome
        do {
            try files.removeNote(fileName, in: folder, cap: limits.perFileBytes, isTheNote: { data in
                if case let .success(read) = MemoryNote.parse(data) { return read.id == id }
                return false
            }, cancellation: cancellation)
            outcome = .removed
        } catch VaultFileError.notDownloaded {
            outcome = .notDownloaded
        } catch VaultFileError.notTheNote {
            outcome = .notTheNote
        } catch let error as VaultFileError {
            outcome = .failed(error)
        } catch {
            outcome = .failed(.system(call: "forget", errno: EIO))
        }
        _ = try? files.removeOrphanedTemporaries(in: folder)
        return outcome
    }
}
