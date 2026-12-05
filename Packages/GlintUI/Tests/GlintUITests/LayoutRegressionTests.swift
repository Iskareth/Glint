//  LayoutRegressionTests.swift — the three layout faults the M1 review found,
//  each pinned so it cannot come back.
//
//    1. The chip row rendered its chips cut off at the bottom, with a scrollbar
//       line under them. The cause is a horizontal `ScrollView`: unless its
//       indicators are `.never` it reserves a **legacy** horizontal scroller,
//       so the backing `NSScrollView` is 15 pt taller than the 22 pt slot
//       SwiftUI gives it and the `.frame(height:)` clips what is drawn.
//       Reproducing it needs a real `NSWindow` — a windowless hosting view
//       never tiles a scroller — which is why `windowed(_:)` exists below.
//    2. The result text had a border drawn tight around it, with the text
//       touching its own box.
//    3. The popover was placed on a 44 pt placeholder height, so a selection low
//       on screen got a popover clamped shorter than its content.
//
//  Everything here is off-screen: pure arithmetic, or an `NSHostingView` laid
//  out in a borderless transparent window positioned far outside any display.
//  None of it needs an engine or Accessibility, and nothing is ever ordered
//  front, so a test run never puts a window on the screen.

import AppKit
import SwiftUI
import Testing
@testable import GlintUI

// MARK: - Helpers

@MainActor
private func hosted(_ view: some View, width: CGFloat = 380, height: CGFloat) -> NSHostingView<AnyView> {
    let hosting = NSHostingView(rootView: AnyView(view))
    hosting.sizingOptions = []
    hosting.frame = CGRect(x: 0, y: 0, width: width, height: height)
    hosting.layoutSubtreeIfNeeded()
    return hosting
}

/// A hosting view inside a real window, laid out and then let settle.
///
/// AppKit tiles a scroll view's scrollers a run-loop turn after the first
/// layout, and only for a view that is in a window: measured on this machine, a
/// windowless hosting view reports the chip row at 352 × 22 pt whether its
/// indicators are `.hidden` or `.never`, while in a window `.hidden` becomes
/// 352 × 37 pt with a 15 pt legacy scroller. The window is borderless (so
/// AppKit does not constrain it back on-screen), transparent and never ordered
/// front; the returned hosting view keeps it alive.
@MainActor
private func windowed(
    _ view: some View,
    width: CGFloat = 380,
    height: CGFloat
) -> NSHostingView<AnyView> {
    // The shared application before any window, and one throwaway window
    // before the one being measured (see `warmUpScrollerTiling`).
    _ = NSApplication.shared
    warmUpScrollerTiling()
    let window = NSWindow(
        contentRect: CGRect(x: -10_000, y: -10_000, width: width, height: height + 40),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    window.alphaValue = 0
    let hosting = NSHostingView(rootView: AnyView(view))
    hosting.sizingOptions = []
    hosting.frame = CGRect(x: 0, y: 0, width: width, height: height)
    window.contentView?.addSubview(hosting)
    window.layoutIfNeeded()
    hosting.layoutSubtreeIfNeeded()
    windowsUnderTest.append(window)
    return hosting
}

/// The **first** window a process makes does not tile its scrollers: measured
/// here, a lone windowed test passes against the very code the M1 review
/// photographed, while the same test after any other window fails. So the first
/// call makes a throwaway window with a horizontal scroll view in it and lets
/// AppKit settle on it — after that every window behaves like the app's.
@MainActor
private func warmUpScrollerTiling() {
    guard !hasWarmedUp else { return }
    hasWarmedUp = true
    let window = NSWindow(
        contentRect: CGRect(x: -10_000, y: -10_000, width: 100, height: 100),
        styleMask: [.borderless],
        backing: .buffered,
        defer: false
    )
    window.alphaValue = 0
    let hosting = NSHostingView(rootView: AnyView(
        ScrollView(.horizontal) { Color.clear.frame(width: 400, height: 22) }.frame(width: 100, height: 22)
    ))
    hosting.sizingOptions = []
    hosting.frame = CGRect(x: 0, y: 0, width: 100, height: 22)
    window.contentView?.addSubview(hosting)
    window.layoutIfNeeded()
    hosting.layoutSubtreeIfNeeded()
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    hosting.layoutSubtreeIfNeeded()
    windowsUnderTest.append(window)
}

@MainActor
private var hasWarmedUp = false

/// Runs the main run loop in slices until `condition` holds or the deadline
/// passes, laying the hosting view out again on each one.
///
/// The scroller is tiled a run-loop turn or two after the first layout, so a
/// bare `layoutSubtreeIfNeeded()` always sees the innocent state. The condition
/// is the **fault**: a run against the fix pumps for the whole timeout and
/// reports that it never appeared, and a run against the fault stops as soon as
/// it does.
@MainActor
private func pump(
    _ hosting: NSView,
    until condition: () -> Bool,
    timeout: TimeInterval = 0.8
) {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        RunLoop.main.run(until: Date().addingTimeInterval(0.02))
        hosting.layoutSubtreeIfNeeded()
        if condition() { return }
    }
}

