//  EngineMenu.swift — what the menu bar's `Engine ▸` lists (PLAN §3.7;
//  DESIGN §9.5).
//
//  The submenu is where an engine is chosen, its model picked and its sign-in
//  begun from the menu bar; since M6a its usage is read in Settings › AI and
//  the Connected card, not here (D21). The menu itself is SwiftUI in the App,
//  which has no test target, so its
//  rows are values here under the rule `Copy.swift` states: every word is
//  DESIGN §9.5's, no literal lives in the view, and each row is pinned in
//  `EngineMenuTests`.

import Foundation
import GlintCore

public enum EngineMenu {
    /// One engine's row. Plain text, the short label (DESIGN §9.1).
    public struct EngineRow: Sendable, Equatable, Identifiable {
        public let engine: EngineID
        public let title: String
        /// Whether choosing it does something: an engine with no slot in
        /// this build is named, not offered.
        public let isSelectable: Bool

        public var id: EngineID { engine }
    }

    /// Every engine, in `EngineID.allCases` order. The selected one carries
    /// ` ✓` — a mark, not a colour or a glyph, because the menu is a template
    /// surface and state must survive tinting (DESIGN §10).
    public static func engineRows(registered: Set<EngineID>, selected: EngineID) -> [EngineRow] {
        EngineID.allCases.map { engine in
            guard registered.contains(engine) else {
                return EngineRow(engine: engine, title: "\(Copy.label(engine)) — coming in an update",
                                 isSelectable: false)
            }
            return EngineRow(engine: engine, title: checked(Copy.label(engine), engine == selected),
                             isSelectable: true)
        }
    }

    /// One `Model ▸` row: the engine's own display name, never a speed
    /// (PLAN §3.6).
    public static func modelTitle(_ model: ModelInfo, checked isChecked: Bool) -> String {
        checked(model.displayName, isChecked)
    }

    /// `Model ▸` appears only when there is a choice to make.
    public static func offersModelChoice(_ models: [ModelInfo]?) -> Bool {
        (models?.count ?? 0) > 1
    }

    /// `Sign in to ChatGPT…` while the selected engine reports it is not
    /// signed in — and only then: a status not known yet is not an alarm,
    /// and an engine that is not installed needs Install first, which the
    /// same window offers. It opens the engine's setup — Choose your AI, or
    /// Settings › AI once onboarding is completed (D22) — where its own
    /// sign-in is: for ChatGPT it then starts the browser sign-in inside
    /// Glint, whose page opens as the answer to this press
    /// (`EngineSetup.menuSignIn`, 2026-11-29); for Claude, a command in
    /// Terminal, it starts nothing.
    public static func signInTitle(selected: EngineID, status: EngineStatus?) -> String? {
        guard status == .notSignedIn else { return nil }
        return "Sign in to \(Copy.label(selected))…"
    }

    private static func checked(_ title: String, _ isChecked: Bool) -> String {
        isChecked ? "\(title) ✓" : title
    }
}
