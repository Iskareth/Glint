//  GeneralRenderTests.swift — Settings › General, onboarding's Shortcut &
//  spark, the recorder's face and the tap demo draw, and draw light on the
//  glass (M6a plan §2.4: render tests prove pixels, not sizes).
//
//  Each view is rendered by `ImageRenderer` at 2× over the Obsidian stand-in
//  (`#0E0E12`), and its lit pixels — at least 0.2 brighter in relative
//  luminance than the stand-in — are counted, in the default, Increase
//  Contrast and Reduce Motion contexts. Each minimum is about 80 % of what the
//  view measured on this Mac: near enough that losing a section, a row's
//  accessory or the demo's keys falls under it, far enough that a hairline's
//  anti-aliasing does not.
//
//  Not drawn here, and judged on screen: the double tap's picker, a SwiftUI
//  `Menu` (`ObsidianPickerButton`), which `ImageRenderer` leaves blank, and
//  App's recorder, an `NSView` — `ShortcutField`, its face, stands in for it.

import Foundation
import GlintCore
import SwiftUI
import Testing
@testable import GlintUI

// MARK: - Pixels

/// Renders over the Obsidian stand-in and counts lit pixels: this lane's own
/// helper (plan §2.5).
private enum GeneralPixels {
    static let standIn = (red: 0x0E, green: 0x0E, blue: 0x12)

    private static let linear: [Double] = (0 ..< 256).map { byte in
        let value = Double(byte) / 255
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    static func luminance(_ red: Int, _ green: Int, _ blue: Int) -> Double {
        0.2126 * linear[red] + 0.7152 * linear[green] + 0.0722 * linear[blue]
    }

    /// The lit pixels of `view` rendered in `design`, or nil when nothing
    /// rendered. The design override is process-wide and set only while this
    /// synchronous call runs.
    @MainActor
    static func lit(_ view: some View, in design: DesignContext) -> Int? {
        OffscreenGlass.warmUp()
        DesignContextOverride.current = design
        defer { DesignContextOverride.current = nil }
        let backdrop = Color(red: Double(standIn.red) / 255, green: Double(standIn.green) / 255,
                             blue: Double(standIn.blue) / 255)
        let renderer = ImageRenderer(content: view.background(backdrop).environment(\.colorScheme, .dark))
        renderer.scale = 2
        guard let image = renderer.cgImage, let space = CGColorSpace(name: CGColorSpace.sRGB) else { return nil }
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(data: buffer.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                          bytesPerRow: width * 4, space: space,
                                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        let floor = luminance(standIn.red, standIn.green, standIn.blue) + 0.2
        var count = 0
        var index = 0
        while index < bytes.count {
            if luminance(Int(bytes[index]), Int(bytes[index + 1]), Int(bytes[index + 2])) >= floor { count += 1 }
            index += 4
        }
        return count
    }
}

/// Default, Increase Contrast, Reduce Motion — the window is always dark.
private let contexts = [
    ("default", DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)),
    ("Increase Contrast", DesignContext(reduceMotion: false, opaqueChrome: true, dark: true)),
    ("Reduce Motion", DesignContext(reduceMotion: true, opaqueChrome: false, dark: true)),
]

/// A state with something in every section: ⌃Space and its notes, a double
/// tap and its note, a cleared chord, a warning, the login row's line.
@MainActor
private func filledState(test: String = #function, _ body: (GeneralState) -> Void) {
    withScratchDefaults(test: test) { defaults in
        let state = GeneralState(preferences: PreferenceStore(defaults: defaults, simulated: false),
                                 loginRow: LaunchAtLogin.row(status: .notRegistered, location: .elsewhere),
                                 sparkShown: true, captureEnabled: true)
        state.doubleTap = .control
        state.doubleTapNotes = [.dictationControlTwice]
        state.invokeChord = ChordLabel(modifiers: ["⌃"], key: "Space")
        state.chordNotes = [.inputSourceShortcut, .codeCompletion(names: ["VS Code", "Xcode"]), .controlSpaceSlip]
        state.invokeAssessment = .warn(.sendNearMiss(dropped: "⇧"))
        state.cleared = [ClearedShortcut(role: .invoke, chord: ChordLabel(modifiers: ["⌘"], key: "J"),
                                         reason: .commandOnly(key: "J"),
                                         restored: .chord(ChordLabel(modifiers: ["⌃"], key: "Space")))]
        body(state)
    }
}

/// One view, and the least it may light in each context.
private struct Sample {
    let name: String
    /// Default, Increase Contrast, Reduce Motion.
    let minimums: [Int]
    let view: @MainActor (GeneralState) -> AnyView
}

/// About 80 % of what each measured on this Mac (1× display host, rendered at
/// 2×), per context: the recording face's lit border and the demo's
/// storyboard captions are what their contexts change.
@MainActor
private let samples: [Sample] = [
    // Measured 77780 / 78097 / 77780, with ⌃Space's three notes (decision 254).
    Sample(name: "GeneralPane", minimums: [62_200, 62_400, 62_200]) { state in
        AnyView(GeneralPane(state: state) {
            ShortcutField(chord: state.invokeChord, isRecording: false)
        } captureRecorder: {
            ShortcutField(chord: nil, isRecording: false)
        }.frame(width: Tokens.Obsidian.Content.width))
    },
    // Measured 62829 / 62993 / 63690: ⌃Space's demo, practice line and notes.
    Sample(name: "ShortcutSparkStep", minimums: [50_200, 50_400, 50_900]) { state in
        AnyView(ShortcutSparkStep(state: state) {
            ShortcutField(chord: state.invokeChord, isRecording: false)
        }.frame(width: Tokens.Obsidian.Onboarding.contentWidth))
    },
    // Measured 1451 in each.
    Sample(name: "ShortcutField empty", minimums: [1_160, 1_160, 1_160]) { _ in
        AnyView(ShortcutField(chord: nil, isRecording: false))
    },
    // Measured 490 in each: the glyphs on their keycaps.
    Sample(name: "ShortcutField chord", minimums: [390, 390, 390]) { _ in
        AnyView(ShortcutField(chord: ChordLabel(modifiers: ["⇧", "⌘"], key: "K"), isRecording: false))
    },
    // Measured 2382 / 1541 / 2382: the lit dashed border — a plain
    // hairline under Increase Contrast.
    Sample(name: "ShortcutField recording", minimums: [1_900, 1_230, 1_900]) { _ in
        AnyView(ShortcutField(chord: nil, isRecording: true))
    },
    // Measured 506 / 506 / 1447: the two glyphs, and the storyboard's
    // captions under Reduce Motion.
    Sample(name: "TapDemoView", minimums: [400, 400, 1_150]) { _ in
        AnyView(TapDemoView(modifier: .control))
    },
    // Measured 1117 / 1117 / 1978: the two keys' glyph and name, and the
    // storyboard's captions under Reduce Motion.
    Sample(name: "ChordDemoView", minimums: [890, 890, 1_580]) { _ in
        AnyView(ChordDemoView(chord: ChordLabel(modifiers: ["⌃"], key: "Space")))
    },
]

@MainActor
@Test func theGeneralViewsDrawLightOnTheGlass() {
    filledState { state in
        for (contextIndex, (contextName, context)) in contexts.enumerated() {
            for sample in samples {
                let lit = GeneralPixels.lit(sample.view(state), in: context)
                #expect(lit != nil, "\(sample.name) did not render (\(contextName))")
                guard let lit else { continue }
                let minimum = sample.minimums[contextIndex]
                #expect(lit >= minimum, "\(sample.name) (\(contextName)) lit \(lit), under \(minimum)")
            }
        }
    }
}
