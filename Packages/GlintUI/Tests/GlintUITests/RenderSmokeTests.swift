//  RenderSmokeTests.swift — every state actually lays out, in every appearance.
//
//  The pure tests check the numbers; this one checks that the views built from
//  them can be laid out and drawn at all — including the `NSViewRepresentable`
//  halves (the prompt field and the result area), which a preview would only
//  reveal when a human opened it.
//
//  `ImageRenderer` draws off-screen, so this runs in `swift test` with no window
//  server session and no app target.

import SwiftUI
import Testing
@testable import GlintUI

@MainActor
private func render(_ view: some View) -> NSImage? {
    let renderer = ImageRenderer(content: view)
    renderer.scale = 2
    return renderer.nsImage
}

@MainActor
@Test func everyStateRendersAtTheDocumentedWidth() {
    for scenario in PopoverFixtures.Scenario.allCases {
        let image = render(PopoverView(model: PopoverFixtures.model(for: scenario)))
        #expect(image != nil, "\(scenario) did not render")
        guard let image else { continue }
        // 380 pt, fixed, in every state (DESIGN §6.5).
        #expect(abs(image.size.width - Tokens.Metric.popoverWidth) < 1,
                "\(scenario) rendered \(image.size.width) pt wide")
        #expect(image.size.height > 0)
    }
}

@MainActor
@Test func everyStateRendersInDarkIncreaseContrastAndReduceMotion() {
    // DESIGN §11 step 6 and §10: dark, Increase Contrast / Reduce Transparency
    // and Reduce Motion are all separate code paths — the opaque background,
    // the heavier hairline, the opaque controls and the flat accent instead of
    // the gradient.
    defer { DesignContextOverride.current = nil }
    for dark in [false, true] {
        DesignContextOverride.current = DesignContext(
            reduceMotion: true, opaqueChrome: true, dark: dark
        )
        for scenario in PopoverFixtures.Scenario.allCases {
            let view = PopoverView(model: PopoverFixtures.model(for: scenario))
                .environment(\.colorScheme, dark ? .dark : .light)
            #expect(render(view) != nil, "\(scenario) did not render (dark: \(dark), high contrast)")
        }
    }
}

@MainActor
@Test func theSparkGlyphRendersAtBothItsSizes() {
    // The spark window's 18 pt glyph and the capsule's 16 pt one — the only two
    // places the signature gradient may appear (DESIGN §6.3).
    #expect(render(SparkGlyph(size: Tokens.Shape.sparkDiameter, standalone: true)) != nil)
    #expect(render(SparkGlyph(size: Tokens.Metric.capsuleSparkGlyphSize, shimmering: true)) != nil)
}

@MainActor
@Test func theDemoHarnessRenders() {
    // The M1 sign-off gate is driven from this view, so a build that cannot
    // draw it is a broken gate.
    #expect(render(DemoHarnessView()) != nil)
}
