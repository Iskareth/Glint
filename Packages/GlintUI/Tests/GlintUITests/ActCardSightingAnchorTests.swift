//  ActCardSightingAnchorTests.swift — the on-screen half of ⌘⏎'s rule,
//  measured on the real anchor (THREAT-MODEL T24; DESIGN decision 333; the
//  M10a review's gate-1, gate-2, gate-3 and say-1).
//
//  `CardBTests` holds `ActCardSighting`, the value. These hold what feeds it:
//  `ActCardSightingAnchor`, the only producer of sightings, in the views it is
//  really drawn in — the real popover hosted as `PopoverPanelController`
//  hosts it (a borderless window, `PanelContentView`, an `NSHostingView`
//  inside the shadow margin with no sizing of its own, resized as `apply`
//  resizes it on each tick of the spring), and a SwiftUI `ScrollView`, as the
//  conversation will scroll. The shipped anchor read `visibleRect.height`,
//  which from macOS 14 is not cut to the view's own bounds: every card below
//  read as on screen. A test window is never ordered in, so each test stands
//  in for "the window is on screen" (`Anchor.windowShows`) and for the
//  displays it is on (`Anchor.displays`: the Mac running the tests may have
//  any, or none awake), and for nothing else. A safety rule: each assertion
//  was mutation-tested.

import AppKit
import Foundation
@testable import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

/// The popover's window, content view and hosting view, as
/// `PopoverPanelController` builds and resizes them.
@MainActor
private final class HostedPanel {
    let window: NSWindow
    let content: PanelContentView
    let hosting: NSHostingView<AnyView>

    init(_ view: some View, height: CGFloat) {
        let frame = Self.windowFrame(height)
        window = NSWindow(contentRect: frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        content = PanelContentView(frame: CGRect(origin: .zero, size: frame.size))
        window.contentView = content
        hosting = NSHostingView(rootView: AnyView(view))
        hosting.sizingOptions = []
        hosting.frame = Self.inset(height)
        content.visibleRect2 = Self.inset(height)
        content.addSubview(hosting)
    }

    static func windowFrame(_ height: CGFloat) -> CGRect {
        Placement.windowFrame(forVisibleRect: CGRect(x: 200, y: 160, width: Tokens.Metric.popoverWidth, height: height))
    }

    static func inset(_ height: CGFloat) -> CGRect {
        CGRect(x: Tokens.Metric.shadowMarginSide, y: Tokens.Metric.shadowMarginBottom,
               width: Tokens.Metric.popoverWidth, height: height)
    }

    /// As `PopoverPanelController.apply` does, each tick of its spring.
    func resize(to height: CGFloat) {
        let frame = Self.windowFrame(height)
        window.setFrame(frame, display: false)
        content.frame = CGRect(origin: .zero, size: frame.size)
        content.visibleRect2 = Self.inset(height)
        hosting.frame = Self.inset(height)
    }

    /// Runs the main run loop — SwiftUI's updates, and the anchor's reports,
    /// which go out on its next pass (`Anchor.afterThisPass`) — and lays the
    /// popover out again.
    func settle(_ milliseconds: Int = 250) {
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(Double(milliseconds) / 1000))
        hosting.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    }

    var anchor: ActCardSightingAnchor.Anchor? { hosting.firstDescendant(of: ActCardSightingAnchor.Anchor.self) }

    /// The anchor leaves with its window's content; the window is never
    /// ordered in, so it is never closed (as `ActCardInViewTests` does).
    func close() {
        window.contentView = nil
    }
}

extension ActCardSightingAnchor.Anchor {
    /// Stands in for what a test window cannot be: ordered in and not
    /// covered, on a display that holds the whole of it.
    func standInOnScreen() {
        windowShows = { _ in true }
        displays = { [CGRect(x: -100_000, y: -100_000, width: 200_000, height: 200_000)] }
    }
}

/// What an anchor said, in order.
@MainActor
private final class Reports {
    var said: [(id: String, onScreen: Bool)] = []
    var last: (id: String, onScreen: Bool)? { said.last }
    func add(_ id: String, _ onScreen: Bool) { said.append((id, onScreen)) }
}

@MainActor
@Suite("M10a: the card's on-screen anchor, measured")
struct ActCardSightingAnchorTests {
    static func session(_ cards: [(String, String)] = [("q1", "t1")]) throws -> SessionModel {
        let session = SessionModel()
        session.beginActConversation(sentPrompt: "add this to linear", connections: ["claude.ai Linear"])
        session.actConnected()
        for (id, toolUseID) in cards { session.enqueueActCard(try ActConversationModelTests.card(id, toolUseID)) }
        return session
    }

    static func popover(_ session: SessionModel) -> some View {
        PopoverView(model: session) { _ in }
    }

    // MARK: - The real popover

