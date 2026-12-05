//  LayoutMath.swift — the derived heights of DESIGN §6.5, as arithmetic.
//
//  DESIGN §6.5 ends with a table of derived popover heights ("Prompt with chips
//  and footer ≈ 149 pt", "Notice surface 40 pt", …) and marks it *verify against
//  measured metrics in M1*. This is the arithmetic half of that verification:
//  the sums are computed from the tokens, and the unit tests assert they equal
//  the documented numbers within the stated ±1 pt.
//
//  It is not the layout engine — SwiftUI stacks lay the popover out — but if a
//  token is edited to a value that no longer produces the documented popover,
//  the test fails before a reviewer has to measure a screenshot.

import AppKit
import CoreGraphics
import Foundation
import GlintCore

public enum PopoverLayout {
    /// The rows a layout is made of (M10a: the bare bar, the grown card, the
    /// notice surface and the card layout; DESIGN §6.5 as rewritten by
    /// decisions 314–319).
    ///
    /// **The bar** (Prompt) is its field alone, `SpotlightMetric.barHeight`
    /// tall with one line and 20 pt more a line to three (`capsuleLines`).
    /// Every other piece of Prompt is glass of its own, `pieceGap` apart: an
    /// inline notice and the unsent screenshot's preview above the bar, the
    /// open list, the history and the act footer below it.
    ///
    /// **The card** (Streaming, Result, Error, Act) is one glass: the corner
    /// row (the icons small, and Pin), the conversation — whose latest
    /// exchange is what the card is sized to, earlier ones scrolling above
    /// it — its footer, an inline notice, the preview, and the field at the
    /// bottom (`followUpCapsuleLines`), carried down from the bar.
    public struct Rows: Sendable, Equatable {
        // Prompt: the bar and its pieces.

        /// The bar's field lines; 0 when no bar is drawn.
        public var capsuleLines = 0
        /// An inline notice (no selection, capture failed): above the bar in
        /// Prompt, above the preview in the card. Alone, the notice surface.
        public var noticeRow = false
        /// The unsent screenshot's preview, above the bar or the card's field
        /// (`PopoverLayout.previewHeight`).
        public var previewRowHeight: CGFloat = 0
        /// The open list, as `SpotlightListLayout.height` counts it: below the
        /// bar against its trailing edge, or in the card under its corner.
        public var listHeight: CGFloat = 0
        /// The history's rows below the bar; at most `historyMaxVisibleRows`
        /// take height.
        public var historyRows = 0
        /// The history's group labels (`Pinned`, `Recent`).
        public var historyGroupLabels = 0
        /// What the field's words would do, under the bar, while they would
        /// act (`SessionModel.promptFooterParts`).
        public var promptFooter = false

        // The card.

        /// The conversation's card is drawn.
        public var card = false
        /// The corner row: the two icons small, and Pin.
        public var cornerRow = false
        /// `2 earlier left out` above the only exchange.
        public var earlierLine = false
        /// The latest exchange's `YOU` line.
        public var youLine = false
        /// The latest exchange's sent screenshot, shown larger under its line.
        public var enlargedScreenshotHeight: CGFloat = 0
        public var statusLine = false
        public var resultAreaHeight: CGFloat = 0
        public var errorSentenceLines = 0
        /// The error's button, below its sentence; in the card layout, its
        /// one button.
        public var button = false
        /// ⌘S's card's height (`PopoverLayout.memoryCardHeight`); 0 with none.
        public var memoryCardHeight: CGFloat = 0
        /// The Act state's line while there is no card (`actLineHeight`).
        public var actLineHeight: CGFloat = 0
        /// A bound act's Review card, capped (`actCardHeight`).
        public var actCardHeight: CGFloat = 0
        /// An act conversation's body but Claude's words, its gaps included
        /// (`actConversationHeight`).
        public var actConversationHeight: CGFloat = 0
        /// The Connect card's lines and buttons (`actConnectCardHeight`).
        public var actConnectCardHeight: CGFloat = 0
        /// The conversation's footer (`⏎ Replace · ⌘⏎ Insert · esc`, or Stop).
        public var footer = false
        /// The card's field lines, at its bottom; 0 with no field.
        public var followUpCapsuleLines = 0

