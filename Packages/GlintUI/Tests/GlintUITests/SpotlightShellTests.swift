//  SpotlightShellTests.swift — the popover shell's rules (M10a lane P1;
//  DESIGN decisions 314–319): the keyboard stops the lanes asked for (a
//  fold, the sent screenshot, Pin in the corner), the act footer under the
//  bar, the beads, the edge light, where the panel takes clicks, a dragged
//  popover, and the act card hosted inside the conversation's scroll view
//  (T24). Each rule is a value or a view read from outside; each was
//  mutation-tested (the shell's report lists the kills).

import AppKit
@testable import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

private let route = TurnRoute(engine: .claude, model: "sonnet", acceptsImages: true)

/// A Result whose latest exchange sent a screenshot, as App begins it: the
/// turn's own manifest says what went, and the pixels go with it.
@MainActor
private func resultWithSentScreenshot() throws -> SessionModel {
    let png = Data([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00])
    let image = try #require(ImageAttachment(data: png, format: .png, pixelWidth: 640, pixelHeight: 400,
                                             origin: ImageOrigin(appName: "Mail", windowTitle: "Re: Q3")))
    let selection = Selection(text: "See you on Friday.", range: nil, bounds: nil, isEditable: true, pid: 1,
                              bundleID: "x", windowTitle: "Re: Q3", boundsSource: .selectionBounds,
                              strategyUsed: .axSelectedText)
    let inputs = TurnInputs(mode: .edit, selection: selection, context: .init(appName: "Mail", windowTitle: "Re: Q3"),
                            typedPrompt: "Shorter", images: [image])
    let model = PopoverFixtures.model(for: .promptAsk)
    model.manifest = PromptBuilder.manifest(inputs, route: route)
    model.beginStreaming(sentPrompt: "Shorter", sends: model.sendSummary,
                         screenshot: AttachmentSummary(image: image, isSent: false))
    model.appendDelta("Sure — see you Friday.")
    model.finishTurn()
    return model
}

@MainActor
private func pinnable(_ model: SessionModel, pinned: Bool = false) -> SessionModel {
    model.conversationControl = ConversationControlState(title: "Q3", kind: .pin(isPinned: pinned),
                                                         accessibilityLabel: "Pin")
    return model
}

// MARK: - The keyboard's new stops (lanes C and P2 asked the seam)

