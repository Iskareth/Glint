//  CardBViews.swift — card B's parts (M10a lane C; the motion study's card B,
//  "labelled"; DESIGN decisions 330–334).
//
//  No box: card B hangs on a monochrome rule at its leading edge (`ActRuled`).
//  An eyebrow, `Needs your OK`; the connection's badge and the question; the
//  call's fixed facts as locked chips; its editable fields as boxes; Cancel as
//  text, Always allow outlined, and **Approve — the one white button**, the
//  light sweeping its word left to right (`ApproveShimmer`), a still sheen
//  under Reduce Motion, still while the panel is hidden. Once decided it folds
//  into one flat line that opens (`ActFoldRow`). Every part is framed at the
//  height `PopoverLayout` counts it at, and every colour is a grey.
//
//  The card's view says when it is on screen (`ActCardSightingAnchor`), and
//  ⌘⏎ is held to it (`ActCardSighting`, THREAT-MODEL T24).

import AppKit
import GlintCore
import SwiftUI

// MARK: - The rule

/// Card B's content on its rule: the rule at the leading edge, the content
/// `actRuleGap` inside it, the whole the content width.
struct ActRuled<Content: View>: View {
    let rule: Color
    @ViewBuilder let content: Content

    var body: some View {
        content
            .frame(width: PopoverLayout.actRuledWidth, alignment: .leading)
            .padding(.leading, PopoverLayout.actRuleWidth + PopoverLayout.actRuleGap)
            .overlay(alignment: .leading) {
                Rectangle().fill(rule)
                    .frame(width: PopoverLayout.actRuleWidth)
                    .accessibilityHidden(true)
            }
            .frame(width: Tokens.Metric.contentWidth, alignment: .leading)
    }
}

// MARK: - The head

/// `Needs your OK`: small, spaced, quiet.
struct ActEyebrowRow: View {
    let text: String
    let width: CGFloat

    var body: some View {
        Text(verbatim: text)
            .font(Tokens.Typography.context)
            .textCase(.uppercase)
            .tracking(0.8)
            .foregroundStyle(CardInk.secondary)
            .lineLimit(1)
            .frame(width: width, height: PopoverLayout.actEyebrowHeight, alignment: .topLeading)
    }
}

/// The connection's badge: its letter in a small rounded square, grey.
struct ActBadgeView: View {
    let letters: String
    let side: CGFloat

    var body: some View {
        Text(verbatim: letters)
            .font(.system(size: (side * 0.55).rounded(), weight: .semibold))
            .foregroundStyle(CardInk.primary)
            .frame(width: side, height: side)
            .background {
                RoundedRectangle(cornerRadius: side * 0.27, style: .continuous)
                    .fill(Color.white.opacity(0.10))
            }
            .overlay {
                RoundedRectangle(cornerRadius: side * 0.27, style: .continuous)
                    .strokeBorder(Color.white.opacity(0.16), lineWidth: 1)
            }
            .accessibilityHidden(true)
    }
}

/// The badge and the question, wrapped whole beside it.
struct ActRequestRow: View {
    let title: String
    let badge: String
    let width: CGFloat

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: PopoverLayout.actBadgeGap) {
            ActBadgeView(letters: badge, side: PopoverLayout.actBadgeSide)
            Text(verbatim: title)
                .fontWeight(.semibold)
                .font(Tokens.Typography.result)
                .foregroundStyle(CardInk.primary)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: PopoverLayout.actRequestTitleWidth(in: width), alignment: .leading)
        }
        .frame(width: width, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .combine)
    }
}

// MARK: - A locked chip

/// A fixed fact: the lock, the call's own key and its value, wrapped whole in
/// a chip that hugs its words. It changes only by asking Claude.
struct ActLockedChip: View {
    let name: String
    let value: String
    let width: CGFloat
    /// The stretches of `value` to mark (`ActMarks`): a ChatGPT step's
    /// findings. None on every Claude card.
    var marks: [Range<String.Index>] = []
    /// The engine the hint names.
    var engine: EngineID = .claude

