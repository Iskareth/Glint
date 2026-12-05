import AppKit
import SwiftUI
import Testing
@testable import GlintUI

// Regression, 2026-09-20/21. A long answer rendered as a single scrolling line
// in a popover that never grew.
//
// The result area is the only compressible row, so the *rendered* height can
// never exceed the height the panel has already granted: SwiftUI lays out
// inside what it is given, the area shrinks to fit, and the measurement reports
// the height we started with. Reporting that back as "the height the content
// wants" is a deadlock — the panel has no reason to grow, so the area stays
// collapsed.
//
// The assertion that catches it: what the popover asks for must not depend on
// how much room it was given.

@MainActor
private func reportedHeight(hostedAt height: CGFloat, scenario: PopoverFixtures.Scenario,
                            hairline: CGFloat? = nil) -> CGFloat {
    var reported: CGFloat = 0
    let view = PopoverView(model: PopoverFixtures.model(for: scenario)) { reported = $0 }
        .environment(\.glintHairline, hairline)
    let hosting = NSHostingView(rootView: AnyView(view))
    hosting.sizingOptions = []
    hosting.frame = CGRect(x: 0, y: 0, width: Tokens.Metric.popoverWidth, height: height)
    hosting.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.35))
    hosting.layoutSubtreeIfNeeded()
    return reported
}

@Test @MainActor func theWantedHeightDoesNotDependOnTheHeightGranted() {
    // 149 pt is the prompt-state height the panel opens at, i.e. the height the
    // result has to grow out of. 400 pt is roomy. Both must ask for the same.
    let cramped = reportedHeight(hostedAt: 149, scenario: .result)
    let roomy = reportedHeight(hostedAt: 400, scenario: .result)
    #expect(cramped > 0 && roomy > 0)
    #expect(abs(cramped - roomy) < 1,
            "asked for \(cramped) pt when given 149 and \(roomy) pt when given 400 — the request is following the grant")
}

@Test @MainActor func aLongAnswerAsksForMoreThanThePromptStateHeight() {
    let prompt = reportedHeight(hostedAt: 149, scenario: .prompt)
    let result = reportedHeight(hostedAt: 149, scenario: .result)
    #expect(result > prompt + 40,
            "a multi-line answer asked for \(result) pt against a prompt state of \(prompt) pt — it is not asking to grow")
}

/// The same promise at both pixel densities, stated rather than inherited from
/// whatever display the test happens to run on. The arithmetic used to assume a
/// half-point hairline while the dividers draw one device pixel — a whole point
/// at 1× — so the request followed the grant by a point on a 1× screen and not
/// at all on a 2× one. It surfaced only when this Mac's main display became a
/// 1× external monitor (2026-10-04); a test that depends on the desk it runs on
/// would have hidden it again on the next Retina run.
// MARK: - M5's rows grow the popover by exactly their tokens

/// What a model's popover asks for, hosted at `height`, at a stated hairline.
@MainActor
private func reportedHeight(of model: SessionModel, hostedAt height: CGFloat = 400, hairline: CGFloat) -> CGFloat {
    var reported: CGFloat = 0
    let view = PopoverView(model: model) { reported = $0 }
        .environment(\.glintHairline, hairline)
    let hosting = NSHostingView(rootView: AnyView(view))
    hosting.sizingOptions = []
    hosting.frame = CGRect(x: 0, y: 0, width: Tokens.Metric.popoverWidth, height: height)
    hosting.layoutSubtreeIfNeeded()
    RunLoop.current.run(until: Date().addingTimeInterval(0.35))
    hosting.layoutSubtreeIfNeeded()
    return reported
}

