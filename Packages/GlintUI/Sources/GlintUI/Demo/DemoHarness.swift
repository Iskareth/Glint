//  DemoHarness.swift — see every state, and the real windows, without the app.
//
//  M1 ends in a sign-off gate where the user judges the look, the motion and the
//  non-intrusiveness on their own Mac (PLAN §7). The app target drives that with
//  a fake engine and the real selection reader; this harness is the other half:
//  it puts every state of DESIGN §4.2 on screen side by side — including the
//  ones a happy path never reaches — and it can open the **real**
//  `SparkWindow` and `PopoverPanel` so the morph, the spring and the placement
//  are judged on the actual windows rather than on an inline preview.
//
//  It costs no subscription usage: the "stream" is a local string played back
//  with delays, exactly as `FakeEngine` will do in M3.

import AppKit
import SwiftUI

@MainActor
public struct DemoHarnessView: View {
    @State private var scenario: PopoverFixtures.Scenario = .prompt
    /// The stage's model, wired to `stream` in `init`, before the view is
    /// drawn — it was wired by a state write in `.onAppear`, which a one-shot
    /// render (`RenderSmokeTests`) has no business making.
    @State private var model: SessionModel
    /// Holds the replayed stream; a reference, so the callbacks wired in
    /// `init` reach the same task the view cancels.
    @State private var stream: DemoStream
    @State private var windows = DemoWindows()
    @State private var appearance: DemoAppearance = .system
    /// Swaps the stage for `SparkIconGallery` — the spark at 24 pt over every
    /// background, in every appearance, at rest and hovered, beside a blow-up
    /// and the menu-bar silhouettes.
    @State private var showingIconGallery = false
    /// Forces the spark's hover state on the stage, so the hover scale can be
    /// judged without chasing a 24 pt target with the pointer.
    @State private var sparkHovered = false

    public init() {
        let stream = DemoStream()
        _stream = State(initialValue: stream)
        _model = State(initialValue: stream.wired(PopoverFixtures.model(for: .prompt)))
    }

