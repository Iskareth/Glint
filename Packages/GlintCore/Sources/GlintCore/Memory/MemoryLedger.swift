//  MemoryLedger.swift — which notes are Glint's on this Mac, and which the
//  user forgot (M9 lane M, PLAN §3.10; THREAT-MODEL T32).
//
//  A note in `Glint/` is used only when its `glint-id` is in the **ledger**:
//  the ids of the notes Glint wrote on this Mac, and of those the user chose
//  to **Use** in Settings › Memory. Anything else there — a note planted by
//  another app or a collaborator in a shared vault, a sync service's
//  conflict copy, a note from the owner's other Mac — is listed as "not saved
//  on this Mac" with its own explicit Use, and never sent without it.
//
//  A forgotten id is kept as a **tombstone** for good: a note Obsidian's file
//  recovery or a sync service brings back after a Forget is listed as having
//  come back, and never used again — not even through Use. The in-run
//  tombstones of pinned conversations (`ConversationLedger`) are lost on
//  quit; these are not, because a vault outlives a run.
//
//  Both are lists of UUIDs and nothing else — no title, no file name — kept in
//  `UserDefaults` (`memory.written`, `memory.forgotten`). Reading them never
//  trusts what is stored: a value that is not a UUID is skipped.

import Foundation

public struct MemoryLedger: Sendable, Equatable {
    /// Each list keeps at most this many ids, the newest; past it the oldest
    /// goes. A written id that goes is "not saved on this Mac" again (Use
    /// brings it back); a tombstone that goes is still never used without
    /// Use.
    public static let maxEntries = 10_000

    /// What a note's id is to this Mac.
    public enum Standing: Sendable, Equatable {
        /// Written here, or chosen with Use: used.
        case saved
        /// Not written here: listed, used only after Use.
        case notSavedHere
        /// Forgotten: never used again.
        case forgotten
    }

    public private(set) var written: [UUID]
    public private(set) var forgotten: [UUID]

    public init(written: [UUID] = [], forgotten: [UUID] = []) {
        self.written = Self.capped(Self.unique(written))
        self.forgotten = Self.capped(Self.unique(forgotten))
        // A forgotten id is never also a saved one.
        let gone = Set(self.forgotten)
        self.written.removeAll { gone.contains($0) }
    }

    /// The ledger from stored values, trusting none of them: only strings
    /// that are UUIDs count.
    public init(storedWritten: Any?, storedForgotten: Any?) {
        self.init(written: Self.ids(storedWritten), forgotten: Self.ids(storedForgotten))
    }

    /// A tombstone wins over everything.
    public func standing(of id: UUID) -> Standing {
        if forgotten.contains(id) { return .forgotten }
        return written.contains(id) ? .saved : .notSavedHere
    }

    /// A note Glint has just written.
    public mutating func recordWritten(_ id: UUID) {
        guard standing(of: id) == .notSavedHere else { return }
        written = Self.capped(written + [id])
    }

    /// Settings › Memory's **Use** on a note not saved on this Mac. A
    /// forgotten one stays forgotten: false.
    @discardableResult
    public mutating func use(_ id: UUID) -> Bool {
        switch standing(of: id) {
        case .forgotten: return false
        case .saved: return true
        case .notSavedHere:
            written = Self.capped(written + [id])
            return true
        }
    }

    /// Forget: out of the ledger, and a tombstone for good.
    public mutating func forget(_ id: UUID) {
        written.removeAll { $0 == id }
        guard !forgotten.contains(id) else { return }
        forgotten = Self.capped(forgotten + [id])
    }

    /// What is stored: UUID strings.
    public var storedWritten: [String] { written.map(\.uuidString) }
    public var storedForgotten: [String] { forgotten.map(\.uuidString) }

    private static func ids(_ stored: Any?) -> [UUID] {
        guard let list = stored as? [Any] else { return [] }
        return list.compactMap { ($0 as? String).flatMap(UUID.init(uuidString:)) }
    }

    private static func unique(_ ids: [UUID]) -> [UUID] {
        var seen: Set<UUID> = []
        return ids.filter { seen.insert($0).inserted }
    }

    private static func capped(_ ids: [UUID]) -> [UUID] {
        ids.count > maxEntries ? Array(ids.suffix(maxEntries)) : ids
    }
}

/// Memory's keys in `UserDefaults`, read as `PreferenceStore` reads its own —
/// a value of the wrong type is that setting's default — and written only
/// here (M9; the seam named the keys, `GlintPreferenceKey`).
@MainActor
public final class MemoryPreferences {
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    /// Absent, or anything but a stored boolean, is off (PLAN §3.10).
    public var isEnabled: Bool {
        guard let number = defaults.object(forKey: GlintPreferenceKey.memoryEnabled.rawValue) as? NSNumber,
              CFGetTypeID(number) == CFBooleanGetTypeID()
        else { return false }
        return number.boolValue
    }

    public func setEnabled(_ on: Bool) {
        defaults.set(on, forKey: GlintPreferenceKey.memoryEnabled.rawValue)
    }

    /// The chosen folder's plain bookmark, and the path shown beside it.
    public var folderBookmark: Data? {
        defaults.object(forKey: GlintPreferenceKey.memoryFolderBookmark.rawValue) as? Data
    }

    public var folderDisplay: String? {
        defaults.object(forKey: GlintPreferenceKey.memoryFolderDisplay.rawValue) as? String
    }

    public func setFolder(bookmark: Data, display: String) {
        defaults.set(bookmark, forKey: GlintPreferenceKey.memoryFolderBookmark.rawValue)
        defaults.set(display, forKey: GlintPreferenceKey.memoryFolderDisplay.rawValue)
    }

    public var ledger: MemoryLedger {
        MemoryLedger(storedWritten: defaults.object(forKey: GlintPreferenceKey.memoryWritten.rawValue),
                     storedForgotten: defaults.object(forKey: GlintPreferenceKey.memoryForgotten.rawValue))
    }

    /// The ledger and the tombstones, UUIDs only. An empty list is stored as
    /// `[]`, never removed.
    public func save(_ ledger: MemoryLedger) {
        defaults.set(ledger.storedWritten, forKey: GlintPreferenceKey.memoryWritten.rawValue)
        defaults.set(ledger.storedForgotten, forKey: GlintPreferenceKey.memoryForgotten.rawValue)
    }
}
