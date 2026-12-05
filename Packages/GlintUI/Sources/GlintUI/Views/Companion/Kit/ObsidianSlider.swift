//  ObsidianSlider.swift — a value along a range, in steps (DESIGN §13, D9).
//
//  Not in the mockups: the spark's two timing sliders (the delay before it
//  appears, how long it stays) need one. A 4 pt white 14 % track filled white
//  90 % to the value, a 16 pt white 92 % knob with a 1 px black 40 % ring,
//  and the value as a 12 pt readout at the trailing end — uppercase,
//  tabular figures (`300 MS`, `3.0 S`), so the track never moves.
//
//  Every value is snapped to `step` inside `range`, whichever way it arrives:
//  a drag, ← and → with keyboard focus (one step each), or VoiceOver's
//  increment and decrement. The rule is `snapped(_:range:step:)`, a value, so
//  it is tested without a gesture.

import SwiftUI

public struct ObsidianSlider: View {
    @Binding private var value: Double
    private let range: ClosedRange<Double>
    private let step: Double
    private let label: String
    private let readout: (Double) -> String

    /// `readout` writes the value as the trailing text shows it; `label`
    /// names the slider for VoiceOver, and is required: every control carries
    /// an accessibility label (§13.5).
    public init(
        value: Binding<Double>,
        range: ClosedRange<Double>,
        step: Double,
        label: String,
        readout: @escaping (Double) -> String
    ) {
        _value = value
        self.range = range
        self.step = step
        self.label = label
        self.readout = readout
    }

    public var body: some View {
        DesignContextBox { design in
            let tokens = Tokens.Obsidian.Slider.self
            let current = Self.snapped(value, range: range, step: step)
            HStack(spacing: tokens.readoutGap) {
                GeometryReader { geometry in
                    let width = geometry.size.width
                    let travel = max(width - tokens.knob, 0)
                    let knobX = travel * Self.fraction(of: current, in: range)
                    ZStack(alignment: .leading) {
                        Capsule()
                            .fill(tokens.track.color)
                            .frame(height: tokens.trackHeight)
                        Capsule()
                            .fill(tokens.fill.color)
                            .frame(width: knobX + tokens.knob / 2, height: tokens.trackHeight)
                        Circle()
                            .fill(tokens.knobFill.color)
                            .overlay { Circle().strokeBorder(tokens.knobRing.color, lineWidth: tokens.knobRingWidth) }
                            .frame(width: tokens.knob, height: tokens.knob)
                            .offset(x: knobX)
                    }
                    .frame(height: tokens.knob)
                    .frame(maxHeight: .infinity)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0).onChanged { drag in
                        let fraction = travel > 0 ? (drag.location.x - tokens.knob / 2) / travel : 0
                        value = Self.value(at: fraction, in: range, step: step)
                    })
                }
                .frame(height: tokens.knob)
                .obsidianFocusable(Capsule())
                .onMoveCommand { direction in
                    switch direction {
                    case .left: value = Self.stepped(current, by: -1, range: range, step: step)
                    case .right: value = Self.stepped(current, by: 1, range: range, step: step)
                    default: break
                    }
                }
                Text(readout(current))
                    .obsidianType(tokens.readoutSize, .medium, uppercase: true, tabular: true)
                    .foregroundStyle(ObsidianSurface.ink(.strong, on: .panel, design: design))
                    .frame(width: tokens.readoutWidth, alignment: .trailing)
                    .accessibilityHidden(true)
            }
            .accessibilityElement(children: .combine)
            .accessibilityLabel(label)
            .accessibilityValue(readout(current))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: value = Self.stepped(current, by: 1, range: range, step: step)
                case .decrement: value = Self.stepped(current, by: -1, range: range, step: step)
                @unknown default: break
                }
            }
        }
    }

    // MARK: - The rule, as values

    /// `raw` clamped into `range` and snapped to the nearest `step` from its
    /// lower bound.
    public static func snapped(_ raw: Double, range: ClosedRange<Double>, step: Double) -> Double {
        guard raw.isFinite else { return range.lowerBound }
        let clamped = min(max(raw, range.lowerBound), range.upperBound)
        guard step > 0 else { return clamped }
        let steps = ((clamped - range.lowerBound) / step).rounded()
        return min(range.lowerBound + steps * step, range.upperBound)
    }

    /// `count` steps on from `current`, kept inside `range`.
    public static func stepped(_ current: Double, by count: Int, range: ClosedRange<Double>, step: Double) -> Double {
        snapped(snapped(current, range: range, step: step) + Double(count) * step, range: range, step: step)
    }

    /// Where `value` sits along `range`, 0…1.
    public static func fraction(of value: Double, in range: ClosedRange<Double>) -> Double {
        let span = range.upperBound - range.lowerBound
        guard span > 0, value.isFinite else { return 0 }
        return min(max((value - range.lowerBound) / span, 0), 1)
    }

    /// The snapped value at a fraction of the track.
    public static func value(at fraction: Double, in range: ClosedRange<Double>, step: Double) -> Double {
        let clamped = fraction.isFinite ? min(max(fraction, 0), 1) : 0
        return snapped(range.lowerBound + clamped * (range.upperBound - range.lowerBound), range: range, step: step)
    }
}
