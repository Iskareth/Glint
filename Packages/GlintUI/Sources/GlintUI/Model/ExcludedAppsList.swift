//  ExcludedAppsList.swift — Settings › Apps' list of excluded apps, as a value
//  (M6a lane H, D12; THREAT-MODEL T14).
//
//  Two kinds of exclusion, and only one of them is the user's:
//
//  - **The built-ins** are `GuardRail`'s four groups [Access] — password
//    managers, terminals, the system's prompts, Glint — which no setting can
//    shorten (T14: "a profile may only narrow a guard"). GlintUI cannot import
//    GlintAccess, so `HousekeepingSettings` [App] passes the groups in; here
//    they are read-only rows, and `remove(_:)` refuses every one of them —
//    even one the stored list also holds, as it would when a later Glint
//    makes an app the user excluded a built-in.
//  - **The user's own**, stored lowercase under `apps.excluded`
//    (`PreferenceStore.setExcludedApps` [Core]) and applied to the live
//    profile table, which can only add them (`AppOverrides` [Access]).
//
//  The rules the pane keeps are here, because `App/` has no tests (CLAUDE.md
//  pattern 2): what an `Add` does (a built-in or Glint itself is already
//  excluded; Glint Practice, the Try it helper, is refused, because excluding
//  it would break Try it silently — `GlintBundleID.practice`; an app with no
//  bundle id is refused; the list stops at `GlintPreferences.maxExcludedApps`),
//  what a `Remove` may touch, the order of the rows, and which running apps the
//  pane offers. Ids are case-folded everywhere: real bundle ids are mixed case
//  (`com.apple.Terminal`) and every consumer compares them lowercase.
//
//  No icons (D12): rows are names, or the id itself where the app is not
//  installed, so nothing here or in the views names an image type.

import Foundation
import GlintCore

/// One of `GuardRail`'s groups [Access], as Settings › Apps shows it.
public struct ExcludedAppsGroup: Sendable, Equatable {
    /// `GuardRail.passwordManagers`, `.terminals`, `.system`, `.glint`, in
    /// that order.
    public enum Kind: CaseIterable, Sendable, Hashable {
        case passwordManagers, terminals, system, glint
    }

    public let kind: Kind
    /// Lowercased.
    public let ids: Set<String>

    public init(_ kind: Kind, ids: Set<String>) {
        self.kind = kind
        self.ids = Set(ids.compactMap(ExcludedAppsList.normalised))
    }
}

/// One row of Settings › Apps.
public struct ExcludedAppRow: Sendable, Equatable, Identifiable {
    /// The bundle id, lowercased.
    public let id: String
    /// The app's display name when it is installed; nil otherwise, and the
    /// row shows the id as a readout.
    public let name: String?
    /// Only the user's own exclusions can be removed.
    public let removable: Bool

    public init(id: String, name: String?, removable: Bool) {
        self.id = id
        self.name = name
        self.removable = removable
    }

    /// What the row reads: the name, or the id.
    public var title: String { name ?? id }
}

/// A built-in group's rows.
public struct ExcludedAppsGroupRows: Sendable, Equatable, Identifiable {
    public let kind: ExcludedAppsGroup.Kind
    public let rows: [ExcludedAppRow]

    public var id: ExcludedAppsGroup.Kind { kind }

    public init(kind: ExcludedAppsGroup.Kind, rows: [ExcludedAppRow]) {
        self.kind = kind
        self.rows = rows
    }
}

public struct ExcludedAppsList: Sendable, Equatable {
    /// `GuardRail`'s groups, in its order. Read-only.
    public let builtIns: [ExcludedAppsGroup]
    /// The user's own exclusions, lowercased — what `apps.excluded` holds.
    public private(set) var userIDs: Set<String>

    public init(userIDs: Set<String>, builtIns: [ExcludedAppsGroup]) {
        self.builtIns = ExcludedAppsGroup.Kind.allCases.compactMap { kind in builtIns.first { $0.kind == kind } }
        self.userIDs = Set(userIDs.compactMap(Self.normalised))
    }

    /// Every built-in id, lowercased.
    public var builtInIDs: Set<String> {
        builtIns.reduce(into: []) { $0.formUnion($1.ids) }
    }

