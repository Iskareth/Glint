//  ShortcutRisk.swift — what a global shortcut does to the user's document
//  when Glint does not consume it (PLAN §3.2, §4.6 step 1).
//
//  A registered Carbon hot key consumes its press. One that is not
//  registered — paused while a menu tracks, refused, or a finger one modifier
//  short of it — reaches the frontmost app as an ordinary key press, with a
//  selection in it. M1's tester watched ⌥⇧Space's slip type a non-breaking
//  space over a Notes selection. So a binding is scored before it can exist:
//  the invoke shortcut's recorder (M6a) and the optional capture shortcut
//  (lane D) refuse one that is destructive.
//
//  M4's scorer, in `App/Hotkey.swift`, knew one way a key press destroys a
//  selection — typing a character over it — and held that ⌘ and ⌃ suppress
//  insertion and that a control character inserts nothing. Both are false:
//  the system's standard key bindings turn ⌃K into `deleteToEndOfParagraph:`,
//  ⌃D, ⌃H, ⌃O and ⌃T into deletions, a line break and a transposition, ⌘⌫
//  into `deleteToBeginningOfLine:`, and ⏎ itself into `insertNewline:` —
//  each of which replaces a selection as surely as a letter does (measured
//  from this Mac's `StandardKeyBinding.dict`, 2026-10-07). This scorer reads
//  that table first, whatever the modifiers, and only then asks the layout
//  what the key types.
//
//  A pure value, with no `KeyboardShortcuts` in it (ARCHITECTURE §2.1 rule
//  3): the layout is a closure the caller passes — the App's `UCKeyTranslate`
//  against the current input source, a fixed table in the tests.

import AppKit
import Carbon.HIToolbox

/// What the keyboard layout says a key types with some modifiers.
public enum KeyTranslation: Sendable, Equatable {
    /// The layout answered. The string may legitimately be empty.
    case text(String)
    /// The layout could not be consulted at all.
    case unavailable
}

/// What a key press does to whatever is focused, if it reaches the app.
public enum KeyEffect: Sendable, Equatable {
    /// Nothing to a selection: a key equivalent, navigation, or a key the
    /// layout maps to no text.
    case inert
    /// Inserts this string over the selection.
    case types(String)
    /// The system's key bindings run this text-editing command, which
    /// inserts or deletes over the selection.
    case edits(selector: String)
    /// The layout could not be consulted, so nothing is known — which counts
    /// as destructive: a scorer that fails open accepts ⌥A, which types "å"
    /// over the selection on every press Glint misses.
    case unknown

    public var isDestructive: Bool {
        switch self {
        case .inert: false
        case .types, .edits, .unknown: true
        }
    }
}

/// One way a key combination reaches the app, and what it does there.
public struct ShortcutSlip: Sendable, Equatable {
    public let modifiers: NSEvent.ModifierFlags
    public let effect: KeyEffect

    public init(modifiers: NSEvent.ModifierFlags, effect: KeyEffect) {
        self.modifiers = modifiers
        self.effect = effect
    }
}

/// What a binding does to the user's document when Glint does not consume
/// it: pressed while the registration is not in place, or pressed one
/// modifier short.
public struct ShortcutRisk: Sendable, Equatable {
    /// The binding itself, pressed while Glint does not hold it.
    public let fallThrough: ShortcutSlip
    /// One-modifier slips that are destructive, in the order the modifiers
    /// are tried (⌥, ⇧, ⌃, fn).
    public let slips: [ShortcutSlip]

    public init(fallThrough: ShortcutSlip, slips: [ShortcutSlip]) {
        self.fallThrough = fallThrough
        self.slips = slips
    }

    public var isDestructive: Bool { fallThrough.effect.isDestructive || !slips.isEmpty }

    /// The example to put in a sentence: the binding's own effect when it is
    /// destructive, otherwise the first destructive slip.
    public var example: ShortcutSlip? {
        if fallThrough.effect.isDestructive { return fallThrough }
        return slips.first
    }

    /// The score of no binding at all.
    public static let none = ShortcutRisk(fallThrough: ShortcutSlip(modifiers: [], effect: .inert), slips: [])

