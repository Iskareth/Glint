//  SparkTimingTests.swift — D9's ranges and steps, which every reader of a
//  stored or slid value goes through.

import Testing
@testable import GlintCore

@Test func defaultIsThreeHundredAndThree() {
    #expect(SparkTiming.default.delayMilliseconds == 300)
    #expect(SparkTiming.default.stayMilliseconds == 3_000)
    #expect(SparkTiming.default.delay == .milliseconds(300))
    #expect(SparkTiming.default.stay == .seconds(3))
}

@Test func theDelayClampsAtBothEnds() {
    #expect(SparkTiming(delayMilliseconds: 0, stayMilliseconds: 3_000).delayMilliseconds == 150)
    #expect(SparkTiming(delayMilliseconds: -40, stayMilliseconds: 3_000).delayMilliseconds == 150)
    #expect(SparkTiming(delayMilliseconds: 1_001, stayMilliseconds: 3_000).delayMilliseconds == 1_000)
    #expect(SparkTiming(delayMilliseconds: .max, stayMilliseconds: 3_000).delayMilliseconds == 1_000)
}

@Test func theStayClampsAtBothEnds() {
    #expect(SparkTiming(delayMilliseconds: 300, stayMilliseconds: 1_999).stayMilliseconds == 2_000)
    #expect(SparkTiming(delayMilliseconds: 300, stayMilliseconds: .min).stayMilliseconds == 2_000)
    #expect(SparkTiming(delayMilliseconds: 300, stayMilliseconds: 10_001).stayMilliseconds == 10_000)
    #expect(SparkTiming(delayMilliseconds: 300, stayMilliseconds: 60_000).stayMilliseconds == 10_000)
}

@Test func valuesSnapToTheStep() {
    #expect(SparkTiming(delayMilliseconds: 324, stayMilliseconds: 3_000).delayMilliseconds == 300)
    #expect(SparkTiming(delayMilliseconds: 325, stayMilliseconds: 3_000).delayMilliseconds == 350)
    #expect(SparkTiming(delayMilliseconds: 999, stayMilliseconds: 3_000).delayMilliseconds == 1_000)
    #expect(SparkTiming(delayMilliseconds: 300, stayMilliseconds: 3_249).stayMilliseconds == 3_000)
    #expect(SparkTiming(delayMilliseconds: 300, stayMilliseconds: 3_250).stayMilliseconds == 3_500)
    #expect(SparkTiming(delayMilliseconds: 300, stayMilliseconds: 9_900).stayMilliseconds == 10_000)
}

@Test func everyValueIsOneTheSliderCanShow() {
    for delay in stride(from: -100, through: 1_200, by: 7) {
        let timing = SparkTiming(delayMilliseconds: delay, stayMilliseconds: 3_000)
        #expect(SparkTiming.delayRange.contains(timing.delayMilliseconds))
        #expect((timing.delayMilliseconds - SparkTiming.delayRange.lowerBound) % SparkTiming.delayStep == 0)
    }
    for stay in stride(from: 0, through: 12_000, by: 37) {
        let timing = SparkTiming(delayMilliseconds: 300, stayMilliseconds: stay)
        #expect(SparkTiming.stayRange.contains(timing.stayMilliseconds))
        #expect((timing.stayMilliseconds - SparkTiming.stayRange.lowerBound) % SparkTiming.stayStep == 0)
    }
}
