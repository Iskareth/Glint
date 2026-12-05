//  ConversationView.swift — the conversation in the grown card (M10a lane
//  P2; the plan's §1 step 5; DESIGN decisions 323–326).
//
//  The whole conversation scrolls: every exchange of the popover
//  (`SessionModel.exchanges`), the latest at the top of the view and older
//  ones above it, faded until scrolled to, with `Latest ↓` while the view is
//  away from the latest. Each exchange opens with a quiet `YOU` line — what
//  was sent, on one line, and a small thumbnail when a screenshot went (␣ or
//  a click shows it larger) — then its answer. A continued conversation
//  opens with `2 earlier left out`, quiet.
//
//  **The keys act on the latest exchange only** (`ExchangeRules.actsOn`):
//  ⏎, ⌘C and ⌘R never reach an older one scrolled into view, and the
//  latest's answer is the live `ResultTextStore` — the same text view, the
//  same selection, the same VoiceOver value as before. An earlier answer is
//  `Text(verbatim:)`: characters, never parsed as markdown, no link to
//  activate, selectable to copy by hand. Text is white and the quiet grey,
//  and **nothing is drawn behind it** (the owner's 2026-11-23 call).
//
//  Lane C's working line and act card sit where the status line and the act
//  card sit today: `status` in place of the latest answer until its first
//  word, `body` below it. The footer — `⏎ Replace · ⌘⏎ Insert · esc`, as
//  `Copy.footerParts` says it — sits under the scrolling part. The shell
//  (lane P1) gives the view its width and the latest answer's height
//  (`answerHeight`), and is told the answer's content height.

import AppKit
import GlintCore
import SwiftUI

public struct ConversationView<Status: View, Body: View>: View {
    @Bindable private var model: SessionModel
    private let router: PopoverKeyRouter
    /// The latest answer's height: its content, capped by the shell's
    /// arithmetic (`resultAreaIdealHeight` today).
    private let answerHeight: CGFloat
    private let onAnswerContentHeight: (CGFloat) -> Void
    private let status: () -> Status
    private let latestBody: () -> Body

    @State private var latestDistance: CGFloat = 0

    public init(
        model: SessionModel,
        router: PopoverKeyRouter,
        answerHeight: CGFloat,
        onAnswerContentHeight: @escaping (CGFloat) -> Void,
        @ViewBuilder status: @escaping () -> Status,
        @ViewBuilder latestBody: @escaping () -> Body
    ) {
        _model = Bindable(model)
        self.router = router
        self.answerHeight = answerHeight
        self.onAnswerContentHeight = onAnswerContentHeight
        self.status = status
        self.latestBody = latestBody
    }