    /// The modifiers a finger realistically misses, one at a time. ⌘ is left
    /// out on purpose: it anchors nearly every macOS shortcut, and counting it
    /// as slippable would condemn ⌘⇧G along with most of the vocabulary the
    /// user already knows.
    static let slippable: [NSEvent.ModifierFlags] = [.option, .shift, .control, .function]

    /// Scores a binding — the key code `KeyboardShortcuts` records and its
    /// modifiers — against the system's key bindings and `translate`, the
    /// layout in use.
    public static func score(
        carbonKeyCode: Int,
        modifiers: NSEvent.ModifierFlags,
        translate: (Int, NSEvent.ModifierFlags) -> KeyTranslation
    ) -> ShortcutRisk {
        let own = effect(carbonKeyCode: carbonKeyCode, modifiers: modifiers, translate: translate)
        let slips = slippable.filter { modifiers.contains($0) }.compactMap { dropped -> ShortcutSlip? in
            let remaining = modifiers.subtracting(dropped)
            let effect = effect(carbonKeyCode: carbonKeyCode, modifiers: remaining, translate: translate)
            guard effect.isDestructive else { return nil }
            return ShortcutSlip(modifiers: remaining, effect: effect)
        }
        return ShortcutRisk(fallThrough: ShortcutSlip(modifiers: modifiers, effect: own), slips: slips)
    }

    /// What one key press does to a selection.
    ///
    /// Destructive when (a) the system's standard key bindings map it to a
    /// text-editing command, **whatever its modifiers**; or (b) with neither
    /// ⌘ nor ⌃ held, the layout translates it to a printable character. A
    /// layout that cannot be read is `.unknown`, unless no binding with these
    /// modifiers could edit text whatever the key — so ⌘ combinations stay
    /// recordable without a layout, as they always have — or the key is one
    /// whose character no layout changes (⎋, the arrows, F1–F20), which
    /// types nothing anywhere.
    public static func effect(
        carbonKeyCode: Int,
        modifiers: NSEvent.ModifierFlags,
        translate: (Int, NSEvent.ModifierFlags) -> KeyTranslation
    ) -> KeyEffect {
        let held = modifiers.intersection(StandardKeyBindings.modifiers)

        // (a) The key bindings, first and whatever the modifiers.
        switch StandardKeyBindings.lookup(carbonKeyCode: carbonKeyCode, modifiers: held, translate: translate) {
        case let .found(selectors):
            if let editing = selectors.first(where: StandardKeyBindings.isTextEditing) {
                return .edits(selector: editing)
            }
        case .notFound:
            break
        case .layoutUnavailable:
            if StandardKeyBindings.editsOnSomePrintableKey(held) { return .unknown }
        }

        // A key whose character does not depend on the layout — ⎋, an arrow,
        // F5 — types nothing on any layout: what it does is the binding
        // above, so it is known even when the layout is not.
        if StandardKeyBindings.fixedKeys[carbonKeyCode] != nil { return .inert }

        // (b) ⌘ and ⌃ make a key equivalent or a command, never text.
        guard held.isDisjoint(with: [.command, .control]) else { return .inert }
        guard case let .text(text) = translate(carbonKeyCode, held) else { return .unknown }
        guard !text.isEmpty else { return .inert }
        for scalar in text.unicodeScalars {
            if CharacterSet.controlCharacters.contains(scalar) { return .inert }
            if StandardKeyBindings.functionKeys.contains(scalar.value) { return .inert }
        }
        return .types(text)
    }
}

// MARK: - The system's standard key bindings

/// `/System/Library/Frameworks/AppKit.framework/Resources/StandardKeyBinding.dict`,
/// as a literal.
///
/// **Provenance.** Derived once, 2026-10-07, on this Mac (macOS 15.7.7,
/// 24G720; the file's SHA-256 is `500c1d3a…ad0390`) with
/// `plutil -convert json -o - <that path>`, read-only, to stdout. Of its 233
/// entries the 128 that map to `noop:` are left out: a key bound to nothing
/// edits nothing. Keys are written as the file writes them — modifier
/// prefixes (`^` ⌃, `~` ⌥, `$` ⇧, `@` ⌘) and then the key's character, with
/// AppKit's private-use characters for the function keys (U+F700 ↑ …).
///
/// `~/Library/KeyBindings/DefaultKeyBinding.dict` is **not** read: a user's
/// own bindings would need a file read at every score, and no such file
/// exists on this Mac. A binding a user has added there can make a
/// combination this table calls inert destructive — a limit, recorded here.
enum StandardKeyBindings {
    static let modifiers: NSEvent.ModifierFlags = [.control, .option, .shift, .command]