    /// The value as one run, its marks on a light ground in the body ink:
    /// marked by weight and ground, never a hue (M10a).
    private var valueText: Text {
        guard !marks.isEmpty else { return Text(verbatim: value).foregroundStyle(CardInk.primary) }
        var attributed = AttributedString(value)
        attributed.foregroundColor = CardInk.primary
        for range in marks {
            guard let low = AttributedString.Index(range.lowerBound, within: attributed),
                  let high = AttributedString.Index(range.upperBound, within: attributed) else { continue }
            attributed[low ..< high].backgroundColor = Color.white.opacity(0.22)
            attributed[low ..< high].underlineStyle = .single
        }
        return Text(attributed)
    }

    /// The chip's words and lock, padded, before it is framed at the height
    /// `PopoverLayout` counts — what the drawn-as-counted tests measure, so a
    /// value cut short shows there (the M10a review's gate-4).
    var drawn: some View {
        HStack(alignment: .firstTextBaseline, spacing: PopoverLayout.actChipLockGap) {
            Image(systemName: "lock.fill")
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(CardInk.secondary)
                .frame(width: PopoverLayout.actChipLockWidth)
                .accessibilityHidden(true)
            (Text(verbatim: name).foregroundStyle(CardInk.secondary)
                + Text(verbatim: PopoverLayout.actFrozenGap)
                + valueText)
                .font(Tokens.Typography.result)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: PopoverLayout.actChipTextWidth(name: name, value: value, width: width), alignment: .leading)
        }
        .padding(.horizontal, PopoverLayout.actChipPadH)
        .padding(.vertical, PopoverLayout.actChipPadV)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Shape.listRowRadius, style: .continuous)
        drawn
            .frame(height: PopoverLayout.actChipHeight(name: name, value: value, width: width), alignment: .top)
        .background(shape.fill(Color.white.opacity(0.05)))
        .overlay(shape.strokeBorder(Tokens.Palette.hairline, lineWidth: 1))
        .help(engine == .claude ? Copy.Cards.lockedFactHint : Copy.Cards.lockedFactHint(engine))
        .frame(width: width, alignment: .topLeading)
        .frame(maxHeight: .infinity, alignment: .top)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Copy.Cards.lockedFactLabel(name, value))
        .accessibilityHint(engine == .claude ? Copy.Cards.lockedFactHint : Copy.Cards.lockedFactHint(engine))
    }
}

// MARK: - The buttons

/// Approve: **the one white button**, its word carrying Glint's light. No
/// default button anywhere on the card (`default_to_no`): it is pressed by
/// the pointer, by ⏎ or ␣ when Tab has focused it, or by ⌘⏎ — one press, held
/// to the same rule by App (`ActRules.keyMayCommit` after `ActCardSighting`).
struct ApproveButton: View {
    let title: String
    let key: String
    let isEnabled: Bool
    let isFocused: Bool
    let action: () -> Void

    @State private var isHovering = false
    /// When the button came on screen: the shimmer's clock.
    @State private var shownAt = Date()
    @Environment(\.glintOnScreen) private var onScreen

    var body: some View {
        DesignContextBox { design in
            Button(action: action) {
                HStack(spacing: 5) {
                    ApproveWord(title: title,
                                isMoving: ApproveShimmer.isMoving(reduceMotion: design.reduceMotion,
                                                                  isEnabled: isEnabled, onScreen: onScreen),
                                stillSheen: design.reduceMotion && isEnabled, since: shownAt)
                    Text(verbatim: key)
                        .font(Tokens.Typography.chip)
                        .foregroundStyle(Color(glass: ApproveShimmer.keyInk))
                }
            }
            .buttonStyle(ApproveButtonStyle(isFocused: isFocused, isHovering: isHovering && isEnabled, design: design))
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { isHovering = $0 }
            .onAppear { shownAt = Date() }
            .accessibilityLabel(title)
            .accessibilityHint(Copy.Cards.approveHint)
        }
    }
}

/// Approve's word: near-black on the white, with the light passing left to
/// right while it moves; a still sheen under Reduce Motion; plain otherwise.
struct ApproveWord: View {
    let title: String
    let isMoving: Bool
    let stillSheen: Bool
    let since: Date

    private var word: Text {
        Text(verbatim: title).font(Tokens.Typography.chip).fontWeight(.semibold)
    }

