//  AppProfilesTests.swift — resolution order, and the measured seed values.
//
//  ARCHITECTURE §6.1: the family is never sniffed at runtime, so what is tested
//  here is the committed table and the three-step lookup that reads it.

import Foundation
import GlintCore
import Testing
@testable import GlintAccess

@Test func anExactBundleIDWinsOverTheFamilyTable() {
    let slack = AppProfiles().profile(forBundleID: "com.tinyspeck.slackmacgap")
    #expect(slack.family == .electron)
    #expect(slack.prepare == .axManualAccessibility)
    #expect(slack.insertion == .paste)
    // Measured 2026-09-20: a trailing newline in the composer sends the message.
    #expect(slack.postInsertFixups.contains(.stripTrailingNewline))
    #expect(slack.promptHints != nil)
}

/// An app's hints keep its formatting and leave style to the skills (owner,
/// 2026-10-07; M9): the style half applies only where no skill says
/// otherwise, in the words the skills' lead uses — M5's "style guide" is
/// gone with the voice.
@Test func theStyleHalfOfAnAppsHintsDefersToTheSkills() throws {
    for id in ["com.tinyspeck.slackmacgap", "com.apple.mail"] {
        let hints = try #require(AppProfiles().profile(forBundleID: id).promptHints, "\(id)")
        #expect(hints.contains("Unless a skill says otherwise, "), "\(id)")
        #expect(!hints.contains("style guide"), "\(id)")
    }
}

@Test func theFamilyTableCatchesTheChromiumBrowsers() {
    let profiles = AppProfiles()
    for id in ["com.google.Chrome", "com.brave.Browser", "com.microsoft.edgemac", "company.thebrowser.Browser"] {
        #expect(profiles.family(forBundleID: id) == .chromium, "\(id)")
        #expect(profiles.profile(forBundleID: id).prepare == .axEnhancedUserInterface, "\(id)")
    }
    #expect(profiles.family(forBundleID: "com.apple.Safari") == .webkit)
    #expect(profiles.profile(forBundleID: "com.apple.Safari").prepare == .none)
}

@Test func anUnknownAppIsNativeAndPastes() {
    let unknown = AppProfiles().profile(forBundleID: "com.example.something-new")
    #expect(unknown.family == .native)
    #expect(unknown.insertion == .paste)
    #expect(!unknown.excluded)
    #expect(unknown.sparkPolicy == .readOnlyAndEditable)
}

@Test func theBundleIDLookupIgnoresCase() {
    #expect(AppProfiles().profile(forBundleID: "COM.TINYSPECK.SLACKMACGAP").family == .electron)
}

@Test func theExcludedAppsAreExcluded() {
    let profiles = AppProfiles()
    for id in ["com.1password.1password", "com.apple.keychainaccess", "com.apple.Terminal",
               "com.googlecode.iterm2", "com.apple.SecurityAgent", "com.iskareth.glint"]
    {
        #expect(profiles.profile(forBundleID: id).excluded, "\(id)")
        #expect(profiles.profile(forBundleID: id).sparkPolicy == .off, "\(id)")
    }
}

@Test func aUserOverrideMayOnlyAddExclusions() {
    let profiles = AppProfiles().excluding(["com.example.private"])
    #expect(profiles.profile(forBundleID: "com.example.private").excluded)
    #expect(profiles.profile(forBundleID: "com.example.private").sparkPolicy == .off)
    // And it does not un-exclude anything.
    #expect(profiles.profile(forBundleID: "com.1password.1password").excluded)
}

@Test func theClipboardStrategiesAreNeverPartOfThePassiveChain() {
    // PLAN §4.6 step 3: menu-Copy and ⌘C are explicit-invocation only.
    //
    // `SelectionReader.read` iterates `passiveChain` on the passive path, so
    // this shape *is* the enforcement — which is what the comment here used to
    // claim while nothing read the property. `aPassiveReadStaysOffTheClipboard
    // EvenWithoutTheGuards` is the other half: it removes the per-case guards'
    // job and shows the chain alone still holds.
    for profile in [AppProfiles().profile(forBundleID: "com.tinyspeck.slackmacgap"),
                    AppProfiles().profile(forBundleID: "com.example.new")]
    {
        #expect(profile.readerChain.contains(.menuCopy))
        #expect(!profile.passiveChain.contains(.menuCopy))
        #expect(!profile.passiveChain.contains(.commandC))
        #expect(profile.passiveChain == [.axSelectedText, .textMarkerRange])
    }
}

