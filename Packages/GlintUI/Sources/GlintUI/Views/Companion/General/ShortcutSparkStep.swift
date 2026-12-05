//  ShortcutSparkStep.swift — onboarding's step 4, Shortcut & spark (M6a, D5,
//  D15, D16; PLAN §3.7, onboarding research §7.4; ⌃Space since 2026-11-12,
//  DESIGN decisions 251 and 256).
//
//  In the order a newcomer needs it: what to press — the shortcut in force,
//  ⌃Space by default; the press shown once (`ChordDemoView`, with
//  `Replay`); a place to try it — `Try it here: press ⌃Space` turns to a ✓
//  when the hot key fires while this step is in front
//  (`GeneralState.practiceTakesChordPress`, App's `ShortcutSettings`); the
//  recorder; the spark; and, behind `Use a double tap instead…`, the double
//  tap's picker. Under the panel, what is worth knowing about the shortcut —
//  macOS's input-source shortcut with `Open Keyboard Settings`, the editors
//  ⌃Space is code completion in, the slip — as Settings › General says it.
//
//  With no shortcut and the double tap on, the step teaches the tap as it did
//  before (`TapDemoView`, `TapPractice` in App, which never sees Glint's own
//  window from the global monitor, so practising cannot open Glint); with
//  neither, the spark.
//
//  **Until a ⌃Space press has reached Glint** (owner, 2026-11-16; DESIGN
//  decision 280) the step still leads with `Try it here: press ⌃Space` — the
//  press that arrives is what proves the chord, and turns off the double tap
//  of ⌃ Glint keeps on meanwhile (its row is not drawn here: it is a stand-in,
//  not a choice). Only when no press has come after `GeneralState.askDelay`
//  and macOS lists ⌃Space as its own (`isTakenBySystem` — which says only
//  that it *may* take the press: macOS 15.7 took it, macOS 27.2.1 let it
//  through) does the offer appear under the practice: macOS uses ⌃Space to
//  switch keyboard languages — give it to Glint? (`ControlSpaceAskView`),
//  with `Open Keyboard Settings`, the path in words, `Keep macOS's shortcut`
//  and what opens Glint until then — never the tap as working before the
//  grant it needs. After the user's no, the step teaches the tap.

//  The shell draws the title, the footer and the timeline; this is the
//  column's content.

import GlintCore
import SwiftUI

public struct ShortcutSparkStep<InvokeRecorder: View>: View {
    private let state: GeneralState
    private let invokeRecorder: InvokeRecorder

    @State private var replay = 0
    @State private var showsDoubleTap = false

    public init(state: GeneralState, @ViewBuilder invokeRecorder: () -> InvokeRecorder) {
        self.state = state
        self.invokeRecorder = invokeRecorder()
    }