    var body: some View {
        // The clock runs only while the light moves: never under Reduce
        // Motion, on a button that takes no press, or in a hidden panel
        // (`ApproveShimmer.isMoving`; `MotionBudgetGrepTests`).
        TimelineView(.animation(minimumInterval: nil, paused: !isMoving)) { context in
            if isMoving {
                word.foregroundStyle(Color(glass: ApproveShimmer.ink))
                    .overlay {
                        if let centre = ApproveShimmer.centre(elapsed: context.date.timeIntervalSince(since)) {
                            word.foregroundStyle(Color(glass: ApproveShimmer.bandCentre))
                                .mask {
                                    LinearGradient(stops: ApproveShimmer.bandStops(centre: centre).map {
                                        Gradient.Stop(color: .black.opacity($0.opacity), location: $0.location)
                                    }, startPoint: .leading, endPoint: .trailing)
                                }
                        }
                    }
            } else {
                still
            }
        }
    }

    @ViewBuilder private var still: some View {
        if stillSheen {
            word.foregroundStyle(LinearGradient(stops: [
                .init(color: Color(glass: ApproveShimmer.ink), location: 0),
                .init(color: Color(glass: ApproveShimmer.stillCentre), location: 0.5),
                .init(color: Color(glass: ApproveShimmer.ink), location: 1),
            ], startPoint: .leading, endPoint: .trailing))
        } else {
            word.foregroundStyle(Color(glass: ApproveShimmer.ink))
        }
    }
}

/// The white button's fill, its press and its ring.
struct ApproveButtonStyle: ButtonStyle {
    let isFocused: Bool
    let isHovering: Bool
    let design: DesignContext

    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: Tokens.Shape.buttonRadius, style: .continuous)
        let fill = configuration.isPressed ? ApproveShimmer.fillPressed
            : isHovering ? ApproveShimmer.fillHover : ApproveShimmer.fill
        configuration.label
            .padding(.horizontal, Tokens.Metric.chipPadH)
            .frame(minHeight: Tokens.Shape.buttonHeight)
            .background(shape.fill(Color(glass: fill)))
            .overlay {
                if let width = design.controlBorderWidth { shape.strokeBorder(Tokens.Palette.hairline, lineWidth: width) }
            }
            .focusRing(shape, isFocused: isFocused)
            .scaleEffect(configuration.isPressed
                ? Tokens.Motion.scale(Tokens.Motion.pressScale, reduceMotion: design.reduceMotion) : 1)
            .animation(Tokens.Motion.press(reduceMotion: design.reduceMotion), value: configuration.isPressed)
            .animation(Tokens.Motion.quick(reduceMotion: design.reduceMotion), value: isHovering)
    }
}

/// Cancel as text, and Always allow outlined: quiet buttons beside the white
/// one, each with the luminance ring when Tab reaches it.
struct CardQuietButton: View {
    enum Look { case text, outlined }

    let title: String
    let look: Look
    let isEnabled: Bool
    let isFocused: Bool
    let hint: String
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        DesignContextBox { design in
            let shape = RoundedRectangle(cornerRadius: Tokens.Shape.buttonRadius, style: .continuous)
            Button(action: action) {
                Text(verbatim: title)
                    .font(Tokens.Typography.chip)
                    .foregroundStyle(look == .text ? CardInk.secondary : CardInk.primary)
                    .padding(.horizontal, look == .text ? 6 : Tokens.Metric.chipPadH)
                    .frame(minHeight: Tokens.Shape.buttonHeight)
                    .background { if isHovering && isEnabled { shape.fill(Tokens.Palette.chipBackground) } }
                    .overlay { if look == .outlined { shape.strokeBorder(Tokens.Palette.hairline, lineWidth: 1) } }
                    .focusRing(shape, isFocused: isFocused)
                    .contentShape(shape)
            }
            .buttonStyle(.plain)
            .disabled(!isEnabled)
            .opacity(isEnabled ? 1 : 0.4)
            .onHover { isHovering = $0 }
            .animation(Tokens.Motion.quick(reduceMotion: design.reduceMotion), value: isHovering)
            .accessibilityLabel(title)
            .accessibilityHint(hint)
        }
    }
}

// MARK: - The fold

