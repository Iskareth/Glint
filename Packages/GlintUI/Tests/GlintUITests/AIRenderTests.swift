//  AIRenderTests.swift — Settings › AI, Choose your AI and their pieces draw,
//  and draw light on the glass (M6a lane I; §2.4 of the M6a plan: render
//  tests prove pixels, not sizes).
//
//  The companion is white ink on a clear background, so an image's size proves
//  nothing. Each view is rendered by `ImageRenderer`, composited over the
//  Obsidian stand-in (`#0E0E12`) and its lit pixels counted — those at least
//  0.2 brighter in relative luminance than the stand-in — in the glass and
//  the opaque contexts (the window is always dark). Minimums are about half
//  of what each measured on this Mac (a 1×-display host, rendered at 2×).
//
//  `ImageRenderer` draws nothing for an AppKit-backed view: the model row's
//  `ObsidianPickerButton` is a SwiftUI `Menu`, and is judged on screen.

import AppKit
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

/// Lane I's render helper: a view composited over the stand-in, its lit
/// pixels counted (§2.4). Lane I's own; K1's `ObsidianMeasure` is not
/// borrowed (§2.5).
@MainActor
enum AIPixels {
    static let glass = DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)
    static let opaque = DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)
    /// The window's two contexts: the glass, and Increase Contrast / Reduce
    /// Transparency.
    static let contexts = [glass, opaque]

    /// The least a whole engine card lights, any panel, either context.
    static let cardMinimum = 3000

    /// `#0E0E12`.
    static let standIn: (red: UInt8, green: UInt8, blue: UInt8) = (0x0E, 0x0E, 0x12)

    /// Each 8-bit sRGB channel value, linearised once: `pow` per pixel holds
    /// the main actor long enough to starve other tests.
    private static let linear: [Double] = (0 ... 255).map { value in
        let channel = Double(value) / 255
        return channel <= 0.040_45 ? channel / 12.92 : pow((channel + 0.055) / 1.055, 2.4)
    }

    static func luminance(_ red: UInt8, _ green: UInt8, _ blue: UInt8) -> Double {
        0.2126 * linear[Int(red)] + 0.7152 * linear[Int(green)] + 0.0722 * linear[Int(blue)]
    }

    /// `view` in `design`, at 2×, over the stand-in: the pixels at least
    /// `margin` brighter than it. Nil when nothing rendered.
    static func lit(_ view: some View, design: DesignContext, margin: Double = 0.2) -> Int? {
        litRows(view, design: design, margin: margin)?.reduce(0, +)
    }

    /// The same count, row by row from the top: what a view adds below
    /// another is read from the rows past the other's height.
    static func litRows(_ view: some View, design: DesignContext, margin: Double = 0.2) -> [Int]? {
        litGrid(view, design: design, margin: margin)?.rows
    }

    /// Which pixels are lit, at 2×: `isLit(x, y)` from the top-leading
    /// corner.
    struct LitGrid {
        let width: Int
        let height: Int
        fileprivate let lit: [Bool]

        func isLit(_ x: Int, _ y: Int) -> Bool { lit[y * width + x] }

        /// The lit pixels in each row, from the top.
        var rows: [Int] {
            var rows = [Int](repeating: 0, count: height)
            for index in lit.indices where lit[index] { rows[index / width] += 1 }
            return rows
        }
    }

    /// `view` in `design`, at 2×, over the stand-in, pixel by pixel. The
    /// design override is process-wide, and this never suspends, so no other
    /// main-actor test renders while it is set.
    static func litGrid(_ view: some View, design: DesignContext, margin: Double = 0.2) -> LitGrid? {
        OffscreenGlass.warmUp()
        defer { DesignContextOverride.current = nil }
        DesignContextOverride.current = design
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: image.width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(red: Double(standIn.red) / 255, green: Double(standIn.green) / 255,
                             blue: Double(standIn.blue) / 255, alpha: 1)
        context.fill(rect)
        context.draw(image, in: rect)
        guard let data = context.data else { return nil }
        let count = image.width * image.height * 4
        let bytes = UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: count), count: count)
        let threshold = luminance(standIn.red, standIn.green, standIn.blue) + margin
        // The context's first row in memory is the image's top row
        // (`CGBitmapContext` draws with its origin at the bottom-left, so
        // row 0 of the buffer holds the top of what was drawn).
        var lit = [Bool](repeating: false, count: image.width * image.height)
        var index = 0
        while index < count {
            lit[index / 4] = luminance(bytes[index], bytes[index + 1], bytes[index + 2]) >= threshold
            index += 4
        }
        return LitGrid(width: image.width, height: image.height, lit: lit)
    }
}

