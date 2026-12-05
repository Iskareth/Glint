//  SecondaryTokenRenders.swift — the stronger secondary beside today's, as
//  PNGs, for the owner's choice (M6b, OWNER-CHECKS 233).
//
//  The sent prompt and the status line draw `textSecondary`
//  (`secondaryLabelColor`), which falls under 4.5:1 over the light popover
//  and at the dark one's dim point. `textSecondaryStrong` is offered and drawn
//  by no view; this sheet is where it can be looked at. Each recorded
//  backdrop of the material (`Tokens.Palette.MaterialSurface`) is a swatch,
//  with the two rows in today's colour on the left and the offered one on the
//  right — the same type, the same words. The swatches are flat stand-ins for
//  the glass, which `ImageRenderer` cannot draw; they are the surfaces every
//  contrast figure is quoted against.

import AppKit
import GlintUI
import SwiftUI

@MainActor
enum SecondaryTokenRenders {
    static func write(into directory: URL) {
        let surface = Tokens.Palette.MaterialSurface.self
        let light: [(String, Color)] = [
            ("#A4A4A4 — over dark content", surface.light.overDarkContent),
            ("#D3D3D3 — a mid point", surface.light.overMidContent),
            ("#F2F2F2 — over light content", surface.light.overLightContent),
        ]
        let dark: [(String, Color)] = [
            ("#1B1B1B — over dark content", surface.dark.overDarkContent),
            ("#494949 — the dim point", surface.dark.overDimContent),
            ("#727272 — a mid point (material limitation)", surface.dark.overMidContent),
            ("#B6B6B6 — over light content (material limitation)", surface.dark.overLightContent),
        ]
        IconRenders.render(Sheet(title: "Light", backdrops: light).environment(\.colorScheme, .light),
                           to: directory.appendingPathComponent("secondary-token-light.png"), scale: 2)
        IconRenders.render(Sheet(title: "Dark", backdrops: dark).environment(\.colorScheme, .dark),
                           to: directory.appendingPathComponent("secondary-token-dark.png"), scale: 2)
    }

    private struct Sheet: View {
        let title: String
        let backdrops: [(String, Color)]

        var body: some View {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 0) {
                    Text("\(title): today — textSecondary (secondaryLabelColor)")
                        .frame(width: 380, alignment: .leading)
                    Text("offered — textSecondaryStrong")
                        .frame(width: 380, alignment: .leading)
                }
                .font(.caption.weight(.semibold))
                .foregroundStyle(Tokens.Palette.textPrimary)
                ForEach(backdrops, id: \.0) { name, colour in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name)
                            .font(.caption2)
                            .foregroundStyle(Tokens.Palette.textPrimary)
                        HStack(spacing: 0) {
                            Rows(ink: Tokens.Palette.textSecondary, backdrop: colour)
                            Rows(ink: Tokens.Palette.textSecondaryStrong, backdrop: colour)
                        }
                    }
                }
            }
            .padding(16)
            .background(Color(nsColor: .windowBackgroundColor))
        }
    }

    /// The sent-prompt row and the status line as the popover lays them out
    /// (`Rows.swift`): `type.prompt` and `type.result`, one line each.
    private struct Rows: View {
        let ink: Color
        let backdrop: Color

        var body: some View {
            VStack(alignment: .leading, spacing: Tokens.Metric.statusLinePadTop) {
                Text(verbatim: "Make this shorter and a little friendlier")
                    .font(Tokens.Typography.prompt)
                    .frame(height: Tokens.Metric.sentPromptRowHeight)
                Text(verbatim: "Thinking…")
                    .font(Tokens.Typography.result)
                    .frame(height: Tokens.Metric.statusLineHeight)
            }
            .foregroundStyle(ink)
            .lineLimit(1)
            .padding(.horizontal, Tokens.Metric.popoverInset)
            .padding(.vertical, 10)
            .frame(width: Tokens.Metric.popoverWidth, alignment: .leading)
            .background(backdrop)
        }
    }
}
