import AppKit
import Testing
@testable import GlintUI

// Regression, 2026-09-20. The result area showed exactly one line of a
// multi-line answer, with the text running off the right edge.
//
// Cause: the text view was built with a `.zero` frame while its container had
// `widthTracksTextView = true`, so the container width became `0 - 2 * inset`
// = -16 pt. A container with no positive width does not wrap, so the answer
// laid out as one endless line and `usedRect` reported one line's height — the
// panel then sized the area to that, faithfully.
//
// These assertions are on the geometry rather than on pixels, so they hold
// headless and would have caught it.

@MainActor
private func layOutResultText(_ text: String, textViewWidth: CGFloat, tracksWidth: Bool = false) -> (containerWidth: CGFloat, lines: Int, usedHeight: CGFloat) {
    let inset = CGSize(width: 8, height: 8)
    let storage = NSTextStorage()
    let layoutManager = NSLayoutManager()
    storage.addLayoutManager(layoutManager)
    let container = NSTextContainer(
        size: CGSize(width: Tokens.Metric.contentWidth - 2 * inset.width, height: CGFloat.greatestFiniteMagnitude)
    )
    container.widthTracksTextView = tracksWidth
    container.lineFragmentPadding = 0
    layoutManager.addTextContainer(container)

    let textView = NSTextView(frame: CGRect(x: 0, y: 0, width: textViewWidth, height: 0), textContainer: container)
    textView.isVerticallyResizable = true
    textView.isHorizontallyResizable = false
    textView.autoresizingMask = [.width]
    textView.textContainerInset = inset

    let scrollView = NSScrollView(frame: CGRect(x: 0, y: 0, width: Tokens.Metric.contentWidth, height: 120))
    scrollView.documentView = textView
    textView.maxSize = CGSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)

    storage.replaceCharacters(in: NSRange(location: 0, length: 0), with: text)
    scrollView.layoutSubtreeIfNeeded()
    layoutManager.ensureLayout(for: container)

    var lines = 0
    var glyph = 0
    while glyph < layoutManager.numberOfGlyphs {
        var effective = NSRange()
        _ = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &effective)
        lines += 1
        glyph = NSMaxRange(effective)
    }
    return (container.size.width, lines, layoutManager.usedRect(for: container).height)
}

/// The sentence from the owner's screenshot, which showed only its first line.
private let longAnswer = """
Thanks for the nudge. The revised section is very nearly done — I'll send it \
over this afternoon and flag anything that is still left open.
"""

@Test @MainActor func aLongResultWrapsWhateverTheFrameWidthIs() {
    // Both ends of the frame's life: before layout (zero) and after it in a
    // hosted popover (where tracking previously produced 688 pt).
    for width in [CGFloat(0), Tokens.Metric.contentWidth, Tokens.Metric.contentWidth * 2] {
        let atWidth = layOutResultText(longAnswer, textViewWidth: width)
        #expect(atWidth.containerWidth == Tokens.Metric.contentWidth - 16,
                "the text column must not depend on the frame; got \(atWidth.containerWidth) at frame width \(width)")
        #expect(atWidth.lines > 1)
    }
    let laid = layOutResultText(longAnswer, textViewWidth: Tokens.Metric.contentWidth)
    #expect(laid.containerWidth > 0, "a container with no positive width does not wrap at all")
    #expect(laid.containerWidth == Tokens.Metric.contentWidth - 16)
    #expect(laid.lines > 1, "the answer that fitted on one line in the bug report must wrap")
    #expect(laid.usedHeight > 20, "one line is about 14 pt; a wrapped answer must report more")
}

/// Whether AppKit still shows the bug. Measured present on macOS 15 (where it
/// was found, and where CI runs). macOS 27 no longer shows it (26B131,
/// measured 2026-11-16): the tracked container takes the scroll view's width
/// once the scroll view lays out — 336 pt, three lines — so there is nothing
/// left to pin there. macOS 26 is not measured and stays held to the pin.
/// The fix — a fixed column, never a tracked one — is kept on every system:
/// `aLongResultWrapsWhateverTheFrameWidthIs` holds it, unconditionally.
private let appKitZeroesATrackedContainer = ProcessInfo.processInfo.operatingSystemVersion.majorVersion < 27

/// The bug itself, pinned: build it the broken way and show the geometry goes
/// wrong, so nobody restores a `.zero` frame believing autoresizing covers it.
@Test(.enabled(if: appKitZeroesATrackedContainer, "macOS 27 no longer shows the AppKit bug this pins"))
@MainActor func aTrackedContainerOnAZeroWidthTextViewStopsWrapping() {
    // The historical cause, pinned: `widthTracksTextView = true` plus a text
    // view that has not been laid out yet. Kept as a test so the reason the
    // column is fixed cannot be forgotten and quietly reverted.
    let broken = layOutResultText(longAnswer, textViewWidth: 0, tracksWidth: true)
    #expect(broken.containerWidth <= 0)
    #expect(broken.lines == 1)
}
