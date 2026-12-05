//  ActCardView.swift — the Review card, drawn in the Act state (M8 lane C;
//  research §2.5; DESIGN decisions 190–193), and from M10a a conversation's
//  card as card B (decisions 330–334): no box, on a monochrome rule, an
//  eyebrow and the badge over its locked chips and boxed fields, and the one
//  white Approve; folded to one line once decided (`CardBViews.swift`).
//
//  One row per `ActCardLine`, each framed at the height
//  `PopoverLayout.actCardLineHeight` gives it, so the arithmetic that places
//  the panel counts what is drawn. Past the result area's cap the card's
//  scrolled lines scroll; its pinned lines — the status, what ⌘⏎ found — stay
//  below them, in view whatever the scroller does (the M8 review's CR-2).
//  Everything is inert text but the model-filled fields, each an editor of its
//  own (`ActFieldEditor`): plain text, no link detection, no substitutions, no
//  rich text — what the field holds is what ⌘⏎ sends. There is no button on
//  a bound card, so there is no default one (`default_to_no`): ⌘⏎ is the only
//  commit, and the footer names it. A typed act's preview adds Cancel and
//  Approve for the pointer, and neither is default or in the focus ring.
//
//  An editor is as tall as its text, so nothing in it scrolls and AppKit's own
//  caret-following stops there. The keyboard reaches the card's scroller
//  through `ActCardScroller` and `ActFieldTextView` instead (the review's CR-3).

import AppKit
import GlintCore
import SwiftUI

struct ActCardView: View {
    @Bindable var model: SessionModel
    let card: ActCardModel
    let router: PopoverKeyRouter
    /// What the card is capped at: the result area's cap, or — in an act
    /// conversation — what Claude's words leave of it
    /// (`PopoverLayout.actConversationCardCap`).
    let cap: CGFloat

    @Environment(\.glintOnScreen) private var panelOnScreen
    /// The conversation's scroll view at the height the layout gives it once
    /// the panel has come to rest, a panel still growing or not
    /// (`glintConversationViewport`; T24; decision 337).
    @Environment(\.glintConversationViewport) private var plannedViewport

    var body: some View {
        if card.style == .typed {
            // Card B, on its rule; it says when it is on screen, which ⌘⏎ is
            // held to (`ActCardSighting`, THREAT-MODEL T24). Under an open
            // list it is not: the list takes the conversation's place, which
            // is then drawn at no opacity — the anchor measures where the
            // card is, not whether it is drawn (the M10a lane P1 review's F1,
            // K1). And the conversation it scrolls in counts at the height
            // the layout gives it, never squeezed by a panel still growing.
            ActRuled(rule: card.isFolded ? CardInk.foldedRule : CardInk.rule) { lines }
                .background {
                    if !card.isFolded {
                        ActCardSightingAnchor(cardID: card.id, panelOnScreen: mayBeSeen,
                                              plannedViewport: plannedViewport) { [model] id, onScreen in
                            model.actCardSeen(id, onScreen: onScreen)
                        }
                    }
                }
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Copy.Act.cardLabel)
        } else {
            lines
                .accessibilityElement(children: .contain)
                .accessibilityLabel(Copy.Act.cardLabel)
        }
    }

    private var width: CGFloat { PopoverLayout.actCardWidth(card) }

    /// The panel is on screen and no list covers the conversation the card
    /// is in (`SessionModel.listCoversConversation`).
    private var mayBeSeen: Bool { panelOnScreen && !model.listCoversConversation }

    private var lines: some View {
        let scrolled = card.scrolledLines
        let height = PopoverLayout.actCardHeight(scrolled, width: width)
        let shown = PopoverLayout.actCardScrolledHeight(card, cap: cap)
        return VStack(alignment: .leading, spacing: 0) {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 0) {
                    // A field by its own name, whatever comes to stand above
                    // it: a reason arriving with Ready must not make a new
                    // editor under the user's caret.
                    ForEach(ActCardRowID.rows(of: scrolled)) { row($0.line) }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(ActCardScrollAnchor(scroller: model.actCardScroller))
            }
            .scrollDisabled(height <= shown)
            // Past its cap the card scrolls, and an overlay scroller is hidden
            // until it does: it shows once as the card appears, so a card
            // taller than the panel says so (the M8 review's CARD-2).
            .scrollIndicatorsFlash(onAppear: true)
            .frame(height: shown, alignment: .top)
            .overlay(alignment: .bottomLeading) {
                // Where the scrolled lines stop short of the pinned ones.
                if height > shown {
                    Rectangle().fill(Tokens.Palette.hairline)
                        .frame(width: width, height: 1)
                        .accessibilityHidden(true)
                }
            }
            ForEach(Array(card.pinnedLines.enumerated()), id: \.offset) { _, line in
                row(line)
            }
        }
        // A line to read before ⌘⏎ that comes after the card did — a reason
        // with a late Ready — stands above the fields, where the user may have
        // scrolled away from.
        .onChange(of: [card.autoNote, card.cliReason]) { _, notices in
            if notices.contains(where: { $0 != nil }) { model.actCardScroller.scroll(.top) }
        }
    }

    private func row(_ line: ActCardLine) -> some View {
        ActCardRow(model: model, line: line, router: router, width: width)
            .frame(height: PopoverLayout.actCardLineHeight(line, width: width), alignment: .top)
    }
}

