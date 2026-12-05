//  ResultTextView.swift — the result area (PLAN §4.8, DESIGN §6.5, §7.1).
//
//  The streamed result lives in an `NSTextStorage` that receives appended
//  deltas: a re-rendered SwiftUI `Text` stutters on long output. Two
//  consequences follow, and they are why this file is AppKit:
//
//    1. `NSTextView` does not animate attribute changes, so the per-delta reveal
//       is applied with `NSLayoutManager.setTemporaryAttributes` over the
//       appended range only, stepped on a display-refresh tick (decision 34).
//       Temporary attributes never touch the text storage, so ⌘C and the
//       VoiceOver value always see the final text.
//    2. The text stack is built by hand so it is TextKit 1: `setTemporaryAttributes`
//       is a TextKit 1 API, and a stock `NSTextView` on macOS 14 is TextKit 2.
//
//  The result is inert: plain text, selectable, never editable, no Markdown, no
//  link detection, no images (PLAN §4.10, §5).

import AppKit
import GlintCore
import os
import QuartzCore
import SwiftUI

/// Geometry and flags only — never the result text (CLAUDE.md).
///
///     log stream --predicate 'subsystem == "com.iskareth.glint"' --level debug
private let resultLog = Logger(subsystem: "com.iskareth.glint", category: "ui.result")

/// The text of the current turn, and the machinery that appends to it.
///
/// One turn at a time: ⌘R and a follow-up both clear it and stream the new turn
/// into it (DESIGN §4.2, decision 27), which is also what makes ⌘C and the
/// VoiceOver value "the current turn".
@MainActor
public final class ResultTextStore: NSObject {
    /// The full text of the current turn, un-truncated. This is what ⌘C copies
    /// when the result area holds no selection, and what VoiceOver reads.
    public private(set) var text: String = ""

    private weak var textView: NSTextView?
    private weak var scrollView: NSScrollView?

    /// Auto-scroll follows the stream only while the user has not scrolled up;
    /// once they do, following stops for the rest of the turn and resumes on the
    /// next turn (DESIGN §4.2).
    private var userScrolledAway = false

    /// A reveal or a clearing fade: the character range, when it started, and
    /// which way the alpha runs.
    private struct Fade {
        enum Direction {
            /// One appended delta, alpha 0 → 1 over `motion.chunk`.
            case reveal
            /// The previous turn on its way out, alpha 1 → 0 over
            /// `motion.quick`, after which the storage is cleared.
            case clearing
        }

        let range: NSRange
        let started: CFTimeInterval
        let direction: Direction

        var duration: CFTimeInterval {
            switch direction {
            case .reveal: Tokens.Motion.chunkDuration
            case .clearing: Tokens.Motion.quickDuration
            }
        }
    }

    private var fades: [Fade] = []
    private var displayLink: CADisplayLink?
    private var deltaTimestamps: [CFTimeInterval] = []
    /// True while the previous turn is fading out and the storage still holds
    /// its text (DESIGN §7.1, turn boundary).
    private var isClearing = false

    /// Reduce Motion removes the reveal and the turn-boundary cross-fade
    /// entirely (DESIGN §7.1). Read at animation time, never cached at launch
    /// (DESIGN §7.2) — and the demo harness's override reaches it here, which
    /// is what lets the M1 gate judge the Reduce Motion substitute.
    public var reduceMotion: Bool {
        DesignContextOverride.current?.reduceMotion ?? AccessibilityPreferences.shared.reduceMotion
    }

    public var hasText: Bool { !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }

    /// Glint's own text size (M10a lane P2; decision 306): the answer's
    /// font, scaled by the one function every row is
    /// (`PopoverLayout.scaledFont`). A change redraws the text at once.
    public var textScale: TextScale = .standard {
        didSet { if oldValue != textScale { rerender() } }
    }

    /// The answer's ink: the label colour until the conversation view puts
    /// the glass's primary ink on it (M10a, `ConversationInk.primary`).
    /// Nothing is drawn behind it.
    public var ink: NSColor = .labelColor {
        didSet { if oldValue != ink { rerender() } }
    }

