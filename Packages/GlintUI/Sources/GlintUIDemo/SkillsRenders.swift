//  SkillsRenders.swift — M9's skills as PNGs, for the owner's design sign-off
//  (OWNER-CHECKS, lane S): the popover's skills control and its list of
//  switches, the list after a refused switch, Settings › Skills — its list,
//  a skill's editor, the importer and a nameless skill's preview — and
//  onboarding's Your skills with its memory row.
//
//  As `CompanionRenders`, the glass is drawn as what it resolves to and the
//  AppKit-backed parts — the text fields and text views — are left to the
//  screen (`ImageRenderer` draws a placeholder in their frames). The popover
//  pieces are drawn on a dark and a light backdrop standing in for its
//  material. Nothing here reads a folder or launches anything.

import AppKit
import GlintUI
import SwiftUI

@MainActor
enum SkillsRenders {
    static func write(into directory: URL) {
        for (name, scheme, backdrop) in [("dark", ColorScheme.dark, Color(white: 0.16)),
                                         ("light", ColorScheme.light, Color(white: 0.96))]
        {
            render(SkillsPopoverPreview().background(backdrop), scheme: scheme,
                   to: directory.appendingPathComponent("skills-popover-list-\(name).png"))
            render(SkillsPopoverPreview(refused: true).background(backdrop), scheme: scheme,
                   to: directory.appendingPathComponent("skills-popover-refused-\(name).png"))
        }

        defer { DesignContextOverride.current = nil }
        let contexts: [(name: String, backdrop: Color, design: DesignContext)] = [
            ("dark", Color(red: 0x11 / 255, green: 0x11 / 255, blue: 0x14 / 255),
             DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)),
            ("opaque", Tokens.Obsidian.Opaque.root.color,
             DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)),
        ]
        for context in contexts {
            DesignContextOverride.current = context.design
            let screens: [(String, LibraryState)] = [
                ("pane", SkillsDemo.list()), ("pane-refused", SkillsDemo.refusedSwitch()),
                ("editor", SkillsDemo.editor()), ("importer", SkillsDemo.importer()),
                ("preview-nameless", SkillsDemo.namelessPreview()),
            ]
            for (screen, state) in screens {
                render(pane(VoicePane(state: state, actions: SkillsDemo.actions()), backdrop: context.backdrop),
                       scheme: .dark, to: directory.appendingPathComponent("skills-\(screen)-\(context.name).png"))
            }
            let step = VoiceStep(state: SkillsDemo.step(), actions: SkillsDemo.actions()) { _ in }
            render(pane(step, width: Tokens.Obsidian.Onboarding.contentWidth, backdrop: context.backdrop),
                   scheme: .dark, to: directory.appendingPathComponent("skills-step-\(context.name).png"))
        }
    }

    /// A pane at the column's width, on the window's backdrop.
    private static func pane(_ content: some View, width: CGFloat = Tokens.Obsidian.Content.width,
                             backdrop: Color) -> some View
    {
        content
            .frame(width: width, alignment: .topLeading)
            .padding(24)
            .background(backdrop)
    }

    private static func render(_ view: some View, scheme: ColorScheme, to url: URL) {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, scheme))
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
