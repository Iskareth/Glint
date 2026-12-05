//  SettingsLightTests.swift — the settings light: Glint's light once, at a
//  moment, in the companion window (DESIGN decision 354).
//
//  Its rules are values (`CompanionGlint`, `CompanionRootModel`), read here
//  over the moments the window has; what it draws is read as pixels over the
//  Obsidian stand-in with the pass frozen halfway, as `AIRenderTests` reads
//  the AI pane.

import AppKit
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

// MARK: - Where and when

/// Each candidate lights its place at its moment, and nowhere else.
@Test func eachCandidateLightsItsPlaceAtItsMoment() {
    let opened = CompanionGlint.Moment.windowOpened(on: .settings(.memory))
    let switched = CompanionGlint.Moment.routeChanged(from: .settings(.general), to: .settings(.memory))
    #expect(CompanionGlint.target(.railTitle, at: opened) == .railTitle)
    #expect(CompanionGlint.target(.railTitle, at: switched) == nil, "the rail's title lit on a pane change")
    #expect(CompanionGlint.target(.selectedRow, at: switched) == .row(.memory))
    #expect(CompanionGlint.target(.selectedRow, at: opened) == nil, "the row lit as the window opened")
    #expect(CompanionGlint.target(.paneTitle, at: opened) == .paneTitle(.memory))
    #expect(CompanionGlint.target(.paneTitle, at: switched) == .paneTitle(.memory))
    // Onboarding has no rail and no pane title.
    for placement in CompanionGlint.Placement.allCases {
        #expect(CompanionGlint.target(placement, at: .windowOpened(on: .onboarding(.welcome))) == nil)
        #expect(CompanionGlint.target(placement, at: .routeChanged(from: .settings(.about),
                                                                   to: .onboarding(.welcome))) == nil)
        #expect(CompanionGlint.target(placement, at: .routeChanged(from: .settings(.ai), to: .settings(.ai))) == nil,
                "\(placement) lit a route that did not change")
    }
    // Leaving onboarding for a pane opens that pane — no switch of panes.
    let fromDone = CompanionGlint.Moment.routeChanged(from: .onboardingDone, to: .settings(.general))
    #expect(CompanionGlint.target(.paneTitle, at: fromDone) == .paneTitle(.general))
    #expect(CompanionGlint.target(.selectedRow, at: fromDone) == nil)
}

/// One pass: dark before the delay, the band travelling leading to trailing
/// through the sweep, eased, and dark for good after — never a second time.
@Test func theLightPassesOnceAndStops() throws {
    let motion = Tokens.Motion.SettingsLight.self
    #expect(CompanionGlint.phase(elapsed: 0) == nil)
    #expect(CompanionGlint.phase(elapsed: motion.delay - 0.01) == nil, "the light came before the pane settled")
    #expect(try #require(CompanionGlint.phase(elapsed: motion.delay)) == 0)
    var last = -1.0
    for step in 0 ..< 20 {
        let phase = try #require(CompanionGlint.phase(elapsed: motion.delay + motion.sweep * Double(step) / 20))
        #expect(phase > last, "the light went back at step \(step)")
        last = phase
    }
    #expect(CompanionGlint.phase(elapsed: motion.delay + motion.sweep + 0.001) == nil)
    for later in [1.0, 2.0, 10.0, 100.0] {
        #expect(CompanionGlint.phase(elapsed: CompanionGlint.length + later) == nil, "a second pass \(later) s on")
    }
    // Approve's clock, once: its delay, and one of its sweeps.
    let spot = Tokens.Motion.Spotlight.self
    #expect(motion.delay == spot.approveShimmerDelay)
    #expect(abs(motion.sweep - spot.approveShimmerPeriod * spot.approveShimmerSweepFraction) < 1e-9)
    #expect(abs(CompanionGlint.length - (motion.delay + motion.sweep)) < 1e-9)
}

/// Nothing under Reduce Motion, nothing off screen.
@Test func theLightStillsUnderReduceMotionAndOffScreen() {
    #expect(CompanionGlint.isMoving(reduceMotion: false, onScreen: true))
    #expect(!CompanionGlint.isMoving(reduceMotion: true, onScreen: true))
    #expect(!CompanionGlint.isMoving(reduceMotion: false, onScreen: false))
}

/// A Release build draws the default, whatever the prototype menu chose; a
/// Debug build the choice, or the default until there is one.
@Test func aReleaseBuildDrawsOnlyTheDefault() {
    for choice in CompanionGlint.Placement.allCases {
        #expect(CompanionGlint.placement(choice: choice, prototype: false) == CompanionGlint.standard)
        #expect(CompanionGlint.placement(choice: choice, prototype: true) == choice)
    }
    #expect(CompanionGlint.placement(choice: nil, prototype: true) == CompanionGlint.standard)
    #expect(CompanionGlint.standard == .selectedRow, "the default moved without its decision")
}

