//  DoubleTapModifier.swift — which modifier the double tap watches (PLAN §10,
//  D16).
//
//  ⇧ was the default (owner, 2026-11-05; DESIGN decision 246), and is first
//  here so Settings' picker leads with it: ⌃⌃ also started Apple Dictation on
//  his Mac, ⌥⌥ is the Claude app's quick entry, ⌘⌘ is Type to Siri and Fn Fn
//  the Character Viewer. Since 2026-11-12 the tap is off by default and ⌃Space
//  is the way in (decision 251); ⇧ is what comes back when a launch clear
//  takes ⌃Space itself, and what a damaged stored value reads as. **There is no `fn` case**, deliberately:
//  `ModifierTapDetector` ignores the `function` flag entirely, because every
//  arrow and function key on a laptop keyboard sets it. "Off" is not a case
//  either — it is the absence of a modifier (`DoubleTapModifier?`, nil), so no
//  switch can forget to handle it.
//
//  The `NSEvent.ModifierFlags` each one watches is GlintAccess's
//  (`DoubleTapModifier+Flags.swift`): this module imports no AppKit.

public enum DoubleTapModifier: String, CaseIterable, Sendable {
    case shift, control, option, command

    /// The key's symbol, for sentences and keycaps: `Double-tap ⇧ to open
    /// Glint.`
    public var symbol: String {
        switch self {
        case .shift: "⇧"
        case .control: "⌃"
        case .option: "⌥"
        case .command: "⌘"
        }
    }
}