/// A decided card as one flat line: the glyph of how it ended, the badge,
/// the sentence, and a chevron that opens it to what the card held — read
/// only, every word. "May have happened" is the line itself, ⚠︎ at its weight.
struct ActFoldRow: View {
    let fold: ActFold
    /// The column inside the rule.
    let width: CGFloat
    /// A step's fold draws its own faint rule; the head's is the card's.
    let drawsRule: Bool
    /// Tab reached it (`FocusTarget.fold`, M10a lane P1): the luminance ring
    /// round its line, as on every other stop.
    var isFocused = false
    let onToggle: () -> Void

    var body: some View {
        if drawsRule {
            ActRuled(rule: CardInk.foldedRule) { content }
        } else {
            content
        }
    }

    private var content: some View {
        drawn.frame(width: width, height: PopoverLayout.actFoldHeight(fold, width: width), alignment: .topLeading)
    }

    /// The fold's line and — open — its details, each framed at its counted
    /// rows, before the whole is framed at `actFoldHeight`: what the
    /// drawn-as-counted tests measure, so a detail left out shows there.
    var drawn: some View {
        let symbol = PopoverLayout.actFoldSymbol(fold.kind)
        let row = Tokens.Metric.errorRowLineHeight
        let textWidth = PopoverLayout.actFoldTextWidth(fold.kind, in: width)
        let detailWidth = PopoverLayout.actFoldDetailWidth(fold.kind, in: width)
        return VStack(alignment: .leading, spacing: 0) {
            Button(action: onToggle) {
                HStack(alignment: .firstTextBaseline, spacing: 0) {
                    RowGlyph(symbolName: symbol, quietInk: CardInk.secondary, warningInk: CardInk.primary)
                        .frame(width: PopoverLayout.rowGlyphWidth(symbolName: symbol), alignment: .leading)
                    Spacer().frame(width: Tokens.Metric.glyphGap)
                    ActBadgeView(letters: fold.badge, side: PopoverLayout.actFoldBadgeSide)
                    Spacer().frame(width: PopoverLayout.actFoldBadgeGap)
                    Self.words(fold.text, ink: fold.kind == .notSent ? CardInk.secondary : CardInk.primary,
                               width: textWidth)
                    Spacer().frame(width: PopoverLayout.actFoldChevronGap)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(CardInk.secondary)
                        .rotationEffect(.degrees(fold.isOpen ? 90 : 0))
                        .frame(width: PopoverLayout.actFoldChevronWidth)
                        .accessibilityHidden(true)
                }
                // The 2 pt inside the line's counted rows, so the fold ends
                // where it is counted to (it ran 2 pt into the row below).
                .padding(.top, 2)
                .frame(width: width, height: CGFloat(PopoverLayout.textLines(fold.text, width: textWidth,
                                                                              maxLines: Int.max)) * row,
                       alignment: .topLeading)
                .contentShape(Rectangle())
                .focusRing(RoundedRectangle(cornerRadius: Tokens.Shape.buttonRadius, style: .continuous),
                           isFocused: isFocused)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(fold.text)
            .accessibilityValue(fold.isOpen ? Copy.Cards.foldOpen : Copy.Cards.foldClosed)
            .accessibilityHint(Copy.Cards.foldHint)
            if fold.isOpen {
                ForEach(Array(fold.details.enumerated()), id: \.offset) { _, detail in
                    Self.words(detail, ink: CardInk.secondary, width: detailWidth)
                        .textSelection(.enabled)
                        .frame(height: CGFloat(PopoverLayout.textLines(detail, width: detailWidth, maxLines: Int.max))
                            * row, alignment: .top)
                        .padding(.leading, PopoverLayout.actFoldTextLead(fold.kind))
                }
            }
        }
    }

    /// A fold's words as drawn — its line, or one detail — before they are
    /// framed at the rows `PopoverLayout` counts: wrapped whole, never cut.
    static func words(_ text: String, ink: Color, width: CGFloat) -> some View {
        Text(verbatim: text)
            .font(Tokens.Typography.result)
            .foregroundStyle(ink)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: .leading)
    }
}

// MARK: - The working line

/// While Claude works: what it is doing, with the working line's light over
/// the words (plain under Reduce Motion, still while a card waits), and the
/// reach sentence under it, whole (THREAT-MODEL T37).
struct ActWorkingLineView: View {
    let line: ActWorkingLine

