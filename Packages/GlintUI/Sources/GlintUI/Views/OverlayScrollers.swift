//  OverlayScrollers.swift — the popover's two scrollers stay overlay (DESIGN
//  §6.5, decision 248).
//
//  A legacy scroller — the default with an external mouse, or Show scroll bars ›
//  Always — is laid out **inside** its scroll view and takes 15 pt of its width.
//  The popover's column is fixed at 352 pt and everything in it is measured at
//  that width (`PopoverLayout`), so such a scroller does not reflow text: it cuts
//  it off. Measured in a window: the answer's 344 pt of text and inset in a 337 pt
//  clip; the Review card's scroll view 375 pt wide around a 360 pt clip, with the
//  scroller past the panel's edge. These are small, transient readers, so they
//  keep the overlay scroller in every case.
//
//  Setting the style once does not hold: AppKit sets it from the system
//  preference when a scroll view moves to a window and when the preference
//  changes. The lists, the chip row and the field draw no scroller at all and
//  need none of this (`LegacyScrollerTests`).

import AppKit

/// A scroll view whose scroller is overlay whatever it is told.
final class OverlayScrollView: NSScrollView {
    override init(frame: NSRect) {
        super.init(frame: frame)
        super.scrollerStyle = .overlay
    }

    @available(*, unavailable)
    required init?(coder _: NSCoder) { nil }

    override var scrollerStyle: NSScroller.Style {
        get { .overlay }
        set { super.scrollerStyle = .overlay }
    }
}

/// The same for a scroll view Glint cannot subclass, SwiftUI's own: puts the
/// style back whenever it changes. Held by a view inside its content, which
/// is the only way to reach it (`ActCardScrollAnchor`).
///
/// Twice over, because how AppKit sets it on a change of the preference cannot
/// be run here: an observer of the property, and of the preference itself, a
/// turn later so that AppKit's own handler has run. OWNER-CHECKS item 499.
@MainActor
final class OverlayScrollerKeeper: NSObject {
    private weak var scrollView: NSScrollView?
    private var observation: NSKeyValueObservation?

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(preferenceChanged),
                                               name: NSScroller.preferredScrollerStyleDidChangeNotification,
                                               object: nil)
    }

    /// Keeps `scrollView`'s scroller overlay from now on, starting now.
    func keep(_ scrollView: NSScrollView?) {
        if scrollView !== self.scrollView {
            self.scrollView = scrollView
            observation = scrollView?.observe(\.scrollerStyle) { [weak self] _, _ in
                MainActor.assumeIsolated { self?.restore() }
            }
        }
        restore()
    }

    @objc private func preferenceChanged() {
        Task { @MainActor [weak self] in self?.restore() }
    }

    private func restore() {
        guard let scrollView, scrollView.scrollerStyle != .overlay else { return }
        scrollView.scrollerStyle = .overlay
    }
}
