//  HousekeepingState.swift — what Settings › Apps, Privacy, About and Advanced
//  show, and what the user did there (M6a lane H, D2).
//
//  Data only, as M5's `VoicesWindowState` is: `HousekeepingSettings` [App]
//  reads the world — the stored settings, the installed and running apps, the
//  grants, the files on disk, the bundle's version — and puts what it found
//  here; the panes (`Views/Companion/Housekeeping`) draw it and report what
//  the user did through `HousekeepingActions`. The rules are values the panes
//  and the section only apply: the list's (`ExcludedAppsList`), where Glint's
//  own files are (`StoredLocation`), and the notices (`ThirdPartyNotices`).

import Foundation
import GlintCore
import Observation

/// What the user did in the four panes. `HousekeepingSettings` [App] does it.
@MainActor
public protocol HousekeepingActions: AnyObject {
    // Apps
    /// Opens the add flow: the running apps are read again.
    func beginAddingApp()
    func cancelAddingApp()
    /// `Choose an app…`: the open panel, limited to applications.
    func chooseApp()
    func addRunningApp(_ bundleID: String)
    func removeExcludedApp(_ bundleID: String)

    // Privacy
    func reveal(_ location: StoredLocation)
    func forgetRecentAnswers()
    /// Opens System Settings' Accessibility pane. Never prompts.
    func openAccessibilitySettings()
    /// The Screenshots window, whose `Allow…` is the only screen-recording
    /// prompt (PLAN §3.11 c7).
    func setUpScreenshots()

    // About
    func openRepository()
    func showSetupAgain()
    /// `Check for updates…`: Sparkle's window, at the user's request (M7).
    func checkForUpdates()
    /// The switch: automatic checks on or off, Sparkle's to keep.
    func setAutomaticUpdateChecks(_ on: Bool)
    /// An announcement's `Dismiss`.
    func dismissAnnouncement(_ id: String)

    // Advanced
    func openInspector()
    /// D11's switch.
    func togglePreparation(_ on: Bool)
}

/// Everything Glint keeps on disk, as Privacy's `On this Mac` names it (PLAN
/// §4.10), each with `Reveal in Finder` — never opened: Finder selects it,
/// and its content stays unread. Nothing else is written by Glint; what the
/// engines' own tools write is in Codex's place, and Claude Code, spawned
/// with `--no-session-persistence`, keeps nothing of Glint's turns. Since
/// M7 the updater's places too — only once it has run, in a Release build
/// with the owner's key: Sparkle keeps its `SU…` settings in the same
/// defaults file, its downloads under the caches, and its requests go
/// through Foundation's default session, which keeps a cache and an HTTP
/// store (measured, ARCHITECTURE §9). The announcements' own fetch keeps
/// nothing (`URLSessionAnnouncementsFetcher` [Core]).
public enum StoredLocation: CaseIterable, Sendable, Hashable {
    /// `UserDefaults`' file for Glint: switches, choices and shortcuts,
    /// never content (ARCHITECTURE §9).
    case settings
    /// `VoiceStore.defaultFolder`: `<AppSupport>/Glint/voices`.
    case voices
    /// `ActionStore`'s file: `<AppSupport>/Glint/actions.json`.
    case actions
    /// `PinnedConversationStore.defaultFolder`: `<AppSupport>/Glint/pinned`.
    case pinned
    /// The `Glint` folder inside the folder the user chose for memories (M9,
    /// PLAN §3.10): the user's folder, not Glint's, which may sync. Its
    /// place is the chosen folder's, so it is given to `urls(memoryFolder:)`
    /// and the row; with none chosen there is nothing here.
    case memories
    /// `<AppSupport>/Glint/prompts/system.md`: the system prompt Claude Code
    /// is handed, the active voice in it (`ClaudeRecipe` [Engines]).
    case systemPrompt
    /// `codex-home` (`CODEX_HOME`) and `codex-root` (its `HOME`): Codex's
    /// own files, its sign-in among them, which Glint never reads.
    case codex
    /// `claude-cwd` and `codex-cwd`: empty, and a refusal if they are not.
    case workingFolders
    /// `~/Library/Caches/com.iskareth.glint`: Sparkle's
    /// `org.sparkle-project.Sparkle` folder — a downloaded update and its
    /// extraction until it installs, removed by Sparkle after ten days
    /// (`SPULocalCacheDirectory`) — and Foundation's `Cache.db` of the
    /// updater's requests (M7).
    case updates
    /// `~/Library/HTTPStorages/com.iskareth.glint` and its `.binarycookies`
    /// beside it: what Foundation's default session keeps for the
    /// updater's requests — its HTTP store, and the cookie file, which holds
    /// the `.never` accept policy `UpdateController` [App] sets and no cookie
    /// (M7).
    case networkStorage