    var body: some View {
        DesignContextBox { design in
            drawn(reduceMotion: design.reduceMotion)
                .frame(width: Tokens.Metric.contentWidth, height: PopoverLayout.actWorkingLineHeight(line),
                       alignment: .topLeading)
                .accessibilityElement(children: .combine)
        }
    }

    /// The line and its reach sentence, before the whole is framed at
    /// `actWorkingLineHeight`: what the drawn-as-counted tests measure, so a
    /// reach sentence left out, or taller than counted, shows there.
    func drawn(reduceMotion: Bool) -> some View {
        VStack(alignment: .leading, spacing: PopoverLayout.actReachGap) {
            ZStack(alignment: .leading) {
                Text(verbatim: line.text)
                    .font(Tokens.Typography.result)
                    .foregroundStyle(CardInk.secondary)
                if line.isLive, Tokens.Motion.Loop.workingLine.period(reduceMotion: reduceMotion) != nil {
                    TextGlint(text: line.text).accessibilityHidden(true)
                }
            }
            .lineLimit(1)
            .frame(width: Tokens.Metric.contentWidth, height: Tokens.Metric.statusLineHeight, alignment: .leading)
            if let reach = line.reach {
                Self.reachWords(reach)
            }
        }
    }

    /// The reach sentence as drawn: `type.context`, wrapped whole.
    static func reachWords(_ reach: String) -> some View {
        Text(verbatim: reach)
            .font(Tokens.Typography.context)
            .foregroundStyle(CardInk.secondary)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: Tokens.Metric.contentWidth, alignment: .leading)
    }
}

// MARK: - On screen

/// The height the layout gives the conversation's scroll view once the
/// panel has come to rest (`PopoverLayout.settledConversationViewport`: the
/// plan, less what a placement pinned near the screen's edge cannot grant),
/// published by the popover's card on its conversation (`PopoverView`) for
/// card B's on-screen anchor, so a conversation the growing panel squeezes
/// for a moment is not taken for a whole view, and one squeezed for good
/// still is (`ActCardSighting.isOnScreen`; THREAT-MODEL T24; DESIGN
/// decisions 333, 337). Nil anywhere else.
struct GlintConversationViewportKey: EnvironmentKey {
    static let defaultValue: CGFloat? = nil
}

extension EnvironmentValues {
    var glintConversationViewport: CGFloat? {
        get { self[GlintConversationViewportKey.self] }
        set { self[GlintConversationViewportKey.self] = newValue }
    }
}

/// Says when the card it sits behind is on screen, and when it leaves
/// (`ActCardSighting.isOnScreen`): its panel is on screen
/// (`glintOnScreen`), it is in a visible window, and as much of it as can be
/// shows through everything it is drawn in (`Anchor.sight(of:)`) — every
/// scroll view, the popover itself inside its shadow margin, the window —
/// **and on the displays**: a popover dragged past a display's edge keeps
/// the part beyond it in a window that still shows, so what shows is cut to
/// the displays' frames too, across its width as well as its height (the
/// M10a final review's G2; decision 338). It looks again whenever the frame
/// or bounds of any view above it changes — the panel growing on its spring,
/// a fold opening or closing above, a scroll — and when the window moves,
/// changes size, screen or occlusion, or the displays change, and once more
/// when that layout pass is over, so a card is seen to come and to go
/// (`ActCardSightingAnchorTests`, on the real popover). A new
/// card is scrolled into view once, so it is never asked about from out of
/// sight. Reports go out after the view update, and only when they change.
///
/// **Not `visibleRect`** (the M10a review's gate-1): from macOS 14 a view's
/// `clipsToBounds` is off by default, and `visibleRect` then reaches past the
/// view's own bounds to whatever its clipping ancestors leave on screen — a
/// card scrolled wholly away, or pushed out of the popover, read as a whole
/// viewport's height, on screen.
///
/// **A squeezed viewport is not a whole one** (`plannedViewport`): in the
/// popover the card scrolls in the conversation, which a panel still growing
/// squeezes to a sliver the card fills at once; the viewport counts at no
/// less than the height the layout gives it once the panel has come to rest
/// (`ActCardSighting.isOnScreen`, `PopoverView`'s `glintConversationViewport`).
struct ActCardSightingAnchor: NSViewRepresentable {
    let cardID: String
    let panelOnScreen: Bool
    /// The height the layout gives the scroll view the card is in — the
    /// conversation's, at the panel's settled height — or nil outside the
    /// popover's conversation.
    var plannedViewport: CGFloat?
    let report: @MainActor (String, Bool) -> Void