    /// AppKit's function-key characters (`NSUpArrowFunctionKey` …): never
    /// text.
    static let functionKeys: ClosedRange<UInt32> = 0xE000 ... 0xF8FF

    static let table: [String: [String]] = [
        "\u{3}": ["insertNewline:"],
        "\u{8}": ["deleteBackward:"],
        "\u{9}": ["insertTab:"],
        "\u{A}": ["insertNewline:"],
        "\u{D}": ["insertNewline:"],
        "\u{19}": ["insertBacktab:"],
        "\u{1B}": ["cancelOperation:"],
        "$\u{F700}": ["moveUpAndModifySelection:"],
        "$\u{F701}": ["moveDownAndModifySelection:"],
        "$\u{F702}": ["moveLeftAndModifySelection:"],
        "$\u{F703}": ["moveRightAndModifySelection:"],
        "$\u{F729}": ["moveToBeginningOfDocumentAndModifySelection:"],
        "$\u{F72B}": ["moveToEndOfDocumentAndModifySelection:"],
        "$\u{F72C}": ["pageUpAndModifySelection:"],
        "$\u{F72D}": ["pageDownAndModifySelection:"],
        "@ ": ["cycleToNextInputScript:"],
        "@$\u{F700}": ["moveToBeginningOfDocumentAndModifySelection:"],
        "@$\u{F701}": ["moveToEndOfDocumentAndModifySelection:"],
        "@$\u{F702}": ["moveToLeftEndOfLineAndModifySelection:"],
        "@$\u{F703}": ["moveToRightEndOfLineAndModifySelection:"],
        "@.": ["cancelOperation:"],
        "@^ ": ["togglePlatformInputSystem:"],
        "@^\u{F701}": ["makeBaseWritingDirectionNatural:"],
        "@^\u{F702}": ["makeBaseWritingDirectionRightToLeft:"],
        "@^\u{F703}": ["makeBaseWritingDirectionLeftToRight:"],
        "@~ ": ["cycleToNextInputKeyboardLayout:"],
        "@~^\u{F701}": ["makeTextWritingDirectionNatural:"],
        "@~^\u{F702}": ["makeTextWritingDirectionRightToLeft:"],
        "@~^\u{F703}": ["makeTextWritingDirectionLeftToRight:"],
        "@\u{7F}": ["deleteToBeginningOfLine:"],
        "@\u{F700}": ["moveToBeginningOfDocument:"],
        "@\u{F701}": ["moveToEndOfDocument:"],
        "@\u{F702}": ["moveToLeftEndOfLine:"],
        "@\u{F703}": ["moveToRightEndOfLine:"],
        "^\u{3}": ["insertLineBreak:"],
        "^\u{9}": ["selectNextKeyView:"],
        "^\u{A}": ["insertLineBreak:"],
        "^\u{D}": ["insertLineBreak:"],
        "^\u{19}": ["selectPreviousKeyView:"],
        "^\"": ["insertDoubleQuoteIgnoringSubstitution:"],
        "^$\u{F702}": ["moveToLeftEndOfLineAndModifySelection:"],
        "^$\u{F703}": ["moveToRightEndOfLineAndModifySelection:"],
        "^'": ["insertSingleQuoteIgnoringSubstitution:"],
        "^/": ["insertRightToLeftSlash:"],
        "^A": ["moveToBeginningOfParagraphAndModifySelection:"],
        "^B": ["moveBackwardAndModifySelection:"],
        "^E": ["moveToEndOfParagraphAndModifySelection:"],
        "^F": ["moveForwardAndModifySelection:"],
        "^N": ["moveDownAndModifySelection:"],
        "^P": ["moveUpAndModifySelection:"],
        "^V": ["pageDownAndModifySelection:"],
        "^a": ["moveToBeginningOfParagraph:"],
        "^b": ["moveBackward:"],
        "^d": ["deleteForward:"],
        "^e": ["moveToEndOfParagraph:"],
        "^f": ["moveForward:"],
        "^h": ["deleteBackward:"],
        "^k": ["deleteToEndOfParagraph:"],
        "^l": ["centerSelectionInVisibleArea:"],
        "^n": ["moveDown:"],
        "^o": ["insertNewlineIgnoringFieldEditor:", "moveBackward:"],
        "^p": ["moveUp:"],
        "^t": ["transpose:"],
        "^v": ["pageDown:"],
        "^y": ["yank:"],
        "^\u{7F}": ["deleteBackwardByDecomposingPreviousCharacter:"],
        "^\u{F700}": ["scrollPageUp:"],
        "^\u{F701}": ["scrollPageDown:"],
        "^\u{F702}": ["moveToLeftEndOfLine:"],
        "^\u{F703}": ["moveToRightEndOfLine:"],
        "~\u{3}": ["insertNewlineIgnoringFieldEditor:"],
        "~\u{8}": ["deleteWordBackward:"],
        "~\u{9}": ["insertTabIgnoringFieldEditor:"],
        "~\u{A}": ["insertNewlineIgnoringFieldEditor:"],
        "~\u{D}": ["insertNewlineIgnoringFieldEditor:"],
        "~\u{1B}": ["complete:"],
        "~$\u{F700}": ["moveParagraphBackwardAndModifySelection:"],
        "~$\u{F701}": ["moveParagraphForwardAndModifySelection:"],
        "~$\u{F702}": ["moveWordLeftAndModifySelection:"],
        "~$\u{F703}": ["moveWordRightAndModifySelection:"],
        "~^B": ["moveWordBackwardAndModifySelection:"],
        "~^F": ["moveWordForwardAndModifySelection:"],
        "~^b": ["moveWordBackward:"],
        "~^f": ["moveWordForward:"],
        "~^\u{7F}": ["deleteWordBackward:"],
        "~\u{7F}": ["deleteWordBackward:"],
        "~\u{F700}": ["moveBackward:", "moveToBeginningOfParagraph:"],
        "~\u{F701}": ["moveForward:", "moveToEndOfParagraph:"],
        "~\u{F702}": ["moveWordLeft:"],
        "~\u{F703}": ["moveWordRight:"],
        "~\u{F728}": ["deleteWordForward:"],
        "~\u{F72C}": ["pageUp:"],
        "~\u{F72D}": ["pageDown:"],
        "\u{7F}": ["deleteBackward:"],
        "\u{F700}": ["moveUp:"],
        "\u{F701}": ["moveDown:"],
        "\u{F702}": ["moveLeft:"],
        "\u{F703}": ["moveRight:"],
        "\u{F708}": ["complete:"],
        "\u{F728}": ["deleteForward:"],
        "\u{F729}": ["scrollToBeginningOfDocument:"],
        "\u{F72B}": ["scrollToEndOfDocument:"],
        "\u{F72C}": ["scrollPageUp:"],
        "\u{F72D}": ["scrollPageDown:"],
        "\u{F739}": ["delete:"],
    ]