    /// An id as every list here keeps it: trimmed and lowercased; nil when
    /// nothing is left.
    public static func normalised(_ id: String?) -> String? {
        guard let trimmed = id?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else {
            return nil
        }
        return trimmed.lowercased()
    }

    // MARK: - Add and remove

    public enum AddResult: Sendable, Equatable {
        /// Excluded now; the id as stored.
        case added(String)
        /// A built-in, Glint itself, or one the user already excluded:
        /// nothing changes.
        case alreadyExcluded
        /// Glint Practice, the Try it helper: excluding it would break Try it.
        case practiceHelper
        /// The app has no bundle id, so nothing could name it in the table.
        case noBundleID
        /// `GlintPreferences.maxExcludedApps` are excluded already.
        case full
    }

    /// Excludes `bundleID` unless one of `AddResult`'s refusals applies.
    public mutating func add(_ bundleID: String?) -> AddResult {
        guard let id = Self.normalised(bundleID) else { return .noBundleID }
        if id == GlintBundleID.practice.lowercased() { return .practiceHelper }
        if id == GlintBundleID.app.lowercased() || builtInIDs.contains(id) || userIDs.contains(id) {
            return .alreadyExcluded
        }
        guard userIDs.count < GlintPreferences.maxExcludedApps else { return .full }
        userIDs.insert(id)
        return .added(id)
    }

    /// Whether `bundleID` is one the user may remove: their own, and never a
    /// built-in.
    public func isRemovable(_ bundleID: String) -> Bool {
        guard let id = Self.normalised(bundleID) else { return false }
        return userIDs.contains(id) && !builtInIDs.contains(id)
    }

    /// Removes one of the user's own exclusions. A built-in, or an id the
    /// user never excluded, is refused: false, and nothing changes.
    @discardableResult
    public mutating func remove(_ bundleID: String) -> Bool {
        guard isRemovable(bundleID), let id = Self.normalised(bundleID) else { return false }
        userIDs.remove(id)
        return true
    }

    // MARK: - Rows

    /// The user's rows, by name — an id with no installed app by the id
    /// itself — then by id. A stored id that is also a built-in is shown with
    /// its group, not here.
    public func userRows(names: [String: String]) -> [ExcludedAppRow] {
        Self.ordered(userIDs.subtracting(builtInIDs).map { id in
            ExcludedAppRow(id: id, name: names[id], removable: true)
        })
    }

    /// The built-in groups, in `GuardRail`'s order, each by name then id.
    public func builtInRows(names: [String: String]) -> [ExcludedAppsGroupRows] {
        builtIns.map { group in
            ExcludedAppsGroupRows(kind: group.kind, rows: Self.ordered(group.ids.map { id in
                ExcludedAppRow(id: id, name: names[id], removable: false)
            }))
        }
    }

    /// Every id a name may be asked for: the built-ins and the user's.
    public var allIDs: Set<String> { builtInIDs.union(userIDs) }

    // MARK: - The running apps it offers

    /// A running app, as the App reads it from the workspace: its bundle id
    /// (nil when it has none) and its name.
    public struct RunningApp: Sendable, Equatable {
        public let bundleID: String?
        public let name: String

        public init(bundleID: String?, name: String) {
            self.bundleID = bundleID
            self.name = name
        }
    }

    /// The running apps `Add` would accept, once each, by name: none already
    /// excluded, not Glint, not Glint Practice, none without a bundle id.
    public func candidates(running: [RunningApp]) -> [ExcludedAppRow] {
        var seen: Set<String> = []
        var rows: [ExcludedAppRow] = []
        for app in running {
            guard let id = Self.normalised(app.bundleID), !seen.contains(id) else { continue }
            seen.insert(id)
            var probe = self
            guard case .added = probe.add(id) else { continue }
            rows.append(ExcludedAppRow(id: id, name: app.name, removable: false))
        }
        return Self.ordered(rows)
    }

    /// By what the row reads, as Finder sorts names, then by id.
    static func ordered(_ rows: [ExcludedAppRow]) -> [ExcludedAppRow] {
        rows.sorted { first, second in
            switch first.title.localizedStandardCompare(second.title) {
            case .orderedAscending: true
            case .orderedDescending: false
            case .orderedSame: first.id < second.id
            }
        }
    }
}
