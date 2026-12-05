//  AppPicker.swift — the apps Settings › Apps can name: the installed ones by
//  their display names, the ones running now, and one the user chooses from
//  disk (M6a lane H, D12).
//
//  Only bundle ids and display names are read (THREAT-MODEL T14; the brief's
//  "no other app's data"): `NSWorkspace` for where an app is installed and
//  what is running, `Bundle(url:)` for a chosen app's id, `FileManager` for
//  the name Finder shows. No icon is read or drawn — the rows are names
//  (D12) — and this file names no image type (`NoImageFilesTests`).

import AppKit
import GlintUI
import UniformTypeIdentifiers

@MainActor
enum AppPicker {
    /// The display names of the ids that are installed, keyed by the id as
    /// given (lowercase). An id with no installed app has no entry, and its
    /// row shows the id.
    static func installedNames(of ids: Set<String>) -> [String: String] {
        var names: [String: String] = [:]
        for id in ids {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id) else { continue }
            names[id] = displayName(of: url)
        }
        return names
    }

    /// The regular apps running now — those with a Dock icon and a menu bar,
    /// which is what a user means by "open" — as id and name.
    static func runningApps() -> [ExcludedAppsList.RunningApp] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .map { app in
                ExcludedAppsList.RunningApp(bundleID: app.bundleIdentifier,
                                            name: app.localizedName ?? app.bundleIdentifier ?? "")
            }
    }

    /// `Choose an app…`: an open panel limited to applications, starting in
    /// /Applications, as a sheet on Settings, so Settings cannot close under
    /// it (decision 358). `completion` gets the chosen app's bundle id — nil
    /// when it has none — and is not called when the user cancels.
    static func choose(_ completion: @escaping @MainActor (String?) -> Void) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.application]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.directoryURL = URL(fileURLWithPath: "/Applications", isDirectory: true)
        panel.message = Copy.Housekeeping.choosePanelMessage
        panel.prompt = Copy.Housekeeping.choosePanelPrompt
        CompanionWindowController.beginSheet(panel) { response in
            guard response == .OK, let url = panel.url else { return }
            completion(Bundle(url: url)?.bundleIdentifier)
        }
    }

    /// The name Finder shows for an app, without its `.app`.
    private static func displayName(of url: URL) -> String {
        let name = FileManager.default.displayName(atPath: url.path)
        return name.hasSuffix(".app") ? String(name.dropLast(4)) : name
    }
}
