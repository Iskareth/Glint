//  LegacyScrollerTests.swift — what a legacy scroller does to the popover and
//  the text views outside the companion window (DESIGN decision 248).
//
//  A legacy scroller — the default with an external mouse, or Show scroll bars ›
//  Always — is tiled **inside** its scroll view and takes 15 pt of its width.
//  The popover's column is fixed and its text measured at that width
//  (`PopoverLayout`), so a scroll view that loses 15 pt cuts text off rather than
//  wrapping it.
//
//  A windowless hosting view never tiles a scroller (`LayoutRegressionTests`),
//  so everything here is in a real, never-ordered window. And a scroll view has
//  its style set by AppKit when it moves to a window and when the preference
//  changes: `becomeLegacy` does here what the system does there, so these hold
//  whatever this Mac's own preference is. (Measured: in a test process a scroll
//  view moved to a window comes out legacy anyway, whatever
//  `NSScroller.preferredScrollerStyle` answers.)

import AppKit
@testable import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

@MainActor private var windowsKept: [NSWindow] = []

@MainActor
private func all<V: NSView>(_: V.Type, in root: NSView) -> [V] {
    var found: [V] = []
    func walk(_ view: NSView) {
        if let match = view as? V { found.append(match) }
        view.subviews.forEach(walk)
    }
    walk(root)
    return found
}

/// `view`, in a window that is never ordered front and never key.
@MainActor
private func windowed(_ view: some View, width: CGFloat, height: CGFloat) -> NSView {
    _ = NSApplication.shared
    let window = NSWindow(contentRect: CGRect(x: -10_000, y: -10_000, width: width, height: height),
                          styleMask: [.borderless], backing: .buffered, defer: false)
    window.alphaValue = 0
    let hosting = NSHostingView(rootView: AnyView(view))
    hosting.sizingOptions = []
    hosting.frame = CGRect(x: 0, y: 0, width: width, height: height)
    window.contentView?.addSubview(hosting)
    windowsKept.append(window)
    settle(hosting)
    return hosting
}

@MainActor
private func settle(_ host: NSView) {
    for _ in 0 ..< 6 {
        host.layoutSubtreeIfNeeded()
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
    }
    host.layoutSubtreeIfNeeded()
}

/// What AppKit does to every scroll view when a mouse is plugged in or the
/// setting changes: sets the style and tiles.
@MainActor
private func becomeLegacy(_ host: NSView) {
    for scrollView in all(NSScrollView.self, in: host) {
        scrollView.scrollerStyle = .legacy
        scrollView.tile()
    }
    NotificationCenter.default.post(name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil)
    settle(host)
}

/// A scroll view that has lost no width to a scroller.
@MainActor
private func expectWhole(_ scrollView: NSScrollView, width: CGFloat, _ name: String,
                         sourceLocation: SourceLocation = #_sourceLocation)
{
    #expect(scrollView.frame.width == width, "\(name): the scroll view is \(scrollView.frame.width) wide",
            sourceLocation: sourceLocation)
    #expect(scrollView.contentView.bounds.width == width,
            "\(name): \(scrollView.contentView.bounds.width) of \(width) left for the text",
            sourceLocation: sourceLocation)
    #expect(scrollView.scrollerStyle == .overlay, "\(name) has a legacy scroller", sourceLocation: sourceLocation)
}

// MARK: - The answer

@MainActor
private func answer(in host: NSView) throws -> (scroll: NSScrollView, text: NSTextView) {
    let scroll = try #require(all(NSScrollView.self, in: host).first {
        $0.documentView is NSTextView && !($0.documentView is FieldTextView)
    }, "the result area did not lay out")
    return (scroll, try #require(scroll.documentView as? NSTextView))
}

/// The answer's column is 336 pt of text inside an 8 pt inset, 344 pt from the
/// area's left edge: a clip view of 337 pt cuts the end of every full line, and
/// no test saw it, because the one that asks is windowless.
@MainActor
@Test func theAnswerKeepsItsColumnInAWindow() throws {
    let host = windowed(PopoverView(model: PopoverFixtures.model(for: .result)), width: 380, height: 500)
    let (scroll, text) = try answer(in: host)
    expectWhole(scroll, width: Tokens.Metric.contentWidth, "on moving to the window")
    let column = (text.textContainer?.size.width ?? 0) + 2 * text.textContainerInset.width
    #expect(column <= scroll.contentView.bounds.width, "\(column) of text in a clip of \(scroll.contentView.bounds.width)")

    becomeLegacy(host)
    expectWhole(scroll, width: Tokens.Metric.contentWidth, "after the preference changed")
}

