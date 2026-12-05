//  PopoverView.swift — the bare bar, the card it grows into, the notice
//  surface and the card layout (M10a lane P1; the plan's §1; DESIGN §6.5 as
//  decisions 314–319 rewrite it).
//
//  Prompt is **the field alone in glass** — no chips, no context line, no
//  tag — with the two icons that pinch off its end, the memory icon at its
//  far end while a note goes along, and the pieces that come and go each on
//  glass of its own: a notice and the unsent screenshot above it, the open
//  list, the history and the act footer below it. ⏎ grows it into **the
//  card**: the corner (the icons small, Pin), the conversation lane P2 drew
//  (`ConversationView`, with lane C's act card, steps and working line in
//  its latest exchange), and the field carried down to the card's bottom.
//
//  The view renders a `SessionModel` built only from GlintCore value types
//  and reports intent through closures; it never consumes an engine stream
//  and never touches AX or the pasteboard (ARCHITECTURE §2.1 rule 4). Every
//  height is `PopoverLayout`'s, which places the panel before this exists.

import SwiftUI

public struct PopoverView: View {
    @Bindable private var model: SessionModel
    private let router: PopoverKeyRouter
    /// The visible popover height SwiftUI wants. The panel controller springs
    /// its frame towards it (DESIGN §7.1).
    private let onHeightChange: (CGFloat) -> Void

    @State private var resultContentHeight: CGFloat = 0
    /// The open's one sweep of the edge light (`EdgeLightPhase.sweep`): on
    /// for its 500 ms once the popover is on screen.
    @State private var sweeping = true
    @Environment(\.glintHairline) private var hairline
    @Environment(\.glintOnScreen) private var onScreen

    public init(
        model: SessionModel,
        router: PopoverKeyRouter? = nil,
        onHeightChange: @escaping (CGFloat) -> Void = { _ in }
    ) {
        _model = Bindable(model)
        self.router = router ?? PopoverKeyRouter(model: model)
        self.onHeightChange = onHeightChange
    }

    public var body: some View {
        DesignContextBox { design in
            content(design)
                .frame(width: Tokens.Metric.popoverWidth, alignment: .topLeading)
                .animation(Tokens.Motion.crossFade(reduceMotion: design.reduceMotion), value: model.state)
                .animation(Tokens.Motion.fade, value: model.noticeRow != nil)
                .animation(Tokens.Motion.fade, value: model.error != nil)
        }
        .frame(width: Tokens.Metric.popoverWidth, alignment: .topLeading)
        // The hover target of a notice is the whole surface the user sees.
        .contentShape(Rectangle())
        .onHover { hovering in
            guard model.state == .notice else { return }
            model.callbacks.hoverNotice(hovering)
        }
        .background {
            GeometryReader { proxy in
                Color.clear
                    .onAppear { onHeightChange(desiredHeight(rendered: proxy.size.height)) }
                    .onChange(of: proxy.size.height) { _, new in
                        onHeightChange(desiredHeight(rendered: new))
                    }
                    // The rendered height cannot report growth on its own (see
                    // `desiredHeight`), so the content height has to be a
                    // trigger in its own right.
                    .onChange(of: resultContentHeight) { _, _ in
                        onHeightChange(desiredHeight(rendered: proxy.size.height))
                    }
                    // …and so does everything else the layout counts. A panel
                    // already at the height it was asked for squeezes new rows
                    // into the conversation without its rendered height moving:
                    // card B arriving under words that have stopped, a fold
                    // opening, the Connect card — none was ever reported, and
                    // the panel never grew to show them (measured in the M10a
                    // final review: a card arriving reported nothing, 178 pt
                    // hosted, 463 pt wanted; decision 337).
                    .onChange(of: layoutHeight) { _, _ in
                        onHeightChange(desiredHeight(rendered: proxy.size.height))
                    }
            }
        }
        .task {
            // The open's sweep, once: brief and faint (decision 308).
            try? await Task.sleep(for: .seconds(Tokens.Motion.Spotlight.edgeSweepDuration + 0.1))
            sweeping = false
        }
        .accessibilityElement(children: .contain)
    }