/// Windows outlive the call that made them (a hosting view's window is weak
/// from the view's side), so they are held here for the process's lifetime
/// rather than closed mid-measurement.
@MainActor
private var windowsUnderTest: [NSWindow] = []

@MainActor
private func descendants<V: NSView>(of type: V.Type, in root: NSView) -> [V] {
    var found: [V] = []
    func walk(_ view: NSView) {
        if let match = view as? V { found.append(match) }
        view.subviews.forEach(walk)
    }
    walk(root)
    return found
}

/// The result area's scroll view: the one whose text view is not the prompt
/// field's. Both are scroll views around a text view now, and whichever the
/// hierarchy lists first is not a fact to rely on.
@MainActor
private func resultScrollView(in root: NSView) -> NSScrollView? {
    descendants(of: NSScrollView.self, in: root).first {
        $0.documentView is NSTextView && !($0.documentView is FieldTextView)
    }
}

@MainActor
private func resultTextView(in root: NSView) -> NSTextView? {
    resultScrollView(in: root)?.documentView as? NSTextView
}

// MARK: - 1. The chip row (retired with M10a)
//
// The chip row's eight tests went with the row (DESIGN decision 327: the
// popover offers no chips, and `ChipRow` and its overflow arithmetic,
// `ChipRowLayout`, were deleted by the shell). What they held — a row never
// drawn in part, a fade that says there is more — has no view left to hold
// it of; that no chip turn is offered at all is `SpotlightWiringGrepTests
// .appOffersNoChips`. The chip font's widths are still a token, measured
// below.

@MainActor
@Test func chipWidthsAreMeasuredFromTheChipFontNotGuessed() {
    // The fade arithmetic is only right if the widths it is given are the widths
    // SwiftUI lays out. `Tokens.Metric.chipWidth(title:)` is what ties the two
    // together; these are the rendered widths of the Edit chips.
    let expected: [String: CGFloat] = [
        "Polish": 50, "Shorter": 58, "Friendlier": 67,
        "More formal": 80, "Fix grammar": 82, "Translate": 66,
    ]
    for (title, width) in expected {
        #expect(Tokens.Metric.chipWidth(title: title) == width,
                "\(title) measured \(Tokens.Metric.chipWidth(title: title))")
    }
    // And a very short title still gets the minimum.
    #expect(Tokens.Metric.chipWidth(title: "A") == Tokens.Metric.chipMinWidth)
}

// MARK: - The context line (retired with M10a)
//
// The context line's four width tests went with the line (DESIGN decisions
// 301, 305 and 314: no context line, no tag). Its job — what goes, named
// before ⏎ — is the model & effort list's first line, checked as drawn at ⏎
// against the request (`SendDisclosureTests`, `SendLineTests`); its controls'
// stops moved to the two icons, the memory icon and Pin in the corner
// (`SpotlightKeyTests`, `KeyMapTests`).

// MARK: - 2. The result area

