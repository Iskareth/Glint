//  PreparationReconcileTests.swift — the reader keeps its prepared apps in
//  line with the table Settings leaves (M6a, D11; PLAN §4.6 step 2).
//
//  Before M6a the table never changed, so a preparation was decided once per
//  process and never looked at again. Now an exclusion or the preparation
//  switch can change it while an app runs: a newly excluded Chrome must lose
//  `AXEnhancedUserInterface` at once, a switch turned back on must prepare at
//  the next selection with no relaunch, and Electron's `AXManualAccessibility`
//  — which has no unset — is forgotten but never written false.
//
//  The reader is built here over a `LiveAppProfiles`, from the module's
//  `Harness` fakes; the fake AX client records every attribute write.

import Foundation
import GlintCore
import Testing
@testable import GlintAccess

private struct Rig {
    let harness = Harness()
    let live = LiveAppProfiles()
    let reader: SelectionReader

    init() {
        reader = SelectionReader(ax: harness.ax, liveProfiles: live, guardRail: harness.guardRail,
                                 pasteboard: harness.pasteboard, clipboard: harness.clipboard,
                                 poster: harness.poster, clock: harness.clock, screens: harness.screens,
                                 configuration: harness.readerConfiguration)
    }

    func chrome(pid: pid_t = 42) -> SelectionTarget {
        harness.target(pid: pid, bundleID: "com.google.Chrome", appName: "Google Chrome")
    }

    func edge(pid: pid_t = 43) -> SelectionTarget {
        harness.target(pid: pid, bundleID: "com.microsoft.edgemac", appName: "Microsoft Edge")
    }

    func slack(pid: pid_t = 44) -> SelectionTarget {
        harness.target(pid: pid, bundleID: "com.tinyspeck.slackmacgap", appName: "Slack")
    }

    /// Every write of `attribute`, in order, as the value written.
    func writes(of attribute: String) -> [Bool] {
        harness.ax.attributeWrites.filter { $0.0 == attribute }.map { $0.1.contains("true") }
    }

    var enhanced: [Bool] { writes(of: AXAttribute.enhancedUserInterface) }
    var manual: [Bool] { writes(of: AXAttribute.manualAccessibility) }
}

@Test func aSwitchTurnedBackOnPreparesOnTheNextSelection() async {
    let rig = Rig()
    rig.live.setPrepareApps(false)
    await rig.reader.prepareIfNeeded(rig.chrome())
    #expect(rig.enhanced.isEmpty, "Chrome was prepared with the switch off")

    rig.live.setPrepareApps(true)
    // No profilesChanged(): the generation check alone must see it.
    await rig.reader.prepareIfNeeded(rig.chrome())
    #expect(rig.enhanced == [true])
}

@Test func aRemovedExclusionPreparesOnTheNextSelection() async {
    let rig = Rig()
    rig.live.setUserExclusions(["com.google.chrome"])
    await rig.reader.prepareIfNeeded(rig.chrome())
    #expect(rig.enhanced.isEmpty, "an excluded app was prepared")

    rig.live.setUserExclusions([])
    await rig.reader.prepareIfNeeded(rig.chrome())
    #expect(rig.enhanced == [true])
}

@Test func aNewlyExcludedAppIsUnpreparedAtOnce() async {
    let rig = Rig()
    await rig.reader.prepareIfNeeded(rig.chrome())
    #expect(rig.enhanced == [true])

    rig.live.setUserExclusions(["com.google.chrome"])
    await rig.reader.profilesChanged()
    #expect(rig.enhanced == [true, false])
    #expect(rig.harness.ax.apps[42]?.values[AXAttribute.enhancedUserInterface]?.boolValue == false)
}

@Test func theSwitchOffUnpreparesEveryChromiumApp() async {
    let rig = Rig()
    await rig.reader.prepareIfNeeded(rig.chrome())
    await rig.reader.prepareIfNeeded(rig.edge())
    #expect(rig.enhanced == [true, true])

    rig.live.setPrepareApps(false)
    await rig.reader.profilesChanged()
    #expect(rig.enhanced == [true, true, false, false])
    #expect(rig.harness.ax.apps[42]?.values[AXAttribute.enhancedUserInterface]?.boolValue == false)
    #expect(rig.harness.ax.apps[43]?.values[AXAttribute.enhancedUserInterface]?.boolValue == false)
}

@Test func electronIsForgottenButNeverUnset() async {
    let rig = Rig()
    await rig.reader.prepareIfNeeded(rig.slack())
    #expect(rig.manual == [true])

    rig.live.setPrepareApps(false)
    await rig.reader.profilesChanged()
    #expect(rig.manual == [true], "AXManualAccessibility has no unset and must never be written false")

    // Forgotten, not merely left: with the switch on again the next selection
    // prepares it afresh, which a kept record would have skipped.
    rig.live.setPrepareApps(true)
    await rig.reader.prepareIfNeeded(rig.slack())
    #expect(rig.manual == [true, true])
}

@Test func anUnchangedProfileIsLeftAlone() async {
    let rig = Rig()
    await rig.reader.prepareIfNeeded(rig.chrome())
    #expect(rig.enhanced == [true])

    rig.live.setUserExclusions(["org.example.unrelated"])
    await rig.reader.profilesChanged()
    rig.live.setSparkPlacement(.editOnly)
    await rig.reader.profilesChanged()
    #expect(rig.enhanced == [true], "a change that does not touch Chrome's preparation unset it")

    // And it stays prepared: the next selection writes nothing new.
    await rig.reader.prepareIfNeeded(rig.chrome())
    #expect(rig.enhanced == [true])
}

/// Pattern 5: the table moved between two gestures and nobody called
/// `profilesChanged()`. The second gesture must decide against the new table
/// — unset the excluded app, and prepare nothing on the old record's word.
@Test func aPreparationNeverRunsOnAStaleRecord() async {
    let rig = Rig()
    await rig.reader.prepareIfNeeded(rig.chrome())
    #expect(rig.enhanced == [true])

    rig.live.setUserExclusions(["com.google.chrome"])
    await rig.reader.prepareIfNeeded(rig.chrome())
    #expect(rig.enhanced == [true, false], "the second gesture decided on the stale record")

    // A second Chromium app, first seen after the switch went off, is decided
    // on the new table too.
    rig.live.setPrepareApps(false)
    await rig.reader.prepareIfNeeded(rig.edge())
    #expect(rig.enhanced == [true, false])
}

/// The quit path is unchanged: everything still prepared is put back.
@Test func unprepareAllStillPutsChromiumBack() async {
    let rig = Rig()
    await rig.reader.prepareIfNeeded(rig.chrome())
    await rig.reader.unprepareAll()
    #expect(rig.enhanced == [true, false])
}