        // The card layout (Engine missing): one sentence, one button.
        public var cardMessage = false

        /// Glint's text size: the bar, the conversation and the lists scale
        /// their rows by it (decision 306).
        public var textScale: TextScale = .standard

        public init() {}
    }

    /// Sums one layout, in points. `hairline` is kept for the callers that
    /// state the density they assume: no row of M10a's layout is a hairline
    /// — the glass's edge is a stroke drawn over it — so the sum is the same
    /// at either density, which `theWantedHeightDoesNotDependOnTheGrantAtEitherPixelDensity`
    /// holds.
    public static func height(of rows: Rows, hairline _: CGFloat = 0.5) -> CGFloat {
        let metric = Tokens.Metric.self
        let spotlight = SpotlightMetric.self
        if rows.cardMessage {
            return metric.topInset + metric.cardMessageRowHeight
                + (rows.button ? metric.buttonRowPadTop + metric.buttonRowHeight : 0) + metric.bottomInset
        }
        if rows.capsuleLines > 0 { return barLayoutHeight(rows) }
        guard rows.card else {
            // The notice surface: 10 + 20 + 10.
            return metric.topInset + (rows.noticeRow ? metric.noticeRowHeight : 0) + metric.bottomInset
        }
        var total = rows.cornerRow ? spotlight.cornerRowHeight : spotlight.cardTopInset
        total += conversationViewportHeight(rows)
        if rows.footer { total += ConversationViewRules.footerHeight(rows.textScale) }
        if rows.noticeRow { total += metric.noticeRowPadTop + metric.noticeRowHeight }
        if rows.previewRowHeight > 0 { total += metric.previewRowGap + rows.previewRowHeight }
        let fieldPart = rows.followUpCapsuleLines > 0
            ? spotlight.fieldPadTop + spotlight.barHeight(lines: rows.followUpCapsuleLines, scale: rows.textScale)
            : spotlight.cardBottomInset
        total += fieldPart
        // An open list sits under the corner, over the conversation, and the
        // card is at least tall enough to hold it above the field.
        if rows.listHeight > 0 {
            total = max(total, spotlight.cornerRowHeight + spotlight.listInCardGap + rows.listHeight
                + spotlight.pieceGap + fieldPart)
        }
        return total
    }

    /// The bar and its pieces, top to bottom (`PopoverView.barLayout`).
    static func barLayoutHeight(_ rows: Rows) -> CGFloat {
        let spotlight = SpotlightMetric.self
        var total: CGFloat = 0
        if rows.noticeRow { total += noticePieceHeight(rows.textScale) + spotlight.pieceGap }
        if rows.previewRowHeight > 0 { total += rows.previewRowHeight + 2 * spotlight.piecePadV + spotlight.pieceGap }
        total += spotlight.barHeight(lines: rows.capsuleLines, scale: rows.textScale)
        if rows.listHeight > 0 { total += spotlight.pieceGap + rows.listHeight }
        if rows.historyRows > 0 { total += spotlight.pieceGap + historyPieceHeight(rows) }
        if rows.promptFooter { total += spotlight.pieceGap + spotlight.promptFooterHeight }
        return total
    }

    /// The conversation's viewport: its latest exchange as `ConversationView`
    /// draws it — the `YOU` line, then each of the screenshot shown larger,
    /// the status line, the answer and the body below it, 6 pt apart
    /// (`ConversationViewRules.exchangeSpacing`) — and `2 earlier left out`
    /// above it when it is the only exchange. Earlier exchanges scroll above.
    static func conversationViewportHeight(_ rows: Rows) -> CGFloat {
        let scale = rows.textScale
        let spacing = ConversationViewRules.exchangeSpacing
        var total: CGFloat = 0
        if rows.earlierLine {
            total += ConversationViewRules.earlierLineHeight(scale) + ConversationViewRules.exchangeGap
        }
        total += ConversationViewRules.youRowHeight(scale)
        if rows.enlargedScreenshotHeight > 0 { total += spacing + rows.enlargedScreenshotHeight }
        if rows.statusLine { total += spacing + ConversationViewRules.statusRowHeight(scale) }
        if rows.resultAreaHeight > 0 { total += spacing + rows.resultAreaHeight }
        let body = latestBodyHeight(rows)
        if body > 0 { total += spacing + body }
        // The focus ring's room inside the scroll view's clip, top and
        // bottom (`ScrolledRowRing`).
        return total + 2 * ScrolledRowRing.room
    }

