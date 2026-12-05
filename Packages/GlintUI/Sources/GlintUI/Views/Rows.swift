//  Rows.swift — the small rows of DESIGN §6.5: notice, sent prompt, status,
//  error, card message, button and footer.
//
//  Each is exactly the height the element table gives it, and each takes its
//  strings from Copy.swift, so DESIGN §11 step 8 stays a diff.

import SwiftUI

/// One line, a 13 pt leading glyph, `metric.glyphGap`, `type.context`, in
/// the glass's quiet grey (`CardInk.secondary`, M10a). Used by the No-selection state (where it stays for
/// the popover session) and by the notice surface (where it is the whole
/// surface and the glyph is `lock.fill`).
///
/// A notice with an explanation (`Copy.noticeHelp`) carries a trailing 13 pt
/// `info.circle` and shows the explanation as a tooltip on hover. The whole row
/// is the hover target, not just the glyph: the notice is gone 2.5 s after the
/// pointer leaves it (DESIGN §9.4), so a small target would be a race.
struct NoticeRow: View {
    let kind: NoticeKind

    var body: some View {
        let help = Copy.noticeHelp(kind)
        HStack(spacing: Tokens.Metric.glyphGap) {
            Image(systemName: Copy.noticeSymbol(kind))
                .font(.system(size: Tokens.Metric.rowGlyphSize))
                .foregroundStyle(CardInk.secondary)
                .accessibilityHidden(true)
            Text(Copy.notice(kind))
                .font(Tokens.Typography.context)
                .foregroundStyle(CardInk.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
            if help != nil {
                Image(systemName: "info.circle")
                    .font(.system(size: Tokens.Metric.rowGlyphSize))
                    .foregroundStyle(CardInk.secondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(height: Tokens.Metric.noticeRowHeight)
        .contentShape(Rectangle())
        .help(help ?? "")
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Copy.notice(kind))
        .accessibilityHint(help ?? "")
    }
}

/// `Thinking…` — it *is* the result area until the first delta (DESIGN §6.5).
/// There is no spinner anywhere in the app; the shimmer on the capsule's
/// trailing glyph is the only continuous indicator (DESIGN §7.2).
struct StatusLine: View {
    /// `Thinking…`, or the line lane C puts in its place while a turn waits
    /// for the last answer on its engine (`SessionModel.statusLine`).
    var text: String = Copy.thinking

    var body: some View {
        HStack {
            Text(text)
                .font(Tokens.Typography.result)
                .foregroundStyle(Tokens.Palette.textSecondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .frame(height: Tokens.Metric.statusLineHeight)
        .accessibilityLabel(text)
    }
}

/// The error row: a `color.warning` glyph, `metric.glyphGap`, then one sentence
/// in `type.result` / `color.text.primary`, at most two lines, then tail
/// truncation (DESIGN §6.5). From M10a the glyph is the monochrome warning —
/// ⚠︎ at its weight, in the body text's colour, never orange (`WarningMark`).
struct ErrorRow: View {
    let presentation: ErrorPresentation

    /// "20 pt per line, up to 2 lines" (DESIGN §6.5), from the same count the
    /// panel places itself on (`PopoverLayout.errorSentenceLines`) — a plain
    /// `minHeight` on the text's own ~15 pt-per-line gave one line 20 pt and
    /// two lines 30 pt, so the popover's arithmetic and its rendering
    /// disagreed by 10 pt on every two-line error.
    private var height: CGFloat {
        CGFloat(PopoverLayout.errorSentenceLines(presentation.sentence, symbolName: presentation.symbolName))
            * Tokens.Metric.errorRowLineHeight
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Metric.glyphGap) {
            RowGlyph(symbolName: presentation.symbolName, quietInk: CardInk.primary, warningInk: CardInk.primary)
            Text(presentation.sentence)
                .font(Tokens.Typography.result)
                .foregroundStyle(CardInk.primary)
                .lineLimit(Tokens.Metric.errorRowMaxLines)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                // The width the line count was taken against, so the count and
                // the wrap are the same measurement. Left to the `HStack`, the
                // sentence gets a few points less than `contentWidth` minus the
                // glyph — the glyph is wider than its point size — and a sentence
                // in that band is counted as one line and drawn as two.
                .frame(width: PopoverLayout.errorSentenceWidth(symbolName: presentation.symbolName),
                       alignment: .leading)
        }
        // The column's width, and no `Spacer` to reach it: a stack puts its
        // spacing before one however small it is, which made this row 8 pt wider
        // than the column and moved the popover's content 4 pt to the left
        // (`aSentenceRowIsTheColumnWide`). `minHeight`, not an exact `height`:
        // the count and the wrap now agree by construction, but if they ever did
        // not, the row must grow by a line rather than draw its second line over
        // the button below it.
        .frame(width: Tokens.Metric.contentWidth, alignment: .leading)
        .frame(minHeight: height, alignment: .top)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(presentation.sentence)
    }
}

/// The one sentence of the card layout (Engine missing): no glyph,
/// leading-aligned (DESIGN §6.5).
struct CardMessageRow: View {
    let message: String

    var body: some View {
        HStack {
            Text(message)
                .font(Tokens.Typography.result)
                .foregroundStyle(CardInk.primary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .frame(minHeight: Tokens.Metric.cardMessageRowHeight, alignment: .top)
    }
}

/// One button, trailing-aligned, `shape.button` (DESIGN §6.5).
///
/// Buttons stay monochrome: being the window's default button is shown by
/// `color.focus` as a focus ring, not by an accent fill (DESIGN §6.3).
struct ActionButtonRow: View {
    let title: String
    let isFocused: Bool
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        DesignContextBox { design in
            HStack {
                Spacer(minLength: 0)
                Button(action: action) {
                    Text(title)
                        .font(Tokens.Typography.chip)
                        .foregroundStyle(Tokens.Palette.textPrimary)
                }
                // As on the chip: a press that slides off the control must
                // cancel, which is `ButtonStyle` behaviour and not a drag's.
                .buttonStyle(PressableControlStyle(
                    shape: RoundedRectangle(cornerRadius: Tokens.Shape.buttonRadius, style: .continuous),
                    palette: .button,
                    isFocused: isFocused,
                    isHovering: isHovering,
                    design: design,
                    height: Tokens.Shape.buttonHeight
                ))
                .onHover { isHovering = $0 }
                .accessibilityLabel(title)
            }
            .frame(height: Tokens.Metric.buttonRowHeight)
        }
    }
}