@MainActor
@Test func theResultAreaInsetsItsTextOnEverySide() {
    let hosting = hosted(PopoverView(model: PopoverFixtures.model(for: .result)), height: 400)
    let textView = resultTextView(in: hosting)
    #expect(textView != nil)
    guard let textView else { return }
    let inset = Tokens.Metric.resultAreaInset
    #expect(textView.textContainerInset.width == inset)
    #expect(textView.textContainerInset.height == inset)
    // One inset, equal on every side: `lineFragmentPadding` would add a second
    // horizontal-only one.
    #expect(textView.textContainer?.lineFragmentPadding == 0)
    // The first line starts at the inset, on both axes.
    #expect(textView.textContainerOrigin == CGPoint(x: inset, y: inset))
    // And the text column is the content width less the inset.
    #expect(textView.textContainer?.size.width == Tokens.Metric.contentWidth - 2 * inset)
}

@MainActor
@Test func theResultAreaDrawsNoAppKitFocusRing() {
    // DESIGN §6.3 defines one focus indication — `color.focus`, 2 pt, on the
    // control's own shape. AppKit's default ring is a second one, drawn tight
    // around the text, and it is what the review reported as "a blue border
    // with no padding".
    let hosting = hosted(PopoverView(model: PopoverFixtures.model(for: .result)), height: 400)
    let textView = resultTextView(in: hosting)
    #expect(textView?.focusRingType == NSFocusRingType.none)
    let scroll = resultScrollView(in: hosting)
    #expect(scroll?.focusRingType == NSFocusRingType.none)
    // The area keeps an overlay scroller whatever the system preference is, so
    // a legacy scroller never takes 15 pt out of the 352 pt column.
    #expect(scroll?.scrollerStyle == .overlay)
}

@MainActor
@Test func theReportedResultHeightIncludesTheInset() {
    // The inset is real height. Reporting `usedRect` alone would give the area a
    // frame two insets too short, and the last line would be clipped by exactly
    // the padding that was added to stop the text touching its edge.
    let store = ResultTextStore(text: PopoverFixtures.sampleResult)
    var reported: CGFloat = 0
    let view = ResultTextView(store: store, onContentHeightChange: { reported = $0 })
    let hosting = hosted(view.frame(width: Tokens.Metric.contentWidth), width: 380, height: 400)
    guard let textView = resultTextView(in: hosting),
          let layoutManager = textView.layoutManager,
          let container = textView.textContainer else {
        Issue.record("the result area did not lay out")
        return
    }
    layoutManager.ensureLayout(for: container)
    let used = layoutManager.usedRect(for: container).height
    #expect(used > 0)
    #expect(abs(reported - (used + 2 * Tokens.Metric.resultAreaInset)) < 0.5,
            "reported \(reported) for a used rect of \(used)")
}

@MainActor
@Test func aFreshlyAttachedResultAreaStartsAtTheTop() {
    // A text view whose document grows while its clip view is still one line
    // tall ends up scrolled to the bottom, and the first thing the user sees is
    // the end of the answer with the top inset scrolled out of view.
    let store = ResultTextStore(text: PopoverFixtures.sampleResult)
    let storage = NSTextStorage()
    let layoutManager = NSLayoutManager()
    storage.addLayoutManager(layoutManager)
    let unbounded = CGFloat.greatestFiniteMagnitude
    let container = NSTextContainer(size: CGSize(width: 336, height: unbounded))
    layoutManager.addTextContainer(container)
    let textView = NSTextView(frame: CGRect(x: 0, y: 0, width: 352, height: 40), textContainer: container)
    textView.isVerticallyResizable = true
    let scrollView = NSScrollView(frame: CGRect(x: 0, y: 0, width: 352, height: 40))
    scrollView.documentView = textView
    textView.maxSize = CGSize(width: unbounded, height: unbounded)

    scrollView.contentView.scroll(to: CGPoint(x: 0, y: 120))
    scrollView.reflectScrolledClipView(scrollView.contentView)
    #expect(scrollView.contentView.bounds.origin.y > 0)

    store.attach(textView: textView, scrollView: scrollView)
    #expect(scrollView.contentView.bounds.origin.y == 0)
}

