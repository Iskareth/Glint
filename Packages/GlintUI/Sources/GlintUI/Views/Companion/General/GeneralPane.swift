//  GeneralPane.swift — Settings › General (M6a, PLAN §3.7; D9, D10, D15–D17,
//  D41; DESIGN §13).
//
//  Four sections on K1's panels, as the Settings mockup lays them out:
//
//    · Startup — `Open Glint when you log in` (D17), its line and action
//      under the panel;
//    · Shortcut — the keyboard shortcut's recorder, ⌃Space by default, then
//      the double tap's picker (D16; off by default, decision 251) — saying
//      until when a tap that stands in for ⌃Space stays on — then, until a
//      ⌃Space press has reached Glint and while macOS lists it, the step's
//      offer to free it (`ControlSpaceAskView`, decision 280), then every
//      sentence about them: a chord cleared at launch (D41), a refused
//      change to the ways in (D15), the last recording's verdict (D38), a
//      chord Glint is not receiving, a chord that misses destructively, what
//      is worth knowing about the chord in force — macOS holding it too, for
//      ⌃Space its input-source shortcut with `Open Keyboard Settings`, the
//      editors it is code completion in, its slip (decision 254) — and the
//      double tap's notes;
//    · Spark — shown or not, where it shows (D10), the two timing sliders and
//      `Reset timing` (D9);
//    · Screenshots — the capture shortcut's toggle and recorder (M5's O1),
//      the recorder usable only while the toggle is on.
//
//  The recorders are App's (`ShortcutRecorder`), passed in as views: an
//  `NSViewRepresentable` cannot live in this module, and a render test
//  passes `ShortcutField`, the recorder's own face. The picker is a SwiftUI
//  `Menu` (`ObsidianPickerButton`), which only the screen shows.

import GlintCore
import SwiftUI

public struct GeneralPane<InvokeRecorder: View, CaptureRecorder: View>: View {
    private let state: GeneralState
    private let invokeRecorder: InvokeRecorder
    private let captureRecorder: CaptureRecorder

    public init(state: GeneralState, @ViewBuilder invokeRecorder: () -> InvokeRecorder,
                @ViewBuilder captureRecorder: () -> CaptureRecorder)
    {
        self.state = state
        self.invokeRecorder = invokeRecorder()
        self.captureRecorder = captureRecorder()
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: Tokens.Obsidian.Section.spacing) {
            startup
            shortcut
            spark
            screenshots
        }
        .frame(maxWidth: .infinity, alignment: .topLeading)
    }

    // MARK: - Startup

    private var startup: some View {
        ObsidianSection(title: Copy.General.startupSection) {
            ObsidianPanel {
                ObsidianRow(title: Copy.General.openAtLogin) {
                    GeneralToggle(title: Copy.General.openAtLogin, isOn: state.loginRow.isOn) {
                        state.actions?.setOpenAtLogin($0)
                    }
                    .disabled(!state.loginRow.isAvailable)
                }
            }
            if let line = state.loginRow.line {
                CompanionNoticeRow(glyph: "info.circle", sentence: line, action: loginAction)
                    .padding(.top, Tokens.Obsidian.WarningLine.topGap - Tokens.Obsidian.Section.labelToPanel)
            }
        }
    }

    private var loginAction: CompanionAction? {
        guard state.loginRow.action == .openLoginItems else { return nil }
        return CompanionAction(Copy.Companion.openLoginItems) { [state] in state.actions?.openLoginItems() }
    }

    // MARK: - Shortcut

    private var shortcut: some View {
        ObsidianSection(title: Copy.General.shortcutSection) {
            ObsidianPanel {
                ObsidianRow(title: Copy.General.keyboardShortcut, detail: Copy.General.keyboardShortcutDetail) {
                    invokeRecorder
                }
                ObsidianRow(title: Copy.General.doubleTap, detail: GeneralPane.doubleTapDetail(state),
                            separatorAbove: true)
                {
                    DoubleTapPicker(state: state)
                }
            }
            // The step's offer to free ⌃Space, at once here: General is not
            // the first thing a user sees (decision 280).
            if state.controlSpaceAsk != nil {
                ControlSpaceAskView(state: state)
                    .padding(.top, Tokens.Obsidian.WarningLine.topGap - Tokens.Obsidian.Section.labelToPanel)
            }
            ShortcutNoticeLines(lines: GeneralNoticeLine.shortcut(state, on: .settings(askShown: state.controlSpaceAsk != nil)),
                                state: state)
        }
    }

    // MARK: - Spark

    private var spark: some View {
        ObsidianSection(title: Copy.General.sparkSection) {
            ObsidianPanel {
                ObsidianRow(title: Copy.General.showSpark, detail: Copy.General.showSparkDetail) {
                    GeneralToggle(title: Copy.General.showSpark, isOn: state.sparkShown) {
                        state.actions?.setSparkShown($0)
                    }
                }
                ObsidianRow(title: Copy.General.whereItShows, separatorAbove: true) {
                    ObsidianSegmented(
                        selection: Binding(get: { state.sparkPlacement }, set: { state.setPlacement($0) }),
                        options: SparkPlacement.allCases.map { .init($0, title: Copy.General.placement($0)) },
                        label: Copy.General.whereItShows
                    )
                }
                ObsidianRow(title: Copy.General.delay, separatorAbove: true) {
                    ObsidianSlider(
                        value: Binding(get: { Double(state.sparkTiming.delayMilliseconds) },
                                       set: { state.setDelay(milliseconds: $0) }),
                        range: Double(SparkTiming.delayRange.lowerBound) ... Double(SparkTiming.delayRange.upperBound),
                        step: Double(SparkTiming.delayStep),
                        label: Copy.General.delay
                    ) { Copy.General.milliseconds(Int($0)) }
                        .frame(width: GeneralLayout.sliderWidth)
                }
                ObsidianRow(title: Copy.General.stay, separatorAbove: true) {
                    ObsidianSlider(
                        value: Binding(get: { Double(state.sparkTiming.stayMilliseconds) },
                                       set: { state.setStay(milliseconds: $0) }),
                        range: Double(SparkTiming.stayRange.lowerBound) ... Double(SparkTiming.stayRange.upperBound),
                        step: Double(SparkTiming.stayStep),
                        label: Copy.General.stay
                    ) { Copy.General.seconds(fromMilliseconds: Int($0)) }
                        .frame(width: GeneralLayout.sliderWidth)
                }
            }
            HStack {
                Spacer(minLength: 0)
                Button(Copy.General.resetTiming) { state.resetTiming() }
                    .buttonStyle(ObsidianButtonStyle(.link, on: .base))
                    .disabled(state.timingIsDefault)
            }
            .padding(.top, Tokens.Obsidian.WarningLine.topGap - Tokens.Obsidian.Section.labelToPanel)
        }
    }

    // MARK: - Screenshots

    private var screenshots: some View {
        ObsidianSection(title: Copy.General.screenshotsSection) {
            ObsidianPanel {
                ObsidianRow(title: Copy.General.screenshotShortcut, detail: Copy.General.screenshotShortcutDetail) {
                    GeneralToggle(title: Copy.General.screenshotShortcut, isOn: state.captureEnabled) {
                        state.actions?.setCaptureShortcutEnabled($0)
                    }
                }
                ObsidianRow(title: Copy.General.screenshotRecorder, separatorAbove: true) {
                    captureRecorder
                        .disabled(!state.captureEnabled)
                }
            }
            ShortcutNoticeLines(lines: GeneralNoticeLine.capture(state), state: state)
        }
    }
}

