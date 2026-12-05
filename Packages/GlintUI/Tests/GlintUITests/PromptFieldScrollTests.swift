//  PromptFieldScrollTests.swift — "Beyond three lines the field scrolls
//  internally" (DESIGN §6.5).
//
//  The capsule stops growing at three lines, and the field inside it used to
//  be a bare `NSTextView` pinned to that height: a fourth line, and the caret
//  on it, were laid out below the view's bounds with nothing to scroll them
//  into sight — and, with `clipsToBounds` off (the macOS 14 default), drawn
//  over the rows below the capsule. Since decision 61 the same field sits
//  below every answer, where a follow-up of about 135 characters wraps to a
//  fourth line (M3 review, finding 19).
//
//  What has to hold: the line being typed is always among the lines the field
//  shows — all of it, and once the capsule's spring has stopped as well as
//  while it runs — the field shows its first line again once it fits,
//  nothing it holds is drawn outside the capsule, and the line count the
//  capsule and `PopoverLayout` read is still the whole text's.

import AppKit
import SwiftUI
import Testing
@testable import GlintUI

@MainActor private var oneLine: CGFloat { Tokens.Typography.AppKitFont.promptLineHeight }

/// The line fragment the caret is on, in the field's own coordinates.
@MainActor
private func caretLine(in field: NSTextView) -> CGRect? {
    guard let layoutManager = field.layoutManager, let container = field.textContainer else { return nil }
    layoutManager.ensureLayout(for: container)
    let length = (field.string as NSString).length
    let caret = field.selectedRange().location
    let line: CGRect
    if caret >= length, layoutManager.extraLineFragmentRect.height > 0 {
        // After a trailing newline the caret is on the extra line fragment,
        // which has no glyph.
        line = layoutManager.extraLineFragmentRect
    } else if length > 0 {
        let glyph = layoutManager.glyphIndexForCharacter(at: min(caret, length - 1))
        line = layoutManager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
    } else {
        return nil
    }
    return line.offsetBy(dx: field.textContainerOrigin.x, dy: field.textContainerOrigin.y)
}

/// The field's first line fragment, in its own coordinates.
@MainActor
private func firstLine(in field: NSTextView) -> CGRect? {
    guard let layoutManager = field.layoutManager, let container = field.textContainer,
          !field.string.isEmpty else { return nil }
    layoutManager.ensureLayout(for: container)
    return layoutManager.lineFragmentRect(forGlyphAt: 0, effectiveRange: nil)
        .offsetBy(dx: field.textContainerOrigin.x, dy: field.textContainerOrigin.y)
}

/// The field's slot in the capsule — the rectangle PromptCapsule sizes to the
/// lines it shows — in the text view's own coordinates: its scroll view's
/// bounds, or the bare text view's own where there is none.
///
/// Not `visibleRect`. On macOS 14 a view's `clipsToBounds` is off by default,
/// and `visibleRect` then reaches past its bounds to whatever its ancestors
/// leave on screen — measured, 188.5 pt tall for a five-line field in a 48 pt
/// slot — which is the very overflow this file is about.
@MainActor
private func slot(of field: NSTextView) -> CGRect {
    let frame: NSView = field.enclosingScrollView ?? field
    return field.convert(frame.bounds, from: frame)
}

/// Whether the slot shows `line`, to half a point: the slot is lines ×
/// `promptLineHeight` and a line fragment is the font's own line height, and
/// the two differ in the second decimal.
@MainActor
private func shows(_ field: NSTextView, _ line: CGRect?) -> Bool {
    guard let line else { return false }
    let shown = slot(of: field)
    return line.minY >= shown.minY - 0.5 && line.maxY <= shown.maxY + 0.5
}

