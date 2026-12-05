//  MemoryPaneState.swift — what Settings › Memory shows, and what the user
//  did there (M9 lane M; DESIGN decisions 223–227).
//
//  Data only, as `HousekeepingState` is: `MemorySettings` [App] reads the
//  world through `MemoryWiring` — the stored settings, the folder, what one
//  read of it found — and puts it here; `MemoryPane` draws it and reports
//  what the user did through `MemoryPaneActions`. Nothing here reads a
//  folder.

import Foundation
import GlintCore
import Observation

/// What the user did in Settings › Memory. `MemorySettings` [App] does it.
@MainActor
public protocol MemoryPaneActions: AnyObject {
    func setMemoryEnabled(_ on: Bool)
    /// `Choose folder…`: the Open panel, folders only.
    func chooseMemoryFolder()
    /// Finder selects the `Glint` folder; nothing is opened.
    func revealMemoryFolder()
    /// `Use` on a note this Mac did not save: into the ledger.
    func useMemory(_ id: UUID)
    /// `Forget` on a note: the row asks first.
    func askToForgetMemory(_ id: UUID)
    func cancelForgetMemory()
    /// The row's `Forget` once asked: unlinked at once, tombstoned for good.
    func confirmForgetMemory(_ id: UUID)
    /// `Read again`.
    func rereadMemories()
}

@MainActor
@Observable
public final class MemoryPaneState {
    public var isEnabled = false
    public var folder: MemoryFolderState = .notChosen
    /// What the last read of the folder found.
    public var catalog = MemoryCatalog()
    /// A read is under way.
    public var isReading = false
    /// The note whose row asks "Forget …?".
    public var confirmingForget: UUID?
    /// One sentence about the last thing done: a Forget that could not
    /// reach the file, a folder that could not be chosen.
    public var notice: String?
    public weak var actions: (any MemoryPaneActions)?

    public init() {}

    /// The toggle is offered once a folder is chosen; memory is off until
    /// then (PLAN §3.10).
    public var canToggle: Bool { folder != .notChosen }

    /// The sentence under the folder: what is wrong with it, or how it may
    /// leave the Mac — always one of the two (T31).
    public var folderSentence: String {
        if let problem = Copy.Memory.Pane.folderState(folder) { return problem }
        if case .ready(_, .detected) = folder { return Copy.Memory.Pane.syncs }
        return Copy.Memory.Pane.mayLeave
    }

    /// The folder row's detail: its path, or that none is chosen.
    public var folderDetail: String {
        folder.path.map { ($0 as NSString).abbreviatingWithTildeInPath } ?? Copy.Memory.Pane.noFolder
    }
}