@Suite struct SpotlightShellKeyTests {
    /// Tab reaches a decided card's fold — lane C's question: the pointer
    /// and VoiceOver could open one, Tab could not — and ⏎ or ␣ on it opens
    /// and closes it, nothing more. Mutations: the folds dropped from the
    /// Act ring; ⏎ on a fold mapped to the state's own ⏎.
    @MainActor
    @Test func tabReachesAFoldAndReturnOpensIt() throws {
        let model = PopoverFixtures.model(for: .actChatSent)
        let folds = model.actFoldIDs
        let fold = try #require(folds.first, "the fixture has no fold")
        #expect(model.focusOrder.contains(.fold(fold)), "Tab cannot reach the fold: \(model.focusOrder)")
        model.focus = .fold(fold)
        for key in [KeyChord(.enterOrReturn), KeyChord(.space)] {
            #expect(KeyMap.action(for: key, in: model.keyContext) == .toggleFold(fold), "\(key)")
        }
        // Held, it toggles once (`KeyHold`).
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: model.keyContext, isRepeat: true) == .inert)
        let router = PopoverKeyRouter(model: model)
        let before = model.actConversation?.openFolds.contains(fold) ?? false
        #expect(router.handle(KeyChord(.enterOrReturn)))
        #expect((model.actConversation?.openFolds.contains(fold) ?? false) != before, "⏎ did not open the fold")
        // Outside the Act state a stale fold stop acts on nothing.
        var context = model.keyContext
        context.state = .result
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: context) == .inert)
    }

    /// The sent screenshot is a stop before the answer below a finished
    /// turn (lane P2's question): ␣ and ⏎ show it larger, Esc shows it small
    /// again before it closes anything, and ⏎ there never applies the
    /// answer. Mutations: the stop dropped from the ring; Esc's shrink rule
    /// removed; ⏎ on the thumbnail falling through to Replace.
    @MainActor
    @Test func theSentScreenshotIsAStopAndEscShrinksItFirst() throws {
        let model = try resultWithSentScreenshot()
        #expect(model.sentScreenshotStop != nil)
        let ring = model.focusOrder
        let stop = try #require(ring.firstIndex(of: .sentScreenshot), "no stop: \(ring)")
        let answer = try #require(ring.firstIndex(of: .result))
        #expect(stop < answer, "the thumbnail's stop is not before the answer under it")

        var toggled = 0
        model.callbacks.enlargeScreenshot = {
            toggled += 1
            model.toggleEnlargedScreenshot()
        }
        var applied = 0
        model.callbacks.primaryAction = { applied += 1 }
        var closed = 0
        model.callbacks.dismiss = { _ in closed += 1 }
        let router = PopoverKeyRouter(model: model)
        model.focus = .sentScreenshot
        #expect(KeyMap.action(for: KeyChord(.space), in: model.keyContext) == .enlargeScreenshot)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: model.keyContext) == .enlargeScreenshot)
        #expect(router.handle(KeyChord(.space)))
        #expect(model.enlargedScreenshot != nil && toggled == 1)
        #expect(KeyMap.action(for: KeyChord(.escape), in: model.keyContext) == .shrinkScreenshot)
        #expect(router.handle(KeyChord(.escape)))
        #expect(model.enlargedScreenshot == nil && closed == 0, "Esc closed the popover over the large image")
        #expect(router.handle(KeyChord(.escape)))
        #expect(closed == 1 && applied == 0)
        // No screenshot went, no stop.
        #expect(!PopoverFixtures.model(for: .result).focusOrder.contains(.sentScreenshot))
    }

    /// Pin in the card's corner is a Tab stop wherever the corner draws it
    /// enabled — below an answer, below an error, while a turn streams —
    /// and ⏎ on it is its own press, never the error's action; mid-turn ␣
    /// presses it and ⏎ is inert. Never in Prompt, never the busy pinned
    /// mark. Mutations: the Error ring without Pin; ⏎ on Pin in Error back to
    /// `runErrorAction`; ␣ on Pin mid-turn back to a page down.
    @MainActor
    @Test func pinIsAStopWhereverTheCornerDrawsIt() {
        for scenario in [PopoverFixtures.Scenario.result, .errorWithResult, .streaming] {
            let model = pinnable(PopoverFixtures.model(for: scenario))
            #expect(model.pinCorner == .pin, "\(scenario.rawValue)")
            #expect(model.focusOrder.contains(.conversation), "\(scenario.rawValue): no Pin stop")
            model.focus = .conversation
            let press = KeyMap.action(for: KeyChord(.enterOrReturn), in: model.keyContext)
            if scenario == .streaming {
                // ␣ presses Pin while a turn streams, as a click does; ⏎ on
                // it is Streaming's inert ⏎, as on Stop (the lane P1
                // review's K3: ␣ paged the answer behind the ring).
                #expect(press == .inert, "⏎ on Pin mid-turn is \(String(describing: press))")
                #expect(KeyMap.action(for: KeyChord(.space), in: model.keyContext) == .openConversationControl)
                var pressed = 0
                model.callbacks.openConversationControl = { pressed += 1 }
                #expect(PopoverKeyRouter(model: model).handle(KeyChord(.space)))
                #expect(pressed == 1, "␣ on Pin mid-turn pinned nothing")
            } else {
                #expect(press == .openConversationControl, "\(scenario.rawValue): ⏎ on Pin is \(String(describing: press))")
            }
        }
        let busy = pinnable(PopoverFixtures.model(for: .streaming), pinned: true)
        #expect(busy.pinCorner == .pinnedBusy && !busy.focusOrder.contains(.conversation))
        let prompt = pinnable(PopoverFixtures.model(for: .prompt))
        #expect(prompt.pinCorner == nil && !prompt.focusOrder.contains(.conversation))
    }
}

// MARK: - The act footer under the bar (decision 316)