    /// An `HStack`, not an `HSplitView`. Each pane of an `HSplitView` is a
    /// SwiftUI graph hosted inside AppKit's split view, and on macOS 27 (26B131,
    /// measured 2026-11-16) tearing such a pane down outside an update — what
    /// `ImageRenderer` does when it is released — traps in SwiftUI ("no current
    /// update to enqueue action to") if anything in it ever appeared with an
    /// `.onAppear`, `.task` or `.onChange`, or is a radio-group `Picker`. Both
    /// panes hold such views (the popover among them), so the harness could not
    /// be drawn by `RenderSmokeTests` at all. The same views in one graph tear
    /// down cleanly; the panes only lose their draggable divider.
    public var body: some View {
        HStack(spacing: 0) {
            list
                .frame(minWidth: 220, maxWidth: 260)
            Divider()
            stage
                .frame(minWidth: 460, maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(minWidth: 760, minHeight: 560)
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 0) {
            List(PopoverFixtures.Scenario.allCases, selection: $scenario) { item in
                Text(item.rawValue).tag(item)
            }
            .onChange(of: scenario) { _, new in
                stream.cancel()
                model = stream.wired(PopoverFixtures.model(for: new))
            }
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                // Increase Contrast, Reduce Transparency and Reduce Motion are
                // read-only environment values, so the harness forces them
                // instead of asking the reviewer to change System Settings
                // (DESIGN §11 steps 5 and 6).
                Picker("Appearance", selection: $appearance) {
                    ForEach(DemoAppearance.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.radioGroup)
                .onChange(of: appearance) { _, new in
                    DesignContextOverride.current = new.context
                }
                Button("Replay a stream") { stream.replay(into: model) }
                Button("Open the real windows") { windows.showRealSurfaces(for: scenario) }
                Button("Close the real windows") { windows.hide() }
                Toggle("Icon gallery", isOn: $showingIconGallery)
                Toggle("Spark hovered", isOn: $sparkHovered)
            }
            .padding(12)
        }
    }

    /// A chip of the popover's material, at the appearance stated, so a glyph
    /// can be looked at where it is actually drawn. The colour is the measured
    /// middle of that material's range (`Tokens.Palette.MaterialSurface`), not a
    /// flat white or a flat black — those flatter a light mark and a dark one
    /// respectively, which is how a glyph passes a review and fails in the app.
    private func onMaterial(dark: Bool, @ViewBuilder content: () -> some View) -> some View {
        let surface = dark
            ? Tokens.Palette.MaterialSurface.dark.overDimContent
            : Tokens.Palette.MaterialSurface.light.overMidContent
        return content()
            .padding(8)
            .background(surface)
            .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
            .environment(\.colorScheme, dark ? .dark : .light)
    }

    /// The spark as `SparkView` draws it: the glass plate, and the glyph at
    /// `markFraction` carrying the hover scale.
    private var demoSpark: some View {
        ZStack {
            SparkGlassPlate(side: Tokens.Shape.sparkDiameter)
            SparkGlyph(size: Tokens.Shape.sparkDiameter * SparkIcon.markFraction)
                .scaleEffect(sparkHovered ? Tokens.Motion.sparkHoverScale : 1)
        }
    }

    @ViewBuilder
    private var stage: some View {
        if showingIconGallery {
            ScrollView([.horizontal, .vertical]) { SparkIconGallery() }
        } else {
            ZStack {
                // Something to judge vibrancy and the spark's contrast against.
                DemoBackdrop()
                VStack(spacing: 24) {
                    PopoverView(model: model)
                    // The spark as the window draws it — the glass plate with
                    // the glyph at `markFraction` — in both appearances over the
                    // backdrop, beside the capsule's trailing glyph **at the
                    // capsule's own 16 pt**: one crystal at two sizes, so this
                    // row is where a reviewer checks that they read as one mark.
                    //
                    // **The glyphs sit on the popover's material, not on the
                    // backdrop.** A 16 pt glyph laid straight on the demo's
                    // photographic backdrop is a glyph in a place the app never
                    // draws it: in the app it only ever sits inside the capsule,
                    // on `color.material`. The chips carry the middle of the
                    // range each appearance's material was measured to resolve
                    // across (`Tokens.Palette.MaterialSurface`), which is the
                    // surface its contrast was designed against.
                    //
                    // (This row drew the 18 pt `standalone` glyph before, which
                    // is a size and a treatment the app never uses; the bare
                    // glyph still gets a place at the end, since `standalone` is
                    // what this view offers a mark laid on the user's content.)
                    HStack(spacing: 32) {
                        demoSpark
                        demoSpark.colorScheme(.dark)
                        onMaterial(dark: false) {
                            SparkGlyph(size: Tokens.Metric.capsuleSparkGlyphSize, on: .popover)
                        }
                        onMaterial(dark: true) {
                            SparkGlyph(size: Tokens.Metric.capsuleSparkGlyphSize, on: .popover)
                        }
                        onMaterial(dark: true) {
                            SparkGlyph(size: Tokens.Metric.capsuleSparkGlyphSize,
                                       shimmering: true, on: .popover)
                        }
                        SparkGlyph(size: Tokens.Shape.sparkDiameter, standalone: true)
                    }
                    .animation(Tokens.Motion.quick, value: sparkHovered)
                }
                .padding(40)
            }
        }
    }
}

/// The harness's sample stream. A sent prompt or a follow-up typed into the
/// inline popover replays it under the prompt, so the follow-up loop — field
/// below the answer, ⏎ sends, the next turn streams in above it (decision 61)
/// — can be judged without the app or an engine. Every other callback stays a
/// no-op.
@MainActor
final class DemoStream {
    private var task: Task<Void, Never>?

    func cancel() { task?.cancel() }

    /// `session` with its callbacks pointed at this stream. Each callback
    /// replays into the session it belongs to, held weakly.
    func wired(_ session: SessionModel) -> SessionModel {
        session.callbacks.send = { [weak self, weak session] in
            guard let session else { return }
            self?.replay(into: session, sentPrompt: $0)
        }
        session.callbacks.sendFollowUp = { [weak self, weak session] in
            guard let session else { return }
            self?.replay(into: session, sentPrompt: $0)
        }
        session.callbacks.runChip = { [weak self, weak session] chip, _ in
            guard let session else { return }
            self?.replay(into: session, sentPrompt: chip.title)
        }
        session.callbacks.regenerate = { [weak self, weak session] in
            guard let session else { return }
            self?.replay(into: session, sentPrompt: session.sentPrompt ?? Self.demoPrompt)
        }
        session.callbacks.interrupt = { [weak self, weak session] in
            self?.cancel()
            guard let session, session.state == .streaming else { return }
            // As `Coordinator` does: partial text is a Result, none is an Error.
            if session.result.hasText {
                session.finishTurn()
            } else {
                session.showError(.engine(kind: .emptyResult, engine: .claude,
                                          otherEngineReady: false, providerMessage: nil))
            }
        }
        return session
    }

    private static let demoPrompt = "Make this friendlier and a little shorter"

