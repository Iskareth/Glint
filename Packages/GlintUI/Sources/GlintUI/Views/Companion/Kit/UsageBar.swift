//  UsageBar.swift — how much of a limit is used, under the usage line
//  (DESIGN §13).
//
//  Not in the mockups (the AI pane is not drawn there); the research's
//  Obsidian sketch puts a 2 pt white 85 % bar under the uppercase usage line
//  on a white 14 % track. It is the line's picture, not its words: the line
//  says the number, so the bar is hidden from VoiceOver.

import SwiftUI

public struct UsageBar: View {
    private let fraction: Double

    /// `fraction` is clamped to 0…1; anything that is not a number draws an
    /// empty bar.
    public init(fraction: Double) {
        self.fraction = fraction
    }

    public var body: some View {
        let tokens = Tokens.Obsidian.Usage.self
        let filled = Self.clamped(fraction)
        GeometryReader { geometry in
            ZStack(alignment: .leading) {
                Capsule().fill(tokens.track.color)
                Capsule()
                    .fill(tokens.fill.color)
                    .frame(width: geometry.size.width * filled)
            }
        }
        .frame(height: tokens.barHeight)
        .accessibilityHidden(true)
    }

    /// The share of the bar that is filled.
    public static func clamped(_ fraction: Double) -> Double {
        fraction.isFinite ? min(max(fraction, 0), 1) : 0
    }
}
