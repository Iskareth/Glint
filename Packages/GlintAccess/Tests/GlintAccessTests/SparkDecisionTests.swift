//  SparkDecisionTests.swift — "spark appears", M2's first acceptance clause.
//
//  Before `SparkDecision.decide` existed, nothing in the repository made a
//  spark appear: the rule was a `switch` inside `Coordinator` [App], which has
//  no test target. Two one-line mutations passed the entire suite — never
//  showing a spark at all, and never showing one in a cold app. These are the
//  tests that now fail for each.

import CoreGraphics
import Foundation
import GlintCore
import Testing
@testable import GlintAccess

private func target(bundleID: String = "com.apple.textedit") -> SelectionTarget {
    SelectionTarget(pid: 42, bundleID: bundleID, appName: "TextEdit",
                    mouseUpPoint: CGPoint(x: 100, y: 200),
                    pointerEvidence: .selectionEndpoint, trigger: .gesture)
}

private func selection(_ text: String, isEditable: Bool = true) -> Selection {
    Selection(text: text, range: nil, bounds: CGRect(x: 0, y: 0, width: 80, height: 16),
              isEditable: isEditable, pid: 42, bundleID: "com.apple.textedit",
              windowTitle: nil, boundsSource: .selectionBounds, strategyUsed: .axSelectedText)
}

// MARK: - It appears

@Test func aReadThatFoundTextShowsTheSpark() {
    let decision = SparkDecision.decide(profile: AppProfiles.nativeDefault, target: target(),
                                        outcome: .text(selection("the selection")))
    #expect(decision == SparkDecision.show(selection("the selection")))
}

/// PLAN §4.6 step 4: a read that exceeds the 80 ms budget shows the spark on
/// the gesture alone and reads on click. Notes measured 183 ms and 304 ms on
/// first touch (APP-COMPAT §8), so this is the *normal* path in a cold app —
/// and §3.1 principle 2, a spark in under 100 ms, is what it buys.
@Test func aReadThatExceededItsBudgetStillShowsTheSpark() {
    let empty = selection("", isEditable: true)
    let decision = SparkDecision.decide(profile: AppProfiles.nativeDefault, target: target(),
                                        outcome: .budgetExceeded(empty))
    #expect(decision.selection != nil)
}

/// A `gestureOnlySpark` profile takes no read at all, which is not the same as
/// a read that found nothing: the first shows a spark, the second must not.
@Test func aGestureOnlyProfileShowsTheSparkWithNoReadTaken() {
    let decision = SparkDecision.decide(profile: AppProfiles.nativeDefault, target: target(), outcome: nil)
    #expect(decision.selection?.text == "")
    #expect(decision.selection?.bounds != nil)   // anchored at the mouse-up point
}

// MARK: - It does not

/// "The case that keeps the spark honest, and the common case in a warm app"
/// (PLAN §4.6 step 4). A spark over content Glint could not read is a promise
/// it cannot keep.
@Test func aReadThatAnsweredEmptyInsideItsBudgetShowsNoSpark() {
    let decision = SparkDecision.decide(profile: AppProfiles.nativeDefault, target: target(),
                                        outcome: .empty(selection("")))
    #expect(decision == SparkDecision.hide(.readAnsweredEmpty))
}

/// PLAN §4.6 step 5: failing a guard means no spark, silently. A spark over a
/// password field is a visible reaction to a password field, which is the thing
/// the guard exists to prevent — the refusal must reach the decision, not just
/// the read.
@Test func everyBlockingGuardShowsNoSpark() {
    for refusal in [ReadRefusal.secureInput, .secureField, .ownWindow, .notTrusted] {
        let decision = SparkDecision.decide(profile: AppProfiles.nativeDefault, target: target(),
                                            outcome: .blocked(refusal, selection("")))
        #expect(decision == SparkDecision.hide(.blocked(refusal)))
    }
}

@Test func anExcludedAppShowsNoSpark() {
    let refusal = ReadRefusal.excludedApp(bundleID: "com.agilebits.onepassword7", appName: "1Password")
    let decision = SparkDecision.decide(profile: AppProfiles.nativeDefault, target: target(),
                                        outcome: .blocked(refusal, selection("")))
    #expect(decision == SparkDecision.hide(.blocked(refusal)))
}

// MARK: - The profile has the last word

@Test func anEditableOnlyProfileShowsNoSparkOverReadOnlyText() {
    let profile = AppProfile(match: "com.example.app", family: .native,
                             sparkPolicy: .editableOnly, insertion: .paste)
    let readOnly = SparkDecision.decide(profile: profile, target: target(),
                                        outcome: .text(selection("received mail", isEditable: false)))
    #expect(readOnly == SparkDecision.hide(.profileDisallows))

    let editable = SparkDecision.decide(profile: profile, target: target(),
                                        outcome: .text(selection("my draft", isEditable: true)))
    #expect(editable.selection != nil)
}

@Test func aProfileWithTheSparkOffNeverShowsOne() {
    let profile = AppProfile(match: "com.example.app", family: .native,
                             sparkPolicy: .off, insertion: .paste)
    for outcome in [PassiveReadOutcome.text(selection("anything")),
                    .budgetExceeded(selection("")),
                    nil] as [PassiveReadOutcome?]
    {
        #expect(SparkDecision.decide(profile: profile, target: target(), outcome: outcome)
            == SparkDecision.hide(.profileDisallows))
    }
}