extension KeyPanelTests {
    @Test(.keyPanel)
    func pastThreeLinesTheFieldScrollsToTheLineBeingTyped() {
        for scenario in [PopoverFixtures.Scenario.prompt, .result] {
            let label = scenario.rawValue
            let harness = KeyPanel(scenario)
            defer { harness.close() }
            guard let field = fieldIsReady(harness, label) else { continue }

            // Two lines: the capsule grows to show both. The field scrolled to
            // the second line while it was still one line tall, so this is the
            // field coming back to its top as it grows.
            typeKeys("a\nb", into: harness)
            #expect(eventually { abs(slot(of: field).height - 2 * oneLine) < 0.5 },
                    "\(label): the slot is \(slot(of: field).height) pt for two lines")
            #expect(eventually { shows(field, firstLine(in: field)) && shows(field, caretLine(in: field)) },
                    "\(label): two lines, the field shows \(slot(of: field))")

            // Five: the capsule stops at three, and the line being typed is
            // one of the three it shows.
            typeKeys("\nc\nd\ne", into: harness)
            #expect(eventually { harness.model.fieldLineCount == 5 },
                    "\(label): the field reported \(harness.model.fieldLineCount) lines")
            #expect(eventually { abs(slot(of: field).height - 3 * oneLine) < 0.5 },
                    "\(label): the slot is \(slot(of: field).height) pt for five lines")
            #expect(eventually { shows(field, caretLine(in: field)) },
                    """
                    \(label): the caret's line \(String(describing: caretLine(in: field))) \
                    is outside what the field shows, \(slot(of: field))
                    """)

            // ⌫ back to one line: the field shows it from the top again.
            for _ in 0 ..< 8 {
                harness.post("\u{7f}", keyCode: 51)
            }
            #expect(eventually { harness.model.fieldLineCount == 1 && field.string == "a" },
                    "\(label): the field reads \(field.string.debugDescription)")
            #expect(eventually { shows(field, firstLine(in: field)) && slot(of: field).minY.magnitude < 0.5 },
                    "\(label): back to one line, the field shows \(slot(of: field))")
        }
    }
}

/// Runs the run loop until the field's slot has come to rest at three lines:
/// within a point of them — a pixel at 1×, which the slot's edges round to —
/// and with the scroll view's frame, the clip view's bounds and the field's
/// own frame unchanged for `quiet` seconds.
///
/// A window of stillness rather than a value, because the capsule's growth is
/// a spring and no state of the view reports that a spring has settled; and
/// the height alone will not do, because the spring passes through the
/// resting height on its way to it (measured at 2×: 48.51 pt at 0.26 s,
/// 48.73 at 0.30, then 48.5 to stay from 0.66). While it moves, every tick
/// of the display link moves the frame — by millionths of a point at the end
/// of its tail — so `quiet` is a dozen ticks and more with nothing moving.
@MainActor
private func comesToRest(_ field: NSTextView, quiet: TimeInterval = 0.3) -> Bool {
    guard let scrollView = field.enclosingScrollView else { return false }
    var last: [CGRect] = []
    var stillSince = Date()
    return eventually {
        let now = [scrollView.frame, scrollView.contentView.bounds, field.frame]
        if now != last {
            last = now
            stillSince = Date()
        }
        return abs(scrollView.frame.height - 3 * oneLine) < 1
            && Date().timeIntervalSince(stillSince) >= quiet
    }
}

/// Whether the field shows all of `line`, to a hundredth of a point — far
/// below a pixel at either density, so a line a pixel short is not shown.
@MainActor
private func showsAllOf(_ field: NSTextView, _ line: CGRect?) -> Bool {
    guard let line, let shown = field.enclosingScrollView?.documentVisibleRect else { return false }
    return line.minY >= shown.minY - 0.01 && line.maxY <= shown.maxY + 0.01
}

