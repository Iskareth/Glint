//  AppOverridesTests.swift — what Settings may do to the profile table, and
//  only that (THREAT-MODEL T14, M6a D10–D12).
//
//  Each override is narrow-only: an exclusion only adds, `.editOnly` only
//  narrows the spark, `prepareApps: false` only removes a preparation. Every
//  other field of every committed row is compared before and after, because
//  a "narrowing" that rebuilt a row and dropped its insertion strategy or its
//  trusted caret would be a widening somewhere else.

import Foundation
import GlintCore
import Testing
@testable import GlintAccess

/// Every id the committed table resolves differently from the native default,
/// plus one it has never heard of.
private let everyTableID: [String] = {
    let ids = Set(AppProfiles.defaultRows.keys).union(AppProfiles.familyTable.keys)
    return ids.sorted() + ["org.example.unknown"]
}()

@Test func builtInExclusionSurvives() {
    for overrides in [AppOverrides.none, AppOverrides(userExclusions: []),
                      AppOverrides(userExclusions: ["org.example.mine"], sparkPlacement: .editOnly, prepareApps: false)]
    {
        let profiles = AppProfiles().applying(overrides)
        for id in ["com.apple.Passwords", "com.1password.1password", "com.apple.Terminal", "com.iskareth.glint"] {
            let profile = profiles.profile(forBundleID: id)
            #expect(profile.excluded, "\(id) lost its exclusion under \(overrides)")
            #expect(profile.sparkPolicy == .off, "\(id)")
        }
    }
}

@Test func aUserExclusionAddsAndIsCaseFolded() {
    let profiles = AppProfiles().applying(AppOverrides(userExclusions: ["Com.Example.Notes"]))
    #expect(profiles.profile(forBundleID: "com.example.notes").excluded)
    #expect(profiles.profile(forBundleID: "COM.EXAMPLE.NOTES").sparkPolicy == .off)
    #expect(!profiles.profile(forBundleID: "com.apple.TextEdit").excluded)
    // An excluded app's caret is never trusted, whatever its row claims.
    let textEditExcluded = AppProfiles().applying(AppOverrides(userExclusions: ["com.apple.textedit"]))
    #expect(!textEditExcluded.trustsCollapsedRange(forBundleID: "com.apple.TextEdit"))
}

@Test func editOnlyNarrowsReadAndEdit() {
    let readAndEdit = AppProfiles().applying(.none)
    let editOnly = AppProfiles().applying(AppOverrides(sparkPlacement: .editOnly))
    for id in ["com.apple.TextEdit", "com.google.Chrome", "com.tinyspeck.slackmacgap", "org.example.unknown"] {
        #expect(readAndEdit.profile(forBundleID: id).sparkPolicy == .readOnlyAndEditable, "\(id)")
        let narrowed = editOnly.profile(forBundleID: id)
        #expect(narrowed.sparkPolicy == .editableOnly, "\(id)")
        #expect(narrowed.allowsSpark(isEditable: true))
        #expect(!narrowed.allowsSpark(isEditable: false))
    }
}

@Test func editOnlyNeverWidensOff() {
    // The committed table: an excluded row is `.off` and stays `.off`.
    let editOnly = AppProfiles().applying(AppOverrides(sparkPlacement: .editOnly))
    #expect(editOnly.profile(forBundleID: "com.apple.Passwords").sparkPolicy == .off)

    // A row that is already narrower stays exactly as narrow.
    let rows: [String: AppProfile] = [
        "org.example.off": AppProfile(match: "org.example.off", family: .native, sparkPolicy: .off),
        "org.example.edit": AppProfile(match: "org.example.edit", family: .native, sparkPolicy: .editableOnly),
    ]
    let custom = AppProfiles(byBundleID: rows).applying(AppOverrides(sparkPlacement: .editOnly))
    #expect(custom.profile(forBundleID: "org.example.off").sparkPolicy == .off)
    #expect(custom.profile(forBundleID: "org.example.edit").sparkPolicy == .editableOnly)
    // And `.readAndEdit` widens nothing that was narrower.
    let unchanged = AppProfiles(byBundleID: rows).applying(.none)
    #expect(unchanged.profile(forBundleID: "org.example.off").sparkPolicy == .off)
}