    /// Where it is: each store's own default (`CopyHousekeepingTests` holds
    /// them equal), and the engines' places by GlintCore's names, which the
    /// recipes use too (`EngineFoldersTests` [Engines]). Memories have no
    /// place of their own: see `urls(memoryFolder:)`.
    public var urls: [URL] { urls(memoryFolder: nil) }

    /// Where it is, with memory's `Glint` folder inside `memoryFolder` — the
    /// chosen folder, when one is chosen and ready.
    public func urls(memoryFolder: URL?) -> [URL] {
        let support = SupportDirectory.self
        switch self {
        case .memories:
            return memoryFolder.map {
                [$0.appendingPathComponent(PosixVaultFileSystem.notesFolderName, isDirectory: true)]
            } ?? []
        case .settings: return [Self.preferencesFile]
        case .voices: return [VoiceStore.defaultFolder]
        case .actions: return [support.glint.appendingPathComponent(ActionStore.fileName, isDirectory: false)]
        case .pinned: return [PinnedConversationStore.defaultFolder]
        case .systemPrompt:
            return [support.subfolder(support.promptsFolder)
                .appendingPathComponent(support.systemPromptFile, isDirectory: false)]
        case .codex: return [support.subfolder(support.codexHome), support.subfolder(support.codexRoot)]
        case .workingFolders:
            return [support.subfolder(support.claudeWorkingFolder), support.subfolder(support.codexWorkingFolder)]
        case .updates:
            return [Self.library.appendingPathComponent("Caches", isDirectory: true)
                .appendingPathComponent(GlintBundleID.app, isDirectory: true)]
        case .networkStorage:
            let storages = Self.library.appendingPathComponent("HTTPStorages", isDirectory: true)
            return [storages.appendingPathComponent(GlintBundleID.app, isDirectory: true),
                    storages.appendingPathComponent("\(GlintBundleID.app).binarycookies", isDirectory: false)]
        }
    }

    public var title: String { Copy.Housekeeping.locationTitle(self) }
    /// What it holds, where its title does not say it.
    public var about: String? { Copy.Housekeeping.locationAbout(self) }

    /// The path as the user's own — `~/Library/Application Support/Glint/
    /// voices` — and, for a place of two folders side by side, the second's
    /// name after it: `…/Glint/codex-home, codex-root`.
    public var displayPath: String { Self.displayPath(urls) }

    static func displayPath(_ urls: [URL]) -> String {
        let paths = urls.map { ($0.path as NSString).abbreviatingWithTildeInPath }
        guard let first = paths.first else { return "" }
        return ([first] + urls.dropFirst().map(\.lastPathComponent)).joined(separator: ", ")
    }

    /// Its row: something is there when any of its places is. `exists` is
    /// the file system's answer, asked by `HousekeepingSettings` [App];
    /// `memoryFolder` is the chosen memory folder, for `.memories`.
    public func row(exists: (URL) -> Bool, memoryFolder: URL? = nil) -> StoredLocationRow {
        let places = urls(memoryFolder: memoryFolder)
        return StoredLocationRow(self, exists: places.contains(where: exists), paths: places)
    }