    /// The height the popover **wants**, which is not the height it currently
    /// has — and reporting the latter is a deadlock.
    ///
    /// The conversation is the only compressible row (DESIGN §8.3 item 5): it
    /// carries `minHeight: 0`, so a placement that cannot give the popover
    /// its full height takes the deficit there and the conversation scrolls.
    /// That makes the *rendered* height useless as a growth signal, because
    /// it can never exceed the height the panel has already granted (measured
    /// 2026-09-20: a 498-character answer as one scrolling line in a popover
    /// still 149 pt tall). So the wanted height comes from `PopoverLayout`,
    /// the arithmetic `PopoverPanelController.show()` places the panel with,
    /// driven by the content height the answer reports; the rendered height
    /// is a floor, so this only ever asks for more. No row of M10a's layout
    /// is a hairline, so the request is the same at either density.
    private func desiredHeight(rendered: CGFloat) -> CGFloat {
        max(layoutHeight, rendered)
    }

    /// What the layout counts the popover's rows to (`PopoverLayout.height`).
    private var layoutHeight: CGFloat {
        let rows = PopoverLayout.rows(for: model, resultAreaHeight: resultContentHeight)
        let drawn = hairline ?? Tokens.Shape.hairlineForMainScreen
        return PopoverLayout.height(of: rows, hairline: drawn)
    }

    // MARK: Layout

    @ViewBuilder
    private func content(_ design: DesignContext) -> some View {
        switch model.state {
        case .notice:
            noticeSurface(design)
        case .engineMissing:
            cardLayout(design)
        default:
            standardLayout(design)
        }
    }