    public var body: some View {
        DesignContextBox { design in
            let rhythm = Tokens.Obsidian.Rhythm.self
            VStack(alignment: .leading, spacing: rhythm.section) {
                VStack(alignment: .leading, spacing: rhythm.group) {
                    if let intro {
                        Text(intro)
                            .obsidianType(ShortcutSparkStepLayout.bodySize,
                                          lineHeight: ShortcutSparkStepLayout.bodyLineHeight)
                            .foregroundStyle(ObsidianSurface.ink(.strong, on: .base, design: design))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    switch state.lesson {
                    case let .chord(chord):
                        demo(ChordDemoView(chord: chord, replay: replay), practice: Copy.General.practice(chord),
                             done: Copy.General.practiceDoneChord, design: design)
                    case let .doubleTap(tap):
                        demo(TapDemoView(modifier: tap, replay: replay), practice: Copy.General.practice(tap),
                             done: Copy.General.practiceDone, design: design)
                    case .doubleTapAfterAccessibility, .spark:
                        EmptyView()
                    }
                    if state.stepShowsAsk {
                        ControlSpaceAskView(state: state)
                    }
                }
                VStack(alignment: .leading, spacing: rhythm.group) {
                    ObsidianPanel {
                        ObsidianRow(title: Copy.General.keyboardShortcut, detail: Copy.General.keyboardShortcutDetail) {
                            invokeRecorder
                        }
                        if doubleTapShown {
                            ObsidianRow(title: Copy.General.doubleTap,
                                        detail: Copy.General.doubleTapDetail(state.doubleTap), separatorAbove: true) {
                                DoubleTapPicker(state: state)
                            }
                        }
                        ObsidianRow(title: Copy.General.showSpark, detail: Copy.General.showSparkDetail,
                                    separatorAbove: true) {
                            GeneralToggle(title: Copy.General.showSpark, isOn: state.sparkShown) {
                                state.actions?.setSparkShown($0)
                            }
                        }
                    }
                    ShortcutNoticeLines(lines: GeneralNoticeLine.shortcut(state, on: .step(askShown: state.stepShowsAsk,
                                                                                         tapRowShown: doubleTapShown)),
                                        state: state)
                    // While the offer stands it names the double tap itself.
                    if !doubleTapShown, !state.stepShowsAsk {
                        Button(Copy.General.useADoubleTapInstead) { showsDoubleTap = true }
                            .buttonStyle(ObsidianButtonStyle(.link, on: .base))
                    }
                    quiet(state.invokeChord == nil ? Copy.General.shortcutExplanation : nil, design: design)
                    quiet(doubleTapShown ? state.doubleTap.map(Copy.General.stepWhy) : nil, design: design)
                }
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
        }
    }

    /// What to press: what the step teaches (`GeneralState.lesson`).
    private var intro: String? {
        switch state.lesson {
        case let .chord(chord): return Copy.General.stepIntro(chord)
        case let .doubleTap(tap): return Copy.General.stepIntro(tap)
        case let .doubleTapAfterAccessibility(tap): return Copy.General.stepIntroAfterAccessibility(tap)
        case .spark: return state.invokeChord == nil ? Copy.General.stepIntroNoKey : Copy.General.stepIntroSpark
        }
    }

    /// The double tap's row is open once asked for, or whenever a tap of the
    /// user's is on — a way in the user cannot see is a press they cannot
    /// explain. A tap standing in for an unproven chord is not drawn here: it
    /// goes with the chord's first press, and the offer names it when it
    /// matters (decision 280).
    private var doubleTapShown: Bool { showsDoubleTap || (state.doubleTap != nil && !state.tapIsStandIn) }

    private func demo(_ keys: some View, practice: String, done: String, design: DesignContext) -> some View {
        HStack(alignment: .center, spacing: ShortcutSparkStepLayout.demoGap) {
            keys
            VStack(alignment: .leading, spacing: 6) {
                HStack(alignment: .firstTextBaseline, spacing: 7) {
                    Image(systemName: state.practiceDone ? "checkmark.circle.fill" : "circle.dashed")
                        .font(.system(size: 12))
                        .foregroundStyle(ObsidianSurface.ink(state.practiceDone ? .selected : .glyph, on: .base,
                                                             design: design))
                        .accessibilityHidden(true)
                    Text(state.practiceDone ? done : practice)
                        .obsidianType(ShortcutSparkStepLayout.bodySize)
                        .foregroundStyle(ObsidianSurface.ink(.row, on: .base, design: design))
                        .fixedSize(horizontal: false, vertical: true)
                }
                .accessibilityElement(children: .combine)
                Button(Copy.General.replay) { replay += 1 }
                    .buttonStyle(ObsidianButtonStyle(.link, on: .base))
            }
        }
    }

    @ViewBuilder
    private func quiet(_ text: String?, design: DesignContext) -> some View {
        if let text {
            Text(text)
                .obsidianType(Tokens.Obsidian.WarningLine.size, lineHeight: Tokens.Obsidian.WarningLine.lineHeight)
                .foregroundStyle(ObsidianSurface.ink(.detail, on: .base, design: design))
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

enum ShortcutSparkStepLayout {
    static let demoGap: CGFloat = 20
    /// The step's own sentences: 13/19, as Welcome's body.
    static let bodySize: CGFloat = 13
    static let bodyLineHeight: CGFloat = 19
}
