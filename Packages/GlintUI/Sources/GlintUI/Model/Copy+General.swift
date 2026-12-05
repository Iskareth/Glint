//  Copy+General.swift — Settings › General and onboarding's Shortcut & spark
//  (M6a, D9, D10, D16, D17; DESIGN §9.5).
//
//  Sentence case throughout (DESIGN §9.1); the section labels, the readouts
//  and the recorder's label are drawn uppercase by the view (D4). The step's
//  explanations moved from M1's Hotkey step (`OnboardingView.swift`) with the
//  double tap's own key in place of ⌥ — the user's choice — and the advice
//  for a shortcut naming a function key only (D38). Since 2026-11-12 the
//  step and the pane lead with the shortcut, ⌃Space by default, named as the
//  chord in force wherever a sentence says what to press (DESIGN decisions
//  251 and 256).

import GlintCore

public extension Copy {
    enum General {
        // MARK: - Sections

        public static let startupSection = "Startup"
        public static let shortcutSection = "Shortcut"
        public static let sparkSection = "Spark"
        public static let screenshotsSection = "Screenshots"

        // MARK: - Startup (D17; the row's own lines are `Copy.Companion`'s)

        public static let openAtLogin = "Open Glint when you log in"

        // MARK: - Shortcut

        public static let doubleTap = "Double tap"

        /// Under `Double tap`.
        public static func doubleTapDetail(_ tap: DoubleTapModifier?) -> String {
            guard let tap else { return "Off — open Glint with a shortcut or the spark." }
            return "Tap \(tap.symbol) twice to open Glint next to your selection."
        }

        /// The picker's name for a choice: `Double-tap Shift`, `Off`.
        public static func doubleTapChoice(_ tap: DoubleTapModifier?) -> String {
            guard let tap else { return "Off" }
            return "Double-tap \(keyName(tap))"
        }

        /// A modifier's name in words, for the picker and for VoiceOver.
        public static func keyName(_ tap: DoubleTapModifier) -> String {
            switch tap {
            case .control: "Control"
            case .option: "Option"
            case .command: "Command"
            case .shift: "Shift"
            }
        }

        /// The picker's VoiceOver label.
        public static let doubleTapPicker = "Double-tap key"

        public static let keyboardShortcut = "Keyboard shortcut"
        /// Under `Keyboard shortcut`: the way in, with or without a selection
        /// (decision 251).
        public static let keyboardShortcutDetail = "Opens Glint from any app, with or without a selection."

        /// The recorder, empty.
        public static let recordShortcut = "Record shortcut"
        /// The recorder, recording.
        public static let typeShortcut = "Type a shortcut"
        /// The recorder's VoiceOver hint.
        public static let recorderHint = "Press to record. Esc cancels, Delete clears."

        /// Carbon does not hold the chord: every press reaches the front app
        /// (moved from M1's Hotkey step).
        public static let notReceived =
            "Glint isn't receiving this shortcut — pressing it goes to the app you're in instead."
        /// The same, after `Try again` failed: the recorder is the remedy.
        public static let stillNotReceived =
            "Glint still isn't receiving this shortcut — choose a different one above."
        public static let tryAgain = "Try again"
        /// The tap's needs-Accessibility note's action.
        public static let permissions = "Permissions"
        /// The input-source note's action: System Settings › Keyboard, where
        /// the user turns macOS's ⌃Space off — Glint never does (decision
        /// 254).
        public static let openKeyboardSettings = "Open Keyboard Settings"

        // MARK: - Until ⌃Space has reached Glint (owner, 2026-11-16; decision 280)

        /// The offer Shortcut & spark makes when no ⌃Space press has arrived
        /// after a few seconds and macOS lists ⌃Space, and General makes under
        /// its Shortcut panel — the owner's words.
        public static let controlSpaceAsk = "macOS uses ⌃Space to switch keyboard languages. Give it to Glint?"
        /// Where to say yes, in words, from where `Open Keyboard Settings`
        /// lands — System Settings › Keyboard: no documented link goes deeper.
        public static let controlSpaceAskPath =
            "Keyboard Shortcuts… › Input Sources › untick “Select the previous input source”."
        /// The ask's no.
        public static let keepMacOSShortcut = "Keep macOS's shortcut"
        /// The follow-up, the moment macOS's list lets go of ⌃Space: only a
        /// press says it works.
        public static let controlSpaceFreed = "macOS has let go of ⌃Space — press it to try it."

        /// Under `Double tap` while the tap stands in for a chord no press of
        /// which has reached Glint (decision 280).
        public static func standInDetail(_ tap: DoubleTapModifier, chord: ChordLabel) -> String {
            "Tap \(tap.symbol) twice to open Glint — on until \(chord.text) has opened it once."
        }

        /// What opens Glint until ⌃Space has — never a double tap as working
        /// before the grant it needs.
        public static func meanwhile(_ meanwhile: HeldChordMeanwhile) -> String {
            switch meanwhile {
            case let .doubleTap(tap):
                "Until then, double-tap \(tap.symbol) to open Glint."
            case let .doubleTapAfterAccessibility(tap):
                "Until then, open Glint from the menu bar — double-tapping \(tap.symbol) works once Glint has "
                    + "Accessibility."
            case .spark:
                "Until then, click the spark to open Glint."
            case .menuBar:
                "Until then, open Glint from the menu bar."
            }
        }