/// Does nothing: the render tests only draw.
@MainActor
final class NoAIActions: AIActions {
    func pick(_: EngineID) {}
    func check(_: EngineID) {}
    func checkAgain(_: EngineID) {}
    func copyCommand(_: SetupGuide.Command) {}
    func openTerminal() {}
    func requestCode(_: EngineID) {}
    func openSignInPage(_: DeviceCodeChallenge) {}
    func requestBrowserSignIn(_: EngineID) {}
    func reopenSignInPage(_: BrowserSignInPage) {}
    func copyCode(_: DeviceCodeChallenge) {}
    func cancelSignIn(_: EngineID) {}
    func chooseModel(_: String, for _: EngineID) {}
    func setOfferOther(_: Bool) {}
    func setKeepWarm(_: Bool) {}
    func runSelfTest() {}
}

private let readyClaude = AIEngineFacts(
    engine: .claude,
    guide: SetupGuide(install: [.init(caption: "Official installer", text: "fetch-the-cli --official")],
                      connect: .terminal(.init(caption: "Sign in", text: "the-cli auth login")),
                      signInAssurance: "Sign-in happens in the provider's own flow."),
    status: .ready(Account(email: "you@example.com", plan: "max")),
    installation: .found,
    usage: UsageSnapshot(primary: .init(usedFraction: 0.23, windowMinutes: 300, resetsAt: nil),
                         secondary: nil, usageAllowed: true, limitReached: false, observedAt: Date()),
    models: [ModelInfo(id: "sonnet", displayName: "Sonnet", isDefault: true),
             ModelInfo(id: "opus", displayName: "Opus", isDefault: false)],
    checkedModel: "sonnet"
)

private let foundChatGPT = AIEngineFacts(
    engine: .chatgpt,
    guide: SetupGuide(install: [.init(caption: "With a package manager", text: "pkg install the-other-cli")],
                      connect: .inApp, signInAssurance: "Sign-in happens in your browser."),
    status: .notSignedIn,
    installation: .found
)

@MainActor
private func pane(_ state: AIState = AIState(), engines: [AIEngineFacts] = [readyClaude, foundChatGPT])
    -> AIPaneState
{
    state.pane(selected: .claude, engines: engines, offerOther: true, keepWarm: true, now: Date())
}

@MainActor
private func lit(_ state: AIPaneState, design: DesignContext = AIPixels.glass) -> Int? {
    AIPixels.lit(AIPane(state: state, actions: NoAIActions()).frame(width: Tokens.Obsidian.Content.width),
                 design: design)
}

// MARK: - Every view draws

@MainActor
@Test func thePaneDrawsLightOnTheGlass() {
    for design in AIPixels.contexts {
        let drawn = lit(pane(), design: design) ?? 0
        #expect(drawn >= 14000, "Settings › AI lit \(drawn) pixels (opaque: \(design.opaqueChrome))")
    }
}

@MainActor
@Test func theStepDrawsLightOnTheGlass() {
    let state = AIState.chooseAI(selected: .claude, engines: [readyClaude, foundChatGPT], asked: [], now: Date())
    for design in AIPixels.contexts {
        let drawn = AIPixels.lit(ChooseAIStep(state: state, actions: NoAIActions())
            .frame(width: Tokens.Obsidian.Onboarding.contentWidth), design: design) ?? 0
        #expect(drawn >= 16000, "Choose your AI lit \(drawn) pixels (opaque: \(design.opaqueChrome))")
    }
}