    /// A card wholly inside the popover is seen — through the real popover's
    /// views, every one of which cuts it — and only once its window shows:
    /// a window not ordered in sees nothing. Mutations killed: the window
    /// gate dropped (`windowShows` not asked); the anchor dropped from
    /// `ActCardView`.
    @Test func aCardThatShowsInThePopoverIsSeen() throws {
        let session = try Self.session()
        let panel = HostedPanel(Self.popover(session), height: 600)
        defer { panel.close() }
        panel.settle()
        let anchor = try #require(panel.anchor, "the card's view carries its anchor")
        #expect(anchor.bounds.height > 100)
        let sight = ActCardSightingAnchor.Anchor.sight(of: anchor)
        #expect(sight.visibleHeight >= anchor.bounds.height - 1, "\(sight) for \(anchor.bounds)")
        #expect(session.actConversation?.sighting.since == nil, "a window not on screen shows nothing")

        anchor.standInOnScreen()
        anchor.check()
        panel.settle(50)
        #expect(session.actConversation?.sighting.cardID == "q1")
        #expect(session.actConversation?.sighting.since != nil)
    }

    /// A card pushed out of the popover — its content taller than the panel
    /// has grown to — is not seen, although the window shows and its height
    /// is less than the window's (gate-1: the shipped anchor said yes). When
    /// the panel then grows on its spring and shows it, it is seen without
    /// anything else asking (gate-2: the shipped anchor never looked again).
    /// Mutations killed: `visibleRect.height` for the card's shown height;
    /// only clipping views cutting it.
    @Test func aCardOutsideThePopoverIsSeenOnlyOnceThePanelGrowsToShowIt() throws {
        let session = try Self.session()
        let panel = HostedPanel(Self.popover(session), height: 110)
        defer { panel.close() }
        panel.settle()
        let anchor = try #require(panel.anchor)
        anchor.standInOnScreen()
        anchor.check()
        panel.settle(50)
        let sight = ActCardSightingAnchor.Anchor.sight(of: anchor)
        #expect(sight.visibleHeight < anchor.bounds.height - ActCardSighting.edgeTolerance,
                "\(sight) for \(anchor.bounds)")
        #expect(anchor.bounds.height < panel.window.frame.height, "the shipped anchor's case: the window is taller")
        #expect(session.actConversation?.sighting.since == nil, "a card outside the popover is not on screen")