    func makeNSView(context _: Context) -> Anchor {
        Anchor()
    }

    func updateNSView(_ view: Anchor, context _: Context) {
        view.report = report
        view.panelOnScreen = panelOnScreen
        view.plannedViewport = plannedViewport
        view.cardID = cardID
        view.check()
    }

    static func dismantleNSView(_ view: Anchor, coordinator _: ()) {
        view.leave()
    }

    final class Anchor: NSView {
        var cardID = ""
        var panelOnScreen = false
        var plannedViewport: CGFloat?
        var report: (@MainActor (String, Bool) -> Void)?
        /// Whether a window is on screen at all: ordered in and not wholly
        /// covered. Only the tests stand in for it — their windows are never
        /// ordered in — and no source assigns it (`ActCardSightingAnchorTests`).
        var windowShows: @MainActor (NSWindow) -> Bool = { $0.isVisible && $0.occlusionState.contains(.visible) }
        /// The displays' frames, in screen points: where anything can show at
        /// all. Only the tests stand in for it — the Mac running them may have
        /// any displays — and no source assigns it (`ActCardSightingAnchorTests`).
        var displays: @MainActor () -> [CGRect] = { NSScreen.screens.map(\.frame) }
        private var reported: (id: String, onScreen: Bool)?
        private var revealed: String?
        private var observers: [NSObjectProtocol] = []
        /// The views above, as `observe()` last found them.
        private var observedChain: [ObjectIdentifier] = []
        private var recheckScheduled = false

        override func hitTest(_: NSPoint) -> NSView? { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            observe()
            check()
        }

        override func viewDidMoveToSuperview() {
            super.viewDidMoveToSuperview()
            observe()
            check()
        }

        override func layout() {
            super.layout()
            check()
        }

        override func setFrameSize(_ newSize: NSSize) {
            super.setFrameSize(newSize)
            check()
        }

        /// How much of `view` shows, in its own coordinates: its bounds cut
        /// to the bounds of every view it is drawn in — clipping or not, so a
        /// scroll view's viewport, the popover's hosting view (the panel
        /// inside its shadow margin) and the window each cut it — and the
        /// height of the tightest scroll viewport it is in, if any (a card
        /// taller than that shows at most a whole viewport). A view in no
        /// window shows nothing.
        ///
        /// With `displays`, what shows is cut to them as well: the part of
        /// the window past every display's edge shows nothing, however the
        /// window is ordered (G2). A part cut away at the side counts as much
        /// as one cut away at the top or bottom — what is left is counted as
        /// the height it would have at the card's full width — so a card
        /// whose Approve hangs past the right edge is not all shown.
        static func sight(of view: NSView, displays: [CGRect]? = nil)
            -> (visibleHeight: CGFloat, viewportHeight: CGFloat?)
        {
            guard let window = view.window else { return (0, nil) }
            var shown = view.bounds
            var viewport: CGFloat?
            var child = view
            while let parent = child.superview {
                shown = parent.convert(shown, from: child).intersection(parent.bounds)
                if shown.isNull || shown.isEmpty { return (0, viewport) }
                if let clip = parent as? NSClipView {
                    let height = view.convert(clip.bounds, from: clip).height
                    viewport = min(viewport ?? height, height)
                }
                child = parent
            }
            let height = view.convert(shown, from: child).height
            guard let displays else { return (height, viewport) }
            let onScreen = window.convertToScreen(child.convert(shown, to: nil))
            return (min(height, heightOnDisplays(onScreen, displays: displays)), viewport)
        }

        /// How much of `rect` the displays show, as the height that much of
        /// it would have at its full width: all of its height when it lies
        /// wholly on them — on one, or across two side by side — and less
        /// for every part past their edges, at the side or at the top or
        /// bottom. A display listed twice counts once.
        static func heightOnDisplays(_ rect: CGRect, displays: [CGRect]) -> CGFloat {
            guard rect.width > 0, rect.height > 0 else { return 0 }
            var counted: [CGRect] = []
            var area: CGFloat = 0
            for display in displays where !counted.contains(display) {
                counted.append(display)
                let piece = rect.intersection(display)
                if !piece.isNull { area += piece.width * piece.height }
            }
            return min(area, rect.width * rect.height) / rect.width
        }

