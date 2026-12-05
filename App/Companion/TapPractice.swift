//  TapPractice.swift — `Try it here: tap ⇧ twice` on onboarding's Shortcut &
//  spark (M6a; onboarding research §7.4).
//
//  The double tap's own monitor is **global**, and a global monitor never
//  sees events delivered to Glint's own windows — so a tap made in the
//  companion window cannot open Glint, and nothing would see it either. These
//  are the step's own **local** monitors, fed to a `ModifierTapDetector`
//  [Access] for the chosen modifier exactly as `ModifierTapMonitor.start`
//  feeds the real one: `flagsChanged` as the modifiers, and every key-down
//  and mouse-down as `.otherInput`, which makes two capitals two chords rather
//  than a pair, and asking `TapSurroundings` about what no monitor watches — so
//  the ✓ promises only what the real tap will do
//  (`RecorderGrepTests.thePracticeWatchesWhatTheRealTapWatches`). Each
//  returns every event unchanged, so the practice takes no key from anyone.
//  They are installed only while the step is on screen and removed when the
//  step goes (`ShortcutSettings.routeDidChange`); both moments are debug log
//  lines, for OWNER-CHECKS item 144.

import AppKit
import GlintAccess
import GlintCore
import os

@MainActor
final class TapPractice {
    private let log = Logger(subsystem: "com.iskareth.glint", category: "onboarding")
    /// `addLocalMonitorForEvents` answers `Any?`, and `removeMonitor` takes
    /// `Any`.
    private var monitors: [Any] = []
    private var detector = ModifierTapDetector()
    private let surroundings = SystemTapSurroundings()
    /// A double tap of the practised modifier completed.
    var onDoubleTap: () -> Void = {}

    /// Starts watching `modifier`, or watches it from now on if already
    /// running; a half pair of the old key never completes.
    func start(_ modifier: DoubleTapModifier) {
        detector = ModifierTapDetector(configuration: .init(modifier: modifier.flags))
        guard monitors.isEmpty else { return }
        let modifiers = NSEvent.addLocalMonitorForEvents(matching: [.flagsChanged]) { [weak self] event in
            let flags = event.modifierFlags
            MainActor.assumeIsolated { self?.feed(.flags(flags)) }
            return event
        }
        if let modifiers { monitors.append(modifiers) }
        let other = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            MainActor.assumeIsolated { self?.feed(.otherInput) }
            return event
        }
        if let other { monitors.append(other) }
        log.debug("double-tap practice started")
    }

    func stop() {
        detector.reset()
        guard !monitors.isEmpty else { return }
        for monitor in monitors { NSEvent.removeMonitor(monitor) }
        monitors.removeAll()
        log.debug("double-tap practice stopped")
    }

    private func feed(_ input: ModifierTapInput) {
        let now = ContinuousClock.now
        guard detector.handle(input, now: now), detector.pairWasBare(now: now, surroundings: surroundings) else { return }
        log.debug("double-tap practice: a pair")
        onDoubleTap()
    }
}