    /// A text-editing command: one that inserts or deletes, and so replaces a
    /// selection.
    static func isTextEditing(_ selector: String) -> Bool {
        selector.hasPrefix("insert") || selector.hasPrefix("delete") || selector.hasPrefix("transpose")
            || ["yank:", "capitalizeWord:", "lowercaseWord:", "uppercaseWord:"].contains(selector)
    }

    /// One table entry, split into its modifiers and its key.
    struct Binding: Hashable {
        let modifiers: UInt
        let key: String
    }

    /// The table keyed by modifiers and key. A prefix character counts as a
    /// modifier only while a key follows it.
    static let bindings: [Binding: [String]] = {
        var parsed: [Binding: [String]] = [:]
        for (entry, selectors) in table {
            var scalars = Substring(entry).unicodeScalars[...]
            var flags: NSEvent.ModifierFlags = []
            while scalars.count > 1, let first = scalars.first, let flag = prefixes[first] {
                flags.insert(flag)
                scalars = scalars.dropFirst()
            }
            parsed[Binding(modifiers: flags.rawValue, key: String(String.UnicodeScalarView(scalars)))] = selectors
        }
        return parsed
    }()

    static let prefixes: [Unicode.Scalar: NSEvent.ModifierFlags] = [
        "^": .control, "~": .option, "$": .shift, "@": .command,
    ]

