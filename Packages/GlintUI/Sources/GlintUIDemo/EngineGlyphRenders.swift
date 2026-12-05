//  EngineGlyphRenders.swift — the three candidate sets of engine glyphs, on
//  the Obsidian ground, at the sizes the companion draws them (DESIGN
//  decision 355; OWNER-CHECKS 655), and the settings light's three
//  candidates mid-pass (decision 354; OWNER-CHECKS 657).
//
//  Files written (`--render-engine-glyphs <dir>`, and by `--render`):
//
//    · `engine-glyphs-sheet.png` — every set side by side: Claude Code,
//      Codex and the next engine (Grok), at the tile's 18 pt and the card's
//      16 pt, each beside its name, on the glass's dark end;
//    · `engine-glyphs-<set>.png` — one set in its real places: Choose your
//      AI's two tiles and Settings › AI, whole;
//    · `engine-glyphs-sheet-1x.png` — the sheet at 1x, as a 1x screen draws
//      it;
//    · `settings-light-<a|b|c>.png` — Settings › General in its real shell,
//      the light frozen halfway through its one pass over the rail's title,
//      the chosen row or the pane's title.

import AppKit
import GlintCore
import GlintUI
import SwiftUI

@MainActor
enum EngineGlyphRenders {
    static func write(into directory: URL) {
        writeSheet(scale: 2, to: directory.appendingPathComponent("engine-glyphs-sheet.png"))
        writeSheet(scale: 1, to: directory.appendingPathComponent("engine-glyphs-sheet-1x.png"))
        for set in EngineGlyphSet.allCases {
            render(inPlace(set), scale: 2, to: directory.appendingPathComponent("engine-glyphs-\(set.rawValue).png"))
        }
        writeSettingsLight(into: directory)
    }

    // MARK: - The sheet

    private static let names: [(name: String, ordinal: Int, monogram: String)] = [
        (EngineID.claude.displayName, EngineGlyphs.ordinal(.claude), EngineGlyphs.monogram(.claude)),
        (EngineID.chatgpt.displayName, EngineGlyphs.ordinal(.chatgpt), EngineGlyphs.monogram(.chatgpt)),
        ("Grok (the next engine)", 3, "Gk"),
    ]

    private static let ink = ObsidianRGBA.white(Tokens.Obsidian.Ink.row).color
    private static let quiet = ObsidianRGBA.white(Tokens.Obsidian.Ink.readout).color

    private static func setTitle(_ set: EngineGlyphSet) -> String {
        let name = switch set {
        case .orbits: "Orbits — the G's ring, a bead for each engine"
        case .monograms: "Monograms — two letters on a tile"
        case .crystals: "Crystals — the Solitaire crystal, once for each engine"
        }
        return set == .standard ? name + "  (default)" : name
    }

    private static func writeSheet(scale: CGFloat, to url: URL) {
        let sheet = VStack(alignment: .leading, spacing: 28) {
            ForEach(EngineGlyphSet.allCases) { set in
                VStack(alignment: .leading, spacing: 12) {
                    Text(setTitle(set))
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(quiet)
                    ForEach([Tokens.Obsidian.EngineGlyph.tileSize, Tokens.Obsidian.EngineGlyph.cardSize], id: \.self) {
                        size in
                        HStack(spacing: 28) {
                            ForEach(names, id: \.name) { engine in
                                HStack(spacing: Tokens.Obsidian.EngineGlyph.gap) {
                                    EngineGlyph(motif: EngineGlyphs.motif(ordinal: engine.ordinal,
                                                                          monogram: engine.monogram, in: set),
                                                size: size, ink: ink)
                                    Text(engine.name)
                                        .font(.system(size: Tokens.Obsidian.Panel.titleSize, weight: .semibold))
                                        .foregroundStyle(ink)
                                }
                            }
                            Text("\(Int(size)) pt")
                                .font(.system(size: 10, weight: .medium).monospacedDigit())
                                .foregroundStyle(quiet)
                        }
                    }
                    // Large, to judge the drawing itself.
                    HStack(spacing: 24) {
                        ForEach(names, id: \.name) { engine in
                            EngineGlyph(motif: EngineGlyphs.motif(ordinal: engine.ordinal, monogram: engine.monogram,
                                                                  in: set),
                                        size: 64, ink: ink)
                        }
                    }
                }
            }
        }
        render(sheet, scale: scale, to: url)
    }

