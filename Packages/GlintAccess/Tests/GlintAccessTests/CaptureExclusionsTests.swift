//  CaptureExclusionsTests.swift — who is left out of a screenshot (PLAN §3.11
//  c4, c6; DESIGN decision L14 of the M5 plan).
//
//  With the real, mixed-case bundle ids: the lists are lowercase, so a lookup
//  that is not case-folded misses exactly the apps the list exists for.

import Foundation
import Testing
@testable import GlintAccess

private let glintPID: pid_t = 4242

/// The ids as the system reports them, never as the list spells them.
private let realIDs = [
    "com.apple.Passwords", "com.apple.Passwords.MenuBarExtra", "com.apple.Terminal",
    "com.apple.SecurityAgent", "com.1password.1password", "com.apple.keychainaccess",
    "com.googlecode.iterm2", "com.iskareth.glint",
]

@Test func mixedCaseIdsAreExcluded() {
    // No profile table: a profile lookup folds case itself, and would hide a
    // missing fold here.
    let exclusions = CaptureExclusions()
    for id in realIDs {
        #expect(exclusions.excludes(bundleID: id), "\(id) would be in the image")
    }
    #expect(exclusions.excludes(bundleID: "COM.APPLE.TERMINAL"))
    #expect(!exclusions.excludes(bundleID: "com.apple.TextEdit"))
    #expect(!exclusions.excludes(bundleID: "com.image-line.flstudio"))
    #expect(!exclusions.excludes(bundleID: nil))
    #expect(!exclusions.excludes(bundleID: ""))
}

@Test func ownPIDAlwaysExcluded() {
    let apps: [(bundleID: String?, pid: pid_t)] = [
        ("com.apple.TextEdit", 100),
        ("com.apple.Passwords", 101),
        ("com.apple.Terminal", 102),
        (nil, 103),
        ("com.apple.SecurityAgent", 104),
    ]
    // Glint's own process is not in the list the system gave — it may have no
    // windows yet, or a bundle id the list does not know (a dev build) — and
    // is left out anyway.
    let pids = CaptureExclusions().excludedPIDs(from: apps, ownPID: glintPID)
    #expect(pids == [glintPID, 101, 102, 104])

    // And with nothing to exclude at all.
    #expect(CaptureExclusions().excludedPIDs(from: [], ownPID: glintPID) == [glintPID])
    #expect(CaptureExclusions().excludedPIDs(from: [("com.apple.TextEdit", 100)], ownPID: glintPID) == [glintPID])
}

/// The built-in list is the reader's own, all four groups of it.
@Test func builtInIsTheReadersWholeList() {
    #expect(CaptureExclusions.builtIn == GuardRail.alwaysExcluded)
    #expect(CaptureExclusions.builtIn.isSuperset(of: GuardRail.passwordManagers))
    #expect(CaptureExclusions.builtIn.isSuperset(of: GuardRail.terminals))
    #expect(CaptureExclusions.builtIn.isSuperset(of: GuardRail.system))
    #expect(CaptureExclusions.builtIn.isSuperset(of: GuardRail.glint))
}

/// Add-only: an extra id is folded when added, and adding never removes.
@Test func extrasAreAddedFoldedAndNeverRemoveAnything() {
    let base = CaptureExclusions()
    #expect(!base.excludes(bundleID: "com.iskareth.glint.testbed"))
    let withBed = base.adding(["com.iskareth.Glint.TestBed"])
    #expect(withBed.excludes(bundleID: "com.iskareth.glint.testbed"))
    #expect(withBed.extra == ["com.iskareth.glint.testbed"])
    for id in realIDs {
        #expect(withBed.excludes(bundleID: id))
    }
    #expect(withBed.adding(["com.example.other"]).excludes(bundleID: "com.iskareth.glint.testbed"))

    // Folded when given at construction too, not only when added.
    let given = CaptureExclusions(extra: ["com.example.Mixed"])
    #expect(given.extra == ["com.example.mixed"])
    #expect(given.excludes(bundleID: "com.example.mixed"))
}

/// An app the profile table excludes (a Settings › Apps exclusion) is left out
/// of the image as well.
@Test func profileExclusionsAreLeftOutToo() {
    let profiles = AppProfiles().excluding(["com.example.Vault"])
    let exclusions = CaptureExclusions(profiles: profiles)
    #expect(exclusions.excludes(bundleID: "com.example.vault"))
    #expect(exclusions.excludes(bundleID: "com.example.Vault"))
    #expect(!CaptureExclusions().excludes(bundleID: "com.example.vault"))
    #expect(exclusions.excludedPIDs(from: [("com.example.Vault", 7)], ownPID: glintPID) == [glintPID, 7])
}
