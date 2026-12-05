//  CompanionShellTests.swift — the companion window's two shells and its root
//  (M6a, D2, D5, D18, D22, D32): which footer each onboarding screen has,
//  where each step sits on the timeline, the rail's rows, how the window moves
//  between routes and what the record remembers of one, and that the shells
//  draw light on the glass.
//
//  The pixel tests render each shell over the Obsidian stand-in (`#0E0E12`)
//  and count lit pixels — at least 0.2 brighter in relative luminance than
//  the stand-in — in the bands the shell itself draws: a step's title, its
//  footer and the timeline; Settings' rail and the pane's title. Each
//  minimum is about half what the band measured on this Mac (rendered at 2×;
//  the same in the default and Increase Contrast contexts): footer 20,107,
//  rail 7,094–7,291, timeline 5,833, the title `Choose your AI` 2,247 and
//  `General` 3,908. The content
//  between them is a SwiftUI `ScrollView`, which `ImageRenderer` draws as
//  nothing (measured: the stand-in, not a placeholder), so it adds no light
//  of its own to any band; it is judged on screen.

import AppKit
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

// MARK: - The footer

/// Welcome draws its own centred Continue and Done has nothing to go on to,
/// so neither has a footer — and with none, Welcome has no Back. Every other
/// step has Back and the primary Continue; Try it's goes on to Done.
@Test func welcomeAndDoneHaveNoFooterAndBackIsHiddenOnWelcome() {
    typealias Shell = OnboardingShell<EmptyView>
    #expect(Shell.footerLayout(for: .onboarding(.welcome)) == nil)
    #expect(Shell.footerLayout(for: .onboardingDone) == nil)
    let both = OnboardingShellFooter(showsBack: true, showsContinue: true)
    for step in OnboardingStep.allCases where step != .welcome {
        #expect(Shell.footerLayout(for: .onboarding(step)) == both, "\(step) has no Back and Continue")
    }
    for pane in SettingsPane.allCases {
        #expect(Shell.footerLayout(for: .settings(pane)) == nil)
    }
}

// MARK: - The timeline

private func states(_ route: CompanionRoute, _ visited: Set<OnboardingStep>) -> [TimelineItemState] {
    OnboardingShell<EmptyView>.timelineItems(route: route, visited: visited).map(\.state)
}

/// Every step, numbered 1 to 6 with its own title, in order, on every
/// onboarding screen.
@Test func theTimelineNamesEveryStepInOrder() {
    let expected = OnboardingStep.allCases.map { "\($0.number) \($0.title)" }
    #expect(expected.first == "1 Welcome" && expected.last == "6 Try it")
    for route in OnboardingStep.allCases.map(CompanionRoute.onboarding) + [.onboardingDone] {
        let items = OnboardingShell<EmptyView>.timelineItems(route: route, visited: [])
        #expect(items.map { "\($0.number) \($0.title)" } == expected, "\(route)")
    }
}

/// The current step is the route's; a step the user has been on is done; the
/// rest are upcoming — whatever the order the user walked them in.
@Test func theTimelineMarksTheCurrentTheVisitedAndTheRest() {
    #expect(states(.onboarding(.welcome), []) == [.current, .upcoming, .upcoming, .upcoming, .upcoming, .upcoming])
    #expect(states(.onboarding(.permissions), [.welcome, .chooseAI])
        == [.done, .done, .current, .upcoming, .upcoming, .upcoming])
    // Back from Permissions: Permissions stays done, Choose your AI is current.
    #expect(states(.onboarding(.chooseAI), [.welcome, .chooseAI, .permissions])
        == [.done, .current, .done, .upcoming, .upcoming, .upcoming])
    // A relaunch into Try it, seeded with the steps before it.
    #expect(states(.onboarding(.tryIt), OnboardingFlow.visitedBefore(.tryIt))
        == [.done, .done, .done, .done, .done, .current])
    // A step opened out of order — the shortcut while untrusted — marks
    // nothing it did not show.
    #expect(states(.onboarding(.permissions), [])
        == [.upcoming, .upcoming, .current, .upcoming, .upcoming, .upcoming])
}

