//  TrustPollPolicyTests.swift — how often Glint asks for the grant (D19).

import Testing
@testable import GlintUI

@Test func thePollFollowsWhatTheUserSees() {
    #expect(TrustPollPolicy.interval(trusted: false, permissionsOnScreen: true, windowOnScreen: true) == .seconds(1))
    #expect(TrustPollPolicy.interval(trusted: false, permissionsOnScreen: false, windowOnScreen: true) == .seconds(2))
    #expect(TrustPollPolicy.interval(trusted: false, permissionsOnScreen: false, windowOnScreen: false)
        == .seconds(10))
}

@Test func thereIsNoPollOnceTrusted() {
    for permissions in [false, true] {
        for window in [false, true] {
            #expect(TrustPollPolicy.interval(trusted: true, permissionsOnScreen: permissions, windowOnScreen: window)
                == nil)
        }
    }
}