/// Each M5 row adds exactly its token height to what the popover asks for —
/// the preview in Prompt and below an answer, the open list, the history and
/// the capture-failed notice — so the panel is placed for the popover it
/// shows. A scrolled list's rows keep `ScrolledRowRing.room` round them, so a
/// focused row's ring is drawn inside the clip (the M10a seam review), and
/// the room is drawn as counted. **Stated at 1×** (a 1 pt hairline), the density of this Mac's main
/// display since 2026-10-04: the rows themselves carry no hairline, so the
/// deltas hold at 2× too, but the density a test assumes is written down
/// rather than inherited from the desk (CLAUDE.md).
@Test @MainActor func eachNewRowAddsExactlyItsTokenHeight() {
    let metric = Tokens.Metric.self
    let hairline: CGFloat = 1
    guard let screenshot = PopoverFixtures.screenshot() else {
        Issue.record("no demo screenshot")
        return
    }
    let preview = PopoverLayout.previewHeight(pixelWidth: screenshot.pixelWidth,
                                              pixelHeight: screenshot.pixelHeight) + metric.previewRowGap
    #expect(preview == metric.previewRowMaxHeight + metric.previewRowGap, "a 640 × 400 preview is capped at 96 pt")

    struct Case {
        let name: String
        let base: () -> SessionModel
        let add: (SessionModel) -> Void
        let tokens: CGFloat
    }
    let threeRows = PanelList(kind: .skills, rows: (0 ..< 3).map { PanelRow(id: "\($0)", title: "Voice \($0)") })
    let titled = PanelList(kind: .skills, title: "Voices", rows: threeRows.rows)
    let history = PopoverFixtures.sampleHistory
    let spotlight = SpotlightMetric.self
    // M10a lane P1: every piece of Prompt is glass of its own, `pieceGap`
    // from the bar, and the open list is as tall as `SpotlightListLayout`
    // counts it (its title is not drawn: the first line is the list's own).
    // Below an answer the preview sits over the card's field, as before.
    let cases = [
        Case(name: "preview in Prompt", base: { PopoverFixtures.model(for: .promptAsk) },
             add: { $0.attachment = screenshot },
             tokens: metric.previewRowMaxHeight + 2 * spotlight.piecePadV + spotlight.pieceGap),
        Case(name: "preview below an answer", base: { PopoverFixtures.model(for: .result) },
             add: { $0.attachment = screenshot }, tokens: preview),
        Case(name: "the open list", base: { PopoverFixtures.model(for: .prompt) },
             add: { $0.openList(threeRows) },
             tokens: spotlight.pieceGap + SpotlightListLayout.height(of: threeRows, scale: .standard)),
        Case(name: "a titled list", base: { PopoverFixtures.model(for: .prompt) },
             add: { $0.openList(titled) },
             tokens: spotlight.pieceGap + SpotlightListLayout.height(of: titled, scale: .standard)),
        Case(name: "the history", base: { PopoverFixtures.model(for: .promptAsk) },
             add: { $0.history = history },
             tokens: spotlight.pieceGap + 2 * spotlight.piecePadV + 2 * metric.panelListLabelHeight
                 + 3 * metric.historyRowHeight + 2 * ScrolledRowRing.room),
        Case(name: "the capture-failed notice", base: { PopoverFixtures.model(for: .promptAsk) },
             add: { $0.noticeRow = .captureFailed },
             tokens: metric.noticeRowHeight + 2 * spotlight.piecePadV + spotlight.pieceGap),
    ]
    for item in cases {
        let without = reportedHeight(of: item.base(), hairline: hairline)
        let model = item.base()
        item.add(model)
        let with = reportedHeight(of: model, hairline: hairline)
        #expect(without > 0 && with > 0, "\(item.name): nothing reported")
        #expect(abs(with - without - item.tokens) < 0.5,
                "\(item.name) added \(with - without) pt; its tokens are \(item.tokens) pt")
    }
}

/// The history shows at most five rows; more scroll inside it.
@Test @MainActor func theHistoryStopsGrowingAtFiveRows() {
    let rows = (0 ..< 9).map { PanelRow(id: "\($0)", title: "Answer \($0)", group: "Recent") }
    let five = PopoverFixtures.model(for: .promptAsk)
    five.history = PanelList(kind: .history, rows: Array(rows.prefix(5)))
    let nine = PopoverFixtures.model(for: .promptAsk)
    nine.history = PanelList(kind: .history, rows: rows)
    #expect(abs(reportedHeight(of: five, hairline: 1) - reportedHeight(of: nine, hairline: 1)) < 0.5)
}