        private func chain() -> [ObjectIdentifier] {
            var ids: [ObjectIdentifier] = []
            var view = superview
            while let current = view {
                ids.append(ObjectIdentifier(current))
                view = current.superview
            }
            return ids
        }

        /// Every view above — its frame and its bounds — and the window's size
        /// and occlusion. A frame: the panel growing on its spring moves the
        /// hosting view, a fold opening above moves the card's content. A
        /// bounds: a clip view's scroll, and SwiftUI's own content view, whose
        /// bounds move with what it lays out — closing a fold above moves its
        /// frame first and its bounds after, so a look at the frame change
        /// alone saw the card still away (measured).
        private func observe() {
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers = []
            observedChain = []
            guard let window else { return }
            observedChain = chain()
            let center = NotificationCenter.default
            var view = superview
            while let current = view {
                current.postsFrameChangedNotifications = true
                current.postsBoundsChangedNotifications = true
                for name in [NSView.frameDidChangeNotification, NSView.boundsDidChangeNotification] {
                    observers.append(center.addObserver(forName: name, object: current, queue: .main) { [weak self] _ in
                        MainActor.assumeIsolated { self?.moved() }
                    })
                }
                view = current.superview
            }
            for name in [NSWindow.didChangeOcclusionStateNotification, NSWindow.didResizeNotification,
                         NSWindow.didMoveNotification, NSWindow.didChangeScreenNotification]
            {
                observers.append(center.addObserver(forName: name, object: window, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.moved() }
                })
            }
            observers.append(center.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                                object: nil, queue: .main) { [weak self] _ in
                    MainActor.assumeIsolated { self?.moved() }
                })
        }

        /// Something above moved: look now, and once more when the layout
        /// pass it came in is over, in case the views between moved after it.
        private func moved() {
            check()
            guard !recheckScheduled else { return }
            recheckScheduled = true
            Self.afterThisPass { [weak self] in
                guard let self else { return }
                self.recheckScheduled = false
                self.check()
            }
        }

        /// `block` on the main run loop's next pass, in its common modes —
        /// after the view update or layout pass it was asked for in, a
        /// scroll's or a live resize's tracking included. A run-loop block,
        /// not the main queue's, so a nested run loop runs it too (the tests
        /// lay the popover out in one).
        static func afterThisPass(_ block: @escaping @MainActor () -> Void) {
            RunLoop.main.perform(inModes: [.common]) { MainActor.assumeIsolated { block() } }
        }

        func check() {
            guard !cardID.isEmpty else { return }
            // A view above was moved to another: watch the views it is in now.
            if window != nil, chain() != observedChain { observe() }
            if revealed != cardID, window != nil, !bounds.isEmpty {
                // A new card always scrolls into view — after this layout
                // pass, never inside it.
                revealed = cardID
                Self.afterThisPass { [weak self] in
                    guard let self else { return }
                    self.scrollToVisible(self.bounds)
                }
            }
            let onScreen: Bool
            if let window, windowShows(window), panelOnScreen {
                let sight = Self.sight(of: self, displays: displays())
                onScreen = ActCardSighting.isOnScreen(
                    visibleHeight: sight.visibleHeight, cardHeight: bounds.height,
                    viewportHeight: sight.viewportHeight, plannedViewportHeight: plannedViewport,
                    windowOnScreen: true
                )
            } else {
                onScreen = false
            }
            send(onScreen)
        }

        func leave() {
            send(false)
            for observer in observers { NotificationCenter.default.removeObserver(observer) }
            observers = []
            observedChain = []
        }

        private func send(_ onScreen: Bool) {
            let id = cardID
            if let reported, reported.id == id, reported.onScreen == onScreen { return }
            // A card that was never reported on screen has nothing to clear.
            if reported == nil, !onScreen { return }
            // A different card's leaving is said for the one that left.
            if let reported, reported.id != id, reported.onScreen { deliver(reported.id, false) }
            reported = (id, onScreen)
            deliver(id, onScreen)
        }

        private func deliver(_ id: String, _ onScreen: Bool) {
            guard let report else { return }
            Self.afterThisPass { report(id, onScreen) }
        }
    }
}