/// A scrolled line with its row's identity: a field's editor keeps its own
/// whatever stands above it, and any other row its place.
private struct ActCardRowID: Identifiable {
    let id: String
    let line: ActCardLine

    static func rows(of lines: [ActCardLine]) -> [ActCardRowID] {
        lines.enumerated().map { offset, line in
            if case let .field(index, _, _, _) = line { return ActCardRowID(id: "field-\(index)", line: line) }
            return ActCardRowID(id: "line-\(offset)", line: line)
        }
    }
}

/// The card's scroll view, as the keys reach it: SwiftUI's, found from inside
/// its content (`ActCardScrollAnchor`). `SessionModel.actCardScroller` holds
/// one for the keyboard; the caret finds its own way (`ActFieldTextView`).
@MainActor
public final class ActCardScroller {
    fileprivate weak var scrollView: NSScrollView?

    public init() {}

    /// A scrolling key (`KeyMap.actAction`).
    func scroll(_ command: ScrollCommand) {
        scrollView?.perform(command)
    }

    /// Tab moved the keyboard to field `index`: its name and box come into
    /// view with the least scroll, and the top of one taller than the view.
    /// The caret may be further down, and is followed when it is used.
    func revealField(_ index: Int) {
        guard let scrollView, let card = scrollView.documentView, let editor = editor(index, in: card) else { return }
        let box = card.convert(editor.bounds, from: editor)
        let above = PopoverLayout.actFieldLabelHeight + PopoverLayout.actEditorInset
        let height = min(box.height + above, scrollView.contentView.bounds.height)
        let top = card.isFlipped ? box.minY - above : box.maxY + above - height
        card.scrollToVisible(NSRect(x: box.minX, y: top, width: box.width, height: height))
    }

    private func editor(_ index: Int, in view: NSView) -> ActFieldScrollView? {
        if let editor = view as? ActFieldScrollView, (editor.documentView as? ActFieldTextView)?.fieldIndex == index {
            return editor
        }
        for subview in view.subviews {
            if let found = editor(index, in: subview) { return found }
        }
        return nil
    }
}

/// Tells `ActCardScroller` which scroll view the card's content is in.
private struct ActCardScrollAnchor: NSViewRepresentable {
    let scroller: ActCardScroller

    func makeNSView(context _: Context) -> Anchor {
        Anchor(scroller: scroller)
    }

    func updateNSView(_: Anchor, context _: Context) {}

    final class Anchor: NSView {
        private let scroller: ActCardScroller
        /// The card is counted at the column's width, so its scroll view must
        /// lose nothing to a legacy scroller (`OverlayScrollers.swift`).
        private let overlay = OverlayScrollerKeeper()

        init(scroller: ActCardScroller) {
            self.scroller = scroller
            super.init(frame: .zero)
        }

