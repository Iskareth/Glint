//  ActionStore.swift — `<AppSupport>/Glint/actions.json`, loaded and revealed
//  (PLAN §3.4, M5 lane A1, DESIGN decision L17).
//
//  * **Loaded at launch and on Reload only.** There is no watcher: a file
//    half-saved by an editor is never read in passing, and what the chips are
//    changes only when the user says so.
//  * **The last good set is kept.** A file with any error loads nothing
//    (`ActionsFile`) and the actions in effect stay what they were — at launch
//    with no file, the built-in defaults. No file at all *is* the defaults.
//  * **Read owner-only**, through `OwnerOnlyFileSystem.readRegularFile`:
//    `O_NOFOLLOW` refuses a symlink put in the file's place, `fstat` refuses a
//    FIFO, and nothing past 256 KB is read.
//  * **Reveal writes only a missing file**, the defaults, atomically and 0600,
//    and makes `<AppSupport>/Glint` (0700) only if it is missing — an existing
//    folder is never changed.
//  * **Orphans are swept** — the fresh name of a write cut short — when the
//    store loads and after its one write, where none of its own writes is in
//    flight: every method runs to its end on its caller's thread.
//
//  The report it keeps names paths, keys and counts, never a value, so the
//  Inspector can show and export it (`ActionsLoadReport`).

import Foundation

public final class ActionStore {
    public static let fileName = "actions.json"
    /// No actions file worth having is near this; a larger one is refused
    /// unread.
    public static let maxFileBytes = 262_144

    /// `<AppSupport>/Glint`, or a test's folder.
    public let folder: URL
    public var file: URL { folder.appendingPathComponent(Self.fileName, isDirectory: false) }

    /// The actions in effect: the last set that loaded without an error.
    public private(set) var actions: [Action]
    /// What the last load found.
    public private(set) var report: ActionsLoadReport

    /// Internal, not private, for the bound-action write (`ActionStore+Bound`,
    /// M8), which writes as Reveal does.
    let files: any OwnerOnlyFileSystem
    private let defaults: [Action]
    private let now: () -> Date

    public init(
        folder: URL = SupportDirectory.glint,
        files: any OwnerOnlyFileSystem = PosixOwnerOnlyFileSystem(),
        defaults: [Action] = ActionDefaults.actions,
        now: @escaping () -> Date = Date.init
    ) {
        self.folder = folder
        self.files = files
        self.defaults = defaults
        self.now = now
        actions = defaults
        report = ActionsLoadReport(source: .builtInDefaults, loaded: defaults.count, issues: [], at: now())
    }

    /// Reads the file and takes its actions if it has no error; otherwise
    /// keeps the set in effect. Launch and Reload.
    @discardableResult
    public func load() -> ActionsLoadReport {
        sweep()
        let data: Data
        do {
            data = try files.readRegularFile(file, cap: Self.maxFileBytes)
        } catch OwnerOnlyFileError.notFound {
            // No file is the defaults: Reveal has not written one, or the
            // user removed it to start over.
            actions = defaults
            report = ActionsLoadReport(source: .builtInDefaults, loaded: defaults.count, issues: [], at: now())
            return report
        } catch {
            return refuse([ActionsIssue(severity: .error, path: "$", problem: .unreadable(Self.failure(error)))])
        }

        let result = ActionsFile.parse(data)
        guard result.errors.isEmpty else { return refuse(result.issues) }
        actions = result.actions
        report = ActionsLoadReport(source: .file, loaded: result.actions.count, issues: result.issues, at: now())
        return report
    }

    /// The file, written first — the defaults — when there is none, for the
    /// App to show in Finder. Loads what it wrote, so the report names the
    /// file.
    @discardableResult
    public func reveal() throws -> URL {
        try files.createDirectoryIfMissing(folder)
        if try !exists() {
            try files.writeAtomically(ActionsFile.encode(defaults), to: file)
            load()
        }
        return file
    }

    /// Whether anything is at the file's path — a regular file or not. Only
    /// a path with nothing at it is written over.
    private func exists() throws -> Bool {
        do {
            _ = try files.readRegularFile(file, cap: Self.maxFileBytes)
            return true
        } catch OwnerOnlyFileError.notFound {
            return false
        } catch OwnerOnlyFileError.symlink, OwnerOnlyFileError.notARegularFile, OwnerOnlyFileError.tooLarge {
            return true
        }
    }

    private func refuse(_ issues: [ActionsIssue]) -> ActionsLoadReport {
        report = ActionsLoadReport(source: report.source, loaded: actions.count, issues: issues, at: now())
        return report
    }

    /// Removes what a write of the store's cut short left in the folder. A
    /// folder that cannot be swept (missing, or not a real folder) has
    /// nothing of the store's in it to remove, and the read that follows
    /// reports anything wrong with the file itself.
    private func sweep() {
        _ = try? files.removeOrphanedTemporaries(in: folder)
    }

    static func failure(_ error: Error) -> ActionsReadFailure {
        switch error {
        case OwnerOnlyFileError.symlink: .symlink
        case OwnerOnlyFileError.notARegularFile, OwnerOnlyFileError.notADirectory: .notARegularFile
        case let OwnerOnlyFileError.tooLarge(_, cap): .tooLarge(cap: cap)
        case let OwnerOnlyFileError.system(_, call, errno): .system(call: call, errno: errno)
        default: .system(call: "read", errno: 0)
        }
    }
}

/// What a load of `actions.json` found: where the actions in effect came
/// from, how many there are, and this load's issues. Paths, keys and counts
/// only — no title, template or model of the file's — so it can be shown and
/// exported as the Inspector's reads are.
public struct ActionsLoadReport: Sendable, Equatable {
    public enum Source: String, Sendable, Equatable {
        /// No `actions.json`: Glint's own (`ActionDefaults`).
        case builtInDefaults
        /// `actions.json`.
        case file
    }

    /// Where the actions in effect came from. After a refused load, the set
    /// that was kept.
    public let source: Source
    /// How many actions are in effect.
    public let loaded: Int
    /// This load's errors and warnings.
    public let issues: [ActionsIssue]
    public let at: Date

    public init(source: Source, loaded: Int, issues: [ActionsIssue], at: Date) {
        self.source = source
        self.loaded = loaded
        self.issues = issues
        self.at = at
    }

    public var errors: [ActionsIssue] { issues.filter { $0.severity == .error } }
    public var warnings: [ActionsIssue] { issues.filter { $0.severity == .warning } }
    /// The file was refused, and the actions in effect are the ones before
    /// it.
    public var keptPreviousSet: Bool { !errors.isEmpty }
}
