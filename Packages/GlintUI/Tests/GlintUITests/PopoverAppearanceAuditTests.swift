//  PopoverAppearanceAuditTests.swift — the dark-mode QA of M6a (D33): the
//  popover's text, measured in both appearances, against the targets DESIGN
//  §10 states and in the contexts it states them for.
//
//  The popover keeps following the system's light or dark mode (owner, O2),
//  and its tokens were signed off at M1. Nothing here changes one: a
//  shortfall is recorded with its measured ratio and goes to the owner
//  (OWNER-CHECKS item 126). What the audit holds:
//
//  · **Increase Contrast — DESIGN §10's stated context.** The material is
//    replaced by the opaque `windowBackgroundColor`, and §10 promises ≥ 4.5:1
//    for body text, chips and footer. Every role is held to it, the context
//    line and footer in their `secondaryLabelColor` substitution, with no
//    exemption.
//  · **The default context**, over the material's recorded endpoints
//    (`Tokens.Palette.MaterialSurface`). The body roles are held to 4.5:1
//    outside one named material limitation; the quiet roles
//    (`tertiaryLabelColor`, which §10 says "cannot reach 4.5:1 over any
//    background") are readings that may not fall, never exemptions.
//  · **The material limitation**: the endpoints where even `labelColor` is
//    under 4.5:1 — measured, and re-measured here, so an endpoint can be in
//    the list only by failing.
//  · **Reduce Transparency alone.** §10 heads its targets "Increase Contrast
//    (and Reduce Transparency, treated the same)", and the popover's material
//    does treat them the same (`opaqueChrome`). Since M6b the quiet roles'
//    substitution does too (the lead's default for OWNER-CHECKS 126's second
//    question, to confirm or reverse): `textTertiary` asks
//    `ReduceTransparencySource` as well as the appearance. Everything else
//    stays the plain appearance's over the opaque background, and what falls
//    under 4.5:1 there is listed with its measured ratio — a shortfall for
//    the owner, not an exemption.
//
//  **Reduce Transparency is the audit's to set, never this Mac's.** It
//  reaches a colour provider through `ReduceTransparencySource`, not through
//  the appearance, so every resolution here states it — on for the Reduce
//  Transparency context, off for the rest — through the source's task-local
//  override. Nothing here reads the System Settings of the Mac it runs on.
//
//  **How Increase Contrast is reached offscreen.** `NSAppearance(named:
//  .accessibilityHighContrastAqua)` resolves exactly as `.aqua` in a process
//  whose system setting is off (measured on this Mac, 2026-10-10: the name
//  is `NSAppearanceNameAccessibilityAqua`, `bestMatch` answers `.aqua`, and
//  `labelColor` stays black 84.7 %). So the audit loads the system's own
//  high-contrast appearances — `AquaAX` and `DarkAquaAX` in
//  `SystemAppearance.bundle`, whose `labelColor` is black 100 % and
//  `secondaryLabelColor` black 75.7 % — and answers `bestMatch` for them as
//  the system does with Increase Contrast on, which is what
//  `Tokens.Palette.dynamic` asks. A Mac where they cannot be loaded fails
//  here with that reason: the audit was asked for and cannot be honoured.

import AppKit
import Foundation
import SwiftUI
import Testing
@testable import GlintUI

// MARK: - The roles

/// The popover's text, each role with the token its view draws and the fills
/// it is drawn over. `theAuditsRolesAreTheViewsTokens` reads the views, so a
/// view that changes its token or its fill without the audit is caught.
private enum PopoverTextRole: CaseIterable, CustomStringConvertible {
    // M10a: the roles of the views the shell deleted or moved to the glass
    // inks went with them — the prompt field, the chip title, the sent
    // prompt, the notice, the context line and its controls, the footer and
    // the Stop control. Those views draw `Tokens.Palette.glassPrimaryInk` /
    // `glassSecondaryInk` now (`theGlassRowsDrawTheGlassInks`), whose
    // contrast per clearness step `GlassTests` states. `result` stays as the
    // reading of `labelColor` on the bare surface the material's limitation
    // is defined by.
    case result
    case statusLine
    case listDetail
    case listLabel
    case buttonTitle
    case focusedListRow
    case disabledListRow

    var token: Color {
        switch self {
        case .result, .buttonTitle, .focusedListRow: Tokens.Palette.textPrimary
        case .statusLine, .disabledListRow: Tokens.Palette.textSecondary
        case .listDetail, .listLabel: Tokens.Palette.textTertiary
        }
    }

    var tokenName: String {
        switch self {
        case .result, .buttonTitle, .focusedListRow: "textPrimary"
        case .statusLine, .disabledListRow: "textSecondary"
        case .listDetail, .listLabel: "textTertiary"
        }
    }

    /// The fills the text sits on, each composited over the surface; the
    /// role measures at the worst of them. Empty: straight on the surface.
    /// `atRest` is the surface itself, for a role drawn both bare and
    /// filled — a row without focus, a control without the pointer on it.
    var fills: [Color] {
        switch self {
        case .buttonTitle:
            [Tokens.Palette.buttonBackground, Tokens.Palette.buttonBackgroundHover,
             Tokens.Palette.buttonBackgroundPressed]
        case .focusedListRow: [Tokens.Palette.chipBackground]
        case .listDetail, .disabledListRow:
            [atRest, Tokens.Palette.chipBackground]
        case .result, .statusLine, .listLabel: []
        }
    }

    /// The token a shortfall is recorded under: the role's own, and — for a
    /// role drawn on a fill — marked so, so a reading on a control never
    /// stands in for the same token on the bare surface, whose ratio is
    /// higher and pinned on its own (the M6b review).
    var shortfallToken: String { fills.isEmpty ? tokenName : "\(tokenName) on its fill" }

    /// Body text (DESIGN §10): everything but the quiet roles, which draw
    /// `textTertiary`.
    var isBody: Bool { tokenName != "textTertiary" }

    var description: String { "\(self.name) (\(tokenName))" }

    var name: String {
        switch self {
        case .result: "result"
        case .statusLine: "status line"
        case .listDetail: "list detail"
        case .listLabel: "list label"
        case .buttonTitle: "button title"
        case .focusedListRow: "focused list row"
        case .disabledListRow: "disabled list row"
        }
    }
}

/// No fill: the text on the surface itself, as a row without focus or a
/// control without the pointer draws it. Clear composites to the backdrop.
private let atRest = Color.clear

// MARK: - Appearances

/// One of the system's high-contrast appearances, answering `bestMatch` the
/// way the system's own does while Increase Contrast is on.
private final class HighContrastAppearance: NSAppearance, @unchecked Sendable {
    var answer: NSAppearance.Name = .accessibilityHighContrastAqua

    override func bestMatch(from appearances: [NSAppearance.Name]) -> NSAppearance.Name? {
        appearances.contains(answer) ? answer : super.bestMatch(from: appearances)
    }

