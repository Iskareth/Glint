//  MemoryRenders.swift — memory's surfaces as PNGs, for the M9 Memory design
//  sign-off (OWNER-CHECKS item 477; DESIGN decisions 215–229).
//
//  The popover scenarios are drawn the way the panel draws them — an
//  `NSHostingView` laid out at the arithmetic's height and cached to a bitmap
//  — because the field and the answer are AppKit text views, which
//  `ImageRenderer` cannot draw. The glass is not drawn either: the popover
//  sits on a flat stand-in for each appearance, as `CompanionRenders` does
//  for the companion window. Settings › Memory is drawn from a made-up
//  `MemoryPaneState`: synthetic notes only.

import AppKit
import GlintCore
import GlintUI
import SwiftUI

@MainActor
enum MemoryRenders {
    static func write(into directory: URL) {
        let scenarios: [(PopoverFixtures.Scenario, String)] = [
            (.promptMemory, "memory-control"),
            (.promptMemoryList, "memory-list"),
            (.resultMemoryDrafting, "memory-card-drafting"),
            (.resultMemoryCard, "memory-card"),
            (.resultMemoryRefused, "memory-card-refused"),
        ]
        for (scenario, name) in scenarios {
            for (appearance, suffix) in [(NSAppearance.Name.aqua, "light"), (.darkAqua, "dark")] {
                popover(scenario, appearance: appearance,
                        to: directory.appendingPathComponent("\(name)-\(suffix).png"))
            }
        }
        pane(to: directory.appendingPathComponent("memory-settings.png"))
    }

    /// One popover scenario at the height `PopoverLayout` gives it.
    private static func popover(_ scenario: PopoverFixtures.Scenario, appearance: NSAppearance.Name, to url: URL) {
        let model = PopoverFixtures.model(for: scenario)
        let height = PopoverLayout.height(of: PopoverLayout.rows(for: model, resultAreaHeight: 120)) + 40
        let backdrop = appearance == .darkAqua ? Color(white: 0.16) : Color(white: 0.93)
        let view = PopoverView(model: model)
            .background(backdrop)
            .environment(\.colorScheme, appearance == .darkAqua ? .dark : .light)
        let hosting = NSHostingView(rootView: view)
        hosting.appearance = NSAppearance(named: appearance)
        hosting.frame = CGRect(x: 0, y: 0, width: Tokens.Metric.popoverWidth, height: height)
        hosting.layoutSubtreeIfNeeded()
        // The text views fill in, and report their heights, over a few turns
        // of the run loop; a window gives them one to draw in.
        let window = NSWindow(contentRect: hosting.frame, styleMask: [.borderless], backing: .buffered, defer: false)
        window.contentView = hosting
        for _ in 0 ..< 3 {
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
            hosting.layoutSubtreeIfNeeded()
            let fitted = hosting.fittingSize
            hosting.frame.size = CGSize(width: Tokens.Metric.popoverWidth, height: max(fitted.height, 60))
            window.setContentSize(hosting.frame.size)
        }
        write(hosting, to: url)
    }

    /// Settings › Memory with made-up notes: two saved, one from another Mac,
    /// one forgotten and back, one not downloaded.
    private static func pane(to url: URL) {
        let state = MemoryPaneState()
        state.isEnabled = true
        state.folder = .ready(path: NSString(string: "~/Documents/Vault").expandingTildeInPath, sync: .notDetected)
        var catalog = MemoryCatalog()
        catalog.notes = [
            StoredMemory(id: UUID(), fileName: "2026-10-23 Q3 budget with Ada.md", created: nil, body: "",
                         links: MemoryLinks(people: ["Ada Lovelace"], projects: ["Q3 budget"], topics: [])),
            StoredMemory(id: UUID(), fileName: "2026-10-22 Release notes tone.md", created: nil, body: "",
                         links: .none),
        ]
        catalog.notSavedHere = [MemoryListing(id: UUID(), fileName: "2026-10-20 Hiring plan.md")]
        catalog.cameBack = [MemoryListing(id: UUID(), fileName: "2026-10-19 Old draft.md")]
        catalog.notDownloaded = ["2026-10-18 Offsite.md"]
        state.catalog = catalog
        let view = ScrollView { MemoryPane(state: state).padding(24) }
            .frame(width: 560, height: 1_200)
            .background(Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x14 / 255))
            .environment(\.colorScheme, .dark)
        let hosting = NSHostingView(rootView: view)
        hosting.appearance = NSAppearance(named: .darkAqua)
        hosting.frame = CGRect(x: 0, y: 0, width: 560, height: 1_200)
        hosting.layoutSubtreeIfNeeded()
        write(hosting, to: url)
    }

    private static func write(_ view: NSView, to url: URL) {
        guard let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else {
            FileHandle.standardError.write(Data("could not render \(url.lastPathComponent)\n".utf8))
            return
        }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return }
        try? png.write(to: url)
    }
}
