//  Appearance.swift — Settings › Appearance's two values (M10a; PLAN §4.9,
//  DESIGN decisions 300–309): how clear the glass is, and Glint's own text
//  size. Stored through the one key table (`GlintPreferenceKey`), read
//  through `PreferenceStore`, and never content.

import Foundation

/// How clear the popover's glass is (owner, 2026-11-17: Clear by default).
/// Each step is the blurred glass under one even black tint, 28 / 48 / 68 %,
/// set by the owner's eye (2026-11-23; GlintUI's `GlassDarkening`); nothing
/// is drawn behind text. Reduce Transparency and Increase Contrast make it
/// solid whatever is chosen.
public enum GlassClearness: String, CaseIterable, Sendable {
    case clear, balanced, frosted

    public static let `default`: GlassClearness = .clear
}

/// Glint's own text size, 80 % to 160 % in fixed steps, 100 % by default
/// (owner, 2026-11-12). ⌘+ and ⌘− step it, ⌘0 puts it back; it is kept
/// across openings. A stored value off the ladder snaps to the nearest step,
/// and one out of range is clamped, so a damaged key costs only the size.
public struct TextScale: Sendable, Equatable, Hashable, Comparable {
    /// The ladder, in percent — the browser's own shape, finer near 100 %.
    public static let steps: [Int] = [80, 90, 100, 110, 125, 140, 160]
    public static let standard = TextScale(percent: 100)
    public static let smallest = TextScale(percent: 80)
    public static let largest = TextScale(percent: 160)

    /// Always one of `steps`.
    public let percent: Int

    /// The step nearest `percent`, clamped to the ladder; a tie goes to the
    /// smaller step.
    public init(percent: Int) {
        let clamped = min(max(percent, Self.steps[0]), Self.steps[Self.steps.count - 1])
        self.percent = Self.steps.min { abs($0 - clamped) < abs($1 - clamped) } ?? 100
    }

    /// The factor a size is multiplied by: 0.8 … 1.6.
    public var factor: Double { Double(percent) / 100 }

    /// One step larger (⌘+), or the same at the top.
    public var larger: TextScale { step(1) }
    /// One step smaller (⌘−), or the same at the bottom.
    public var smaller: TextScale { step(-1) }

    public var isLargest: Bool { self == Self.largest }
    public var isSmallest: Bool { self == Self.smallest }

    private func step(_ by: Int) -> TextScale {
        guard let index = Self.steps.firstIndex(of: percent) else { return self }
        let next = min(max(index + by, 0), Self.steps.count - 1)
        return TextScale(percent: Self.steps[next])
    }

    public static func < (lhs: TextScale, rhs: TextScale) -> Bool { lhs.percent < rhs.percent }
}