/// Done is outside the timeline: no step is current there, and the steps
/// walked read done.
@Test func doneIsOutsideTheTimeline() {
    #expect(states(.onboardingDone, Set(OnboardingStep.allCases)) == Array(repeating: .done, count: 6))
    #expect(!states(.onboardingDone, []).contains(.current))
}

@Test func settingsHasNoTimeline() {
    for pane in SettingsPane.allCases {
        #expect(states(.settings(pane), Set(OnboardingStep.allCases)).isEmpty)
    }
}

// MARK: - The rail

/// PLAN §3.7's panes in order — Skills and Memory since M9's seam — then
/// Advanced below the separator; each with its title and its SF Symbol, and
/// Glint's mark for AI.
@Test func theRailListsThePanesInOrderWithTheMarkForAI() {
    let items = SettingsShell<EmptyView>.sidebarItems()
    // M10a: Appearance after General; Actions hidden for 1.0; Apps renamed.
    #expect(items.map(\.id) == [.general, .appearance, .ai, .skills, .memory, .connections, .apps, .privacy, .about,
                                .advanced])
    #expect(items.map(\.title)
        == ["General", "Appearance", "AI", "Skills", "Memory", "Connections", "Apps Glint stays out of", "Privacy",
            "About", "Advanced"])
    #expect(items.filter(\.separatedAbove).map(\.id) == [.advanced])
    for item in items {
        if item.id == .ai {
            #expect(item.symbol == .mark)
        } else {
            #expect(item.id.systemImage != nil, "\(item.id) has no symbol")
            #expect(item.symbol == item.id.systemImage.map(SidebarSymbol.system), "\(item.id)")
        }
    }
}

// MARK: - Moving between routes

private let unsaved = LeaveConfirmation(sentence: "Keep your changes?", keepTitle: "Keep editing",
                                        discardTitle: "Discard")

/// A step shown is a step the user has been on: it reads done once they move
/// on, whichever way. A Settings pane marks no step.
@MainActor
@Test func showingAStepMarksItVisited() {
    let model = CompanionRootModel(route: .onboarding(.welcome))
    model.show(.onboarding(.welcome))
    model.show(.onboarding(.chooseAI))
    #expect(model.route == .onboarding(.chooseAI))
    #expect(model.visited == [.welcome, .chooseAI])
    model.show(.onboarding(.welcome))
    #expect(states(model.route, model.visited) == [.current, .done, .upcoming, .upcoming, .upcoming, .upcoming])
    model.show(.settings(.general))
    model.show(.onboardingDone)
    #expect(model.visited == [.welcome, .chooseAI])
}

/// Leaving with nothing to ask goes at once; leaving with something unsaved
/// asks inside the window, and goes only on the discard, to where it was
/// asked to go.
@MainActor
@Test func leavingAsksTheSectionFirstAndGoesOnTheDiscard() {
    let model = CompanionRootModel(route: .settings(.skills))
    #expect(model.request(.route(.settings(.ai)), confirmation: { nil }) == .route(.settings(.ai)))
    #expect(model.pendingConfirmation == nil)

    #expect(model.request(.close, confirmation: { unsaved }) == nil)
    #expect(model.pendingConfirmation == unsaved)
    #expect(model.pendingDestination == .close)
    #expect(model.discard() == .close)
    #expect(model.pendingConfirmation == nil && model.pendingDestination == nil)
}

/// Keep stays: nothing waits afterwards, and the next request asks again.
@MainActor
@Test func keepStaysWhereItIs() {
    let model = CompanionRootModel(route: .settings(.skills))
    #expect(model.request(.route(.settings(.about)), confirmation: { unsaved }) == nil)
    model.keep()
    #expect(model.route == .settings(.skills))
    #expect(model.pendingConfirmation == nil && model.pendingDestination == nil)
    #expect(model.discard() == nil)
    var asked = 0
    #expect(model.request(.route(.settings(.about)), confirmation: { asked += 1; return unsaved }) == nil)
    #expect(asked == 1)
}

