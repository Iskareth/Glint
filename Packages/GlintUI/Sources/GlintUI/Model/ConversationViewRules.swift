//  ConversationViewRules.swift — the conversation view and the in-panel
//  lists as values (M10a lane P2; the plan's §1 step 5; DESIGN decisions
//  323–327).
//
//  The card scrolls through the whole conversation: the latest exchange at
//  the top of the view, older ones above it, faded until scrolled to, and
//  `Latest ↓` while the view is scrolled away from it. Each exchange opens
//  with a quiet `YOU` line — the sent text, and a small thumbnail when a
//  screenshot went — and a continued conversation opens with `2 earlier left
//  out`, quiet. Every rule a view would otherwise hold is here, tested
//  (CLAUDE.md pattern 2), and every height that holds text is scaled by the
//  one function the text is (`PopoverLayout.scaled`, `scaledRow`; decision
//  306), so a row and its text cannot be scaled apart.

import AppKit
import Foundation
import GlintCore

/// A screenshot an exchange sent, as the `YOU` line draws it: what went, as
/// its manifest says (`Exchange.screenshots`), and the pixels held in memory
/// for it (`SessionModel.exchangeScreenshots`).
public struct SentScreenshot: Sendable, Equatable {
    public let sent: SendManifest.ImageSummary
    public let pixels: AttachmentSummary
}

/// One turn of a conversation opened whole from past conversations.
public struct RecalledTurn: Sendable, Equatable {
    /// What was asked, as the `YOU` line shows it.
    public var prompt: String
    public var answer: String
    /// It finished, or the user stopped it; `false` for one an error cut.
    public var finished: Bool

    public init(prompt: String, answer: String, finished: Bool) {
        self.prompt = prompt
        self.answer = answer
        self.finished = finished
    }
}

public enum ConversationViewRules {
    // MARK: What each exchange says

    /// The `YOU` line's text: what was sent, on one line — whitespace
    /// collapsed, as the sent-prompt row did — and ` · ChatGPT` when it ran
    /// on the other engine. `nil` for nothing to show.
    public static func youLine(_ exchange: Exchange) -> String? {
        let line = exchange.prompt.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? nil : line + (exchange.engineNote ?? "")
    }

    /// The quiet line at the top of a continued conversation: `2 earlier
    /// left out`, from what a turn that continues it sends (`SendSummary
    /// .continues`) — before ⏎ in Prompt, then kept on the exchange that
    /// sent it (`Exchange.earlier`); `SessionModel.earlierLeftOutLine` is
    /// what the view draws. `nil` when nothing was left out.
    public static func earlierLine(_ continues: SendSummary.Continues?) -> String? {
        continues.flatMap(Copy.PastConversations.earlierLeftOut)
    }

    /// The screenshot `exchange`'s `YOU` line draws: only one its manifest
    /// says went (`Exchange.screenshots`), and only with its pixels in
    /// memory — never one still pending, never one drawn since (T18).
    @MainActor
    public static func sentScreenshot(of exchange: Exchange, in model: SessionModel) -> SentScreenshot? {
        guard let sent = exchange.screenshots.first, let pixels = model.exchangeScreenshots[exchange.id] else {
            return nil
        }
        return SentScreenshot(sent: sent, pixels: pixels)
    }

    /// The exchanges the view draws, oldest first: all of them, the latest
    /// last. The latest's answer is the live store's, never `answer`.
    public static func isLatest(_ exchange: Exchange, in exchanges: [Exchange]) -> Bool {
        exchanges.last?.id == exchange.id
    }

    /// The id of the exchange the card stands on when the session has none
    /// of its own (M10a lane P1).
    public static let standingExchangeID: Exchange.ID = -1

    /// What the card draws, oldest first (M10a lane P1): the session's
    /// exchanges — and, in the Act state, which keeps none, the act's words
    /// as its latest `YOU` line, so its body (the card, the steps, the
    /// working line) has an exchange to stand under; and an error with no
    /// exchange yet stands on the sent prompt the same way, so its row and
    /// its button are always drawn. The act's words are its own: a reply
    /// writes them anew (`beginActFollowUp`).
    @MainActor
    public static func drawnExchanges(_ model: SessionModel) -> [Exchange] {
        let standing = Exchange(id: standingExchangeID, prompt: model.sentPrompt ?? "",
                                engineNote: model.sentPromptEngineNote)
        if model.state == .act { return model.exchanges + [standing] }
        return model.exchanges.isEmpty ? [standing] : model.exchanges
    }

