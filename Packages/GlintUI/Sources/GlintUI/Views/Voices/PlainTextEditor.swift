//  PlainTextEditor.swift — the style guide's editor (M5 lane B; in Settings ›
//  Voice and onboarding's Your voice since M6a, D27).
//
//  What is typed here is sent to the model as typed, so the editor changes
//  nothing on its own: plain text, no smart quotes or dashes, no text
//  replacement or autocorrection, no link or data detection. SwiftUI's
//  `TextEditor` follows the system's substitution settings and cannot be
//  told otherwise on macOS 14, hence an `NSTextView`.
//
//  It draws no bezel and no background of its own: the companion window's
//  well around it (`LibraryTextWell`) is its frame, and its fixed height is
//  the caller's — the text scrolls inside it, the pane in its column.

import AppKit
import SwiftUI

struct PlainTextEditor: NSViewRepresentable {
    @Binding var text: String
    var accessibilityLabel: String

    func makeCoordinator() -> Coordinator { Coordinator(text: $text) }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSTextView.scrollableTextView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = false
        if let textView = scrollView.documentView as? NSTextView {
            Self.makePlain(textView)
            textView.drawsBackground = false
            textView.string = text
            textView.delegate = context.coordinator
            textView.setAccessibilityLabel(accessibilityLabel)
        }
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.text = $text
        guard let textView = scrollView.documentView as? NSTextView, textView.string != text else { return }
        textView.string = text
    }

    /// Editable, and otherwise as inert as the preview.
    static func makePlain(_ textView: NSTextView) {
        InertTextView.makeInert(textView)
        textView.isEditable = true
        textView.allowsUndo = true
        textView.font = .monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var text: Binding<String>

        init(text: Binding<String>) {
            self.text = text
        }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            text.wrappedValue = textView.string
        }
    }
}