@Suite struct SpotlightShellFooterTests {
    /// The bare bar has no footer — a question's answer always comes back
    /// into the popover first — **except** while the field's words would
    /// act: then what ⏎ will do with a connection is said under the bar,
    /// before it is pressed (the build spec §8; T37). Mutation: the act
    /// route's guard dropped, or the footer drawn for every Prompt.
    @MainActor
    @Test func theBarSaysWhatActingWordsWouldDoAndNothingElse() {
        let plain = PopoverFixtures.model(for: .promptAsk)
        #expect(plain.promptFooterParts == nil)
        #expect(!PopoverLayout.rows(for: plain).promptFooter)
        let acting = PopoverFixtures.model(for: .actConnectPrompt)
        #expect(acting.keyContext.actRoute != .none, "the fixture's words do not act")
        let parts = acting.promptFooterParts
        #expect(parts != nil && parts == acting.footerParts, "the bar does not say what ⏎ does with the words")
        #expect(PopoverLayout.rows(for: acting).promptFooter)
        // Drawn as counted.
        let height = NSHostingView(rootView: AnyView(PopoverView(model: acting))).fittingSize.height
        #expect(abs(height - PopoverLayout.height(of: PopoverLayout.rows(for: acting))) <= 1)
    }
}

// MARK: - The beads, the edge light, the panel

@Suite struct SpotlightShellRuleTests {
    /// The beads come out once the pointer moves, until the first letter;
    /// always while Tab is on one or a list one opened is up; never in the
    /// card. Mutations: the text guard dropped; the focus rule dropped.
    @Test func theBeadsFollowThePointerTheKeysAndTheFirstLetter() {
        let rule = { (moved: Bool, text: Bool, focus: FocusTarget, list: PanelList.Kind?, state: PopoverState) in
            SpotlightBeads.areOut(state: state, pointerMoved: moved, fieldHasText: text, focus: focus, listKind: list)
        }
        #expect(!rule(false, false, .field, nil, .prompt))
        #expect(rule(true, false, .field, nil, .prompt))
        #expect(!rule(true, true, .field, nil, .prompt), "the first letter leaves them out")
        #expect(rule(false, true, .icon(.modelEffort), nil, .prompt), "Tab on an icon does not bring them out")
        #expect(rule(false, true, .field, .modelEffort, .prompt))
        #expect(rule(false, false, .listRow(0), .conversations, .prompt))
        #expect(!rule(false, false, .listRow(0), .memories, .prompt), "the memory list is the memory icon's")
        #expect(!rule(true, false, .icon(.modelEffort), nil, .result), "beads in the card")
    }

