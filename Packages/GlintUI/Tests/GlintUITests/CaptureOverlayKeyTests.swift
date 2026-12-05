//  CaptureOverlayKeyTests.swift — the capture overlay under real AppKit
//  dispatch: Esc, a right-click and a click end it cancelled, a drag ends it
//  drawn, and every overlay window is ordered out before the outcome is
//  reported.
//
//  **Opt-in, in `KeyPanelTests`** (`GLINT_KEY_PANEL_TESTS=1`, or
//  `Tools/key-panel-tests.sh`): the overlay is made key, which takes keyboard
//  focus from whatever the person at the Mac is typing in, and an app has one
//  key window — so these join that one serialized suite. The overlay is put on
//  a made-up screen 10,000 points off every display, and the events are posted
//  through `NSApplication.sendEvent`, so the real pointer never moves.

import AppKit
import Testing
@testable import GlintUI

/// A screen nowhere near a display, at 2×.
private let offScreen = CaptureScreen(frame: CGRect(x: -12000, y: -12000, width: 800, height: 600),
                                      displayID: 77, scale: 2)

@MainActor
private final class OverlayRun {
    let controller = CaptureOverlayController()
    private(set) var outcomes: [CaptureOverlayController.Outcome] = []
    /// Whether any overlay window was still visible when the outcome arrived.
    private(set) var visibleAtOutcome: [Bool] = []

    init() {
        _ = NSApplication.shared
        controller.begin(on: [offScreen], pointer: CGPoint(x: -11600, y: -11700)) { [unowned self] outcome in
            visibleAtOutcome.append(controller.panels.contains { $0.isVisible } || openPanels.contains { $0.isVisible })
            outcomes.append(outcome)
        }
        openPanels = controller.panels
    }

    /// The windows as they were put up, kept to look at after they go.
    private(set) var openPanels: [CaptureOverlayPanel] = []
    var panel: CaptureOverlayPanel? { openPanels.first }

    func key(_ keyCode: UInt16, _ characters: String) {
        guard let panel, let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber, context: nil, characters: characters,
            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode
        ) else {
            Issue.record("could not build the key event")
            return
        }
        NSApplication.shared.sendEvent(event)
    }

    /// A mouse event at `point`, in the overlay window's own coordinates.
    func mouse(_ type: NSEvent.EventType, at point: CGPoint) {
        guard let panel, let event = NSEvent.mouseEvent(
            with: type, location: point, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1
        ) else {
            Issue.record("could not build the mouse event")
            return
        }
        NSApplication.shared.sendEvent(event)
    }
}

extension KeyPanelTests {
    @MainActor
    @Test(.keyPanel)
    func escapeOnTheOverlayCancelsAfterOrderingItOut() {
        let run = OverlayRun()
        guard eventually({ run.panel?.isKeyWindow == true }) else {
            Issue.record("the overlay never became key")
            run.controller.cancel()
            return
        }
        run.key(CaptureOverlayView.escapeKeyCode, "\u{1B}")
        #expect(eventually { !run.outcomes.isEmpty })
        #expect(run.outcomes == [.cancelled])
        #expect(run.visibleAtOutcome == [false], "an overlay window was on screen when the outcome was reported")
        #expect(!run.controller.isActive)
    }

    @MainActor
    @Test(.keyPanel)
    func aDragIsDrawnOnItsScreen() {
        let run = OverlayRun()
        guard eventually({ run.panel?.isKeyWindow == true }) else {
            Issue.record("the overlay never became key")
            run.controller.cancel()
            return
        }
        run.mouse(.leftMouseDown, at: CGPoint(x: 100, y: 100))
        run.mouse(.leftMouseDragged, at: CGPoint(x: 250, y: 180))
        run.mouse(.leftMouseUp, at: CGPoint(x: 300, y: 200))
        #expect(eventually { !run.outcomes.isEmpty })
        // In global points: the window sits at the made-up screen's origin.
        #expect(run.outcomes == [.drawn(CGRect(x: -11900, y: -11900, width: 200, height: 100), displayID: 77)])
        #expect(run.visibleAtOutcome == [false])
    }

    @MainActor
    @Test(.keyPanel)
    func aClickOrARightClickCancels() {
        let click = OverlayRun()
        guard eventually({ click.panel?.isKeyWindow == true }) else {
            Issue.record("the overlay never became key")
            click.controller.cancel()
            return
        }
        click.mouse(.leftMouseDown, at: CGPoint(x: 100, y: 100))
        click.mouse(.leftMouseUp, at: CGPoint(x: 104, y: 103))
        #expect(eventually { !click.outcomes.isEmpty })
        #expect(click.outcomes == [.cancelled])

        let right = OverlayRun()
        guard eventually({ right.panel?.isKeyWindow == true }) else {
            Issue.record("the second overlay never became key")
            right.controller.cancel()
            return
        }
        right.mouse(.rightMouseDown, at: CGPoint(x: 100, y: 100))
        #expect(eventually { !right.outcomes.isEmpty })
        #expect(right.outcomes == [.cancelled])
        #expect(right.visibleAtOutcome == [false])
    }
}
