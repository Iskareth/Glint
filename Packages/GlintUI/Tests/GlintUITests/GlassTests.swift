//  GlassTests.swift — M10a's glass: one even black tint per clearness step,
//  the owner's by eye (2026-11-23: 28 / 48 / 68 %), the inks white and
//  #C7C7C7, the contrast each step reaches stated and not required, 4.5:1
//  required on the solid surface (Reduce Transparency, Increase Contrast),
//  nothing drawn behind text, the popover always dark, the text size and the
//  clearness reaching every design context; the Spotlight timings; and
//  Reduce Motion stopping every loop (D4).
//
//  The contrast oracle here is written apart from `GlassRGBA`'s own maths —
//  WCAG 2's formula from its definition, sRGB compositing by hand — so a slip
//  in the production arithmetic cannot pass by agreeing with itself.

import AppKit
@testable import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

/// WCAG 2 relative luminance of an opaque sRGB colour, from the definition.
private func luminance(_ r: Double, _ g: Double, _ b: Double) -> Double {
    func lin(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
}

private func ratio(_ one: Double, _ other: Double) -> Double {
    let (a, b) = (luminance(one, one, one), luminance(other, other, other))
    return (max(a, b) + 0.05) / (min(a, b) + 0.05)
}

/// The oracle: an opaque grey ink over the surface that `tint` black, laid
/// evenly over the whole glass, makes of a grey `backdrop` — and nothing
/// behind the text.
private func oracleContrast(ink: Double, backdrop: Double, tint: Double) -> Double {
    ratio(ink, backdrop * (1 - tint))
}

private let backdrops: [Double] = [1, 0x77 / 255.0, 0]
private let inks: [Double] = [1, 0xC7 / 255.0]

/// **What each step reaches, stated** (DESIGN decision 307's table): primary
/// then secondary ink, over a white page, `#777777` and black. Below 4.5:1
/// over white at Clear and Balanced, as the owner accepted (2026-11-23) —
/// his check over real white pages is OWNER-CHECKS 639.
private let stated: [GlassClearness: [(primary: Double, secondary: Double)]] = [
    .clear: [(1.99, 1.18), (7.38, 4.36), (21.0, 12.42)],
    .balanced: [(3.71, 2.19), (10.72, 6.34), (21.0, 12.42)],
    .frosted: [(7.86, 4.65), (15.12, 8.94), (21.0, 12.42)],
]

private func hundredth(_ value: Double) -> Double { (value * 100).rounded() / 100 }

/// An sRGB colour's channels, resolved in `appearance`.
@MainActor
private func channels(_ colour: NSColor, in appearance: NSAppearance.Name) -> (Double, Double, Double)? {
    guard let appearance = NSAppearance(named: appearance) else { return nil }
    var resolved: NSColor?
    appearance.performAsCurrentDrawingAppearance { resolved = colour.usingColorSpace(.sRGB) }
    guard let resolved else { return nil }
    return (Double(resolved.redComponent), Double(resolved.greenComponent), Double(resolved.blueComponent))
}

@Suite("The glass and its tint")
struct GlassTests {
    /// The three tints are the owner's, black, over the whole glass, and
    /// every step is the blurred `.regular` glass. Mutations: a tint moved;
    /// the tint back to the study's grey; a step on `.clear`.
    @Test func theTintsAreTheOwners() {
        #expect(GlassDarkening.glassOpacity(.clear) == 0.28)
        #expect(GlassDarkening.glassOpacity(.balanced) == 0.48)
        #expect(GlassDarkening.glassOpacity(.frosted) == 0.68)
        #expect(GlassDarkening.tint == .hex(0x000000))
        for clearness in GlassClearness.allCases {
            #expect(GlassDarkening.variant(clearness) == .regular, "\(clearness)")
        }
        #expect(GlassClearness.default == .clear, "Clear by default")
    }

    /// The inks are the probe's — pure white and `#C7C7C7`, opaque — and the
    /// drawable tokens are the same colours. Mutations: the secondary ink
    /// back to white 64 %; the drawable secondary a different grey.
    @MainActor
    @Test func theInksAreWhiteAndC7() throws {
        #expect(GlassDarkening.primaryInk == .grey(1))
        #expect(GlassDarkening.secondaryInk == .hex(0xC7C7C7))
        for (token, ink) in [(Tokens.Palette.nsGlassPrimaryInk, GlassDarkening.primaryInk),
                             (Tokens.Palette.nsGlassSecondaryInk, GlassDarkening.secondaryInk)]
        {
            for appearance in [NSAppearance.Name.darkAqua, .aqua] {
                let drawn = try #require(channels(token, in: appearance))
                #expect(abs(drawn.0 - ink.red) < 0.002 && abs(drawn.1 - ink.green) < 0.002
                    && abs(drawn.2 - ink.blue) < 0.002, "\(token) in \(appearance.rawValue)")
            }
        }
    }

    /// **Stated, not required**: what each ink reaches over each worst
    /// backdrop through each step, by the oracle, equal to the table DESIGN
    /// decision 307 publishes — so the claim cannot drift from the tints —
    /// and the production arithmetic agreeing. Mutation: a tint moved without
    /// the table.
    @Test(arguments: GlassClearness.allCases)
    func eachStepsContrastIsAsStated(clearness: GlassClearness) throws {
        let table = try #require(stated[clearness])
        let tint = GlassDarkening.glassOpacity(clearness)
        for (backdrop, row) in zip(backdrops, table) {
            let primary = oracleContrast(ink: inks[0], backdrop: backdrop, tint: tint)
            let secondary = oracleContrast(ink: inks[1], backdrop: backdrop, tint: tint)
            #expect(hundredth(primary) == row.primary, "\(clearness) over \(backdrop): primary \(primary)")
            #expect(hundredth(secondary) == row.secondary, "\(clearness) over \(backdrop): secondary \(secondary)")
            let grey = GlassRGBA.grey(backdrop)
            #expect(abs(GlassDarkening.contrast(GlassDarkening.primaryInk, over: grey, clearness: clearness)
                    - primary) < 0.001)
            #expect(abs(GlassDarkening.contrast(GlassDarkening.secondaryInk, over: grey, clearness: clearness)
                    - secondary) < 0.001)
        }
        #expect(abs(GlassDarkening.worstContrast(clearness) - (table.map(\.secondary).min() ?? 0)) < 0.01)
        // The floor is not asked of the glass: Clear and Balanced are under
        // it over a white page, by the owner's eye.
        if clearness != .frosted { #expect(table[0].primary < GlassDarkening.minimumContrast) }
    }

    /// **The solid surface holds both inks at 4.5:1** — Reduce Transparency
    /// and Increase Contrast's, the opaque window background in the always-
    /// dark popover, plain and high-contrast. Mutation: the secondary ink
    /// back to `tertiaryLabelColor`'s white 25 %.
    @MainActor
    @Test func theSolidSurfaceHoldsBothInksAtTheFloor() throws {
        for appearance in [NSAppearance.Name.darkAqua, .accessibilityHighContrastDarkAqua] {
            let surface = try #require(channels(.windowBackgroundColor, in: appearance))
            let background = GlassRGBA(red: surface.0, green: surface.1, blue: surface.2)
            for ink in [GlassDarkening.primaryInk, GlassDarkening.secondaryInk] {
                let contrast = GlassRGBA.contrast(ink, background)
                #expect(contrast >= GlassDarkening.minimumContrast, "\(ink) on \(appearance.rawValue): \(contrast):1")
            }
        }
        #expect(abs(GlassRGBA.contrast(.hex(0xFFFFFF), .hex(0x000000)) - 21) < 0.001)
        #expect(abs(GlassRGBA.hex(0x777777).relativeLuminance - luminance(0x77 / 255.0, 0x77 / 255.0, 0x77 / 255.0))
            < 0.000_001)
    }

    /// **Nothing is drawn behind text or icons**: the context carries the
    /// even tint and no darkening of its own, none under opaque chrome, and
    /// no GlintUI source names a darkening behind text (the owner's
    /// 2026-11-23 call). Mutation: `textDarkening` restored.
    @Test func nothingIsDrawnBehindText() throws {
        let glass = DesignContext(reduceMotion: false, opaqueChrome: false, dark: true, glassClearness: .balanced)
        let opaque = DesignContext(reduceMotion: false, opaqueChrome: true, dark: true, glassClearness: .balanced)
        #expect(glass.glassTint == 0.48)
        #expect(opaque.glassTint == 0)
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/GlintUI")
        let walker = try #require(FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil))
        var read = 0
        for case let url as URL in walker where url.pathExtension == "swift" {
            let source = try String(contentsOf: url, encoding: .utf8)
            read += 1
            for line in codeLines(of: source) {
                for named in ["textDarkening", "darkening(for", "textScrim"] where line.contains(named) {
                    Issue.record("\(url.lastPathComponent) draws behind text: \(line)")
                }
            }
        }
        #expect(read > 150)
    }

    /// **The popover is always dark** (the seam review's finding): its
    /// panel's appearance is dark aqua, so the dynamic tokens — the ring,
    /// the selection, the label colours, the mark — resolve for the dark
    /// glass in either system appearance. Mutation: the line setting it.
    @MainActor
    @Test func thePopoverIsAlwaysDark() {
        let controller = PopoverPanelController(model: PopoverFixtures.model(for: .prompt))
        #expect(controller.panel.appearance?.name == .darkAqua)
    }

    /// **The text size and the clearness reach every design context**
    /// (the seam review's finding: they were never live in the app): the
    /// keys `glintDesign` publishes are what `DesignContextBox` builds the
    /// context from, and the defaults where nobody said. Mutation: the box
    /// leaves them out.
    @MainActor
    @Test func theTextSizeAndTheClearnessReachTheDesignContext() {
        final class Seen { var context: DesignContext? }
        let previous = DesignContextOverride.current
        DesignContextOverride.current = nil
        defer { DesignContextOverride.current = previous }
        func seen(_ apply: (AnyView) -> AnyView) -> DesignContext? {
            let box = Seen()
            let view = DesignContextBox { design in
                let _ = { box.context = design }()
                Color.clear.frame(width: 4, height: 4)
            }
            _ = ImageRenderer(content: apply(AnyView(view))).nsImage
            return box.context
        }
        let published = seen { AnyView($0.glintDesign(textScale: TextScale(percent: 125), glassClearness: .frosted)) }
        #expect(published?.textScale.percent == 125)
        #expect(published?.glassClearness == .frosted)
        let bare = seen { $0 }
        #expect(bare?.textScale == .standard && bare?.glassClearness == .clear)
    }

    /// The popover's root publishes the session's own, and App sets the
    /// session's from the preference as a popover opens (CLAUDE.md's pattern
    /// 2). Mutations: the root without `glintDesign`; App not loading the
    /// clearness.
    @Test func thePopoverPublishesTheSessionsAndAppLoadsThem() throws {
        let repository = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let panel = try String(contentsOf: repository.appendingPathComponent(
            "Packages/GlintUI/Sources/GlintUI/Windows/PopoverPanel.swift"), encoding: .utf8)
        #expect(codeLines(of: panel).contains {
            $0.contains(".glintDesign(textScale: model.textScale, glassClearness: model.glassClearness)")
        })
        let present = try String(contentsOf: repository.appendingPathComponent("App/Coordinator+Present.swift"),
                                 encoding: .utf8)
        let lines = codeLines(of: present)
        #expect(lines.contains { $0.contains("session.textScale = loadTextScale()") })
        #expect(lines.contains { $0.contains("session.glassClearness = loadGlassClearness()") })
        let delegate = try String(contentsOf: repository.appendingPathComponent("App/AppDelegate.swift"),
                                  encoding: .utf8)
        #expect(codeLines(of: delegate).contains { $0.contains("coordinator.loadGlassClearness = {") })
    }
}