/// Both tiles draw, the picked one and the other — the button around a tile
/// included.
@MainActor
@Test func aTileDrawsPickedOrNot() {
    let state = AIState.chooseAI(selected: .claude, engines: [readyClaude, foundChatGPT], asked: [], now: Date())
    for tile in state.tiles {
        for design in AIPixels.contexts {
            let drawn = AIPixels.lit(EngineTile(tile) {}.frame(width: 274), design: design) ?? 0
            #expect(drawn >= 1900, "\(tile.title) lit \(drawn) pixels (opaque: \(design.opaqueChrome))")
        }
    }
}

/// Review finding 17, second round: the two tiles fill the onboarding
/// column edge to edge, and the column clips what is drawn past it — its
/// `ScrollView` is framed at the column's width and masked by
/// `OnboardingShell.fade` — so a ring around the outside of a tile lost its
/// outer side: the first tile's leading one, the second's trailing one. The
/// ring therefore stands inside the tile's edge, `Focus.gap` clear of the
/// picked tile's edge, which is the widest a tile draws.
///
/// Measured as the step lays the tiles out, both focused, inside the column's
/// frame and the shell's own fade mask (`ImageRenderer` draws no
/// `ScrollView`, an AppKit view; the mask clips the same), across the tiles'
/// straight sides, from each outer side in: the ring's columns lit on every
/// row, and dark when nothing is focused; the gap between the picked edge and
/// the ring dark, so the ring reads as a ring of its own and not as that edge
/// grown brighter.
@MainActor
@Test func aFocusedTilesRingDrawsInsideTheColumn() throws {
    let state = AIState.chooseAI(selected: .claude, engines: [readyClaude, foundChatGPT], asked: [], now: Date())
    #expect(state.tiles.map(\.isSelected) == [true, false])
    let focus = Tokens.Obsidian.Focus.self
    let column = Tokens.Obsidian.Onboarding.contentWidth
    let height = EngineTileLayout.minHeight + 2 * Tokens.Obsidian.ScrollColumn.fadeLength
    let scale = 2
    // Clear of the corners above and below, and of the fade.
    let straight = Int(Tokens.Obsidian.Panel.radius + 2) * scale
        ..< Int(EngineTileLayout.minHeight - Tokens.Obsidian.Panel.radius - 2) * scale
    for design in AIPixels.contexts {
        let edge = EngineTileLayout.edgeWidth(selected: true, design: design)
        // In points from the tile's outer edge; a pixel's width in from each
        // end, so antialiasing at a boundary is not counted.
        let gapBand = Int(edge) * scale + 1 ..< Int(edge + focus.gap) * scale - 1
        let ringBand = Int(edge + focus.gap) * scale + 1 ..< Int(edge + focus.gap + focus.width) * scale - 1
        func grid(focused: Bool) throws -> AIPixels.LitGrid {
            try #require(AIPixels.litGrid(
                HStack(alignment: .top, spacing: ChooseAILayout.tileGap) {
                    ForEach(state.tiles) { tile in
                        EngineTileFocus(isFocused: focused) { EngineTileFace(tile: tile) }
                    }
                }
                .frame(width: column, height: height, alignment: .top)
                .mask(ScrollColumnFade.mask(height: height, below: .infinity)),
                design: design
            ))
        }
        let on = try grid(focused: true)
        let off = try grid(focused: false)
        #expect(on.width == Int(column) * scale, "the render is \(on.width) px wide")
        for side in ["leading", "trailing"] {
            /// The pixel `inset` px in from this side's outer edge.
            func x(_ inset: Int) -> Int { side == "leading" ? inset : on.width - 1 - inset }
            func lit(_ grid: AIPixels.LitGrid, _ band: Range<Int>) -> Int {
                straight.reduce(0) { sum, y in sum + band.count { grid.isLit(x($0), y) } }
            }
            let context = "on its \(side) side (opaque: \(design.opaqueChrome))"
            let whole = straight.count * ringBand.count
            #expect(lit(on, ringBand) == whole,
                    "the focused tile's ring lights \(lit(on, ringBand)) of \(whole) pixels \(context)")
            #expect(lit(off, ringBand) == 0,
                    "an unfocused tile lights \(lit(off, ringBand)) pixels where the ring goes \(context)")
            #expect(lit(on, gapBand) == 0,
                    "the ring touches the tile's edge: \(lit(on, gapBand)) pixels lit in the gap \(context)")
        }
    }
}