    /// 10 + 20 + 10 = 40 pt (DESIGN §6.5): one row on its glass, no input.
    private func noticeSurface(_ design: DesignContext) -> some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return VStack(spacing: 0) {
            if let notice = model.noticeRow {
                NoticeRow(kind: notice)
            }
        }
        .padding(.horizontal, Tokens.Metric.popoverInset)
        .padding(.top, Tokens.Metric.topInset)
        .padding(.bottom, Tokens.Metric.bottomInset)
        .frame(width: Tokens.Metric.popoverWidth, alignment: .leading)
        .spotlightGlass(shape, design: design)
    }

    /// 10 + 20 + 12 + 22 + 10 = 74 pt (DESIGN §6.5): one sentence, one button,
    /// no field.
    private func cardLayout(_ design: DesignContext) -> some View {
        let shape = RoundedRectangle(cornerRadius: SpotlightMetric.cardRadius, style: .continuous)
        return VStack(spacing: 0) {
            CardMessageRow(message: model.error?.sentence ?? Copy.engineMissingSentence)
            ActionButtonRow(
                title: model.error?.actionTitle ?? Copy.engineMissingButton,
                isFocused: model.focus == .button,
                action: { router.perform(.runErrorAction) }
            )
            .padding(.top, Tokens.Metric.buttonRowPadTop)
        }
        .padding(.horizontal, Tokens.Metric.popoverInset)
        .padding(.top, Tokens.Metric.topInset)
        .padding(.bottom, Tokens.Metric.bottomInset)
        .frame(width: Tokens.Metric.popoverWidth, alignment: .leading)
        .spotlightGlass(shape, design: design)
    }

    /// The bar and the card. Between the pieces above and below the bar sits
    /// **the main shape**: the bar in Prompt, the card after ⏎ — one glass
    /// that grows, carrying the field down with its bottom edge — and in it
    /// **the** field: the same view in the same place in every state, so the
    /// field's `NSTextView` keeps the first responder and the caret through
    /// the growth (`theFieldIsTheSameViewBeforeAndAfterTheSend`).
    @ViewBuilder
    private func standardLayout(_ design: DesignContext) -> some View {
        let isBar = model.state == .prompt
        let edge = EdgeLightPhase.make(working: model.claudeIsWorking, sweeping: sweeping,
                                       reduceMotion: design.reduceMotion, onScreen: onScreen)
        VStack(alignment: .leading, spacing: 0) {
            if isBar { barAbove(design) }

            VStack(alignment: .leading, spacing: 0) {
                if !isBar { cardAbove(design) }
                if model.showsCapsule {
                    SpotlightBarRow(model: model, router: router, design: design, isBar: isBar)
                        .padding(.top, isBar ? 0 : SpotlightMetric.fieldPadTop)
                } else if !isBar {
                    Color.clear.frame(height: SpotlightMetric.cardBottomInset)
                }
            }
            .frame(width: Tokens.Metric.popoverWidth, alignment: .topLeading)
            .frame(minHeight: isBar || cardMinimumHeight == 0 ? nil : cardMinimumHeight, alignment: .bottom)
            .overlay(alignment: .topTrailing) {
                if !isBar, model.showsList, let list = model.list {
                    listView(list)
                        .padding(.top, SpotlightMetric.cornerRowHeight + SpotlightMetric.listInCardGap)
                        .padding(.trailing, SpotlightMetric.cornerTrailing)
                        .transition(.opacity)
                }
            }
            .background(alignment: .topLeading) {
                SpotlightMainSurface(model: model, design: design, isBar: isBar, edge: edge)
            }

            if isBar { barBelow(design) }
        }
        .frame(width: Tokens.Metric.popoverWidth, alignment: .topLeading)
    }

    /// The card is at least tall enough to hold an open list under its
    /// corner above the field (`PopoverLayout.height(of:)`).
    private var cardMinimumHeight: CGFloat {
        let rows = PopoverLayout.rows(for: model, resultAreaHeight: resultContentHeight)
        guard rows.listHeight > 0 else { return 0 }
        return PopoverLayout.height(of: rows)
    }

    // MARK: The bar's pieces

    /// Above the bar: an inline notice, then the unsent screenshot as it will
    /// be sent — each on its own glass.
    @ViewBuilder
    private func barAbove(_ design: DesignContext) -> some View {
        let shape = RoundedRectangle(cornerRadius: SpotlightMetric.pieceRadius, style: .continuous)
        if let notice = model.noticeRow {
            NoticeRow(kind: notice)
                .padding(.horizontal, Tokens.Metric.popoverInset)
                .padding(.vertical, SpotlightMetric.piecePadV)
                .frame(width: Tokens.Metric.popoverWidth, alignment: .leading)
                .spotlightGlass(shape, design: design)
                .padding(.bottom, SpotlightMetric.pieceGap)
        }
        if model.showsPreviewRow, let attachment = model.attachment {
            preview(attachment)
                .padding(.horizontal, Tokens.Metric.popoverInset)
                .padding(.vertical, SpotlightMetric.piecePadV)
                .frame(width: Tokens.Metric.popoverWidth, alignment: .leading)
                .spotlightGlass(shape, design: design)
                .padding(.bottom, SpotlightMetric.pieceGap)
        }
    }

    /// Below the bar: the open list against its trailing edge, the history,
    /// and what the field's words would do while they would act.
    @ViewBuilder
    private func barBelow(_ design: DesignContext) -> some View {
        let shape = RoundedRectangle(cornerRadius: SpotlightMetric.pieceRadius, style: .continuous)
        if model.showsList, let list = model.list {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                listView(list)
                    .spotlightGlass(shape, design: design)
            }
            .frame(width: Tokens.Metric.popoverWidth)
            .padding(.top, SpotlightMetric.pieceGap)
            .transition(.opacity)
        }
        if model.showsHistory, let history = model.history {
            HistorySectionView(history: history, focus: model.focus, onOpen: { index in
                model.focusHistoryRow(index)
                router.perform(.openHistoryRow)
            })
            .padding(.horizontal, Tokens.Metric.popoverInset)
            .padding(.vertical, SpotlightMetric.piecePadV)
            .frame(width: Tokens.Metric.popoverWidth, alignment: .leading)
            .spotlightGlass(shape, design: design)
            .padding(.top, SpotlightMetric.pieceGap)
        }
        if let footer = model.promptFooterParts {
            ConversationFooter(parts: footer, scale: model.textScale)
                .padding(.horizontal, Tokens.Metric.popoverInset)
                .frame(width: Tokens.Metric.popoverWidth, height: SpotlightMetric.promptFooterHeight,
                       alignment: .leading)
                .spotlightGlass(Capsule(), design: design)
                .padding(.top, SpotlightMetric.pieceGap)
        }
    }

    /// The list behind an icon or the memory icon (lane P2's), 284 pt wide.
    private func listView(_ list: PanelList) -> some View {
        SpotlightListView(
            list: list, focus: model.focus, scale: model.textScale,
            headerLabel: list.kind == .modelEffort ? ModelEffortList.firstLineLabel(model.sendDisclosure) : nil,
            onPick: { index in
                model.focusListRow(index)
                router.perform(.pickListRow)
            }
        )
        .frame(width: SpotlightListLayout.width,
               height: SpotlightListLayout.height(of: list, scale: model.textScale))
    }

    /// The unsent screenshot, before it is sent (T18): Tab reaches it, ⌫
    /// removes it, and VoiceOver can remove it too.
    private func preview(_ attachment: AttachmentSummary) -> some View {
        AttachmentPreviewRow(
            attachment: attachment,
            isFocused: model.focus == .attachment,
            onFocus: { model.focus = .attachment },
            onRemove: { router.perform(.removeAttachment) }
        )
    }

    // MARK: The card's pieces

    /// The card above its field: the corner, the conversation and its
    /// footer, then an inline notice and the unsent screenshot.
    @ViewBuilder
    private func cardAbove(_ design: DesignContext) -> some View {
        if model.showsCornerRow {
            CardCornerRow(model: model, router: router)
        } else {
            Color.clear.frame(height: SpotlightMetric.cardTopInset)
        }
        let rows = PopoverLayout.rows(for: model, resultAreaHeight: resultContentHeight)
        let scrolled = PopoverLayout.conversationViewportHeight(rows)
        let viewport = scrolled + (rows.footer ? ConversationViewRules.footerHeight(model.textScale) : 0)
        Self.conversation(model: model, router: router, rows: rows, answerHeight: resultAreaIdealHeight,
                          onAnswerContentHeight: { resultContentHeight = $0 })
        // What card B's anchor takes for the whole view it scrolls in: the
        // scroll view at the height it has once the panel has come to rest,
        // never as a panel still growing squeezes it (`ActCardSighting
        // .isOnScreen`; T24; decision 337).
        .environment(\.glintConversationViewport, PopoverLayout.settledConversationViewport(
            planned: scrolled, wanted: PopoverLayout.height(of: rows), settledPanel: model.panelSettledHeight
        ))
        .frame(width: Tokens.Metric.contentWidth)
        .padding(.horizontal, Tokens.Metric.popoverInset)
        // The **only** compressible row (DESIGN §8.3 item 5): a placement
        // that cannot give the card its height takes the deficit here, and
        // the conversation scrolls.
        .frame(minHeight: 0, idealHeight: viewport, maxHeight: viewport, alignment: .top)
        // A list opened in the card takes the conversation's place: not
        // drawn, not heard and not clicked — and nothing under it is applied
        // or approved (`SessionModel.listCoversConversation`; the lane P1
        // review's F1).
        .opacity(model.listCoversConversation ? 0 : 1)
        .accessibilityHidden(model.listCoversConversation)
        .allowsHitTesting(!model.listCoversConversation)
        if let notice = model.noticeRow {
            NoticeRow(kind: notice)
                .padding(.horizontal, Tokens.Metric.popoverInset)
                .padding(.top, Tokens.Metric.noticeRowPadTop)
                .transition(.opacity)
        }
        if model.showsPreviewRow, let attachment = model.attachment {
            preview(attachment)
                .padding(.horizontal, Tokens.Metric.popoverInset)
                .padding(.top, Tokens.Metric.previewRowGap)
                .transition(.opacity)
        }
    }

    /// The conversation as the card hosts it — lane P2's view, with today's
    /// status line in its status slot and the shell's body below the latest
    /// answer — one function, so the shell and its measurement
    /// (`theLatestExchangeIsAsTallAsCounted`) host the same view.
    static func conversation(model: SessionModel, router: PopoverKeyRouter, rows: PopoverLayout.Rows,
                             answerHeight: CGFloat, onAnswerContentHeight: @escaping (CGFloat) -> Void) -> some View
    {
        ConversationView(
            model: model, router: router, answerHeight: answerHeight,
            onAnswerContentHeight: onAnswerContentHeight,
            status: { ConversationStatusLine(text: model.statusLine, scale: model.textScale) },
            latestBody: { LatestBody(model: model, router: router, rows: rows, answerHeight: answerHeight) }
        )
    }
}

