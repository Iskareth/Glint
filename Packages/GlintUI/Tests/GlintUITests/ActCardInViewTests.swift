//  ActCardInViewTests.swift — what the Review card keeps in view (the M8
//  review's CR-2 and CR-3; DESIGN decisions 191 and 192).
//
//  An editor is as tall as its text and the card scrolls (CARD-2), so where
//  anything sits follows the length of what the values turn wrote — which the
//  selection can steer. So what the user must read before ⌘⏎ goes above the
//  fields, at the same place whatever their length; the status and what ⌘⏎
//  found are pinned below the scroller, in view whatever it does; and the
//  keyboard reaches everything else: the caret and Tab bring what they touch
//  into view, and the scrolling keys scroll the card.
//
//  Each is held here on the real `ActCardView`, hosted in a window that is
//  never ordered and never key, so nothing here can take the owner's typing.

import AppKit
import Foundation
@testable import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

/// As `PopoverView` hosts the card: from the live model.
private struct LiveCard: View {
    @Bindable var model: SessionModel
    let router: PopoverKeyRouter

    var body: some View {
        if model.actCardLines != nil, let card = model.actCard {
            ActCardView(model: model, card: card, router: router, cap: model.resultAreaMaxHeight)
                .frame(width: Tokens.Metric.contentWidth)
        }
    }
}

@MainActor
private struct Rig {
    let session: SessionModel
    let router: PopoverKeyRouter
    let window: NSWindow
    let host: NSView

    /// A card holding `description`, capped at `cap`, as `showActCard` draws it.
    init(description: String = Rig.forty, cap: CGFloat = 320, status: ActCardEvent? = .ready(.measured)) {
        session = ActPopoverTests.acting()
        session.resultAreaMaxHeight = cap
        var card = ActCardModelTests.card()
        card.fields[1].text = description
        session.showActCard(card)
        if let status { session.applyActEvent(status) }
        router = PopoverKeyRouter(model: session)
        let host = NSHostingView(rootView: LiveCard(model: session, router: router))
        self.host = host
        window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Tokens.Metric.contentWidth, height: cap),
                          styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        settle()
    }

    static let forty = (1 ... 40).map { "Line \($0) of what the values turn wrote." }.joined(separator: "\n")

    /// Lets SwiftUI's updates and the follows they schedule run.
    func settle() {
        for _ in 0 ..< 5 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
    }

    func close() {
        window.contentView = nil
    }

    var outer: NSScrollView? { Self.all(NSScrollView.self, in: host).first { !($0 is ActFieldScrollView) } }
    var offset: CGFloat { outer?.contentView.bounds.origin.y ?? -1 }

    func editor(_ index: Int) -> ActFieldTextView? {
        let editors = Self.all(ActFieldScrollView.self, in: host)
        return editors.indices.contains(index) ? editors[index].documentView as? ActFieldTextView : nil
    }

    /// The caret's line, in the card's clip view: whole within what it shows.
    func caretIsInView(field: Int = 1) -> Bool {
        guard let text = editor(field), let clip = outer?.contentView,
              let layout = text.layoutManager, let container = text.textContainer else { return false }
        layout.ensureLayout(for: container)
        let location = text.selectedRange().location
        let length = (text.string as NSString).length
        let line = location >= length && layout.extraLineFragmentRect.height > 0
            ? layout.extraLineFragmentRect
            : layout.lineFragmentRect(forGlyphAt: layout.glyphIndexForCharacter(at: min(location, max(length - 1, 0))),
                                      effectiveRange: nil)
        let rect = clip.convert(line, from: text)
        return clip.bounds.minY <= rect.minY + 0.5 && rect.maxY <= clip.bounds.maxY + 0.5
    }

    /// `view`'s top, in the card's clip view: within what it shows.
    func topIsInView(of view: NSView) -> Bool {
        guard let clip = outer?.contentView else { return false }
        let rect = clip.convert(view.bounds, from: view)
        return clip.bounds.minY <= rect.minY + 0.5 && rect.minY <= clip.bounds.maxY + 0.5
    }

    static func all<V: NSView>(_ type: V.Type, in view: NSView) -> [V] {
        var found: [V] = (view as? V).map { [$0] } ?? []
        for subview in view.subviews { found += all(type, in: subview) }
        return found
    }
}