        // MARK: - Spark (D9, D10)

        public static let showSpark = "Show the spark when you select text"
        public static let showSparkDetail = "The small mark next to a selection. Click it to open Glint."
        public static let whereItShows = "Where it shows"

        /// `Where it shows`, global in v1 (D10).
        public static func placement(_ placement: SparkPlacement) -> String {
            switch placement {
            case .readAndEdit: "Read and edit"
            case .editOnly: "Edit only"
            }
        }

        public static let delay = "Delay before it appears"
        public static let stay = "How long it stays"
        public static let resetTiming = "Reset timing"

        /// The delay's readout: `300 ms`.
        public static func milliseconds(_ value: Int) -> String {
            "\(value) ms"
        }

        /// The stay's readout, in seconds to one decimal: `3.0 s`, `2.5 s`.
        public static func seconds(fromMilliseconds value: Int) -> String {
            let tenths = (value + 50) / 100
            return "\(tenths / 10).\(tenths % 10) s"
        }

        // MARK: - Screenshots (M5's O1: off by default)

        public static let screenshotShortcut = "Screenshot shortcut"
        public static let screenshotShortcutDetail = "Draw a screenshot from any app, then ask about it."
        public static let screenshotRecorder = "Shortcut"

        // MARK: - Onboarding's Shortcut & spark

        /// What to press, first: the chord in force (decision 256).
        public static func stepIntro(_ chord: ChordLabel) -> String {
            "Select text anywhere, press \(chord.text), and the prompt opens next to it. "
                + "With nothing selected, \(chord.text) opens it too."
        }

        /// What to press, with no chord and the double tap on.
        public static func stepIntro(_ tap: DoubleTapModifier) -> String {
            "Select text anywhere, tap \(tap.symbol) twice, and the prompt opens next to it."
        }

        /// What to press, with the double tap on and no Accessibility yet:
        /// what works now first — the menu bar — then the tap, once granted.
        public static func stepIntroAfterAccessibility(_ tap: DoubleTapModifier) -> String {
            "For now, open Glint from the menu bar. Once Glint has Accessibility, select text anywhere and tap "
                + "\(tap.symbol) twice."
        }

        /// What to press with a shortcut macOS keeps and no double tap: the
        /// spark — "press your shortcut" would not work.
        public static let stepIntroSpark = "Select text anywhere and click the spark, and the prompt opens next to it."

        /// Why a tap and not a chord.
        public static func stepWhy(_ tap: DoubleTapModifier) -> String {
            "A tap on its own types nothing, so a mistimed one can't touch your document. "
                + "Holding \(tap.symbol) works as it always did."
        }

        /// The practice line for the chord, before it is done.
        public static func practice(_ chord: ChordLabel) -> String {
            "Try it here: press \(chord.text)"
        }

        /// The practice line for the tap, before it is done.
        public static func practice(_ tap: DoubleTapModifier) -> String {
            "Try it here: tap \(tap.symbol) twice"
        }

        /// The chord's practice line, done.
        public static let practiceDoneChord = "That's the shortcut — it works the same in every app."
        /// The tap's practice line, done.
        public static let practiceDone = "That's the double tap — it works the same in every app."

        /// The tap demo's VoiceOver label.
        public static func demoLabel(_ tap: DoubleTapModifier) -> String {
            "\(keyName(tap)) pressed twice"
        }

        /// The chord demo's VoiceOver label: `Control and Space pressed
        /// together`.
        public static func demoLabel(_ chord: ChordLabel) -> String {
            let names = chord.modifiers.map(modifierName) + [chord.key]
            return Copy.Shortcuts.list(names) + " pressed together"
        }

        /// A modifier glyph in words, for VoiceOver.
        static func modifierName(_ glyph: String) -> String {
            switch glyph {
            case "⌃": "Control"
            case "⌥": "Option"
            case "⇧": "Shift"
            case "⌘": "Command"
            default: glyph
            }
        }

        public static let replay = "Replay"
        /// The tap demo's storyboard under Reduce Motion, one caption a key.
        public static let tapOnce = "Tap"
        public static let tapAgain = "Tap again"
        /// The chord demo's storyboard under Reduce Motion: each modifier,
        /// then the key.
        public static let holdModifier = "Hold"
        public static let pressKey = "Press"
        /// Opens the `Double tap` row, which the step shows only once asked
        /// for or while a tap is on (decision 256).
        public static let useADoubleTapInstead = "Use a double tap instead…"
        /// With no shortcut and no double tap, the step's first line.
        public static let stepIntroNoKey =
            "Select text anywhere, then press your shortcut or click the spark, and the prompt opens next to it."

        /// Under the recorder while no shortcut is set (moved from M1's
        /// Hotkey step; D38's advice).
        public static let shortcutExplanation =
            "Add ⌘ or use a function key like F5: if Glint misses a shortcut that types a character, the character "
                + "lands in your document."
    }
}
