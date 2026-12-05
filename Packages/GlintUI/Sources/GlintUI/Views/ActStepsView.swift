//  ActStepsView.swift — an act conversation below Claude's words, as the
//  owner's motion study drew it (2026-11-12; the build spec §6; DESIGN
//  decision 261), in today's popover: its chrome is unchanged.
//
//  While Claude works, ONE live line says what it is doing — "Connecting to
//  Linear…", "Listing teams in Linear…" — with light passing over its words.
//  The lookups that ran fold into one quiet line, "Looked in Linear · 3 steps
//  ›", which opens to list them; a lookup that carried an address is never
//  folded. Every write is a row: ✓ what ran and the vendor's reply, inert; —
//  what was not sent and why; ⚠ what may have happened. A card a typed change
//  replaced stays, dimmed, until the next comes. Each line is framed at the
//  height `PopoverLayout` counts it at.
//
//  M10a (lane C): a write that had a card is its card's fold — one flat line,
//  opening to what the card held (`ActFoldRow`); while Claude works the live
//  line is the working line with its reach sentence (`ActWorkingLineView`);
//  every word in the glass's inks, ⚠︎ at its weight, no hue.

import SwiftUI

/// The folded lookups.
struct ActTrailView: View {
    let lines: [String]
    let isOpen: Bool
    let onToggle: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let head = lines.first {
                Button(action: onToggle) {
                    HStack(spacing: 4) {
                        Text(verbatim: head)
                            .font(Tokens.Typography.context)
                            .foregroundStyle(CardInk.secondary)
                            .lineLimit(1)
                        Image(systemName: "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(CardInk.secondary)
                            .rotationEffect(.degrees(isOpen ? 90 : 0))
                            .accessibilityHidden(true)
                        Spacer(minLength: 0)
                    }
                    .frame(width: Tokens.Metric.contentWidth, height: Tokens.Metric.statusLineHeight, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(head)
                .accessibilityValue(isOpen ? Copy.Act.Conversation.trailOpen : Copy.Act.Conversation.trailClosed)
            }
            ForEach(Array(lines.dropFirst().enumerated()), id: \.offset) { _, line in
                Text(verbatim: line)
                    .font(Tokens.Typography.context)
                    .foregroundStyle(CardInk.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.leading, Tokens.Metric.glyphGap * 2)
                    .frame(width: Tokens.Metric.contentWidth, height: Tokens.Metric.statusLineHeight, alignment: .leading)
            }
        }
    }
}

/// Step lines, each at its counted height. A fold opens and closes through
/// `onToggleFold`, with its call's `tool_use_id`; "Tell Glint's maker"
/// through `onReport` (lane W).
struct ActStepLinesView: View {
    let lines: [ActStepLine]
    /// Where the keyboard is: a fold it reached draws the ring (M10a lane P1).
    var focus: FocusTarget?
    var onToggleFold: (String) -> Void = { _ in }
    var onReport: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Group {
                    if case let .fold(fold) = line {
                        ActFoldRow(fold: fold, width: PopoverLayout.actRuledWidth, drawsRule: true,
                                   isFocused: focus == .fold(fold.id)) {
                            onToggleFold(fold.id)
                        }
                    } else if case let .report(title) = line {
                        ActReportLinkRow(title: title, isFocused: focus == .reportLink, action: onReport)
                    } else {
                        ActStepLineRow(line: line)
                    }
                }
                .frame(height: PopoverLayout.actStepLineHeight(line), alignment: .top)
            }
        }
    }
}

/// One step line: a glyph, then its words, wrapped at the width they were
/// counted at. A word sent or a reply sits under its step, its glyph's place
/// kept clear.
struct ActStepLineRow: View {
    let line: ActStepLine

    var body: some View {
        let symbol = PopoverLayout.actStepSymbol(line)
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Metric.glyphGap) {
            RowGlyph(symbolName: symbol, quietInk: tint, warningInk: CardInk.primary)
                .opacity(isUnder ? 0 : 1)
            Text(verbatim: line.text)
                .font(Tokens.Typography.result)
                .foregroundStyle(ink)
                .lineLimit(maxLines)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .textSelection(.enabled)
                .frame(width: PopoverLayout.errorSentenceWidth(symbolName: symbol), alignment: .leading)
        }
        .frame(width: Tokens.Metric.contentWidth, alignment: .leading)
        .padding(.top, 2)
    }

    private var isUnder: Bool {
        switch line {
        case .word, .reply: true
        default: false
        }
    }

    private var maxLines: Int? {
        if case .reply = line { return ActConversationModel.replyMaxLines }
        return nil
    }

    /// A glyph that is not the warning: quiet. The warning's is the body
    /// ink at its weight (`RowGlyph`).
    private var tint: Color { CardInk.secondary }

    private var ink: Color {
        switch line {
        case .done, .alert, .working, .fold, .report: CardInk.primary
        case .notSent, .info, .word, .reply: CardInk.secondary
        }
    }
}

/// "Tell Glint's maker" (lane W, AL-5): a link-styled button with the step
/// rows' glyph column, its words underlined. ⏎, ␣ or a click asks App to
/// open the prefilled issue in the browser; nothing is sent from here.
struct ActReportLinkRow: View {
    let title: String
    var isFocused = false
    let action: () -> Void

    var body: some View {
        let symbol = PopoverLayout.actReportSymbol
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Metric.glyphGap) {
                RowGlyph(symbolName: symbol, quietInk: CardInk.secondary, warningInk: CardInk.primary)
                Text(verbatim: title)
                    .font(Tokens.Typography.result)
                    .foregroundStyle(CardInk.primary)
                    .underline()
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: PopoverLayout.errorSentenceWidth(symbolName: symbol), alignment: .leading)
            }
            .frame(width: Tokens.Metric.contentWidth, alignment: .leading)
            .padding(.top, 2)
            .contentShape(Rectangle())
            .focusRing(RoundedRectangle(cornerRadius: Tokens.Shape.buttonRadius, style: .continuous),
                       isFocused: isFocused)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityHint(Copy.Resilience.tellMakerHint)
        .accessibilityAddTraits(.isLink)
    }
}

/// A card a typed change replaced: card B's badge and question and its
/// where-line, on its rule, dimmed.
struct ActSupersededCard: View {
    let card: ActCardModel

    var body: some View {
        let width = PopoverLayout.actRuledWidth
        let request = ActCardLine.request(title: card.title, badge: ActBadge.letters(for: card.vendor))
        ActRuled(rule: CardInk.foldedRule) {
            VStack(alignment: .leading, spacing: 0) {
                ActRequestRow(title: card.title, badge: ActBadge.letters(for: card.vendor), width: width)
                    .frame(height: PopoverLayout.actCardLineHeight(request, width: width), alignment: .top)
                Text(verbatim: card.whereLine)
                    .font(Tokens.Typography.result)
                    .foregroundStyle(CardInk.secondary)
                    .lineLimit(nil)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: width, alignment: .leading)
                    .frame(height: PopoverLayout.actCardLineHeight(.detail(card.whereLine), width: width),
                           alignment: .top)
            }
        }
        .opacity(0.4)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Copy.Act.Conversation.supersededLabel(card.title))
    }
}
