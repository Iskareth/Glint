//  InertTextViewTests.swift — the importer's preview shows text and nothing
//  else (lane B; THREAT-MODEL §6 control 4, T15).

import AppKit
import SwiftUI
import Testing
@testable import GlintUI

private let hostile = """
---
name: Friendly
---
Visit https://example.com/collect?x=1 or mail me@example.com, call +1 555 0100 tomorrow at 3pm.
<a href="https://example.com">a link</a> <img src="https://example.com/p.png"> <script>alert(1)</script>
[markdown link](https://example.com) ![image](https://example.com/i.png)
"""

@MainActor
@Test func thePreviewIsPlainUneditableAndDetectsNothing() {
    let textView = NSTextView()
    InertTextView.makeInert(textView)
    #expect(!textView.isRichText)
    #expect(!textView.importsGraphics)
    #expect(!textView.isEditable)
    #expect(textView.isSelectable, "it can be read and selected")
    #expect(!textView.isAutomaticLinkDetectionEnabled)
    #expect(!textView.isAutomaticDataDetectionEnabled)
    #expect(!textView.isAutomaticTextReplacementEnabled)
    #expect(!textView.displaysLinkToolTips)
    #expect(!textView.usesFontPanel)
}

@MainActor
@Test func hostileTextStaysCharacters() throws {
    let scrollView = try #require(hostedScrollView(InertTextView(text: hostile)))
    let textView = try #require(scrollView.documentView as? NSTextView)
    textView.checkTextInDocument(nil)
    #expect(textView.string == hostile, "shown exactly as written")
    let storage = try #require(textView.textStorage)
    var found: [NSAttributedString.Key] = []
    storage.enumerateAttributes(in: NSRange(location: 0, length: storage.length)) { attributes, _, _ in
        for key in [NSAttributedString.Key.link, .attachment] where attributes[key] != nil {
            found.append(key)
        }
    }
    #expect(found.isEmpty, "no link and no attachment anywhere")
}

@MainActor
@Test func theGuideEditorTypesWhatIsTyped() {
    let textView = NSTextView()
    PlainTextEditor.makePlain(textView)
    #expect(textView.isEditable)
    #expect(!textView.isRichText)
    #expect(!textView.isAutomaticQuoteSubstitutionEnabled)
    #expect(!textView.isAutomaticDashSubstitutionEnabled)
    #expect(!textView.isAutomaticLinkDetectionEnabled)
}

/// The scroll view SwiftUI made for `view`, hosted and laid out the way the
/// importer shows it.
@MainActor
private func hostedScrollView(_ view: InertTextView) -> NSScrollView? {
    let host = NSHostingView(rootView: view)
    host.frame = CGRect(x: 0, y: 0, width: 400, height: 300)
    host.layoutSubtreeIfNeeded()
    return firstScrollView(in: host)
}

@MainActor
private func firstScrollView(in view: NSView) -> NSScrollView? {
    if let scroll = view as? NSScrollView { return scroll }
    for subview in view.subviews {
        if let found = firstScrollView(in: subview) { return found }
    }
    return nil
}
