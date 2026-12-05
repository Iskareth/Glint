//  CoveringListTests.swift — a list opened in the card takes the
//  conversation's place (M10a lane P1; DESIGN decision 317), and the lane P1
//  review's F1, K1 and F2 (DESIGN decisions 317, 310; OWNER-CHECKS 610, 611):
//
//    · A REVIEW CARD UNDER A LIST IS NOT ON SCREEN (T24) — the conversation
//      under the list is drawn at no opacity, which no clip view sees, so the
//      session holds no sighting while the list is up, drops a report of the
//      card coming on screen then, and tells the card's view; ⌘⏎, Approve
//      and Always allow wait for the whole reading time once it has closed.
//    · NOTHING UNDER A LIST IS APPLIED — ⌘⏎ and a ⏎ away from the list's
//      rows are claimed and do nothing; going back to the field closes it.
//    · THE MODEL & EFFORT LIST SAYS WHAT GOES NOW — its first line is read
//      from what the field's ⏎ sends whenever it is drawn.
//    · THE LIST KEEPS THE KEYBOARD (the M10a final review's L1) — an act's
//      event under the list leaves the keyboard on its row, and from beside
//      its rows Tab closes it and no key reaches a stop it hides.
//
//  Safety, privacy and key rules: each assertion was mutation-tested (the
//  kills are in the lane's report).

import AppKit
@testable import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

private let route = TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true)

/// What's sent, as ⌘I opens it over the conversation.
private func whatsSent() -> PanelList {
    PanelList(kind: .whatsSent, title: "Sent with your next message",
              rows: [PanelRow(id: "source", title: "5 words from Mail")])
}

/// A list whose rows pick, so ⏎ on a row has something to do.
private func skills() -> PanelList {
    PanelList(kind: .skills, rows: [PanelRow(id: "a", title: "Plain English")])
}

private func selection(_ text: String) -> Selection {
    Selection(text: text, range: nil, bounds: nil, isEditable: true, pid: 1, bundleID: "x",
              windowTitle: "Re: Q3 budget", boundsSource: .selectionBounds, strategyUsed: .axSelectedText)
}

@Suite("M10a: a list over the conversation")
struct CoveringListTests {
    // MARK: - T24: a Review card under a list

    /// A Ready card the user had read is no longer on screen the moment a
    /// list covers it — before its view has said so — and a report of it
    /// coming on screen while the list is up is dropped. Once the list closes
    /// nothing counts until the view sees the card again, and then the whole
    /// reading time runs. Mutations killed: `actCardSighting` ignoring the
    /// list; `actCardSeen` taking an on-screen report under it.
    @MainActor
    @Test func aCardUnderAListIsNotOnScreen() throws {
        let model = PopoverFixtures.model(for: .actChatCard)
        model.announcementSink = { _, _ in }
        let card = try #require(model.actCard)
        #expect(card.status == .ready)
        let drawn = ContinuousClock.now
        model.actCardSeen(card.id, onScreen: true)
        let readable = try #require(model.actCardSighting?.readableFrom(card: card.id), "the card was not seen")
        #expect(ActCardSighting.commitFrom(drawnAt: drawn, sighting: model.actCardSighting, card: card.id)
            == max(drawn, readable))

        model.openList(whatsSent())
        #expect(model.listCoversConversation)
        // At once: the card's own view says it left only after the next update.
        #expect(model.actCardSighting == nil, "a card under a list is held on screen")
        #expect(ActCardSighting.commitFrom(drawnAt: drawn, sighting: model.actCardSighting, card: card.id) == nil)
        // The view says it left; a late report that it is back is dropped.
        model.actCardSeen(card.id, onScreen: false)
        model.actCardSeen(card.id, onScreen: true)
        #expect(model.actConversation?.sighting.since == nil, "a reading time began under the list")
        #expect(model.actCardSighting == nil)

