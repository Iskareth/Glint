//  ObsidianKitRenderTests.swift — every pure-SwiftUI kit view draws, and draws
//  light on the glass (§2.4 of the M6a plan: render tests prove pixels, not
//  sizes).
//
//  The kit is white ink on a clear background, so a non-zero image size
//  proves nothing: a view that drew in black, or drew nothing, would still
//  have one. Each view is rendered by `ImageRenderer`, composited over the
//  Obsidian stand-in (`#0E0E12`, the glass's darkest resolved surface), and
//  its lit pixels are counted — those at least 0.2 brighter in relative
//  luminance than the stand-in. Each view has a stated minimum, about half of
//  what it measured on this Mac (1×-display host, rendered at 2×), in the
//  default, Increase Contrast and Reduce Motion contexts.
//
//  Two views are dimmer than that threshold by their own tokens — the corner
//  ticks (white 18 %) and the halo rings (white 4–24 %, a 10 % bloom) — and
//  are counted at 0.01 above the stand-in instead, which still proves they
//  drew; under Increase Contrast the rings and bloom are not drawn at all
//  (DESIGN §10), so the halo has its own, smaller minimum there — its side
//  ticks. `ObsidianPickerButton` wraps its label in a SwiftUI `Menu`, which
//  `ImageRenderer` cannot draw: its label is rendered here and the button is
//  judged on screen.
//
//  The rest of the file holds the kit's own rules: as values, the slider's
//  snapping and the rail's and segmented control's arrow keys; as pixels, the
//  ones only a render shows — where the rail's rule sits and what colour the
//  rules are under opaque chrome, the readout ring's ink, the focus ring's
//  gap, and that nothing under a confirmation stays enabled.

import SwiftUI
import Testing
@testable import GlintUI

/// One kit view to render, with its stated minimum.
private struct Sample {
    let name: String
    let minimumLit: Int
    /// Counted at 0.01 above the stand-in rather than 0.2: a view dimmer than
    /// the threshold by its own tokens.
    var faint = false
    /// The minimum under Increase Contrast, when the opaque branch draws less
    /// by design (no bloom, no halo).
    var opaqueMinimumLit: Int?
    let view: @MainActor () -> AnyView
}

private enum Pane: Hashable, Sendable { case general, ai, voice, advanced }

