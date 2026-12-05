//  CornerTicks.swift — three corner marks on an onboarding screen (DESIGN §13,
//  D8).
//
//  8 pt L-shapes, 16 pt in from the corners, 1 px of white 18 %: top-trailing,
//  bottom-leading and bottom-trailing. The traffic lights hold the fourth
//  corner. Decoration: hidden from VoiceOver, and it fills whatever it is put
//  over (the window).

import SwiftUI

public struct CornerTicks: View {
    public init() {}

    public var body: some View {
        DesignContextBox { design in
            CornerTicksShape()
                .stroke(Tokens.Obsidian.Ticks.ink.color, lineWidth: design.hairline)
                .accessibilityHidden(true)
        }
    }
}

/// The three ticks' path, each line on the centre of its pixel row so a 1 px
/// stroke stays one pixel.
struct CornerTicksShape: Shape {
    func path(in rect: CGRect) -> Path {
        let ticks = Tokens.Obsidian.Ticks.self
        let near = ticks.inset + 0.5
        let length = ticks.length
        var path = Path()
        // Top-trailing: along the top, then down the side.
        let topTrailing = CGPoint(x: rect.maxX - near, y: rect.minY + near)
        path.move(to: CGPoint(x: topTrailing.x - length + 0.5, y: topTrailing.y))
        path.addLine(to: topTrailing)
        path.addLine(to: CGPoint(x: topTrailing.x, y: topTrailing.y + length - 0.5))
        // Bottom-leading: up the side, then along the bottom.
        let bottomLeading = CGPoint(x: rect.minX + near, y: rect.maxY - near)
        path.move(to: CGPoint(x: bottomLeading.x, y: bottomLeading.y - length + 0.5))
        path.addLine(to: bottomLeading)
        path.addLine(to: CGPoint(x: bottomLeading.x + length - 0.5, y: bottomLeading.y))
        // Bottom-trailing.
        let bottomTrailing = CGPoint(x: rect.maxX - near, y: rect.maxY - near)
        path.move(to: CGPoint(x: bottomTrailing.x - length + 0.5, y: bottomTrailing.y))
        path.addLine(to: bottomTrailing)
        path.addLine(to: CGPoint(x: bottomTrailing.x, y: bottomTrailing.y - length + 0.5))
        return path
    }
}