@Test func theSparkPolicyDecidesWhereASparkMayAppear() {
    let both = AppProfile(match: nil, family: .native, sparkPolicy: .readOnlyAndEditable)
    let editableOnly = AppProfile(match: nil, family: .native, sparkPolicy: .editableOnly)
    let off = AppProfile(match: nil, family: .native, sparkPolicy: .off)

    #expect(both.allowsSpark(isEditable: false))
    #expect(both.allowsSpark(isEditable: true))
    #expect(!editableOnly.allowsSpark(isEditable: false))
    #expect(editableOnly.allowsSpark(isEditable: true))
    #expect(!off.allowsSpark(isEditable: false))
    #expect(!off.allowsSpark(isEditable: true))
}

@Test func onlyProfilesThatAskForItStripATrailingNewline() {
    let slack = AppProfiles().profile(forBundleID: "com.tinyspeck.slackmacgap")
    let plain = AppProfiles().profile(forBundleID: "com.example.editor")
    #expect(slack.fixUp("hello\n\n") == "hello")
    #expect(plain.fixUp("hello\n\n") == "hello\n\n")
    // And it never eats an interior line break.
    #expect(slack.fixUp("one\ntwo") == "one\ntwo")
}

/// PLAN §4.7 *allows* an AX set in TextEdit, Notes and Mail. It is used only
/// where it has been measured, which is TextEdit (APP-COMPAT §8, 2026-09-20).
/// Notes and Mail were never write-tested, and the first end-to-end attempt in
/// Notes (M1) could not write at all — and `.axSet` has no fallback, so a
/// refusal there leaves the user with no way to apply the answer.
@Test func theAXSetAllowListIsOnlyTheAppItWasMeasuredIn() {
    let profiles = AppProfiles()
    #expect(profiles.profile(forBundleID: "com.apple.textedit").insertion == .axSet)
    for id in ["com.apple.notes", "com.apple.mail"] {
        #expect(profiles.profile(forBundleID: id).insertion == .paste, "\(id)")
    }
    // Everything the plan names as a liar pastes instead (APP-COMPAT Q8).
    for id in ["com.microsoft.vscode", "com.google.Chrome", "com.tinyspeck.slackmacgap"] {
        #expect(profiles.profile(forBundleID: id).insertion == .paste, "\(id)")
    }
}

// MARK: - The trusted caret (DESIGN decision L9)

/// TextEdit and Notes, whatever case the app reports its id in — and nothing
/// else in the shipped table: Mail is native and unmeasured, and every web
/// area reports a stale or collapsed range.
@Test func theTrustedCaretIsTheAllowListOnly() {
    let profiles = AppProfiles()
    #expect(AppProfiles.trustedCaretApps == ["com.apple.textedit", "com.apple.notes"])
    for id in ["com.apple.TextEdit", "com.apple.Notes", "COM.APPLE.TEXTEDIT"] {
        #expect(profiles.trustsCollapsedRange(forBundleID: id), "\(id)")
    }
    for id in ["com.apple.mail", "com.google.Chrome", "com.tinyspeck.slackmacgap", "com.microsoft.VSCode",
               "com.apple.Safari", "com.anthropic.claudefordesktop", "com.example.native-editor"]
    {
        #expect(!profiles.trustsCollapsedRange(forBundleID: id), "\(id)")
    }
}

/// THREAT-MODEL T14: a row may narrow the allow-list and never widen it — not
/// a row for an unlisted app, not a family default, and not a row keyed under
/// one id whose `match` names a listed app.
@Test func aRowCannotWidenTheTrustedCaret() {
    let claims = AppProfile(match: "com.example.editor", family: .native, trustsCollapsedRange: true)
    let impostor = AppProfile(match: "com.apple.textedit", family: .native, trustsCollapsedRange: true)
    let trustingNative = AppProfile(match: nil, family: .native, trustsCollapsedRange: true)
    let profiles = AppProfiles(
        byBundleID: ["com.example.editor": claims, "com.apple.mail": impostor],
        byFamily: [.native: trustingNative]
    )

    // The rows really do claim it...
    #expect(profiles.profile(forBundleID: "com.example.editor").trustsCollapsedRange)
    #expect(profiles.profile(forBundleID: "com.apple.mail").trustsCollapsedRange)
    #expect(profiles.profile(forBundleID: "com.example.unlisted").trustsCollapsedRange)
    // ...and none of them is trusted.
    for id in ["com.example.editor", "com.apple.mail", "com.example.unlisted"] {
        #expect(!profiles.trustsCollapsedRange(forBundleID: id), "\(id)")
    }
}

