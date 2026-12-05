//  CardBTests.swift — M10a lane C: card B, its fold, the white Approve and
//  the working line (DESIGN decisions 330–334; THREAT-MODEL T24, T37).
//
//  What these hold, beside the act suites that already hold the card's
//  order and its keys:
//
//    · ⌘⏎ ON SCREEN (`ActCardSighting`) — nothing commits until the card's
//      own view has seen it on screen for the reading time, and leaving the
//      screen starts the reading again. A safety rule: each assertion below
//      was mutation-tested (the kills are in the lane's report).
//    · THE FOLD — only a decided card folds; a Ready one is the preview and
//      is drawn whole; a fold opened lists every fixed fact and every field.
//    · APPROVE — the one white button, its shimmer a left-to-right sweep that
//      stops under Reduce Motion, while disabled and while hidden.
//    · THE WORKING LINE — its reach sentence is What's sent's, from the same
//      value (T37).
//    · EVERY LINE IS DRAWN AS COUNTED, at card B's width, every word of a
//      long fixed value included (the M8 review's CARD-3, kept).

import AppKit
import Foundation
@testable import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

@MainActor
@Suite("M10a: card B, its fold and the on-screen rule")
struct CardBTests {
    static let clock = ContinuousClock()

    static func card(_ id: String = "q1", _ toolUseID: String = "t1") throws -> ActCardModel {
        try ActConversationModelTests.card(id, toolUseID)
    }

    /// `ActRules.keyMayCommit`'s own comparison (GlintEngines, which this
    /// package cannot see): a key-down strictly after `readyAt`, and never with
    /// none. App hands it `commitFrom`'s answer (`ActWiringGrepTests`).
    static func keyMayCommit(downAt: ContinuousClock.Instant, readyAt: ContinuousClock.Instant?) -> Bool {
        guard let readyAt else { return false }
        return downAt > readyAt
    }

    // MARK: - ⌘⏎ on screen (T24)