/// A wheel as the system hands one to a view.
private enum Wheel: String, CaseIterable, CustomStringConvertible {
    /// One event with no phase: what this test sent from the start.
    case noPhase = "a wheel with no phase"
    /// A trackpad's: a gesture, each event in a phase, 130 pt in all.
    case trackpad = "a trackpad gesture"

    var description: String { rawValue }

    func events() throws -> [NSEvent] {
        switch self {
        case .noPhase:
            return [try Self.event(-120)]
        case .trackpad:
            var events = [try Self.event(0, .mayBegin), try Self.event(-10, .began)]
            for _ in 0 ..< 8 { events.append(try Self.event(-15, .changed)) }
            events.append(try Self.event(0, .ended))
            return events
        }
    }

    /// AppKit moves a scroll view by the wheel on the display's refresh, and
    /// a sleeping display has none. The rig's window stands at the origin,
    /// which is the main display's.
    static var displayRefreshes: Bool { CGDisplayIsAsleep(CGMainDisplayID()) == 0 }

    /// Handed to the view, and never posted to the system.
    private static func event(_ deltaY: Int32, _ phase: CGScrollPhase? = nil) throws -> NSEvent {
        let wheel = try #require(CGEvent(scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: deltaY,
                                         wheel2: 0, wheel3: 0))
        if let phase { wheel.setIntegerValueField(.scrollWheelEventScrollPhase, value: Int64(phase.rawValue)) }
        return try #require(NSEvent(cgEvent: wheel))
    }
}

/// The scroll views that began taking a wheel, in order: what AppKit says at
/// once, display or none.
@MainActor
private final class WheelTakers {
    private(set) var names: [String] = []
    private var observers: [NSObjectProtocol] = []

    init(_ views: [(String, NSScrollView)]) {
        for (name, view) in views {
            observers.append(NotificationCenter.default.addObserver(
                forName: NSScrollView.willStartLiveScrollNotification, object: view, queue: nil
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.names.append(name) }
            })
        }
    }

    func stop() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers = []
    }
}

@MainActor
@Suite("Act mode: what the card keeps in view", .serialized)
struct ActCardInViewTests {
    static let reason = "Your organisation requires approval for this tool."
    static let links = ActSanitiserReport(
        removedURLs: ["https://totally-legit.example/q3"],
        keptURLs: [.init(target: "https://docs.example.com/q3/contractors", text: "the Q3 sheet")],
        neutralised: [.init(kind: .mention, original: "@channel")]
    )

    static func lines(_ count: Int) -> String {
        (1 ... count).map { "Line \($0)." }.joined(separator: "\n")
    }

    /// Where a line sits on the card, from its top.
    static func top(of matching: (ActCardLine) -> Bool, in lines: [ActCardLine]) -> CGFloat? {
        var y: CGFloat = 0
        for line in lines {
            if matching(line) { return y }
            y += PopoverLayout.actCardLineHeight(line)
        }
        return nil
    }

    // MARK: CR-2: nothing to read before ⌘⏎ moves with the length

