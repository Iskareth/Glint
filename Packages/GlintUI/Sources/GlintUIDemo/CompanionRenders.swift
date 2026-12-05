//  CompanionRenders.swift — the Obsidian kit as PNGs, for looking at
//  (DESIGN §13).
//
//  `ImageRenderer` cannot blur what is behind a window, so the glass is drawn
//  as what it resolves to: the base composited over the material's darkest
//  and brightest recorded endpoints (`#111114`, `#4C4C4F` — DESIGN §13.1),
//  and the opaque branch as itself. The owner judges the real glass on screen;
//  these show the layout, the inks and the controls in every context without
//  launching anything.
//
//  `ObsidianPickerButton` is AppKit-backed and is drawn as its label. The
//  screens themselves, in their real shells, are `OnboardingRenders`.
//
//  Called by `--render` once the scaffold wires it into `main.swift` (S2).

import AppKit
import GlintCore
import GlintUI
import SwiftUI

@MainActor
enum CompanionRenders {
    /// The contexts drawn: the glass at its two ends, and the opaque branch.
    private static let contexts: [(name: String, backdrop: Color, design: DesignContext)] = [
        ("dark", Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x14 / 255),
         DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)),
        ("bright", Color(red: 0x4C / 255, green: 0x4C / 255, blue: 0x4F / 255),
         DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)),
        ("opaque", Tokens.Obsidian.Opaque.root.color,
         DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)),
    ]

    static func write(into directory: URL) {
        defer { DesignContextOverride.current = nil }
        for context in contexts {
            DesignContextOverride.current = context.design
            render(SettingsSheet().background(context.backdrop),
                   to: directory.appendingPathComponent("companion-settings-\(context.name).png"))
            render(ConfirmationSheet().background(context.backdrop),
                   to: directory.appendingPathComponent("companion-confirmation-\(context.name).png"))
        }
    }

    private static func render(_ view: some View, to url: URL) {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let png = bitmap.representation(using: .png, properties: [:])
        else {
            FileHandle.standardError.write(Data("could not render \(url.lastPathComponent)\n".utf8))
            return
        }
        try? png.write(to: url)
    }
}

// MARK: - Sheets

private enum DemoPane: Hashable, Sendable { case general, ai, skills, memory, actions, apps, privacy, about, advanced }

/// Settings › General as the mockup draws it, in the kit.
private struct SettingsSheet: View {
    @State private var openAtLogin = true
    @State private var spark = true
    @State private var placement = 1
    @State private var delay = 300.0
    @State private var screenshot = false
    @State private var pane = DemoPane.general

