import Testing
import Foundation
@testable import GlintCore

// The declared capability set is the thing G1 asserts against. If a profile is
// ever added with a non-empty set, that is a milestone decision — this test
// exists so it cannot happen by accident in a refactor.
@Test func readOnlyProfileDeclaresNoCapabilities() {
    #expect(EngineProfile.readOnly.expectedTools.isEmpty)
    #expect(EngineProfile.readOnly.expectedServers.isEmpty)
}

/// M8 adds the act profile, payload-free: the binding travels in the act
/// session's own request value (GlintEngines' `ActRequest`), never in
/// `Request` and never in a warm-process key (M8's act-mode threat-model
/// review, P10). Nothing else may be added by accident.
@Test func exactlyTwoProfilesShipReadOnlyAndAct() {
    #expect(EngineProfile.allCases == [.readOnly, .act])
    #expect(EngineProfile.readOnly.rawValue == "readOnly")
    #expect(EngineProfile.act.rawValue == "act")
}

/// The act profile's tool and server are per binding, asserted by the act
/// invariant against the binding — never a set the profile declares, so a
/// Read-mode check handed `.act` can never pass on its account.
@Test func actProfileDeclaresNothingOfItsOwn() {
    #expect(EngineProfile.act.expectedTools.isEmpty)
    #expect(EngineProfile.act.expectedServers.isEmpty)
    #expect(EngineProfile.act.isCheckedByActInvariantOnly)
    #expect(!EngineProfile.readOnly.isCheckedByActInvariantOnly)
}

// Error routing is the only behaviour the UI derives from Kind, so it is worth
// pinning: quota problems offer the other engine, setup problems go to
// onboarding, and nothing does both.
@Test func errorKindsRouteToExactlyOnePlace() {
    let kinds: [EngineError.Kind] = [
        .notInstalled, .notSignedIn, .noPlanAccess, .rateLimit, .overloaded,
        .billing, .authFailed, .invariantFailed, .processDied, .protocolDrift,
        .cliChanged, .toolInAnswer, .managed, .busy, .emptyResult, .timedOut,
    ]
    for kind in kinds {
        #expect(!(kind.offersOtherEngine && kind.routesToOnboarding), "\(kind) routes two ways")
    }
    #expect(EngineError.Kind.rateLimit.offersOtherEngine)
    #expect(EngineError.Kind.notSignedIn.routesToOnboarding)
    #expect(!EngineError.Kind.busy.offersOtherEngine)
}

@Test func selectionWithOnlyWhitespaceHasNoText() {
    let blank = Selection(
        text: "   \n\t ", range: nil, bounds: nil, isEditable: false, pid: 1,
        bundleID: "com.example", windowTitle: nil, boundsSource: .windowCentre,
        strategyUsed: .none
    )
    #expect(!blank.hasText)
}

// PLAN §3.3: Return means different things per mode, and the view must not
// decide it.
@Test func modesMapToTheirPrimaryAction() {
    #expect(Mode.edit.primaryAction == .replace)
    #expect(Mode.compose.primaryAction == .insertAtCaret)
    #expect(Mode.read.primaryAction == .copy)
    #expect(Mode.ask.primaryAction == .copy)
}

// "The other engine" is a fact about the set. Pinned because a two-case
// ternary duplicated across modules is what silently becomes wrong when a
// third engine arrives.
@Test func everyEngineHasADistinctOther() {
    for id in EngineID.allCases {
        #expect(id.other != id)
        #expect(id.other.other == id)
    }
}
