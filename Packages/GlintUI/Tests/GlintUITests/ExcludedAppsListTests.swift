//  ExcludedAppsListTests.swift — Settings › Apps' rules (M6a lane H, D12;
//  THREAT-MODEL T14).
//
//  GlintUI cannot import GlintAccess, so the built-ins here are stand-ins in
//  `GuardRail`'s shape — four groups, real ids, one written mixed case as the
//  real ones are — and `HousekeepingSettings` [App] passes the real groups
//  (`ExclusionAppliedGrepTests` holds that it names all four).

import GlintCore
import Testing
@testable import GlintUI

private let builtIns = [
    ExcludedAppsGroup(.passwordManagers, ids: ["com.1password.1password", "com.apple.Passwords"]),
    ExcludedAppsGroup(.terminals, ids: ["com.apple.terminal", "com.googlecode.iterm2"]),
    ExcludedAppsGroup(.system, ids: ["com.apple.securityagent"]),
    ExcludedAppsGroup(.glint, ids: [GlintBundleID.app]),
]

private func list(_ userIDs: Set<String> = []) -> ExcludedAppsList {
    ExcludedAppsList(userIDs: userIDs, builtIns: builtIns)
}

// MARK: - Built-ins

/// T14: a setting may only narrow a guard. A built-in is never removable —
/// not from a row, and not when the stored list also holds it, as it would
/// when a later Glint makes an app the user excluded a built-in.
@Test func builtInsCannotBeRemoved() {
    var exclusions = list(["com.apple.Terminal", "com.example.notes"])
    #expect(!exclusions.isRemovable("com.apple.terminal"))
    let removedTerminal = exclusions.remove("com.apple.Terminal")
    #expect(!removedTerminal)
    let removed1Password = exclusions.remove("com.1password.1password")
    #expect(!removed1Password)
    #expect(exclusions.userIDs == ["com.apple.terminal", "com.example.notes"])
    // It is shown with its group, never among the user's rows with a Remove.
    #expect(exclusions.userRows(names: [:]).map(\.id) == ["com.example.notes"])
    let rows = exclusions.builtInRows(names: [:]).flatMap(\.rows)
    #expect(rows.contains { $0.id == "com.apple.terminal" })
    #expect(rows.allSatisfy { !$0.removable })
}

@Test func addingABuiltInIsANoOp() {
    var exclusions = list(["com.example.notes"])
    let addedTerminal = exclusions.add("com.apple.Terminal")
    #expect(addedTerminal == .alreadyExcluded)
    let added1Password = exclusions.add("COM.1PASSWORD.1PASSWORD")
    #expect(added1Password == .alreadyExcluded)
    // Glint itself, by name, whatever the groups say.
    var withoutGlintGroup = ExcludedAppsList(userIDs: [], builtIns: Array(builtIns.prefix(3)))
    let addedGlint = withoutGlintGroup.add("com.iskareth.Glint")
    #expect(addedGlint == .alreadyExcluded)
    #expect(withoutGlintGroup.userIDs.isEmpty)
    // One the user excluded already.
    let addedAgain = exclusions.add("com.Example.Notes")
    #expect(addedAgain == .alreadyExcluded)
    #expect(exclusions.userIDs == ["com.example.notes"])
}

/// Excluding Glint Practice would break Try it silently (D29, D12).
@Test func thePracticeHelperCannotBeExcluded() {
    var exclusions = list()
    let addedPractice = exclusions.add(GlintBundleID.practice)
    #expect(addedPractice == .practiceHelper)
    let addedPracticeUppercase = exclusions.add(GlintBundleID.practice.uppercased())
    #expect(addedPracticeUppercase == .practiceHelper)
    #expect(exclusions.userIDs.isEmpty)
    // Nor is it offered among the running apps.
    let running = [ExcludedAppsList.RunningApp(bundleID: GlintBundleID.practice, name: "Glint Practice")]
    #expect(exclusions.candidates(running: running).isEmpty)
}

// MARK: - The user's own