    var body: some View {
        let window = Tokens.Obsidian.Window.size
        HStack(spacing: 0) {
            ObsidianSidebar(
                title: "Settings",
                items: [
                    ObsidianSidebarItem(id: DemoPane.general, title: "General", symbol: .system("gearshape")),
                    ObsidianSidebarItem(id: DemoPane.ai, title: "AI", symbol: .mark),
                    // M9's seam: the sidebar's order and names, General · AI ·
                    // Skills · Memory · Actions · …, for the design sign-off.
                    ObsidianSidebarItem(id: DemoPane.skills, title: "Skills", symbol: .system("text.quote")),
                    ObsidianSidebarItem(id: DemoPane.memory, title: "Memory", symbol: .system("note.text")),
                    ObsidianSidebarItem(id: DemoPane.actions, title: "Actions", symbol: .system("bolt")),
                    ObsidianSidebarItem(id: DemoPane.apps, title: "Apps", symbol: .system("square.grid.2x2")),
                    ObsidianSidebarItem(id: DemoPane.privacy, title: "Privacy", symbol: .system("hand.raised")),
                    ObsidianSidebarItem(id: DemoPane.about, title: "About", symbol: .system("info.circle")),
                    ObsidianSidebarItem(id: DemoPane.advanced, title: "Advanced",
                                        symbol: .system("slider.horizontal.3"), separatedAbove: true),
                ],
                selection: $pane,
                footer: "Glint 1.0"
            )
            VStack(alignment: .leading, spacing: 0) {
                Text("General")
                    .font(Tokens.Obsidian.font(Tokens.Obsidian.Content.titleSize, .semibold))
                    .tracking(Tokens.Obsidian.Content.titleTracking)
                    .foregroundStyle(Tokens.Obsidian.Ink.primary.demoWhite)
                    .frame(height: Tokens.Obsidian.Content.titleLineHeight)
                    .padding(.top, Tokens.Obsidian.Content.titleTop)
                    .padding(.bottom, Tokens.Obsidian.Content.bodyTop - Tokens.Obsidian.Content.titleTop
                        - Tokens.Obsidian.Content.titleLineHeight)
                VStack(alignment: .leading, spacing: Tokens.Obsidian.Section.spacing) {
                    ObsidianSection(title: "Startup") {
                        ObsidianPanel {
                            ObsidianRow(title: "Open Glint when you log in") {
                                Toggle("Open Glint when you log in", isOn: $openAtLogin)
                                    .toggleStyle(ObsidianToggleStyle())
                            }
                        }
                    }
                    ObsidianSection(title: "Shortcut") {
                        // ⌃Space first since the owner's decision of
                        // 2026-11-12 (DESIGN decisions 251, 254); the
                        // mockup drew a double tap here.
                        ObsidianPanel {
                            ObsidianRow(title: "Keyboard shortcut",
                                        detail: "Opens Glint from any app, with or without a selection.") {
                                ShortcutField(chord: ChordLabel(modifiers: ["⌃"], key: "Space"), isRecording: false)
                            }
                            ObsidianRow(title: "Double tap",
                                        detail: "Off — open Glint with a shortcut or the spark.",
                                        separatorAbove: true) {
                                ObsidianPickerLabel(keycaps: [], label: "Off")
                            }
                        }
                        CompanionNoticeRow(
                            glyph: "info.circle",
                            sentence: "macOS uses ⌃Space to switch input sources, so it may not reach Glint — "
                                + "turn that off in Keyboard Shortcuts › Input Sources.",
                            action: CompanionAction("Open Keyboard Settings") {}
                        )
                        .padding(.top, Tokens.Obsidian.WarningLine.topGap - Tokens.Obsidian.Section.labelToPanel)
                    }
                    ObsidianSection(title: "Spark") {
                        ObsidianPanel {
                            ObsidianRow(title: "Show the spark when you select text",
                                        detail: "Turning it off pauses the spark. The shortcut keeps working.") {
                                Toggle("Show the spark", isOn: $spark).toggleStyle(ObsidianToggleStyle())
                            }
                            ObsidianRow(title: "Where it shows", separatorAbove: true) {
                                ObsidianSegmented(selection: $placement,
                                                  options: [.init(1, title: "Read and edit"),
                                                            .init(2, title: "Edit only")],
                                                  label: "Where the spark shows")
                            }
                            ObsidianRow(title: "Delay before it appears", separatorAbove: true) {
                                ObsidianSlider(value: $delay, range: 150 ... 1000, step: 50,
                                               label: "Delay before it appears") { "\(Int($0)) ms" }
                                    .frame(width: 220)
                            }
                        }
                    }
                    ObsidianSection(title: "Screenshots") {
                        ObsidianPanel {
                            ObsidianRow(title: "Screenshot shortcut", detail: "Optional, and off by default.") {
                                Toggle("Screenshot shortcut", isOn: $screenshot).toggleStyle(ObsidianToggleStyle())
                            }
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .frame(width: Tokens.Obsidian.Content.width, alignment: .leading)
            .padding(.leading, Tokens.Obsidian.Content.x - Tokens.Obsidian.Rail.width)
            Spacer(minLength: 0)
        }
        .frame(width: window.width, height: window.height + 200, alignment: .topLeading)
    }
}

/// An in-window confirmation over an empty pane.
private struct ConfirmationSheet: View {
    var body: some View {
        CompanionConfirmation(
            LeaveConfirmation(sentence: "You have unsaved changes to this skill.",
                              keepTitle: "Keep editing", discardTitle: "Discard"),
            onKeep: {}, onDiscard: {}
        )
        .frame(width: Tokens.Obsidian.Window.size.width, height: Tokens.Obsidian.Window.size.height)
    }
}

private extension Double {
    var demoWhite: Color { ObsidianRGBA.white(self).color }
}