extension KeyPanelTests {
    /// The line being typed is shown whole once the capsule has stopped
    /// growing, not only while it grows (DESIGN §6.5).
    ///
    /// `pastThreeLinesTheFieldScrollsToTheLineBeingTyped` asks as soon as the
    /// slot is within half a point of three lines, which is a moment of the
    /// spring: there the clip view had pulled its origin back into the
    /// document, and the line showed whole. At rest it did not — measured at
    /// 2×, the field showed 30.6 to 79.1 with the caret's line at 64 to 80,
    /// a point of it cut off under the capsule's edge, and nothing scrolled it
    /// back once the spring stopped moving the slot.
    ///
    /// Density: the harness panel lies off every display and takes a
    /// display's scale — 2× when this was written, with only the built-in
    /// Retina display attached, and every number above is 2×. The assertion
    /// allows a hundredth of a point, so a pixel short fails it at 1× or 2×,
    /// and the failure names the scale it ran at.
    @Test(.keyPanel)
    func atRestTheLineBeingTypedIsShownWhole() {
        let cases = [("text on line five", "a\nb\nc\nd\ne"), ("an empty fifth line", "a\nb\nc\nd\n")]
        for scenario in [PopoverFixtures.Scenario.prompt, .result] {
            for (name, text) in cases {
                let label = "\(scenario.rawValue), \(name)"
                let harness = KeyPanel(scenario)
                defer { harness.close() }
                guard let field = fieldIsReady(harness, label) else { continue }
                let density = "at \(harness.panel.backingScaleFactor)×"

                // Typed in one go — as a paste of several lines arrives — so
                // the capsule grows from one line to three in one spring.
                typeKeys(text, into: harness)
                #expect(eventually { harness.model.fieldLineCount == 5 },
                        "\(label): the field reported \(harness.model.fieldLineCount) lines")
                #expect(comesToRest(field), "\(label): the slot never came to rest at three lines")
                #expect(showsAllOf(field, caretLine(in: field)),
                        """
                        \(label), \(density): at rest the caret's line \
                        \(String(describing: caretLine(in: field))) is not all inside what the \
                        field shows, \(String(describing: field.enclosingScrollView?.documentVisibleRect))
                        """)

                // One more ⇧⏎ with the capsule already at three lines: the
                // caret goes to an empty sixth line and nothing grows.
                typeKeys("\n", into: harness)
                #expect(eventually { harness.model.fieldLineCount == 6 },
                        "\(label): the field reported \(harness.model.fieldLineCount) lines")
                #expect(comesToRest(field), "\(label): the slot never came to rest at three lines")
                #expect(showsAllOf(field, caretLine(in: field)),
                        """
                        \(label), \(density), a sixth line: the caret's line \
                        \(String(describing: caretLine(in: field))) is not all inside what the \
                        field shows, \(String(describing: field.enclosingScrollView?.documentVisibleRect))
                        """)
            }
        }
    }
}

extension KeyPanelTests {
    /// The line, not the caret: a slot left a fraction of a point short of
    /// the caret's line is brought to all of it.
    ///
    /// `scrollRangeToVisible` counts such a caret as shown. Measured at 2×,
    /// under load: in one opening of a long draft in forty, the spring left
    /// the slot at 31.56 to 79.56 with the line at 64 to 80, and scrolling to
    /// the caret, asked at every tick to the spring's last, moved nothing.
    /// Which slot a spring leaves depends on the timing of its ticks — the
    /// same opening at rest passed the other thirty-nine times — so that slot
    /// is set up here directly, and the scroll view tiled as each tick tiles
    /// it. Scrolling to the caret instead of its line fails this every time.
    @Test(.keyPanel)
    func aSlotLeftShortOfTheCaretsLineIsBroughtToAllOfIt() {
        let harness = KeyPanel(.result)
        defer { harness.close() }
        guard let field = fieldIsReady(harness, "short slot"),
              let scrollView = field.enclosingScrollView else { return }
        typeKeys("a\nb\nc\nd\ne", into: harness)
        #expect(comesToRest(field), "the slot never came to rest at three lines")
        guard let line = caretLine(in: field) else {
            Issue.record("the field has no caret line")
            return
        }

        let clip = scrollView.contentView
        clip.scroll(to: CGPoint(x: 0, y: line.maxY - clip.bounds.height - 0.44))
        scrollView.reflectScrolledClipView(clip)
        #expect(!showsAllOf(field, line),
                "the slot \(scrollView.documentVisibleRect) shows all of \(line): nothing to test")

        scrollView.tile()
        #expect(showsAllOf(field, caretLine(in: field)),
                """
                at \(harness.panel.backingScaleFactor)×, a slot left 0.44 pt short of the caret's line \
                \(line) still shows \(scrollView.documentVisibleRect)
                """)
    }
}

