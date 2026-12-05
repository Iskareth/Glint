//  Copy+MainMenu.swift — the words of the main menu Glint shows while it is
//  in the Dock (DESIGN decision 353), and of the Debug prototype menu's
//  settings light (decision 354; DESIGN §9.5).
//
//  The main menu is SwiftUI's own — Glint's app menu (Hide Glint, Hide
//  Others, Show All, Quit Glint), Edit, Window — whose words are the
//  system's. The one item Glint replaces is `About Glint`, which opens
//  Settings › About. The prototype menu appears only in a Debug build in
//  simulated mode; its words are recorded so the owner's check can name them.

public extension Copy {
    enum MainMenu {
        /// The app menu's first item: Settings › About.
        public static let about = "About Glint"
        /// The prototype menu's submenu: which of the three lights the
        /// companion window draws (`CompanionGlint.Placement`).
        public static let settingsLight = "Settings light"
    }
}

public extension Copy.Companion {
    /// One row of `Settings light ▸`, lettered as DESIGN decision 354 and
    /// OWNER-CHECKS 657 name them; the default says so.
    static func settingsLight(_ placement: CompanionGlint.Placement) -> String {
        let words = switch placement {
        case .railTitle: "a · Over the rail's title when the window opens"
        case .selectedRow: "b · Over the chosen row when you switch panes"
        case .paneTitle: "c · Over the pane's title when it opens"
        }
        return placement == CompanionGlint.standard ? words + " (default)" : words
    }
}