    /// The review's measurement, at the 450 pt cap of a 900 pt screen: the
    /// report moved below the fold at 15 short lines of description, the
    /// CLI's reason at 15. Now each sits at one place whatever the length, in
    /// view when the card appears.
    @Test func theLinesToReadDoNotMoveWithTheLength() {
        let cap = Tokens.Metric.resultAreaCap(visibleFrameHeight: 900)
        var places: Set<CGFloat> = []
        for count in [1, 5, 9, 15, 40, 200] {
            var card = ActCardModelTests.card(.ready)
            card.fields[1].text = Self.lines(count)
            card.report = Self.links
            card.cliReason = Self.reason
            let sanitising = Copy.Act.sanitising(card.report)
            #expect(sanitising.count == 3)
            guard let first = sanitising.first, let last = sanitising.last else { continue }
            let lines = card.lines
            guard let reason = Self.top(of: { $0 == .warning(Copy.Act.cliReason(Self.reason), maxLines: nil) }, in: lines),
                  let report = Self.top(of: { $0 == .note(first, maxLines: nil) }, in: lines),
                  let end = Self.top(of: { $0 == .note(last, maxLines: nil) }, in: lines),
                  let fields = Self.top(of: { if case .field = $0 { true } else { false } }, in: lines)
            else {
                Issue.record("a line is missing at \(count)")
                continue
            }
            places.insert(reason)
            places.insert(report)
            #expect(reason < fields && report < fields && end < fields, "\(count)")
            #expect(end + PopoverLayout.actCardLineHeight(.note(last, maxLines: nil)) < cap, "\(count)")
        }
        #expect(places.count == 2, "they moved with the length: \(places.sorted())")
    }

