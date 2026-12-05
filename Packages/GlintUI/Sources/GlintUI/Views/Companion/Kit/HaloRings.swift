//  HaloRings.swift — the light around the Welcome badge (DESIGN §13, D8).
//
//  Centred on the badge: a radial bloom from white 7 % at the centre to nothing
//  at its edge (luminance only, D42), two 1 px rings and two 9×1 ticks on the
//  inner ring's radius, either side of the badge (`Tokens.Obsidian.Welcome`).
//
//  It takes the badge's own frame and draws past it, so the Welcome stack is
//  laid out around the badge alone: `HeroBadge().background { HaloRings() }`.
//  Under Increase Contrast or Reduce Transparency there is no bloom and no
//  halo (DESIGN §10); the ticks stay. Nothing here moves.
//
//  The bloom's peak is `ObsidianSurface.fill(.hero, _:)`, the layer the
//  contrast test measures text inside the bloom against.

import SwiftUI

public struct HaloRings: View {
    private let badgeSide: CGFloat

    public init(badgeSide: CGFloat = Tokens.Obsidian.Welcome.badgeSide) {
        self.badgeSide = badgeSide
    }

    public var body: some View {
        DesignContextBox { design in
            let welcome = Tokens.Obsidian.Welcome.self
            let tickOffset = badgeSide / 2 + welcome.sideTickGap + welcome.sideTickSize.width / 2
            ZStack {
                if let bloom = ObsidianSurface.fill(.hero, design).tint {
                    Circle()
                        .fill(RadialGradient(
                            colors: [bloom.color, bloom.with(alpha: 0).color],
                            center: .center,
                            startRadius: 0,
                            endRadius: welcome.bloomDiameter / 2
                        ))
                        .frame(width: welcome.bloomDiameter, height: welcome.bloomDiameter)
                    Circle()
                        .strokeBorder(welcome.outerRing.color, lineWidth: design.hairline)
                        .frame(width: welcome.outerRingDiameter, height: welcome.outerRingDiameter)
                    Circle()
                        .strokeBorder(welcome.innerRing.color, lineWidth: design.hairline)
                        .frame(width: welcome.innerRingDiameter, height: welcome.innerRingDiameter)
                }
                ForEach([-1.0, 1.0], id: \.self) { side in
                    Rectangle()
                        .fill(welcome.sideTick.color)
                        .frame(width: welcome.sideTickSize.width, height: welcome.sideTickSize.height)
                        .offset(x: side * tickOffset)
                }
            }
            .frame(width: badgeSide, height: badgeSide)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}