    /// The gap between the pieces of one exchange: its `YOU` line, the
    /// screenshot shown larger, the status line, the answer and the body
    /// below it.
    public static let exchangeSpacing: CGFloat = 6

    /// The status line's row (`ConversationStatusLine`), scaled.
    public static func statusRowHeight(_ scale: TextScale) -> CGFloat {
        PopoverLayout.scaledRow(Tokens.Metric.statusLineHeight, by: scale)
    }

    /// The latest exchange's sent screenshot as `EnlargedScreenshot` draws
    /// it, aspect-fit to the line's width and at most `enlargedMaxHeight`;
    /// 0 while it is small.
    @MainActor
    public static func enlargedHeightOfLatest(_ model: SessionModel) -> CGFloat {
        guard let latest = drawnExchanges(model).last, model.enlargedScreenshot == latest.id,
              let shot = sentScreenshot(of: latest, in: model) else { return 0 }
        return enlargedHeight(pixelWidth: shot.pixels.pixelWidth, pixelHeight: shot.pixels.pixelHeight)
    }

    /// A screenshot shown larger: the line's width (the content width inside
    /// the text inset), its aspect kept, at most `enlargedMaxHeight`.
    public static func enlargedHeight(pixelWidth: Int, pixelHeight: Int) -> CGFloat {
        guard pixelWidth > 0, pixelHeight > 0 else { return 0 }
        let width = Tokens.Metric.contentWidth - 2 * textInset
        return min(enlargedMaxHeight, width * CGFloat(pixelHeight) / CGFloat(pixelWidth))
    }

    // MARK: Scrolling

    /// How far, in points, the view may sit from the latest exchange's top
    /// before `Latest ↓` is offered.
    public static let latestButtonThreshold: CGFloat = 24

    /// `Latest ↓` is shown while the view is scrolled away from the latest
    /// exchange — `distance` is how far its top is from the view's top — and
    /// only with an earlier exchange to have scrolled to.
    public static func showsLatestButton(distance: CGFloat, exchangeCount: Int) -> Bool {
        exchangeCount > 1 && abs(distance) > latestButtonThreshold
    }

    /// Earlier exchanges are faded until scrolled to; the latest never is.
    public static let fadedOpacity: Double = 0.45

    public static func opacity(isLatest: Bool, scrolledToEarlier: Bool) -> Double {
        isLatest || scrolledToEarlier ? 1 : fadedOpacity
    }

    // MARK: Heights, scaled with the text

    /// The `YOU` line's row: the quiet caption's line, scaled.
    public static func youRowHeight(_ scale: TextScale) -> CGFloat {
        PopoverLayout.scaledRow(Tokens.Metric.sentPromptRowHeight, by: scale)
    }

    /// A sent screenshot's thumbnail in the `YOU` line: the row's height,
    /// so it never grows the row.
    public static func thumbnailSize(_ scale: TextScale) -> CGFloat {
        youRowHeight(scale) - 2
    }

    /// The enlarged screenshot: the content width, at most this tall.
    public static let enlargedMaxHeight: CGFloat = 220

    /// The quiet `2 earlier left out` line.
    public static func earlierLineHeight(_ scale: TextScale) -> CGFloat {
        PopoverLayout.scaledRow(Tokens.Metric.statusLineHeight, by: scale)
    }

    /// The footer after an answer.
    public static func footerHeight(_ scale: TextScale) -> CGFloat {
        PopoverLayout.scaledRow(Tokens.Metric.footerHeight, by: scale)
    }

    /// Every line of the conversation starts where the live answer's text
    /// does — inside the result area's own inset — so the `YOU` lines, the
    /// earlier answers and the footer align with it.
    public static let textInset: CGFloat = Tokens.Metric.resultAreaInset

    /// The gap between two exchanges.
    public static let exchangeGap: CGFloat = 14

    // MARK: Fonts, scaled

    /// The answer's font at `scale` (the result area's, `callout`).
    @MainActor
    public static func answerFont(_ scale: TextScale) -> NSFont {
        PopoverLayout.scaledFont(Tokens.Typography.AppKitFont.result, by: scale)
    }

    /// A quiet caption's point size at `scale` (`YOU`, the footer, the
    /// earlier line), from the caption style's own size.
    @MainActor
    public static func captionSize(_ scale: TextScale) -> CGFloat {
        PopoverLayout.scaled(NSFont.preferredFont(forTextStyle: .caption2).pointSize, by: scale)
    }
}

