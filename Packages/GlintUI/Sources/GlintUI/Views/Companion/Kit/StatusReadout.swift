//  StatusReadout.swift — a live status, as an instrument would show it
//  (DESIGN §13, D39).
//
//  A 6 pt dot and an uppercase, tabular 10.5 pt readout at the layer's quiet
//  ink: `● CLAUDE CODE CLI · DETECTED`. The dot is a shape, so the state never
//  rests on brightness alone (DESIGN §10, colour independence) — and the words
//  say it too:
//
//    · detected — filled white 92 % with a glow;
//    · missing — a white 66 % ring;
//    · checking — the same ring, dashed. It does not spin: nothing in the
//      companion loops (DESIGN §7).

import SwiftUI

public enum StatusReadoutState: Sendable, Equatable {
    case detected, missing, checking
}

public struct StatusReadout: View {
    private let state: StatusReadoutState
    private let text: String
    private let layer: ObsidianLayer

    /// `layer` is the surface the readout sits on: the base on Welcome, a
    /// panel on an engine card.
    public init(_ state: StatusReadoutState, text: String, on layer: ObsidianLayer = .base) {
        self.state = state
        self.text = text
        self.layer = layer
    }

    public var body: some View {
        DesignContextBox { design in
            let tokens = Tokens.Obsidian.Readout.self
            HStack(spacing: tokens.dotGap) {
                dot(design)
                    .frame(width: tokens.dot, height: tokens.dot)
                    .accessibilityHidden(true)
                Text(text)
                    .obsidianType(tokens.size, .medium, lineHeight: tokens.lineHeight,
                                  tracking: tokens.tracking, uppercase: true, tabular: true)
                    .foregroundStyle(ObsidianSurface.ink(.readout, on: layer, design: design))
                    .lineLimit(1)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(text)
        }
    }

    @ViewBuilder
    private func dot(_ design: DesignContext) -> some View {
        let tokens = Tokens.Obsidian.Readout.self
        let ring = ObsidianSurface.ink(.ring, on: layer, design: design)
        switch state {
        case .detected:
            Circle()
                .fill(tokens.dotLit.color)
                .shadow(color: design.opaqueChrome ? .clear : tokens.dotGlow.color, radius: tokens.dotGlowRadius / 2)
        case .missing:
            Circle().strokeBorder(ring, lineWidth: 1)
        case .checking:
            Circle().strokeBorder(ring, style: StrokeStyle(lineWidth: 1, dash: [1.5, 1.5]))
        }
    }
}