/// A scroll key away from the end of an answer stops the stream following it,
/// and one back to the end starts it again. The arithmetic is shared with the
/// Review card's scroller now (`NSScrollView.perform`), and this half is the
/// answer's own.
@MainActor
@Test func aScrollKeyDecidesWhetherTheStreamFollows() {
    let store = ResultTextStore()
    let layoutManager = NSLayoutManager()
    let storage = NSTextStorage()
    storage.addLayoutManager(layoutManager)
    let unbounded = CGFloat.greatestFiniteMagnitude
    let container = NSTextContainer(size: CGSize(width: 336, height: unbounded))
    layoutManager.addTextContainer(container)
    let textView = NSTextView(frame: CGRect(x: 0, y: 0, width: 352, height: 40), textContainer: container)
    textView.isVerticallyResizable = true
    textView.maxSize = CGSize(width: unbounded, height: unbounded)
    let scrollView = NSScrollView(frame: CGRect(x: 0, y: 0, width: 352, height: 40))
    scrollView.documentView = textView
    store.attach(textView: textView, scrollView: scrollView)
    func append() {
        store.append(String(repeating: "A line of the answer.\n", count: 20))
        layoutManager.ensureLayout(for: container)
        textView.sizeToFit()
        // The next delta is the one that finds the document grown.
        store.append(" ")
    }
    append()
    store.scroll(.top)
    #expect(scrollView.contentView.bounds.origin.y == 0)
    append()
    #expect(scrollView.contentView.bounds.origin.y == 0, "the stream pulled the reader back down")
    store.scroll(.bottom)
    let end = scrollView.contentView.bounds.origin.y
    #expect(end > 0)
    append()
    #expect(scrollView.contentView.bounds.origin.y > end, "the stream stopped following from the end")
}

// MARK: - 3. The popover is placed on the height it actually needs

@MainActor
@Test func popoverLayoutRowsMatchTheRenderedPopover() {
    // The panel places itself from `PopoverLayout.rows(for:)` before any view
    // exists (DESIGN §8.3 needs a height to choose below / above / beside). If
    // this drifts from what `PopoverView` renders, the panel is placed for a
    // popover that is not the one it then shows — which is the whole of fault 3.
    for scenario in PopoverFixtures.Scenario.allCases {
        let model = PopoverFixtures.model(for: scenario)
        let rows = PopoverLayout.rows(for: model)
        let arithmetic = PopoverLayout.height(of: rows)
        let rendered = NSHostingView(rootView: AnyView(PopoverView(model: model))).fittingSize.height
        if rows.resultAreaHeight > 0 {
            // The result area's real height is the text's, which only the laid
            // out text view knows; the arithmetic uses the floor, so it is a
            // lower bound. Everything above it still has to be accounted for.
            #expect(arithmetic <= rendered + 1,
                    "\(scenario.rawValue): arithmetic \(arithmetic) > rendered \(rendered)")
            #expect(arithmetic > Tokens.Metric.statusLineHeight)
        } else {
            #expect(abs(arithmetic - rendered) <= 1,
                    "\(scenario.rawValue): arithmetic \(arithmetic), rendered \(rendered)")
        }
    }
}

@MainActor
@Test func noRowIsAllocatedLessThanTheTokenItIsMadeOf() throws {
    // Row by row, against DESIGN §6.5's element table as M10a rewrites it.
    // Every one of these is a fixed frame in the view; the test is here
    // because a flexible one would pass a height test and still render a row
    // cut in half. Measured through public layout only.
    let model = PopoverFixtures.model(for: .prompt)

    // No row can be given less than its token: offered no height at all, the
    // popover still takes the whole of the rows' arithmetic. A flexible row
    // is where it would give way.
    let arithmetic = PopoverLayout.height(of: PopoverLayout.rows(for: model))
    let squeezed = NSHostingController(rootView: PopoverView(model: model))
        .sizeThatFits(in: CGSize(width: Tokens.Metric.popoverWidth, height: 0))
    // The density this assumes is the main screen's: layout rounds up to its
    // pixel grid. Never less than the arithmetic, never more than it rounded
    // up to one pixel.
    let scale = NSScreen.main?.backingScaleFactor ?? 1
    let onTheGrid = (arithmetic * scale).rounded(.up) / scale
    #expect(squeezed.height >= arithmetic && squeezed.height <= onTheGrid,
            "offered no height, the popover took \(squeezed.height) pt of \(arithmetic) (\(onTheGrid) on a \(scale)× grid)")

    // The bar's field row is 48 pt whatever height it is offered (M10a; the
    // capsule's 44 pt pill before it).
    let router = PopoverKeyRouter(model: model)
    let row = NSHostingController(rootView: SpotlightFieldRow(model: model, router: router)
        .frame(width: Tokens.Metric.popoverWidth))
    for offered: CGFloat in [0, SpotlightMetric.barHeight, 1000] {
        let size = row.sizeThatFits(in: CGSize(width: Tokens.Metric.popoverWidth, height: offered))
        #expect(size == CGSize(width: Tokens.Metric.popoverWidth, height: SpotlightMetric.barHeight),
                "offered \(offered) pt, the bar's row was \(size)")
    }
}

