//  Copy+Shell.swift — the companion window's own words: its title, the
//  onboarding footer and Settings' rail (M6a, D2; DESIGN §9.5).
//
//  Only what the shells draw themselves. A step's or a pane's words are its
//  lane's (`Copy+<Lane>.swift`), and the titles of the steps and panes are
//  `Copy.Companion`'s. Sentence case here; the rail's label and its footer
//  are drawn uppercase by the view (D4).

public extension Copy {
    enum Shell {
        /// The window's title. Hidden under the transparent titlebar, but read
        /// by VoiceOver, the Window menu and Mission Control.
        public static let windowTitle = "Glint"
        /// Onboarding's footer: back a step.
        public static let back = "Back"
        /// Onboarding's footer: the primary action, which ⏎ runs.
        public static let continueTitle = "Continue"
        /// Settings' rail label.
        public static let settingsTitle = "Settings"
        /// VoiceOver's name for onboarding's timeline.
        public static let timelineLabel = "Setup steps"

        /// The rail's footer readout: `Glint 1.0`.
        public static func railFooter(version: String) -> String {
            "Glint \(version)"
        }
    }
}