@MainActor
private let samples: [Sample] = [
    Sample(name: "ObsidianSection", minimumLit: 350) {
        AnyView(ObsidianSection(title: "Shortcut") { Color.clear.frame(height: 4) }.frame(width: 504))
    },
    Sample(name: "ObsidianPanel", minimumLit: 1000) {
        AnyView(ObsidianPanel { ObsidianRow(title: "Open Glint when you log in") }.frame(width: 504))
    },
    Sample(name: "ObsidianRow", minimumLit: 1900) {
        AnyView(ObsidianRow(title: "Double tap", detail: "Select text, tap ⌃ twice, and the prompt opens next to it.",
                            separatorAbove: true).frame(width: 504))
    },
    Sample(name: "ObsidianToggleStyle on", minimumLit: 850) {
        AnyView(Toggle("Show the spark", isOn: .constant(true)).toggleStyle(ObsidianToggleStyle()))
    },
    Sample(name: "ObsidianToggleStyle off", minimumLit: 390) {
        AnyView(Toggle("Screenshot shortcut", isOn: .constant(false)).toggleStyle(ObsidianToggleStyle()))
    },
    Sample(name: "ObsidianSegmented", minimumLit: 4500) {
        AnyView(ObsidianSegmented(selection: .constant(1),
                                  options: [.init(1, title: "Read and edit"), .init(2, title: "Edit only")],
                                  label: "Where the spark shows"))
    },
    Sample(name: "ObsidianSlider", minimumLit: 1000) {
        AnyView(ObsidianSlider(value: .constant(300), range: 150 ... 1000, step: 50, label: "Delay") { "\(Int($0)) ms" }
            .frame(width: 280))
    },
    Sample(name: "Keycaps", minimumLit: 70) {
        AnyView(Keycaps(["⌃", "⌃"]))
    },
    Sample(name: "ObsidianPickerLabel", minimumLit: 850) {
        AnyView(ObsidianPickerLabel(keycaps: ["⌃", "⌃"], label: "Double-tap Control"))
    },
    Sample(name: "ObsidianButtonStyle primary", minimumLit: 9800) {
        AnyView(Button("Continue") {}.buttonStyle(ObsidianButtonStyle(.primary, on: .base)))
    },
    Sample(name: "ObsidianButtonStyle secondary", minimumLit: 575) {
        AnyView(Button("Keep editing") {}.buttonStyle(ObsidianButtonStyle(.secondary)))
    },
    Sample(name: "ObsidianButtonStyle link", minimumLit: 600) {
        AnyView(Button("Use another key") {}.buttonStyle(ObsidianButtonStyle(.link, on: .base)))
    },
    Sample(name: "ObsidianButtonStyle record", minimumLit: 720) {
        AnyView(Button("Record shortcut") {}.buttonStyle(ObsidianButtonStyle(.record)))
    },
    Sample(name: "ObsidianSidebar", minimumLit: 2150) {
        AnyView(ObsidianSidebar(
            title: "Settings",
            items: [
                ObsidianSidebarItem(id: Pane.general, title: "General", symbol: .system("gearshape")),
                ObsidianSidebarItem(id: Pane.ai, title: "AI", symbol: .mark),
                ObsidianSidebarItem(id: Pane.voice, title: "Voice", symbol: .system("text.quote")),
                ObsidianSidebarItem(id: Pane.advanced, title: "Advanced",
                                    symbol: .system("slider.horizontal.3"), separatedAbove: true),
            ],
            selection: .constant(Pane.general),
            footer: "Glint 1.0"
        ).frame(height: 500))
    },
    Sample(name: "StepTimeline", minimumLit: 2000) {
        AnyView(StepTimeline(items: [
            TimelineItem(number: 1, title: "Welcome", state: .done),
            TimelineItem(number: 2, title: "Choose your AI", state: .current),
            TimelineItem(number: 3, title: "Permissions", state: .upcoming),
        ]))
    },
    Sample(name: "StatusReadout detected", minimumLit: 930) {
        AnyView(StatusReadout(.detected, text: "Claude Code CLI · Detected"))
    },
    Sample(name: "StatusReadout missing", minimumLit: 740) {
        AnyView(StatusReadout(.missing, text: "Codex CLI · Not found"))
    },
    Sample(name: "StatusReadout checking", minimumLit: 670) {
        AnyView(StatusReadout(.checking, text: "Codex CLI · Checking"))
    },
    Sample(name: "UsageBar", minimumLit: 330) {
        AnyView(UsageBar(fraction: 0.42).frame(width: 200))
    },
    Sample(name: "CornerTicks", minimumLit: 90, faint: true) {
        AnyView(CornerTicks().frame(width: 200, height: 120))
    },
    Sample(name: "HaloRings", minimumLit: 800, faint: true, opaqueMinimumLit: 36) {
        AnyView(HaloRings().padding(140))
    },
    Sample(name: "CompanionNoticeRow", minimumLit: 2200) {
        AnyView(CompanionNoticeRow(glyph: "exclamationmark.triangle",
                                   sentence: "If Dictation is set to Press Control Key Twice, it uses this tap too.",
                                   action: CompanionAction("Use another key") {}).frame(width: 504))
    },
    Sample(name: "CompanionEmptyState", minimumLit: 13600) {
        AnyView(CompanionEmptyState(title: "Glint needs Accessibility",
                                    sentence: "Allow it, and the practice email is ready to try.",
                                    action: CompanionAction("Allow Accessibility") {}).frame(width: 504, height: 300))
    },
    Sample(name: "CompanionConfirmation", minimumLit: 11300) {
        AnyView(CompanionConfirmation(
            LeaveConfirmation(sentence: "Discard the changes to this voice?",
                              keepTitle: "Keep editing", discardTitle: "Discard"),
            onKeep: {}, onDiscard: {}
        ).frame(width: Tokens.Obsidian.Window.size.width, height: Tokens.Obsidian.Window.size.height))
    },
]

/// Default, Increase Contrast, Reduce Motion — the window is always dark.
private let renderContexts = [
    ("default", DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)),
    ("Increase Contrast", DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)),
    ("Reduce Motion", DesignContext(reduceMotion: true, opaqueChrome: false, dark: true)),
]