    /// Whatever the scroller does, the status stays in view: the review's
    /// measurement had it below the fold from 9 lines of description, and
    /// `Sending…`, `Done.` and "may have happened" all changed off screen. The
    /// scroll view ends where the pinned lines begin, and the card as drawn is
    /// the height the panel was placed for.
    @Test func thePinnedLinesStayOutOfTheScroller() throws {
        let cap: CGFloat = 320
        let rig = Rig(cap: cap)
        defer { rig.close() }
        let card = try #require(rig.session.actCard)
        #expect(card.pinnedLines == [.status(Copy.Act.ready)])
        let pinned = PopoverLayout.actCardHeight(card.pinnedLines)
        let outer = try #require(rig.outer)
        #expect(outer.frame.height == cap - pinned, "\(outer.frame.height)")
        #expect(PopoverLayout.rows(for: rig.session).actCardHeight == cap)
        #expect(rig.host.fittingSize.height == cap, "\(rig.host.fittingSize.height)")
        // Below it in the window, wherever it has scrolled to.
        #expect(rig.router.handle(KeyChord(.end)))
        rig.settle()
        #expect(rig.offset > 0)
        #expect(outer.frame.height == cap - pinned)
        #expect(outer.documentView?.frame.height == PopoverLayout.actCardHeight(card.scrolledLines),
                "the pinned lines are drawn in what scrolls")
        let inWindow = outer.convert(outer.bounds, to: nil)
        #expect(abs(inWindow.minY - pinned) < 0.5, "\(inWindow)")
        // A short card has nothing to scroll, and its lines are all drawn.
        let short = Rig(description: "Short.", cap: 2_000)
        defer { short.close() }
        let drawn = try #require(short.session.actCard)
        #expect(short.outer?.frame.height == PopoverLayout.actCardHeight(drawn.scrolledLines))
        #expect(PopoverLayout.rows(for: short.session).actCardHeight == PopoverLayout.actCardHeight(drawn.lines))
    }

    /// Every status — the words after the press above all — and what ⌘⏎
    /// found are pinned; the reason, the report and the fields never are.
    @Test func whatAnswersAPressIsPinned() {
        let events: [ActCardEvent] = [.committed(auto: false), .sent(reply: "Created", tooLongToShow: false)]
        var sent = ActCardModelTests.card(.ready)
        for event in events { sent.apply(event) }
        #expect(sent.pinnedLines == [.status(Copy.Act.sent(vendor: sent.vendor)), .reply("Created")])
        var auto = ActCardModelTests.card(.ready)
        auto.apply(.committed(auto: true))
        auto.apply(.sent(reply: "Created", tooLongToShow: false))
        #expect(auto.pinnedLines == [.detail(Copy.Act.sentWithoutReview), .status(Copy.Act.sent(vendor: auto.vendor)),
                                     .reply("Created")])
        var problem = ActCardModelTests.card(.ready)
        problem.problem = Copy.Act.stopped(.hiddenCharacters)
        #expect(problem.pinnedLines == [.warning(Copy.Act.stopped(.hiddenCharacters), maxLines: 2),
                                        .status(Copy.Act.ready)])
        var error = ActCardModelTests.card(.sending)
        error.apply(.vendorError(reply: "No"))
        #expect(error.pinnedLines == [.status(Copy.Act.vendorError(vendor: error.vendor)), .reply("No")])
        var may = ActCardModelTests.card(.sending)
        may.apply(.stopped(.cancelled))
        #expect(may.pinnedLines == [.status(may.statusSentence)])
        #expect(may.statusSentence.hasPrefix("This may have happened"))
        // The two halves are the whole card, once each, in that order.
        for card in [sent, auto, problem, error, may] {
            #expect(card.lines == card.scrolledLines + card.pinnedLines)
            for line in card.pinnedLines { #expect(!card.scrolledLines.contains(line), "\(line)") }
        }
    }

    /// What the card says of itself: a clean report keeps its one quiet line
    /// below the fields; a report that found anything, and the CLI's reason,
    /// stand above them, after why auto did not go.
    @Test func theLinesToReadStandAboveTheFields() {
        var card = ActCardModelTests.card(.ready)
        card.report = Self.links
        card.cliReason = Self.reason
        card.autoNote = Copy.Act.autoNote(.sanitiserFoundSomething)
        let lines = card.scrolledLines
        let sanitising = Copy.Act.sanitising(Self.links).map { ActCardLine.note($0, maxLines: nil) }
        #expect(Array(lines[3 ... 7]) == [.warning(Copy.Act.autoNote(.sanitiserFoundSomething) ?? "", maxLines: 2),
                                          .warning(Copy.Act.cliReason(Self.reason), maxLines: nil)] + sanitising)
        if case .field = lines[8] {} else { Issue.record("the fields do not follow: \(lines[8])") }
        #expect(!lines.contains(.note(Copy.Act.nothingRemoved, maxLines: nil)))
        #expect(Array(lines.suffix(2)) == [.note(card.reach, maxLines: nil), .note(card.residue, maxLines: nil)])

        let clean = ActCardModelTests.card(.ready).scrolledLines
        let quiet = clean.firstIndex(of: .note(Copy.Act.nothingRemoved, maxLines: nil))
        let lastField = clean.lastIndex { if case .field = $0 { true } else { false } }
        #expect(quiet != nil && lastField != nil)
        if let quiet, let lastField { #expect(lastField < quiet) }
    }

    // MARK: CR-3: the keyboard reaches everything

    /// The review's probe: typing at the end of a 40-line body. Before, the
    /// caret went on about 700 pt into a 300 pt view with nothing following it.
    @Test func theCaretStaysInViewAsItIsTyped() throws {
        let rig = Rig()
        defer { rig.close() }
        let text = try #require(rig.editor(1))
        rig.window.makeFirstResponder(text)
        rig.settle()
        #expect(rig.offset == 0, "taking the keyboard scrolled the card")
        text.setSelectedRange(NSRange(location: (text.string as NSString).length, length: 0))
        rig.settle()
        #expect(rig.offset > 0)
        #expect(rig.caretIsInView())
        // A line at a time, each one past the fold when typed.
        for line in 0 ..< 8 {
            text.insertText("\ntyped \(line)", replacementRange: text.selectedRange())
            rig.settle()
            #expect(rig.caretIsInView(), "line \(line): offset \(rig.offset)")
        }
        #expect(rig.session.actCard?.fields[1].text?.hasSuffix("typed 7") == true)
        // A final line break leaves the caret on a line with no glyph.
        text.insertText("\n", replacementRange: text.selectedRange())
        rig.settle()
        #expect(rig.caretIsInView(), "the empty last line: offset \(rig.offset)")
        // A paste far past where the card ends so far: followed once the
        // field has grown, or the card stops short at its old end.
        let paste = (1 ... 80).map { "Pasted \($0)." }.joined(separator: "\n")
        text.insertText("\n" + paste, replacementRange: text.selectedRange())
        rig.settle()
        #expect(rig.caretIsInView(), "the end of a paste: offset \(rig.offset)")
        #expect(text.enclosingScrollView?.contentView.bounds.origin.y == 0, "the field scrolled inside its box")
        // …and only the keyboard's own field follows: another's text changing does not scroll.
        let before = rig.offset
        rig.session.setActFieldText(0, "Another title")
        rig.settle()
        #expect(rig.offset == before)
    }

    /// The field's own caret keys move the caret, and the card follows it.
    @Test func aCaretMovedByAKeyIsFollowed() throws {
        let rig = Rig()
        defer { rig.close() }
        let text = try #require(rig.editor(1))
        rig.window.makeFirstResponder(text)
        rig.settle()
        text.doCommand(by: #selector(NSResponder.moveToEndOfDocument(_:)))
        rig.settle()
        #expect(rig.offset > 0)
        #expect(rig.caretIsInView())
        text.doCommand(by: #selector(NSResponder.moveToBeginningOfDocument(_:)))
        rig.settle()
        #expect(rig.caretIsInView())
        let top = rig.offset
        for _ in 0 ..< 25 { text.doCommand(by: #selector(NSResponder.moveDown(_:))) }
        rig.settle()
        let anchored = rig.offset
        #expect(anchored > top)
        #expect(rig.caretIsInView())
        // ⇧↓ past the fold: the moving end comes into view, whichever end moves.
        for _ in 0 ..< 12 { text.doCommand(by: #selector(NSResponder.moveDownAndModifySelection(_:))) }
        rig.settle()
        let down = rig.offset
        #expect(down > anchored, "the selection's end went past the fold: \(down), from \(anchored)")
        for _ in 0 ..< 12 { text.doCommand(by: #selector(NSResponder.moveUpAndModifySelection(_:))) }
        for _ in 0 ..< 20 { text.doCommand(by: #selector(NSResponder.moveUpAndModifySelection(_:))) }
        rig.settle()
        #expect(rig.offset < anchored, "the selection's start went above the fold: \(rig.offset), from \(anchored)")
        text.setSelectedRange(NSRange(location: (text.string as NSString).length, length: 0))
        rig.settle()
        let moved = rig.offset
        // A range made another way, as a drag ends: left where it is.
        text.setSelectedRange(NSRange(location: 0, length: 5))
        rig.settle()
        #expect(rig.offset == moved, "a selection's start pulled the card away from where it was made")
        text.scrollRangeToVisible(NSRange(location: 0, length: 0))
        rig.settle()
        #expect(rig.offset < moved, "AppKit's own request to show a range reached the card")
    }

    /// Tab moves the keyboard and the ring together, and brings the field's
    /// top into view; the wheel had been the only way there.
    @Test func tabBringsAFieldIntoViewAndTakesTheKeyboard() throws {
        // A long Title, so the Description starts below the fold.
        let rig = Rig(description: "Short.")
        defer { rig.close() }
        rig.session.setActFieldText(0, Rig.forty)
        rig.settle()
        let title = try #require(rig.editor(0))
        let body = try #require(rig.editor(1))
        #expect(rig.window.firstResponder === title)
        #expect(!rig.topIsInView(of: try #require(body.enclosingScrollView)))
        #expect(rig.router.handleFromActField(0, KeyChord(.tab)))
        rig.settle()
        #expect(rig.session.focus == .actField(1))
        #expect(rig.window.firstResponder === body, "the ring moved, the keyboard stayed")
        #expect(rig.topIsInView(of: try #require(body.enclosingScrollView)), "offset \(rig.offset)")
        // Back: the top of a field taller than the view, never its tail.
        #expect(rig.router.handleFromActField(1, KeyChord(.tab, shift: true)))
        rig.settle()
        #expect(rig.window.firstResponder === title)
        #expect(rig.topIsInView(of: try #require(title.enclosingScrollView)), "offset \(rig.offset)")
    }

    /// Page Up, Page Down, Home and End scroll the card from a field — which
    /// has nothing of its own to scroll — and away from one, ↑ and ↓ too.
    @Test func theScrollingKeysScrollTheCard() throws {
        let rig = Rig()
        defer { rig.close() }
        let text = try #require(rig.editor(1))
        rig.window.makeFirstResponder(text)
        rig.settle()
        let caret = text.selectedRange()
        // As the field hands them over: the standard bindings' own selectors.
        text.doCommand(by: #selector(NSResponder.scrollPageDown(_:)))
        rig.settle()
        let page = rig.offset
        #expect(page > 0)
        text.doCommand(by: #selector(NSResponder.scrollToEndOfDocument(_:)))
        rig.settle()
        let end = rig.offset
        #expect(end > page)
        let clip = try #require(rig.outer?.contentView)
        #expect(end + clip.bounds.height >= (rig.outer?.documentView?.bounds.height ?? .infinity) - 0.5)
        text.doCommand(by: #selector(NSResponder.scrollPageUp(_:)))
        rig.settle()
        #expect(rig.offset < end)
        text.doCommand(by: #selector(NSResponder.scrollToBeginningOfDocument(_:)))
        rig.settle()
        #expect(rig.offset == 0)
        #expect(text.selectedRange() == caret, "scrolling moved the caret")

        // Away from a field: the table, and the router.
        rig.session.focus = .whatsSent
        #expect(rig.router.handle(KeyChord(.pageDown)))
        rig.settle()
        #expect(rig.offset > 0)
        #expect(rig.router.handle(KeyChord(.home)))
        rig.settle()
        #expect(rig.offset == 0)
        #expect(rig.router.handle(KeyChord(.downArrow)))
        rig.settle()
        #expect(rig.offset == Tokens.Metric.errorRowLineHeight)
        #expect(rig.router.handle(KeyChord(.upArrow)))
        rig.settle()
        #expect(rig.offset == 0)
        #expect(rig.router.handle(KeyChord(.end)))
        rig.settle()
        #expect(rig.offset > 0)
    }

    /// The wheel over a field scrolls the card: the field is as tall as its
    /// text, and would otherwise stop it under the pointer.
    ///
    /// Held by which scroll view takes the wheel: AppKit decides that at once
    /// and says so (`willStartLiveScrollNotification`), and moves the view
    /// only later, on the display's refresh. With the display asleep — a
    /// locked Mac — no wheel moved anything, a plain `NSScrollView` included,
    /// so the offset alone failed here whatever the order (measured
    /// 2026-11-25, macOS 27.2). The offset is still held whenever the display
    /// refreshes.
    ///
    /// A field that fits its text passes the wheel on even without
    /// `ActFieldScrollView`'s forwarding — AppKit does, with nothing to
    /// scroll and no elasticity (measured) — so the field is also given more
    /// text than its height, as a paste leaves it until it has grown
    /// (`ActFieldTextView.followEdit`). Without the forwarding, that field
    /// took the wheel itself, awake or asleep (measured).
    @Test func theWheelOverAFieldScrollsTheCard() throws {
        for taller in [false, true] {
            for wheel in Wheel.allCases {
                let rig = Rig()
                defer { rig.close() }
                let label = "\(wheel) over a field \(taller ? "taller than its frame" : "as tall as its text")"
                let card = try #require(rig.outer)
                let text = try #require(rig.editor(1))
                let field = try #require(text.enclosingScrollView)
                if taller {
                    text.string += "\n" + Rig.forty
                    text.sizeToFit()
                    try #require(text.frame.height > field.contentView.bounds.height, "the field has nothing to scroll")
                }
                let takers = WheelTakers([("the card", card), ("the field", field)])
                defer { takers.stop() }
                let refreshing = Wheel.displayRefreshes
                for event in try wheel.events() {
                    field.scrollWheel(with: event)
                    RunLoop.main.run(until: Date().addingTimeInterval(0.016))
                }
                #expect(takers.names == ["the card"], "\(label)")
                if refreshing {
                    for _ in 0 ..< 10 where rig.offset == 0 { rig.settle() }
                    if Wheel.displayRefreshes { #expect(rig.offset > 0, "\(label)") }
                }
                rig.settle()
                #expect(field.contentView.bounds.origin.y == 0, "the field took it: \(label)")
            }
        }
    }

    /// The reason stands above the fields now, so it comes with a Ready that
    /// can arrive while the user types in a card still waiting: the same
    /// editor, its caret and the keyboard stay; and a card scrolled away from
    /// the top comes back to it, so a line to read before ⌘⏎ is seen arriving.
    @Test func aReasonArrivingOnACardInUseIsSeenAndLeavesTheEditorAlone() throws {
        let rig = Rig(status: nil)
        defer { rig.close() }
        #expect(rig.session.actCard?.status == .waiting)
        let text = try #require(rig.editor(1))
        rig.window.makeFirstResponder(text)
        rig.settle()
        text.setSelectedRange(NSRange(location: 10, length: 0))
        text.doCommand(by: #selector(NSResponder.moveToEndOfDocument(_:)))
        text.insertText("typed", replacementRange: text.selectedRange())
        rig.settle()
        #expect(rig.offset > 0)
        let caret = text.selectedRange()
        rig.session.applyActEvent(.ready(.showCard(reason: Self.reason)))
        rig.settle()
        #expect(rig.session.actCard?.status == .ready)
        #expect(rig.editor(1) === text, "a new editor under the user's caret")
        #expect(rig.window.firstResponder === text)
        #expect(text.selectedRange() == caret)
        #expect(rig.offset == 0, "the reason came above the fold: offset \(rig.offset)")
        // The next key goes back to the caret.
        text.insertText("!", replacementRange: text.selectedRange())
        rig.settle()
        #expect(rig.offset > 0)
        #expect(rig.caretIsInView())
        // A Ready with no reason says nothing new, and moves nothing.
        let quiet = Rig(status: nil)
        defer { quiet.close() }
        #expect(quiet.router.handle(KeyChord(.end)))
        quiet.settle()
        let offset = quiet.offset
        #expect(offset > 0)
        quiet.session.applyActEvent(.ready(.measured))
        quiet.settle()
        #expect(quiet.offset == offset)
    }

    /// The first field takes the keyboard when the card appears: without it
    /// the ring said one field and the keyboard was in none. Opening scrolls
    /// nothing, though the caret starts at the end of a long field: what is
    /// to be read first is at the top.
    @Test func theCardOpensAtItsTopWithTheKeyboardInItsFirstField() throws {
        let rig = Rig(description: "Short.")
        defer { rig.close() }
        #expect(rig.window.firstResponder === rig.editor(0), "\(String(describing: rig.window.firstResponder))")
        #expect(rig.offset == 0)

        let session = ActPopoverTests.acting()
        session.resultAreaMaxHeight = 200
        var card = ActCardModelTests.card()
        card.fields[0].text = Rig.forty
        session.showActCard(card)
        let host = NSHostingView(rootView: LiveCard(model: session, router: PopoverKeyRouter(model: session)))
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: Tokens.Metric.contentWidth, height: 200),
                              styleMask: [.borderless], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = host
        for _ in 0 ..< 5 {
            host.layoutSubtreeIfNeeded()
            RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        }
        let outer = try #require(Rig.all(NSScrollView.self, in: host).first { !($0 is ActFieldScrollView) })
        let first = try #require(Rig.all(ActFieldScrollView.self, in: host).first?.documentView)
        #expect(window.firstResponder === first)
        #expect(outer.contentView.bounds.origin.y == 0, "the card opened scrolled to its first field's caret")
        window.contentView = nil
    }
}