        // The spring's ticks: the window, the content view and the hosting
        // view, and nothing else — no check is asked for.
        for height in stride(from: CGFloat(130), through: 640, by: 30) {
            panel.resize(to: height)
            RunLoop.main.run(until: Date().addingTimeInterval(0.016))
        }
        panel.settle()
        #expect(ActCardSightingAnchor.Anchor.sight(of: anchor).visibleHeight >= anchor.bounds.height - 1)
        #expect(session.actConversation?.sighting.cardID == "q1")
        #expect(session.actConversation?.sighting.since != nil, "grown to show it, it is seen")
    }

    /// The card scrolls in the conversation (lane P1's shell), the popover's
    /// one compressible row: a panel not yet grown squeezes it to a sliver
    /// that a taller card fills at once. The anchor is told the height the
    /// layout gives that scroll view — the very height it has once the panel
    /// has grown, so a card taller than it can still count by filling it —
    /// and a squeezed sliver is not taken for it (lane C's gate-1 and gate-2,
    /// red on the merged shell before; `CardBTests.aSqueezedViewIsNotAWholeView`
    /// holds the rule). Mutation killed: the popover not publishing the plan
    /// (`glintConversationViewport` unset), which turns this and the two
    /// tests above red.
    @Test func aSqueezedConversationIsNotAWholeView() throws {
        let session = try Self.session()
        // As the controller says while its spring grows the panel to 640
        // (`PopoverPanelController.settledHeight`): where it comes to rest.
        session.panelSettledHeight = 640
        let panel = HostedPanel(Self.popover(session), height: 110)
        defer { panel.close() }
        panel.settle()
        let anchor = try #require(panel.anchor)
        let clip = try #require(anchor.enclosingScrollView?.contentView, "card B scrolls in the conversation")
        let planned = try #require(anchor.plannedViewport, "the popover says how tall its conversation is")
        #expect(clip.bounds.height < anchor.bounds.height, "squeezed: \(clip.bounds.height)")
        #expect(anchor.bounds.height < planned, "the card fits its conversation as planned")
        anchor.standInOnScreen()
        anchor.check()
        panel.settle(50)
        let sight = ActCardSightingAnchor.Anchor.sight(of: anchor)
        #expect(sight.visibleHeight >= clip.bounds.height - 1, "scrolled into view, it fills the sliver: \(sight)")
        #expect(session.actConversation?.sighting.since == nil, "a sliver of the card is not the card")

        panel.resize(to: 640)
        panel.settle()
        #expect(anchor.plannedViewport == planned, "the plan is the layout's, not the panel's")
        #expect(abs(planned - clip.bounds.height) <= 1, "grown, planned \(planned), drawn \(clip.bounds.height)")
        #expect(session.actConversation?.sighting.since != nil, "grown, the whole card shows")
    }

    /// The tick that shows the card is the spring's last: the window grows
    /// first (`apply`), the hosting view after it, and then SwiftUI lays the
    /// content out again — nothing that resizes the card or asks for a check.
    /// The anchor sees it from the views above it moving, or from its look
    /// once the pass is over (gate-2). Mutation killed: neither — no observer
    /// on the views above and no second look; each alone is enough here.
    @Test func theSpringsLastTickShowsTheCard() throws {
        let session = try Self.session()
        let panel = HostedPanel(Self.popover(session), height: 110)
        defer { panel.close() }
        panel.settle()
        let anchor = try #require(panel.anchor)
        anchor.standInOnScreen()
        for height in [CGFloat(120), 130] {
            panel.resize(to: height)
            RunLoop.main.run(until: Date().addingTimeInterval(0.016))
        }
        anchor.check()
        panel.settle(50)
        #expect(session.actConversation?.sighting.since == nil, "still outside the popover")
        panel.resize(to: 640)
        panel.settle()
        #expect(ActCardSightingAnchor.Anchor.sight(of: anchor).visibleHeight >= anchor.bounds.height - 1)
        #expect(session.actConversation?.sighting.since != nil, "the last tick showed it, and it was seen")
    }

    /// A fold opened above the card pushes it out of a panel that has not
    /// grown: it is seen to leave, though nothing about the card itself
    /// changed; closed again, it comes back and its reading time starts
    /// again. Closing it moves SwiftUI's content view's frame first and its
    /// bounds after, so a look at the frame change alone saw the card still
    /// away (found by this test); the bounds observer, and the second look
    /// once the pass is over, each see it come back.
    /// Mutations killed: no observer on the views above; `visibleRect.height`;
    /// `send` dropping a change.
    @Test func aFoldOpeningAboveIsSeenToPushTheCardAway() throws {
        let session = SessionModel()
        session.beginActConversation(sentPrompt: "add this to linear", connections: ["claude.ai Linear"])
        session.actConnected()
        let long = String(repeating: "A long title Claude wrote for the first issue. ", count: 60)
        session.enqueueActCard(try ActConversationModelTests.card("q1", "t1", title: long))
        session.enqueueActCard(try ActConversationModelTests.card("q2", "t2"))
        session.actCardCommitted(id: "q1")
        session.actCallEnded(id: "t1", .sent(reply: "Created ENG-1", tooLongToShow: false))
        #expect(session.actConversation?.head?.id == "q2")
        let panel = HostedPanel(Self.popover(session), height: 640)
        defer { panel.close() }
        panel.settle()
        let anchor = try #require(panel.anchor)
        anchor.standInOnScreen()
        anchor.check()
        panel.settle(50)
        let first = try #require(session.actConversation?.sighting.since, "q2 shows below the closed fold")
        #expect(session.actConversation?.sighting.cardID == "q2")

        session.toggleActFold("t1")
        panel.settle()
        #expect(ActCardSightingAnchor.Anchor.sight(of: anchor).visibleHeight
            < anchor.bounds.height - ActCardSighting.edgeTolerance, "the open fold pushed q2 out")
        #expect(session.actConversation?.sighting.since == nil, "q2 was seen to leave")

        session.toggleActFold("t1")
        panel.settle()
        let again = try #require(session.actConversation?.sighting.since, "q2 is back")
        #expect(again > first, "its reading time starts again")
    }

    /// One card's anchor hands over to the next: the first card's leaving is
    /// said for it, and the next starts its own reading time. In the gap
    /// between the head changing and the anchor's word, the old sighting does
    /// not answer for the new head (gate-3's O1). And a card that folds takes
    /// its anchor with it, said to leave. Mutations killed: `commitFrom`
    /// without the id check; `send` dropping a change. (Saying the old card's
    /// leaving, and `leave()`'s own word, are each backed by another — the
    /// session's record of the next card, the view leaving its window — and
    /// survive alone.)
    @Test func theAnchorHandsOverFromOneCardToTheNext() throws {
        let session = try Self.session([("q1", "t1"), ("q2", "t2")])
        let panel = HostedPanel(Self.popover(session), height: 640)
        defer { panel.close() }
        panel.settle()
        let anchor = try #require(panel.anchor)
        anchor.standInOnScreen()
        anchor.check()
        panel.settle(50)
        let first = try #require(session.actConversation?.sighting.since)
        #expect(session.actConversation?.sighting.cardID == "q1")

        // q1 cancelled: q2 is the head before any anchor has said so.
        session.actCallEnded(id: "t1", .notSent(.declined))
        #expect(session.actConversation?.head?.id == "q2")
        let stamp = ContinuousClock.now
        #expect(ActCardSighting.commitFrom(drawnAt: stamp, sighting: session.actConversation?.sighting, card: "q2")
            == nil, "q1's sighting never answers for q2")

        panel.settle()
        let anchorNow = try #require(panel.anchor)
        anchorNow.standInOnScreen()
        anchorNow.check()
        panel.settle(50)
        let sighting = try #require(session.actConversation?.sighting)
        #expect(sighting.cardID == "q2")
        let second = try #require(sighting.since)
        #expect(second > first, "q2's reading time is its own")
        #expect(ActCardSighting.commitFrom(drawnAt: stamp, sighting: sighting, card: "q2")
            == max(stamp, second + ActCardSighting.readingTime))

        // Approved, q2 folds: its anchor goes, and says it left.
        session.actCardCommitted(id: "q2")
        panel.settle()
        #expect(panel.anchor == nil, "a folded card has no anchor")
        #expect(session.actConversation?.sighting.since == nil, "the card that went was said to leave")
    }

    // MARK: - The view the panel comes to rest with (the M10a final review's G1)

    /// A Linear card whose description runs `sentences` sentences.
    static func card(_ id: String, _ toolUseID: String, sentences: Int) throws -> ActCardModel {
        let description = String(repeating: "Customers in the EU see a 500 at the last step of checkout. ",
                                 count: sentences)
        let held = try ActProposal.held(
            serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
            input: ["team": "ENG", "title": "Checkout fails for EU customers after the VAT change",
                    "description": .string(description)]
        ).get()
        return ActCardModel.held(id: id, toolUseID: toolUseID, binding: held.binding,
                                 sanitised: ActSanitised(values: held.values, report: ActSanitiserReport()),
                                 connection: "Linear", toolPart: held.toolPart, shape: .measured,
                                 askedByGlint: true)
    }

    /// A selection low on the screen (a Slack message near its composer):
    /// the popover was placed below it for the 48 pt bar, its top edge
    /// pinned, and when card B arrives the panel cannot grow to the height
    /// the layout wants — the conversation is short for good, and shorter
    /// than the card. The card counts once it fills that view, as a card
    /// taller than its view always has; the plan the panel can never reach
    /// left it unapprovable at every scroll position (G1, measured: never
    /// seen). Scrolled so the view shows anything but the card, it is not
    /// seen. And a panel at this very height on its way to the whole plan —
    /// the spring's frame, not its rest — shows nothing yet. Mutations
    /// killed: the popover handing the anchor the plan (`scrolled`) again;
    /// `settledConversationViewport` not taking what the panel cannot grant.
    @Test func aConversationShortForGoodStillShowsItsCard() throws {
        let screen = ScreenGeometry(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                    visibleFrame: CGRect(x: 0, y: 70, width: 1440, height: 805))
        let bottom = 70 + Tokens.Metric.screenMargin + Tokens.Metric.anchorGap + 330
        let selection = CGRect(x: 400, y: bottom, width: 300, height: 18)
        let session = SessionModel()
        let bar = PopoverLayout.height(of: PopoverLayout.rows(for: session))
        let placed = Placement.popover(anchor: selection, contentHeight: bar, screens: [screen], mainScreen: screen)
        #expect(placed.edge == .below, "placed for the bar, below the selection")
        session.resultAreaMaxHeight = placed.resultAreaCap
        session.beginActConversation(sentPrompt: "add this to linear", connections: ["claude.ai Linear"])
        session.actConnected()
        session.enqueueActCard(try Self.card("q1", "t1", sentences: 4))
        let wanted = PopoverLayout.height(of: PopoverLayout.rows(for: session))
        let rest = Placement.resized(placed, toHeight: wanted)
        #expect(rest.visibleRect.height < wanted - 50, "pinned at the screen's margin: \(rest.visibleRect.height)")
        // What the controller says once its spring is still.
        session.panelSettledHeight = PopoverPanelController.settledHeight(rest, target: wanted, springMoving: false)
        let panel = HostedPanel(Self.popover(session), height: rest.visibleRect.height)
        defer { panel.close() }
        panel.settle()
        let anchor = try #require(panel.anchor)
        let scroller = try #require(anchor.enclosingScrollView, "card B scrolls in the conversation")
        let clip = scroller.contentView
        let document = try #require(scroller.documentView)
        #expect(anchor.bounds.height > clip.bounds.height + 10,
                "the card (\(anchor.bounds.height)) is taller than its view (\(clip.bounds.height))")
        anchor.standInOnScreen()
        anchor.check()
        panel.settle(300)
        func scroll(to y: CGFloat) {
            clip.scroll(to: NSPoint(x: clip.bounds.minX, y: y))
            scroller.reflectScrolledClipView(clip)
            panel.settle(30)
        }
        var seen: [CGFloat] = []
        var unseen: [CGFloat] = []
        var y: CGFloat = 0
        while y <= max(0, document.frame.height - clip.bounds.height) + 1 {
            scroll(to: y)
            if session.actConversation?.sighting.since != nil { seen.append(y) } else { unseen.append(y) }
            y += 10
        }
        #expect(!seen.isEmpty, "a card in a conversation short for good is never on screen")
        #expect(!unseen.isEmpty, "a card is on screen wherever the conversation is scrolled: \(seen)")
        let top = document.isFlipped ? 0 : document.frame.height - clip.bounds.height
        scroll(to: top)
        #expect(session.actConversation?.sighting.since == nil, "the conversation's top shows `YOU` above the card")

        // The same frame on the spring's way to the whole height.
        let filling = try #require(seen.first)
        scroll(to: filling)
        #expect(session.actConversation?.sighting.since != nil)
        session.panelSettledHeight = wanted
        panel.settle()
        #expect(session.actConversation?.sighting.since == nil, "a sliver on the way to the whole card counted")
    }

    /// Where the panel comes to rest, as the controller tells the session:
    /// the placement's grant of the content's last request while the spring
    /// moves — its destination, never a frame on the way — and the height it
    /// has once still, or before any request (G1). The controller publishes
    /// it as a report arrives, without a panel on screen. Mutations killed:
    /// the frame it has while the spring moves; no publication on a report.
    @Test func theControllerSaysWhereThePanelComesToRest() {
        let screen = ScreenGeometry(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                    visibleFrame: CGRect(x: 0, y: 70, width: 1440, height: 805))
        let low = CGRect(x: 400, y: 70 + Tokens.Metric.screenMargin + Tokens.Metric.anchorGap + 330,
                         width: 300, height: 18)
        let placed = Placement.popover(anchor: low, contentHeight: 48, screens: [screen], mainScreen: screen)
        let midway = Placement.resized(placed, toHeight: 200)
        #expect(PopoverPanelController.settledHeight(midway, target: 300, springMoving: true) == 300)
        #expect(PopoverPanelController.settledHeight(midway, target: 900, springMoving: true) == 330, "the grant")
        #expect(PopoverPanelController.settledHeight(midway, target: 300, springMoving: false) == 200)
        #expect(PopoverPanelController.settledHeight(midway, target: 0, springMoving: true) == 200)

        let session = SessionModel()
        let controller = PopoverPanelController(model: session)
        defer { controller.invalidate() }
        controller.placement = placed
        #expect(session.panelSettledHeight == nil)
        // The first report snaps the panel to what it grants: 330 of 463.
        controller.contentHeightChanged(463)
        #expect(session.panelSettledHeight == 330, "\(String(describing: session.panelSettledHeight))")
    }

    // MARK: - Past a display's edge (the M10a final review's G2)

    /// How much of a rect the displays show, as a height at its full width:
    /// two thirds past the right edge leaves a third; across two displays
    /// side by side, all of it; a display listed twice counts once; none,
    /// nothing. Mutation killed: the duplicate counted twice.
    @Test func whatTheDisplaysShowIsCountedAcrossTheWidthToo() {
        let card = CGRect(x: 1000, y: 400, width: 300, height: 150)
        let left = CGRect(x: 0, y: 0, width: 1100, height: 900)
        let right = CGRect(x: 1100, y: 0, width: 1000, height: 900)
        let height = ActCardSightingAnchor.Anchor.heightOnDisplays
        #expect(abs(height(card, [left]) - 50) < 0.01)
        #expect(abs(height(card, [left, right]) - 150) < 0.01)
        #expect(abs(height(card, [left, left]) - 50) < 0.01, "a display listed twice counted twice")
        #expect(height(card, []) == 0)
        let below = CGRect(x: 0, y: 500, width: 2000, height: 900)
        #expect(abs(height(card, [below]) - 50) < 0.01, "the part below the display's bottom edge shows nothing")
    }

    /// A popover dragged past a display's edge keeps the part beyond it in a
    /// window that still shows: a card with two thirds past the right edge,
    /// or wholly below the bottom, is not on screen — although every view
    /// it is drawn in shows all of it. Moved back onto the display, it is
    /// seen without anything else asking: the window's move is watched.
    /// With the displays this Mac really has, a window far from all of them
    /// shows nothing. Mutations killed: the displays not cutting what shows
    /// (`check` asking `sight` without them); the window's move unwatched;
    /// the real displays not asked (every display standing in).
    @Test func aCardPastTheDisplaysEdgeIsNotSeen() throws {
        let session = try Self.session()
        let panel = HostedPanel(Self.popover(session), height: 600)
        defer { panel.close() }
        panel.settle()
        let anchor = try #require(panel.anchor)
        anchor.standInOnScreen()
        let card = panel.window.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        // A display whose right edge cuts the card a third of the way in.
        let display = CGRect(x: card.minX - 2000, y: card.minY - 2000, width: 2000 + card.width / 3, height: 4000)
        anchor.displays = { [display] }
        anchor.check()
        panel.settle(50)
        #expect(ActCardSightingAnchor.Anchor.sight(of: anchor).visibleHeight >= anchor.bounds.height - 1,
                "every view it is drawn in shows all of it")
        #expect(session.actConversation?.sighting.since == nil, "two thirds past the display's right edge")

        // Dragged left until the whole card is on the display: seen.
        let origin = panel.window.frame.origin
        panel.window.setFrameOrigin(NSPoint(x: origin.x - card.width, y: origin.y))
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        #expect(session.actConversation?.sighting.since != nil, "moved onto the display, it was not seen")

        // Dragged down until the card is wholly below the display's bottom.
        panel.window.setFrameOrigin(NSPoint(x: origin.x - card.width, y: display.minY - card.maxY + origin.y - 10))
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        #expect(session.actConversation?.sighting.since == nil, "a card below every display was seen")

        // The displays this Mac really has: none is 300,000 pt to the left.
        anchor.displays = ActCardSightingAnchor.Anchor().displays
        panel.window.setFrameOrigin(NSPoint(x: -300_000, y: origin.y))
        anchor.check()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        #expect(session.actConversation?.sighting.since == nil, "a window on no display shows its card")
    }

    // MARK: - The next card in the queue (the M10a final review's G3)

    /// A Ready card that leaves — withdrawn, expired, cancelled — hands the
    /// conversation to the next in the queue, and that one opens at its own
    /// top: its question, where it goes and the lines to read before ⌘⏎,
    /// never scrolled away inside the card by the last one's offset, which a
    /// reused view kept while the next card counted as on screen (G3,
    /// measured: 166 pt). And it is seen afresh. Mutation killed: the card's
    /// view not given the card's identity (`.id(card.id)` dropped).
    @Test(arguments: ["withdrawn", "expired", "declined"])
    func theNextCardOpensAtItsTop(_ how: String) throws {
        let session = SessionModel()
        session.beginActConversation(sentPrompt: "add this to linear", connections: ["claude.ai Linear"])
        session.actConnected()
        session.enqueueActCard(try Self.card("qA", "tA", sentences: 12))
        session.enqueueActCard(try Self.card("qB", "tB", sentences: 12))
        let panel = HostedPanel(Self.popover(session), height: 640)
        defer { panel.close() }
        panel.settle()
        func inner() throws -> NSClipView {
            let field = try #require(panel.hosting.firstDescendant(of: ActFieldScrollView.self))
            return try #require(field.enclosingScrollView?.contentView, "the card's own scroll view")
        }
        let anchor = try #require(panel.anchor)
        anchor.standInOnScreen()
        anchor.check()
        panel.settle(50)
        #expect(session.actConversation?.sighting.cardID == "qA")
        session.actCardScroller.scroll(.bottom)
        panel.settle()
        let scrolled = try inner().bounds.minY
        #expect(scrolled > 40, "qA scrolled inside itself to its end: \(scrolled)")

        switch how {
        case "withdrawn": session.actHoldWithdrawn(requestID: "qA")
        case "expired": session.actCallEnded(id: "tA", .notSent(.expired))
        default: session.actCallEnded(id: "tA", .notSent(.declined))
        }
        panel.settle()
        #expect(session.actConversation?.head?.id == "qB")
        let opened = try inner().bounds.minY
        #expect(abs(opened) < 1, "qB opened \(opened) pt down inside itself, its first lines out of view")

        let anchorNow = try #require(panel.anchor)
        anchorNow.standInOnScreen()
        anchorNow.check()
        panel.settle(50)
        #expect(session.actConversation?.sighting.cardID == "qB")
        #expect(session.actConversation?.sighting.since != nil, "qB is seen afresh")
    }

    // MARK: - In a scroll view

    /// A card in a scroll view is seen only while all of it shows: scrolled
    /// wholly away, half away or a little away it is not; scrolled back it is,
    /// and the anchor sees each scroll itself (say-1: the shipped anchor said
    /// yes at every offset). Mutations killed: `visibleRect.height`; bounds
    /// changes above not watched (the clip view's scroll); `send` dropping a
    /// change.
    @Test func aCardScrolledAwayIsNotSeen() throws {
        let reports = Reports()
        let view = ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 600)
                Color.gray.frame(width: 200, height: 200)
                    .background(ActCardSightingAnchor(cardID: "q1", panelOnScreen: true) { reports.add($0, $1) })
                Color.clear.frame(height: 600)
            }
        }
        .frame(width: 300, height: 300)
        let panel = HostedPanel(view, height: 300)
        defer { panel.close() }
        panel.settle()
        let anchor = try #require(panel.anchor)
        let scroller = try #require(panel.hosting.firstDescendant(of: NSScrollView.self))
        anchor.standInOnScreen()
        func scroll(to y: CGFloat) {
            scroller.contentView.scroll(to: NSPoint(x: 0, y: y))
            scroller.reflectScrolledClipView(scroller.contentView)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }

        scroll(to: 0)
        #expect(ActCardSightingAnchor.Anchor.sight(of: anchor).visibleHeight == 0)
        #expect(reports.last?.onScreen != true, "wholly scrolled away: \(reports.said)")
        scroll(to: 450)
        #expect(abs(ActCardSightingAnchor.Anchor.sight(of: anchor).visibleHeight - 150) < 1)
        #expect(reports.last?.onScreen != true, "half away: \(reports.said)")
        scroll(to: 600)
        #expect(reports.last?.id == "q1" && reports.last?.onScreen == true, "wholly in: \(reports.said)")
        scroll(to: 700)
        #expect(reports.last?.onScreen == false, "a little away: \(reports.said)")
        scroll(to: 1100)
        #expect(reports.last?.onScreen == false, "\(reports.said)")
        scroll(to: 550)
        #expect(reports.last?.onScreen == true, "back in: \(reports.said)")
        #expect(ActCardSightingAnchor.Anchor.sight(of: anchor).viewportHeight == 300)
    }

    /// A card taller than its scroll view is seen when it fills the whole
    /// viewport, and not while any of the viewport shows something else.
    /// Mutation killed: no viewport (a tall card never seen).
    @Test func aCardTallerThanItsViewIsSeenWhenItFillsIt() throws {
        let reports = Reports()
        let view = ScrollView {
            VStack(spacing: 0) {
                Color.clear.frame(height: 400)
                Color.gray.frame(width: 200, height: 900)
                    .background(ActCardSightingAnchor(cardID: "q1", panelOnScreen: true) { reports.add($0, $1) })
                Color.clear.frame(height: 400)
            }
        }
        .frame(width: 300, height: 300)
        let panel = HostedPanel(view, height: 300)
        defer { panel.close() }
        panel.settle()
        let anchor = try #require(panel.anchor)
        let scroller = try #require(panel.hosting.firstDescendant(of: NSScrollView.self))
        anchor.standInOnScreen()
        func scroll(to y: CGFloat) {
            scroller.contentView.scroll(to: NSPoint(x: 0, y: y))
            scroller.reflectScrolledClipView(scroller.contentView)
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        scroll(to: 0)
        scroll(to: 150)
        #expect(reports.last?.onScreen != true, "half the view shows the card: \(reports.said)")
        scroll(to: 700)
        #expect(reports.last?.onScreen == true, "the card fills the view: \(reports.said)")
        scroll(to: 1100)
        #expect(reports.last?.onScreen == false, "\(reports.said)")
    }

    /// A panel that is not on screen (`glintOnScreen`) sees nothing, wherever
    /// the card is. Mutation killed: `panelOnScreen` not asked.
    @Test func aHiddenPanelSeesNothing() throws {
        let reports = Reports()
        let view = Color.gray.frame(width: 200, height: 100)
            .background(ActCardSightingAnchor(cardID: "q1", panelOnScreen: false) { reports.add($0, $1) })
        let panel = HostedPanel(view, height: 300)
        defer { panel.close() }
        panel.settle()
        let anchor = try #require(panel.anchor)
        anchor.standInOnScreen()
        anchor.check()
        panel.settle(50)
        #expect(ActCardSightingAnchor.Anchor.sight(of: anchor).visibleHeight >= 99)
        #expect(reports.said.isEmpty, "\(reports.said)")
    }

    // MARK: - The geometry, on plain views

    /// `sight(of:)` cuts a view to every view it is drawn in, clipping or not:
    /// half outside a parent that does not clip is half shown; outside it, in
    /// the window, nothing; in no window, nothing; in a scroll view, what the
    /// viewport shows, and the viewport's height. Mutations killed: only
    /// clipping views cut (`visibleRect`'s rule); the viewport not reported;
    /// a view in no window measured anyway.
    @Test func theSightCutsToEveryViewItIsDrawnIn() throws {
        let window = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 400, height: 400), styleMask: [.borderless],
                              backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        defer { window.contentView = nil }
        let content = NSView(frame: CGRect(x: 0, y: 0, width: 400, height: 400))
        window.contentView = content
        let parent = NSView(frame: CGRect(x: 50, y: 50, width: 300, height: 200))
        #expect(!parent.clipsToBounds, "the macOS 14 default this is about")
        content.addSubview(parent)
        let card = NSView(frame: CGRect(x: 0, y: 150, width: 100, height: 100))
        parent.addSubview(card)
        #expect(abs(ActCardSightingAnchor.Anchor.sight(of: card).visibleHeight - 50) < 0.5, "half in its parent")
        #expect(card.visibleRect.height > 100, "what the shipped anchor read: not cut to the card")
        card.frame.origin.y = 220
        #expect(ActCardSightingAnchor.Anchor.sight(of: card).visibleHeight == 0, "outside its parent, in the window")
        card.frame.origin.y = 20
        #expect(ActCardSightingAnchor.Anchor.sight(of: card).visibleHeight == 100)
        #expect(ActCardSightingAnchor.Anchor.sight(of: card).viewportHeight == nil)
        let loose = NSView(frame: CGRect(x: 0, y: 0, width: 100, height: 100))
        #expect(ActCardSightingAnchor.Anchor.sight(of: loose).visibleHeight == 0, "in no window")

        let scroller = NSScrollView(frame: CGRect(x: 0, y: 0, width: 200, height: 150))
        let document = NSView(frame: CGRect(x: 0, y: 0, width: 200, height: 1000))
        scroller.documentView = document
        content.addSubview(scroller)
        let inside = NSView(frame: CGRect(x: 0, y: 400, width: 200, height: 100))
        document.addSubview(inside)
        scroller.contentView.scroll(to: NSPoint(x: 0, y: 450))
        let sight = ActCardSightingAnchor.Anchor.sight(of: inside)
        #expect(abs(sight.visibleHeight - 50) < 0.5, "\(sight)")
        #expect(sight.viewportHeight == 150)
    }

    // MARK: - Who says a card was seen

    /// Only the card's own view says it was seen: `ActCardView` hangs the
    /// anchor behind every typed card that is not folded, fed the panel's
    /// `glintOnScreen` — and, since lane P1's F1, only while no list covers
    /// the conversation (`mayBeSeen`; `CoveringListTests` holds what it
    /// does) — and its report is the one call of `actCardSeen`; App never
    /// writes a sighting, and no source stands in for the window's gate.
    /// Read from the source, comment lines skipped. Mutations killed: the
    /// anchor dropped (`if false`); App writing `actCardSeen` itself.
    @Test func onlyTheCardsOwnViewSaysItWasSeen() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/GlintUI")
        let app = sources.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("App")
        let view = codeLines(of: try String(contentsOf: sources.appendingPathComponent("Views/ActCardView.swift"),
                                            encoding: .utf8))
        let typed = try #require(view.firstIndex { $0.contains("if card.style == .typed {") })
        let otherwise = try #require(view[typed...].firstIndex { $0.contains("} else {") })
        let branch = Array(view[typed ..< otherwise])
        let unfolded = try #require(branch.firstIndex { $0.trimmingCharacters(in: .whitespaces) == "if !card.isFolded {" })
        #expect(branch.count > unfolded + 3)
        #expect(branch[unfolded + 1].contains("ActCardSightingAnchor(cardID: card.id, panelOnScreen: mayBeSeen,"),
                "\(branch)")
        #expect(branch[unfolded + 2].contains("plannedViewport: plannedViewport) { [model] id, onScreen in"),
                "\(branch)")
        let mayBeSeen = "private var mayBeSeen: Bool { panelOnScreen && !model.listCoversConversation }"
        #expect(view.contains { $0.contains(mayBeSeen) }, "fed the panel and the list over the conversation")
        #expect(view.contains { $0.contains("@Environment(\\.glintConversationViewport) private var plannedViewport") })
        #expect(branch[unfolded + 3].contains("model.actCardSeen(id, onScreen: onScreen)"), "\(branch)")
        #expect(view.contains { $0.contains("@Environment(\\.glintOnScreen) private var panelOnScreen") })

        var anchors: [String] = []
        var seen: [String] = []
        var gates: [String] = []
        for (root, label) in [(sources, "GlintUI"), (app, "App")] {
            guard let walker = FileManager.default.enumerator(at: root, includingPropertiesForKeys: nil) else {
                Issue.record("\(label)'s sources were not read")
                continue
            }
            for case let url as URL in walker where url.pathExtension == "swift" {
                let lines = codeLines(of: try String(contentsOf: url, encoding: .utf8))
                let name = "\(label)/\(url.lastPathComponent)"
                anchors += lines.filter { $0.contains("ActCardSightingAnchor(") }.map { "\(name): \($0)" }
                seen += lines.filter { $0.contains("actCardSeen(") || $0.contains("sawCard(")
                    || $0.contains("sighting.record(") }.map { "\(name): \($0)" }
                gates += lines.filter { $0.contains("windowShows =") || $0.contains(".displays =") }
                    .map { "\(name): \($0)" }
            }
        }
        #expect(anchors.count == 1 && anchors.allSatisfy { $0.hasPrefix("GlintUI/ActCardView.swift") }, "\(anchors)")
        // The call in ActCardView, `actCardSeen`'s declaration calling
        // `sawCard`, and `sawCard`'s calling `record` — nothing else, and
        // nothing in App.
        let expected = [
            "GlintUI/ActCardView.swift", "GlintUI/SessionModel+Act.swift", "GlintUI/SessionModel+Act.swift",
            "GlintUI/ActConversationModel.swift", "GlintUI/ActConversationModel.swift",
        ]
        #expect(seen.map { String($0.prefix { $0 != ":" }) }.sorted() == expected.sorted(), "\(seen)")
        #expect(gates.isEmpty, "only the tests stand in for the window: \(gates)")
    }
}