    private var scale: TextScale { model.textScale }
    /// What the card draws (`ConversationViewRules.drawnExchanges`): the
    /// session's exchanges, and an act's — or an error's with none yet —
    /// standing on its words, so its body always has a latest to stand
    /// under (M10a lane P1).
    private var drawn: [Exchange] { ConversationViewRules.drawnExchanges(model) }
    private var scrolledToEarlier: Bool {
        ConversationViewRules.showsLatestButton(distance: latestDistance, exchangeCount: drawn.count)
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { scroller in
                ScrollView(.vertical) {
                    VStack(alignment: .leading, spacing: ConversationViewRules.exchangeGap) {
                        if let earlier = model.earlierLeftOutLine {
                            Text(verbatim: earlier)
                                .font(.system(size: ConversationViewRules.captionSize(scale)))
                                .foregroundStyle(ConversationInk.secondary)
                                .frame(height: ConversationViewRules.earlierLineHeight(scale), alignment: .leading)
                                .padding(.horizontal, ConversationViewRules.textInset)
                                .accessibilityLabel(earlier)
                        }
                        ForEach(drawn) { exchange in
                            exchangeView(exchange)
                                .id(exchange.id)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    // Inside the clip, so the answer's focus ring — and card
                    // B's buttons' — is drawn whole (the seam's finding 7,
                    // as the lists do; M10a lane P1).
                    .padding(ScrolledRowRing.room)
                }
                // The content stays where it was: the room is outside it.
                .padding(.horizontal, -ScrolledRowRing.room)
                .coordinateSpace(name: Self.space)
                .scrollIndicators(.never)
                .onPreferenceChange(LatestTopKey.self) { latestDistance = $0 }
                .onChange(of: drawn.last?.id) { _, latest in
                    // A new exchange scrolls to the top of the view.
                    guard let latest else { return }
                    scroller.scrollTo(latest, anchor: .top)
                }
                .onAppear {
                    if let latest = drawn.last?.id { scroller.scrollTo(latest, anchor: .top) }
                }
                .overlay(alignment: .bottomTrailing) {
                    if scrolledToEarlier, let latest = drawn.last?.id {
                        LatestButton(scale: scale) {
                            withAnimation(Tokens.Motion.quick(reduceMotion: false)) {
                                scroller.scrollTo(latest, anchor: .top)
                            }
                        }
                        .transition(.opacity)
                    }
                }
            }
            footer
        }
        .accessibilityElement(children: .contain)
    }

    // MARK: An exchange

    @ViewBuilder
    private func exchangeView(_ exchange: Exchange) -> some View {
        let isLatest = ConversationViewRules.isLatest(exchange, in: drawn)
        VStack(alignment: .leading, spacing: 6) {
            YouLine(exchange: exchange, screenshot: ConversationViewRules.sentScreenshot(of: exchange, in: model),
                    scale: scale, isFocused: isLatest && model.focus == .sentScreenshot,
                    onScreenshot: { model.toggleEnlargedScreenshot(exchange.id) })
                .padding(.horizontal, ConversationViewRules.textInset)
            if model.enlargedScreenshot == exchange.id,
               let screenshot = ConversationViewRules.sentScreenshot(of: exchange, in: model)
            {
                EnlargedScreenshot(screenshot: screenshot, onClose: { model.toggleEnlargedScreenshot(exchange.id) })
                    .padding(.horizontal, ConversationViewRules.textInset)
            }
            if isLatest {
                latest
            } else {
                EarlierAnswer(exchange: exchange, scale: scale)
                    .padding(.horizontal, ConversationViewRules.textInset)
            }
        }
        .opacity(ConversationViewRules.opacity(isLatest: isLatest, scrolledToEarlier: scrolledToEarlier))
        .background {
            if isLatest {
                GeometryReader { proxy in
                    Color.clear.preference(key: LatestTopKey.self,
                                           value: proxy.frame(in: .named(Self.space)).minY)
                }
            }
        }
    }

    /// The latest exchange's body: the status line (lane C's working line)
    /// until its first word, the live answer, then whatever the shell hosts
    /// below it — the act card, an error row, ⌘S's card.
    @ViewBuilder
    private var latest: some View {
        if model.showsStatusLine {
            status()
        }
        if model.hasResultArea {
            ResultTextView(store: model.result, accessibilityHelp: model.spokenKeys,
                           onContentHeightChange: onAnswerContentHeight)
                .frame(minHeight: 0, idealHeight: answerHeight, maxHeight: answerHeight)
                .focusRing(RoundedRectangle(cornerRadius: Tokens.Shape.popoverRadius, style: .continuous),
                           isFocused: model.focus == .result)
                .accessibilityLabel(Copy.AXLabel.result)
                .accessibilityValue(model.result.text)
                .onAppear { styleAnswer() }
                .onChange(of: scale) { _, _ in styleAnswer() }
        }
        latestBody()
    }

    private func styleAnswer() {
        model.result.textScale = scale
        model.result.ink = ConversationInk.primaryNS
    }

    // MARK: The footer

    @ViewBuilder
    private var footer: some View {
        if let parts = model.footerParts, model.state != .prompt {
            if model.showsStopControl {
                ConversationStop(parts: parts, scale: scale, isFocused: model.focus == .stopButton,
                                 action: { router.perform(.interrupt) })
            } else {
                ConversationFooter(parts: parts, scale: scale)
                    .padding(.horizontal, ConversationViewRules.textInset)
            }
        }
    }

    static var space: String { "glint.conversation" }
}

/// The latest exchange's top, in the scroll view's space.
private struct LatestTopKey: PreferenceKey {
    static let defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) { value = nextValue() }
}