@Test func prepareOffRemovesEveryPreparation() {
    let off = AppProfiles().applying(AppOverrides(prepareApps: false))
    let on = AppProfiles().applying(.none)
    let committed = AppProfiles()
    for id in everyTableID {
        #expect(off.profile(forBundleID: id).prepare == .none, "\(id) is still prepared with the switch off")
        #expect(on.profile(forBundleID: id).prepare == committed.profile(forBundleID: id).prepare, "\(id)")
    }
    // The family defaults themselves, for an id no row names: Figma is
    // Electron by family alone, a Chromium id with no row takes the default.
    #expect(on.profile(forBundleID: "com.figma.desktop").prepare == .axManualAccessibility)
    #expect(off.profile(forBundleID: "com.figma.desktop").prepare == .none)
    #expect(on.profile(forBundleID: "com.google.Chrome").prepare == .axEnhancedUserInterface)
    #expect(off.profile(forBundleID: "com.google.Chrome").prepare == .none)
    #expect(off.profile(forBundleID: "com.tinyspeck.slackmacgap").prepare == .none)
}

/// The switch can only take a preparation away: on, every app is prepared
/// exactly as its row says and no app its row leaves alone.
@Test func prepareOnAddsNothing() {
    let on = AppProfiles().applying(AppOverrides(prepareApps: true))
    #expect(on.profile(forBundleID: "com.apple.Safari").prepare == .none)
    #expect(on.profile(forBundleID: "com.apple.TextEdit").prepare == .none)
}

@Test func overridesTouchNothingElse() {
    let committed = AppProfiles()
    let combinations = [
        AppOverrides.none,
        AppOverrides(sparkPlacement: .editOnly),
        AppOverrides(prepareApps: false),
        AppOverrides(sparkPlacement: .editOnly, prepareApps: false),
    ]
    for overrides in combinations {
        let applied = committed.applying(overrides)
        for id in everyTableID {
            let before = committed.profile(forBundleID: id)
            let after = applied.profile(forBundleID: id)
            #expect(after.match == before.match, "\(id)")
            #expect(after.family == before.family, "\(id)")
            #expect(after.readerChain == before.readerChain, "\(id)")
            #expect(after.gestureOnlySpark == before.gestureOnlySpark, "\(id)")
            #expect(after.insertion == before.insertion, "\(id)")
            #expect(after.reReadBeforeApply == before.reReadBeforeApply, "\(id)")
            #expect(after.postInsertFixups == before.postInsertFixups, "\(id)")
            #expect(after.restoreDelay == before.restoreDelay, "\(id)")
            #expect(after.valueIsNotTheField == before.valueIsNotTheField, "\(id)")
            #expect(after.trustsCollapsedRange == before.trustsCollapsedRange, "\(id)")
            #expect(after.promptHints == before.promptHints, "\(id)")
            #expect(after.excluded == before.excluded, "\(id)")
            #expect(applied.trustsCollapsedRange(forBundleID: id) == committed.trustsCollapsedRange(forBundleID: id),
                    "\(id)")
            if overrides.prepareApps {
                #expect(after.prepare == before.prepare, "\(id)")
            }
            if overrides.sparkPlacement == .readAndEdit {
                #expect(after.sparkPolicy == before.sparkPolicy, "\(id)")
            }
        }
    }
}

/// Try it's helper is an ordinary app to every guard (D29): if it were
/// excluded, the spark would never appear in it and Try it would fail in
/// silence. Production values throughout — `GuardRail`'s list and the
/// committed table — never a copy of them.
@Test func thePracticeHelperIsNeverExcludedByDefault() {
    #expect(!GuardRail.alwaysExcluded.contains(GlintBundleID.practice))
    #expect(!GuardRail.alwaysExcluded.contains(GlintBundleID.practice.lowercased()))
    let profile = AppProfiles().profile(forBundleID: GlintBundleID.practice)
    #expect(!profile.excluded)
    #expect(profile.allowsSpark(isEditable: true))
    #expect(profile.allowsSpark(isEditable: false))
    #expect(!AppProfiles().applying(.none).profile(forBundleID: GlintBundleID.practice).excluded)
    // Glint itself is the opposite, and by the same list.
    #expect(GuardRail.alwaysExcluded.contains(GlintBundleID.app))
}