        @available(*, unavailable)
        required init?(coder _: NSCoder) { nil }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard window != nil else { return }
            scroller.scrollView = enclosingScrollView
            overlay.keep(enclosingScrollView)
        }

        override func hitTest(_: NSPoint) -> NSView? { nil }
    }
}

/// One line of the card, unframed: `ActCardView` frames it at its counted
/// height, and `ActPopoverTests` checks it fits there.
struct ActCardRow: View {
    @Bindable var model: SessionModel
    let line: ActCardLine
    let router: PopoverKeyRouter
    /// The column the row is drawn in: the content width, or card B's inside
    /// its rule (`PopoverLayout.actCardWidth`). Counted at the same width.
    var width: CGFloat = Tokens.Metric.contentWidth

    var body: some View {
        switch line {
        case let .heading(text):
            // Wrapped whole: a learned tool's own name is what the card says
            // it will run, and "as you" comes last.
            Text(verbatim: text)
                .fontWeight(.semibold)
                .foregroundStyle(CardInk.primary)
                .font(Tokens.Typography.result)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width, alignment: .leading)
                .frame(maxHeight: .infinity)
        case let .eyebrow(text):
            ActEyebrowRow(text: text, width: width)
        case let .request(title, badge):
            ActRequestRow(title: title, badge: badge, width: width)
        case let .fold(fold):
            ActFoldRow(fold: fold, width: width, drawsRule: false, isFocused: model.focus == .fold(fold.id)) {
                model.toggleActFold(fold.id)
            }
        case let .detail(text):
            // Wrapped whole, at the width it was counted at.
            Text(verbatim: text)
                .foregroundStyle(CardInk.secondary)
                .font(Tokens.Typography.result)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width, alignment: .leading)
                .frame(maxHeight: .infinity)
        case let .frozen(name, value):
            // The literal is sent as the user: drawn whole, its line breaks
            // kept, as one run with its name so it wraps as it was counted
            // (the M8 review's CARD-3).
            (Text(verbatim: name).foregroundStyle(CardInk.secondary)
                + Text(verbatim: PopoverLayout.actFrozenGap)
                + Text(verbatim: value).foregroundStyle(CardInk.primary))
                .font(Tokens.Typography.result)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: width, alignment: .leading)
                .frame(maxHeight: .infinity)
                .accessibilityElement(children: .combine)
        case let .fixed(name, value):
            // Card B's locked chip (M10a): the key and the value, whole and
            // read-only — changed by typing, which asks Claude again.
            ActLockedChip(name: name, value: value, width: width)
        case let .checked(name, value, links):
            // A ChatGPT step's value with findings: the same chip, its
            // names, addresses, links and issue keys marked (§8).
            ActLockedChip(name: name, value: value, width: width,
                          marks: ActMarks.ranges(in: value, links: links),
                          engine: .chatgpt)
        case let .field(index, name, text, minLines):
            let isFocused = model.focus == .actField(index)
            // Card B's fields are boxes from the start (M10a), as a bound
            // card's are: what can be edited looks like a field.
            let isTyped = model.actCard?.style == .typed
            VStack(alignment: .leading, spacing: 0) {
                if isTyped {
                    typedFieldLabel(name)
                        .accessibilityHidden(true)
                } else {
                    Text(verbatim: name)
                        .font(Tokens.Typography.context)
                        .foregroundStyle(CardInk.secondary)
                        .frame(height: PopoverLayout.actFieldLabelHeight, alignment: .bottomLeading)
                        .accessibilityHidden(true)
                }
                ActFieldEditor(model: model, index: index, name: name, isFocused: isFocused, router: router)
                    .padding(PopoverLayout.actEditorInset)
                    // The column's width, stated: left to itself the text
                    // view's scroll view asks for more than the column. As
                    // tall as the text, so no line hides below the box
                    // (the M8 review's CARD-2).
                    .frame(width: width,
                           height: PopoverLayout.actEditorHeight(text: text, minLines: minLines, width: width))
                    .background {
                        if isTyped {
                            RoundedRectangle(cornerRadius: Tokens.Shape.listRowRadius, style: .continuous)
                                .fill(Color.black.opacity(0.24))
                        }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: Tokens.Shape.listRowRadius, style: .continuous)
                            .strokeBorder(isFocused ? CardInk.secondary : Tokens.Palette.hairline, lineWidth: 1)
                    }
            }
        case let .note(text, maxLines):
            sentence(text, symbol: PopoverLayout.actNoteSymbol, ink: CardInk.secondary, maxLines: maxLines)
        case let .warning(text, maxLines):
            // ⚠︎ at its weight, in the body ink: never a hue (M10a).
            sentence(text, symbol: PopoverLayout.actWarningSymbol, ink: CardInk.primary, maxLines: maxLines)
        case let .status(text):
            sentence(text, symbol: statusSymbol, ink: CardInk.primary, maxLines: nil)
        case let .reply(text):
            // The vendor's reply: inert, selectable, never a link (§0.6).
            Text(verbatim: text)
                .font(Tokens.Typography.result)
                .foregroundStyle(CardInk.primary)
                .lineLimit(PopoverLayout.actReplyMaxLines)
                .truncationMode(.tail)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .topLeading)
                .padding(.top, 2)
        case let .buttons(approveLive, offersAlwaysAllow):
            // No default button (`default_to_no`), and none in the focus ring:
            // ⌘⏎ and Esc are the keys, and these are for the pointer. A click
            // goes the way the key goes, and App judges it by the same rule.
            // Cancel declines this call and the conversation goes on; Esc ends
            // it. Each can be Tabbed to (the build spec §6), and none is the
            // default: ⌘⏎ and a press on Approve are the same press.
            // Card B (M10a): Cancel as text, Always allow outlined, and
            // Approve the one white button, its word carrying the light.
            HStack(spacing: PopoverLayout.actButtonsGap) {
                CardQuietButton(title: Copy.Act.Conversation.cancel, look: .text, isEnabled: true,
                                isFocused: model.focus == .actButton(.cancel),
                                hint: Copy.Cards.cancelHint) { router.perform(.declineAct) }
                Spacer(minLength: 0)
                if offersAlwaysAllow {
                    CardQuietButton(title: Copy.Act.Conversation.alwaysAllow, look: .outlined, isEnabled: approveLive,
                                    isFocused: model.focus == .actButton(.alwaysAllow),
                                    hint: Copy.Cards.alwaysAllowHint) { router.performClick(.alwaysAllowAct) }
                }
                ApproveButton(title: Copy.Act.Conversation.approve, key: "⌘⏎", isEnabled: approveLive,
                              isFocused: model.focus == .actButton(.approve)) { router.performClick(.commitAct) }
            }
            .frame(width: width, alignment: .trailing)
            .padding(.top, PopoverLayout.actButtonsPadTop)
        case let .withheld(text):
            // No approve path at all (M4): why, then Cancel alone. ⌘⏎ is
            // inert, and nothing here approves.
            VStack(alignment: .leading, spacing: 0) {
                sentence(text, symbol: PopoverLayout.actWarningSymbol, ink: CardInk.primary, maxLines: nil)
                HStack(spacing: PopoverLayout.actButtonsGap) {
                    CardQuietButton(title: Copy.Act.Conversation.cancel, look: .text, isEnabled: true,
                                    isFocused: model.focus == .actButton(.cancel),
                                    hint: Copy.Cards.cancelHint(model.actCard?.engine ?? .claude)) {
                        router.perform(.declineAct)
                    }
                    Spacer(minLength: 0)
                }
                .frame(width: width, alignment: .leading)
                .padding(.top, PopoverLayout.actButtonsPadTop)
                .frame(height: PopoverLayout.actButtonsRowHeight, alignment: .top)
            }
        }
    }

    /// A typed act's field label: small, over its box, lined up with its
    /// text, and wrapped whole: the keys are sent too.
    private func typedFieldLabel(_ name: String) -> some View {
        Text(verbatim: name)
            .font(Tokens.Typography.context)
            .foregroundStyle(CardInk.secondary)
            .lineLimit(nil)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: PopoverLayout.actEditorTextWidth(in: width), alignment: .leading)
            .frame(width: width, height: PopoverLayout.actFieldLabelHeight(name, width: width),
                   alignment: .bottom)
    }

    private var statusSymbol: String {
        switch model.actCard?.status {
        case .sent: "checkmark.circle"
        case .vendorError, .refused, .mayHaveHappened: PopoverLayout.actWarningSymbol
        default: PopoverLayout.actNoteSymbol
        }
    }

    /// A wrapping line, laid out as the error row lays its sentence out:
    /// pinned to the width its line count was taken against. Its glyph is the
    /// quiet ink, or ⚠︎ in the body ink at its weight (`RowGlyph`).
    private func sentence(_ text: String, symbol: String, ink: Color, maxLines: Int?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Tokens.Metric.glyphGap) {
            RowGlyph(symbolName: symbol, quietInk: CardInk.secondary, warningInk: CardInk.primary)
            Text(verbatim: text)
                .font(Tokens.Typography.result)
                .foregroundStyle(ink)
                .lineLimit(maxLines)
                .truncationMode(.tail)
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: PopoverLayout.sentenceWidth(symbolName: symbol, in: width), alignment: .leading)
        }
        // No `Spacer` to reach the column's width: 8 pt too wide, as `ErrorRow`
        // was, and the row made the whole scroll view so.
        .frame(width: width, alignment: .leading)
        .padding(.top, 2)
    }
}

