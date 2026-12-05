//  MainMenu.swift — the main menu Glint shows while it is in the Dock (the
//  owner, 2026-11-24; DESIGN decision 353).
//
//  A regular app's menus are in the menu bar while it is active, and Glint
//  is a regular app while one of its own windows is open (`DockIcon`,
//  decision 351). SwiftUI gives every app its standard menus; Glint keeps
//  them — the app menu (Hide Glint ⌘H, Hide Others, Show All, Services, Quit
//  Glint ⌘Q), Edit with the standard text items (Undo, Cut, Copy, Paste,
//  Select All…), so the companion window's fields answer ⌘C and ⌘V, and
//  Window — and changes three things:
//
//    · `About Glint` opens Settings › About (`CompanionEntry.about`), never
//      AppKit's standard About panel: a window no rule counts would keep the
//      Dock icon after the last of Glint's own had closed;
//    · no `New` item and no Help menu's `Glint Help`: Glint has no documents
//      and no help book;
//    · **no key equivalent of its own.** A key the popover's table does not
//      claim falls through to the main menu, and a menu key that opened a
//      window would open it from the popover — activating Glint on that path,
//      which DESIGN §3's first never-rule forbids. So no `Settings… ⌘,`
//      (§4.3: `⌘,` stays unclaimed). `DockGrepTests` holds it.

import GlintUI
import SwiftUI

struct GlintCommands: Commands {
    let delegate: AppDelegate

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(Copy.MainMenu.about) { delegate.openCompanion(.about) }
        }
        CommandGroup(replacing: .newItem) {}
        CommandGroup(replacing: .help) {}
    }
}