@Test func placingOnTheRealHeightFlipsAbovePratherThanClampingBelow() {
    // The fault, as arithmetic. An anchor 160 pt above the bottom of the screen
    // has room for a 44 pt popover below it and not for a 149 pt one. Placed on
    // the placeholder the panel used to pass, it goes below and is then clamped
    // short; placed on the height it actually needs, DESIGN §8.3's flip takes it
    // above the anchor at full height.
    let screen = ScreenGeometry(
        frame: CGRect(x: 0, y: 0, width: 1440, height: 900),
        visibleFrame: CGRect(x: 0, y: 0, width: 1440, height: 875)
    )
    let anchor = CGRect(x: 600, y: 160, width: 200, height: 16)
    // M10a: the card a one-line error grows the bar into, 180 pt, against
    // the bar's 48.
    let real = PopoverLayout.height(of: PopoverLayout.errorWithoutResult())

    let placeholder = Placement.popover(
        anchor: anchor, contentHeight: SpotlightMetric.barHeight, screens: [screen], mainScreen: screen
    )
    #expect(placeholder.edge == .below)
    // …and growing that placement to the real height is what clipped the
    // popover: the space below simply is not there.
    let clamped = Placement.resized(placeholder, toHeight: real)
    #expect(clamped.visibleRect.height < real)
    #expect(clamped.isHeightConstrained)

    let placed = Placement.popover(
        anchor: anchor, contentHeight: real, screens: [screen], mainScreen: screen
    )
    #expect(placed.edge == .above)
    #expect(placed.visibleRect.height == real)
    #expect(!placed.isHeightConstrained)
}

@MainActor
@Test func aFreshPromptIsNotPlacedOnThePreviousResultsHeight() {
    // The panel controller lives as long as the app, so the last height
    // SwiftUI reported is still there when the next popover opens. It is a
    // floor only for a session that carries a result area; a Prompt that took
    // the `max` with it was placed for a ~567 pt popover — the flip above, or
    // the side branch — and then shrank to 149 pt.
    let prompt = PopoverLayout.height(of: PopoverLayout.bar())
    #expect(PopoverLayout.placementHeight(contentHeight: prompt, measured: 567, hasResultArea: false)
        == prompt)
    #expect(PopoverLayout.placementHeight(contentHeight: prompt, measured: 0, hasResultArea: false)
        == prompt)
    // A retained result keeps it: the arithmetic knows only the status-line
    // floor for the area, so the measured height is the real one.
    #expect(PopoverLayout.placementHeight(contentHeight: prompt, measured: 567, hasResultArea: true)
        == 567)
    // Never below the bar, whatever it is handed (M10a; the capsule before).
    #expect(PopoverLayout.placementHeight(contentHeight: 0, measured: 0, hasResultArea: false)
        == SpotlightMetric.barHeight)
}

@MainActor
@Test func aPromptPopoverAsksForTheHeightTheTableGivesIt() {
    // What the panel now hands to `Placement.popover`, for the state the review
    // was looking at.
    let model = PopoverFixtures.model(for: .prompt)
    // M10a: the bare bar — no chip row, no context line, no footer.
    #expect(PopoverLayout.rows(for: model) == PopoverLayout.bar())
    let notice = PopoverFixtures.model(for: .excludedApp)
    #expect(PopoverLayout.rows(for: notice) == PopoverLayout.noticeSurface())
    let card = PopoverFixtures.model(for: .engineMissing)
    #expect(PopoverLayout.rows(for: card) == PopoverLayout.card())
}

