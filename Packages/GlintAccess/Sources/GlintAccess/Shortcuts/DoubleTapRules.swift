//  DoubleTapRules.swift — what to say about a double-tap choice (M6a, D16;
//  PLAN §10).
//
//  Notes only, never a refusal: a modifier pressed on its own cannot type, so
//  a double tap that collides with something else costs a second thing
//  answering, never a character over the user's selection. The choices are
//  ⇧, ⌃, ⌥ and ⌘ — never Fn, which every arrow and function key sets
//  (`DoubleTapModifier`) — or off, the default since ⌃Space became the way
//  in (DESIGN decision 251).
//
//  Each note is from PLAN §10's survey, curated rather than detected: no
//  public API says whether Dictation, Siri or an IDE is set to a double tap.
//  The one thing looked up is whether the apps that use one are installed (by
//  bundle id, in App): the Claude app, whose quick entry the user may not know
//  they have set up, and a JetBrains IDE, because ⇧ was everyone's default and
//  most people have no such IDE to be told about.

import GlintCore

public enum DoubleTapRules {
    /// The Claude desktop app, whose quick entry defaults to a double tap of
    /// ⌥ (PLAN §10, owner 2026-10-04).
    public static let claudeAppBundleID = "com.anthropic.claudefordesktop"

    /// The IDEs whose Search Everywhere is a double tap of ⇧, inside the IDE.
    /// Android Studio is built on the same platform and does the same. Each id
    /// read from its Homebrew cask's definition, 2026-11-05 (quit or zap).
    public static let jetBrainsBundleIDs: Set<String> = [
        "com.jetbrains.intellij", "com.jetbrains.intellij.ce",
        "com.jetbrains.pycharm", "com.jetbrains.pycharm.ce",
        "com.jetbrains.WebStorm", "com.jetbrains.PhpStorm", "com.jetbrains.CLion", "com.jetbrains.goland",
        "com.jetbrains.rubymine", "com.jetbrains.rider", "com.jetbrains.datagrip", "com.jetbrains.dataspell",
        "com.jetbrains.rustrover", "com.google.android.studio",
    ]

    /// What to tell the user about `modifier` (nil is off).
    public static func notes(for modifier: DoubleTapModifier?, installedApps: Set<String>,
                             trusted: Bool) -> [ShortcutNotice]
    {
        guard let modifier else { return [] }
        var notes: [ShortcutNotice] = switch modifier {
        case .option: installedApps.contains(claudeAppBundleID) ? [.claudeQuickEntry] : []
        case .command: [.typeToSiri]
        case .control: [.dictationControlTwice]
        case .shift: installedApps.isDisjoint(with: jetBrainsBundleIDs) ? [] : [.jetBrainsShiftTwice]
        }
        // A global monitor fires only for a trusted process (ModifierTap.swift).
        if !trusted { notes.append(.tapNeedsAccessibility) }
        return notes
    }
}
