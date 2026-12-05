//  MemorySettings.swift — the Memory section: Settings › Memory (M9 lane M,
//  PLAN §3.10).
//
//  Its own `CompanionSection` (`CompanionSectionID.memory`), so the Memory
//  pane is drawn without editing the Library section lane S works in.
//  `AppDelegate` creates it with the other sections and launches it with
//  them. What the pane shows and does is `MemoryWiring`'s — the folder
//  chosen with `NSOpenPanel`, what a synced folder means, the notes Glint
//  wrote and the ones it did not, Use and Forget — and the pane is
//  `MemoryPane` [UI], drawn from `MemoryPaneState`.
//
//  Opening the pane is what resolves the folder while memory is off: with
//  it off, nothing at launch reads the bookmark or the folder.

import AppKit
import GlintCore
import GlintUI
import SwiftUI

@MainActor
final class MemorySettings: CompanionSection {
    let id = CompanionSectionID.memory
    private let services: CompanionServices

    init(services: CompanionServices) {
        self.services = services
    }

    private var memory: MemoryWiring { services.coordinator.memory }

    func content(for route: CompanionRoute) -> AnyView {
        switch route {
        case .settings(.memory):
            AnyView(MemoryPane(state: memory.pane))
        default:
            AnyView(EmptyView())
        }
    }

    /// The pane came on screen: the folder resolved and read again, so what
    /// it lists is what is there now.
    func routeDidChange(to route: CompanionRoute?, windowOnScreen _: Bool) {
        guard route == .settings(.memory) else { return }
        memory.paneOpened()
    }

    /// Back from Finder or Obsidian: the notes may have changed.
    func appDidBecomeActive() {
        guard services.model.companionRoute == .settings(.memory) else { return }
        memory.paneOpened()
    }
}
