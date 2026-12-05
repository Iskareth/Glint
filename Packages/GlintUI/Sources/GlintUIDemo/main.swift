//  main.swift — `swift run GlintUIDemo`, the M1 design prototype's shop window.
//
//  A library cannot be launched, and the app target is another milestone's
//  concern, so this executable exists purely so the states and the real windows
//  of GlintUI can be looked at today. It spawns no engine, reads no selection
//  and touches nothing on disk.

import AppKit
import GlintUI
import SwiftUI

@MainActor
final class DemoAppDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?

    func applicationDidFinishLaunching(_: Notification) {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 900, height: 620),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.title = "Glint — design states"
        window.contentView = NSHostingView(rootView: DemoHarnessView())
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window
        NSApp.activate(ignoringOtherApps: true)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }
}

// `swift run GlintUIDemo --render <dir>` rasterises the icon surfaces instead
// of opening a window, so a change to the mark can be *looked at* rather than
// argued about. Every icon round of M1 was settled this way; the renders are
// not committed (`Tools/build/` is ignored). The same pass draws every panel of
// onboarding's Choose-your-AI card (`setup-*.png`), the companion window's
// Obsidian kit (`companion-*.png`), today's secondary text beside the
// stronger one offered in M6b (`secondary-token-*.png`, OWNER-CHECKS 233),
// M9's skills — the popover's list, Settings › Skills, Your skills — for
// their design sign-off (`skills-*.png`, OWNER-CHECKS 454), memory's
// surfaces for the M9 sign-off (`memory-*.png`, OWNER-CHECKS 477), and act
// mode's for the M8 sign-off (`act-*.png`, `act-settings-*.png`, OWNER-CHECKS
// 430), and every onboarding screen and Settings pane in its real shell
// (`onboarding-*.png`, `settings-*.png`, OWNER-CHECKS 494–496), and Shortcut
// & spark and Settings › General before and after ⌃Space has reached Glint
// (`shortcut-*.png`, OWNER-CHECKS 550–557), and the engine glyphs' and the
// settings light's candidates (`engine-glyphs-*.png`, `settings-light-*.png`,
// OWNER-CHECKS 655, 657).
if let index = CommandLine.arguments.firstIndex(of: "--render"),
   index + 1 < CommandLine.arguments.count
{
    let directory = URL(fileURLWithPath: CommandLine.arguments[index + 1])
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    MainActor.assumeIsolated {
        // The companion's panels and rail are glass from macOS 26, drawn
        // empty off screen until a view has been hosted in a window.
        OffscreenGlass.warmUp()
        IconRenders.write(into: directory)
        MarkRenders.write(into: directory)
        AppIconRenders.writePreviews(into: directory)
        SetupRenders.write(into: directory)
        CompanionRenders.write(into: directory)
        SecondaryTokenRenders.write(into: directory)
        SkillsRenders.write(into: directory)
        MemoryRenders.write(into: directory)
        ActRenders.write(into: directory)
        OnboardingRenders.write(into: directory)
        ShortcutRenders.write(into: directory)
        SpotlightRenders.write(into: directory)
        EngineGlyphRenders.write(into: directory)
    }
    exit(0)
}

// `swift run GlintUIDemo --render-engine-glyphs <dir>` draws only the three
// candidate sets of engine glyphs and the settings light's three candidates
// (`EngineGlyphRenders`, decisions 354–355; OWNER-CHECKS 655, 657). Opens no
// window.
if let index = CommandLine.arguments.firstIndex(of: "--render-engine-glyphs"),
   index + 1 < CommandLine.arguments.count
{
    let directory = URL(fileURLWithPath: CommandLine.arguments[index + 1])
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    MainActor.assumeIsolated {
        OffscreenGlass.warmUp()
        EngineGlyphRenders.write(into: directory)
    }
    exit(0)
}

// `swift run GlintUIDemo --render-mark <dir>` draws only the mark: the contact
// sheet of M10a's G3·2b lit (`MarkRenders`), the icon surfaces and the app
// icon's previews and `.icon` layers. Opens no window.
if let index = CommandLine.arguments.firstIndex(of: "--render-mark"),
   index + 1 < CommandLine.arguments.count
{
    let directory = URL(fileURLWithPath: CommandLine.arguments[index + 1])
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    MainActor.assumeIsolated {
        IconRenders.write(into: directory)
        MarkRenders.write(into: directory)
        AppIconRenders.writePreviews(into: directory)
    }
    exit(0)
}

// `swift run GlintUIDemo --render-spotlight <dir>` draws only lane P2's lists,
// conversation and Settings › Appearance (`SpotlightRenders`, M10a). Opens
// no window.
if let index = CommandLine.arguments.firstIndex(of: "--render-spotlight"),
   index + 1 < CommandLine.arguments.count
{
    let directory = URL(fileURLWithPath: CommandLine.arguments[index + 1])
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    MainActor.assumeIsolated { SpotlightRenders.write(into: directory) }
    exit(0)
}

// `swift run GlintUIDemo --render-shortcut <dir>` draws only Shortcut & spark
// and Settings › General before and after ⌃Space has reached Glint
// (`ShortcutRenders`, decisions 280–282). Opens no window.
if let index = CommandLine.arguments.firstIndex(of: "--render-shortcut"),
   index + 1 < CommandLine.arguments.count
{
    let directory = URL(fileURLWithPath: CommandLine.arguments[index + 1])
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    MainActor.assumeIsolated { ShortcutRenders.write(into: directory) }
    exit(0)
}

// `swift run GlintUIDemo --render-onboarding <dir>` draws only the onboarding
// screens and Settings panes in their real shell (`OnboardingRenders`). Opens
// no window.
if let index = CommandLine.arguments.firstIndex(of: "--render-onboarding"),
   index + 1 < CommandLine.arguments.count
{
    let directory = URL(fileURLWithPath: CommandLine.arguments[index + 1])
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    MainActor.assumeIsolated {
        OffscreenGlass.warmUp()
        OnboardingRenders.write(into: directory)
    }
    exit(0)
}

// `swift run GlintUIDemo --render-app-icon <dir>` writes the app icon's PNG set
// and its `Contents.json` into `<dir>` — the committed
// `App/Assets.xcassets/AppIcon.appiconset/` (AppIconRenders.swift says how to
// run it). Opens no window; exits 1 if anything could not be written.
if let index = CommandLine.arguments.firstIndex(of: "--render-app-icon"),
   index + 1 < CommandLine.arguments.count
{
    let directory = URL(fileURLWithPath: CommandLine.arguments[index + 1])
    try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let written = MainActor.assumeIsolated { AppIconRenders.writeIconSet(into: directory) }
    exit(written ? 0 : 1)
}

let app = NSApplication.shared
let delegate = DemoAppDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