// MARK: - The pieces

/// `YOU` and what was sent, quiet, on one line; a small thumbnail when a
/// screenshot went with it.
struct YouLine: View {
    let exchange: Exchange
    let screenshot: SentScreenshot?
    let scale: TextScale
    /// Tab reached the latest exchange's thumbnail (M10a lane P1).
    var isFocused = false
    let onScreenshot: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            Text(verbatim: Copy.Conversation.you)
                .font(.system(size: ConversationViewRules.captionSize(scale), weight: .semibold))
                .tracking(0.6)
                .accessibilityHidden(true)
            if let line = ConversationViewRules.youLine(exchange) {
                Text(verbatim: line)
                    .font(.system(size: PopoverLayout.scaled(12.5, by: scale)))
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer(minLength: 0)
            if let screenshot {
                ScreenshotThumbnail(screenshot: screenshot, side: ConversationViewRules.thumbnailSize(scale),
                                    isFocused: isFocused, action: onScreenshot)
            }
        }
        .foregroundStyle(ConversationInk.secondary)
        .frame(height: ConversationViewRules.youRowHeight(scale))
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Copy.Conversation.youLabel)
        // The prompt as it was sent — line breaks kept, never truncated —
        // and the other engine said apart, as the sent-prompt row said them
        // (DESIGN §10; M10a lane P1 moved the rule here with the row's job).
        .accessibilityValue(exchange.prompt)
        .accessibilityHint(Copy.AXLabel.sentPromptHint(engineNote: exchange.engineNote) ?? "")
    }
}

/// A sent screenshot, small: drawn from its bytes in memory, never a file;
/// what it says is what its exchange's manifest says went.
struct ScreenshotThumbnail: View {
    let screenshot: SentScreenshot
    let side: CGFloat
    var isFocused = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if let image = NSImage(data: screenshot.pixels.thumbnailData) {
                    Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
                } else {
                    Image(systemName: "photo")
                }
            }
            .frame(width: side * 1.5, height: side)
            .clipShape(RoundedRectangle(cornerRadius: 3, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 3, style: .continuous)
                .strokeBorder(ConversationInk.rule, lineWidth: 0.5))
            .focusRing(RoundedRectangle(cornerRadius: 3, style: .continuous), isFocused: isFocused)
        }
        .buttonStyle(.plain)
        .help(Copy.SentScreenshot.detail(screenshot.sent))
        .accessibilityLabel(Copy.SentScreenshot.label)
        .accessibilityValue(Copy.SentScreenshot.detail(screenshot.sent))
        .accessibilityHint(Copy.SentScreenshot.hint)
    }
}

/// The screenshot, larger, under its `YOU` line; a click shows it small.
struct EnlargedScreenshot: View {
    let screenshot: SentScreenshot
    let onClose: () -> Void