    /// One faint sweep on open, a turn while Claude works, a still line
    /// under Reduce Motion, and nothing while hidden; the clock runs only
    /// while it turns. Mutations: the on-screen guard; Reduce Motion turning.
    @Test func theEdgeLightIsTheOneMovingIndicator() {
        #expect(EdgeLightPhase.make(working: true, sweeping: false, reduceMotion: false, onScreen: true) == .turning)
        #expect(EdgeLightPhase.make(working: true, sweeping: true, reduceMotion: true, onScreen: true) == .still)
        #expect(EdgeLightPhase.make(working: false, sweeping: true, reduceMotion: false, onScreen: true) == .sweep)
        #expect(EdgeLightPhase.make(working: false, sweeping: true, reduceMotion: true, onScreen: true) == .off)
        #expect(EdgeLightPhase.make(working: true, sweeping: true, reduceMotion: false, onScreen: false) == .off,
                "the light runs in a hidden panel")
        let phases: [EdgeLightPhase] = [.off, .sweep, .turning, .still]
        #expect(phases.filter(\.isMoving) == [.turning], "a clock runs where the light does not turn")
    }

    /// Claude works while a turn streams and while an act conversation
    /// connects or works — never on an answer at rest.
    @MainActor
    @Test func claudeWorksWhileATurnRuns() {
        #expect(PopoverFixtures.model(for: .streamingThinking).claudeIsWorking)
        #expect(PopoverFixtures.model(for: .actChatWorking).claudeIsWorking)
        #expect(!PopoverFixtures.model(for: .result).claudeIsWorking)
        #expect(!PopoverFixtures.model(for: .prompt).claudeIsWorking)
    }

    /// In Prompt the panel takes clicks on the bar's row and each piece of
    /// glass, never in the gaps between them or beside a list, which belong
    /// to the app behind; the card takes the whole of itself — every point of
    /// the visible rect, however tall its answer grew (the lane P1 review's
    /// K2: counted without the answer's height, the card's region stopped
    /// above the lower answer, Stop, the field and card B's Approve).
    /// Mutations: the regions ignored by `PanelContentView.hitTest`; the
    /// card's region counted from `rows(for:)` again.
    @MainActor
    @Test func theGapsBetweenThePiecesGoToTheAppBehind() throws {
        let model = PopoverFixtures.model(for: .prompt)
        model.openList(PanelList(kind: .skills, rows: [PanelRow(id: "a", title: "A")]))
        let regions = try #require(PopoverLayout.hitRegions(for: model, rows: PopoverLayout.rows(for: model)))
        #expect(regions.count == 2, "\(regions)")
        let bar = SpotlightMetric.barHeight
        #expect(PanelContentView.regions(regions, contain: CGPoint(x: 10, y: bar / 2)), "the bar")
        #expect(!PanelContentView.regions(regions, contain: CGPoint(x: 10, y: bar + SpotlightMetric.pieceGap / 2 + 2)),
                "the gap under the bar")
        #expect(!PanelContentView.regions(regions, contain: CGPoint(x: 20, y: bar + 40)), "beside the list")
        #expect(PanelContentView.regions(regions, contain: CGPoint(x: Tokens.Metric.popoverWidth - 20, y: bar + 40)),
                "the list")
        let result = PopoverFixtures.model(for: .result)
        #expect(PopoverLayout.hitRegions(for: result, rows: PopoverLayout.rows(for: result)) == nil,
                "the card takes less than the whole of itself")
        // A card grown to a 300 pt answer's 452 pt: its top, middle and foot
        // all take the click.
        let card = PanelContentView()
        card.frame = CGRect(x: 0, y: 0, width: 452, height: 600)
        card.visibleRect2 = CGRect(x: 36, y: 48, width: 380, height: 452)
        card.hitRegions = { PopoverLayout.hitRegions(for: result, rows: PopoverLayout.rows(for: result)) }
        for fromTop: CGFloat in [4, 226, 448] {
            #expect(card.hitTest(CGPoint(x: 36 + 190, y: 48 + 452 - fromTop)) != nil,
                    "a click \(fromTop) pt down the card went to the app behind")
        }

        let content = PanelContentView()
        content.frame = CGRect(x: 0, y: 0, width: 452, height: 200)
        content.visibleRect2 = CGRect(x: 36, y: 48, width: 380, height: 116)
        content.hitRegions = { regions }
        // AppKit's y up: the gap under the bar is 116 − 48 − 7 from the
        // visible rect's bottom.
        #expect(content.hitTest(CGPoint(x: 36 + 10, y: 48 + 116 - bar - 7)) == nil, "a click in the gap was taken")
    }

    /// A popover dragged by its glass stays where it was put, its size and
    /// growth edge kept; a move the controller made itself changes nothing.
    /// Mutation: `moved` always nil.
    @Test func aDraggedPopoverStaysWhereItWasPut() throws {
        let screen = ScreenGeometry(frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
                                    visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875))
        let placed = PopoverPlacement(visibleRect: CGRect(x: 100, y: 500, width: 380, height: 48), edge: .below,
                                      screen: screen, requestedHeight: 48)
        #expect(Placement.moved(placed, toWindowFrame: placed.windowFrame, screens: [screen]) == nil)
        let frame = placed.windowFrame.offsetBy(dx: 220, dy: -80)
        let moved = try #require(Placement.moved(placed, toWindowFrame: frame, screens: [screen]))
        #expect(moved.visibleRect == placed.visibleRect.offsetBy(dx: 220, dy: -80))
        #expect(moved.edge == .below && moved.requestedHeight == 48)
    }
}

// MARK: - The act card in the conversation (T24, decision 333)

@Suite struct SpotlightShellActCardTests {
    /// The shell hosts card B **inside the conversation's scroll view**, so
    /// its on-screen anchor sees the enclosing clip view and ⌘⏎ waits for
    /// the card to be on screen; and an act — which keeps no exchange —
    /// still stands under its words' `YOU` line. Mutations: the card moved
    /// out of the conversation's latest body; the act's standing exchange
    /// dropped (the card is then never drawn).
    @MainActor
    @Test func theCardIsInsideTheConversationsScrollView() throws {
        let model = PopoverFixtures.model(for: .actChatCard)
        #expect(model.exchanges.isEmpty, "an act keeps no exchange of its own")
        #expect(ConversationViewRules.drawnExchanges(model).last?.prompt == model.sentPrompt)
        let hosting = NSHostingView(rootView: AnyView(PopoverView(model: model)))
        let height = PopoverLayout.height(of: PopoverLayout.rows(for: model))
        // In a window, never ordered front: the platform views are built.
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: Tokens.Metric.popoverWidth,
                                                  height: height),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = hosting
        defer { window.contentView = nil }
        for _ in 0 ..< 5 {
            hosting.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        func anchors(in view: NSView) -> [NSView] {
            view.subviews.flatMap { ($0 is ActCardSightingAnchor.Anchor ? [$0] : []) + anchors(in: $0) }
        }
        let found = anchors(in: hosting)
        #expect(found.count == 1, "\(found.count) card anchors")
        let anchor = try #require(found.first)
        var parent = anchor.superview
        var clipped = false
        while let view = parent {
            if view is NSClipView { clipped = true }
            parent = view.superview
        }
        #expect(clipped, "the card is not inside a scroll view's clip view")
        // The card's cap is no taller than the conversation's visible height.
        let cap = PopoverLayout.actConversationCardCap(model, resultAreaHeight: Tokens.Metric.statusLineHeight)
        #expect(cap <= model.resultAreaMaxHeight)
    }
}