/// A button of a conversation's preview, drawn as the error row's is — the
/// Connect card's too, its primary set in the semibold weight, never a colour.
struct ActCardButtonView: View {
    let title: String
    /// The key that does the same, drawn after the title: `⌘⏎`.
    var key: String?
    let isEnabled: Bool
    let isFocused: Bool
    /// The card's primary: semibold, monochrome.
    var isPrimary = false
    /// What VoiceOver says the button does, apart from its title.
    var hint: String?
    let action: () -> Void

    @State private var isHovering = false

    var body: some View {
        DesignContextBox { design in
            Button(action: action) {
                HStack(spacing: 6) {
                    Text(verbatim: title)
                        .font(Tokens.Typography.chip)
                        .fontWeight(isPrimary ? .semibold : nil)
                        .foregroundStyle(isEnabled ? CardInk.primary : CardInk.secondary)
                    if let key {
                        Text(verbatim: key)
                            .font(Tokens.Typography.chip)
                            .foregroundStyle(CardInk.secondary)
                    }
                }
            }
            .buttonStyle(PressableControlStyle(
                shape: RoundedRectangle(cornerRadius: Tokens.Shape.buttonRadius, style: .continuous),
                palette: .button,
                isFocused: isFocused,
                isHovering: isHovering && isEnabled,
                design: design,
                height: Tokens.Shape.buttonHeight
            ))
            .disabled(!isEnabled)
            .onHover { isHovering = $0 }
            .accessibilityLabel(title)
            .accessibilityHint(hint ?? "")
        }
    }
}

