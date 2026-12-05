//  MemoryCardView.swift — ⌘S's card, drawn between the answer and the field
//  it edits through (M9 lane M; DESIGN decision 220).
//
//  One row per `MemoryCardLine`, each framed at the height
//  `PopoverLayout.memoryCardLineHeight` gives it — so the arithmetic that
//  places the panel counts what is drawn (`SessionModel.memoryCardLines`
//  feeds both). A warning or a sentence is laid out as the error row lays its
//  sentence out, up to two lines at that width; everything else is one line.
//  All of it inert text. The note itself is not drawn here: it is in the
//  field below, where it is edited and from where ⏎ writes it.

import SwiftUI

struct MemoryCardView: View {
    let lines: [MemoryCardLine]
    /// ⏎ was pressed and the note is being written.
    var isSaving = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                row(line)
                    .frame(height: PopoverLayout.memoryCardLineHeight(line), alignment: .top)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(Copy.Memory.cardLabel)
    }

    @ViewBuilder
    private func row(_ line: MemoryCardLine) -> some View {
        switch line {
        case let .heading(title, detail):
            HStack(spacing: Tokens.Metric.glyphGap) {
                Image(systemName: isSaving ? "arrow.down.doc" : PopoverLayout.memorySentenceSymbol)
                    .font(.system(size: Tokens.Metric.rowGlyphSize))
                    .foregroundStyle(CardInk.secondary)
                    .accessibilityHidden(true)
                Text(verbatim: title)
                    .fontWeight(.semibold)
                    .foregroundStyle(CardInk.primary)
                    .lineLimit(1)
                    .layoutPriority(1)
                Text(verbatim: detail)
                    .foregroundStyle(CardInk.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer(minLength: 0)
            }
            .font(Tokens.Typography.result)
            .frame(maxHeight: .infinity)
        case let .detail(text):
            HStack(spacing: 0) {
                Text(verbatim: text)
                    .foregroundStyle(CardInk.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 0)
            }
            .font(Tokens.Typography.result)
            .frame(maxHeight: .infinity)
        case let .warning(text):
            sentence(text, symbol: PopoverLayout.memoryWarningSymbol, tint: CardInk.primary)
        case let .sentence(text):
            sentence(text, symbol: PopoverLayout.memorySentenceSymbol, tint: CardInk.secondary)
        }
    }

    /// A sentence laid out as `ErrorRow` lays its own out: pinned to the width
    /// its line count was taken against.
    private func sentence(_ text: String, symbol: String, tint: Color) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Metric.glyphGap) {
            // ⚠︎ at its weight for the warning, never a hue (M10a).
            RowGlyph(symbolName: symbol, quietInk: tint)
            Text(verbatim: text)
                .font(Tokens.Typography.result)
                .foregroundStyle(CardInk.primary)
                .lineLimit(Tokens.Metric.errorRowMaxLines)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: PopoverLayout.errorSentenceWidth(symbolName: symbol), alignment: .leading)
        }
        .frame(width: Tokens.Metric.contentWidth, alignment: .leading)
        .padding(.top, 2)
    }
}
