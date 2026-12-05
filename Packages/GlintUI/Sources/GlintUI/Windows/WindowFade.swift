//  WindowFade.swift — the one way a Glint window leaves the screen.
//
//  DESIGN §7.1: dismissal and Applied both fade panel opacity 1 → 0 over
//  `motion.fade`, with no scale, and the spark's auto-fade is the same fade on
//  its glyph. A fade is not motion, so Reduce Motion keeps it (§7.1).
//
//  `NSWindow.animator().alphaValue` is used rather than a SwiftUI transition
//  because the window has to be *ordered out* when the fade ends, and because
//  unlike `setFrame(_:display:animate:)` an alpha animation does not block the
//  main run loop.

import AppKit
import Foundation

@MainActor
enum WindowFade {
    /// Fades the window out and orders it out at the end.
    ///
    /// `duration` is `motion.fade` for a dismissal, an Applied and the spark's
    /// 6 s auto-fade; the spark → popover morph passes
    /// `motion.morphSparkFadeDuration` instead, because the spark and the panel
    /// it hands over to have to start and end on the same frames (DESIGN §7.1).
    ///
    /// `cancelled` is consulted on completion: a window that was shown again
    /// during the fade must not be ordered out from under itself.
    static func out(
        _ window: NSWindow,
        duration: TimeInterval = Tokens.Motion.fadeDuration,
        cancelled: (@MainActor @Sendable () -> Bool)? = nil,
        completion: (@MainActor @Sendable () -> Void)? = nil
    ) {
        guard window.isVisible else { return }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 0
        }
        // The completion handler of `runAnimationGroup` is nonisolated, so the
        // order-out is scheduled here instead, where it can consult `cancelled`
        // — a window shown again mid-fade must not be ordered out from under
        // itself.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(duration))
            guard cancelled?() != true else { return }
            window.orderOut(nil)
            window.alphaValue = 1
            completion?()
        }
    }

    /// Fades a window armed at alpha 0 up to opaque over `motion.fade`. The
    /// spark's path: its plate is glass, so its appearance is the window's
    /// alpha and never a SwiftUI opacity over the material. A fade is not
    /// motion, so Reduce Motion keeps it (DESIGN §7.1).
    static func `in`(_ window: NSWindow, duration: TimeInterval = Tokens.Motion.fadeDuration) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: .easeOut)
            window.animator().alphaValue = 1
        }
    }

    /// Cancels an in-flight fade and arms the window at **alpha 0**, before it
    /// is ordered in.
    ///
    /// A window must never be put on screen opaque and then snapped
    /// transparent. `orderFrontRegardless()` and `makeKey()` are synchronous
    /// window-server calls: with the alpha still at 1 they can flush an
    /// order-in the compositor picks up, so one frame of a fully opaque popover
    /// at `panelAppearScale` reaches the screen before the fade begins. Whether
    /// it does is a race, which is the shape of the M1 gate's report — two
    /// invocations that look identical to the user opening differently
    /// (DESIGN §7.1).
    ///
    /// Same zero-duration animation group as `reset`, and for the same reason,
    /// so the re-show-inside-the-fade recovery still cancels the fade out.
    static func arm(_ window: NSWindow) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            window.animator().alphaValue = 0
        }
        window.alphaValue = 0
    }

    /// Resets a window that may be mid-fade, before showing it again — the
    /// spark's path, which has no fade in of its own to arm for.
    ///
    /// A zero-duration animation group, not a bare `animator()` assignment: the
    /// latter starts a *second* implicit animation that races the in-flight
    /// fade instead of replacing it.
    static func reset(_ window: NSWindow) {
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0
            window.animator().alphaValue = 1
        }
        window.alphaValue = 1
    }
}