/// The Connect card (the owner's decision of 2026-11-17; DESIGN decision
/// 291): its lines drawn as a held card's — the sentence as its heading, the
/// rest quiet — each framed at its counted height, and `Ask without Linear`
/// and `Connect Linear` at the trailing edge. Monochrome, in the popover's
/// own body: no card drawn around it.
struct ActConnectCardView: View {
    @Bindable var model: SessionModel
    let card: ActConnectCard
    let router: PopoverKeyRouter

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(card.lines.enumerated()), id: \.offset) { _, line in
                ActCardRow(model: model, line: line, router: router)
                    .frame(width: Tokens.Metric.contentWidth, height: PopoverLayout.actCardLineHeight(line),
                           alignment: .topLeading)
            }
            HStack(spacing: PopoverLayout.actButtonsGap) {
                Spacer(minLength: 0)
                ForEach(card.drawnButtons, id: \.self) { button in
                    ActCardButtonView(title: Copy.Act.Connect.button(button, card.subject),
                                      isEnabled: card.phase == .shown,
                                      isFocused: model.focus == .connectButton(button),
                                      isPrimary: button == card.primary,
                                      hint: Copy.Act.Connect.buttonHint(button)) {
                        router.performClick(.pressConnectCard(button))
                    }
                }
            }
            .frame(width: Tokens.Metric.contentWidth, alignment: .trailing)
            .padding(.top, PopoverLayout.actButtonsPadTop)
            .frame(height: PopoverLayout.actButtonsRowHeight, alignment: .top)
        }
        .frame(width: Tokens.Metric.contentWidth, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

/// The Act state's line while there is no card: the fields being written,
/// or why the act stopped.
struct ActLineView: View {
    let line: ActLine

    var body: some View {
        switch line {
        case let .writing(text):
            StatusLine(text: text)
        case let .stopped(text), let .mayHaveHappened(text):
            HStack(alignment: .firstTextBaseline, spacing: Tokens.Metric.glyphGap) {
                RowGlyph(symbolName: PopoverLayout.actWarningSymbol, warningInk: CardInk.primary)
                Text(verbatim: text)
                    .font(Tokens.Typography.result)
                    .foregroundStyle(CardInk.primary)
                    .lineLimit(PopoverLayout.actLineMaxLines(line))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(width: PopoverLayout.errorSentenceWidth(symbolName: PopoverLayout.actWarningSymbol),
                           alignment: .leading)
            }
            .frame(width: Tokens.Metric.contentWidth, height: PopoverLayout.actLineHeight(line), alignment: .topLeading)
        }
    }
}

// MARK: - A model-filled field's editor

/// One model-filled field of the card: an `NSTextView`, plain text only, in
/// a scroll view of its own. Its text is the card's (`ActCardModel.Field
/// .text`), written through as the user types, and only while the card is
/// editable; ⏎, Esc and Tab are routed to `KeyMap` (`handleFromActField`),
/// and ⏎ comes back unclaimed — a new line — because ⏎ never commits.
struct ActFieldEditor: NSViewRepresentable {
    @Bindable var model: SessionModel
    let index: Int
    let name: String
    /// A value of its own, so that a change of focus always reaches
    /// `updateNSView`, as the prompt field's does: read there through the
    /// model, behind the check for a window, it went untracked, and Tab moved
    /// the ring while the keyboard stayed where it was.
    let isFocused: Bool
    let router: PopoverKeyRouter

    private var text: String { model.actCard?.fields[safe: index]?.text ?? "" }
    private var isEditable: Bool { model.actCard?.status.isEditable ?? false }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeNSView(context: Context) -> NSScrollView {
        // TextKit 1, stated: what `PopoverLayout.actEditorLines` measures it
        // by, and what finds the caret's line for the card.
        let textView = ActFieldTextView(usingTextLayoutManager: false)
        textView.fieldIndex = index
        textView.delegate = context.coordinator
        textView.onBecomeFirstResponder = { [weak coordinator = context.coordinator] in
            guard let coordinator else { return }
            coordinator.parent.model.focusActField(coordinator.parent.index)
        }
        // The first update comes before there is a window to take the keyboard
        // in, and the card's first field is focused from the start.
        textView.onMovedToWindow = { [weak coordinator = context.coordinator, weak textView] in
            guard let coordinator, let textView else { return }
            coordinator.applyFocus(to: textView)
        }
        // Plain text, exactly as typed: nothing turns a URL into a link,
        // quotes into curly ones, or a word into another.
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsImageEditing = false
        textView.usesFontPanel = false
        textView.usesRuler = false
        textView.usesFindBar = false
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.allowsUndo = true
        textView.drawsBackground = false
        textView.font = Tokens.Typography.AppKitFont.result
        // The glass's body ink (M10a), as every card line is drawn in.
        textView.textColor = CardInk.nsPrimary
        textView.insertionPointColor = CardInk.nsPrimary
        TextSelectionStyle.apply(to: textView)
        textView.textContainerInset = .zero
        textView.textContainer?.lineFragmentPadding = 0
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.string = text
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.setAccessibilityLabel(Copy.Act.fieldLabel(name))

        // As tall as its text (`PopoverLayout.actEditorHeight`), so it never
        // scrolls itself: the wheel goes on to the card's scroll view, and the
        // caret brings the card with it (`ActFieldTextView`).
        let scrollView = ActFieldScrollView()
        scrollView.documentView = textView
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.hasVerticalScroller = false
        scrollView.hasHorizontalScroller = false
        scrollView.verticalScrollElasticity = .none
        scrollView.horizontalScrollElasticity = .none
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.focusRingType = .none
        scrollView.contentView.clipsToBounds = true
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        guard let textView = scrollView.documentView as? ActFieldTextView else { return }
        let coordinator = context.coordinator
        coordinator.parent = self
        // As the prompt field does: never write over a composition the
        // model cannot see (`PromptFieldView.updateNSView`).
        if textView.string != text, !textView.hasMarkedText() || text != coordinator.agreedText {
            textView.string = text
        }
        coordinator.agreedText = text
        if textView.isEditable != isEditable { textView.isEditable = isEditable }
        coordinator.applyFocus(to: textView)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: ActFieldEditor
        var agreedText: String

        init(_ parent: ActFieldEditor) {
            self.parent = parent
            agreedText = parent.text
        }

        /// The keyboard goes where the model says, once there is a window.
        func applyFocus(to textView: NSTextView) {
            guard let window = textView.window else { return }
            if parent.isFocused {
                guard window.firstResponder !== textView else { return }
                window.makeFirstResponder(textView)
            } else if window.firstResponder === textView {
                window.makeFirstResponder(nil)
            }
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            agreedText = textView.string
            parent.model.setActFieldText(parent.index, textView.string)
            (textView as? ActFieldTextView)?.followEdit()
        }

        func textViewDidChangeSelection(_ notification: Notification) {
            (notification.object as? ActFieldTextView)?.revealCaret()
        }

        /// ⏎ and ⇧⏎, Esc and Tab are `KeyMap`'s; a ⏎ it leaves unclaimed is
        /// the field's new line.
        func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
            let field = textView as? ActFieldTextView
            let isRepeat = field?.keyIsRepeat ?? false
            switch selector {
            case #selector(NSResponder.insertNewline(_:)):
                let chord = KeyChord(.enterOrReturn, shift: field?.shiftIsDown ?? false)
                if !parent.router.handleFromActField(parent.index, chord, isRepeat: isRepeat), textView.isEditable {
                    textView.insertText("\n", replacementRange: textView.selectedRange())
                }
                return true
            case #selector(NSResponder.insertNewlineIgnoringFieldEditor(_:)),
                 #selector(NSResponder.insertLineBreak(_:)):
                if textView.isEditable { textView.insertText("\n", replacementRange: textView.selectedRange()) }
                return true
            case #selector(NSResponder.cancelOperation(_:)):
                parent.router.handleFromActField(parent.index, KeyChord(.escape), isRepeat: isRepeat)
                return true
            case #selector(NSResponder.insertTab(_:)):
                parent.router.handleFromActField(parent.index, KeyChord(.tab), isRepeat: isRepeat)
                return true
            case #selector(NSResponder.insertBacktab(_:)):
                parent.router.handleFromActField(parent.index, KeyChord(.tab, shift: true), isRepeat: isRepeat)
                return true
            // The field has nothing of its own to scroll: these are the card's.
            case #selector(NSResponder.scrollPageUp(_:)):
                parent.router.handleFromActField(parent.index, KeyChord(.pageUp), isRepeat: isRepeat)
                return true
            case #selector(NSResponder.scrollPageDown(_:)):
                parent.router.handleFromActField(parent.index, KeyChord(.pageDown), isRepeat: isRepeat)
                return true
            case #selector(NSResponder.scrollToBeginningOfDocument(_:)):
                parent.router.handleFromActField(parent.index, KeyChord(.home), isRepeat: isRepeat)
                return true
            case #selector(NSResponder.scrollToEndOfDocument(_:)):
                parent.router.handleFromActField(parent.index, KeyChord(.end), isRepeat: isRepeat)
                return true
            default:
                return false
            }
        }
    }
}