// MARK: - The conversation is as tall as counted

@Suite struct SpotlightShellConversationTests {
    /// **What the conversation draws is what the card counts**, measured on
    /// the conversation itself — its own content, not the frame the shell
    /// gives it, which `popoverLayoutRowsMatchTheRenderedPopover` cannot see
    /// past (the frame is the arithmetic's). For every card scenario with no
    /// answer to lay out: the latest exchange's `YOU` line, its status, the
    /// body the shell hosts under it — the act card, the steps, the error
    /// row — and the footer. Mutations: the act's standing exchange dropped
    /// (the body is never drawn); the body's 6 pt gap not counted.
    @MainActor
    @Test func theLatestExchangeIsAsTallAsCounted() {
        var measured = 0
        for scenario in PopoverFixtures.Scenario.allCases {
            let model = PopoverFixtures.model(for: scenario)
            let rows = PopoverLayout.rows(for: model)
            guard rows.card, rows.resultAreaHeight == 0, rows.listHeight == 0 else { continue }
            let router = PopoverKeyRouter(model: model)
            let probe = ConversationProbe(model: model, router: router, rows: rows)
            let height = NSHostingView(rootView: AnyView(probe)).fittingSize.height
            let counted = PopoverLayout.conversationViewportHeight(rows)
                + (rows.footer ? ConversationViewRules.footerHeight(model.textScale) : 0)
            #expect(abs(height - counted) <= 1, "\(scenario.rawValue): drawn \(height), counted \(counted)")
            measured += 1
        }
        #expect(measured >= 10, "only \(measured) card scenarios were measured")
    }
}

/// The conversation as the shell hosts it, without the shell's frame.
private struct ConversationProbe: View {
    let model: SessionModel
    let router: PopoverKeyRouter
    let rows: PopoverLayout.Rows

    var body: some View {
        PopoverView.conversation(model: model, router: router, rows: rows, answerHeight: Tokens.Metric.statusLineHeight,
                                 onAnswerContentHeight: { _ in })
            .frame(width: Tokens.Metric.contentWidth)
    }
}

/// The latest answer's focus ring is drawn whole inside the conversation's
/// scroll view (the seam's finding 7, as the lists' rows are): the content
/// keeps `ScrolledRowRing.room` on every side inside the clip, and the card
/// counts it. Mutation: the padding dropped (`theLatestExchangeIsAsTallAsCounted`
/// then fails too).
@Test func theAnswersRingFitsInsideTheConversation() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent()
    let source = try String(contentsOf: root.appendingPathComponent("Sources/GlintUI/Views/Spotlight/ConversationView.swift"),
                            encoding: .utf8)
    let lines = codeLines(of: source).map { $0.trimmingCharacters(in: .whitespaces) }
    #expect(lines.contains(".padding(ScrolledRowRing.room)"))
    #expect(lines.contains(".padding(.horizontal, -ScrolledRowRing.room)"))
    #expect(ScrolledRowRing.room >= Tokens.Shape.focusRingOutset)
    var rows = PopoverLayout.streamingThinking()
    let with = PopoverLayout.conversationViewportHeight(rows)
    rows.statusLine = false
    #expect(with - PopoverLayout.conversationViewportHeight(rows) == ConversationViewRules.exchangeSpacing
        + ConversationViewRules.statusRowHeight(.standard))
    #expect(PopoverLayout.conversationViewportHeight(rows) == ConversationViewRules.youRowHeight(.standard)
        + 2 * ScrolledRowRing.room)
}