    /// The conversation's scroll view once the panel has come to rest: the
    /// planned viewport (`conversationViewportHeight`) less whatever of the
    /// popover's wanted height the panel's settled height does not grant —
    /// the conversation is the one compressible row, so it takes all of the
    /// shortfall (DESIGN §8.3 item 5). With no panel (`settledPanel` nil)
    /// the plan. Card B's on-screen rule counts a squeezed conversation as a
    /// whole view no smaller than this: a placement pinned near the screen's
    /// edge leaves it short for good, and a card taller than it still counts
    /// by filling it, while a panel still growing on its spring squeezes it
    /// only for a moment and a sliver of it counts for nothing (DESIGN
    /// decisions 333, 337; THREAT-MODEL T24; the M10a final review's G1).
    public static func settledConversationViewport(planned: CGFloat, wanted: CGFloat,
                                                   settledPanel: CGFloat?) -> CGFloat
    {
        guard let settledPanel else { return planned }
        return max(0, planned - max(0, wanted - settledPanel))
    }

    /// What the shell hosts below the latest answer (`PopoverView.latestBody`):
    /// an act conversation's parts, the bound act's line or card, the Connect
    /// card, the error row and its button, and ⌘S's card — each with the gap
    /// above it it had before M10a.
    static func latestBodyHeight(_ rows: Rows) -> CGFloat {
        let metric = Tokens.Metric.self
        var total = rows.actConversationHeight
        if rows.actLineHeight > 0 { total += metric.statusLinePadTop + rows.actLineHeight }
        if rows.actCardHeight > 0 { total += metric.resultAreaPadTop + rows.actCardHeight }
        if rows.actConnectCardHeight > 0 { total += metric.resultAreaPadTop + rows.actConnectCardHeight }
        if rows.errorSentenceLines > 0 {
            total += metric.errorRowPadTop
                + CGFloat(min(rows.errorSentenceLines, metric.errorRowMaxLines)) * metric.errorRowLineHeight
            if rows.button { total += metric.buttonRowPadTop + metric.buttonRowHeight }
        }
        if rows.memoryCardHeight > 0 { total += metric.panelListPadTop + rows.memoryCardHeight }
        return total
    }

    /// The named layouts of DESIGN §6.5's derived table (M10a).

    /// The bare bar: Prompt with nothing open, 48 pt.
    public static func bar() -> Rows {
        var rows = Rows()
        rows.capsuleLines = 1
        return rows
    }

    /// Nothing selected, no screenshot: the inline notice on its glass above
    /// the bar.
    public static func noSelection() -> Rows {
        var rows = bar()
        rows.noticeRow = true
        return rows
    }

    public static func noticeSurface() -> Rows {
        var rows = Rows()
        rows.noticeRow = true
        return rows
    }

    public static func card() -> Rows {
        var rows = Rows()
        rows.cardMessage = true
        rows.button = true
        return rows
    }

    /// Streaming before the first word: the `YOU` line, `Thinking…`, the
    /// Stop control and the field carried down to the card's bottom.
    public static func streamingThinking() -> Rows {
        var rows = Rows()
        rows.card = true
        rows.youLine = true
        rows.statusLine = true
        rows.footer = true
        rows.followUpCapsuleLines = 1
        return rows
    }

