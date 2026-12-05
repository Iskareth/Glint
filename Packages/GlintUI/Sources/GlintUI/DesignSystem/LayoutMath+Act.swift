//  LayoutMath+Act.swift — the Act state's heights (M8 lane C; DESIGN
//  decision 192): the line it shows while the fields are written or after an
//  act stopped, and the Review card, line by line.
//
//  As with ⌘S's card, every line is framed at the height counted here
//  (`ActCardView`), so `PopoverLayout.rows(for:)` places the panel for what
//  is drawn. A wrapping line is laid out at the width it was counted at,
//  capped at its line count; the card as a whole is capped at the result
//  area's cap: its scrolled lines scroll past it, its pinned lines stay.

import AppKit
import CoreGraphics
import Foundation

extension PopoverLayout {
    /// The glyphs of the card's lines, named once for the view and the
    /// arithmetic.
    public static let actWarningSymbol = WarningMark.symbol
    public static let actNoteSymbol = "info.circle"

    /// A field's name, above its editor.
    public static let actFieldLabelHeight: CGFloat = 18

    /// A field's name as it is drawn: one line, and one line of `type.context`
    /// more for each it wraps to. A typed act's keys are what the model wrote,
    /// and they are sent, so a long one is drawn whole like everything else.
    @MainActor
    public static func actFieldLabelHeight(_ name: String, width: CGFloat = Tokens.Metric.contentWidth) -> CGFloat {
        let font = captionFont
        let lines = textLines(name, width: actEditorTextWidth(in: width), maxLines: Int.max, font: font)
        return actFieldLabelHeight + CGFloat(lines - 1) * NSLayoutManager().defaultLineHeight(for: font).rounded(.up)
    }

    /// `type.context` as AppKit measures it.
    @MainActor
    static var captionFont: NSFont {
        NSFont.systemFont(ofSize: NSFont.preferredFont(forTextStyle: .caption2).pointSize, weight: .regular)
    }
    /// The editor's inset on every side, inside its rounded box.
    public static let actEditorInset: CGFloat = 6
    /// The gap below an editor.
    public static let actFieldGap: CGFloat = 6
    /// The most lines of a vendor's reply the card shows; it scrolls past it.
    public static let actReplyMaxLines = 6
    /// A typed act's Cancel and Approve: the button, and the gap above it.
    public static var actButtonsRowHeight: CGFloat { Tokens.Metric.buttonRowHeight + actButtonsPadTop }
    public static let actButtonsPadTop: CGFloat = 4
    /// Between the buttons.
    public static let actButtonsGap: CGFloat = 8

    /// One line of the editor's text, as AppKit lays it out.
    @MainActor
    public static var actEditorLineHeight: CGFloat {
        NSLayoutManager().defaultLineHeight(for: Tokens.Typography.AppKitFont.result).rounded(.up)
    }

    /// An editor `lines` tall, its inset included.
    @MainActor
    public static func actEditorHeight(lines: Int) -> CGFloat {
        CGFloat(max(1, lines)) * actEditorLineHeight + 2 * actEditorInset
    }

    /// An editor holding `text`: as tall as its text, laid out as the
    /// editor lays it out, and never fewer than `minLines` lines (the M8
    /// review's CARD-2) — it has no scroller of its own; the card scrolls.
    @MainActor
    public static func actEditorHeight(text: String, minLines: Int, width: CGFloat = Tokens.Metric.contentWidth)
        -> CGFloat
    {
        actEditorHeight(lines: max(minLines, actEditorLines(text, width: width)))
    }

    /// The width the editor wraps its text at: the content width, less its
    /// inset on both sides (`ActFieldEditor`, line fragment padding 0).
    public static var actEditorTextWidth: CGFloat { actEditorTextWidth(in: Tokens.Metric.contentWidth) }

    /// The same in a card `width` wide: card B's is `actRuledWidth`.
    public static func actEditorTextWidth(in width: CGFloat) -> CGFloat { width - 2 * actEditorInset }

