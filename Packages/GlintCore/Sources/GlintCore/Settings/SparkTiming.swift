//  SparkTiming.swift — the two spark sliders of Settings › General (PLAN §3.7,
//  owner 2026-10-10; D9).
//
//  - **The delay** is the pointer rest before the spark appears — DESIGN
//    §7.2's `motion.sparkDwell`, applied to `SelectionObserver.setDwell`
//    [Access]. Under 150 ms the spark fires mid-gesture; 1,000 ms stays well
//    under the observer's 5 s `dwellCap`.
//  - **The stay** is how long the spark waits for the user before it goes —
//    `motion.sparkAutoDismiss`, applied to `SparkWindowController
//    .autoDismissAfter` [UI]. Under 2 s it is hard to reach.
//
//  Both are whole milliseconds on a fixed step, so a value is always one the
//  slider can show. A value from anywhere — the store, a hand-edited
//  `defaults write`, a test — is **clamped, then snapped** by the one
//  initialiser, so no reader has to remember to.

public struct SparkTiming: Sendable, Equatable {
    public let delayMilliseconds: Int
    public let stayMilliseconds: Int

    public static let delayRange = 150 ... 1_000
    public static let delayStep = 50
    public static let stayRange = 2_000 ... 10_000
    public static let stayStep = 500

    /// 300 ms and 3 s: today's `Tokens.Motion.sparkDwell` and
    /// `sparkAutoDismiss` (`SparkTimingSeamTests` [UI] holds them equal).
    public static let `default` = SparkTiming(delayMilliseconds: 300, stayMilliseconds: 3_000)

    /// Clamps each value into its range, then snaps it to the nearest step
    /// (a half step rounds up).
    public init(delayMilliseconds: Int, stayMilliseconds: Int) {
        self.delayMilliseconds = Self.fit(delayMilliseconds, into: Self.delayRange, step: Self.delayStep)
        self.stayMilliseconds = Self.fit(stayMilliseconds, into: Self.stayRange, step: Self.stayStep)
    }

    public var delay: Duration { .milliseconds(delayMilliseconds) }
    public var stay: Duration { .milliseconds(stayMilliseconds) }

    /// Clamp, then snap. The ranges' ends lie on their steps, so a snapped
    /// value never leaves its range; the second clamp says so rather than
    /// relying on it.
    static func fit(_ value: Int, into range: ClosedRange<Int>, step: Int) -> Int {
        let clamped = min(max(value, range.lowerBound), range.upperBound)
        let steps = (clamped - range.lowerBound + step / 2) / step
        let snapped = range.lowerBound + steps * step
        return min(max(snapped, range.lowerBound), range.upperBound)
    }
}