// MARK: - The material

@MainActor
@Test func theVibrancyViewIsNotInsideAnyFilter() {
    // The rule item 7 turned on: no `.clipShape`, `.shadow` or `.opacity` above
    // the `NSVisualEffectView`, because each of those composites it offscreen
    // and a `.behindWindow` blur has no backdrop there. The corner is the view's
    // own `maskImage`, observable on the view itself. M10a: the material is
    // the path before macOS 26 (forced here, since this Mac draws Liquid
    // Glass), the bar's own radius, and no shadow at all — nothing is drawn
    // behind the glass either (decision 307).
    defer { SpotlightSurface.override = nil }
    SpotlightSurface.override = .material
    let hosting = hosted(PopoverView(model: PopoverFixtures.model(for: .prompt)), height: 149)
    let effects = descendants(of: NSVisualEffectView.self, in: hosting)
        .filter { $0 is VisualEffectBackground.MaterialView }
    #expect(effects.count == 1, "expected exactly one vibrancy view under the bar, found \(effects.count)")
    #expect(descendants(of: BeadMaterial.MaterialView.self, in: hosting).count == 3,
            "the two beads and the memory bead each fade on their own material")
    guard let effect = effects.first else { return }
    #expect(effect.blendingMode == .behindWindow)
    // A non-activating panel is never "active", so the state may not follow it.
    #expect(effect.state == .active)
    #expect(effect.isEmphasized == false)
    #expect(effect.maskImage != nil, "the corner must be the view's own mask")
    #expect(effect.maskImage?.capInsets.top == SpotlightMetric.barRadius)
    guard let layer = effect.layer else {
        Issue.record("the vibrancy view is not layer-backed")
        return
    }
    #expect(layer.masksToBounds == false)
    #expect(layer.shadowOpacity == 0, "no shadow behind the glass")
}

@MainActor
@Test func theMaterialsMaskIsBuiltOncePerRadiusNotOncePerUpdate() {
    // `updateNSView` runs on every model change — every streamed delta, every
    // focus move. Assigning a fresh `NSImage` each time makes the vibrancy view
    // rebuild and redraw its mask, which is one of the ways a `.behindWindow`
    // blur re-resolves visibly (M1 review item 7).
    let view = VisualEffectBackground.MaterialView()
    let radius = Tokens.Shape.popoverRadius
    #expect(VisualEffectBackground.needsMask(view, cornerRadius: radius),
            "a view with no mask needs one")
    view.cornerRadius = radius
    view.maskImage = VisualEffectBackground.mask(cornerRadius: radius)
    #expect(!VisualEffectBackground.needsMask(view, cornerRadius: radius),
            "the mask was rebuilt for a radius it already has")
    #expect(VisualEffectBackground.needsMask(view, cornerRadius: radius + 1),
            "a new radius has to be rebuilt")
    // And the image really is resizable, which is what lets one serve every
    // popover height.
    #expect(view.maskImage?.capInsets.top == radius)
    #expect(view.maskImage?.resizingMode == .stretch)
}

@MainActor
@Test func increaseContrastReplacesTheMaterialEntirely() {
    // DESIGN §10: the vibrancy is replaced by an opaque `windowBackgroundColor`,
    // not merely covered.
    // M10a: on the material path, so the absence is not this Mac's Liquid
    // Glass drawing none anyway.
    defer {
        DesignContextOverride.current = nil
        SpotlightSurface.override = nil
    }
    SpotlightSurface.override = .material
    let glass = hosted(PopoverView(model: PopoverFixtures.model(for: .prompt)), height: 149)
    #expect(!descendants(of: NSVisualEffectView.self, in: glass).isEmpty, "the material path draws a material")
    DesignContextOverride.current = DesignContext(reduceMotion: false, opaqueChrome: true, dark: false)
    let hosting = hosted(PopoverView(model: PopoverFixtures.model(for: .prompt)), height: 149)
    #expect(descendants(of: NSVisualEffectView.self, in: hosting).isEmpty)
}