/// The prototype menu's rows say which is which, by the decision's letters,
/// and which is the default.
@Test func thePrototypeMenuNamesEachCandidate() {
    #expect(CompanionGlint.Placement.allCases.map(\.prototypeTitle) == [
        "a · Over the rail's title when the window opens",
        "b · Over the chosen row when you switch panes (default)",
        "c · Over the pane's title when it opens",
    ])
    #expect(Copy.MainMenu.settingsLight == "Settings light")
}

// MARK: - The window's moments

/// The window's model starts a pass at each moment its placement lights,
/// each with a new id; closing the window ends any pass; a route the window
/// opens on is the opening's moment, not a change of route.
@MainActor
@Test func theWindowStartsAPassAtEachMoment() throws {
    let model = CompanionRootModel(route: .settings(.general))
    #expect(model.glint == CompanionGlint.standard, "the window draws another light until one is picked")
    #expect(!model.isWindowOpen && model.glintPass == nil)
    model.glint = .selectedRow
    model.show(.settings(.ai))
    #expect(model.glintPass == nil, "a pass started while the window was closed")
    model.windowDidOpen()
    #expect(model.glintPass == nil, "the row lit as the window opened")
    model.show(.settings(.memory))
    let first = try #require(model.glintPass)
    #expect(first.target == .row(.memory))
    model.show(.settings(.memory))
    #expect(model.glintPass == first, "the route on screen asked again started a pass")
    model.show(.settings(.about))
    let second = try #require(model.glintPass)
    #expect(second.target == .row(.about) && second.id != first.id)
    model.windowDidClose()
    #expect(model.glintPass == nil, "a pass outlived the window")
    #expect(!model.isWindowOpen)

    let titled = CompanionRootModel(route: .settings(.privacy))
    titled.glint = .paneTitle
    titled.windowDidOpen()
    #expect(titled.glintPass?.target == .paneTitle(.privacy))
    let rail = CompanionRootModel(route: .settings(.privacy))
    rail.glint = .railTitle
    rail.windowDidOpen()
    #expect(rail.glintPass?.target == .railTitle)
    rail.show(.settings(.general))
    #expect(rail.glintPass?.target == .railTitle && rail.glintPass?.id == 1, "the rail's title lit on a switch")
}

// MARK: - What it draws

@MainActor
private enum LightPixels {
    /// The Settings shell with `pass`, the light frozen at `phase`, at 2×
    /// over the stand-in: each pixel's relative luminance, row by row from the
    /// top. A rail and a title only.
    static func shell(_ pass: CompanionGlint.Pass?, phase: Double = 0.5, design: DesignContext = AIPixels.glass,
                      onScreen: Bool = true) -> Luminance? {
        luminance(SettingsShell(selection: .constant(.general), version: "0.1.0", light: pass) { EmptyView() }
            .environment(\.settingsLightFrozenPhase, phase)
            .environment(\.glintOnScreen, onScreen), design: design)
    }

    struct Luminance {
        let width: Int
        let values: [Double]

        /// The sum over a region, in pixels.
        func sum(x: Range<Int>, y: Range<Int>) -> Double {
            y.reduce(0) { total, row in total + x.reduce(0) { $0 + values[row * width + $1] } }
        }

        /// How many pixels differ from `other`'s by more than the rail's glass
        /// varies from one render to the next (measured at most 0.0053 of
        /// luminance on macOS 27), the largest difference, and where.
        func differences(from other: Luminance) -> (count: Int, largest: Double, box: [Int]) {
            guard other.values.count == values.count else { return (values.count, 1, []) }
            var count = 0
            var largest = 0.0
            var box = [Int.max, Int.max, Int.min, Int.min]
            for (index, (mine, theirs)) in zip(values, other.values).enumerated() where abs(mine - theirs) > 0.02 {
                count += 1
                largest = max(largest, abs(mine - theirs))
                let x = index % width, y = index / width
                box = [min(box[0], x), min(box[1], y), max(box[2], x), max(box[3], y)]
            }
            return (count, largest, box)
        }
    }

