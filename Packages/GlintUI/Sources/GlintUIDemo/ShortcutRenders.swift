//  ShortcutRenders.swift — Shortcut & spark and Settings › General before and
//  after ⌃Space has reached Glint, as PNGs (`shortcut-*.png`; DESIGN
//  decisions 280–282, OWNER-CHECKS 550–557).
//
//  Drawn with `ImageRenderer`, the column alone, so they draw where the real
//  shell's AppKit pass does not — on macOS 27 the shell renders
//  (`OnboardingRenders`, which carries the same states as
//  `onboarding-4-shortcut-*` and `settings-general-*`) come out blank. They
//  are drawn in the opaque branch (Increase Contrast, Reduce Transparency):
//  on macOS 26 and later a panel is Liquid Glass (`obsidianLayerGlass`),
//  which `ImageRenderer` draws as an empty frame, its rows with it. The
//  layout and the words are the same in both branches; the glass is judged
//  on screen. The double tap's picker is AppKit-backed and is drawn as its
//  label; the recorder is its face, `ShortcutField`. Run alone with
//  `--render-shortcut <dir>`.

import AppKit
import GlintCore
import GlintUI
import SwiftUI

@MainActor
enum ShortcutRenders {
    private static let backdrop = Tokens.Obsidian.Opaque.root.color
    private static let controlSpace = ChordLabel(modifiers: ["⌃"], key: "Space")
    /// The step's column (decision 242).
    private static let stepWidth: CGFloat = 600
    /// Settings' column (decision 242).
    private static let paneWidth: CGFloat = 604

    static func write(into directory: URL) {
        DesignContextOverride.current = DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)
        defer { DesignContextOverride.current = nil }
        for (name, configure) in states() {
            let step = state(configure)
            render(ShortcutSparkStep(state: step) { ShortcutField(chord: step.invokeChord, isRecording: false) },
                   width: stepWidth, to: directory.appendingPathComponent("shortcut-step-\(name).png"))
            let pane = state(configure)
            render(GeneralPane(state: pane) {
                ShortcutField(chord: pane.invokeChord, isRecording: false)
            } captureRecorder: {
                ShortcutField(chord: nil, isRecording: false)
            }, width: paneWidth, to: directory.appendingPathComponent("shortcut-general-\(name).png"))
        }
    }

    /// Each state by name: before a press, with the offer, after macOS's list
    /// lets go, after the user's no — each with the grant and without — and
    /// once ⌃Space has worked.
    private static func states() -> [(String, (GeneralState) -> Void)] {
        [
            ("1-unproven", { unproven($0, waited: false) }),
            ("2-offer", { unproven($0, waited: true) }),
            ("3-offer-before-accessibility", { unproven($0, waited: true, trusted: false) }),
            ("4-freed", { state in
                unproven(state, waited: true)
                state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: false, seenWorking: false, declined: false)
            }),
            ("5-kept-macos", { state in kept(state, trusted: true) }),
            ("6-kept-macos-before-accessibility", { state in kept(state, trusted: false) }),
            ("7-working", { state in
                state.invokeChord = controlSpace
                state.trusted = true
                state.chordNotes = [.codeCompletion(names: ["VS Code", "Xcode"]), .controlSpaceSlip]
                state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: true, seenWorking: true, declined: false)
                state.practiceDone = true
            }),
        ]
    }

    /// A Mac as it ships: ⌃Space stored, no press of it yet, macOS listing
    /// it, the double tap of ⌃ standing in, VS Code and Xcode installed.
    private static func unproven(_ state: GeneralState, waited: Bool, trusted: Bool = true) {
        state.invokeChord = controlSpace
        state.doubleTap = .control
        state.tapIsStandIn = true
        state.trusted = trusted
        state.doubleTapNotes = trusted ? [.dictationControlTwice] : [.dictationControlTwice, .tapNeedsAccessibility]
        state.chordNotes = [.inputSourceShortcut, .codeCompletion(names: ["VS Code", "Xcode"]), .controlSpaceSlip]
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: true, seenWorking: false, declined: false)
        state.stepWaitedForPress = waited
    }

    /// After `Keep macOS's shortcut`: the tap the user's for good.
    private static func kept(_ state: GeneralState, trusted: Bool) {
        unproven(state, waited: true, trusted: trusted)
        state.tapIsStandIn = false
        state.keepsMacOSShortcut = true
        state.updateControlSpaceAsk(controlSpace: true, heldByMacOS: true, seenWorking: false, declined: true)
    }

    /// A store that writes nothing: `simulated` keeps it in memory.
    private static func state(_ configure: (GeneralState) -> Void) -> GeneralState {
        let state = GeneralState(preferences: PreferenceStore(defaults: UserDefaults(), simulated: true),
                                 loginRow: LaunchAtLogin.row(status: .notRegistered, location: .applications),
                                 sparkShown: true, captureEnabled: false)
        state.doubleTap = nil
        configure(state)
        return state
    }

    private static func render(_ view: some View, width: CGFloat, to url: URL) {
        let content = view.frame(width: width).padding(24).background(backdrop).environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: content)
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