@Test func theMaterialFollowsTheAppearance() {
    // DESIGN §6.3: `.popover` in light, `.hudWindow` in dark.
    #expect(Tokens.Palette.material(dark: false) == .popover)
    #expect(Tokens.Palette.material(dark: true) == .hudWindow)
}

// MARK: - The error row counts the lines it then draws

@MainActor
@Test func aTwoLineErrorSentenceIsCountedBeforeThePopoverIsPlaced() {
    let short = PopoverLayout.errorSentenceLines("Nothing came back.")
    #expect(short == 1)
    let long = PopoverLayout.errorSentenceLines(String(repeating: "A long error sentence. ", count: 8))
    #expect(long == Tokens.Metric.errorRowMaxLines)
}

@MainActor
@Test func theErrorRowDefaultSymbolIsTheOneTheArithmeticUses() {
    // `PopoverLayout` mirrors the model type's default so the arithmetic has no
    // dependency on it; if one moves, this says so.
    let presentation = ErrorPresentation(sentence: "x", actionTitle: "y", action: .paste)
    #expect(presentation.symbolName == PopoverLayout.defaultErrorSymbol)
}

@MainActor
@Test func theErrorSentenceWidthComesFromTheRenderedGlyphNotItsPointSize() {
    // An SF Symbol's width is not its point size: at 13 pt
    // `exclamationmark.circle.fill` renders 15 pt wide. Counting against
    // 352 − 13 − 8 = 331 pt while the row lays the sentence out in less is how
    // a two-line sentence was counted as one.
    let width = PopoverLayout.errorSentenceWidth()
    let naive = Tokens.Metric.contentWidth - Tokens.Metric.rowGlyphSize - Tokens.Metric.glyphGap
    #expect(width < naive)
    #expect(PopoverLayout.rowGlyphWidth(symbolName: PopoverLayout.defaultErrorSymbol)
        > Tokens.Metric.rowGlyphSize)
    // Whatever the glyph, the row still fits the content width.
    for symbol in ["exclamationmark.circle.fill", "exclamationmark.triangle.fill", "lock.fill"] {
        let available = PopoverLayout.errorSentenceWidth(symbolName: symbol)
        let glyph = PopoverLayout.rowGlyphWidth(symbolName: symbol)
        #expect(available + glyph + Tokens.Metric.glyphGap <= Tokens.Metric.contentWidth)
    }
    // A symbol that does not resolve still reserves room rather than none.
    #expect(PopoverLayout.errorSentenceWidth(symbolName: "not.a.symbol") < naive)
}

@MainActor
@Test func theErrorRowIsNeverShorterThanTheSentenceItDraws() {
    // The interpolated one: `"Glint didn't paste — \(appName) didn't come back."`
    // sweeps the whole width band as the app name grows, so it crosses the
    // one-line / two-line boundary. The row's frame must never be shorter than
    // the text it lays out, or the second line is drawn over the button below.
    for length in 1 ... 30 {
        let appName = String(repeating: "M", count: length)
        let presentation = Copy.error(.sourceAppDidNotReturn(appName: appName))
        let lines = PopoverLayout.errorSentenceLines(
            presentation.sentence, symbolName: presentation.symbolName
        )
        let counted = CGFloat(lines) * Tokens.Metric.errorRowLineHeight
        let row = ErrorRow(presentation: presentation).frame(width: Tokens.Metric.contentWidth)
        let rendered = NSHostingView(rootView: AnyView(row)).fittingSize
        #expect(rendered.height == counted,
                "a \(length)-character app name: counted \(counted) pt, rendered \(rendered.height) pt")
        #expect(rendered.width <= Tokens.Metric.contentWidth + 0.5,
                "the row overflowed the content width at \(length) characters")
    }
}

// MARK: - The opening fade does not outlive a dismissal