/// VoiceOver hears the tile as one button: the CLI's name, what the
/// filesystem found, and — on the picked tile only — that it is selected.
@MainActor
@Test func aTileSaysWhatItIsAndWhetherItIsPicked() {
    let state = AIState.chooseAI(selected: .claude, engines: [readyClaude, foundChatGPT], asked: [], now: Date())
    #expect(state.tiles.map(EngineTile.accessibilityLabel) == [
        "Claude Code CLI, Found, Selected", "Codex CLI, Found",
    ])
}

/// The picked tile looks picked: its filled mark and its edge light more than
/// the same tile unpicked.
@MainActor
@Test func thePickedTileLooksPicked() throws {
    let picked = AIState.chooseAI(selected: .claude, engines: [readyClaude], asked: [], now: Date()).tiles[0]
    let other = AIState.chooseAI(selected: .chatgpt, engines: [readyClaude], asked: [], now: Date()).tiles[0]
    #expect(picked.isSelected && !other.isSelected)
    for design in AIPixels.contexts {
        let on = try #require(AIPixels.lit(EngineTileFace(tile: picked).frame(width: 274), design: design))
        let off = try #require(AIPixels.lit(EngineTileFace(tile: other).frame(width: 274), design: design))
        #expect(on > off + 150, "picked \(on), not picked \(off) (opaque: \(design.opaqueChrome))")
    }
}

// MARK: - What the pane shows is drawn

/// The other engine's card, closed, draws its installation and its two
/// buttons; asked about, it draws its whole card — more.
@MainActor
@Test func theOtherCardDrawsClosedAndOpen() throws {
    let state = AIState()
    let closed = try #require(lit(pane(state)))
    state.ask(.chatgpt)
    let open = try #require(lit(pane(state)))
    #expect(open > closed + 9000, "opening the other card added \(open - closed) lit pixels")
}

/// The self-test's progress and its result are drawn inline (D23). The
/// progress row is read below the idle pane's height: the button above it
/// dims while the test runs, so the whole count can fall.
@MainActor
@Test func theSelfTestsProgressAndResultAreDrawnInline() throws {
    let state = AIState()
    let width = Tokens.Obsidian.Content.width
    let idleRows = try #require(AIPixels.litRows(AIPane(state: pane(state), actions: NoAIActions())
        .frame(width: width), design: AIPixels.glass))
    let idle = idleRows.reduce(0, +)
    #expect(state.beginSelfTest(on: .claude))
    let runningRows = try #require(AIPixels.litRows(AIPane(state: pane(state), actions: NoAIActions())
        .frame(width: width), design: AIPixels.glass))
    try #require(runningRows.count > idleRows.count, "the running pane is no taller than the idle one")
    let progress = runningRows[idleRows.count...].reduce(0, +)
    #expect(progress > 500, "the running row lit \(progress) pixels below the idle pane")
    state.selfTestFinished(SelfTestCopy.Message(title: "Claude works",
                                                detail: "First word in 0.84 s, whole answer in 1.02 s, on a warm engine.",
                                                isFailure: false))
    let finished = try #require(lit(pane(state)))
    #expect(finished > idle + 2000, "the result added \(finished - idle) lit pixels")
}

/// The memory reading is drawn beside `Keep engines warm` (D24).
@MainActor
@Test func theMemoryReadingIsDrawn() throws {
    let state = AIState()
    let none = try #require(lit(pane(state)))
    state.read(footprintBytes: 312 * 1_048_576, of: .claude)
    let reading = try #require(lit(pane(state)))
    #expect(reading > none + 800, "the reading added \(reading - none) lit pixels")
}