    /// Plays the sample result back in small chunks so the chunk reveal, the
    /// grow-only spring and the auto-scroll can be seen.
    func replay(into session: SessionModel, sentPrompt: String = DemoStream.demoPrompt) {
        let trimmed = sentPrompt.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        task?.cancel()
        session.beginStreaming(sentPrompt: trimmed)
        task = Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            var remaining = Substring(PopoverFixtures.sampleResult)
            while !remaining.isEmpty, !Task.isCancelled {
                let chunk = remaining.prefix(Int.random(in: 4 ... 18))
                remaining = remaining.dropFirst(chunk.count)
                session.appendDelta(String(chunk))
                try? await Task.sleep(for: .milliseconds(28))
            }
            guard !Task.isCancelled else { return }
            session.finishTurn()
        }
    }
}

/// The appearances a reviewer has to see at the M1 gate (DESIGN §11 step 6).
enum DemoAppearance: String, CaseIterable, Identifiable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"
    case increaseContrast = "Increase Contrast"
    case reduceMotion = "Reduce Motion"

    var id: String { rawValue }

    var context: DesignContext? {
        switch self {
        case .system: nil
        case .light: DesignContext(reduceMotion: false, opaqueChrome: false, dark: false)
        case .dark: DesignContext(reduceMotion: false, opaqueChrome: false, dark: true)
        case .increaseContrast: DesignContext(reduceMotion: false, opaqueChrome: true, dark: false)
        case .reduceMotion: DesignContext(reduceMotion: true, opaqueChrome: false, dark: false)
        }
    }
}

/// A backdrop with light and dark halves, so the spark glyph's legibility over
/// both can be judged at a glance (DESIGN §11 step 6).
struct DemoBackdrop: View {
    var body: some View {
        HStack(spacing: 0) {
            Color.white
            Color.black
        }
        .overlay {
            LinearGradient(
                colors: [.orange.opacity(0.35), .blue.opacity(0.35)],
                startPoint: .topLeading, endPoint: .bottomTrailing
            )
            .blendMode(.overlay)
        }
    }
}

/// Opens the real `SparkWindow` and `PopoverPanel` near the pointer.
@MainActor
@Observable
final class DemoWindows {
    private var spark: SparkWindowController?
    private var panel: PopoverPanelController?

    /// The real windows get a model of their **own**. A `ResultTextStore` holds
    /// one text view, and `attach` overwrites it, so handing the panel the model
    /// the harness is already rendering inline would leave whichever view
    /// attached last the only one receiving deltas — and the other frozen.
    func showRealSurfaces(for scenario: PopoverFixtures.Scenario) {
        hide()
        let pointer = NSEvent.mouseLocation
        let anchor = CGRect(x: pointer.x - 120, y: pointer.y - 8, width: 240, height: 16)

        let sparkController = SparkWindowController()
        let panelController = PopoverPanelController(model: PopoverFixtures.model(for: scenario))
        panelController.onDismiss = { [weak self] _ in self?.hide() }
        sparkController.onActivate = { [weak sparkController] in
            let sparkFrame = sparkController?.frame
            // The morph's 120 ms spark fade, not the 160 ms dismissal — the two
            // windows start and end on the same frames (DESIGN §7.1).
            sparkController?.dismissForMorph()
            panelController.show(anchor: anchor, morphingFrom: sparkFrame)
        }
        sparkController.show(anchor: .init(rect: anchor, source: .selectionBounds))
        spark = sparkController
        panel = panelController
    }

    func hide() {
        spark?.dismiss()
        panel?.invalidate()
        spark = nil
        panel = nil
    }
}

// MARK: - Previews

#Preview("Every state") {
    DemoHarnessView()
}

#Preview("Prompt — Edit") {
    PopoverView(model: PopoverFixtures.model(for: .prompt)).padding(40)
}

#Preview("Streaming") {
    PopoverView(model: PopoverFixtures.model(for: .streaming)).padding(40)
}

#Preview("Result") {
    PopoverView(model: PopoverFixtures.model(for: .result)).padding(40)
}

#Preview("Result, follow-up typed") {
    PopoverView(model: PopoverFixtures.model(for: .resultFollowUp)).padding(40)
}

#Preview("Error over a retained result") {
    PopoverView(model: PopoverFixtures.model(for: .errorWithResult)).padding(40)
}

#Preview("Engine missing") {
    PopoverView(model: PopoverFixtures.model(for: .engineMissing)).padding(40)
}

#Preview("Secure input blocked") {
    PopoverView(model: PopoverFixtures.model(for: .secureInput)).padding(40)
}

#Preview("No selection") {
    PopoverView(model: PopoverFixtures.model(for: .noSelection)).padding(40)
}