        model.closeList()
        #expect(!model.listCoversConversation)
        #expect(model.actCardSighting?.readableFrom(card: card.id) == nil, "the card counts before it is seen again")
        let back = ContinuousClock.now
        model.actCardSeen(card.id, onScreen: true)
        let again = try #require(model.actCardSighting?.readableFrom(card: card.id))
        #expect(again >= back + ActCardSighting.readingTime, "the reading time did not start again")
    }

    /// The card's own view is told: with a list over the conversation its
    /// anchor hears the panel is not on screen — so it says the card left —
    /// and with the list closed that it is, so it says the card is back.
    /// Without it, a card whose sighting the list ended would never be seen
    /// again until it scrolled. Mutation killed: the anchor fed
    /// `glintOnScreen` alone.
    @MainActor
    @Test func theCardsViewIsToldTheListCoversIt() throws {
        let model = PopoverFixtures.model(for: .actChatCard)
        model.announcementSink = { _, _ in }
        let hosting = NSHostingView(rootView: AnyView(PopoverView(model: model)))
        let height = PopoverLayout.height(of: PopoverLayout.rows(for: model))
        // In a window, never ordered front: the platform views are built.
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: Tokens.Metric.popoverWidth,
                                                  height: height),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        defer { window.contentView = nil }
        func settle() {
            for _ in 0 ..< 5 {
                hosting.layoutSubtreeIfNeeded()
                RunLoop.main.run(until: Date().addingTimeInterval(0.02))
            }
        }
        func anchors(in view: NSView) -> [ActCardSightingAnchor.Anchor] {
            view.subviews.flatMap { ($0 as? ActCardSightingAnchor.Anchor).map { [$0] } ?? [] + anchors(in: $0) }
        }
        settle()
        #expect(anchors(in: hosting).map(\.panelOnScreen) == [true])
        model.openList(whatsSent())
        settle()
        #expect(anchors(in: hosting).map(\.panelOnScreen) == [false], "the card's view sees no list over it")
        model.closeList()
        settle()
        #expect(anchors(in: hosting).map(\.panelOnScreen) == [true])
    }

    // MARK: - Nothing under a list is applied

    /// ⌘⏎ on a list row means what it means in the state — which, with the
    /// list over the conversation, would Insert an answer that is not drawn
    /// or approve a card that is not; ⏎ in the field would Replace with it.
    /// All are claimed and inert while the list is up; its rows keep their
    /// ⏎, the field its ⇧⏎; with the list closed each is what it was.
    /// Mutation killed: the rule dropped from `KeyMap.action`.
    @MainActor
    @Test func returnUnderAListAppliesNothing() throws {
        let commandReturn = KeyChord(.enterOrReturn, command: true)
        let result = PopoverFixtures.model(for: .result)
        result.insertAvailable = true
        result.focus = .field
        let insert = KeyMap.action(for: commandReturn, in: result.keyContext)
        let replace = KeyMap.action(for: KeyChord(.enterOrReturn), in: result.keyContext)
        #expect(insert == .insert && replace == .primaryAction, "the fixture writes nothing: \(String(describing: insert))")
        result.openList(skills())
        #expect(result.focus == .listRow(0))
        #expect(KeyMap.action(for: commandReturn, in: result.keyContext) == .inert, "⌘⏎ inserted an answer not drawn")
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: result.keyContext) == .pickListRow)
        // A list that leaves the keyboard in the field: ⏎ there writes nothing.
        result.focus = .field
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: result.keyContext) == .inert,
                "⏎ replaced the selection with an answer not drawn")
        #expect(KeyMap.action(for: commandReturn, in: result.keyContext) == .inert)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn, shift: true), in: result.keyContext) == .newline)
        result.closeList()
        result.focus = .field
        #expect(KeyMap.action(for: commandReturn, in: result.keyContext) == insert)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: result.keyContext) == replace)

        let act = PopoverFixtures.model(for: .actChatCard)
        act.announcementSink = { _, _ in }
        #expect(KeyMap.action(for: commandReturn, in: act.keyContext) == .commitAct)
        act.openList(whatsSent())
        #expect(KeyMap.action(for: commandReturn, in: act.keyContext) == .inert, "⌘⏎ approved a card not drawn")
        act.closeList()
        #expect(KeyMap.action(for: commandReturn, in: act.keyContext) == .commitAct)

        // Below the bar a list covers nothing: ⌘⏎ and ⏎ in the field still send.
        let prompt = PopoverFixtures.model(for: .promptAsk)
        prompt.openList(skills())
        prompt.focus = .field
        #expect(KeyMap.action(for: commandReturn, in: prompt.keyContext) == .send)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: prompt.keyContext) == .send)
    }

    /// Back in the field — a click in it, a letter typed — the list over
    /// the conversation closes, in every state of the card, so the field's
    /// keys act on what is drawn; a list below the bar in Prompt covers
    /// nothing and stays. Mutation killed: `focusField` without the close.
    @MainActor
    @Test func theFieldTakesTheConversationBack() {
        let scenarios: [PopoverFixtures.Scenario] = [.result, .errorWithResult, .streaming, .actChatCard]
        for scenario in scenarios {
            let model = PopoverFixtures.model(for: scenario)
            model.announcementSink = { _, _ in }
            model.openList(whatsSent())
            #expect(model.listCoversConversation, "\(scenario.rawValue)")
            #expect(model.focus == .listRow(0), "\(scenario.rawValue)")
            model.focusField()
            #expect(model.list == nil && !model.listCoversConversation, "\(scenario.rawValue): the list stayed up")
            #expect(model.focus == .field, "\(scenario.rawValue)")
        }
        let prompt = PopoverFixtures.model(for: .prompt)
        prompt.openList(whatsSent())
        prompt.focusField()
        #expect(prompt.list != nil, "a list below the bar closed as the field took focus")
        #expect(prompt.focus == .field)
    }

    // MARK: - The list keeps the keyboard (the M10a final review's L1)

    /// An act's event while What's sent covers the conversation — a read
    /// ending, a card sent, its answer, the next card arriving, a hold
    /// withdrawn, the turn's end, the conversation's end — leaves the
    /// keyboard on the list's row and the list up: it moved the keyboard to
    /// the field under the list, from where Tab walked into the card it
    /// hides and ␣ declined a call no one could see. Mutation killed:
    /// `keepActFocusValid` without its rule for a list over the conversation.
    @MainActor
    @Test func anActsEventUnderAListLeavesTheKeyboardOnIt() throws {
        // The reviewer's case: a parallel read ends under What's sent.
        let read = PopoverFixtures.model(for: .actChatCard)
        read.announcementSink = { _, _ in }
        read.actLooking(ActStep(id: "read-9", connection: "Linear", toolPart: "list_teams", outcome: .looking))
        read.openList(whatsSent())
        #expect(read.focus == .listRow(0))
        read.actCallEnded(id: "read-9", .lookedUp)
        #expect(read.focus == .listRow(0), "a read's end took the keyboard off the list: \(read.focus)")
        #expect(read.listCoversConversation)

        // No concurrency: approved, ⌘I while it is sent, the answer, and the
        // next card Ready under the list; then the turn's and the
        // conversation's end.
        let sent = PopoverFixtures.model(for: .actChatCard)
        sent.announcementSink = { _, _ in }
        let card = try #require(sent.actCard)
        sent.actCardCommitted(id: card.id)
        sent.openList(whatsSent())
        sent.actCallEnded(id: card.toolUseID, .sent(reply: "Created PRD-142", tooLongToShow: false))
        #expect(sent.focus == .listRow(0), "the answer took the keyboard off the list: \(sent.focus)")
        sent.enqueueActCard(try ActConversationModelTests.card("request-2", "tool-2"))
        #expect(sent.actCard?.status == .ready)
        #expect(sent.focus == .listRow(0))
        sent.actTurnEnded(note: nil)
        #expect(sent.focus == .listRow(0), "the turn's end took the keyboard off the list: \(sent.focus)")
        sent.actConversationEnded(.idle)
        #expect(sent.focus == .listRow(0), "the conversation's end took the keyboard off the list: \(sent.focus)")
        #expect(sent.listCoversConversation)

        // A queued card withdrawn.
        let found = PopoverFixtures.model(for: .actChatCardFound)
        found.announcementSink = { _, _ in }
        found.openList(whatsSent())
        found.actHoldWithdrawn(requestID: "request-2")
        #expect(found.focus == .listRow(0), "a withdrawn hold took the keyboard off the list: \(found.focus)")

        // The keyboard already beside the list — the field — goes to its row.
        let beside = PopoverFixtures.model(for: .actChatCard)
        beside.announcementSink = { _, _ in }
        beside.actLooking(ActStep(id: "read-9", connection: "Linear", toolPart: "list_teams", outcome: .looking))
        beside.openList(whatsSent())
        beside.focus = .field
        beside.actCallEnded(id: "read-9", .lookedUp)
        #expect(beside.focus == .listRow(0))
        // With the list closed, the card's events keep today's rule.
        beside.closeList()
        beside.focus = .actButton(.cancel)
        beside.actCallEnded(id: try #require(beside.actCard?.toolUseID), .notSent(.withdrawn))
        #expect(beside.focus != .actButton(.cancel), "focus stayed on the Cancel of a card that went")
    }

    /// From beside the list's rows nothing it hides is reached: in the field,
    /// Tab and ⇧Tab close the list — as on its rows — and letters are still
    /// the field's; on a stop under it — a card's Cancel, Always allow,
    /// Approve, an editor — Tab closes it and ␣, an arrow or a letter is
    /// claimed and does nothing. A real router given the reviewer's Tabs
    /// and ␣ declines nothing. With the list closed, each key is what it
    /// was. Mutation killed: the rule dropped from `KeyMap.action`.
    @MainActor
    @Test func nothingTheListHidesIsReachedFromBesideIt() throws {
        let act = PopoverFixtures.model(for: .actChatCard)
        act.announcementSink = { _, _ in }
        let field = try #require(act.actCard?.editableFieldIndices.first)
        act.openList(whatsSent())
        act.focus = .field
        #expect(KeyMap.action(for: KeyChord(.tab), in: act.keyContext) == .closeList)
        #expect(KeyMap.action(for: KeyChord(.tab, shift: true), in: act.keyContext) == .closeList)
        #expect(KeyMap.action(for: KeyChord(.character("a")), in: act.keyContext) == nil, "the field keeps its typing")
        for stop: FocusTarget in [.actButton(.cancel), .actButton(.alwaysAllow), .actButton(.approve), .actField(field)] {
            act.focus = stop
            #expect(KeyMap.action(for: KeyChord(.space), in: act.keyContext) == .inert, "␣ on a hidden \(stop)")
            #expect(KeyMap.action(for: KeyChord(.tab), in: act.keyContext) == .closeList, "\(stop)")
            #expect(KeyMap.action(for: KeyChord(.downArrow), in: act.keyContext) == .inert, "\(stop)")
            #expect(KeyMap.action(for: KeyChord(.character("x")), in: act.keyContext) == .inert, "\(stop)")
        }

        // The reviewer's route on a real router: the keyboard in the field
        // under the list, Tab after Tab, then ␣.
        var declined = 0
        act.callbacks.declineAct = { declined += 1 }
        act.focus = .field
        let router = PopoverKeyRouter(model: act)
        router.handleFromField(KeyChord(.tab))
        #expect(act.list == nil, "Tab from the field under the list left it up")
        #expect(act.focus == .field, "\(act.focus)")

        act.openList(whatsSent())
        act.focus = .actButton(.cancel)
        #expect(router.handle(KeyChord(.space)), "␣ on a hidden Cancel is claimed")
        #expect(declined == 0, "␣ declined a call under the list")
        #expect(act.list != nil)

        act.closeList()
        act.focus = .actButton(.cancel)
        #expect(KeyMap.action(for: KeyChord(.space), in: act.keyContext) == .declineAct)
        act.focus = .field
        #expect(KeyMap.action(for: KeyChord(.tab), in: act.keyContext) == .focusNext)
    }

    // MARK: - The model & effort list says what goes now (principle 5)

    /// The list's first line is what the field's ⏎ sends **now**: held open
    /// below an answer while the conversation it stood in ends — a sleep —
    /// it says the selection, the app and the window go, as VoiceOver hears,
    /// not the `Only your reply goes` it opened with; on an error row it is
    /// the field's turn, not the retry. Another list keeps its own title.
    /// Mutation killed: the title kept from when the list opened.
    @MainActor
    @Test func theFirstLineSaysWhatGoesNow() throws {
        let model = PopoverFixtures.model(for: .result)
        model.manifest = PromptBuilder.manifest(followUp: "make it shorter", images: [], route: route, mode: .edit,
                                                appName: "Mail")
        let inputs = ModelEffortList.Inputs(disclosure: model.sendDisclosure, models: [], checkedModel: nil,
                                            effort: .low, skills: nil)
        model.openList(ModelEffortList.list(inputs))
        let opened = try #require(model.list?.title)
        #expect(opened == Copy.ModelEffort.followUpFirstLine(screenshots: 0))

        // The engine stopped: the field's ⏎ is now a first turn over the
        // selection (`Coordinator.refreshDisclosure`).
        let first = TurnInputs(mode: .edit, selection: selection("See you on Friday, Sam."),
                               context: .init(appName: "Mail", windowTitle: "Re: Q3 budget"),
                               typedPrompt: "make it shorter")
        model.manifest = PromptBuilder.manifest(first, route: route)
        let now = try #require(model.list?.title)
        #expect(now == ModelEffortList.firstLine(model.sendDisclosure))
        #expect(now == "5 words from Mail — 'Re: Q3 budget'", "the drawn line says \(now)")
        #expect(ModelEffortList.firstLineLabel(model.sendDisclosure).contains("Re: Q3 budget"))

        // On an error row: what a typed ⏎ sends, not the failed turn's retry.
        model.showError(.pasteUnverified)
        model.manifest = PromptBuilder.manifest(followUp: "make it shorter", images: [], route: route, mode: .edit,
                                                appName: "Mail")
        model.fieldManifest = PromptBuilder.manifest(first, route: route)
        model.openList(ModelEffortList.list(inputs))
        #expect(model.list?.title == "5 words from Mail — 'Re: Q3 budget'")

        model.openList(whatsSent())
        #expect(model.list?.title == "Sent with your next message", "another list's own title was replaced")
    }
}
