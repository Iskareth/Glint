//  MemoryFolder.swift — the folder the user chose for memories, and what Glint
//  makes of it (M9 lane M, PLAN §3.10; THREAT-MODEL T31, T35).
//
//  `MemoryFolderState` is everything Settings › Memory, What's sent and the
//  popover say about the folder, decided by `MemoryFolderRules` from facts
//  the file system gathers (`VaultFileSystem.facts(of:)`) and from what the
//  stored bookmark resolved to. A tested value, so the App only runs it.
//
//  **Chosen with the Open panel, kept as a plain bookmark.** Glint is not
//  sandboxed (`project.yml`), so a security-scoped bookmark is not needed;
//  choosing the folder in the panel is what grants Files & Folders access to
//  it, without a prompt, "any time in the future" (Apple's privacy keys,
//  VERIFIED; whether that covers the whole subtree is OWNER-CHECKS item 470).
//  The bookmark follows the folder through a rename or a move, and is
//  resolved without UI and without mounting a volume, so a vault on a
//  disconnected drive is "not connected", never a dialog.
//
//  **Refused when chosen:** a folder inside Glint's own
//  `~/Library/Application Support/Glint`, or inside `~/.claude`, `~/.codex`
//  or `~/.agents` — the provider tools' configuration and the skills folders
//  Glint imports from, where a note would be read as something else (`.codex`
//  is this lane's addition to the plan's list) — or one whose `Glint/`, where
//  the notes go, would be inside one of them: `~/Library/Application
//  Support` itself (the M9 review, finding 3); a link; another user's
//  folder; and a volume that can create a file only by replacing one (no
//  `RENAME_EXCL`, no hard links — FAT and some network volumes), where
//  create-only cannot be kept.
//
//  **It may sync, and Settings says so always.** Sync is the point of a vault
//  — and a synced vault carries memories off the Mac, where Forget cannot
//  follow (T31). Obsidian Sync and Git cannot be detected, so the sentence is
//  always there; iCloud Drive and the File Provider folders
//  (`~/Library/CloudStorage`: Dropbox, Google Drive, OneDrive) are, and make
//  it stronger.

import Foundation

/// Why a folder cannot hold memories. One sentence each in Settings ›
/// Memory (`Copy.Memory` [UI]).
public enum MemoryFolderRefusal: Sendable, Equatable {
    /// Inside `~/Library/Application Support/Glint`.
    case insideGlint
    /// Inside `~/.claude`, `~/.codex` or `~/.agents`.
    case insideToolConfiguration
    case symlink
    case notAFolder
    case notOwned
    /// The volume cannot create a name without replacing one.
    case cannotCreateExclusively
}

/// Whether the chosen folder syncs, as far as Glint can tell.
public enum MemorySync: Sendable, Equatable {
    /// iCloud Drive, or a File Provider folder (`~/Library/CloudStorage`).
    case detected
    /// Nothing detected — which is not "does not sync": Obsidian Sync, Git
    /// and others are invisible to Glint.
    case notDetected
}

/// The folder, as everything that shows it or uses it sees it.
public enum MemoryFolderState: Sendable, Equatable {
    /// No folder chosen yet: memory is off and nothing is read.
    case notChosen
    /// Usable. `path` is for display.
    case ready(path: String, sync: MemorySync)
    /// The bookmark resolved, or the path is known, but nothing is there.
    case missing(path: String)
    /// On a volume that is not connected.
    case notConnected(path: String)
    /// The stored bookmark no longer resolves to anything Glint can find.
    case lost(path: String?)
    /// Chosen, but not a folder memories can be kept in.
    case refused(path: String, MemoryFolderRefusal)

    /// Only a ready folder is ever read from or written to.
    public var isReady: Bool {
        if case .ready = self { return true }
        return false
    }

    /// The path to show, when there is one.
    public var path: String? {
        switch self {
        case .notChosen: nil
        case let .ready(path, _), let .missing(path), let .notConnected(path), let .refused(path, _): path
        case let .lost(path): path
        }
    }
}

public enum MemoryFolderRules {
    /// The folders a memory folder may not be inside, for `home` and
    /// `support` (`SupportDirectory.glint`).
    public static func protectedFolders(home: URL, support: URL) -> [URL] {
        [support] + [".claude", ".codex", ".agents"].map { home.appendingPathComponent($0, isDirectory: true) }
    }