@MainActor
@Test func everyKitViewDrawsLightOnTheGlass() {
    // The override is process-wide; this body never suspends, so no other
    // main-actor test renders while it is set.
    defer { DesignContextOverride.current = nil }
    for (contextName, context) in renderContexts {
        DesignContextOverride.current = context
        for sample in samples {
            let lit = ObsidianMeasure.litPixels(sample.view(), margin: sample.faint ? 0.01 : 0.2)
            #expect(lit != nil, "\(sample.name) did not render (\(contextName))")
            guard let lit else { continue }
            let minimum = context.opaqueChrome ? sample.opaqueMinimumLit ?? sample.minimumLit : sample.minimumLit
            #expect(lit >= minimum, """
            \(sample.name) (\(contextName)) lit \(lit) pixels, under its minimum of \(minimum)
            """)
        }
    }
}

// MARK: - The slider's rule

@Test func theSliderSnapsToItsStepInsideItsRange() {
    let range = 150.0 ... 1000.0
    #expect(ObsidianSlider.snapped(312, range: range, step: 50) == 300)
    #expect(ObsidianSlider.snapped(326, range: range, step: 50) == 350)
    #expect(ObsidianSlider.snapped(90, range: range, step: 50) == 150)
    #expect(ObsidianSlider.snapped(4000, range: range, step: 50) == 1000)
    #expect(ObsidianSlider.snapped(.nan, range: range, step: 50) == 150)
    // Steps count from the lower bound: 2 s to 10 s in half seconds.
    #expect(ObsidianSlider.snapped(3.2, range: 2 ... 10, step: 0.5) == 3)
}

@Test func theSliderMovesOneStepAtATimeAndStopsAtItsEnds() {
    let range = 150.0 ... 1000.0
    #expect(ObsidianSlider.stepped(300, by: 1, range: range, step: 50) == 350)
    #expect(ObsidianSlider.stepped(300, by: -1, range: range, step: 50) == 250)
    #expect(ObsidianSlider.stepped(1000, by: 1, range: range, step: 50) == 1000)
    #expect(ObsidianSlider.stepped(150, by: -1, range: range, step: 50) == 150)
    #expect(ObsidianSlider.value(at: 0.5, in: range, step: 50) == 600)
    #expect(ObsidianSlider.value(at: 2, in: range, step: 50) == 1000)
    #expect(ObsidianSlider.fraction(of: 575, in: range) == 0.5)
}

// MARK: - Arrow keys

@Test func theArrowsMoveTheSelectionAndStopAtTheEnds() {
    let ids = [Pane.general, .ai, .voice, .advanced]
    #expect(ObsidianSidebar<Pane>.neighbour(of: .ai, in: ids, step: 1) == .voice)
    #expect(ObsidianSidebar<Pane>.neighbour(of: .ai, in: ids, step: -1) == .general)
    #expect(ObsidianSidebar<Pane>.neighbour(of: .general, in: ids, step: -1) == nil)
    #expect(ObsidianSidebar<Pane>.neighbour(of: .advanced, in: ids, step: 1) == nil)
    #expect(ObsidianSegmented<Int>.neighbour(of: 1, in: [1, 2], step: 1) == 2)
    #expect(ObsidianSegmented<Int>.neighbour(of: 2, in: [1, 2], step: 1) == nil)
}

// MARK: - The timeline's words

@Test func aTimelineItemReadsItsNumberAndTitle() {
    let item = TimelineItem(number: 4, title: "Shortcut & spark", state: .upcoming)
    #expect(StepTimeline.label(for: item) == "04\u{00A0}\u{00A0}Shortcut & spark")
    #expect(StepTimeline.look(for: .current).label == 0.95)
    #expect(StepTimeline.look(for: .done).label == 0.80)
    #expect(StepTimeline.look(for: .upcoming).label == 0.66)
    #expect(StepTimeline.look(for: .current).glows)
    #expect(!StepTimeline.look(for: .upcoming).glows)
}

// MARK: - Pixels that carry a rule

/// The bitmap's rows run from the top, as the tests below read them.
@MainActor
@Test func theBitmapReadsFromTheTop() throws {
    let bitmap = try #require(ObsidianMeasure.bitmap(VStack(spacing: 0) {
        Color.white.frame(width: 20, height: 10)
        Color.clear.frame(width: 20, height: 10)
    }))
    #expect(bitmap.isLit(10, 2), "the top row is not the first")
    #expect(!bitmap.isLit(10, bitmap.height - 2), "the bottom row is lit")
}

/// The focus ring stands clear of its control: across the middle of a
/// focused primary button, from outside in — nothing, the ring, a clear band
/// `Focus.gap` wide, then the button. Drawn against the button, the white
/// ring would only make the white control look 2 pt larger.
@MainActor
@Test func theFocusRingStandsClearOfItsControl() throws {
    typealias O = Tokens.Obsidian
    let margin: CGFloat = 12
    let shape = RoundedRectangle(cornerRadius: O.PrimaryButton.radius, style: .continuous)
    let bitmap = try #require(ObsidianMeasure.bitmap(
        shape
            .fill(O.PrimaryButton.fillTop.color)
            .frame(width: O.PrimaryButton.size.width, height: O.PrimaryButton.size.height)
            .obsidianFocusRing(shape, isFocused: true)
            .padding(margin)
    ))
    let row = Int((margin + O.PrimaryButton.size.height / 2) * bitmap.scale)
    var runs: [(lit: Bool, length: Int)] = []
    for x in 0 ..< bitmap.width / 2 {
        let lit = bitmap.isLit(x, row)
        if let last = runs.last, last.lit == lit {
            runs[runs.count - 1].length += 1
        } else {
            runs.append((lit, 1))
        }
    }
    #expect(runs.map(\.lit) == [false, true, false, true], """
    across a focused button: \(runs.map { "\($0.lit ? "lit" : "dark") \($0.length) px" })
    """)
    guard runs.count == 4 else { return }
    let ring = CGFloat(runs[1].length) / bitmap.scale
    let gap = CGFloat(runs[2].length) / bitmap.scale
    #expect(abs(ring - O.Focus.width) <= 0.5, "the ring is \(ring) pt wide")
    #expect(abs(gap - O.Focus.gap) <= 0.5, "the ring stands \(gap) pt from the button")
}

/// The primary button is a rounded rectangle, not a capsule (owner, 2026-11-05:
/// "not that round on the edges, but a bit more boxy"). 4 pt in from its top
/// corner on the diagonal lies outside a capsule of its height and well inside
/// the shared corner.
@MainActor
@Test func thePrimaryButtonIsBoxyNotACapsule() throws {
    typealias O = Tokens.Obsidian
    let margin: CGFloat = 24
    let bitmap = try #require(ObsidianMeasure.bitmap(
        Button("Continue") {}
            .buttonStyle(ObsidianButtonStyle(.primary, on: .base))
            .padding(margin)
    ))
    let inset = 4.0
    let pixel = Int((margin + inset) * bitmap.scale)
    #expect(bitmap.isLit(pixel, pixel), "the button's corner is a capsule's: nothing drawn \(inset) pt in on the diagonal")
    // Not sharp either: the very corner is clear of it.
    let corner = Int((margin + 0.5) * bitmap.scale)
    #expect(!bitmap.isLit(corner, corner), "the button's corner is square")
}

/// The rail's rule before Advanced sits `separatorMargin` below the row
/// above it — the stack's own 2 pt gap counted in — and under opaque chrome
/// it is the opaque hairline, 1 pt of white 32 %.
@MainActor
@Test func theRailsRuleSitsItsMarginBelowTheRowAbove() throws {
    typealias O = Tokens.Obsidian
    defer { DesignContextOverride.current = nil }
    DesignContextOverride.current = ObsidianMeasure.opaque
    let bitmap = try #require(ObsidianMeasure.bitmap(ObsidianSidebar(
        title: "Settings",
        items: [
            ObsidianSidebarItem(id: Pane.general, title: "General", symbol: .system("gearshape")),
            ObsidianSidebarItem(id: Pane.advanced, title: "Advanced", symbol: .system("slider.horizontal.3"),
                                separatedAbove: true),
        ],
        selection: .constant(Pane.general),
        footer: "Glint 1.0"
    ).frame(height: O.Window.size.height)))
    let rail = O.Rail.self
    let column = Int(150 * bitmap.scale)
    let rowBottom = rail.rowsTop + rail.rowHeight
    let root = ObsidianMeasure.RGB(red: O.Opaque.root.red, green: O.Opaque.root.green, blue: O.Opaque.root.blue)
    let hairline = ObsidianMeasure.luminance(ObsidianMeasure.over(O.Opaque.hairline, root))
    var ruleRows: [Int] = []
    for y in Int(rowBottom * bitmap.scale) ..< Int((rowBottom + 3 * rail.separatorMargin) * bitmap.scale)
        where abs(bitmap.luminanceAt(column, y) - hairline) < 0.02
    {
        ruleRows.append(y)
    }
    let top = try #require(ruleRows.first, "no rule in the opaque hairline's white 32 % below the first row")
    #expect(CGFloat(top) / bitmap.scale - rowBottom == rail.separatorMargin,
            "the rule is \(CGFloat(top) / bitmap.scale - rowBottom) pt below the row, not \(rail.separatorMargin)")
    #expect(CGFloat(ruleRows.count) / bitmap.scale == O.Opaque.hairlineWidth, "the rule is \(ruleRows.count) px tall")
}

/// A panel row's rule is the opaque hairline under opaque chrome, as every
/// other hairline is there (DESIGN §13.7).
@MainActor
@Test func aRowsRuleIsTheOpaqueHairlineUnderOpaqueChrome() throws {
    typealias O = Tokens.Obsidian
    defer { DesignContextOverride.current = nil }
    DesignContextOverride.current = ObsidianMeasure.opaque
    let bitmap = try #require(ObsidianMeasure.bitmap(
        ObsidianRow(title: "Show the spark", separatorAbove: true).frame(width: O.Content.width)
    ))
    let hairline = ObsidianMeasure.luminance(ObsidianMeasure.over(O.Opaque.hairline, ObsidianMeasure.standIn))
    let column = Int(400 * bitmap.scale)
    let rows = (0 ..< Int(4 * bitmap.scale)).filter {
        abs(bitmap.luminanceAt(column, $0) - hairline) < 0.02
    }
    #expect(rows == Array(0 ..< Int(O.Opaque.hairlineWidth * bitmap.scale)),
            "the row's rule under opaque chrome is not 1 pt of white 32 % along its top: rows \(rows)")
}

/// The readout's ring is drawn at its token, white 66 % (DESIGN §13.2), not
/// at the glyph ink.
@MainActor
@Test func theReadoutsRingIsDrawnAtItsToken() throws {
    typealias O = Tokens.Obsidian
    defer { DesignContextOverride.current = nil }
    DesignContextOverride.current = ObsidianMeasure.glass
    let bitmap = try #require(ObsidianMeasure.bitmap(StatusReadout(.missing, text: "Codex CLI · Not found"), scale: 4))
    var brightest = 0.0
    for y in 0 ..< bitmap.height {
        for x in 0 ..< Int(O.Readout.dot * bitmap.scale) {
            brightest = max(brightest, bitmap.pixel(x, y).red)
        }
    }
    let expected = ObsidianMeasure.over(.white(O.Readout.dotRing), ObsidianMeasure.standIn).red
    #expect(abs(brightest - expected) < 0.03, """
    the ring's brightest pixel is \(String(format: "%.3f", brightest)), not white \(O.Readout.dotRing)'s \
    \(String(format: "%.3f", expected))
    """)
}

/// Draws white only while enabled: what is beneath a confirmation shows
/// whether it is still live.
private struct EnabledProbe: View {
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        Rectangle().fill(isEnabled ? Color.white : Color.clear)
    }
}

/// While a confirmation asks, nothing beneath it is live: the host disables
/// its content, so neither Tab nor typing reaches a field there.
@MainActor
@Test func aConfirmationLeavesNothingBeneathItLive() throws {
    let size = Tokens.Obsidian.Window.size
    let question = LeaveConfirmation(sentence: "Discard the changes to this voice?",
                                     keepTitle: "Keep editing", discardTitle: "Discard")
    // At 1×: the window is large, and nothing here is finer than a point.
    let idle = try #require(ObsidianMeasure.bitmap(
        EnabledProbe().frame(width: size.width, height: size.height)
            .companionConfirmation(nil, onKeep: {}, onDiscard: {}),
        scale: 1
    ))
    let asking = try #require(ObsidianMeasure.bitmap(
        EnabledProbe().frame(width: size.width, height: size.height)
            .companionConfirmation(question, onKeep: {}, onDiscard: {}),
        scale: 1
    ))
    #expect(idle.isLit(8, 8), "the probe does not draw while nothing is asked")
    #expect(!asking.isLit(8, 8), "the content under the confirmation is still enabled")
    // The card is there: its sentence and buttons, at the window's centre.
    var lit = 0
    for y in Int((size.height / 2 - 60) * asking.scale) ..< Int((size.height / 2 + 60) * asking.scale) {
        for x in Int((size.width / 2 - 180) * asking.scale) ..< Int((size.width / 2 + 180) * asking.scale)
            where asking.isLit(x, y)
        {
            lit += 1
        }
    }
    #expect(lit > 1000, "the confirmation's card lit \(lit) pixels")
}