    // MARK: - In place

    private static func inPlace(_ set: EngineGlyphSet) -> some View {
        let now = Date()
        let usage = UsageSnapshot(primary: .init(usedFraction: 0.23, windowMinutes: 300, resetsAt: nil),
                                  secondary: nil, usageAllowed: true, limitReached: false, observedAt: now)
        let ready = EngineStatus.ready(Account(email: "you@example.com", plan: "max"))
        let step = AIState.chooseAI(
            selected: .claude,
            engines: [AIEngineFacts(engine: .claude, guide: SetupRenders.claudeGuide, status: ready,
                                    installation: .found),
                      AIEngineFacts(engine: .chatgpt, guide: SetupRenders.codexGuide, status: nil,
                                    installation: .found)],
            asked: [], now: now
        )
        let pane = AIState().pane(
            selected: .claude,
            engines: [AIEngineFacts(engine: .claude, guide: SetupRenders.claudeGuide, status: ready,
                                    installation: .found, usage: usage, models: SetupRenders.models,
                                    checkedModel: "sonnet"),
                      AIEngineFacts(engine: .chatgpt, guide: SetupRenders.codexGuide, status: nil,
                                    installation: .found)],
            offerOther: true, keepWarm: true, now: now
        )
        return VStack(alignment: .leading, spacing: 32) {
            Text(setTitle(set)).font(.system(size: 12, weight: .semibold)).foregroundStyle(quiet)
            ChooseAIStep(state: step, actions: GlyphNoActions())
                .frame(width: Tokens.Obsidian.Onboarding.contentWidth)
            AIPane(state: pane, actions: GlyphNoActions())
                .frame(width: Tokens.Obsidian.Content.width)
        }
        .environment(\.engineGlyphSet, set)
    }

    // MARK: - The settings light

    private static func writeSettingsLight(into directory: URL) {
        let letters: [CompanionGlint.Placement: String] = [.railTitle: "a", .selectedRow: "b", .paneTitle: "c"]
        for placement in CompanionGlint.Placement.allCases {
            let target: CompanionGlint.Target = switch placement {
            case .railTitle: .railTitle
            case .selectedRow: .row(.general)
            case .paneTitle: .paneTitle(.general)
            }
            let shell = SettingsShell(selection: .constant(.general), version: "0.1.0",
                                      light: CompanionGlint.Pass(id: 1, target: target)) {
                VStack(alignment: .leading, spacing: 12) {
                    Text("The pane's own rows go here.")
                        .font(.system(size: 13))
                        .foregroundStyle(quiet)
                }
            }
            .environment(\.settingsLightFrozenPhase, 0.5)
            .background(ObsidianRGBA.hex(0x111114).color)
            render(shell, scale: 2, padding: 0,
                   to: directory.appendingPathComponent("settings-light-\(letters[placement] ?? "x").png"))
        }
    }

    // MARK: - Drawing

    private static func render(_ view: some View, scale: CGFloat, padding: CGFloat = 24, to url: URL) {
        let renderer = ImageRenderer(content: view.padding(padding).background(SetupRenders.glass)
            .environment(\.colorScheme, .dark))
        renderer.scale = scale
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

/// The renders only draw: nothing here acts.
@MainActor
private final class GlyphNoActions: AIActions {
    func pick(_: EngineID) {}
    func check(_: EngineID) {}
    func checkAgain(_: EngineID) {}
    func copyCommand(_: SetupGuide.Command) {}
    func openTerminal() {}
    func requestCode(_: EngineID) {}
    func openSignInPage(_: DeviceCodeChallenge) {}
    func requestBrowserSignIn(_: EngineID) {}
    func reopenSignInPage(_: BrowserSignInPage) {}
    func copyCode(_: DeviceCodeChallenge) {}
    func cancelSignIn(_: EngineID) {}
    func chooseModel(_: String, for _: EngineID) {}
    func setOfferOther(_: Bool) {}
    func setKeepWarm(_: Bool) {}
    func runSelfTest() {}
}