    var body: some View {
        Button(action: onClose) {
            if let image = NSImage(data: screenshot.pixels.thumbnailData) {
                Image(nsImage: image)
                    .resizable()
                    .aspectRatio(contentMode: .fit)
                    .frame(maxWidth: .infinity, maxHeight: ConversationViewRules.enlargedMaxHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(Copy.SentScreenshot.label)
        .accessibilityValue(Copy.SentScreenshot.detail(screenshot.sent))
        .accessibilityHint(Copy.Conversation.screenshotClose)
    }
}

/// An earlier exchange's answer: inert characters, selectable, read-only.
struct EarlierAnswer: View {
    let exchange: Exchange
    let scale: TextScale

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: exchange.answer)
                .font(.system(size: ConversationViewRules.answerFont(scale).pointSize))
                .lineSpacing(PopoverLayout.scaled(Tokens.Typography.resultLineSpacing, by: scale))
                .foregroundStyle(ConversationInk.primary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            if exchange.outcome == .failed {
                Text(verbatim: Copy.Conversation.didNotFinish)
                    .font(.system(size: ConversationViewRules.captionSize(scale)))
                    .foregroundStyle(ConversationInk.secondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Copy.Conversation.earlierAnswerLabel)
        .accessibilityValue(exchange.answer)
    }
}

/// `Latest ↓`: back to the latest exchange's top.
struct LatestButton: View {
    let scale: TextScale
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Text(verbatim: Copy.Field.latest)
                .font(.system(size: ConversationViewRules.captionSize(scale), weight: .medium))
                .foregroundStyle(ConversationInk.primary)
                .padding(.horizontal, 8)
                .frame(height: ConversationViewRules.youRowHeight(scale))
                .overlay(Capsule().strokeBorder(ConversationInk.rule, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .padding(6)
        .accessibilityLabel(Copy.Field.latestLabel)
    }
}

/// The footer's runs, keys and prose, quiet, scaled.
struct ConversationFooter: View {
    let parts: [Copy.FooterPart]
    let scale: TextScale

    static func text(_ parts: [Copy.FooterPart], scale: TextScale) -> Text {
        let size = ConversationViewRules.captionSize(scale)
        return parts.reduce(Text(verbatim: "")) { accumulated, part in
            switch part {
            case let .key(glyph): accumulated + Text(verbatim: glyph).font(.system(size: size, weight: .medium))
            case let .text(value): accumulated + Text(verbatim: value).font(.system(size: size))
            }
        }
    }

    var body: some View {
        Self.text(parts, scale: scale)
            .foregroundStyle(ConversationInk.secondary)
            .lineLimit(1)
            .truncationMode(.tail)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: ConversationViewRules.footerHeight(scale))
            // The answer's help says the keys in words (`spokenKeys`).
            .accessibilityHidden(true)
    }
}

/// Streaming's `esc Stop`, as a control, where it is today.
struct ConversationStop: View {
    let parts: [Copy.FooterPart]
    let scale: TextScale
    let isFocused: Bool
    let action: () -> Void

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Shape.contextToggleRadius, style: .continuous)
        HStack(spacing: 0) {
            Button(action: action) {
                ConversationFooter.text(parts, scale: scale)
                    .foregroundStyle(ConversationInk.secondary)
                    .lineLimit(1)
                    .padding(.horizontal, Tokens.Metric.chipPadH)
                    .frame(height: PopoverLayout.scaledRow(Tokens.Shape.stopControlHeight, by: scale))
                    .focusRing(shape, isFocused: isFocused)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(Copy.AXLabel.stop)
            Spacer(minLength: 0)
        }
        .frame(height: ConversationViewRules.footerHeight(scale))
    }
}

// MARK: - The defaults for the slots

/// Today's status line — `Thinking…`, or what a turn waits for — quiet and
/// scaled: what the latest exchange shows until its first word when the
/// shell hosts nothing of lane C's there.
public struct ConversationStatusLine: View {
    private let text: String
    private let scale: TextScale

    public init(text: String, scale: TextScale) {
        self.text = text
        self.scale = scale
    }

    public var body: some View {
        Text(verbatim: text)
            .font(.system(size: ConversationViewRules.answerFont(scale).pointSize))
            .foregroundStyle(ConversationInk.secondary)
            .lineLimit(1)
            .frame(maxWidth: .infinity, minHeight: PopoverLayout.scaledRow(Tokens.Metric.statusLineHeight, by: scale),
                   alignment: .leading)
            .accessibilityLabel(text)
    }
}

public extension ConversationView where Status == ConversationStatusLine, Body == EmptyView {
    /// The conversation with today's status line and nothing below the
    /// latest answer.
    init(model: SessionModel, router: PopoverKeyRouter, answerHeight: CGFloat,
         onAnswerContentHeight: @escaping (CGFloat) -> Void)
    {
        self.init(model: model, router: router, answerHeight: answerHeight,
                  onAnswerContentHeight: onAnswerContentHeight,
                  status: { ConversationStatusLine(text: model.statusLine, scale: model.textScale) },
                  latestBody: { EmptyView() })
    }
}