    /// A card the view has not seen on screen commits nothing, whatever the
    /// queue's stamp says; nor does one with no stamp. Mutations killed:
    /// `commitFrom` returning `drawnAt` when the sighting is empty; returning
    /// the reading time's end without the stamp.
    @Test func nothingCommitsBeforeTheCardIsSeenOnScreen() {
        let drawn = Self.clock.now
        let empty = ActCardSighting()
        #expect(ActCardSighting.commitFrom(drawnAt: drawn, sighting: empty, card: "q1") == nil)
        #expect(ActCardSighting.commitFrom(drawnAt: drawn, sighting: nil, card: "q1") == nil)
        var seen = ActCardSighting()
        seen.record(card: "q1", onScreen: true, at: drawn)
        #expect(ActCardSighting.commitFrom(drawnAt: nil, sighting: seen, card: "q1") == nil)
        #expect(!Self.keyMayCommit(downAt: drawn + .seconds(60),
                                   readyAt: ActCardSighting.commitFrom(drawnAt: drawn, sighting: empty, card: "q1")))
    }

    /// A key within the reading time is dropped; one after it counts; and the
    /// later of the stamp and the reading time decides. Mutations killed:
    /// `readingTime` 0; `max` → `min`; `>` → `>=` would let a key on the very
    /// instant through (held by `keyMayCommit`'s own test in GlintEngines).
    @Test func aKeyWithinTheReadingTimeIsDropped() {
        let seenAt = Self.clock.now
        var sighting = ActCardSighting()
        sighting.record(card: "q1", onScreen: true, at: seenAt)
        let readyAt = ActCardSighting.commitFrom(drawnAt: seenAt, sighting: sighting, card: "q1")
        #expect(readyAt == seenAt + ActCardSighting.readingTime)
        #expect(ActCardSighting.readingTime >= .milliseconds(400), "long enough that a ⌘⏎ on its way lands on nothing")
        #expect(!Self.keyMayCommit(downAt: seenAt + .milliseconds(100), readyAt: readyAt))
        #expect(!Self.keyMayCommit(downAt: seenAt + ActCardSighting.readingTime, readyAt: readyAt))
        #expect(Self.keyMayCommit(downAt: seenAt + ActCardSighting.readingTime + .milliseconds(1), readyAt: readyAt))
        // A stamp later than the reading time's end is the one that counts.
        let lateStamp = seenAt + .seconds(2)
        #expect(ActCardSighting.commitFrom(drawnAt: lateStamp, sighting: sighting, card: "q1") == lateStamp)
    }

    /// Leaving the screen — scrolled away, the panel ordered out — clears the
    /// sighting: nothing commits while it is away, and coming back starts the
    /// whole reading time again. Mutations killed: `record(onScreen: false)`
    /// leaving `since`; a return keeping the first `since`.
    @Test func leavingTheScreenStartsTheReadingAgain() {
        let first = Self.clock.now
        var sighting = ActCardSighting()
        sighting.record(card: "q1", onScreen: true, at: first)
        let left = sighting.record(card: "q1", onScreen: false, at: first + .seconds(5))
        #expect(left)
        #expect(sighting.readableFrom(card: "q1") == nil)
        #expect(ActCardSighting.commitFrom(drawnAt: first, sighting: sighting, card: "q1") == nil)
        let back = first + .seconds(6)
        sighting.record(card: "q1", onScreen: true, at: back)
        #expect(sighting.readableFrom(card: "q1") == back + ActCardSighting.readingTime)
        // Seen again while already on screen: the reading time is not reset.
        let again = sighting.record(card: "q1", onScreen: true, at: back + .seconds(1))
        #expect(!again)
        #expect(sighting.readableFrom(card: "q1") == back + ActCardSighting.readingTime)
    }

    /// A sighting is of one card: another card's reading time is its own, a
    /// stale card's report of leaving changes nothing, and one card's sighting
    /// never answers for another — in `commitFrom` too, the one App asks: the
    /// head changes before the anchor's word arrives, and in that gap the old
    /// card's sighting must not let a key on the new one through (the M10a
    /// review's gate-3, O1). Mutations killed: `readableFrom` ignoring the id;
    /// `record(onScreen: false)` clearing another card's; `commitFrom` reading
    /// `sighting.since` without the id.
    @Test func aSightingIsOfOneCard() {
        let start = Self.clock.now
        var sighting = ActCardSighting()
        sighting.record(card: "q1", onScreen: true, at: start)
        #expect(sighting.readableFrom(card: "q2") == nil)
        #expect(ActCardSighting.commitFrom(drawnAt: start, sighting: sighting, card: "q2") == nil,
                "q1's sighting never lets a key on q2 through")
        #expect(ActCardSighting.commitFrom(drawnAt: start, sighting: sighting, card: "q1")
            == start + ActCardSighting.readingTime)
        sighting.record(card: "q2", onScreen: true, at: start + .seconds(3))
        #expect(sighting.readableFrom(card: "q2") == start + .seconds(3) + ActCardSighting.readingTime)
        #expect(sighting.readableFrom(card: "q1") == nil, "q1's sighting does not answer for q2's")
        let staleLeft = sighting.record(card: "q1", onScreen: false, at: start + .seconds(4))
        #expect(!staleLeft)
        #expect(sighting.readableFrom(card: "q2") != nil)
    }

    /// On screen means the panel is, and as much of the card as can be shows:
    /// all of it, or a whole viewport of a card taller than it. Mutations
    /// killed: dropping `windowOnScreen`; `min` → `max` for a tall card;
    /// any visible point counting as seen.
    @Test func onScreenIsTheWholeCardOrTheWholeView() {
        #expect(ActCardSighting.isOnScreen(visibleHeight: 200, cardHeight: 200, viewportHeight: nil, windowOnScreen: true))
        #expect(!ActCardSighting.isOnScreen(visibleHeight: 200, cardHeight: 200, viewportHeight: nil,
                                            windowOnScreen: false))
        #expect(!ActCardSighting.isOnScreen(visibleHeight: 120, cardHeight: 200, viewportHeight: 400,
                                            windowOnScreen: true), "a card partly scrolled away")
        #expect(!ActCardSighting.isOnScreen(visibleHeight: 1, cardHeight: 200, viewportHeight: 400, windowOnScreen: true))
        #expect(ActCardSighting.isOnScreen(visibleHeight: 199, cardHeight: 200, viewportHeight: 400,
                                           windowOnScreen: true), "a scroll view's rounding")
        #expect(ActCardSighting.isOnScreen(visibleHeight: 300, cardHeight: 900, viewportHeight: 300,
                                           windowOnScreen: true), "a tall card filling its view")
        #expect(!ActCardSighting.isOnScreen(visibleHeight: 250, cardHeight: 900, viewportHeight: 300,
                                            windowOnScreen: true))
        #expect(!ActCardSighting.isOnScreen(visibleHeight: 0, cardHeight: 0, viewportHeight: nil, windowOnScreen: true))
    }

    /// A view counts at the height the layout gives it: a conversation a
    /// panel still growing squeezes to a sliver is not a whole view, however
    /// much taller the card is — the whole card must show, or the whole of
    /// the view as planned — and a card taller than its planned view still
    /// counts by filling it. With no plan (a scroll view outside the
    /// popover's conversation) the view is what it measures. Mutation killed:
    /// the plan ignored (`max` dropped), which counted lane P1's 20 pt strip
    /// of conversation as a whole view of a 164 pt card.
    @Test func aSqueezedViewIsNotAWholeView() {
        #expect(!ActCardSighting.isOnScreen(visibleHeight: 20, cardHeight: 164, viewportHeight: 20,
                                            plannedViewportHeight: 262, windowOnScreen: true),
                "a sliver of a panel still growing")
        #expect(!ActCardSighting.isOnScreen(visibleHeight: 110, cardHeight: 164, viewportHeight: 110,
                                            plannedViewportHeight: 262, windowOnScreen: true))
        #expect(ActCardSighting.isOnScreen(visibleHeight: 164, cardHeight: 164, viewportHeight: 210,
                                           plannedViewportHeight: 262, windowOnScreen: true), "grown, it shows whole")
        #expect(ActCardSighting.isOnScreen(visibleHeight: 300, cardHeight: 900, viewportHeight: 300,
                                           plannedViewportHeight: 300, windowOnScreen: true),
                "taller than its planned view, it fills it")
        #expect(!ActCardSighting.isOnScreen(visibleHeight: 200, cardHeight: 900, viewportHeight: 200,
                                            plannedViewportHeight: 300, windowOnScreen: true),
                "taller than its planned view, squeezed below it")
        #expect(ActCardSighting.isOnScreen(visibleHeight: 20, cardHeight: 164, viewportHeight: 20,
                                           windowOnScreen: true), "no plan: the view as it measures")
        #expect(!ActCardSighting.isOnScreen(visibleHeight: 300, cardHeight: 900, viewportHeight: nil,
                                            plannedViewportHeight: 300, windowOnScreen: true),
                "a plan makes no view where there is none")
    }

    /// Only the head is drawn, so only the head can be seen: a report of
    /// another card coming on screen is dropped. Through the session too,
    /// which writes only a change. Mutation killed: `sawCard` without the
    /// head check.
    @Test func onlyTheHeadIsSeen() throws {
        var model = ActConversationModel(connections: ["Linear"])
        model.connected()
        model.enqueue(try Self.card("q1", "t1"))
        model.enqueue(try Self.card("q2", "t2"))
        let now = Self.clock.now
        let notHead = model.sawCard("q2", onScreen: true, at: now)
        #expect(!notHead)
        #expect(model.sighting.readableFrom(card: "q2") == nil)
        let head = model.sawCard("q1", onScreen: true, at: now)
        #expect(head)
        #expect(model.sighting.readableFrom(card: "q1") == now + ActCardSighting.readingTime)

        let session = SessionModel()
        session.beginActConversation(sentPrompt: "add this to linear", connections: ["claude.ai Linear"])
        session.actConnected()
        session.enqueueActCard(try Self.card("q1", "t1"))
        session.actCardSeen("q9", onScreen: true)
        #expect(session.actConversation?.sighting.cardID == nil)
        session.actCardSeen("q1", onScreen: true)
        #expect(session.actConversation?.sighting.cardID == "q1")
        #expect(session.actConversation?.sighting.since != nil)
        session.actCardSeen("q1", onScreen: false)
        #expect(session.actConversation?.sighting.since == nil)
    }

    /// The head changes before any view has seen the new one: q1 seen and
    /// then cancelled, q2 is the head while the conversation's sighting is
    /// still q1's — and nothing on q2 commits until q2 itself is seen, for
    /// its own reading time (the M10a review's gate-3, through the session).
    /// Mutation killed: `commitFrom` reading `sighting.since` without the id.
    @Test func aNewHeadIsNotAnsweredForByTheOldOnesSighting() throws {
        let session = SessionModel()
        session.beginActConversation(sentPrompt: "add this to linear", connections: ["claude.ai Linear"])
        session.actConnected()
        session.enqueueActCard(try Self.card("q1", "t1"))
        session.enqueueActCard(try Self.card("q2", "t2"))
        session.actCardSeen("q1", onScreen: true)
        let seenQ1 = try #require(session.actConversation?.sighting.since)
        session.actCallEnded(id: "t1", .notSent(.declined))
        #expect(session.actConversation?.head?.id == "q2")
        #expect(session.actConversation?.sighting.cardID == "q1", "no view has said anything of q2 yet")
        let drawn = Self.clock.now
        let readyAt = ActCardSighting.commitFrom(drawnAt: drawn, sighting: session.actConversation?.sighting,
                                                 card: "q2")
        #expect(readyAt == nil)
        #expect(!Self.keyMayCommit(downAt: seenQ1 + .seconds(5), readyAt: readyAt))
        session.actCardSeen("q2", onScreen: true)
        let seenQ2 = try #require(session.actConversation?.sighting.since)
        #expect(ActCardSighting.commitFrom(drawnAt: drawn, sighting: session.actConversation?.sighting, card: "q2")
            == max(drawn, seenQ2 + ActCardSighting.readingTime))
    }

    // MARK: - The fold

    /// A Ready card is the preview, drawn whole; approved it folds, with no
    /// editor and no button left for the keyboard; one a change replaced is
    /// dimmed, never folded. Mutation killed: `isFolded` true while Ready.
    @Test func onlyADecidedCardFolds() throws {
        var card = try Self.card()
        #expect(card.status == .ready && !card.isFolded)
        #expect(!card.editableFieldIndices.isEmpty)
        #expect(card.pinnedLines.contains { if case .buttons = $0 { true } else { false } })
        card.apply(.committed(auto: false))
        #expect(card.isFolded)
        #expect(card.editableFieldIndices.isEmpty)
        #expect(!card.lines.contains { if case .buttons = $0 { true } else { false } })
        #expect(!card.lines.contains { if case .field = $0 { true } else { false } })
        var dimmed = try Self.card()
        dimmed.isSuperseded = true
        #expect(!dimmed.isFolded)

        let session = SessionModel()
        session.beginActConversation(sentPrompt: "add this to linear", connections: ["claude.ai Linear"])
        session.enqueueActCard(try Self.card())
        #expect(session.actCardButtons == [.cancel, .alwaysAllow, .approve])
        session.actCardCommitted(id: "q1")
        #expect(session.actCardButtons.isEmpty)
    }

    /// A fold opened lists what the card held — the question, where it went,
    /// every fixed fact and every field, whole — and "may have happened" is
    /// the fold's own line, never folded away.
    @Test func aFoldListsEveryFactAndKeepsAnAlertOnItsLine() throws {
        var model = ActConversationModel(connections: ["Linear"])
        model.connected()
        model.enqueue(try Self.card())
        model.committed(id: "q1")
        model.callEnded(id: "t1", .mayHaveHappened)
        let closed = try #require(ActConversationModelTests.fold(model.stepLines.first))
        #expect(closed.kind == .alert)
        #expect(closed.text == Copy.Act.Conversation.mayHaveHappened("Linear"))
        #expect(!closed.isOpen)
        #expect(closed.details == ["Create a Linear issue?", "Linear · ENG · as you", "team: ENG", "title: A title"])
        model.toggleFold("t1")
        #expect(ActConversationModelTests.fold(model.stepLines.first)?.isOpen == true)
        #expect(PopoverLayout.actStepLineHeight(model.stepLines[0])
            > PopoverLayout.actStepLineHeight(.fold(closed)), "open, its details are drawn")
        model.toggleFold("t1")
        #expect(ActConversationModelTests.fold(model.stepLines.first)?.isOpen == false)
    }

    /// The head's fold opens while it is being sent, and stays open when its
    /// call's end makes it a step.
    @Test func theHeadsFoldKeepsItsOpenStateAsAStep() throws {
        var model = ActConversationModel(connections: ["Linear"])
        model.connected()
        model.enqueue(try Self.card())
        model.committed(id: "q1")
        model.toggleFold("t1")
        #expect(model.head?.foldOpen == true)
        guard case let .fold(fold)? = model.head?.pinnedLines.first else {
            Issue.record("\(String(describing: model.head?.pinnedLines))")
            return
        }
        #expect(fold.isOpen && fold.kind == .sending)
        model.callEnded(id: "t1", .sent(reply: "Created ENG-1", tooLongToShow: false))
        #expect(ActConversationModelTests.fold(model.stepLines.first)?.isOpen == true)
        #expect(model.stepLines.last == .reply("Created ENG-1"))
    }

    // MARK: - Approve

    /// The light sweeps left to right after its delay, once a period, and
    /// rests between sweeps.
    @Test func theShimmerSweepsLeftToRight() {
        let spot = Tokens.Motion.Spotlight.self
        #expect(ApproveShimmer.centre(elapsed: 0) == nil)
        #expect(ApproveShimmer.centre(elapsed: spot.approveShimmerDelay - 0.01) == nil)
        let sweep = spot.approveShimmerPeriod * spot.approveShimmerSweepFraction
        var last = -Double.infinity
        for step in 0 ..< 20 {
            let elapsed = spot.approveShimmerDelay + sweep * Double(step) / 20
            let centre = try? #require(ApproveShimmer.centre(elapsed: elapsed))
            if let centre {
                #expect(centre >= last, "left to right")
                last = centre
            }
        }
        #expect(last > 1, "it crosses the whole word")
        #expect(ApproveShimmer.centre(elapsed: spot.approveShimmerDelay + sweep + 0.1) == nil, "rests between sweeps")
        #expect(ApproveShimmer.centre(elapsed: spot.approveShimmerDelay + spot.approveShimmerPeriod + 0.01) != nil)
        for stop in ApproveShimmer.bandStops(centre: 0.5) { #expect((0 ... 1).contains(stop.location)) }
    }

    /// Under Reduce Motion the light does not move — a still sheen — and it
    /// is still on a button that takes no press and in a hidden panel (D4).
    @Test func theShimmerStopsUnderReduceMotionWhileDisabledAndWhileHidden() {
        #expect(ApproveShimmer.isMoving(reduceMotion: false, isEnabled: true, onScreen: true))
        #expect(!ApproveShimmer.isMoving(reduceMotion: true, isEnabled: true, onScreen: true))
        #expect(!ApproveShimmer.isMoving(reduceMotion: false, isEnabled: false, onScreen: true))
        #expect(!ApproveShimmer.isMoving(reduceMotion: false, isEnabled: true, onScreen: false))
        #expect(Tokens.Motion.Loop.approveShimmer.stillSubstitute == .sheen)
    }

    /// Approve's word stays readable on its white, the still sheen included:
    /// every colour of it at 4.5:1 or more.
    @Test func theStillSheenKeepsTheWordReadable() {
        for ink in [ApproveShimmer.ink, ApproveShimmer.stillCentre, ApproveShimmer.keyInk] {
            #expect(GlassRGBA.contrast(ink, ApproveShimmer.fill) >= 4.5, "\(ink)")
        }
    }

    /// **Approve is the one white button**: the white fill is drawn by
    /// Approve's style alone, and Approve is drawn in one place, the card's
    /// buttons. Read from the source, comment lines skipped.
    @Test func approveIsTheOneWhiteButton() throws {
        let views = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/GlintUI")
        var fills: [String] = []
        var approves: [String] = []
        guard let walker = FileManager.default.enumerator(at: views, includingPropertiesForKeys: nil) else {
            Issue.record("GlintUI's sources were not read")
            return
        }
        for case let url as URL in walker where url.pathExtension == "swift" {
            let lines = codeLines(of: try String(contentsOf: url, encoding: .utf8))
            fills += lines.filter { $0.range(of: #"ApproveShimmer\.fill(Hover|Pressed)?\b"#, options: .regularExpression) != nil }
                .map { "\(url.lastPathComponent): \($0)" }
            approves += lines.filter { $0.contains("ApproveButton(title:") }.map { "\(url.lastPathComponent): \($0)" }
        }
        #expect(!fills.isEmpty && fills.allSatisfy { $0.hasPrefix("CardBViews.swift") }, "\(fills)")
        // …and in CardBViews.swift, only inside Approve's own style.
        let card = codeLines(of: try String(contentsOf: views.appendingPathComponent("Views/CardBViews.swift"),
                                            encoding: .utf8))
        let style = try #require(card.firstIndex { $0.contains("struct ApproveButtonStyle") })
        let next = card[(style + 1)...].firstIndex { $0.hasPrefix("struct ") } ?? card.endIndex
        let inside = card[style ..< next].filter { $0.contains("ApproveShimmer.fill") }.count
        #expect(inside == fills.count, "a white fill outside Approve's style: \(fills)")
        #expect(approves.count == 1 && approves.allSatisfy { $0.hasPrefix("ActCardView.swift") }, "\(approves)")
    }

    // MARK: - Monochrome

    /// A warning is its ⚠︎ and its weight: every warning glyph of the popover
    /// is `WarningMark`'s, measured at the weight it is drawn at.
    @Test func aWarningIsItsGlyphAndWeight() {
        #expect(PopoverLayout.defaultErrorSymbol == WarningMark.symbol)
        #expect(PopoverLayout.actWarningSymbol == WarningMark.symbol)
        #expect(PopoverLayout.memoryWarningSymbol == WarningMark.symbol)
        #expect(ErrorPresentation(sentence: "x", actionTitle: "y", action: .close).symbolName == WarningMark.symbol)
        #expect(WarningMark.weight(for: WarningMark.symbol) == .semibold)
        #expect(WarningMark.weight(for: "info.circle") == .regular)
        #expect(PopoverLayout.actFoldSymbol(.alert) == WarningMark.symbol)
    }

    // MARK: - The working line (T37)

    /// The working line's reach sentence is What's sent's own, from the same
    /// disclosure — the lists the process runs with — and it is there while
    /// Claude works and while a card waits, and gone once the turn is over.
    @Test func theWorkingLineCarriesWhatsSentsReach() throws {
        let session = SessionModel()
        session.beginActConversation(sentPrompt: "add this to linear", connections: ["claude.ai Linear"])
        let reach = ActConversationReach(looksUpUnasked: true, webLookups: .ask, changesUnasked: true)
        session.actConversationReach(reach)
        let expected = Copy.Context.canUse(connections: "Linear", reach: reach)
        #expect(session.actWorkingLine?.reach == expected)
        #expect(session.actWorkingLine?.isLive == true)
        session.actConnected()
        session.enqueueActCard(try Self.card())
        #expect(session.actWorkingLine?.text == Copy.Cards.waitingForYou)
        #expect(session.actWorkingLine?.isLive == false, "nothing works while the card waits")
        #expect(session.actWorkingLine?.reach == expected)
        session.actCallEnded(id: "t1", .notSent(.declined))
        session.actTurnEnded(note: nil)
        #expect(session.actWorkingLine == nil)
    }

    /// Approved, the card is no longer waiting for the user: while it is
    /// being sent the working line says what its fold says, `Sending to
    /// Linear…`, live — never `Waiting for your OK` over a write in flight —
    /// and once its call ends the line is Claude's again (the M10a review's
    /// say-2 / gate-5). With no card up the line is the live activity
    /// (`showsActivity`, which `make` now asks). Mutations killed: `make`
    /// saying `waitingForYou` for any head; the sending line still.
    @Test func theWorkingLineSaysAnApprovedCardIsBeingSent() throws {
        let session = SessionModel()
        session.beginActConversation(sentPrompt: "add this to linear", connections: ["claude.ai Linear"])
        let reach = ActConversationReach(looksUpUnasked: true, webLookups: .ask, changesUnasked: false)
        session.actConversationReach(reach)
        let expected = Copy.Context.canUse(connections: "Linear", reach: reach)
        session.actConnected()
        #expect(session.actConversation?.showsActivity == true)
        #expect(session.actWorkingLine == ActWorkingLine(text: Copy.Act.Conversation.working, isLive: true,
                                                         reach: expected))
        session.enqueueActCard(try Self.card())
        #expect(session.actConversation?.showsActivity == false, "the card is the thing on screen")
        #expect(session.actWorkingLine == ActWorkingLine(text: Copy.Cards.waitingForYou, isLive: false,
                                                         reach: expected))

        session.actCardCommitted(id: "q1")
        let head = try #require(session.actConversation?.head)
        #expect(head.status == .sending && head.isFolded)
        guard case let .fold(fold)? = head.pinnedLines.first else {
            Issue.record("\(head.pinnedLines)")
            return
        }
        let line = try #require(session.actWorkingLine)
        #expect(line.text != Copy.Cards.waitingForYou, "nothing waits for the user once they approved")
        #expect(line.text == Copy.Act.Conversation.sending("Linear"))
        #expect(line.text == fold.text, "the line says what the fold says")
        #expect(line.isLive, "the vendor is answering")
        #expect(line.reach == expected)

        session.actCallEnded(id: "t1", .sent(reply: "Created ENG-1", tooLongToShow: false))
        #expect(session.actWorkingLine == ActWorkingLine(text: Copy.Act.Conversation.working, isLive: true,
                                                         reach: expected))
        session.actTurnEnded(note: nil)
        #expect(session.actConversation?.showsActivity == false)
        #expect(session.actWorkingLine == nil)
    }

    /// What the shell draws is that line: lane P1 moved the working line into
    /// the latest exchange's body (DESIGN decision 317), and the body draws
    /// the session's `actWorkingLine` — `ActWorkingLine.make`, the line the
    /// test above holds through an approval — and nothing else builds a
    /// working line or its view. Read from the source, comment lines
    /// skipped. Mutations killed: the body drawing another line; a second
    /// place building one.
    @Test func theShellDrawsTheSessionsWorkingLine() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources/GlintUI")
        func lines(_ path: String) throws -> [String] {
            codeLines(of: try String(contentsOf: sources.appendingPathComponent(path), encoding: .utf8))
        }
        let popover = try lines("Views/PopoverView.swift")
        let start = try #require(popover.firstIndex { $0.contains("struct LatestBody: View {") })
        let body = Array(popover[start...])
        let drawn = try #require(body.firstIndex { $0.contains("ActWorkingLineView(") })
        #expect(body[drawn - 1].contains("if let line = model.actWorkingLine {"), "\(body[drawn - 1])")
        #expect(body[drawn].contains("ActWorkingLineView(line: line)"), "\(body[drawn])")
        let session = try lines("Model/SessionModel+Act.swift")
        let getter = try #require(session.firstIndex { $0.contains("public var actWorkingLine: ActWorkingLine? {") })
        let made = "return ActWorkingLine.make(conversation: conversation, disclosure: actDisclosure)"
        #expect(session[getter + 2].contains(made), "\(session[getter + 2])")

        var views: [String] = []
        var built: [String] = []
        guard let walker = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil) else {
            Issue.record("GlintUI's sources were not read")
            return
        }
        for case let url as URL in walker where url.pathExtension == "swift" {
            for line in codeLines(of: try String(contentsOf: url, encoding: .utf8)) {
                if line.contains("ActWorkingLineView(") { views.append(url.lastPathComponent) }
                if line.contains("ActWorkingLine(text:") { built.append(url.lastPathComponent) }
            }
        }
        #expect(views == ["PopoverView.swift"], "\(views)")
        #expect(Set(built) == ["ActWorkingLine.swift"], "\(built)")
    }

    // MARK: - Drawn as counted

    /// Each of card B's new lines, drawn at card B's width, fits the height
    /// the panel counts it at; and a long fixed value is drawn whole in its
    /// chip — every line of it — as a frozen literal is (CARD-3).
    @Test func cardBsLinesAreDrawnAsCounted() {
        let width = PopoverLayout.actRuledWidth
        let long = String(repeating: "A value Claude wrote that the call sends as it is. ", count: 40)
        let fold = ActFold(id: "t1", badge: "L", text: "May have happened — check Linear.", kind: .alert, isOpen: true,
                           details: ["Create a Linear issue?", "team: ENG", "description: " + long])
        let lines: [ActCardLine] = [
            .eyebrow(Copy.Cards.needsYourOK),
            .request(title: "Create a Linear issue?", badge: "L"),
            .request(title: String(repeating: "Create a very long learned tool name ", count: 4), badge: "L"),
            .fixed(name: "team", value: "ENG"),
            .fixed(name: "description", value: long),
            .fold(fold),
            .buttons(approveLive: true, offersAlwaysAllow: true),
        ]
        let session = SessionModel()
        for line in lines {
            let counted = PopoverLayout.actCardLineHeight(line, width: width)
            let rendered = NSHostingView(rootView: ActCardRow(model: session, line: line,
                                                              router: PopoverKeyRouter(model: session), width: width)
                    .frame(width: width)).fittingSize.height
            #expect(rendered <= counted + 1, "\(line): drawn \(rendered), counted \(counted)")
        }
        let needed = PopoverLayout.textLines("description  " + long,
                                             width: PopoverLayout.actChipTextWidth(name: "description", value: long,
                                                                                   width: width),
                                             maxLines: 10_000)
        #expect(needed > 10)
        let chip = NSHostingView(rootView: ActLockedChip(name: "description", value: long, width: width)
            .frame(width: width)).fittingSize.height
        #expect(chip >= CGFloat(needed) * ActCardWholeTests.lineHeight - 1, "every line of the value is drawn")

        // What each view draws, before it is framed at its count: the frame
        // makes the framed height the count whatever is inside it, so the
        // checks above alone cannot fail (the M10a review's gate-4).
        func drawn(_ view: some View) -> CGFloat { NSHostingView(rootView: view).fittingSize.height }
        for (name, value) in [("team", "ENG"), ("description", long)] {
            let words = drawn(ActLockedChip(name: name, value: value, width: width).drawn)
            let lines = PopoverLayout.textLines(name + PopoverLayout.actFrozenGap + value,
                                                width: PopoverLayout.actChipTextWidth(name: name, value: value,
                                                                                      width: width),
                                                maxLines: 10_000)
            let counted = PopoverLayout.actChipHeight(name: name, value: value, width: width)
            #expect(words >= CGFloat(lines) * ActCardWholeTests.lineHeight + 2 * PopoverLayout.actChipPadV - 1,
                    "\(name): \(lines) lines drawn in \(words)")
            #expect(words <= counted + 1, "\(name): drawn \(words), counted \(counted)")
        }
        let foldDrawn = drawn(ActFoldRow(fold: fold, width: width, drawsRule: false, onToggle: {}).drawn)
        let foldCounted = PopoverLayout.actFoldHeight(fold, width: width)
        #expect(abs(foldDrawn - foldCounted) <= 1, "the open fold: drawn \(foldDrawn), counted \(foldCounted)")
        let row = Tokens.Metric.errorRowLineHeight
        let texts = [(fold.text, PopoverLayout.actFoldTextWidth(fold.kind, in: width))]
            + fold.details.map { ($0, PopoverLayout.actFoldDetailWidth(fold.kind, in: width)) }
        for (text, textWidth) in texts {
            let lines = PopoverLayout.textLines(text, width: textWidth, maxLines: 10_000)
            let words = drawn(ActFoldRow.words(text, ink: CardInk.secondary, width: textWidth))
            #expect(words >= CGFloat(lines) * ActCardWholeTests.lineHeight - 1,
                    "\(text.prefix(20))…: \(lines) lines drawn in \(words)")
            #expect(words <= CGFloat(lines) * row + 1, "\(text.prefix(20))…: drawn \(words) in \(lines) rows")
        }
    }

    /// The working line, drawn, fits its count — the reach sentence whole.
    @Test func theWorkingLineIsDrawnAsCounted() {
        let line = ActWorkingLine(text: "Listing teams in Linear…", isLive: false,
                                  reach: Copy.Context.canUse(connections: "Linear and Slack", reach: .defaults))
        let counted = PopoverLayout.actWorkingLineHeight(line)
        let rendered = NSHostingView(rootView: ActWorkingLineView(line: line)
            .frame(width: Tokens.Metric.contentWidth)).fittingSize.height
        #expect(rendered <= counted + 1, "drawn \(rendered), counted \(counted)")
        #expect(counted > Tokens.Metric.statusLineHeight)

        // What it draws before its frame, the reach sentence one line to
        // several: the framed height is the count whatever is inside, so
        // only this can fail (the M10a review's gate-4: the reach was drawn
        // at 13 pt a line and counted at 12).
        let sentence = Copy.Context.canUse(connections: "Linear and Slack", reach: .defaults)
        for repeats in 1 ... 4 {
            let reach = Array(repeating: sentence, count: repeats).joined(separator: " ")
            let line = ActWorkingLine(text: "Sending to Linear…", isLive: repeats.isMultiple(of: 2), reach: reach)
            let counted = PopoverLayout.actWorkingLineHeight(line)
            let whole = NSHostingView(rootView: ActWorkingLineView(line: line).drawn(reduceMotion: true))
                .fittingSize.height
            #expect(abs(whole - counted) <= 1, "\(repeats): drawn \(whole), counted \(counted)")
            let lines = PopoverLayout.textLines(reach, width: Tokens.Metric.contentWidth, maxLines: 10_000,
                                                font: PopoverLayout.captionFont)
            let words = NSHostingView(rootView: ActWorkingLineView.reachWords(reach)).fittingSize.height
            #expect(abs(words - CGFloat(lines) * PopoverLayout.actReachLineHeight) <= 0.5,
                    "\(repeats): \(lines) lines drawn in \(words)")
        }
        let bare = ActWorkingLine(text: "Claude is working…", isLive: true, reach: nil)
        #expect(NSHostingView(rootView: ActWorkingLineView(line: bare).drawn(reduceMotion: true)).fittingSize.height
            <= PopoverLayout.actWorkingLineHeight(bare) + 1)
    }
}