/// The route already on screen is no departure: nothing is asked — the
/// window is only brought forward.
@MainActor
@Test func theRouteOnScreenIsNoDeparture() {
    let model = CompanionRootModel(route: .onboarding(.permissions))
    var asked = 0
    let answer = model.request(.route(.onboarding(.permissions)), confirmation: { asked += 1; return unsaved })
    #expect(answer == .route(.onboarding(.permissions)))
    #expect(asked == 0)
    #expect(model.pendingConfirmation == nil)
}

/// While a question waits, a newer request — the shortcut opening
/// Permissions, say — changes where the discard goes and is not asked again.
@MainActor
@Test func aNewerRequestWhileAskingReplacesTheDestination() {
    let model = CompanionRootModel(route: .settings(.skills))
    #expect(model.request(.route(.settings(.about)), confirmation: { unsaved }) == nil)
    var asked = 0
    #expect(model.request(.route(.onboarding(.permissions)), confirmation: { asked += 1; return unsaved }) == nil)
    #expect(asked == 0)
    #expect(model.discard() == .route(.onboarding(.permissions)))
}

/// Showing a route opens the record (so the next launch is no first run)
/// and remembers an onboarding step for `Finish setting up…`; Done and a
/// pane keep the step, and no route completes onboarding.
@Test func theRecordRemembersTheWindowAndTheStep() {
    let fresh = OnboardingRecord()
    let welcome = CompanionRootModel.record(fresh, showing: .onboarding(.welcome))
    #expect(welcome == OnboardingRecord(opened: true, completedVersion: nil, lastStepID: "welcome"))
    let tryIt = CompanionRootModel.record(welcome, showing: .onboarding(.tryIt))
    #expect(tryIt.lastStepID == "tryIt")
    #expect(CompanionRootModel.record(tryIt, showing: .onboardingDone) == tryIt)
    #expect(CompanionRootModel.record(tryIt, showing: .settings(.general)) == tryIt)
    for route in CompanionRoute.all {
        #expect(!CompanionRootModel.record(fresh, showing: route).isCompleted, "\(route) completes onboarding")
        #expect(CompanionRootModel.record(fresh, showing: route).opened, "\(route) does not open the record")
    }
}

// MARK: - The shells' words

/// Sentence case and no exclamation marks (DESIGN §9.1); the rail draws its
/// label and footer uppercase, never the copy (D4).
@Test func theShellsWordsAreSentenceCaseAndCalm() {
    let strings = [Copy.Shell.windowTitle, Copy.Shell.back, Copy.Shell.continueTitle, Copy.Shell.settingsTitle,
                   Copy.Shell.timelineLabel, Copy.Shell.railFooter(version: "1.0")]
    for string in strings {
        #expect(!string.contains("!"), "\(string)")
        #expect(string.first?.isUppercase == true, "\(string)")
        #expect(string.dropFirst().allSatisfy { !$0.isUppercase }, "\(string) is not sentence case")
    }
    #expect(Copy.Shell.railFooter(version: "1.0") == "Glint 1.0")
}

// MARK: - Pixels

/// The bands the shells draw in, in window points. The onboarding column is
/// centred; Settings' content column starts at x 232.
private enum Band {
    static let window = Tokens.Obsidian.Window.size
    static let column = Tokens.Obsidian.Onboarding.self
    static let columnX = (window.width - column.contentWidth) / 2
    static let onboardingTitle = CGRect(x: columnX, y: column.contentTop, width: column.contentWidth,
                                        height: Tokens.Obsidian.Content.titleLineHeight)
    static let footer = CGRect(x: columnX, y: OnboardingShellLayout.footerBand.lowerBound,
                               width: column.contentWidth, height: OnboardingShellLayout.footerHeight)
    /// From the footer's foot to the window's: only the timeline is drawn
    /// there (the corner ticks sit outside the column).
    static let timeline = CGRect(x: columnX, y: OnboardingShellLayout.footerBand.upperBound,
                                 width: column.contentWidth,
                                 height: window.height - OnboardingShellLayout.footerBand.upperBound)
    static let aboveTheColumn = CGRect(x: columnX, y: 0, width: column.contentWidth, height: column.contentTop)
    static let rail = CGRect(x: 0, y: 0, width: Tokens.Obsidian.Rail.width, height: window.height)
    static let paneTitle = CGRect(x: Tokens.Obsidian.Content.x, y: Tokens.Obsidian.Content.titleTop,
                                  width: Tokens.Obsidian.Content.width,
                                  height: Tokens.Obsidian.Content.titleLineHeight)
}