extension KeyPanelTests {
    /// What a field of more than three lines holds stays inside the capsule.
    ///
    /// Asked of the view rather than of pixels. A view may draw anywhere in
    /// its `visibleRect`, and on macOS 14, where views no longer clip by
    /// default, that reaches past the view's bounds to whatever its ancestors
    /// leave on screen: the bare text view's was measured at 188.5 pt tall in
    /// a 48 pt slot under the context line, 411 pt below an answer, and lines
    /// four and five were drawn over the rows below the capsule. Inside a clip view it is the clip view's. (A comparison of
    /// rendered pixels was tried first and dropped: the capsule's growth is
    /// animated, so two renders agree only once a spring has settled, which no
    /// state of the view reports.)
    @Test(.keyPanel)
    func nothingPastTheThirdLineIsDrawnOutsideTheCapsule() {
        for scenario in [PopoverFixtures.Scenario.prompt, .result] {
            let label = scenario.rawValue
            let harness = KeyPanel(scenario)
            defer { harness.close() }
            guard let field = fieldIsReady(harness, label) else { continue }
            typeKeys("a\nb\nc\nd\ne", into: harness)
            #expect(eventually { harness.model.fieldLineCount == 5 && abs(slot(of: field).height - 3 * oneLine) < 0.5 },
                    "\(label): \(harness.model.fieldLineCount) lines in a \(slot(of: field)) slot")
            let drawable = field.visibleRect
            #expect(slot(of: field).insetBy(dx: -0.5, dy: -0.5).contains(drawable),
                    "\(label): the field can draw in \(drawable), outside its slot \(slot(of: field))")
        }
    }

    /// A field that opens already holding more than three lines — a draft
    /// that survived into an Error re-shown after `Applying`, in a hosting
    /// view the panel builds anew — opens on the lines around its caret, not
    /// on its first three. Its text and caret are set before the field has a
    /// size or a window, and AppKit scrolls to neither.
    @Test(.keyPanel)
    func aLongDraftOpensOnItsCaret() {
        let harness = KeyPanel(.result) { $0.promptText = "a\nb\nc\nd\ne" }
        defer { harness.close() }
        guard let field = fieldIsReady(harness, "long draft") else { return }
        #expect(field.selectedRange().location == ("a\nb\nc\nd\ne" as NSString).length,
                "the caret is not at the end of the draft: \(field.selectedRange())")
        #expect(eventually { abs(slot(of: field).height - 3 * oneLine) < 0.5 && shows(field, caretLine(in: field)) },
                "the caret's line \(String(describing: caretLine(in: field))) is outside \(slot(of: field))")
        // And once the capsule has stopped growing for it, all of that line.
        #expect(comesToRest(field), "the slot never came to rest at three lines")
        #expect(showsAllOf(field, caretLine(in: field)),
                """
                at \(harness.panel.backingScaleFactor)×, at rest the caret's line \
                \(String(describing: caretLine(in: field))) is not all inside what the field shows, \
                \(String(describing: field.enclosingScrollView?.documentVisibleRect))
                """)
    }

    /// A caret put somewhere in code — which scrolls nothing by itself, unlike
    /// the text view's own caret movement — is brought into view too.
    ///
    /// Moved once the slot is still. Moved while the capsule's spring was
    /// still running, the spring's next tick brought the first line in by
    /// itself — `FieldScrollView` keeps the caret's line in view on every
    /// resize — and this passed with the selection hook removed (measured).
    @Test(.keyPanel)
    func aCaretMovedInCodeIsBroughtIntoView() {
        let harness = KeyPanel(.result)
        defer { harness.close() }
        guard let field = fieldIsReady(harness, "caret") else { return }
        typeKeys("a\nb\nc\nd\ne", into: harness)
        #expect(eventually { abs(slot(of: field).height - 3 * oneLine) < 0.5 && shows(field, caretLine(in: field)) })
        #expect(comesToRest(field), "the slot never came to rest at three lines")
        #expect(!shows(field, firstLine(in: field)), "five lines, and the first is still shown: nothing to test")

        field.setSelectedRange(NSRange(location: 0, length: 0))
        #expect(eventually { shows(field, firstLine(in: field)) },
                "the caret went to the first line and the field still shows \(slot(of: field))")
    }
}