    private func rerender() {
        guard !isClearing else { return }
        render(full: text)
    }

    public override init() { super.init() }

    /// Test and preview seam: a store pre-filled with a finished turn.
    public convenience init(text: String) {
        self.init()
        self.text = text
    }

    // MARK: Attachment

    func attach(textView: NSTextView, scrollView: NSScrollView) {
        self.textView = textView
        self.scrollView = scrollView
        isClearing = false
        render(full: text)
        // A text view whose document grows while its clip view is still one
        // line tall — which is every attachment, because the SwiftUI frame is
        // the reported height from the *previous* pass — ends up scrolled to the
        // bottom, and the first thing the user sees is the end of the answer
        // with the top inset scrolled out of view. A freshly attached area
        // starts at the top; following the stream is `append`'s job.
        scrollToTop()
    }

    private func scrollToTop() {
        guard let scrollView else { return }
        let clip = scrollView.contentView
        clip.scroll(to: CGPoint(x: 0, y: 0))
        scrollView.reflectScrolledClipView(clip)
        userScrolledAway = false
    }

    /// Identity-safe: a late teardown of a view that has already been replaced
    /// must not detach the live one (the demo harness can hold two).
    func detach(_ view: NSTextView) {
        guard textView === view else { return }
        stopTicking()
        isClearing = false
        textView = nil
        scrollView = nil
    }

    // MARK: Turns

    /// Clears the area for a new turn: the old text cross-fades to empty over
    /// `motion.quick` and the new turn streams into it (DESIGN §7.1, turn
    /// boundary). Reduce Motion clears it on the same frame instead.
    ///
    /// The window may shrink here even though it never shrinks *within* a turn.
    public func beginTurn() {
        text = ""
        fades.removeAll()
        deltaTimestamps.removeAll()
        userScrolledAway = false

        guard !reduceMotion,
              let textView, let storage = textView.textStorage, storage.length > 0
        else {
            stopTicking()
            isClearing = false
            render(full: "")
            return
        }
        let range = NSRange(location: 0, length: storage.length)
        isClearing = true
        fades = [Fade(range: range, started: CACurrentMediaTime(), direction: .clearing)]
        applyFade(range: range, progress: 1)
        startTicking()
    }

    /// Appends one delta and reveals it.
    public func append(_ delta: String) {
        guard !delta.isEmpty else { return }
        // A delta that arrives mid-cross-fade ends it: the new turn must never
        // be appended to the previous one's text.
        finishClearing()
        let start = (text as NSString).length
        text += delta
        guard let textView, let storage = textView.textStorage else { return }

        let attributed = NSAttributedString(string: delta, attributes: attributes())
        storage.append(attributed)
        let range = NSRange(location: start, length: attributed.length)

        if shouldFade() {
            fades.append(Fade(range: range, started: CACurrentMediaTime(), direction: .reveal))
            applyFade(range: range, progress: 0)
            startTicking()
        }
        scrollToBottomIfFollowing()
    }

    /// Ends the turn-boundary cross-fade early and clears the storage.
    private func finishClearing() {
        guard isClearing else { return }
        isClearing = false
        fades.removeAll { $0.direction == .clearing }
        render(full: text)
    }

    /// What ⌘C copies: the selected range when the result area holds a
    /// non-empty selection, otherwise the whole current turn (decision 53).
    public func copyableText() -> String {
        // Mid-cross-fade the storage still shows the previous turn; the current
        // turn is what ⌘C means (decision 27).
        guard !isClearing, let textView else { return text }
        let selected = textView.selectedRange()
        guard selected.length > 0 else { return text }
        return (textView.string as NSString).substring(with: selected)
    }

    public func scroll(_ command: ScrollCommand) {
        guard let scrollView else { return }
        userScrolledAway = scrollView.perform(command)
    }

    // MARK: Rendering

    private func render(full string: String) {
        guard let textView, let storage = textView.textStorage else { return }
        storage.setAttributedString(NSAttributedString(string: string, attributes: attributes()))
    }

    /// The answer's attributes at the store's size and ink.
    func attributes() -> [NSAttributedString.Key: Any] {
        Self.attributes(scale: textScale, ink: ink)
    }