@Test func aRowOrAnExclusionMayNarrowTheTrustedCaret() {
    let untrusting = AppProfile(match: "com.apple.textedit", family: .native, insertion: .axSet)
    #expect(!AppProfiles(byBundleID: ["com.apple.textedit": untrusting])
        .trustsCollapsedRange(forBundleID: "com.apple.TextEdit"))
    #expect(!AppProfiles().excluding(["com.apple.Notes"]).trustsCollapsedRange(forBundleID: "com.apple.notes"))
    // The other listed app is untouched by either.
    #expect(AppProfiles().excluding(["com.apple.Notes"]).trustsCollapsedRange(forBundleID: "com.apple.TextEdit"))
}

@Test func noProfileIsGestureOnlyAnyMore() {
    // The 80 ms race of PLAN §4.6 step 4 replaced the Chromium gesture-only
    // rule on 2026-09-20.
    let profiles = AppProfiles()
    for id in ["com.google.Chrome", "com.tinyspeck.slackmacgap", "com.apple.Safari", "com.example.new"] {
        #expect(!profiles.profile(forBundleID: id).gestureOnlySpark, "\(id)")
    }
}

// MARK: - The exclusion list is not the table's to relax

/// The profile table is a dictionary assembled by assignment, so a later row
/// for the same bundle id wins. A contributor recording an APP-COMPAT
/// measurement appends a Bitwarden row, `excluded` silently becomes false, and
/// Glint reads selections out of a password vault — with every test passing.
/// The table's own comment claimed this was "not overridable towards
/// permissive" and nothing enforced it, so the list moved to `GuardRail`.
@Test func aProfileRowCannotUnexcludeABuiltInApp() {
    let permissive = AppProfile(match: "com.bitwarden.desktop", family: .electron,
                                insertion: .paste, excluded: false)
    let profiles = AppProfiles(byBundleID: ["com.bitwarden.desktop": permissive])
    let guardRail = GuardRail(probe: FakeSecureInput(), ownPID: 999)
    let target = SelectionTarget(pid: 42, bundleID: "com.bitwarden.desktop", appName: "Bitwarden",
                                 mouseUpPoint: nil, trigger: .gesture)

    // The table really does hand back the permissive row...
    #expect(profiles.profile(forBundleID: "com.bitwarden.desktop").excluded == false)
    // ...and the guard refuses anyway.
    let refusal = guardRail.beforeAnyRead(target: target,
                                          profile: profiles.profile(forBundleID: "com.bitwarden.desktop"),
                                          isTrusted: true)
    #expect(refusal == .excludedApp(bundleID: "com.bitwarden.desktop", appName: "Bitwarden"))
}

@Test func everyBuiltInExclusionIsRefusedWhateverTheTableSays() {
    let guardRail = GuardRail(probe: FakeSecureInput(), ownPID: 999)
    // An empty table: no row says anything about any of these.
    let bare = AppProfiles(byBundleID: [:])
    for id in GuardRail.alwaysExcluded {
        let target = SelectionTarget(pid: 42, bundleID: id, appName: "App",
                                     mouseUpPoint: nil, trigger: .gesture)
        let refusal = guardRail.beforeAnyRead(target: target,
                                              profile: bare.profile(forBundleID: id), isTrusted: true)
        #expect(refusal != nil, "\(id) was not refused")
    }
}

/// Case is not the user's problem: bundle ids are compared lowercased
/// everywhere else in this module.
@Test func aBuiltInExclusionMatchesWhateverCaseTheAppReports() {
    let guardRail = GuardRail(probe: FakeSecureInput(), ownPID: 999)
    let target = SelectionTarget(pid: 42, bundleID: "COM.AGILEBITS.OnePassword7",
                                 appName: "1Password", mouseUpPoint: nil, trigger: .gesture)
    #expect(guardRail.beforeAnyRead(target: target, profile: AppProfiles.nativeDefault,
                                    isTrusted: true) != nil)
}