    static func luminance(_ view: some View, design: DesignContext) -> Luminance? {
        OffscreenGlass.warmUp()
        defer { DesignContextOverride.current = nil }
        DesignContextOverride.current = design
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = 2
        guard let image = renderer.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8,
                                      bytesPerRow: image.width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let rect = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let standIn = AIPixels.standIn
        context.setFillColor(red: Double(standIn.red) / 255, green: Double(standIn.green) / 255,
                             blue: Double(standIn.blue) / 255, alpha: 1)
        context.fill(rect)
        context.draw(image, in: rect)
        guard let data = context.data else { return nil }
        let count = image.width * image.height * 4
        let bytes = UnsafeBufferPointer(start: data.bindMemory(to: UInt8.self, capacity: count), count: count)
        var values = [Double](repeating: 0, count: image.width * image.height)
        var index = 0
        while index < count {
            values[index / 4] = AIPixels.luminance(bytes[index], bytes[index + 1], bytes[index + 2])
            index += 4
        }
        return Luminance(width: image.width, values: values)
    }
}

/// Each candidate draws its light where it says — the rail's title, the
/// chosen row, the pane's title — and only there; with no pass, under Reduce
/// Motion and off screen the shell is drawn exactly as without one.
@MainActor
@Test func eachLightDrawsWhereItSaysAndOnlyThere() throws {
    let scale = 2
    let rail = Tokens.Obsidian.Rail.self
    let column = Tokens.Obsidian.Content.self
    // The places, in pixels at 2×.
    let railTitle = (x: Int(rail.titleOrigin.x) * scale ..< Int(rail.titleOrigin.x + 80) * scale,
                     y: Int(rail.titleOrigin.y) * scale ..< Int(rail.titleOrigin.y + rail.titleLineHeight) * scale)
    let row = (x: Int(rail.rowInset) * scale ..< Int(rail.width - rail.rowInset) * scale,
               y: Int(rail.rowsTop) * scale ..< Int(rail.rowsTop + rail.rowHeight) * scale)
    let title = (x: Int(column.x) * scale ..< Int(column.x + 140) * scale,
                 y: Int(column.titleTop) * scale ..< Int(column.titleTop + column.titleLineHeight) * scale)
    let none = try #require(LightPixels.shell(nil))
    let lights: [(CompanionGlint.Target, (x: Range<Int>, y: Range<Int>))] = [
        (.railTitle, railTitle), (.row(.general), row), (.paneTitle(.general), title),
    ]
    let still = DesignContext(reduceMotion: true, opaqueChrome: false, dark: true)
    let plainStill = try #require(LightPixels.shell(nil, design: still))
    for (target, place) in lights {
        let pass = CompanionGlint.Pass(id: 1, target: target)
        let lit = try #require(LightPixels.shell(pass))
        let before = none.sum(x: place.x, y: place.y)
        let after = lit.sum(x: place.x, y: place.y)
        // At least 10 pixels' worth of full white more, in its place.
        #expect(after > before + 10, "\(target) adds \(after - before) of luminance in its place")
        for (other, elsewhere) in lights where other != target {
            #expect(abs(lit.sum(x: elsewhere.x, y: elsewhere.y) - none.sum(x: elsewhere.x, y: elsewhere.y)) < 0.5,
                    "\(target) lit \(other)'s place")
        }
        // Reduce Motion, and off screen: the shell as it always is.
        let stilled = try #require(LightPixels.shell(pass, design: still))
        let underReduceMotion = stilled.differences(from: plainStill)
        #expect(underReduceMotion.count == 0, "\(target) drew a light under Reduce Motion: \(underReduceMotion)")
        let hidden = try #require(LightPixels.shell(pass, onScreen: false))
        let offScreen = hidden.differences(from: none)
        #expect(offScreen.count == 0, "\(target) drew a light off screen: \(offScreen)")
    }
}

// MARK: - The prototype menu

/// `Settings light ▸` is in the menu only in simulated mode in a Debug build,
/// after `Next answer ▸` and before Quit; never in a Release build, never
/// outside simulated mode.
@Test func theLightSwitchIsInTheDebugSimulatedMenuOnly() {
    let facts = MenuBarAttention.Facts(trusted: true, engine: .claude, engineRegistered: true,
                                       engineStatus: .ready(Account(email: nil, plan: nil)), chord: .none,
                                       sparkPaused: false, onboardingCompleted: true)
    let simulated = MenuBarMenu.rows(facts: facts, simulated: true, updates: .notSetUp, prototype: true)
    #expect(Array(simulated.suffix(4)) == [.simulatedNote, .nextAnswer, .settingsLight, .quit])
    for (isSimulated, prototype) in [(true, false), (false, true), (false, false)] {
        #expect(!MenuBarMenu.rows(facts: facts, simulated: isSimulated, updates: .notSetUp, prototype: prototype)
            .contains(.settingsLight), "simulated \(isSimulated), prototype \(prototype)")
    }
}