    static func attributes(scale: TextScale = .standard,
                           ink: NSColor = .labelColor) -> [NSAttributedString.Key: Any]
    {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = PopoverLayout.scaled(Tokens.Typography.resultLineSpacing, by: scale)
        return [
            .font: PopoverLayout.scaledFont(Tokens.Typography.AppKitFont.result, by: scale),
            .foregroundColor: ink,
            .paragraphStyle: paragraph,
        ]
    }

    private func scrollToBottomIfFollowing() {
        guard !userScrolledAway, let scrollView, let documentView = scrollView.documentView else { return }
        let clip = scrollView.contentView
        let maxY = max(0, documentView.bounds.height - clip.bounds.height)
        clip.scroll(to: CGPoint(x: 0, y: maxY))
        scrollView.reflectScrolledClipView(clip)
    }

    func noteUserScrolled() {
        guard let scrollView, let documentView = scrollView.documentView else { return }
        let clip = scrollView.contentView
        let maxY = max(0, documentView.bounds.height - clip.bounds.height)
        userScrolledAway = clip.bounds.origin.y < maxY - 1
    }

    // MARK: The per-delta reveal

    /// Skip the fade when more than `chunkFadeMaxDeltasPerSecond` deltas arrive
    /// in a second (DESIGN §7.1) — and always under Reduce Motion.
    private func shouldFade() -> Bool {
        guard !reduceMotion else { return false }
        let now = CACurrentMediaTime()
        deltaTimestamps.append(now)
        deltaTimestamps.removeAll { now - $0 > 1 }
        return deltaTimestamps.count <= Tokens.Motion.chunkFadeMaxDeltasPerSecond
    }

    private func applyFade(range: NSRange, progress: Double) {
        guard let layoutManager = textView?.layoutManager else { return }
        let alpha = max(0, min(1, progress))
        let colour = ink.withAlphaComponent(ink.alphaComponent * alpha)
        layoutManager.setTemporaryAttributes([.foregroundColor: colour], forCharacterRange: range)
    }