    /// The rows a session actually renders, so a caller that has no view can
    /// still ask how tall the popover will be.
    ///
    /// `PopoverPanelController` places the panel **before** SwiftUI has laid
    /// anything out, and DESIGN §8.3 decides below/above/beside from the content
    /// height: handing it a placeholder makes it place a 44 pt popover and then
    /// clamp the real one into whatever space that left. This is the height it
    /// asks for instead.
    ///
    /// It mirrors `PopoverView`, and `popoverLayoutRowsMatchTheRenderedPopover`
    /// and `theRowsAreTheRenderedPopoverAtEitherPixelDensity` keep the two
    /// honest.
    @MainActor
    public static func rows(for model: SessionModel, resultAreaHeight: CGFloat? = nil) -> Rows {
        var rows = Rows()
        rows.textScale = model.textScale
        switch model.state {
        case .notice:
            rows.noticeRow = model.noticeRow != nil
            return rows
        case .engineMissing:
            rows.cardMessage = true
            rows.button = true
            return rows
        default:
            break
        }
        rows.noticeRow = model.noticeRow != nil
        if model.showsPreviewRow, let attachment = model.attachment {
            rows.previewRowHeight = previewHeight(pixelWidth: attachment.pixelWidth,
                                                  pixelHeight: attachment.pixelHeight)
        }
        if model.showsList, let list = model.list {
            rows.listHeight = SpotlightListLayout.height(of: list, scale: model.textScale)
        }
        let lines = max(1, model.fieldLineCount)
        if model.state == .prompt {
            rows.capsuleLines = lines
            if model.showsHistory, let history = model.history {
                rows.historyRows = history.rows.count
                rows.historyGroupLabels = history.groupLabels.count
            }
            rows.promptFooter = model.promptFooterParts != nil
            return rows
        }

        rows.card = true
        rows.cornerRow = model.showsCornerRow
        let drawn = ConversationViewRules.drawnExchanges(model)
        rows.earlierLine = model.earlierLeftOutLine != nil && drawn.count == 1
        rows.youLine = true
        rows.enlargedScreenshotHeight = ConversationViewRules.enlargedHeightOfLatest(model)
        if model.capsulePlacement == .belowBody { rows.followUpCapsuleLines = lines }
        rows.statusLine = model.showsStatusLine
        if model.hasResultArea {
            // The floor `PopoverView` gives the area before the text view has
            // reported anything.
            let content = resultAreaHeight ?? Tokens.Metric.statusLineHeight
            let cap = model.state == .act ? actConversationResultCap(model) : model.resultAreaMaxHeight
            rows.resultAreaHeight = min(max(content, Tokens.Metric.statusLineHeight), cap)
        }
        if model.state == .error, let error = model.error {
            rows.errorSentenceLines = errorSentenceLines(error.sentence, symbolName: error.symbolName)
            rows.button = true
        }
        rows.memoryCardHeight = model.memoryCardLines.map(memoryCardHeight) ?? 0
        if model.showsActLine, let line = model.actLine { rows.actLineHeight = actLineHeight(line) }
        if model.actConversation == nil, model.actCardLines != nil, let card = model.actCard {
            rows.actCardHeight = actCardShownHeight(card, cap: model.resultAreaMaxHeight)
        }
        rows.actConversationHeight = actConversationHeight(model, resultAreaHeight: rows.resultAreaHeight)
        if let card = model.connectCardOnScreen, card.phase == .shown {
            rows.actConnectCardHeight = actConnectCardHeight(card)
        }
        rows.footer = model.footerParts != nil
        return rows
    }

    /// ⌘S's card (M9 lane M): its heading and quiet lines one list row each,
    /// and a warning or a sentence as the error row lays one out — up to two
    /// lines at the error row's width and line height — so a long reason is
    /// read whole, and the view frames each line with this same height.
    @MainActor
    public static func memoryCardLineHeight(_ line: MemoryCardLine) -> CGFloat {
        switch line {
        case .heading, .detail:
            Tokens.Metric.panelListRowHeight
        case let .warning(text):
            CGFloat(errorSentenceLines(text, symbolName: memoryWarningSymbol)) * Tokens.Metric.errorRowLineHeight
        case let .sentence(text):
            CGFloat(errorSentenceLines(text, symbolName: memorySentenceSymbol)) * Tokens.Metric.errorRowLineHeight
        }
    }

    @MainActor
    public static func memoryCardHeight(_ lines: [MemoryCardLine]) -> CGFloat {
        lines.reduce(0) { $0 + memoryCardLineHeight($1) }
    }

    /// The card's glyphs, named once for the view and the arithmetic.
    public static let memoryWarningSymbol = WarningMark.symbol
    public static let memorySentenceSymbol = "note.text"

