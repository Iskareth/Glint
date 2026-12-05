//  Copy+Capture.swift — the screenshot's strings outside the popover: the
//  capture overlay and the Screenshots setup window (DESIGN §9.5, M5 lane D).
//
//  The popover's own screenshot strings — the capture button, the thumbnail,
//  `Screenshot of {App}`, `Glint couldn't take the screenshot.` — are lane
//  S2's, in `Copy.swift`.

import Foundation

extension Copy {
    public enum Capture {
        // MARK: The overlay

        /// The one line near the pointer before the drag begins.
        public static let hint = "Drag to capture · esc"

        /// The drawn rectangle's size in pixels, as the image will be sent.
        public static func sizeLabel(width: Int, height: Int) -> String {
            "\(width) × \(height)"
        }

        /// What VoiceOver says for the overlay.
        public static let overlayAccessibilityLabel = "Drag to take a screenshot. Escape cancels."

        /// What a screenshot is said to show when no app can be named: the
        /// rectangle's centre is over the desktop, or only over apps the image
        /// leaves out, and so is the front app.
        public static let unattributedApp = "Desktop"

        // MARK: The Screenshots setup window

        public static let setupTitle = "Screenshots"
        public static let setupSentence =
            "Screenshots need the Screen & System Audio Recording permission. Glint records no audio."
        public static let allowButton = "Allow…"
        public static let openSettingsButton = "Open System Settings"
        public static let restartButton = "Restart Glint"
        /// The status line, read when the window becomes active — never polled.
        public static let statusAllowed = "Allowed — the capture button is ready."
        public static let statusNotAllowed = "Not allowed yet. If you just allowed it, restart Glint."
    }
}