/// The window at the raster's 2×.
private let windowPixels = (width: Int(Tokens.Obsidian.Window.size.width * 2),
                            height: Int(Tokens.Obsidian.Window.size.height * 2))

private let shellContexts = [
    ("default", DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)),
    ("Increase Contrast", DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)),
]

@MainActor
private func onboarding(_ route: CompanionRoute, visited: Set<OnboardingStep> = []) -> some View {
    OnboardingShell(route: route, visited: visited, onBack: {}, onContinue: {}) { Color.clear }
}

/// A step with a footer draws its title, its footer and the timeline in
/// light ink, at the window's size, and nothing above its column.
@MainActor
@Test func aStepDrawsItsTitleFooterAndTimeline() async throws {
    for (name, context) in shellContexts {
        let raster = try #require(ShellPixels.render(onboarding(.onboarding(.chooseAI), visited: [.welcome]),
                                                     in: context))
        #expect(raster.width == windowPixels.width && raster.height == windowPixels.height,
                "not the window's size (\(name))")
        let lit = await raster.lit(in: [Band.onboardingTitle, Band.footer, Band.timeline, Band.aboveTheColumn])
        #expect(lit[0] >= 1100, "no title (\(name)): \(lit[0])")
        #expect(lit[1] >= 10000, "no footer (\(name)): \(lit[1])")
        #expect(lit[2] >= 2900, "no timeline (\(name)): \(lit[2])")
        // Rows run from the top: the light is where the bands say.
        #expect(lit[3] == 0, "light above the column (\(name))")
    }
}

/// Welcome and Done draw no footer and no title of the shell's; the timeline
/// is still there.
@MainActor
@Test func welcomeAndDoneDrawNoFooter() async throws {
    for (name, context) in shellContexts {
        for route in [CompanionRoute.onboarding(.welcome), .onboardingDone] {
            let raster = try #require(ShellPixels.render(onboarding(route, visited: Set(OnboardingStep.allCases)),
                                                         in: context))
            let lit = await raster.lit(in: [Band.footer, Band.onboardingTitle, Band.timeline])
            #expect(lit[0] == 0, "\(route) draws a footer (\(name)): \(lit[0])")
            #expect(lit[1] == 0, "\(route) draws a title (\(name)): \(lit[1])")
            #expect(lit[2] >= 2900, "\(route) has no timeline (\(name)): \(lit[2])")
        }
    }
}

/// Settings draws its rail and the pane's title in light ink.
@MainActor
@Test func settingsDrawsItsRailAndThePanesTitle() async throws {
    for (name, context) in shellContexts {
        let shell = SettingsShell(selection: .constant(.general), version: Copy.Shell.railFooter(version: "1.0")) {
            Color.clear
        }
        let raster = try #require(ShellPixels.render(shell, in: context))
        #expect(raster.width == windowPixels.width && raster.height == windowPixels.height,
                "not the window's size (\(name))")
        let lit = await raster.lit(in: [Band.rail, Band.paneTitle])
        #expect(lit[0] >= 3500, "no rail (\(name)): \(lit[0])")
        #expect(lit[1] >= 1900, "no title (\(name)): \(lit[1])")
    }
}