extension GeneralPane {
    /// Under `Double tap`: until when a stand-in tap stays on (decision 280),
    /// else what the tap does.
    @MainActor
    static func doubleTapDetail(_ state: GeneralState) -> String {
        if state.tapIsStandIn, let tap = state.doubleTap, let chord = state.invokeChord {
            return Copy.General.standInDetail(tap, chord: chord)
        }
        return Copy.General.doubleTapDetail(state.doubleTap)
    }
}

enum GeneralLayout {
    /// The timing sliders' track and readout, inside a row of the column. Not
    /// in the mockup.
    static let sliderWidth: CGFloat = 220
}

// MARK: - Pieces the pane and the step share

/// K1's switch, labelled for VoiceOver, sending the user's change as a
/// command rather than binding the state: the state follows what App did.
struct GeneralToggle: View {
    let title: String
    let isOn: Bool
    let change: (Bool) -> Void

    var body: some View {
        Toggle(title, isOn: Binding(get: { isOn }, set: { change($0) }))
            .toggleStyle(ObsidianToggleStyle())
    }
}

/// The double tap's picker: ⌃ ⌥ ⌘ ⇧ and Off (D16), as a menu.
struct DoubleTapPicker: View {
    let state: GeneralState

    static let choices: [DoubleTapModifier?] = DoubleTapModifier.allCases.map(Optional.some) + [nil]

    var body: some View {
        ObsidianPickerButton(
            keycaps: Self.keycaps(state.doubleTap),
            label: Copy.General.doubleTapChoice(state.doubleTap),
            accessibilityTitle: Copy.General.doubleTapPicker
        ) {
            ForEach(Self.choices.indices, id: \.self) { index in
                let choice = Self.choices[index]
                Button {
                    state.actions?.chooseDoubleTap(choice)
                } label: {
                    if choice == state.doubleTap {
                        Label(Copy.General.doubleTapChoice(choice), systemImage: "checkmark")
                    } else {
                        Text(Copy.General.doubleTapChoice(choice))
                    }
                }
            }
        }
    }

    /// Two keycaps of the modifier, or none when off.
    static func keycaps(_ tap: DoubleTapModifier?) -> [String] {
        tap.map { [$0.symbol, $0.symbol] } ?? []
    }
}

/// One sentence under a panel, its glyph and its action.
struct GeneralNoticeLine: Equatable {
    enum Action: Equatable { case tryAgain, permissions, keyboardSettings }

    let glyph: String
    let sentence: String
    let action: Action?