/// The editor's scroll view. The editor is framed as tall as its text, so it
/// has nothing of its own to scroll: a scroll over it is the card's, passed
/// on rather than taken — a long body would otherwise stop the card under
/// the pointer.
final class ActFieldScrollView: NSScrollView {
    override func scrollWheel(with event: NSEvent) {
        if let next = nextResponder {
            next.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }

    /// It tiles on every change of its size: the field given its new height.
    override func tile() {
        super.tile()
        (documentView as? ActFieldTextView)?.fieldWasResized()
    }
}

/// The editor's text view: says when it becomes first responder or reaches a
/// window, keeps the modifiers and the repeat of the key it is interpreting —
/// as the prompt field's does (`FieldTextView`) — draws no focus ring, its box
/// does, and brings the card along with its caret.
///
/// AppKit keeps a caret in view by scrolling the nearest clip view, which here
/// is the editor's own, as tall as the text: it has nothing to scroll, and the
/// request stops there. So everything that shows a caret or a range is said to
/// the card's scroller as well. Only while this field has the keyboard: the
/// card opens at its top however far down a field's caret starts, and another
/// field's text changing moves nothing.
final class ActFieldTextView: NSTextView {
    /// Which of the card's fields it is (`ActCardScroller.revealField`).
    var fieldIndex = 0
    var onBecomeFirstResponder: (() -> Void)?
    var onMovedToWindow: (() -> Void)?
    private var interpretingModifiers: NSEvent.ModifierFlags?
    private var interpretingRepeat: Bool?
    /// An edit may need a line the field has no height for yet.
    private var followsAfterResize = false