@Test @MainActor func theWantedHeightDoesNotDependOnTheGrantAtEitherPixelDensity() {
    for hairline: CGFloat in [1, 0.5] {
        let cramped = reportedHeight(hostedAt: 149, scenario: .result, hairline: hairline)
        let roomy = reportedHeight(hostedAt: 400, scenario: .result, hairline: hairline)
        #expect(cramped > 0 && roomy > 0)
        #expect(abs(cramped - roomy) < 0.25,
                "at a \(hairline) pt hairline: asked for \(cramped) pt when given 149 and \(roomy) pt when given 400")
    }
}

/// **⏎ grows the bar into the card** (M10a lane P1; the plan's §1 step 4):
/// what the popover asks for goes from the bare bar's 48 pt to the card's
/// arithmetic — the `YOU` line, `Thinking…`, the Stop control and the field
/// carried down to its bottom — and the panel's spring follows it over the
/// grow's 240 ms with no bounce. **Stated at 1×** (a 1 pt hairline), the
/// density of this Mac's main display; no row of the layout is a hairline,
/// so it holds at 2× too.
@Test @MainActor func returnGrowsTheBarIntoTheCard() {
    let model = PopoverFixtures.model(for: .promptAsk)
    let bar = reportedHeight(of: model, hairline: 1)
    #expect(abs(bar - SpotlightMetric.barHeight) < 0.5, "the bare bar asked for \(bar) pt")
    model.beginStreaming(sentPrompt: "Shorter")
    let card = reportedHeight(of: model, hairline: 1)
    let counted = PopoverLayout.height(of: PopoverLayout.rows(for: model))
    #expect(abs(card - counted) < 0.5, "the card asked for \(card) pt; its arithmetic is \(counted) pt")
    #expect(card > bar + 60, "the card is \(card) pt against the bar's \(bar) pt")

    var spring = PopoverPanelController.growSpring(value: Double(bar))
    #expect(spring.response == Tokens.Motion.Spotlight.growDuration)
    #expect(spring.dampingFraction == 1, "the grow bounces")
    spring.retarget(Double(card))
    var peak = Double(bar)
    for _ in 0 ..< 120 {
        spring.advance(by: 1.0 / 120)
        peak = max(peak, spring.value)
    }
    #expect(peak <= Double(card) + 0.5, "the grow overshot to \(peak) pt")
    #expect(spring.isSettled, "the grow has not settled within a second")
}

/// A panel already at the height it asked for is told when its rows grow
/// (the M10a final review): card B arriving under Claude's words once they
/// have stopped is squeezed into the conversation, the one compressible row,
/// and the rendered height does not move — so nothing reported it, and the
/// panel never grew to show the card (measured: 178 pt hosted, 463 pt
/// wanted, no report). Hosted as the controller hosts it, at its height.
/// Mutation killed: the layout's height not a trigger of its own.
@Test @MainActor func aCardArrivingInASettledPanelAsksForItsHeight() throws {
    var reports: [CGFloat] = []
    let session = SessionModel()
    session.beginActConversation(sentPrompt: "add this to linear", connections: ["claude.ai Linear"])
    session.actConnected()
    let view = PopoverView(model: session) { reports.append($0) }
    let hosting = NSHostingView(rootView: AnyView(view))
    hosting.sizingOptions = []
    let first = PopoverLayout.height(of: PopoverLayout.rows(for: session))
    hosting.frame = CGRect(x: 0, y: 0, width: Tokens.Metric.popoverWidth, height: first)
    // In a window, never ordered in: the platform views are built.
    let window = NSWindow(contentRect: CGRect(x: -10_000, y: -10_000, width: Tokens.Metric.popoverWidth,
                                              height: first),
                          styleMask: [.borderless], backing: .buffered, defer: true)
    window.isReleasedWhenClosed = false
    window.contentView = hosting
    defer { window.contentView = nil }
    func settle() {
        for _ in 0 ..< 5 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
    }
    settle()
    #expect(reports.last.map { abs($0 - first) < 0.5 } == true, "\(reports) for \(first)")

    reports = []
    session.enqueueActCard(try ActCardSightingAnchorTests.card("q1", "t1", sentences: 4))
    settle()
    let wanted = PopoverLayout.height(of: PopoverLayout.rows(for: session))
    #expect(wanted > first + 100, "the card adds \(wanted - first) pt")
    #expect(reports.last.map { abs($0 - wanted) < 0.5 } == true,
            "card B arrived and the popover asked for \(reports), not \(wanted) pt")
}
