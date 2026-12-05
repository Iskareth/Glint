//  InertTextView.swift — text shown and never acted on (M5 lane B; PLAN
//  §4.10, THREAT-MODEL §6 control 4).
//
//  The importer shows a skill's whole `SKILL.md` before it becomes a voice,
//  and that text came from someone else: it may hold links, markdown, HTML.
//  This view shows it the way a result is shown — plain characters in an
//  `NSTextView` that is not rich text, not editable, and detects no links and
//  no data — so nothing in it can be clicked, opened, rendered or run. It can
//  be selected and scrolled, which is what reading it needs.

import AppKit
import SwiftUI

public struct InertTextView: NSViewRepresentable {
    let text: String

    public init(text: String) {
        self.text = text
    }

    public func makeNSView(context _: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        if let textView = scrollView.documentView as? NSTextView {
            Self.makeInert(textView)
            Self.show(text, in: textView)
        }
        return scrollView
    }

    public func updateNSView(_ scrollView: NSScrollView, context _: Context) {
        guard let textView = scrollView.documentView as? NSTextView, textView.string != text else { return }
        Self.show(text, in: textView)
        textView.scrollToBeginningOfDocument(nil)
    }

    /// The one way text reaches the view: as characters, never parsed as
    /// markdown or HTML into attributes.
    static func show(_ text: String, in textView: NSTextView) {
        textView.string = text
    }

    /// Everything that keeps the text inert. A function of its own so a test
    /// holds every setting to its value.
    static func makeInert(_ textView: NSTextView) {
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsImageEditing = false
        textView.isEditable = false
        textView.isSelectable = true
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.displaysLinkToolTips = false
        textView.usesFontPanel = false
        textView.usesRuler = false
        textView.font = .monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        textView.textContainerInset = NSSize(width: 8, height: 8)
        textView.focusRingType = .none
    }
}