/// A text view wider than its clip (`autoresizingMask` adds the clip's width to
/// the frame it was built with: 704 pt) would be a document to scroll sideways,
/// and the answer's start could be pushed out of view with no scroller to bring
/// it back. Found clean: with no horizontal scroller a sideways swipe moves
/// nothing, and the text is laid out in its fixed container whatever the frame.
@MainActor
@Test func theAnswerCannotBeScrolledSideways() throws {
    let host = windowed(PopoverView(model: PopoverFixtures.model(for: .result)), width: 380, height: 500)
    let (scroll, _) = try answer(in: host)
    // Handed to the view, and never posted to the system.
    let event = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 2,
                                     wheel1: 0, wheel2: -80, wheel3: 0))
    scroll.scrollWheel(with: try #require(NSEvent(cgEvent: event)))
    settle(host)
    #expect(scroll.contentView.bounds.origin.x == 0, "swiped \(scroll.contentView.bounds.origin.x) pt sideways")
}

// MARK: - The Review card

@MainActor
private struct Card {
    let session: SessionModel
    let host: NSView
    let router: PopoverKeyRouter

    /// A card long enough to scroll, capped as `showActCard` draws it.
    init() throws {
        session = ActPopoverTests.acting()
        session.resultAreaMaxHeight = 320
        var card = ActCardModelTests.card()
        card.fields[1].text = (1 ... 40).map { "Line \($0) of what the values turn wrote, long enough to wrap." }
            .joined(separator: "\n")
        session.showActCard(card)
        session.applyActEvent(.ready(.measured))
        let shown = try #require(session.actCard)
        let router = PopoverKeyRouter(model: session)
        self.router = router
        host = windowed(ActCardView(model: session, card: shown, router: router, cap: session.resultAreaMaxHeight).frame(width: Tokens.Metric.contentWidth),
                        width: 380, height: 340)
    }

    var outer: NSScrollView? { all(NSScrollView.self, in: host).first { !($0 is ActFieldScrollView) } }
}

/// The card's rows are drawn at the column's width and counted there
/// (`PopoverLayout.actCardLineHeight`), so its scroll view must lose nothing.
/// Under a legacy scroller it was 375 pt wide around a 360 pt clip, with the
/// scroller past the panel's own edge; `aSentenceRowIsTheColumnWide` is the 360.
@MainActor
@Test func theCardKeepsItsColumnUnderALegacyScroller() throws {
    let card = try Card()
    let outer = try #require(card.outer, "the card did not lay out")
    expectWhole(outer, width: Tokens.Metric.contentWidth, "on moving to the window")

    becomeLegacy(card.host)
    expectWhole(outer, width: Tokens.Metric.contentWidth, "after the preference changed")

    // A change of the model re-lays it out, and it stays.
    card.session.setActFieldText(1, "Short now.")
    settle(card.host)
    expectWhole(outer, width: Tokens.Metric.contentWidth, "after an update")
}

/// What is counted is what is drawn: each editor wraps at the width its lines
/// were counted at, and the card is the height the panel was placed for.
@MainActor
@Test func theCardIsTheSizeItWasCountedAtUnderALegacyScroller() throws {
    let card = try Card()
    becomeLegacy(card.host)
    let outer = try #require(card.outer)
    let editors = all(ActFieldScrollView.self, in: card.host)
    #expect(!editors.isEmpty)
    for editor in editors {
        #expect(editor.contentView.bounds.width == PopoverLayout.actEditorTextWidth)
        #expect(editor.scrollerStyle == .overlay || !editor.hasVerticalScroller)
    }
    let shown = try #require(card.session.actCard)
    #expect(outer.documentView?.frame.height == PopoverLayout.actCardHeight(shown.scrolledLines))
}

// MARK: - A sentence row