    /// `AquaAX` or `DarkAquaAX` from the system's appearance bundle.
    static func load(_ catalogue: String, answering answer: NSAppearance.Name) -> HighContrastAppearance? {
        guard let bundle = Bundle(path: "/System/Library/CoreServices/SystemAppearance.bundle"),
              let appearance = HighContrastAppearance(appearanceNamed: NSAppearance.Name(catalogue), bundle: bundle)
        else { return nil }
        appearance.answer = answer
        return appearance
    }
}

/// `colour` as it resolves in `appearance`, with Reduce Transparency stated
/// rather than read from this Mac (`ReduceTransparencySource`).
@MainActor
private func resolve(_ colour: Color, in appearance: NSAppearance, reduceTransparency: Bool = false)
    -> ObsidianRGBA?
{
    Tokens.Palette.ReduceTransparencySource.$override.withValue(reduceTransparency) {
        var resolved: ObsidianRGBA?
        appearance.performAsCurrentDrawingAppearance { resolved = ObsidianMeasure.rgba(colour) }
        return resolved
    }
}

/// Light and dark, each with its endpoints.
@MainActor
private func defaultContexts() throws -> [(appearance: NSAppearance, endpoints: [ObsidianMeasure.RGB])] {
    let surface = Tokens.Palette.MaterialSurface.self
    let light = try #require(NSAppearance(named: .aqua))
    let dark = try #require(NSAppearance(named: .darkAqua))
    let lightEnds = [surface.light.overDarkContent, surface.light.overMidContent, surface.light.overLightContent]
        .compactMap { ObsidianMeasure.rgb($0) }
    let darkEnds = [surface.dark.overDarkContent, surface.dark.overDimContent, surface.dark.overMidContent,
                    surface.dark.overLightContent].compactMap { ObsidianMeasure.rgb($0) }
    #expect(lightEnds.count == 3 && darkEnds.count == 4, "the recorded material endpoints were not read")
    return [(light, lightEnds), (dark, darkEnds)]
}

/// `role` over `backdrop`, at the worst of the fills it is drawn on.
@MainActor
private func ratio(_ role: PopoverTextRole, in appearance: NSAppearance, over backdrop: ObsidianMeasure.RGB,
                   reduceTransparency: Bool = false) throws -> Double
{
    let ink = try #require(resolve(role.token, in: appearance, reduceTransparency: reduceTransparency),
                           "\(role) did not resolve")
    guard !role.fills.isEmpty else { return ObsidianMeasure.ratio(of: ink, over: backdrop) }
    var worst = Double.infinity
    for fill in role.fills {
        let paint = try #require(resolve(fill, in: appearance, reduceTransparency: reduceTransparency),
                                 "a fill under \(role) did not resolve")
        worst = min(worst, ObsidianMeasure.ratio(of: ink, over: ObsidianMeasure.over(paint, backdrop)))
    }
    return worst
}

// MARK: - Increase Contrast: DESIGN §10's own context