    /// The preview row's height for a screenshot: aspect-fit to the content
    /// width, capped at `previewRowMaxHeight`, on whole points (L1).
    public static func previewHeight(pixelWidth: Int, pixelHeight: Int) -> CGFloat {
        guard pixelWidth > 0, pixelHeight > 0 else { return 0 }
        let fitted = Tokens.Metric.contentWidth * CGFloat(pixelHeight) / CGFloat(pixelWidth)
        return min(Tokens.Metric.previewRowMaxHeight, max(1, fitted.rounded(.up)))
    }

    /// The thumbnail's width for a screenshot: `thumbnailHeight` high, its
    /// aspect kept, at most `thumbnailMaxWidth` wide (L1).
    public static func thumbnailWidth(pixelWidth: Int, pixelHeight: Int) -> CGFloat {
        guard pixelWidth > 0, pixelHeight > 0 else { return Tokens.Metric.thumbnailHeight }
        let width = Tokens.Metric.thumbnailHeight * CGFloat(pixelWidth) / CGFloat(pixelHeight)
        return min(Tokens.Metric.thumbnailMaxWidth, max(1, width.rounded(.up)))
    }

    /// The glyph `ErrorPresentation` defaults to (DESIGN §6.5's error row).
    /// Mirrored here rather than read from the model type so the arithmetic has
    /// no dependency on it; `theErrorRowDefaultSymbolIsTheOneTheArithmeticUses`
    /// keeps the two equal.
    /// M10a: the monochrome warning, ⚠︎ at its weight (`WarningMark`).
    public static let defaultErrorSymbol = WarningMark.symbol

    /// The width the error row's sentence is actually laid out in.
    ///
    /// **Not** `contentWidth − rowGlyphSize − glyphGap`. An SF Symbol's rendered
    /// width is not its point size: measured on this machine at 13 pt,
    /// `exclamationmark.circle.fill` is 15 pt wide and
    /// `exclamationmark.triangle.fill` 17 pt, and an `HStack`'s trailing
    /// `Spacer` takes a few points more, so counting against 331 pt while the
    /// row lays the sentence out in ~323 pt rounds a two-line sentence down to
    /// one. `ErrorRow` pins the sentence to **this** width, so the count and
    /// the render cannot disagree at all — and because the width is derived
    /// from the glyph, the glyph plus the gap plus the sentence is never wider
    /// than `metric.contentWidth`.
    @MainActor
    public static func errorSentenceWidth(symbolName: String = defaultErrorSymbol) -> CGFloat {
        max(0, Tokens.Metric.contentWidth - rowGlyphWidth(symbolName: symbolName) - Tokens.Metric.glyphGap)
    }

    /// The width a one-line in-panel row gives its title (DESIGN §6.5: 22 pt,
    /// one line each): the content width, less the row's padding on both
    /// sides, its check-mark column — drawn on every row, clear when the row
    /// is not the choice — and the gap after it (`PanelRowView`). What's
    /// sent's sentences are written to fit it (`fitsPanelRow`).
    @MainActor
    public static var panelRowTitleWidth: CGFloat {
        max(0, Tokens.Metric.contentWidth - 2 * Tokens.Metric.chipPadH
            - rowGlyphWidth(symbolName: "checkmark") - Tokens.Metric.glyphGap)
    }

    /// Whether `text` fits an in-panel row's title at `type.result` without
    /// being cut at its tail.
    @MainActor
    public static func fitsPanelRow(_ text: String) -> Bool {
        let width = (text as NSString).size(withAttributes: [.font: Tokens.Typography.AppKitFont.result]).width
        return width <= panelRowTitleWidth
    }

    /// The rendered width of a row glyph at `metric.rowGlyphSize`, rounded up.
    ///
    /// Rounded **up** on purpose: the sentence is pinned to what is left, so
    /// over-reserving by a fraction of a point wraps the sentence a shade early
    /// and can never push the row past the content width.
    @MainActor
    static func rowGlyphWidth(symbolName: String) -> CGFloat {
        // At the weight it is drawn at: the warning's heavier glyph is the
        // wider one (`WarningMark`, M10a).
        let configuration = NSImage.SymbolConfiguration(
            pointSize: Tokens.Metric.rowGlyphSize, weight: WarningMark.weight(for: symbolName)
        )
        guard let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
        else {
            // A symbol that does not resolve draws nothing, but reserving the
            // widest plausible glyph only ever wraps the sentence early.
            return (Tokens.Metric.rowGlyphSize * 1.4).rounded(.up)
        }
        return image.size.width.rounded(.up)
    }