    static let warning = "exclamationmark.triangle"
    static let fault = "exclamationmark.circle"
    static let info = "info.circle"

    /// The lines under the Shortcut panel, the most pressing first: a chord
    /// cleared at launch, a refused change, the last recording's verdict, a
    /// chord Glint is not receiving, then what is merely worth knowing — the
    /// chord in force's notes, then the double tap's.
    ///
    /// Where the lines are drawn, and what is on screen beside them.
    enum Surface: Equatable {
        /// Settings › General: every line, but the input-source note while
        /// the offer to free ⌃Space says it (decision 280).
        case settings(askShown: Bool)
        /// Shortcut & spark: while the offer stands it is the one thing the
        /// step says about ⌃Space — its notes wait until a press has arrived
        /// or the user says no — and the double tap's notes go with its row.
        case step(askShown: Bool, tapRowShown: Bool)
    }

    @MainActor
    static func shortcut(_ state: GeneralState, on surface: Surface) -> [GeneralNoticeLine] {
        let (askShown, tapRowShown, chordNotesShown) = switch surface {
        case let .settings(askShown): (askShown, true, true)
        case let .step(askShown, tapRowShown): (askShown, tapRowShown, !askShown)
        }
        var lines = state.cleared.filter { $0.role == .invoke }.map(cleared)
        if let waysIn = state.waysIn { lines += assessed(waysIn) }
        if let verdict = state.invokeAssessment { lines += assessed(verdict) }
        switch state.registrationFault {
        case .notReceived: lines.append(.init(glyph: fault, sentence: Copy.General.notReceived, action: .tryAgain))
        case .stillNotReceived: lines.append(.init(glyph: fault, sentence: Copy.General.stillNotReceived, action: nil))
        case nil: break
        }
        if let risk = state.risk { lines.append(.init(glyph: warning, sentence: Copy.Shortcuts.sentence(risk), action: nil)) }
        if chordNotesShown { lines += chordNotes(state, askShown: askShown) }
        guard tapRowShown else { return lines }
        lines += state.doubleTapNotes.map { note in
            .init(glyph: info, sentence: Copy.Shortcuts.sentence(note),
                  action: note == .tapNeedsAccessibility ? .permissions : nil)
        }
        return lines
    }

    /// What is worth knowing about the chord in force, each with its action:
    /// `Open Keyboard Settings` beside macOS's input-source shortcut — but
    /// not while the offer on screen says it (decision 280).
    @MainActor
    static func chordNotes(_ state: GeneralState, askShown: Bool) -> [GeneralNoticeLine] {
        state.chordNotes.filter { !(askShown && $0 == .inputSourceShortcut) }.map { note in
            .init(glyph: info, sentence: Copy.Shortcuts.sentence(note),
                  action: note == .inputSourceShortcut ? .keyboardSettings : nil)
        }
    }

    /// The lines under the Screenshots panel.
    @MainActor
    static func capture(_ state: GeneralState) -> [GeneralNoticeLine] {
        var lines = state.cleared.filter { $0.role == .capture }.map(cleared)
        if let verdict = state.captureAssessment { lines += assessed(verdict) }
        return lines
    }

    private static func cleared(_ chord: ClearedShortcut) -> GeneralNoticeLine {
        .init(glyph: warning, sentence: Copy.Shortcuts.cleared(chord.chord, role: chord.role, reason: chord.reason,
                                                               restored: chord.restored),
              action: nil)
    }

    private static func assessed(_ assessment: ShortcutAssessment) -> [GeneralNoticeLine] {
        switch assessment {
        case .accept: []
        case let .warn(notice): [.init(glyph: info, sentence: Copy.Shortcuts.sentence(notice), action: nil)]
        case let .refuse(notice): [.init(glyph: warning, sentence: Copy.Shortcuts.sentence(notice), action: nil)]
        }
    }
}

/// `GeneralNoticeLine`s as K1's notice rows.
struct ShortcutNoticeLines: View {
    let lines: [GeneralNoticeLine]
    let state: GeneralState

    var body: some View {
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(lines.indices, id: \.self) { index in
                    let line = lines[index]
                    CompanionNoticeRow(glyph: line.glyph, sentence: line.sentence,
                                       action: Self.action(line.action, state: state))
                }
            }
            .padding(.top, Tokens.Obsidian.WarningLine.topGap - Tokens.Obsidian.Section.labelToPanel)
        }
    }

    /// A line's action. `Try again` goes through the state, which marks the
    /// retry before App makes it (`GeneralState.retryRegistration`).
    static func action(_ kind: GeneralNoticeLine.Action?, state: GeneralState) -> CompanionAction? {
        switch kind {
        case .tryAgain: CompanionAction(Copy.General.tryAgain) { [state] in state.retryRegistration() }
        case .permissions: CompanionAction(Copy.General.permissions) { [state] in state.actions?.showPermissions() }
        case .keyboardSettings:
            CompanionAction(Copy.General.openKeyboardSettings) { [state] in state.actions?.openKeyboardSettings() }
        case nil: nil
        }
    }
}