    /// How many of the editor's lines `text` takes, as AppKit lays it out in
    /// the editor — the line after a final line break included. Remembered
    /// for the texts asked last, since every keystroke asks again.
    @MainActor
    public static func actEditorLines(_ text: String, width: CGFloat = Tokens.Metric.contentWidth) -> Int {
        let key = "\(width)|" + text
        if let known = actEditorLinesMeasured[key] { return known }
        let storage = NSTextStorage(string: text, attributes: [.font: Tokens.Typography.AppKitFont.result])
        let layout = NSLayoutManager()
        let container = NSTextContainer(size: CGSize(width: actEditorTextWidth(in: width),
                                                     height: .greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        layout.ensureLayout(for: container)
        // The used rect holds the extra line a final line break leaves
        // (`ActCardWholeTests.eachEditorIsAsTallAsItsText` measures it).
        let height = layout.usedRect(for: container).maxY
        let lineHeight = actEditorLineHeight
        let lines = lineHeight > 0 ? max(1, Int((height / lineHeight - 0.01).rounded(.up))) : 1
        if actEditorLinesMeasured.count >= 64 { actEditorLinesMeasured.removeAll() }
        actEditorLinesMeasured[key] = lines
        return lines
    }

    @MainActor private static var actEditorLinesMeasured: [String: Int] = [:]

    /// What separates a frozen field's name from its literal, drawn and
    /// counted as one run of text.
    public static let actFrozenGap = "  "

    /// A quiet row wrapped whole: one list row for its first line, and one
    /// line of text for each line more.
    @MainActor
    public static func actWrappedRowHeight(_ text: String, width: CGFloat, font: NSFont? = nil) -> CGFloat {
        let lines = textLines(text, width: width, maxLines: Int.max, font: font)
        return Tokens.Metric.panelListRowHeight + CGFloat(lines - 1) * actEditorLineHeight
    }

    /// The verb's weight, as `ActCardView` draws it: wider than the result
    /// font it is otherwise counted in.
    @MainActor
    static var actHeadingFont: NSFont {
        NSFontManager.shared.convert(Tokens.Typography.AppKitFont.result, toHaveTrait: .boldFontMask)
    }

    /// One line of the card in a column `width` wide — the content width, or
    /// card B's, inside its rule (`actRuledWidth`).
    @MainActor
    public static func actCardLineHeight(_ line: ActCardLine, width: CGFloat = Tokens.Metric.contentWidth) -> CGFloat {
        let row = Tokens.Metric.errorRowLineHeight
        switch line {
        case let .heading(text):
            return actWrappedRowHeight(text, width: width, font: actHeadingFont)
        case let .detail(text):
            return actWrappedRowHeight(text, width: width)
        case let .frozen(name, value):
            return actWrappedRowHeight(name + actFrozenGap + value, width: width)
        case let .fixed(name, value), let .checked(name, value, _):
            // Card B's locked chip: the key and the value as one run, wrapped
            // whole inside the chip, and the gap below it. A checked value's
            // marks are a background, so it is counted as a fixed one.
            return actChipHeight(name: name, value: value, width: width) + actChipGap
        case let .field(_, name, text, minLines):
            return actFieldLabelHeight(name, width: width) + actEditorHeight(text: text, minLines: minLines, width: width)
                + actFieldGap
        case let .note(text, maxLines):
            return CGFloat(textLines(text, width: sentenceWidth(symbolName: actNoteSymbol, in: width),
                                     maxLines: maxLines ?? Int.max)) * row
        case let .warning(text, maxLines):
            return CGFloat(textLines(text, width: sentenceWidth(symbolName: actWarningSymbol, in: width),
                                     maxLines: maxLines ?? Int.max)) * row
        case let .status(text):
            return CGFloat(textLines(text, width: sentenceWidth(symbolName: actNoteSymbol, in: width),
                                     maxLines: Int.max)) * row
        case let .reply(text):
            return CGFloat(textLines(text, width: width, maxLines: actReplyMaxLines)) * row
        case .buttons:
            return actButtonsRowHeight
        case let .withheld(text):
            // Why, as a warning wraps, over the row Cancel stands in.
            return CGFloat(textLines(text, width: sentenceWidth(symbolName: actWarningSymbol, in: width),
                                     maxLines: Int.max)) * row + actButtonsRowHeight
        case .eyebrow:
            return actEyebrowHeight
        case let .request(title, _):
            return actWrappedRowHeight(title, width: actRequestTitleWidth(in: width), font: actHeadingFont)
                + actRequestGap
        case let .fold(fold):
            return actFoldHeight(fold, width: width)
        }
    }

    /// The card's height, every line counted.
    @MainActor
    public static func actCardHeight(_ lines: [ActCardLine], width: CGFloat = Tokens.Metric.contentWidth) -> CGFloat {
        lines.reduce(0) { $0 + actCardLineHeight($1, width: width) }
    }

    /// The width of a sentence row's words in a column `width` wide: what the
    /// glyph and its gap leave (`errorSentenceWidth`, at any width).
    @MainActor
    public static func sentenceWidth(symbolName: String, in width: CGFloat) -> CGFloat {
        max(0, width - rowGlyphWidth(symbolName: symbolName) - Tokens.Metric.glyphGap)
    }

    /// The Connect card (the owner's decision of 2026-11-17): its lines,
    /// counted as a held card's, and its row of two buttons. Never capped —
    /// three short sentences — so nothing of it scrolls.
    @MainActor
    public static func actConnectCardHeight(_ card: ActConnectCard) -> CGFloat {
        actCardHeight(card.lines) + actButtonsRowHeight
    }

    /// How much of the card's scrolled lines shows under `cap`: what its
    /// pinned lines leave of it (`ActCardModel.pinnedLines`).
    @MainActor
    public static func actCardScrolledHeight(_ card: ActCardModel, cap: CGFloat) -> CGFloat {
        let width = actCardWidth(card)
        return min(actCardHeight(card.scrolledLines, width: width),
                   max(cap - actCardHeight(card.pinnedLines, width: width), 0))
    }

    /// The card as drawn under `cap`: its scrolled lines as far as they show,
    /// and its pinned lines whole.
    @MainActor
    public static func actCardShownHeight(_ card: ActCardModel, cap: CGFloat) -> CGFloat {
        actCardScrolledHeight(card, cap: cap) + actCardHeight(card.pinnedLines, width: actCardWidth(card))
    }

    /// The Act state's line while there is no card: the status line's one
    /// line while the fields are written, a sentence of up to two lines
    /// after the act stopped.
    @MainActor
    public static func actLineHeight(_ line: ActLine) -> CGFloat {
        switch line {
        case .writing:
            Tokens.Metric.statusLineHeight
        case let .stopped(text), let .mayHaveHappened(text):
            CGFloat(textLines(text, width: errorSentenceWidth(symbolName: actWarningSymbol),
                              maxLines: actLineMaxLines(line))) * Tokens.Metric.errorRowLineHeight
        }
    }

    /// How many lines the Act state's sentence may take: a stop's fixed
    /// sentence two, as the error row's; a "may have happened" four, since
    /// it names the user's label — up to 60 characters — and why.
    public static func actLineMaxLines(_ line: ActLine) -> Int {
        switch line {
        case .writing, .stopped: Tokens.Metric.errorRowMaxLines
        case .mayHaveHappened: 4
        }
    }

    /// How many lines `text` takes at `width` in `type.result`, from one to
    /// `maxLines` — the error row's measurement (`errorSentenceLines`) at
    /// another width and cap.
    @MainActor
    public static func textLines(_ text: String, width: CGFloat, maxLines: Int, font: NSFont? = nil) -> Int {
        guard width > 0 else { return 1 }
        let font = font ?? Tokens.Typography.AppKitFont.result
        let bounding = (text as NSString).boundingRect(
            with: CGSize(width: width, height: CGFloat.greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font]
        )
        let lineHeight = NSLayoutManager().defaultLineHeight(for: font)
        guard lineHeight > 0 else { return 1 }
        let lines = Int((bounding.height / lineHeight + 0.1).rounded(.down))
        return min(max(lines, 1), max(1, maxLines))
    }
}

// MARK: - The act conversation (the build spec §6; DESIGN decision 261)

extension PopoverLayout {
    /// The step lines' glyphs.
    public static func actStepSymbol(_ line: ActStepLine) -> String {
        switch line {
        case .done: "checkmark.circle"
        case .working: "arrow.up.circle"
        case .notSent: "minus.circle"
        case .alert: actWarningSymbol
        case .info, .word, .reply: actNoteSymbol
        case let .fold(fold): actFoldSymbol(fold.kind)
        case .report: actReportSymbol
        }
    }

    /// The "Tell Glint's maker" link's glyph: it opens a page elsewhere.
    public static let actReportSymbol = "arrow.up.right.square"

    /// One step line as drawn: every line of its text at the error row's line
    /// height and width — a reply cut at four lines, everything else whole.
    @MainActor
    public static func actStepLineHeight(_ line: ActStepLine) -> CGFloat {
        let width = errorSentenceWidth(symbolName: actStepSymbol(line))
        switch line {
        case let .fold(fold):
            // On its faint rule, as card B hangs on its own.
            return actFoldHeight(fold, width: actRuledWidth)
        case let .done(text), let .working(text), let .notSent(text), let .alert(text), let .info(text),
             let .word(text), let .report(text):
            return CGFloat(textLines(text, width: width, maxLines: Int.max)) * Tokens.Metric.errorRowLineHeight
        case let .reply(text):
            return CGFloat(textLines(text, width: width, maxLines: ActConversationModel.replyMaxLines))
                * Tokens.Metric.errorRowLineHeight
        }
    }

    @MainActor
    public static func actStepLinesHeight(_ lines: [ActStepLine]) -> CGFloat {
        lines.reduce(0) { $0 + actStepLineHeight($1) }
    }

    /// The folded lookups: one status-line-high line each, the first the one
    /// that opens them.
    public static func actTrailHeight(_ lines: [String]) -> CGFloat {
        CGFloat(lines.count) * Tokens.Metric.statusLineHeight
    }

    /// While a card is up, Claude's words take at most this much of the
    /// result area's cap, and the card scrolls in the rest (spec §6).
    public static let actConversationResultShare: CGFloat = 0.35

    /// The cap Claude's words have in a conversation: the result area's, or
    /// its share of it while a card is up.
    @MainActor
    public static func actConversationResultCap(_ model: SessionModel) -> CGFloat {
        guard model.actConversation?.head != nil else { return model.resultAreaMaxHeight }
        return (model.resultAreaMaxHeight * actConversationResultShare).rounded(.down)
    }

    /// The cap the head card scrolls under: what Claude's words leave of the
    /// result area's cap, and never less than the rest of it.
    @MainActor
    public static func actConversationCardCap(_ model: SessionModel, resultAreaHeight: CGFloat) -> CGFloat {
        let rest = model.resultAreaMaxHeight - actConversationResultCap(model)
        return max(model.resultAreaMaxHeight - resultAreaHeight, rest)
    }

    /// A superseded card, drawn dimmed: its question and its where-line.
    @MainActor
    public static func actSupersededHeight(_ card: ActCardModel) -> CGFloat {
        actCardLineHeight(.request(title: card.title, badge: ActBadge.letters(for: card.vendor)), width: actRuledWidth)
            + actCardLineHeight(.detail(card.whereLine), width: actRuledWidth)
    }

    /// Everything an act conversation draws below the divider but Claude's
    /// words, each block with the gap above it — `actConversationParts` names
    /// them in order, and `PopoverView` draws exactly these.
    @MainActor
    public static func actConversationHeight(_ model: SessionModel, resultAreaHeight: CGFloat) -> CGFloat {
        guard model.state == .act, let conversation = model.actConversation else { return 0 }
        let gap = Tokens.Metric.statusLinePadTop
        var total: CGFloat = 0
        let trail = conversation.trailLines
        if !trail.isEmpty { total += gap + actTrailHeight(trail) }
        let steps = conversation.stepLines
        if !steps.isEmpty { total += gap + actStepLinesHeight(steps) }
        if let line = ActWorkingLine.make(conversation: conversation, disclosure: model.actDisclosure) {
            total += gap + actWorkingLineHeight(line)
        }
        if let superseded = conversation.superseded { total += gap + actSupersededHeight(superseded) }
        if let head = conversation.head {
            total += Tokens.Metric.resultAreaPadTop
                + actCardShownHeight(head, cap: actConversationCardCap(model, resultAreaHeight: resultAreaHeight))
        }
        let closing = conversation.closingLines
        if !closing.isEmpty { total += gap + actStepLinesHeight(closing) }
        return total
    }
}

// MARK: - Card B (M10a; DESIGN decisions 330–332)

extension PopoverLayout {
    /// The rule card B hangs on, at its leading edge, and the gap after it.
    public static let actRuleWidth: CGFloat = 2
    public static let actRuleGap: CGFloat = 10
    /// Card B's column: the content width inside its rule.
    public static var actRuledWidth: CGFloat { Tokens.Metric.contentWidth - actRuleWidth - actRuleGap }

    /// The column a card is drawn in: card B's inside its rule; a bound
    /// chip's card (hidden for 1.0) the whole content width.
    public static func actCardWidth(_ card: ActCardModel) -> CGFloat {
        card.style == .typed ? actRuledWidth : Tokens.Metric.contentWidth
    }

    /// `Needs your OK`, one quiet line.
    public static let actEyebrowHeight: CGFloat = 16

    /// The connection's badge beside the question, and the gap after it.
    public static let actBadgeSide: CGFloat = 20
    public static let actBadgeGap: CGFloat = 8
    /// The gap under the question, before the where-line.
    public static let actRequestGap: CGFloat = 0

    /// What the badge leaves the question.
    public static func actRequestTitleWidth(in width: CGFloat) -> CGFloat {
        max(0, width - actBadgeSide - actBadgeGap)
    }

    // A locked chip.

    /// The lock glyph's box and the gap after it.
    public static let actChipLockWidth: CGFloat = 10
    public static let actChipLockGap: CGFloat = 5
    /// The chip's padding, across and down.
    public static let actChipPadH: CGFloat = 7
    public static let actChipPadV: CGFloat = 3
    /// The gap under a chip.
    public static let actChipGap: CGFloat = 6

    /// The most a chip's words may take in a column `width` wide.
    public static func actChipMaxTextWidth(in width: CGFloat) -> CGFloat {
        max(0, width - 2 * actChipPadH - actChipLockWidth - actChipLockGap)
    }

    /// A chip hugs its words: one line as wide as it is, a longer one the
    /// widest the column allows, wrapped whole.
    @MainActor
    public static func actChipTextWidth(name: String, value: String, width: CGFloat) -> CGFloat {
        let text = name + actFrozenGap + value
        let one = (text as NSString).size(withAttributes: [.font: Tokens.Typography.AppKitFont.result]).width
        return min((one + 1).rounded(.up), actChipMaxTextWidth(in: width))
    }

    /// The chip itself: its lines of words, and its padding.
    @MainActor
    public static func actChipHeight(name: String, value: String, width: CGFloat) -> CGFloat {
        let lines = textLines(name + actFrozenGap + value, width: actChipTextWidth(name: name, value: value, width: width),
                              maxLines: Int.max)
        return CGFloat(lines) * actEditorLineHeight + 2 * actChipPadV
    }

    // A fold.

    /// A fold's glyph: what it says, as a step row's glyph says it.
    public static func actFoldSymbol(_ kind: ActFold.Kind) -> String {
        switch kind {
        case .sending: "arrow.up.circle"
        case .done: "checkmark.circle"
        case .notSent: "minus.circle"
        case .alert: actWarningSymbol
        }
    }

    /// The badge on a fold, the gap after it, and the chevron that opens it.
    public static let actFoldBadgeSide: CGFloat = 16
    public static let actFoldBadgeGap: CGFloat = 6
    public static let actFoldChevronWidth: CGFloat = 10
    public static let actFoldChevronGap: CGFloat = 4

    /// Where a fold's words start, from its column's leading edge.
    @MainActor
    public static func actFoldTextLead(_ kind: ActFold.Kind) -> CGFloat {
        rowGlyphWidth(symbolName: actFoldSymbol(kind)) + Tokens.Metric.glyphGap + actFoldBadgeSide + actFoldBadgeGap
    }

    /// The fold's one line's width in a column `width` wide.
    @MainActor
    public static func actFoldTextWidth(_ kind: ActFold.Kind, in width: CGFloat) -> CGFloat {
        max(0, width - actFoldTextLead(kind) - actFoldChevronGap - actFoldChevronWidth)
    }

    /// An open fold's details' width: under the words, to the column's end.
    @MainActor
    public static func actFoldDetailWidth(_ kind: ActFold.Kind, in width: CGFloat) -> CGFloat {
        max(0, width - actFoldTextLead(kind))
    }

    /// A fold as drawn: its line, wrapped whole, and — open — every detail,
    /// each wrapped whole.
    @MainActor
    public static func actFoldHeight(_ fold: ActFold, width: CGFloat) -> CGFloat {
        let row = Tokens.Metric.errorRowLineHeight
        var lines = textLines(fold.text, width: actFoldTextWidth(fold.kind, in: width), maxLines: Int.max)
        if fold.isOpen {
            let detailWidth = actFoldDetailWidth(fold.kind, in: width)
            for detail in fold.details {
                lines += textLines(detail, width: detailWidth, maxLines: Int.max)
            }
        }
        return CGFloat(lines) * row
    }

    // The working line.

    /// The gap between the working line's words and its reach sentence.
    public static let actReachGap: CGFloat = 2

    /// One line of the reach sentence as SwiftUI draws `type.context`: the
    /// text style's own face, its leading included — 13 pt at the default
    /// size, measured — not the regular-weight face `captionFont` wraps with,
    /// whose line is 12 (the M10a review's gate-4: counted at 12, the
    /// sentence ran a point a line into the row below;
    /// `theWorkingLineIsDrawnAsCounted`).
    @MainActor
    static var actReachLineHeight: CGFloat {
        NSLayoutManager().defaultLineHeight(for: NSFont.preferredFont(forTextStyle: .caption2)).rounded(.up)
    }

    /// The working line as drawn: one status line, and the reach sentence
    /// under it, wrapped whole in `type.context`.
    @MainActor
    public static func actWorkingLineHeight(_ line: ActWorkingLine) -> CGFloat {
        guard let reach = line.reach else { return Tokens.Metric.statusLineHeight }
        let lines = textLines(reach, width: Tokens.Metric.contentWidth, maxLines: Int.max, font: captionFont)
        return Tokens.Metric.statusLineHeight + actReachGap + CGFloat(lines) * actReachLineHeight
    }
}