@Test func idsAreCaseFolded() {
    var exclusions = list(["Com.Example.Notes", "  com.example.mail\n"])
    #expect(exclusions.userIDs == ["com.example.notes", "com.example.mail"])
    let addedSlack = exclusions.add(" Com.TinySpeck.SlackMacGap ")
    #expect(addedSlack == .added("com.tinyspeck.slackmacgap"))
    #expect(exclusions.userIDs.contains("com.tinyspeck.slackmacgap"))
    let removedNotes = exclusions.remove("COM.EXAMPLE.NOTES")
    #expect(removedNotes)
    #expect(exclusions.userIDs == ["com.example.mail", "com.tinyspeck.slackmacgap"])
    // The groups are folded too.
    #expect(list().builtInIDs.contains("com.apple.passwords"))
}

@Test func removeOnlyUserIds() {
    var exclusions = list(["com.example.notes"])
    let removedNever = exclusions.remove("com.example.never-added")
    #expect(!removedNever)
    let removedEmpty = exclusions.remove("")
    #expect(!removedEmpty)
    #expect(exclusions.userIDs == ["com.example.notes"])
    let removedNotes = exclusions.remove("com.example.notes")
    #expect(removedNotes)
    #expect(exclusions.userIDs.isEmpty)
    let removedTwice = exclusions.remove("com.example.notes")
    #expect(!removedTwice)
}

@Test func anAppWithNoBundleIDIsRefused() {
    var exclusions = list()
    let addedNil = exclusions.add(nil)
    #expect(addedNil == .noBundleID)
    let addedBlank = exclusions.add("   ")
    #expect(addedBlank == .noBundleID)
    #expect(exclusions.userIDs.isEmpty)
}

/// `GlintPreferences.maxExcludedApps` bounds what a hand-edited or damaged
/// value can make every lookup carry; Settings refuses to add past it.
@Test func theListStopsAtItsBound() {
    let full = Set((0 ..< GlintPreferences.maxExcludedApps).map { "com.example.app\($0)" })
    var exclusions = list(full)
    let addedPastBound = exclusions.add("com.example.one-more")
    #expect(addedPastBound == .full)
    #expect(exclusions.userIDs.count == GlintPreferences.maxExcludedApps)
    // A built-in still reads as excluded, not as a full list.
    let addedTerminal = exclusions.add("com.apple.terminal")
    #expect(addedTerminal == .alreadyExcluded)
    let removedOne = exclusions.remove("com.example.app0")
    #expect(removedOne)
    let addedOneMore = exclusions.add("com.example.one-more")
    #expect(addedOneMore == .added("com.example.one-more"))
}

// MARK: - Rows

@Test func theRowsAreByNameThenIdAndTheGroupsInGuardRailsOrder() {
    let exclusions = ExcludedAppsList(userIDs: ["com.example.zed", "com.example.alpha", "com.example.gone"],
                                      builtIns: Array(builtIns.reversed()))
    let names = ["com.example.zed": "Atlas", "com.example.alpha": "zebra", "com.apple.terminal": "Terminal",
                 "com.googlecode.iterm2": "iTerm"]
    let users = exclusions.userRows(names: names)
    // By what the row reads, as Finder sorts: Atlas, com.example.gone (no
    // app installed, so its id), zebra.
    #expect(users.map(\.title) == ["Atlas", "com.example.gone", "zebra"])
    #expect(users.map(\.name) == ["Atlas", nil, "zebra"])
    #expect(users.allSatisfy { $0.removable })
    let groups = exclusions.builtInRows(names: names)
    #expect(groups.map(\.kind) == [.passwordManagers, .terminals, .system, .glint])
    #expect(groups[1].rows.map(\.title) == ["iTerm", "Terminal"])
}

@Test func theRunningAppsOfferedAreThoseAnAddWouldTake() {
    let exclusions = list(["com.example.notes"])
    let running: [ExcludedAppsList.RunningApp] = [
        .init(bundleID: "com.example.Mail", name: "Mail"),
        .init(bundleID: "com.example.mail", name: "Mail"),
        .init(bundleID: "com.apple.Terminal", name: "Terminal"),
        .init(bundleID: "com.example.notes", name: "Notes"),
        .init(bundleID: GlintBundleID.app, name: "Glint"),
        .init(bundleID: nil, name: "A script"),
        .init(bundleID: "com.example.Browser", name: "Browser"),
    ]
    let offered = exclusions.candidates(running: running)
    #expect(offered.map(\.id) == ["com.example.browser", "com.example.mail"])
    #expect(offered.map(\.title) == ["Browser", "Mail"])
}
