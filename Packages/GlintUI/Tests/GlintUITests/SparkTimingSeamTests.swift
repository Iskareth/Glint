//  SparkTimingSeamTests.swift — the spark sliders' defaults are today's motion
//  tokens, and the spark window reads its stay from a property Settings can
//  set (D9).

import GlintCore
import Testing
@testable import GlintUI

@Test func theDefaultTimingIsTheMotionTokens() {
    #expect(SparkTiming.default.delay == .milliseconds(Int((Tokens.Motion.sparkDwell * 1_000).rounded())))
    #expect(SparkTiming.default.stay == .milliseconds(Int((Tokens.Motion.sparkAutoDismiss * 1_000).rounded())))
}

/// Read through a controller that is never shown: building one orders
/// nothing on screen.
@MainActor
@Test func autoDismissAfterDefaultsToTheToken() {
    let spark = SparkWindowController()
    #expect(spark.autoDismissAfter == .seconds(Tokens.Motion.sparkAutoDismiss))
    #expect(spark.autoDismissAfter == SparkTiming.default.stay)
    #expect(!spark.isVisible)

    spark.autoDismissAfter = SparkTiming(delayMilliseconds: 300, stayMilliseconds: 6_500).stay
    #expect(spark.autoDismissAfter == .milliseconds(6_500))
}