/// A glyph, a sentence pinned to the width it was counted at, and a trailing
/// `Spacer`, in an `HStack` with spacing, is 8 pt wider than the column: the
/// stack puts its spacing before the spacer too, however small the spacer. In
/// the Review card that made the whole scroll view 360 pt. Outside it the row
/// overflows its 352 pt frame, which centres it: 4 pt to the left of the column.
@MainActor
@Test func aSentenceRowIsTheColumnWide() {
    let width = Tokens.Metric.contentWidth
    let session = ActPopoverTests.acting()
    let router = PopoverKeyRouter(model: session)
    for line: ActCardLine in [.note("A note.", maxLines: nil), .warning("A warning.", maxLines: 2), .status("Ready.")] {
        let row = NSHostingView(rootView: ActCardRow(model: session, line: line, router: router))
        #expect(row.fittingSize.width == width, "\(line) is \(row.fittingSize.width) wide")
    }
    for line: ActLine in [.stopped("Stopped."), .mayHaveHappened("It may have happened.")] {
        let row = NSHostingView(rootView: ActLineView(line: line))
        #expect(row.fittingSize.width == width, "\(line) is \(row.fittingSize.width) wide")
    }
    let errorRow = NSHostingView(rootView: ErrorRow(presentation: Copy.error(.sourceAppDidNotReturn(appName: "Mail"))))
    #expect(errorRow.fittingSize.width == width, "the error row is \(errorRow.fittingSize.width) wide")
    let memory = NSHostingView(rootView: MemoryCardView(lines: [.sentence("Drafting."), .warning("A warning.")]))
    #expect(memory.fittingSize.width == width, "⌘S's card is \(memory.fittingSize.width) wide")
}

/// The field stands where it stands whatever row is above it: a row that
/// overflowed its frame moved the popover's content sideways.
@MainActor
@Test func anErrorDoesNotMoveThePopoversContentSideways() throws {
    func field(_ scenario: PopoverFixtures.Scenario) throws -> CGFloat {
        let host = windowed(PopoverView(model: PopoverFixtures.model(for: scenario)), width: 380, height: 500)
        let field = try #require(all(FieldScrollView.self, in: host).first, "\(scenario) has no field")
        return field.convert(field.bounds, to: host).minX
    }
    #expect(try field(.errorWithResult) == field(.result))
}

// MARK: - Found clean, and held there

/// The lists, the chip row and the field draw no scroller at all, so a legacy
/// one takes nothing from them, even told to be one.
@MainActor
@Test func nothingElseInThePopoverLosesWidthToAScroller() {
    for (scenario, name) in [(PopoverFixtures.Scenario.prompt, "the chip row"),
                             (.promptHistory, "the history"),
                             (.promptVoiceList, "the list")]
    {
        let host = windowed(PopoverView(model: PopoverFixtures.model(for: scenario)), width: 380, height: 420)
        becomeLegacy(host)
        for scrollView in all(NSScrollView.self, in: host) {
            #expect(!scrollView.hasVerticalScroller && !scrollView.hasHorizontalScroller, "\(name) has a scroller")
            #expect(scrollView.contentView.bounds.width == scrollView.frame.width, "\(name) lost width")
            #expect(scrollView.contentView.bounds.height == scrollView.frame.height, "\(name) lost height")
        }
    }
}

/// The skill's text and its editor keep their scroller, and wrap inside what it
/// leaves: their column is not fixed and nothing counts their lines. Cut off
/// only if the text were wider than the clip.
@MainActor
@Test func theSkillTextWrapsInsideALegacyScroller() {
    let long = String(repeating: "A long line of a skill, far too long for one line. ", count: 100)
    let views: [(String, AnyView)] = [
        ("the importer's preview", AnyView(InertTextView(text: long))),
        ("the editor", AnyView(PlainTextEditor(text: .constant(long), accessibilityLabel: "Guide"))),
    ]
    for (name, view) in views {
        let host = windowed(view, width: 400, height: 200)
        becomeLegacy(host)
        guard let scroll = all(NSScrollView.self, in: host).first, let text = scroll.documentView as? NSTextView else {
            Issue.record("\(name) did not lay out")
            continue
        }
        let clip = scroll.contentView.bounds.width
        let column = (text.textContainer?.size.width ?? .infinity) + 2 * text.textContainerInset.width
        #expect(column <= clip, "\(name): \(column) of text in a clip of \(clip)")
        #expect(text.frame.width == clip, "\(name): the document is \(text.frame.width) wide in a clip of \(clip)")
    }
}
