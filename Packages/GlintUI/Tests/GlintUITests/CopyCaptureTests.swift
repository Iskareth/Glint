//  CopyCaptureTests.swift — the capture lane's strings, word for word
//  (DESIGN §9.5).

import Testing
@testable import GlintUI

@Test func theOverlayStrings() {
    #expect(Copy.Capture.hint == "Drag to capture · esc")
    #expect(Copy.Capture.sizeLabel(width: 1920, height: 1080) == "1920 × 1080")
    #expect(Copy.Capture.overlayAccessibilityLabel == "Drag to take a screenshot. Escape cancels.")
    #expect(Copy.Capture.unattributedApp == "Desktop")
}

@Test func theSetupWindowStrings() {
    #expect(Copy.Capture.setupTitle == "Screenshots")
    #expect(Copy.Capture.setupSentence
        == "Screenshots need the Screen & System Audio Recording permission. Glint records no audio.")
    #expect(Copy.Capture.allowButton == "Allow…")
    #expect(Copy.Capture.openSettingsButton == "Open System Settings")
    #expect(Copy.Capture.restartButton == "Restart Glint")
    #expect(Copy.Capture.statusAllowed == "Allowed — the capture button is ready.")
    #expect(Copy.Capture.statusNotAllowed == "Not allowed yet. If you just allowed it, restart Glint.")
}

/// The status line follows the permission, and `Restart Glint` is offered
/// only while it is not in effect.
@MainActor
@Test func theSetupStatusFollowsThePermission() {
    let model = ScreenshotSetupModel(isAllowed: false)
    #expect(model.statusLine == Copy.Capture.statusNotAllowed)
    #expect(model.offersRestart)
    model.isAllowed = true
    #expect(model.statusLine == Copy.Capture.statusAllowed)
    #expect(!model.offersRestart)
}