    /// How many lines the error row's sentence takes, capped at
    /// `metric.errorRowMaxLines` (DESIGN §6.5). Measured rather than assumed:
    /// a two-line sentence adds 20 pt, and a placement that did not know about
    /// it would give the popover 20 pt too little.
    ///
    /// The sentence is not a fixed set — `"Glint didn't paste — \(appName)
    /// didn't come back."` interpolates the source app's name — so the count
    /// has to be right for a sentence nobody has seen yet.
    @MainActor
    public static func errorSentenceLines(
        _ sentence: String,
        symbolName: String = defaultErrorSymbol
    ) -> Int {
        let available = errorSentenceWidth(symbolName: symbolName)
        guard available > 0 else { return 1 }
        let font = Tokens.Typography.AppKitFont.result
        let unbounded = CGFloat.greatestFiniteMagnitude
        let bounding = (sentence as NSString).boundingRect(
            with: CGSize(width: available, height: unbounded),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        )
        // The same line height the text is laid out on, not the font's bounding
        // box — they differ by ~1 pt, which is enough to round a one-line
        // sentence up to two.
        let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
        guard lineHeight > 0 else { return 1 }
        let lines = Int((bounding.height / lineHeight + 0.1).rounded(.down))
        return min(max(lines, 1), Tokens.Metric.errorRowMaxLines)
    }

    /// The height DESIGN §8.3 decides below / above / beside on.
    ///
    /// `contentHeight` is what the rows come to; `measured` is the last height
    /// SwiftUI reported, which the panel controller keeps for the life of the
    /// app. That last height is a **floor** in exactly one case — a session
    /// that carries a result area, where the arithmetic knows only the
    /// `statusLineHeight` placeholder and the real area can be several hundred
    /// points. Everywhere else it is a leftover: a fresh Prompt that took the
    /// `max` with it was placed for the previous Result's ~567 pt and opened
    /// above the selection, or beside it, before shrinking to 149 pt.
    public static func placementHeight(
        contentHeight: CGFloat,
        measured: CGFloat,
        hasResultArea: Bool
    ) -> CGFloat {
        max(contentHeight, hasResultArea ? measured : 0, SpotlightMetric.barHeight)
    }

    /// Whether the panel may come down to a lower height it has been asked for.
    ///
    /// During Streaming the window grows only, so the text under the pointer
    /// does not jump (DESIGN §4.2, §7.1); a turn boundary is the one exception
    /// that rule was written with. Decision 61 adds a second: the follow-up
    /// field below the answer can be typed into mid-turn and grows to three
    /// lines with ⇧⏎, so it can also give lines back — the user's own editing,
    /// not the stream re-laying out.
    ///
    /// Refusing that shrink holds nothing still. An `NSHostingView` centres
    /// content shorter than itself — measured: a 149 pt popover hosted at
    /// 400 pt has its field 125 pt lower than hosted at 149 — so the whole
    /// popover would slide down by half the lines given back, inside a window
    /// that no longer fits it, and stay that way into Result, since nothing
    /// reports the height again until something else changes.
    ///
    /// - Parameters:
    ///   - fieldLines: what the follow-up field reports now.
    ///   - fieldLinesAtLastHeight: what it reported when the panel last took a
    ///     height.
    public static func allowsShrink(
        state: PopoverState,
        atTurnBoundary: Bool,
        fieldLines: Int,
        fieldLinesAtLastHeight: Int
    ) -> Bool {
        guard state == .streaming else { return true }
        return atTurnBoundary || fieldLines < fieldLinesAtLastHeight
    }

    /// Error with a one-line sentence and no answer: the corner (the two
    /// icons are drawn below an error), the `YOU` line, the error row and
    /// its button, the footer and the field below them.
    public static func errorWithoutResult() -> Rows {
        var rows = Rows()
        rows.card = true
        rows.cornerRow = true
        rows.youLine = true
        rows.errorSentenceLines = 1
        rows.button = true
        rows.followUpCapsuleLines = 1
        rows.footer = true
        return rows
    }
}