/// The root view picks the shell from the route: the rail and no timeline
/// for a pane, the timeline and the footer for a step.
@MainActor
@Test func theRootDrawsTheRoutesShell() async throws {
    let model = CompanionRootModel(route: .settings(.about))
    let root = CompanionRootView(model: model, version: "Glint 1.0", content: { _ in AnyView(Color.clear) },
                                 onBack: {}, onContinue: {}, onSelectPane: { _ in }, onKeep: {}, onDiscard: {})
    let settings = try #require(ShellPixels.render(root, in: shellContexts[0].1))
    let pane = await settings.lit(in: [Band.rail, Band.timeline])
    #expect(pane[0] >= 3500, "a pane has no rail: \(pane[0])")
    #expect(pane[1] == 0, "a pane drew a timeline: \(pane[1])")
    model.route = .onboarding(.voice)
    let step = try #require(ShellPixels.render(root, in: shellContexts[0].1))
    let lit = await step.lit(in: [Band.timeline, Band.footer])
    #expect(lit[0] >= 2900, "a step has no timeline: \(lit[0])")
    #expect(lit[1] >= 10000, "a step has no footer: \(lit[1])")
}

// MARK: - Pixels

/// Renders a view over the Obsidian stand-in (`#0E0E12`) and counts the
/// pixels at least `margin` brighter, in relative luminance, than the
/// stand-in.
enum ShellPixels {
    static let standIn = (red: 0x0E, green: 0x0E, blue: 0x12)
    static let scale: CGFloat = 2

    struct Raster: Sendable {
        let width: Int
        let height: Int
        /// Straight sRGB, four bytes a pixel, the top row first.
        let bytes: [UInt8]

        /// The lit pixels inside `rect`, in points from the view's top-left.
        func lit(in rect: CGRect, margin: Double = 0.2) -> Int {
            let floor = ShellPixels.luminance(standIn.red, standIn.green, standIn.blue) + margin
            let x0 = max(0, Int(rect.minX * ShellPixels.scale))
            let x1 = min(width, Int(rect.maxX * ShellPixels.scale))
            let y0 = max(0, Int(rect.minY * ShellPixels.scale))
            let y1 = min(height, Int(rect.maxY * ShellPixels.scale))
            guard x0 < x1, y0 < y1 else { return 0 }
            var count = 0
            for y in y0 ..< y1 {
                for x in x0 ..< x1 {
                    let index = (y * width + x) * 4
                    let light = ShellPixels.luminance(Int(bytes[index]), Int(bytes[index + 1]), Int(bytes[index + 2]))
                    if light >= floor { count += 1 }
                }
            }
            return count
        }

        /// The lit pixels in each of `rects`, counted off the main actor so a
        /// render test does not hold it while it counts.
        func lit(in rects: [CGRect]) async -> [Int] {
            await Task.detached { [self] in rects.map { lit(in: $0) } }.value
        }
    }

    /// One sRGB byte to linear light, looked up rather than computed per
    /// pixel (a `pow` per pixel holds the main actor too long).
    private static let linear: [Double] = (0 ..< 256).map { byte in
        let value = Double(byte) / 255
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    static func luminance(_ red: Int, _ green: Int, _ blue: Int) -> Double {
        0.2126 * linear[red] + 0.7152 * linear[green] + 0.0722 * linear[blue]
    }

    /// Renders `view` in `design` (the override is process-wide, and set
    /// only while this synchronous call runs, so no other render sees it).
    @MainActor
    static func render(_ view: some View, in design: DesignContext) -> Raster? {
        OffscreenGlass.warmUp()
        DesignContextOverride.current = design
        defer { DesignContextOverride.current = nil }
        let backdrop = Color(red: Double(standIn.red) / 255, green: Double(standIn.green) / 255,
                             blue: Double(standIn.blue) / 255)
        let renderer = ImageRenderer(content: view.background(backdrop).environment(\.colorScheme, .dark))
        renderer.scale = scale
        guard let image = renderer.cgImage,
              let space = CGColorSpace(name: CGColorSpace.sRGB)
        else { return nil }
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height,
                                          bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn ? Raster(width: width, height: height, bytes: bytes) : nil
    }
}