    private func startTicking() {
        guard displayLink == nil, let textView else { return }
        let link = textView.displayLink(target: self, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopTicking() {
        displayLink?.invalidate()
        displayLink = nil
    }

    @objc private func tick() {
        let now = CACurrentMediaTime()
        var stillRunning: [Fade] = []
        var clearingFinished = false
        for fade in fades {
            let elapsed = (now - fade.started) / fade.duration
            let finished = elapsed >= 1
            switch fade.direction {
            case .reveal:
                applyFade(range: fade.range, progress: finished ? 1 : elapsed)
            case .clearing:
                // Alpha 1 → 0 over `motion.quick`, then the storage is cleared.
                if finished {
                    clearingFinished = true
                } else {
                    applyFade(range: fade.range, progress: 1 - elapsed)
                }
            }
            if !finished { stillRunning.append(fade) }
        }
        fades = stillRunning
        if clearingFinished {
            isClearing = false
            render(full: text)
        }
        if fades.isEmpty { stopTicking() }
    }
}

// MARK: - The view

/// The scrollable, selectable, never-editable result area.
struct ResultTextView: NSViewRepresentable {
    let store: ResultTextStore
    /// What the keys do, in words (`SessionModel.spokenKeys`), as the text
    /// view's VoiceOver help: the footer is hidden from VoiceOver, and a
    /// SwiftUI hint on this representable would never reach it — the text
    /// view publishes its own element (DESIGN §10).
    var accessibilityHelp: String?
    /// The area caps at 50 % of the screen's `visibleFrame` height and then
    /// scrolls (DESIGN §6.5); the SwiftUI side applies the cap, this reports the
    /// content height so the panel can grow up to it.
    let onContentHeightChange: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(store: store) }

    /// `metric.resultAreaInset` on every side.
    ///
    /// DESIGN §6.3 draws the result area's focus ring on its own outline, and
    /// with a zero inset that ring — and AppKit's own, see `focusRingType`
    /// below — is drawn hard against the glyphs, which is what the M1 review saw
    /// as "a blue border with no padding, the text overflowing its own box".
    /// The inset is the text's clearance from that outline; `reportHeight`
    /// adds it back so the panel still allocates every line.
    static var containerInset: NSSize {
        NSSize(width: Tokens.Metric.resultAreaInset, height: Tokens.Metric.resultAreaInset)
    }

    func makeNSView(context: Context) -> NSScrollView {
        // Built by hand so the stack is TextKit 1 (`setTemporaryAttributes`).
        let inset = Self.containerInset
        let storage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        storage.addLayoutManager(layoutManager)
        let container = NSTextContainer(
            size: CGSize(
                width: Tokens.Metric.contentWidth - 2 * inset.width,
                height: CGFloat.greatestFiniteMagnitude
            )
        )
        // **Not** `widthTracksTextView`. The popover is a fixed 380 pt wide
        // (DESIGN §6.5), so the text column is a known 336 pt and there is
        // nothing to track — while tracking made the column depend on a frame
        // that is wrong at both ends of its life. Measured 2026-09-20: before
        // the first layout pass the text view is `.zero`, so the container
        // became `0 - 2 * inset` = **-16 pt**, and a container with no positive
        // width does not wrap at all — the whole answer laid out as one endless
        // line, reported one line's height, and the result area was sized to
        // exactly that (the bug the owner reported). After layout, inside a
        // hosted popover, the same tracking gave a 688 pt column, which is
        // twice as wide as the popover it lives in.
        //
        // A fixed column is right for a fixed-width window and removes both
        // failure modes: the wrap width no longer depends on when anyone asks.
        container.widthTracksTextView = false
        // `textContainerInset` is the padding; `lineFragmentPadding` defaults to
        // 5 pt and would add a second, horizontal-only one, so the text would
        // sit 13 pt from the left edge and 8 pt from the top. One inset, equal
        // on every side.
        container.lineFragmentPadding = 0
        layoutManager.addTextContainer(container)

        // The frame must carry the real width from the start, and this is not
        // cosmetic. `widthTracksTextView` above makes the container's width
        // follow this view's, so a `.zero` frame makes the container
        // `0 - 2 * inset` = **-16 pt** wide — the explicit width given to
        // `NSTextContainer` two statements earlier is overwritten the moment
        // the text view adopts it. A container with no positive width does not
        // wrap at all: the whole answer lays out as one endless line, reports
        // one line's height, and the result area is sized to one line with the
        // text running off the right edge. Measured 2026-09-20: `.zero` gave
        // containerWidth=-16, lines=1, usedHeight=14; this frame gives
        // containerWidth=336, lines=3, usedHeight=42 for the same string.
        // `autoresizingMask = [.width]` keeps it correct afterwards; this is
        // what makes it correct before the first layout pass.
        let textView = NSTextView(
            frame: CGRect(x: 0, y: 0, width: Tokens.Metric.contentWidth, height: 0),
            textContainer: container
        )
        textView.isEditable = false
        textView.isSelectable = true
        textView.isRichText = false
        textView.drawsBackground = false
        TextSelectionStyle.apply(to: textView)
        textView.textContainerInset = inset
        textView.isAutomaticLinkDetectionEnabled = false
        textView.isAutomaticDataDetectionEnabled = false
        textView.displaysLinkToolTips = false
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        // DESIGN §6.3 defines the one focus indication in this app: `color.focus`
        // at 2 pt on the control's own shape, drawn by `focusRing(_:isFocused:)`.
        // AppKit's default ring is a second, differently-shaped indicator drawn
        // tight around the text the moment the area is clicked — never asked for,
        // and the thing the review reported. It is suppressed on both halves:
        // the text view is what becomes first responder, the scroll view is what
        // would draw the ring around it.
        textView.focusRingType = .none
        textView.setAccessibilityLabel(Copy.AXLabel.result)

        let scrollView = OverlayScrollView()
        scrollView.documentView = textView
        // What `NSTextView.scrollableTextView()` does, and it must come **after**
        // the `documentView` assignment: installing a text view as a document
        // view pins its `maxSize` to the clip view's size, and
        // `isVerticallyResizable` then clamps the frame to that — so the
        // document could never grow taller than the visible area and the result
        // area could not scroll at all. `reportHeight()` uses
        // `usedRect(for:)`, which is independent of the frame, which is exactly
        // why the panel still grew and this failed silently.
        textView.maxSize = CGSize(
            width: CGFloat.greatestFiniteMagnitude,
            height: CGFloat.greatestFiniteMagnitude
        )
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.verticalScrollElasticity = .allowed
        scrollView.focusRingType = .none

        store.attach(textView: textView, scrollView: scrollView)
        context.coordinator.observe(scrollView: scrollView, textView: textView, report: onContentHeightChange)
        resultLog.debug("""
        area: inset=\(inset.width, privacy: .public)×\(inset.height, privacy: .public) \
        padding=\(container.lineFragmentPadding, privacy: .public) \
        textRing=\(textView.focusRingType == .none, privacy: .public) \
        scrollRing=\(scrollView.focusRingType == .none, privacy: .public) \
        scrollerStyle=\(scrollView.scrollerStyle.rawValue, privacy: .public)
        """)
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.report = onContentHeightChange
        context.coordinator.reportHeight()
        if let textView = scrollView.documentView as? NSTextView {
            textView.setAccessibilityValue(store.text)
            textView.setAccessibilityHelp(accessibilityHelp)
        }
    }

    static func dismantleNSView(_: NSScrollView, coordinator: Coordinator) {
        coordinator.stop()
    }

    @MainActor
    final class Coordinator: NSObject {
        private let store: ResultTextStore
        private weak var scrollView: NSScrollView?
        private weak var textView: NSTextView?
        var report: (CGFloat) -> Void = { _ in }
        private var observers: [any NSObjectProtocol] = []

        init(store: ResultTextStore) {
            self.store = store
            super.init()
        }

        func observe(scrollView: NSScrollView, textView: NSTextView, report: @escaping (CGFloat) -> Void) {
            self.scrollView = scrollView
            self.textView = textView
            self.report = report
            scrollView.contentView.postsBoundsChangedNotifications = true
            let boundsObserver = NotificationCenter.default.addObserver(
                forName: NSView.boundsDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.store.noteUserScrolled()
                    self?.reportHeight()
                }
            }
            let frameObserver = NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: textView,
                queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.reportHeight() }
            }
            textView.postsFrameChangedNotifications = true
            observers = [boundsObserver, frameObserver]
            reportHeight()
        }

        /// The height the area needs, **including** `textContainerInset` on both
        /// sides. `usedRect` is the laid-out text alone; reporting it would give
        /// the area a frame 2 × the inset too short, and the last line would be
        /// clipped by exactly the padding that was added to stop the text
        /// touching its edge.
        func reportHeight() {
            guard let textView, let layoutManager = textView.layoutManager,
                  let container = textView.textContainer else { return }
            layoutManager.ensureLayout(for: container)
            let used = layoutManager.usedRect(for: container).height
            report(used + 2 * textView.textContainerInset.height)
        }

        func stop() {
            observers.forEach(NotificationCenter.default.removeObserver)
            observers.removeAll()
            guard let textView else { return }
            store.detach(textView)
        }
    }
}

extension NSScrollView {
    /// A scroll key's command, on the answer or on the Review card. Whether
    /// the view has stopped short of its end.
    @discardableResult
    func perform(_ command: ScrollCommand) -> Bool {
        let clip = contentView
        let page = clip.bounds.height * 0.9
        let line = Tokens.Metric.errorRowLineHeight
        let maxY = max(0, (documentView?.bounds.height ?? 0) - clip.bounds.height)
        var origin = clip.bounds.origin
        switch command {
        case .lineUp: origin.y -= line
        case .lineDown: origin.y += line
        case .pageUp: origin.y -= page
        case .pageDown: origin.y += page
        case .top: origin.y = 0
        case .bottom: origin.y = maxY
        }
        origin.y = min(max(0, origin.y), maxY)
        clip.scroll(to: origin)
        reflectScrolledClipView(clip)
        return origin.y < maxY - 1
    }
}