    /// The characters AppKit reports for the keys whose meaning does not
    /// depend on the layout — what the table names them by. The layout's own
    /// translation of these is not what AppKit matches (`UCKeyTranslate`
    /// gives U+0008 for ⌫ where AppKit says U+007F, and control characters
    /// for the arrows), so they are fixed here by key code.
    static let fixedKeys: [Int: String] = {
        var keys: [Int: String] = [
            kVK_Return: "\u{D}", kVK_ANSI_KeypadEnter: "\u{3}", kVK_Tab: "\u{9}", kVK_Delete: "\u{7F}",
            kVK_ForwardDelete: "\u{F728}", kVK_Escape: "\u{1B}", kVK_ANSI_KeypadClear: "\u{F739}",
            kVK_UpArrow: "\u{F700}", kVK_DownArrow: "\u{F701}", kVK_LeftArrow: "\u{F702}",
            kVK_RightArrow: "\u{F703}", kVK_Home: "\u{F729}", kVK_End: "\u{F72B}", kVK_PageUp: "\u{F72C}",
            kVK_PageDown: "\u{F72D}", kVK_Help: "\u{F746}",
        ]
        let functionKeyCodes = [kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
                                kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19,
                                kVK_F20]
        for (offset, code) in functionKeyCodes.enumerated() {
            if let scalar = Unicode.Scalar(0xF704 + UInt32(offset)) { keys[code] = String(Character(scalar)) }
        }
        return keys
    }()

    enum Lookup: Equatable {
        case found([String])
        case notFound
        /// The key's character depends on the layout, which would not say.
        case layoutUnavailable
    }

    /// The bindings for a key press. Matched exactly first; with ⇧ held and
    /// no exact entry, then without ⇧ — on the shifted character (the table
    /// writes ⌃⇧A as `^A`) and on the base one (⇧⏎ and ⌥⇧⏎ insert a line
    /// break as ⏎ and ⌥⏎ do). Where the system would not fall back, this
    /// over-reports, which is the direction a scorer may err in.
    static func lookup(carbonKeyCode: Int, modifiers held: NSEvent.ModifierFlags,
                       translate: (Int, NSEvent.ModifierFlags) -> KeyTranslation) -> Lookup
    {
        func character(_ shifted: Bool) -> String? {
            if let fixed = fixedKeys[carbonKeyCode] { return fixed }
            guard case let .text(text) = translate(carbonKeyCode, shifted ? [.shift] : []), !text.isEmpty
            else { return nil }
            return text
        }
        guard let base = character(false) else { return .layoutUnavailable }
        var candidates = [(held, base)]
        if held.contains(.shift) {
            let unshifted = held.subtracting(.shift)
            if let shifted = character(true) { candidates.append((unshifted, shifted)) }
            candidates.append((unshifted, base))
        }
        for (flags, key) in candidates {
            if let selectors = bindings[Binding(modifiers: flags.rawValue, key: key)] { return .found(selectors) }
        }
        return .notFound
    }

    /// Whether, with these modifiers (or without ⇧, as `lookup` falls back),
    /// some key that types a character is bound to a text-editing command —
    /// ⌃ is (⌃K, ⌃D …), ⌘ and ⌥ are not. Asked only when the layout cannot
    /// say which character a key is.
    static func editsOnSomePrintableKey(_ held: NSEvent.ModifierFlags) -> Bool {
        let sets = Set([held.rawValue, held.subtracting(.shift).rawValue])
        return bindings.contains { binding, selectors in
            guard sets.contains(binding.modifiers), let scalar = binding.key.unicodeScalars.first else { return false }
            let printable = !CharacterSet.controlCharacters.contains(scalar) && !functionKeys.contains(scalar.value)
            return printable && selectors.contains(where: isTextEditing)
        }
    }
}
