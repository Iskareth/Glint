//  Copy+Shortcuts.swift — every sentence Glint says about a shortcut or the
//  double tap (M6a, D15, D16, D38, D41; DESIGN §9.5), and about ⌃Space, the
//  way in since 2026-11-12 (DESIGN decisions 251–255).
//
//  The reasons are `ShortcutNotice` [Core] values decided by GlintAccess's
//  rules; this turns each into one sentence, so the words are tested here
//  and nowhere else. The sentences `HotkeyRisk` [App] held since M4 moved
//  here verbatim, with one change: the advice for a layout Glint cannot read
//  names a function key only — a lone Esc is refused now (D38), and as a
//  global shortcut it would take every Esc press from every app.
//
//  Sentence case (DESIGN §9.1), no exclamation marks, and each notice is one
//  sentence (DESIGN §9.4). Provider names are plain text (PLAN §11).

import GlintCore

public extension Copy {
    enum Shortcuts {
        /// The one sentence for `notice`.
        public static func sentence(_ notice: ShortcutNotice) -> String {
            switch notice {
            case .noModifier:
                "A shortcut needs ⌃, ⌥ or ⌘ — only F1 to F20 can be used on their own."
            case let .destructive(press):
                refusal(press)
            case .commandOnlyReturn:
                "⌘⏎ is Insert in Glint's popover and sends the message in many apps."
            case let .commandOnly(key):
                "⌘\(key) is a menu command in most apps — Glint would take it from all of them."
            case .sameAsOtherChord:
                "Glint already uses this shortcut for something else — choose a different one."
            case .takenByMacOS:
                "macOS already uses this shortcut — choose another, or turn it off in System Settings › Keyboard › Keyboard Shortcuts."
            case let .sendNearMiss(dropped):
                "Missing \(dropped) presses ⌘⏎, which sends the message in many apps."
            case let .knownApp(names):
                "\(list(names)) can use this shortcut too — if one of them does, only one app gets the press."
            case let .missesDestructively(press):
                risk(press)
            case .shadowedBySystem:
                "macOS also uses this shortcut, so pressing it may not reach Glint."
            case .inputSourceShortcut:
                "macOS uses ⌃Space to switch keyboard languages, so it may not reach Glint — turn that off in "
                    + "Keyboard Shortcuts › Input Sources."
            case let .codeCompletion(names):
                "⌃Space is code completion in \(list(names)) — Glint takes it from them."
            case .controlSpaceSlip:
                "Missing ⌃ types a space over your selection — ⌘Z undoes it."
            case .claudeQuickEntry:
                "The Claude app can open its quick entry with a double tap of ⌥ — if it does, both answer."
            case .typeToSiri:
                "Type to Siri can use a double tap of ⌘ — if it does, both answer."
            case .dictationControlTwice:
                "If Dictation is set to Press Control Key Twice, it uses this tap too."
            case .jetBrainsShiftTwice:
                "JetBrains IDEs use a double tap of ⇧ for Search Everywhere, inside the IDE."
            case .tapNeedsAccessibility:
                "The double tap needs Accessibility — until then, open Glint from the menu bar."
            case .noWayIn:
                "Glint needs a way to open — record a shortcut, keep a double tap or show the spark."
            case .sparkIsTheOnlyWayIn:
                "With no shortcut and no double tap, the spark is the only way to open Glint."
            case .unprovenChordNoWayIn:
                "Glint hasn't received your shortcut yet — press it once, and until then keep a double tap or the spark."
            case .unprovenChordSparkIsTheOnlyWayIn:
                "Glint hasn't received your shortcut yet, so with no double tap the spark is the only sure way to open it."
            }
        }

        /// A chord Glint cleared at launch (D41): `{chord} was cleared:
        /// {why}`, and — when clearing it put a way in back, ⌃Space or the
        /// double tap (decision 255) — which.
        public static func cleared(_ chord: ChordLabel, role: GlintChord, reason: ShortcutNotice,
                                   restored: KeyboardWayIn?) -> String
        {
            let subject = switch role {
            case .invoke: chord.text
            case .capture: "\(chord.text), the screenshot shortcut,"
            }
            let why = sentence(reason)
            // "This shortcut …" continues the sentence after the colon.
            let continued = why.hasPrefix("This ") ? "this " + why.dropFirst("This ".count) : why
            let first = "\(subject) was cleared: \(continued)"
            guard let restored else { return first }
            return first + " " + wayInBack(restored)
        }

        /// What D41's clear put back, said where the cleared chord is named:
        /// the way in that works now — ⌃Space once a press of it has reached
        /// Glint, before that the double tap with ⌃Space to try, or the double
        /// tap when ⌃Space itself was cleared (decisions 255 and 280).
        public static func wayInBack(_ wayIn: KeyboardWayIn) -> String {
            switch wayIn {
            case let .chord(chord): "Press \(chord.text) to open Glint."
            case let .doubleTap(tap): "Double-tap \(tap.symbol) to open Glint."
            case let .doubleTapTryingChord(tap, chord): "Double-tap \(tap.symbol) to open Glint, or try \(chord.text)."
            }
        }

        // MARK: - Moved from `HotkeyRisk` [App], verbatim but for the advice

        /// The recorder refusing a binding: what the key does, and the way out
        /// — an alert that only says no leaves the user guessing.
        static func refusal(_ press: MissedPress) -> String {
            guard let phrase = phrase(press.effect) else { return unknownLayout }
            if case .types = press.effect {
                return "This shortcut \(phrase) when Glint misses it — add ⌘, or use a key that types nothing."
            }
            // ⌘ is no way out of a key binding: ⌘⌫ is one.
            return "This shortcut \(phrase) when Glint misses it — use a different key."
        }

        /// The binding in force, stated for a person who has just watched
        /// their selection turn into a space.
        static func risk(_ press: MissedPress) -> String {
            guard let phrase = phrase(press.effect) else { return unknownLayout }
            if press.byTheBindingItself {
                return "If Glint ever misses this shortcut, pressing it \(phrase)."
            }
            return "Missing one key \(phrase)."
        }

        /// Said when the layout would not answer: the uncertainty, not an
        /// invented character, and still the way out.
        static let unknownLayout =
            "Glint can't tell what this shortcut types on your keyboard layout — add ⌘, or use a function key like F5."

        /// What a missed press does to a selection, as the end of a sentence;
        /// nil when the layout would not say.
        static func phrase(_ effect: MissedPressEffect) -> String? {
            switch effect {
            case .unknownLayout:
                return nil
            case let .types(text):
                let name = switch text {
                case " ": "a space"
                case "\u{00A0}": "a non-breaking space"
                default: "“\(text)”"
                }
                return "types \(name) over your selection"
            case .lineBreak:
                return "types a line break over your selection"
            case .tab:
                return "types a tab over your selection"
            case .deletes:
                return "deletes your selection"
            case .changes:
                return "changes your selection"
            }
        }

        /// `Raycast`, `Raycast and Alfred`, `Raycast, Alfred and ChatGPT`.
        static func list(_ names: [String]) -> String {
            switch names.count {
            case 0: "Another app"
            case 1: names[0]
            default: names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "")
            }
        }
    }
}