@MainActor
@Test func theOpeningFadesBeltIsCancelledByADismissal() {
    // `fadeIn()`'s belt sets `alphaValue = 1` after `motion.spring`, guarded by
    // this counter. `hide()` deliberately leaves `showToken` alone (a re-show
    // mid-fade must cancel the order-out), so the belt needs its own — without
    // it a dismissal 160–320 ms after opening snapped the panel back to full
    // opacity in the middle of its fade out.
    //
    // Nothing here is shown: the panel is never ordered front.
    let controller = PopoverPanelController(model: PopoverFixtures.model(for: .prompt))
    defer { controller.invalidate() }
    let opening = controller.fadeToken
    controller.hide()
    #expect(controller.fadeToken != opening, "hide() left the opening fade's belt armed")
    let afterHide = controller.fadeToken
    controller.hideImmediately()
    #expect(controller.fadeToken != afterHide)
}

@MainActor
@Test func aDismissalNeverLeavesTheOpeningArmed() {
    // The third lifetime interlock in `PopoverPanel.swift`, beside `showToken`
    // and `fadeToken`: `openTask` carries the flip that starts the opening's
    // spring, and every dismissal cancels it — a flip landing after the fade
    // out began would spring a panel on its way off screen.
    //
    // What this can pin without a window is the invariant either side of that
    // cancellation: no dismissal path may leave `opened` true, so the next
    // `show()` always begins from the start frame rather than at final size
    // (which is the "sometimes it's just a fade in" half of the M1 report).
    // The cancellation itself needs a panel on screen and is reasoned, not
    // tested — hence this, so a reorder of the file is caught here instead.
    let controller = PopoverPanelController(model: PopoverFixtures.model(for: .prompt))
    defer { controller.invalidate() }
    #expect(!controller.openState.opened, "a fresh controller was already opened")

    controller.hide()
    #expect(!controller.openState.opened, "hide() left the opening armed")

    controller.hideImmediately()
    #expect(!controller.openState.opened, "hideImmediately() left the opening armed")

    controller.invalidate()
    #expect(!controller.openState.opened, "invalidate() left the opening armed")
}

// MARK: - The spark must never activate Glint

// Regression, 2026-09-20. `SparkWindow` was an `NSWindow` with only
// `canBecomeKey = false`. That refuses keyboard focus; it does not refuse
// application activation, so every click on the spark made Glint the active
// app — DESIGN §3's first never-list entry — and the paste path's "is the
// source app in front?" guard then refused every insertion, correctly, because
// the source app genuinely was not in front.
//
// Three review passes read that file without catching it, because
// `canBecomeKey = false` looks exactly like the guard you want. These two
// assertions are cheap and they are the ones that would have caught it.

@Test @MainActor func theSparkWindowIsANonActivatingPanel() {
    let window = SparkWindow(
        contentRect: CGRect(x: 0, y: 0, width: 32, height: 32),
        styleMask: [.nonactivatingPanel, .borderless],
        backing: .buffered,
        defer: false
    )
    // An NSWindow cannot carry .nonactivatingPanel at all: the class is half
    // the fix, the style mask the other half.
    #expect(window is NSPanel, "the spark must be an NSPanel or it will activate the app when clicked")
    #expect(window.styleMask.contains(.nonactivatingPanel))
    #expect(!window.canBecomeKey, "showing the spark must not take keyboard focus either")
    #expect(!window.canBecomeMain)
}

@Test @MainActor func theSparkControllerBuildsANonActivatingWindow() {
    // The production path, not a hand-built window: the controller is where the
    // style mask is actually chosen, so that is what needs pinning.
    let controller = SparkWindowController()
    #expect(controller.windowForTesting.styleMask.contains(.nonactivatingPanel))
    #expect(!controller.windowForTesting.hidesOnDeactivate,
            "an NSPanel hides on deactivate by default; the spark belongs to the source app's moment")
}

/// Glint is never the active app, and AppKit shows no tooltip in an inactive
/// app's windows by default — so without this the paste notice's explanation
/// (DESIGN §9.4) is written, tested and never seen.
@Test @MainActor func thePopoverShowsTooltipsWhileGlintIsInactive() {
    let controller = PopoverPanelController(model: SessionModel())
    #expect(controller.panel.allowsToolTipsWhenApplicationIsInactive)
}