    /// What `facts` say of a folder the user chose, or that a bookmark
    /// resolved to. `path` is what to show; the refusals compare
    /// `facts.resolvedPath`, links resolved, component by component — so
    /// `~/.claudette` is not inside `~/.claude`.
    public static func assess(path: String, facts: MemoryFolderFacts, home: URL, support: URL) -> MemoryFolderState {
        guard facts.exists else { return .missing(path: path) }
        if facts.isSymlink { return .refused(path: path, .symlink) }
        guard facts.isDirectory else { return .refused(path: path, .notAFolder) }
        let resolved = URL(fileURLWithPath: facts.resolvedPath).standardizedFileURL
        // What is written is `<chosen>/Glint`, so both are checked: the
        // folder that holds Glint's own would make its `Glint/` Glint's
        // Application Support folder (the M9 review, finding 3).
        let written = resolved.appendingPathComponent(PosixVaultFileSystem.notesFolderName, isDirectory: true)
        func inside(_ folder: URL) -> Bool {
            let protected = folder.resolvingSymlinksInPath().standardizedFileURL
            return isInside(resolved, protected) || isInside(written, protected)
        }
        if inside(support) { return .refused(path: path, .insideGlint) }
        if protectedFolders(home: home, support: support).dropFirst().contains(where: inside) {
            return .refused(path: path, .insideToolConfiguration)
        }
        guard facts.ownedByUser else { return .refused(path: path, .notOwned) }
        guard facts.createsExclusively else { return .refused(path: path, .cannotCreateExclusively) }
        return .ready(path: path, sync: sync(resolvedPath: resolved.path, isUbiquitous: facts.isUbiquitous,
                                             home: home))
    }

    /// Whether `url` is `folder` or inside it, by whole path components.
    public static func isInside(_ url: URL, _ folder: URL) -> Bool {
        let inner = url.standardizedFileURL.pathComponents
        let outer = folder.standardizedFileURL.pathComponents
        return inner.count >= outer.count && Array(inner.prefix(outer.count)) == outer
    }

    /// iCloud says so, or the folder is under iCloud Drive's or the File
    /// Provider's place in `~/Library`.
    public static func sync(resolvedPath: String, isUbiquitous: Bool, home: URL) -> MemorySync {
        if isUbiquitous { return .detected }
        let url = URL(fileURLWithPath: resolvedPath)
        let library = home.appendingPathComponent("Library", isDirectory: true)
        let synced = ["Mobile Documents", "CloudStorage"].map { library.appendingPathComponent($0, isDirectory: true) }
        return synced.contains { isInside(url, $0.resolvingSymlinksInPath()) } ? .detected : .notDetected
    }

    /// The folder Settings › Privacy's `On this Mac` names for `Memories`
    /// (DESIGN decision 227; the M9 review, finding M9R-3): while `state`
    /// is ready, `readyURL`; while it is `notChosen` — memory off since
    /// launch, the folder not resolved this run, since with memory off
    /// nothing resolves the bookmark until Settings › Memory opens
    /// (decision 224) — the absolute path stored beside the bookmark when
    /// the folder was chosen, so notes Glint wrote there are still named.
    /// The row then asks only whether `<path>/Glint` exists: a stat, never
    /// a read of the folder or of the bookmark. Nothing for a folder never
    /// chosen, and nothing for one found missing, disconnected, lost or
    /// refused: Settings › Memory says why.
    public static func privacyFolder(state: MemoryFolderState, readyURL: URL?, storedPath: String?) -> URL? {
        switch state {
        case .ready:
            return readyURL
        case .notChosen:
            guard let storedPath, storedPath.hasPrefix("/") else { return nil }
            return URL(fileURLWithPath: storedPath, isDirectory: true)
        case .missing, .notConnected, .lost, .refused:
            return nil
        }
    }

    /// What a bookmark that failed to resolve means, from the path stored
    /// beside it: on `/Volumes/<name>` with that volume gone, not connected;
    /// otherwise lost.
    public static func unresolved(storedPath: String?, volumeExists: (String) -> Bool) -> MemoryFolderState {
        guard let storedPath else { return .lost(path: nil) }
        let components = URL(fileURLWithPath: storedPath).standardizedFileURL.pathComponents
        if components.count >= 3, components[1] == "Volumes", !volumeExists("/Volumes/" + components[2]) {
            return .notConnected(path: storedPath)
        }
        return .lost(path: storedPath)
    }
}

/// Resolving and making the folder's bookmark. A protocol so the rules that
/// use it are tested without a real bookmark; production uses
/// `FoundationMemoryBookmarks`.
public protocol MemoryBookmarks: Sendable {
    /// A plain bookmark of `folder` — never a security-scoped one (file
    /// header).
    func bookmark(_ folder: URL) throws -> Data
    /// The folder `data` names, resolved without UI and without mounting,
    /// and whether the bookmark should be made again (stale).
    func resolve(_ data: Data) -> (url: URL, isStale: Bool)?
}

public struct FoundationMemoryBookmarks: MemoryBookmarks {
    public init() {}

    public func bookmark(_ folder: URL) throws -> Data {
        try folder.bookmarkData(options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
    }

    public func resolve(_ data: Data) -> (url: URL, isStale: Bool)? {
        var stale = false
        guard let url = try? URL(resolvingBookmarkData: data, options: [.withoutUI, .withoutMounting],
                                 relativeTo: nil, bookmarkDataIsStale: &stale)
        else { return nil }
        return (url, stale)
    }
}