    var shiftIsDown: Bool {
        let flags = interpretingModifiers ?? NSApplication.shared.currentEvent?.modifierFlags ?? []
        return flags.contains(.shift)
    }

    var keyIsRepeat: Bool {
        if let interpretingRepeat { return interpretingRepeat }
        guard let event = NSApplication.shared.currentEvent else { return false }
        return KeyChord.isRepeat(event)
    }

    override func keyDown(with event: NSEvent) {
        interpretingModifiers = event.modifierFlags
        interpretingRepeat = KeyChord.isRepeat(event)
        defer {
            interpretingModifiers = nil
            interpretingRepeat = nil
        }
        super.keyDown(with: event)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onBecomeFirstResponder?() }
        return became
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        onMovedToWindow?()
    }

    // MARK: In the card's view

    /// To the card, and not to the field's own clip view, which a field that
    /// has outgrown its frame until the next layout would scroll for nothing.
    override func scrollRangeToVisible(_ range: NSRange) {
        revealInCard(characterAt: NSMaxRange(range))
    }

    /// The caret, wherever it was put: AppKit asks only for its own movement
    /// of it. The moving end of a selection AppKit does ask for
    /// (`scrollRangeToVisible`), and a range is left to it.
    func revealCaret() {
        let selection = selectedRange()
        guard selection.length == 0 else { return }
        revealInCard(characterAt: selection.location)
    }

    /// The text changed: the caret now, and again once the field has grown.
    func followEdit() {
        revealCaret()
        followsAfterResize = true
    }

    /// The field has its new height, and the card around it already has its
    /// own (measured: the card is laid out first): a paste far past the card's
    /// old end stopped short of it until now.
    func fieldWasResized() {
        guard followsAfterResize else { return }
        followsAfterResize = false
        revealCaret()
    }

    /// The least scroll of the card that shows the line holding the character
    /// at `location`, with the inset below it that closes the field's box.
    private func revealInCard(characterAt location: Int) {
        guard window?.firstResponder === self, let card = enclosingScrollView?.enclosingScrollView?.documentView,
              let line = lineFragment(at: location)
        else { return }
        card.scrollToVisible(card.convert(line.insetBy(dx: 0, dy: -PopoverLayout.actEditorInset), from: self))
    }

    override var focusRingType: NSFocusRingType {
        get { .none }
        set { _ = newValue }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