@Suite("M10a's motion")
struct SpotlightMotionTests {
    /// The owner's recording of Spotlight, frame by frame (PLAN §4.9).
    @Test func theTimingsAreSpotlights() {
        typealias S = Tokens.Motion.Spotlight
        #expect(S.openDuration == 0.130 && S.openStartScale == 1.05)
        #expect(S.iconsOutDuration == 0.500)
        #expect(S.firstLetterDuration == 0.350)
        #expect(S.growDuration == 0.240)
        #expect(S.closeDuration == 0.090)
        // The open's sweep is brief and faint (the owner, 2026-11-23: the
        // probe's 0.5 s), one thin line with no glow.
        #expect(S.edgeSweepDuration == 0.500 && S.edgeLightPeriod == 2.2)
        #expect(EdgeLight.width == 1 && EdgeLight.sweepPeak == 0.35 && EdgeLight.streamOpacity == 0.30
            && EdgeLight.stillOpacity == 0.22)
        #expect(S.approveShimmerPeriod == 3.6 && S.approveShimmerDelay == 0.35)
    }

    /// **Reduce Motion stops every loop** (D4): none has a period, each has
    /// its still substitute. Mutation: let the shimmer run under Reduce
    /// Motion.
    @Test func reduceMotionStopsEveryLoop() {
        for loop in Tokens.Motion.Loop.allCases {
            #expect(loop.period(reduceMotion: true) == nil, "\(loop) still loops under Reduce Motion")
            #expect((loop.period(reduceMotion: false) ?? 0) > 0, "\(loop) never loops")
        }
        #expect(Tokens.Motion.Loop.approveShimmer.stillSubstitute == .sheen)
        // No glow anywhere (2026-11-23): the edge light stands still as a
        // faint line.
        #expect(Tokens.Motion.Loop.edgeLight.stillSubstitute == .stillLine)
    }

    /// Under Reduce Motion the open and the close are short cross-fades with
    /// no scale, and the movements are set on the same frame.
    @Test func reduceMotionKeepsFadesAndDropsMovement() {
        typealias S = Tokens.Motion.Spotlight
        #expect(S.openScale(reduceMotion: true) == 1 && S.openScale(reduceMotion: false) == 1.05)
        #expect(S.duration(S.growDuration, reduceMotion: true, isMovement: true) == 0)
        #expect(S.duration(S.iconsOutDuration, reduceMotion: true, isMovement: true) == 0)
        #expect(S.duration(S.openDuration, reduceMotion: true, isMovement: false) <= Tokens.Motion.quickDuration)
        #expect(S.duration(S.closeDuration, reduceMotion: true, isMovement: false) == S.closeDuration)
        #expect(S.duration(S.growDuration, reduceMotion: false, isMovement: true) == S.growDuration)
    }
}