@MainActor
@Test func increaseContrastMeetsDesignTen() throws {
    let appearances = try [
        #require(HighContrastAppearance.load("AquaAX", answering: .accessibilityHighContrastAqua),
                 "the system's AquaAX appearance could not be loaded"),
        #require(HighContrastAppearance.load("DarkAquaAX", answering: .accessibilityHighContrastDarkAqua),
                 "the system's DarkAquaAX appearance could not be loaded"),
    ]
    var shortfalls: [KnownShortfall] = []
    for appearance in appearances {
        // The appearance is the high-contrast one: its own `labelColor` is
        // opaque, which the ordinary appearances' (84.7 %) is not.
        let label = try #require(resolve(Color(nsColor: .labelColor), in: appearance))
        #expect(label.alpha > 0.99, "\(appearance.name.rawValue) did not resolve as high contrast")

        // The substitution DESIGN §10 states: the quiet roles are drawn in
        // `secondaryLabelColor` here.
        let tertiary = try #require(resolve(Tokens.Palette.textTertiary, in: appearance))
        let secondary = try #require(resolve(Color(nsColor: .secondaryLabelColor), in: appearance))
        #expect(tertiary == secondary, """
        \(appearance.name.rawValue): textTertiary resolves to \(tertiary), not secondaryLabelColor \(secondary)
        """)

        let backgroundColour = try #require(resolve(Tokens.Palette.opaqueBackground, in: appearance))
        let background = ObsidianMeasure.RGB(red: backgroundColour.red, green: backgroundColour.green,
                                             blue: backgroundColour.blue)
        for role in PopoverTextRole.allCases {
            let measured = try ratio(role, in: appearance, over: background)
            if measured < 4.5 { note(role, at: appearance.name.rawValue, measured: measured, in: &shortfalls) }
        }
    }
    expectShortfalls(shortfalls, match: increaseContrastBelowFloor, in: "Increase Contrast")
}

/// What falls under 4.5:1 under Increase Contrast: nothing.
///
/// **It held one entry until the M6b review**, found in M6b when text drawn
/// on a control was first measured over the control's own fill rather than
/// over the window. DESIGN §10 made every chip and button fill the opaque
/// `unemphasizedSelectedContentBackgroundColor` under Increase Contrast, and
/// in the dark high-contrast appearance that system colour is `#D4D4D4` — a
/// light grey under white `labelColor` text: 1.48:1 for a chip's title,
/// `+ context` while on, the error's button and a focused row's title, and
/// 1.32:1 for a focused row's detail (measured in `DarkAquaAX`, 2026-10-19).
/// The dark high-contrast fill is now an opaque `#464646`
/// (`theDarkHighContrastFillClearsTheFloor`), the lead's default for the
/// owner to confirm or reverse (OWNER-CHECKS 270). A shortfall found later is
/// listed here with its ratio, as the other contexts' are: it may not grow,
/// may not fall, and is taken out when fixed.
private let increaseContrastBelowFloor: [KnownShortfall] = []

/// Every chip and button level, with the wash DESIGN §10 states for each in
/// light and dark.
private let controlLevels: [(name: String, colour: Color, light: Double, dark: Double)] = [
    ("chip", Tokens.Palette.chipBackground, 0.05, 0.08),
    ("chip hover", Tokens.Palette.chipBackgroundHover, 0.08, 0.12),
    ("chip pressed", Tokens.Palette.chipBackgroundPressed, 0.11, 0.16),
    ("button", Tokens.Palette.buttonBackground, 0.07, 0.10),
    ("button hover", Tokens.Palette.buttonBackgroundHover, 0.11, 0.15),
    ("button pressed", Tokens.Palette.buttonBackgroundPressed, 0.15, 0.20),
]

/// The dark high-contrast control fill (the M6b review's L1): an opaque
/// **`#464646`** — `darkAqua`'s own `unemphasizedSelectedContentBackgroundColor`,
/// a step lighter than the `#323232` window, so a chip still reads as a chip
/// inside its 1 pt white 32 % border — in place of the system colour, which
/// resolves to `#D4D4D4` in `DarkAquaAX`. Measured there: the text drawn on a
/// control — `labelColor`, and `secondaryLabelColor` for a focused row's
/// detail and a disabled row's title — clears 4.5:1 over it at every chip and
/// button level, rest, hover and pressed alike, since all six are the one
/// opaque fill under Increase Contrast.
@MainActor
@Test func theDarkHighContrastFillClearsTheFloor() throws {
    let appearance = try #require(HighContrastAppearance.load("DarkAquaAX",
                                                              answering: .accessibilityHighContrastDarkAqua))
    let label = try #require(resolve(Color(nsColor: .labelColor), in: appearance))
    let secondary = try #require(resolve(Color(nsColor: .secondaryLabelColor), in: appearance))
    let window = try #require(resolve(Tokens.Palette.opaqueBackground, in: appearance))
    let opaque = try #require(resolve(Tokens.Palette.opaqueControlBackground, in: appearance))
    let fill = ObsidianMeasure.RGB(red: opaque.red, green: opaque.green, blue: opaque.blue)
    #expect(opaque.alpha > 0.99 && fill.hex == "#464646", "the dark high-contrast control fill is \(opaque)")
    let labelRatio = ObsidianMeasure.ratio(of: label, over: fill)
    let secondaryRatio = ObsidianMeasure.ratio(of: secondary, over: fill)
    #expect(labelRatio >= 4.5 && abs(labelRatio - 9.44) < 0.05, "labelColor over \(fill.hex): \(labelRatio):1")
    #expect(secondaryRatio >= 4.5 && abs(secondaryRatio - 5.59) < 0.05,
            "secondaryLabelColor over \(fill.hex): \(secondaryRatio):1")
    let windowRGB = ObsidianMeasure.RGB(red: window.red, green: window.green, blue: window.blue)
    #expect(ObsidianMeasure.contrast(fill, windowRGB) > 1.1, "the fill is the window's own grey")
    for level in controlLevels {
        let paint = try #require(resolve(level.colour, in: appearance))
        let ground = ObsidianMeasure.over(paint, windowRGB)
        #expect(paint == opaque, "\(level.name) is \(paint), not the opaque fill")
        #expect(ObsidianMeasure.ratio(of: label, over: ground) >= 4.5, "labelColor over \(level.name)")
        #expect(ObsidianMeasure.ratio(of: secondary, over: ground) >= 4.5, "secondaryLabelColor over \(level.name)")
    }
    // The system colour it departs from, for the record: `#D4D4D4`, white
    // text 1.48:1 over it.
    let system = try #require(resolve(Color(nsColor: .unemphasizedSelectedContentBackgroundColor), in: appearance))
    let systemRGB = ObsidianMeasure.RGB(red: system.red, green: system.green, blue: system.blue)
    #expect(systemRGB.hex == "#D4D4D4", "DarkAquaAX's unemphasized fill is \(systemRGB.hex)")
    #expect(abs(ObsidianMeasure.ratio(of: label, over: systemRGB) - 1.48) < 0.05)
}

// MARK: - Reduce Transparency alone: §10's other half

/// What falls under 4.5:1 with Reduce Transparency on and Increase Contrast
/// off: the plain appearance over the opaque `windowBackgroundColor`
/// (`#ECECEC` in light, `#323232` in dark; `#FFFFFF` and `#1E1E1E` on
/// macOS 27 — `opaqueWindow`). `secondaryLabelColor` is black
/// 49.8 % in light (3.82:1 there, 5.06:1 in dark, measured 2026-10-10), and
/// since M6b it is what the quiet roles draw here too: `textTertiary` takes
/// the Increase Contrast substitution under Reduce Transparency alone
/// (`reduceTransparencyBringsTheQuietSubstitution`). Until then they drew
/// `tertiaryLabelColor`, 1.86:1 in light and 2.19:1 in dark. On the bare
/// surface the dark shortfall went and the light one rose to
/// `secondaryLabelColor`'s own.
///
/// **Not over the fills** (the M6b review). A list row with focus or the
/// pointer on it, and the Stop, What's sent and pull-down controls while
/// hovered, draw their quiet text — and a disabled row its `textSecondary`
/// title — over the chip's fill, which Reduce Transparency alone leaves a
/// translucent wash: white 8 % over `#323232` is `#424242`, where
/// `secondaryLabelColor` measures **4.30:1** in dark; black 5 % over
/// `#ECECEC` is `#E0E0E0`, **3.73:1** in light (measured 2026-10-20). The
/// opaque high-contrast fill would not lift them — it measures lower still
/// (`reduceTransparencyKeepsItsWashes`) — so they are listed, for the owner
/// (OWNER-CHECKS 271).
///
/// The list may not grow and no entry may fall; each goes to the owner
/// (OWNER-CHECKS items 126 and 271) — `textSecondaryStrong`, offered and not
/// drawn, would take the sent prompt to 6.80:1. Each entry names every role
/// that falls short with it, so a role added to the audit cannot hide in a
/// token's entry (M6b added the notice, the list details and the
/// context-line controls; the review, the Stop control, the list's labels
/// and a disabled row's title), and a reading on a fill is its own entry.
///
/// **On macOS 27 the background is lighter in light and darker in dark**
/// (`opaqueWindow`), so every reading rises: the light shortfalls stay, at
/// 3.95:1 on the bare background and 3.86:1 over the fill, and the dark ones
/// go — 5.15:1 over the fill, 5.89:1 bare (measured 2026-11-16). No role
/// falls under 4.5:1 there that did not on macOS 15.
private let reduceTransparencyBelowFloor: [KnownShortfall] = macOS27Window ? [
    KnownShortfall("light", "textSecondary", 3.95, roles: ["status line"]),
    KnownShortfall("light", "textSecondary on its fill", 3.86, roles: ["disabled list row"]),
    KnownShortfall("light", "textTertiary", 3.95, roles: ["list label"]),
    KnownShortfall("light", "textTertiary on its fill", 3.86, roles: ["list detail"]),
] : [
    KnownShortfall("light", "textSecondary", 3.82, roles: ["status line"]),
    KnownShortfall("light", "textSecondary on its fill", 3.73, roles: ["disabled list row"]),
    KnownShortfall("light", "textTertiary", 3.82, roles: ["list label"]),
    KnownShortfall("light", "textTertiary on its fill", 3.73, roles: ["list detail"]),
    KnownShortfall("dark", "textSecondary on its fill", 4.30, roles: ["disabled list row"]),
    KnownShortfall("dark", "textTertiary on its fill", 4.30, roles: ["list detail"]),
]

/// The opaque background Reduce Transparency alone draws the popover over is
/// the system's `windowBackgroundColor`, and macOS 27 changed it: `#FFFFFF`
/// in light and `#1E1E1E` in dark, where macOS 15 resolved `#ECECEC` and
/// `#323232` (measured 2026-11-16 on 26B131). `labelColor`,
/// `secondaryLabelColor`, `tertiaryLabelColor`, the chip and button washes,
/// `unemphasizedSelectedContentBackgroundColor` and the high-contrast
/// appearances measure as before. So the readings over that background are
/// recorded per system — macOS 15's below 27 (14 and 26 unmeasured, and held
/// to them), macOS 27's from 27 — and each test that uses them checks the
/// background it was recorded over first.
private let macOS27Window = ProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 27

/// The hex `windowBackgroundColor` resolves to in light and in dark, on the
/// system the records were measured on.
private let opaqueWindow: (light: String, dark: String) = macOS27Window
    ? ("#FFFFFF", "#1E1E1E") : ("#ECECEC", "#323232")

/// A recorded shortfall: where (an appearance or an endpoint), which token,
/// the worst ratio measured there, and every role drawn in it that falls
/// short.
private struct KnownShortfall: CustomStringConvertible {
    let place: String
    let token: String
    let ratio: Double
    let roles: Set<String>

    init(_ place: String, _ token: String, _ ratio: Double, roles: Set<String>) {
        self.place = place
        self.token = token
        self.ratio = ratio
        self.roles = roles
    }

    var description: String {
        "\(token) at \(place): \(String(format: "%.2f", ratio)):1, \(roles.sorted().joined(separator: ", "))"
    }
}

/// Holds what was measured under 4.5:1 against what is recorded: every
/// shortfall is listed, none fell, no listed one is fixed and left in the
/// list, and each lists exactly the roles that fall short in it.
private func expectShortfalls(_ measured: [KnownShortfall], match known: [KnownShortfall], in context: String) {
    for shortfall in measured {
        guard let entry = known.first(where: { $0.place == shortfall.place && $0.token == shortfall.token }) else {
            Issue.record("\(context): \(shortfall) is under DESIGN §10's 4.5:1 and not a known shortfall")
            continue
        }
        #expect(shortfall.ratio >= entry.ratio - 0.05,
                "\(context): \(shortfall.token) at \(shortfall.place) fell to \(shortfall) from \(entry.ratio):1")
        #expect(shortfall.roles == entry.roles,
                "\(context): \(shortfall.token) at \(shortfall.place) falls short for \(shortfall.roles.sorted()), recorded \(entry.roles.sorted())")
    }
    // Every listed shortfall is still one: a fixed entry is taken out of the
    // list, never left to excuse a later regression.
    for entry in known where !measured.contains(where: { $0.place == entry.place && $0.token == entry.token }) {
        Issue.record("\(context): \(entry.token) at \(entry.place) is no longer under 4.5:1 — remove it from the list")
    }
}

/// Adds a measurement to the shortfalls it belongs with.
private func note(_ role: PopoverTextRole, at place: String, measured: Double, in shortfalls: inout [KnownShortfall]) {
    if let index = shortfalls.firstIndex(where: { $0.place == place && $0.token == role.shortfallToken }) {
        let old = shortfalls[index]
        shortfalls[index] = KnownShortfall(place, old.token, min(old.ratio, measured), roles: old.roles.union([role.name]))
    } else {
        shortfalls.append(KnownShortfall(place, role.shortfallToken, measured, roles: [role.name]))
    }
}

/// M6b, the lead's default for OWNER-CHECKS 126's second question: Reduce
/// Transparency alone brings the quiet roles' `secondaryLabelColor`
/// substitution, as Increase Contrast does — and only Reduce Transparency
/// does it: in the plain appearances with the setting off they stay
/// `tertiaryLabelColor`.
@MainActor
@Test func reduceTransparencyBringsTheQuietSubstitution() throws {
    for name in [NSAppearance.Name.aqua, .darkAqua] {
        let appearance = try #require(NSAppearance(named: name))
        let secondary = try #require(resolve(Color(nsColor: .secondaryLabelColor), in: appearance))
        let tertiary = try #require(resolve(Color(nsColor: .tertiaryLabelColor), in: appearance))
        #expect(secondary != tertiary, "\(name.rawValue): the two system colours are the same")

        let reduced = try #require(resolve(Tokens.Palette.textTertiary, in: appearance, reduceTransparency: true))
        #expect(reduced == secondary, """
        \(name.rawValue), Reduce Transparency: textTertiary resolves to \(reduced), not secondaryLabelColor \(secondary)
        """)
        let plain = try #require(resolve(Tokens.Palette.textTertiary, in: appearance, reduceTransparency: false))
        #expect(plain == tertiary, """
        \(name.rawValue), no setting: textTertiary resolves to \(plain), not tertiaryLabelColor \(tertiary)
        """)
    }
}

/// The seam reads the system when nothing overrides it — so the app, which
/// never sets the override, follows the user's setting. On a Mac with the
/// setting off the runtime comparison cannot tell the system from a constant
/// `false`, so the source is read too.
@MainActor
@Test func theReduceTransparencySourceReadsTheSystem() throws {
    #expect(Tokens.Palette.ReduceTransparencySource.override == nil)
    #expect(Tokens.Palette.ReduceTransparencySource.current
        == NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency)
    for stated in [false, true] {
        Tokens.Palette.ReduceTransparencySource.$override.withValue(stated) {
            #expect(Tokens.Palette.ReduceTransparencySource.current == stated)
        }
    }

    let tokens = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Packages/GlintUI/Sources/GlintUI/DesignSystem/Tokens.swift")
    let lines = codeLines(of: try String(contentsOf: tokens, encoding: .utf8))
    let current = functionBody("block", in: ["func block() {"] + lines.drop { !$0.contains("static var current: Bool") }
        .dropFirst()).map(\.line).joined()
    #expect(current.contains("override ?? NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency"),
            "ReduceTransparencySource.current no longer falls back to the system's setting: \(current)")
    let provider = functionBody("block", in: ["func block() {"] + lines.drop { !$0.contains("nsTextTertiary = dynamic") }
        .dropFirst()).map(\.line).joined()
    #expect(provider.contains("reduceTransparency: ReduceTransparencySource.current"),
            "textTertiary's provider no longer asks ReduceTransparencySource: \(provider)")
}

@MainActor
@Test func reduceTransparencyAloneListsItsShortfalls() throws {
    let contexts = try [
        ("light", #require(NSAppearance(named: .aqua))),
        ("dark", #require(NSAppearance(named: .darkAqua))),
    ]
    var shortfalls: [KnownShortfall] = []
    for (name, appearance) in contexts {
        let backgroundColour = try #require(resolve(Tokens.Palette.opaqueBackground, in: appearance))
        #expect(backgroundColour.alpha > 0.99, "the opaque background is not opaque in \(name)")
        let background = ObsidianMeasure.RGB(red: backgroundColour.red, green: backgroundColour.green,
                                             blue: backgroundColour.blue)
        #expect(background.hex == (name == "dark" ? opaqueWindow.dark : opaqueWindow.light),
                "\(name): the opaque background is \(background.hex), not the one the shortfalls were measured over")
        for role in PopoverTextRole.allCases {
            let measured = try ratio(role, in: appearance, over: background, reduceTransparency: true)
            if measured < 4.5 { note(role, at: name, measured: measured, in: &shortfalls) }
        }
    }
    expectShortfalls(shortfalls, match: reduceTransparencyBelowFloor, in: "Reduce Transparency")
}

/// Reduce Transparency alone keeps the chips' translucent washes (DESIGN
/// §10), and the M6b review measured why it should: the opaque fill
/// Increase Contrast draws — `unemphasizedSelectedContentBackgroundColor`,
/// `#DCDCDC` in light and `#464646` in dark as the plain appearances resolve
/// it — would put `secondaryLabelColor` **lower** than the wash does (3.70
/// against 3.73:1 in light, 4.14 against 4.30:1 in dark), not over 4.5:1. So
/// the shortfalls over the fill stay listed for the owner, and what would
/// clear them is a stronger ink, not a fill: `textSecondaryStrong`, offered
/// and drawn by nothing (OWNER-CHECKS 233, 271), measures 6.49 and 5.10:1
/// over the same washes.
///
/// On macOS 27's background (`opaqueWindow`) the washes measure 3.86:1 in
/// light and 5.15:1 in dark, `textSecondaryStrong` 6.96 and 6.25:1, and the
/// opaque fill is still lower than the wash in both — the argument holds.
@MainActor
@Test func reduceTransparencyKeepsItsWashes() throws {
    for (appearance, dark) in try plainAppearances() {
        let washes = try #require(resolve(Tokens.Palette.chipBackground, in: appearance, reduceTransparency: true))
        #expect(close(washes, wash(dark ? 0.08 : 0.05, dark: dark)),
                "\(appearance.name.rawValue), Reduce Transparency: the chip's fill is \(washes)")

        let windowColour = try #require(resolve(Tokens.Palette.opaqueBackground, in: appearance, reduceTransparency: true))
        let window = ObsidianMeasure.RGB(red: windowColour.red, green: windowColour.green, blue: windowColour.blue)
        #expect(window.hex == (dark ? opaqueWindow.dark : opaqueWindow.light),
                "\(appearance.name.rawValue): the opaque background is \(window.hex)")
        let quiet = try #require(resolve(Tokens.Palette.textTertiary, in: appearance, reduceTransparency: true))
        let overWash = ObsidianMeasure.ratio(of: quiet, over: ObsidianMeasure.over(washes, window))
        let opaque = try #require(resolve(Color(nsColor: .unemphasizedSelectedContentBackgroundColor), in: appearance,
                                          reduceTransparency: true))
        let opaqueRGB = ObsidianMeasure.RGB(red: opaque.red, green: opaque.green, blue: opaque.blue)
        let overOpaque = ObsidianMeasure.ratio(of: quiet, over: opaqueRGB)
        let strong = try #require(resolve(Tokens.Palette.textSecondaryStrong, in: appearance, reduceTransparency: true))
        let strongOverWash = ObsidianMeasure.ratio(of: strong, over: ObsidianMeasure.over(washes, window))

        let recorded = switch (dark, macOS27Window) {
        case (true, false): (wash: 4.30, opaque: 4.14, hex: "#464646", strong: 5.10)
        case (false, false): (wash: 3.73, opaque: 3.70, hex: "#DCDCDC", strong: 6.49)
        case (true, true): (wash: 5.15, opaque: 4.14, hex: "#464646", strong: 6.25)
        case (false, true): (wash: 3.86, opaque: 3.70, hex: "#DCDCDC", strong: 6.96)
        }
        #expect(abs(overWash - recorded.wash) < 0.02, "\(appearance.name.rawValue): over the wash \(overWash):1")
        #expect(opaqueRGB.hex == recorded.hex, "\(appearance.name.rawValue): the opaque fill is \(opaqueRGB.hex)")
        #expect(abs(overOpaque - recorded.opaque) < 0.02, "\(appearance.name.rawValue): over it \(overOpaque):1")
        #expect(overOpaque < overWash, "\(appearance.name.rawValue): the opaque fill would lift the quiet text")
        #expect(strongOverWash >= 4.5 && abs(strongOverWash - recorded.strong) < 0.02,
                "\(appearance.name.rawValue): textSecondaryStrong over the wash \(strongOverWash):1")
    }
}

// MARK: - The default context

/// The endpoints where even `labelColor` is under 4.5:1 — the dark material's
/// upper range. Measured 2026-10-10 on this Mac (composited `labelColor`,
/// white 84.7 %; pure white over `#B6B6B6` is the 2.03:1 `Tokens.swift`
/// quotes). The alternative for the owner: `.popover` in dark resolves
/// `#1B1B1B`–`#8B8B8B` (glass research §5.1), where label text at the bright
/// end measures ≥ 2.92:1 instead.
private let materialLimitation: [(endpoint: String, labelRatio: Double)] = [
    ("#727272", 3.98),
    ("#B6B6B6", 1.84),
]

private let materialAlternative = ".popover in dark, ≥ 2.92:1 at its bright end (glass research §8)"

/// Body text under the floor outside the limitation, with its measured ratio.
/// The list may not grow and no entry may fall; each goes to the owner.
/// Measured 2026-10-10: `secondaryLabelColor` in light is black 49.8 %, which
/// reaches 3.95:1 on pure white and so cannot reach 4.5:1 over any of the
/// light material's endpoints; in dark it is white 54.9 %, 4.01:1 at the dim
/// point. M6b added the notice's sentence, which draws the same token and
/// falls short with it at the same four endpoints — and found one more when
/// text on a control was first measured over the control's fill: the error's
/// button title while **pressed** (white 20 % over the dim point) measures
/// 4.23:1 there; at rest and hovered it clears the floor, and so does every
/// chip level. The M6b review measured a disabled row's title — every row of
/// What's sent, the first focused as the list opens — over the chip's fill
/// the focused row is drawn on: 3.01, 3.52 and 3.77:1 over the light
/// endpoints and 3.44:1 at the dark dim point (5.27:1 at `#1B1B1B`), each a
/// little under the same token on the bare surface.
private let secondaryRoles: Set<String> = ["status line"]
private let knownBelowFloor: [KnownShortfall] = [
    KnownShortfall("#A4A4A4", "textSecondary", 3.12, roles: secondaryRoles),
    KnownShortfall("#A4A4A4", "textSecondary on its fill", 3.01, roles: ["disabled list row"]),
    KnownShortfall("#D3D3D3", "textSecondary", 3.62, roles: secondaryRoles),
    KnownShortfall("#D3D3D3", "textSecondary on its fill", 3.52, roles: ["disabled list row"]),
    KnownShortfall("#F2F2F2", "textSecondary", 3.86, roles: secondaryRoles),
    KnownShortfall("#F2F2F2", "textSecondary on its fill", 3.77, roles: ["disabled list row"]),
    KnownShortfall("#494949", "textSecondary", 4.01, roles: secondaryRoles),
    KnownShortfall("#494949", "textSecondary on its fill", 3.44, roles: ["disabled list row"]),
    KnownShortfall("#494949", "textPrimary on its fill", 4.23, roles: ["button title"]),
]

/// The quiet roles' readings (`textTertiary`), per endpoint, for the roles
/// drawn on the bare surface — the footer and a list's labels. Readings, not
/// exemptions: DESIGN §10 sets them no target in this context.
private let quietReadings: [String: Double] = [
    "#A4A4A4": 1.73, "#D3D3D3": 1.83, "#F2F2F2": 1.87,
    "#1B1B1B": 2.25, "#494949": 1.98, "#727272": 1.60, "#B6B6B6": 1.21,
]

/// The same for the quiet roles drawn on the chip's fill as well — the
/// context line inside What's sent's control, the Stop control, a list row's
/// detail and status, the pull-downs — at the worst of rest and the fill
/// (the M6b review, 2026-10-20): the fill sits between the text and the
/// backdrop's own tone, so each reads a little lower.
private let quietReadingsOnFill: [String: Double] = [
    "#A4A4A4": 1.71, "#D3D3D3": 1.81, "#F2F2F2": 1.85,
    "#1B1B1B": 2.22, "#494949": 1.84, "#727272": 1.52, "#B6B6B6": 1.19,
]

@MainActor
@Test func theDefaultContextKeepsBodyTextAtTheFloor() throws {
    let limited = Set(materialLimitation.map(\.endpoint))
    var shortfalls: [KnownShortfall] = []
    for context in try defaultContexts() {
        for endpoint in context.endpoints where !limited.contains(endpoint.hex) {
            for role in PopoverTextRole.allCases where role.isBody {
                let measured = try ratio(role, in: context.appearance, over: endpoint)
                if measured < 4.5 { note(role, at: endpoint.hex, measured: measured, in: &shortfalls) }
            }
        }
    }
    expectShortfalls(shortfalls, match: knownBelowFloor, in: "The default context")
}

@MainActor
@Test func quietReadingsMayNotFall() throws {
    // The second oracle: DESIGN §10 itself says the quiet colour cannot reach
    // the target, which is why these are readings and not a floor.
    let design = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("docs/DESIGN.md")
    let text = try String(contentsOf: design, encoding: .utf8)
    #expect(text.contains("cannot reach 4.5:1 over any background"),
            "DESIGN §10 no longer says tertiaryLabelColor cannot reach 4.5:1 — re-read the audit's basis")

    var read = 0
    for context in try defaultContexts() {
        for endpoint in context.endpoints {
            for role in PopoverTextRole.allCases where !role.isBody {
                let readings = role.fills.isEmpty ? quietReadings : quietReadingsOnFill
                let recorded = try #require(readings[endpoint.hex], "no reading recorded for \(endpoint.hex)")
                let measured = try ratio(role, in: context.appearance, over: endpoint)
                #expect(measured >= recorded - 0.05, """
                \(role) over \(endpoint.hex) fell to \(String(format: "%.2f", measured)):1 from \(recorded):1
                """)
                read += 1
            }
        }
    }
    let quietRoles = PopoverTextRole.allCases.filter { !$0.isBody }
    // M10a: the history's detail and labels; the context line, its
    // controls, the footer and Stop left the system tokens.
    #expect(quietRoles.count == 2, "the quiet roles are \(quietRoles)")
    #expect(quietRoles.filter { !$0.fills.isEmpty }.count == 1, "the quiet roles drawn on a fill are \(quietRoles)")
    #expect(Set(quietReadings.keys) == Set(quietReadingsOnFill.keys), "the two tables name different endpoints")
    #expect(read == quietReadings.count * quietRoles.count, "the quiet roles were not read at every endpoint")
}

@MainActor
@Test func theMaterialLimitationIsOnlyWhereLabelTextFails() throws {
    #expect(materialAlternative.contains(".popover"))
    var failing: [String: Double] = [:]
    var measuredAt: [String: Double] = [:]
    for context in try defaultContexts() {
        for endpoint in context.endpoints {
            // `.result`: `labelColor` straight on the surface — a chip title
            // is measured over its own fill since M6b.
            let label = try ratio(.result, in: context.appearance, over: endpoint)
            measuredAt[endpoint.hex] = label
            if label < 4.5 { failing[endpoint.hex] = label }
        }
    }
    // An endpoint is in the limitation only by failing there, and every
    // endpoint that fails is in it.
    #expect(Set(failing.keys) == Set(materialLimitation.map(\.endpoint)), "labelColor fails at \(failing)")
    for entry in materialLimitation {
        let measured = try #require(measuredAt[entry.endpoint], "\(entry.endpoint) is not a recorded endpoint")
        #expect(measured < 4.5, "labelColor passes at \(entry.endpoint) (\(measured):1) — it is not a limitation")
        #expect(abs(measured - entry.labelRatio) < 0.05,
                "labelColor at \(entry.endpoint) measures \(measured):1, recorded \(entry.labelRatio):1")
    }
}

/// The audit resolves what it says it resolves: the popover's tokens follow
/// the appearance, so a token turned static would not pass silently.
@MainActor
@Test func thePopoverTokensFollowTheAppearance() throws {
    let light = try #require(NSAppearance(named: .aqua))
    let dark = try #require(NSAppearance(named: .darkAqua))
    for role in PopoverTextRole.allCases {
        let inLight = try #require(resolve(role.token, in: light))
        let inDark = try #require(resolve(role.token, in: dark))
        #expect(inLight != inDark, "\(role) resolves the same in light and dark")
    }
}

/// The roles are the views' own tokens: each view the audit names still draws
/// the token the audit measures it in, and the fill it measures it over,
/// read from its source. A view that changed its colour or its fill without
/// the audit would otherwise leave the audit measuring a colour nobody draws
/// — the switch to `textSecondaryStrong` (OWNER-CHECKS) is one line in a
/// view and one here. The M6b review added the fills: a role measured on the
/// bare surface while its view draws it over the chip's fill on focus or
/// hover is how a 4.30:1 passed as 5.06:1.
@Test func theAuditsRolesAreTheViewsTokens() throws {
    let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/GlintUI/Views")
    let expected: [(file: String, type: String, draws: [String])] = [
        ("Rows.swift", "struct StatusLine", [".foregroundStyle(Tokens.Palette.textSecondary)"]),
        ("PanelListView.swift", "struct PanelRowView",
         [".foregroundStyle(Tokens.Palette.textTertiary)",
          "row.isEnabled ? Tokens.Palette.textPrimary : Tokens.Palette.textSecondary",
          "if isFocused || isHovering {", "shape.fill(Tokens.Palette.chipBackground)"]),
        ("Rows.swift", "struct ActionButtonRow", [".foregroundStyle(Tokens.Palette.textPrimary)", "palette: .button"]),
        ("PanelListView.swift", "private struct GroupLabel", [".foregroundStyle(Tokens.Palette.textTertiary)"]),
    ]
    for entry in expected {
        let lines = codeLines(of: try String(contentsOf: views.appendingPathComponent(entry.file), encoding: .utf8))
        guard let start = lines.firstIndex(where: { $0.contains(entry.type) }) else {
            Issue.record("\(entry.file) has no \(entry.type)")
            continue
        }
        let block = functionBody("block", in: ["func block() {"] + lines[(start + 1)...]).map(\.line).joined()
        for draw in entry.draws {
            #expect(block.contains(draw), "\(entry.type) no longer draws \(draw) — update the audit's role with it")
        }
    }
}

/// **The rows on the glass draw the glass's inks, from one place** (M10a
/// lane P1; lane C's question): the notice, the error row and ⌘S's card —
/// like the act card, its steps and the working line — read `CardInk`, which
/// is `Tokens.Palette.glassPrimaryInk` / `glassSecondaryInk`, white and
/// `#C7C7C7`, never a system label role measured over a light material the
/// popover no longer has (it is always dark). Their contrast per clearness
/// step, and at 4.5:1 on the solid surface, is `GlassTests`'s. Mutation: a
/// row back on `Tokens.Palette.textSecondary`.
@Test func theGlassRowsDrawTheGlassInks() throws {
    let views = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/GlintUI/Views")
    let rows: [(file: String, type: String)] = [
        ("Rows.swift", "struct NoticeRow"), ("Rows.swift", "struct ErrorRow"),
        ("MemoryCardView.swift", "struct MemoryCardView"),
    ]
    for row in rows {
        let lines = codeLines(of: try String(contentsOf: views.appendingPathComponent(row.file), encoding: .utf8))
        guard let start = lines.firstIndex(where: { $0.contains(row.type) }) else {
            Issue.record("\(row.file) has no \(row.type)")
            continue
        }
        let block = functionBody("block", in: ["func block() {"] + lines[(start + 1)...]).map(\.line).joined()
        #expect(block.contains("CardInk."), "\(row.type) draws no glass ink")
        for role in ["Tokens.Palette.textPrimary", "Tokens.Palette.textSecondary", "Tokens.Palette.textTertiary",
                     "Tokens.Palette.warning"] {
            #expect(!block.contains(role), "\(row.type) still draws \(role)")
        }
    }
    let cards = codeLines(of: try String(contentsOf: views.deletingLastPathComponent()
        .appendingPathComponent("DesignSystem/Cards.swift"), encoding: .utf8)).joined()
    #expect(cards.contains("GlassDarkening.primaryInk") || cards.contains("Tokens.Palette.glassPrimaryInk"),
            "CardInk is not the glass's ink")
}

// MARK: - Increase Contrast's other tokens (DESIGN §10)

/// The two high-contrast appearances, with whether each is dark.
@MainActor
private func highContrastAppearances() throws -> [(appearance: NSAppearance, dark: Bool)] {
    try [
        (#require(HighContrastAppearance.load("AquaAX", answering: .accessibilityHighContrastAqua),
                  "the system's AquaAX appearance could not be loaded"), false),
        (#require(HighContrastAppearance.load("DarkAquaAX", answering: .accessibilityHighContrastDarkAqua),
                  "the system's DarkAquaAX appearance could not be loaded"), true),
    ]
}

/// The two plain appearances, with whether each is dark.
@MainActor
private func plainAppearances() throws -> [(appearance: NSAppearance, dark: Bool)] {
    try [(#require(NSAppearance(named: .aqua)), false), (#require(NSAppearance(named: .darkAqua)), true)]
}

/// Black in light, white in dark, at an alpha — how §10 states its washes.
private func wash(_ alpha: Double, dark: Bool) -> ObsidianRGBA {
    dark ? .white(alpha) : .black(alpha)
}

private func close(_ one: ObsidianRGBA, _ other: ObsidianRGBA) -> Bool {
    abs(one.red - other.red) < 0.002 && abs(one.green - other.green) < 0.002
        && abs(one.blue - other.blue) < 0.002 && abs(one.alpha - other.alpha) < 0.002
}

/// `color.hairline`: black 8 % / white 12 %, and black 24 % / white 32 %
/// under Increase Contrast (DESIGN §10).
@MainActor
@Test func increaseContrastRaisesTheHairline() throws {
    for (appearance, dark) in try plainAppearances() {
        let hairline = try #require(resolve(Tokens.Palette.hairline, in: appearance))
        #expect(close(hairline, wash(dark ? 0.12 : 0.08, dark: dark)), "\(appearance.name.rawValue): \(hairline)")
    }
    for (appearance, dark) in try highContrastAppearances() {
        let hairline = try #require(resolve(Tokens.Palette.hairline, in: appearance))
        #expect(close(hairline, wash(dark ? 0.32 : 0.24, dark: dark)), "\(appearance.name.rawValue): \(hairline)")
    }
}

/// The chip and button washes at their stated alphas, and every one of them
/// the opaque `opaqueControlBackground` under Increase Contrast (DESIGN §10):
/// the system's `unemphasizedSelectedContentBackgroundColor` in the light
/// high-contrast appearance, `#464646` in the dark one
/// (`theDarkHighContrastFillClearsTheFloor`).
@MainActor
@Test func increaseContrastMakesChipsAndButtonsOpaque() throws {
    for (appearance, dark) in try plainAppearances() {
        for level in controlLevels {
            let fill = try #require(resolve(level.colour, in: appearance))
            #expect(close(fill, wash(dark ? level.dark : level.light, dark: dark)),
                    "\(appearance.name.rawValue): \(level.name) is \(fill)")
        }
    }
    for (appearance, dark) in try highContrastAppearances() {
        let opaque = try #require(resolve(Tokens.Palette.opaqueControlBackground, in: appearance))
        let system = try #require(resolve(Color(nsColor: .unemphasizedSelectedContentBackgroundColor), in: appearance))
        if dark {
            #expect(ObsidianMeasure.RGB(red: opaque.red, green: opaque.green, blue: opaque.blue).hex == "#464646",
                    "\(appearance.name.rawValue): opaqueControlBackground is \(opaque), not #464646")
        } else {
            #expect(opaque == system, "opaqueControlBackground is not unemphasizedSelectedContentBackgroundColor")
        }
        #expect(opaque.alpha > 0.99, "\(appearance.name.rawValue): the opaque control fill is \(opaque)")
        for level in controlLevels {
            let fill = try #require(resolve(level.colour, in: appearance))
            #expect(fill == opaque, "\(appearance.name.rawValue): \(level.name) is \(fill), not the opaque fill")
        }
    }
}

/// Opaque chrome gives a chip and a button a 1 pt border and strokes the
/// popover at 1 pt; the glass strokes it at one device pixel and borders no
/// control (DESIGN §10).
@Test func opaqueChromeBordersControlsAtOnePoint() {
    for hairline in [0.5, 1] as [CGFloat] {
        let glass = DesignContext(reduceMotion: false, opaqueChrome: false, dark: false, hairline: hairline)
        let opaque = DesignContext(reduceMotion: false, opaqueChrome: true, dark: true, hairline: hairline)
        #expect(glass.controlBorderWidth == nil)
        #expect(opaque.controlBorderWidth == 1)
        #expect(glass.surfaceStrokeWidth == hairline)
        #expect(opaque.surfaceStrokeWidth == 1)
    }
}

/// …and the chrome draws those widths.
@Test func theControlsAndTheSurfaceDrawThoseWidths() throws {
    let materials = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("Sources/GlintUI/DesignSystem/Materials.swift")
    let lines = codeLines(of: try String(contentsOf: materials, encoding: .utf8))
    func block(_ opening: String) -> String {
        guard let start = lines.firstIndex(where: { $0.contains(opening) }) else { return "" }
        return functionBody("block", in: ["func block() {"] + lines[(start + 1)...]).map(\.line).joined()
            .replacingOccurrences(of: " ", with: "")
    }
    let control = block("struct PressableControlStyle")
    #expect(control.contains("ifletwidth=design.controlBorderWidth{shape.strokeBorder(Tokens.Palette.hairline,lineWidth:width)}"),
            "PressableControlStyle no longer draws the opaque chrome's border")
    let surface = block("public struct PopoverSurface")
    #expect(surface.contains("shape.strokeBorder(Tokens.Palette.hairline,lineWidth:design.surfaceStrokeWidth)"),
            "PopoverSurface no longer strokes at the design context's width")
}

// MARK: - The stronger secondary, offered (M6b)

/// `textSecondaryStrong`, measured where `textSecondary` falls short. It is
/// **offered and drawn by nothing** — the popover's colours are the owner's
/// (OWNER-CHECKS 132, 233) — so these are the numbers he decides on, held so
/// they cannot drift before he does.
///
/// The survey that proposed it estimated black ≥ 64 % in light and white
/// ≥ 61 % in dark. Measured, 64 % is short — 4.49:1 at `#A4A4A4` — and 61 %
/// clears the dim point by 0.04; the token takes black 66 % and white 63 %,
/// which land both appearances at 4.72:1 at their worst recorded backdrop.
@MainActor
@Test func theStrongerSecondaryClearsEveryRecordedBackdrop() throws {
    let strong = Tokens.Palette.textSecondaryStrong
    let limited = Set(materialLimitation.map(\.endpoint))

    // What it is, in the plain appearances.
    let light = try #require(NSAppearance(named: .aqua))
    let dark = try #require(NSAppearance(named: .darkAqua))
    #expect(try close(#require(resolve(strong, in: light)), .black(0.66)), "light is not black 66 %")
    #expect(try close(#require(resolve(strong, in: dark)), .white(0.63)), "dark is not white 63 %")

    // The default context: every recorded backdrop outside the material
    // limitation, which no text clears (`theMaterialLimitationIsOnlyWhereLabelTextFails`).
    var worst: [Bool: (ratio: Double, at: String)] = [:]
    for (index, context) in try defaultContexts().enumerated() {
        let isDark = index == 1
        let ink = try #require(resolve(strong, in: context.appearance))
        for endpoint in context.endpoints where !limited.contains(endpoint.hex) {
            let measured = ObsidianMeasure.ratio(of: ink, over: endpoint)
            #expect(measured >= 4.5, "textSecondaryStrong over \(endpoint.hex) measures \(measured):1")
            if measured < worst[isDark]?.ratio ?? .infinity { worst[isDark] = (measured, endpoint.hex) }
        }
    }
    let lightWorst = try #require(worst[false])
    let darkWorst = try #require(worst[true])
    #expect(lightWorst.at == "#A4A4A4" && abs(lightWorst.ratio - 4.72) < 0.02, "light: \(lightWorst)")
    #expect(darkWorst.at == "#494949" && abs(darkWorst.ratio - 4.72) < 0.02, "dark: \(darkWorst)")

    // Reduce Transparency alone: over the opaque background, whose grey
    // macOS 27 changed (`opaqueWindow`).
    let reduced = macOS27Window ? [(light, 7.26, opaqueWindow.light), (dark, 7.32, opaqueWindow.dark)]
        : [(light, 6.80, opaqueWindow.light), (dark, 6.12, opaqueWindow.dark)]
    for (appearance, recorded, hex) in reduced {
        let ink = try #require(resolve(strong, in: appearance, reduceTransparency: true))
        let ground = try #require(resolve(Tokens.Palette.opaqueBackground, in: appearance))
        let groundRGB = ObsidianMeasure.RGB(red: ground.red, green: ground.green, blue: ground.blue)
        #expect(groundRGB.hex == hex, "\(appearance.name.rawValue): the opaque background is \(groundRGB.hex)")
        let measured = ObsidianMeasure.ratio(of: ink, over: groundRGB)
        #expect(abs(measured - recorded) < 0.02, "\(appearance.name.rawValue), Reduce Transparency: \(measured):1")
    }

    // Increase Contrast: the system's own `secondaryLabelColor`, as
    // `textSecondary` is there.
    for (appearance, _) in try highContrastAppearances() {
        let ink = try #require(resolve(strong, in: appearance))
        let secondary = try #require(resolve(Color(nsColor: .secondaryLabelColor), in: appearance))
        #expect(ink == secondary, "\(appearance.name.rawValue): textSecondaryStrong is \(ink)")
    }

    // Still a secondary: stronger than today's, quieter than the answer.
    for appearance in [light, dark] {
        let ink = try #require(resolve(strong, in: appearance))
        let today = try #require(resolve(Tokens.Palette.textSecondary, in: appearance))
        let primary = try #require(resolve(Tokens.Palette.textPrimary, in: appearance))
        #expect(today.alpha < ink.alpha && ink.alpha < primary.alpha,
                "\(appearance.name.rawValue): \(today.alpha) < \(ink.alpha) < \(primary.alpha) does not hold")
    }

    // The survey's estimate, measured: black 64 % is short at the darkest
    // light backdrop, which is why the token is 66 %.
    let darkest = try #require(ObsidianMeasure.rgb(Tokens.Palette.MaterialSurface.light.overDarkContent))
    #expect(ObsidianMeasure.ratio(of: .black(0.64), over: darkest) < 4.5)
}

/// Offered, not switched on: no view and nothing in App draws it, so the
/// popover the owner signed off is the one that ships until he says so.
@Test func theStrongerSecondaryIsOfferedNotSwitchedOn() throws {
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    var read = 0
    for scanned in ["Packages/GlintUI/Sources/GlintUI/Views", "Packages/GlintUI/Sources/GlintUI/Windows", "App"] {
        let walker = try #require(FileManager.default.enumerator(at: root.appendingPathComponent(scanned),
                                                                 includingPropertiesForKeys: nil))
        for case let url as URL in walker where url.pathExtension == "swift" {
            read += 1
            for line in codeLines(of: try String(contentsOf: url, encoding: .utf8))
                where line.contains("textSecondaryStrong") {
                Issue.record("\(url.lastPathComponent) draws the offered token before the owner chose it: \(line)")
            }
        }
    }
    #expect(read > 50, "the views and App were not read: \(read) files")
}