/// The in-panel lists' arithmetic (the glass probe's `ProbeListView`): a
/// quiet first line, a rule, the rows with a label and a rule above each
/// section, and a last row after a rule — every row that holds text scaled.
public enum SpotlightListLayout {
    /// The lists sit in a column this wide (the probe's 284 pt).
    public static let width: CGFloat = 284
    public static let padding: CGFloat = 14
    public static let headerHeight: CGFloat = 32
    public static let rowHeight: CGFloat = 28
    public static let sectionLabelHeight: CGFloat = 20
    public static let ruleHeight: CGFloat = 9
    public static let bottomInset: CGFloat = 6
    /// More rows than this scroll.
    public static let maxVisibleRows = 9

    /// A row that says a sentence — a note under Effort, a question asked
    /// before an unpin — is as tall as its words wrapped, at least this, so
    /// it is read whole and never cut: what ⏎ will forget is all on screen.
    public static let twoLineRowHeight: CGFloat = 40
    /// A sentence's type, and the width it wraps in: the list's less its
    /// padding and the row's own 4 pt each side (no check-mark column).
    public static let sentenceSize: CGFloat = 12
    public static let questionSize: CGFloat = 13
    public static var sentenceWidth: CGFloat { width - 2 * padding - 8 }
    /// The space above and below a wrapped sentence inside its row.
    static let sentenceInset: CGFloat = 7

    public static func header(_ scale: TextScale) -> CGFloat { PopoverLayout.scaledRow(headerHeight, by: scale) }
    public static func row(_ scale: TextScale) -> CGFloat { PopoverLayout.scaledRow(rowHeight, by: scale) }

    /// Whether `row` is drawn on two lines: a question asked on it, or a
    /// sentence in a section (a row nothing picks, with no detail or status).
    public static func isTwoLine(_ row: PanelRow) -> Bool {
        row.pendingConfirmation != nil
            || (!row.isEnabled && row.group != nil && row.detail == nil && row.status == nil)
    }

    /// `row`'s height at `scale`: one line, or a sentence's wrapped lines —
    /// measured in the font it is drawn in — and never less than two.
    @MainActor
    public static func height(of row: PanelRow, scale: TextScale) -> CGFloat {
        guard isTwoLine(row) else { return self.row(scale) }
        let text = row.pendingConfirmation ?? row.title
        let size = PopoverLayout.scaled(row.pendingConfirmation == nil ? sentenceSize : questionSize, by: scale)
        let measured = (text as NSString).boundingRect(
            with: CGSize(width: sentenceWidth, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: NSFont.systemFont(ofSize: size)]
        ).height
        return max(PopoverLayout.scaledRow(twoLineRowHeight, by: scale), ceil(measured) + 2 * sentenceInset)
    }
    public static func sectionLabel(_ scale: TextScale) -> CGFloat {
        PopoverLayout.scaledRow(sectionLabelHeight, by: scale)
    }

    /// The sections of `list`, in row order: a label where `group` changes
    /// (`PanelList.groupLabels`). The rows with no group after the last
    /// section — `What's sent ⌘I` — sit after a rule of their own.
    public static func sectionCount(_ list: PanelList) -> Int { list.groupLabels.count }

    /// Whether `index` is the first row of a trailing, ungrouped run after a
    /// section: it gets a rule above it.
    public static func startsFooter(_ list: PanelList, at index: Int) -> Bool {
        guard list.rows.indices.contains(index), list.rows[index].group == nil, index > 0 else { return false }
        return list.rows[index - 1].group != nil
    }

    /// The list's whole height at `scale`: the header and its rule, each
    /// section's label and rule, the rows up to `maxVisibleRows` (more
    /// scroll) — two-line ones at their height — a footer's rule, the room a
    /// focused row's ring needs inside the scroll view's clip, top and
    /// bottom (`ScrolledRowRing.room`), and the bottom inset.
    @MainActor
    public static func height(of list: PanelList, scale: TextScale) -> CGFloat {
        let visible = min(list.rows.count, maxVisibleRows)
        var height = header(scale) + ruleHeight
        height += list.rows.prefix(visible).reduce(0) { $0 + self.height(of: $1, scale: scale) }
        // Section labels and footer rules among the visible rows only: the
        // rest scroll with their rows.
        let labels = list.groupLabels.filter { $0.rowIndex < visible }
        height += CGFloat(labels.count) * sectionLabel(scale)
        height += CGFloat(labels.filter { $0.rowIndex > 0 }.count) * ruleHeight
        height += CGFloat((0 ..< visible).filter { startsFooter(list, at: $0) }.count) * ruleHeight
        height += list.rows.isEmpty ? 0 : 2 * ScrolledRowRing.room
        return height + bottomInset
    }
}
