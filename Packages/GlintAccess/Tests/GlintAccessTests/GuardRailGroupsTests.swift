//  GuardRailGroupsTests.swift — the excluded apps as named groups, compared
//  case-folded (PLAN §4.6 step 5, §3.11 constraint 6).

import Foundation
import GlintCore
import Testing
@testable import GlintAccess

@Test func theGroupsMakeUpTheWholeList() {
    let union = GuardRail.passwordManagers.union(GuardRail.terminals).union(GuardRail.system).union(GuardRail.glint)
    #expect(union == GuardRail.alwaysExcluded)
    #expect(GuardRail.passwordManagers.isDisjoint(with: GuardRail.terminals))
    #expect(GuardRail.alwaysExcluded.contains("com.apple.passwords"), "macOS 15's Passwords app")
    // Its menu-bar extra is a process of its own, with its own id
    // (`Passwords.app/Contents/Library/LoginItems/PasswordsMenuBarExtra.app`,
    // read on macOS 15.7.7).
    #expect(GuardRail.passwordManagers.contains("com.apple.passwords.menubarextra"))
    #expect(GuardRail.passwordManagers.contains("com.apple.keychainaccess"))
    #expect(GuardRail.system == ["com.apple.securityagent", "com.apple.loginwindow"])
    #expect(GuardRail.glint == ["com.iskareth.glint"])
}

/// Consumers compare `bundleID.lowercased()`, so the list must be lowercase.
@Test func everyExcludedIDIsLowercase() {
    for id in GuardRail.alwaysExcluded {
        #expect(id == id.lowercased(), "\(id)")
    }
}

/// Real bundle ids are mixed case; the guard refuses them as they are
/// reported, with nothing in the profile table to help.
@Test(arguments: ["com.apple.Passwords", "com.apple.Passwords.MenuBarExtra", "com.apple.Terminal",
                  "com.apple.SecurityAgent", "com.apple.keychainaccess"])
func mixedCaseIDsAreRefusedBeforeAnyRead(bundleID: String) {
    let guardRail = GuardRail(probe: FakeSecureInput(), ownPID: 999)
    let bare = AppProfiles(byBundleID: [:])
    let target = SelectionTarget(pid: 42, bundleID: bundleID, appName: "App", mouseUpPoint: nil, trigger: .explicit)
    let refusal = guardRail.beforeAnyRead(target: target, profile: bare.profile(forBundleID: bundleID),
                                          isTrusted: true)
    #expect(refusal == .excludedApp(bundleID: bundleID, appName: "App"))
}