    /// What `Reveal in Finder` selects: those of its places that are there.
    public func revealed(exists: (URL) -> Bool, memoryFolder: URL? = nil) -> [URL] {
        urls(memoryFolder: memoryFolder).filter(exists)
    }

    /// `~/Library/Preferences/com.iskareth.glint.plist`: where `UserDefaults`
    /// keeps the app's domain, Glint not being sandboxed.
    static var preferencesFile: URL {
        library.appendingPathComponent("Preferences", isDirectory: true)
            .appendingPathComponent("\(GlintBundleID.app).plist", isDirectory: false)
    }

    /// `~/Library`, Glint not being sandboxed.
    static var library: URL {
        FileManager.default.urls(for: .libraryDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSHomeDirectory()).appendingPathComponent("Library", isDirectory: true)
    }
}

/// A `StoredLocation` and whether anything is at it.
public struct StoredLocationRow: Sendable, Equatable, Identifiable {
    public let location: StoredLocation
    public let exists: Bool
    /// Its places as the row was made: the location's own, or memory's in
    /// the chosen folder.
    public let paths: [URL]

    public var id: StoredLocation { location }

    public init(_ location: StoredLocation, exists: Bool, paths: [URL]? = nil) {
        self.location = location
        self.exists = exists
        self.paths = paths ?? location.urls
    }

    /// What the place holds, if its title does not say it, then the path —
    /// or that there is nothing yet, and nothing to reveal.
    public var detail: String {
        let path = exists ? StoredLocation.displayPath(paths) : Copy.Housekeeping.nothingHereYet
        return [location.about, path].compactMap { $0 }.joined(separator: "\n")
    }

    public var canReveal: Bool { exists }
}

@MainActor
@Observable
public final class HousekeepingState {
    /// About's link, opened only on a click.
    public nonisolated static let repository = URL(string: "https://github.com/Iskareth/glint")

    // MARK: Apps

    /// The user's own exclusions (`ExcludedAppsList.userRows`). Set
    /// through `showApps`; internal only so the render tests can draw a row
    /// the list would never make, and see that `removable` decides `Remove`.
    public internal(set) var userApps: [ExcludedAppRow] = []
    /// The built-in groups, read-only (`ExcludedAppsList.builtInRows`).
    public internal(set) var builtInGroups: [ExcludedAppsGroupRows] = []
    /// The groups the user opened.
    public var openGroups: Set<ExcludedAppsGroup.Kind> = []
    /// The add flow is on screen.
    public var isAddingApp = false
    /// The running apps `Add` would accept (`ExcludedAppsList.candidates`).
    public private(set) var runningApps: [ExcludedAppRow] = []
    /// What the last `Add` that changed nothing said (`Copy.Housekeeping
    /// .addMessage`); cleared by the next change.
    public var appsMessage: String?

    // MARK: Privacy

    public var locations: [StoredLocationRow] = StoredLocation.allCases.map { StoredLocationRow($0, exists: false) }
    public var accessibilityAllowed = false
    public var screenRecordingAllowed = false
    /// `Forget recent answers` ran while the pane was on screen.
    public var recentAnswersForgotten = false

    // MARK: About

    public var version = "—"
    public var build = "—"
    /// The notices the user opened, by name.
    public var openNotices: Set<String> = []
    /// What the updater is doing, and the announcements (M7): the one
    /// instance the menu bar draws too, `AppModel.updates` [App].
    public let updates: UpdatesState

    // MARK: Advanced

    /// D11's switch, as stored.
    public var prepareApps = true

    public init(updates: UpdatesState = UpdatesState()) {
        self.updates = updates
    }

    /// Settings › Apps from the list, the installed apps' names and the apps
    /// running now.
    public func showApps(_ list: ExcludedAppsList, names: [String: String],
                         running: [ExcludedAppsList.RunningApp])
    {
        userApps = list.userRows(names: names)
        builtInGroups = list.builtInRows(names: names)
        runningApps = list.candidates(running: running)
    }

    /// What Settings › About's readout says.
    public var versionReadout: String { Copy.Housekeeping.version(version, build: build) }
}