/// Below the latest answer, in today's order: an act conversation's
/// lookups, steps (with their folds), a card a change replaced and the
/// working line; a bound act's line; the Review card — inside the
/// conversation's scroll view, so its on-screen anchor sees the clip view
/// and ⌘⏎ waits for it (T24); the Connect card; the closing lines; the error
/// row and its button; ⌘S's card. `PopoverLayout.latestBodyHeight` adds up
/// exactly these.
struct LatestBody: View {
    @Bindable var model: SessionModel
    let router: PopoverKeyRouter
    let rows: PopoverLayout.Rows
    /// The answer's height, which the head card's cap leaves room for.
    let answerHeight: CGFloat

    private var conversation: ActConversationModel? {
        model.state == .act ? model.actConversation : nil
    }

    var body: some View {
        if PopoverLayout.latestBodyHeight(rows) > 0 {
            VStack(alignment: .leading, spacing: 0) {
                if let conversation {
                    if !conversation.trailLines.isEmpty {
                        ActTrailView(lines: conversation.trailLines, isOpen: conversation.trailOpen,
                                     onToggle: { model.toggleActTrail() })
                            .padding(.top, Tokens.Metric.statusLinePadTop)
                    }
                    if !conversation.stepLines.isEmpty {
                        ActStepLinesView(lines: conversation.stepLines, focus: model.focus,
                                         onToggleFold: { model.toggleActFold($0) })
                            .padding(.top, Tokens.Metric.statusLinePadTop)
                    }
                    if let superseded = conversation.superseded {
                        ActSupersededCard(card: superseded)
                            .padding(.top, Tokens.Metric.statusLinePadTop)
                    }
                    if let line = model.actWorkingLine {
                        ActWorkingLineView(line: line)
                            .padding(.top, Tokens.Metric.statusLinePadTop)
                    }
                }
                if model.showsActLine, let line = model.actLine {
                    ActLineView(line: line)
                        .padding(.top, Tokens.Metric.statusLinePadTop)
                }
                if model.actCardLines != nil, let card = model.actCard {
                    ActCardView(model: model, card: card, router: router,
                                cap: conversation == nil ? model.resultAreaMaxHeight
                                    : PopoverLayout.actConversationCardCap(model, resultAreaHeight: answerHeight))
                        // Each card its own view: the next card in the queue
                        // never inherits the last one's scroll inside the
                        // card, its editors or its anchor, so it opens at
                        // its top — the question, where it goes and the
                        // lines to read before ⌘⏎ — and is seen afresh (the
                        // M10a final review's G3; decision 338).
                        .id(card.id)
                        .padding(.top, Tokens.Metric.resultAreaPadTop)
                }
                if let card = model.connectCardOnScreen, card.phase == .shown {
                    ActConnectCardView(model: model, card: card, router: router)
                        .padding(.top, Tokens.Metric.resultAreaPadTop)
                }
                if let conversation, !conversation.closingLines.isEmpty {
                    ActStepLinesView(lines: conversation.closingLines, focus: model.focus,
                                     onToggleFold: { model.toggleActFold($0) },
                                     onReport: { router.perform(.tellMaker) })
                        .padding(.top, Tokens.Metric.statusLinePadTop)
                }
                if model.state == .error, let error = model.error {
                    ErrorRow(presentation: error)
                        .padding(.top, Tokens.Metric.errorRowPadTop)
                    ActionButtonRow(
                        title: error.actionTitle,
                        isFocused: model.focus == .button,
                        action: { router.perform(.runErrorAction) }
                    )
                    .padding(.top, Tokens.Metric.buttonRowPadTop)
                }
                if let lines = model.memoryCardLines {
                    MemoryCardView(lines: lines, isSaving: model.memoryCard?.phase == .saving)
                        .frame(height: PopoverLayout.memoryCardHeight(lines), alignment: .top)
                        .padding(.top, Tokens.Metric.panelListPadTop)
                }
            }
            .frame(width: Tokens.Metric.contentWidth, alignment: .leading)
        }
    }
}

extension PopoverView {

    /// The answer's content height, capped at 50 % of the anchor screen's
    /// `visibleFrame`; past the cap it scrolls and the window stops growing
    /// (DESIGN §6.5, PLAN §4.8).
    var resultAreaIdealHeight: CGFloat {
        let cap = model.state == .act ? PopoverLayout.actConversationResultCap(model) : model.resultAreaMaxHeight
        return min(max(resultContentHeight, Tokens.Metric.statusLineHeight), cap)
    }
}
