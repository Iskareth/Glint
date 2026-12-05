//  KnownShortcuts.swift — chords other apps are known to use by default
//  (M6a, D38 rule 6; PLAN §10).
//
//  **Curated, not detected.** macOS offers no public way to ask which chords
//  another app has registered, and reading another app's preferences is
//  exactly what Glint does not do (THREAT-MODEL §7). So this is a short table
//  of defaults PLAN §10 surveyed, each row citing it; whether an app is
//  installed is the only thing looked up at run time — by bundle id, through
//  Launch Services, in App (`NSWorkspace.urlForApplication`) — and it only
//  orders the names. A match is a warning, never a refusal: the user may have
//  moved the other app's shortcut, which nothing here can see.

import AppKit
import Carbon.HIToolbox

public enum KnownShortcuts {
    public struct Entry: Sendable {
        public let app: String
        public let bundleID: String
        public let carbonKeyCode: Int
        public let modifiers: NSEvent.ModifierFlags
        /// Where the row comes from.
        public let source: String
    }

    public static let table: [Entry] = [
        // PLAN §10: ⌥Space is the default launcher shortcut of Raycast,
        // Alfred and the ChatGPT app — why ⌥Space was rejected as Glint's.
        Entry(app: "Raycast", bundleID: "com.raycast.macos", carbonKeyCode: kVK_Space, modifiers: [.option],
              source: "PLAN §10"),
        Entry(app: "Alfred", bundleID: "com.runningwithcrayons.Alfred", carbonKeyCode: kVK_Space,
              modifiers: [.option], source: "PLAN §10"),
        Entry(app: "ChatGPT", bundleID: "com.openai.chat", carbonKeyCode: kVK_Space, modifiers: [.option],
              source: "PLAN §10"),
    ]

    /// Every bundle id the table names: what App looks up to fill
    /// `installed`.
    public static var bundleIDs: Set<String> { Set(table.map(\.bundleID)) }

    /// The apps known to use `chord`: those in `installed` first, then the
    /// rest, each group in the table's order.
    public static func apps(using chord: ChordInput, installed: Set<String>) -> [String] {
        let matches = table.filter {
            chord.isSameChord(as: ChordInput(carbonKeyCode: $0.carbonKeyCode, modifiers: $0.modifiers))
        }
        let present = matches.filter { installed.contains($0.bundleID) }
        let absent = matches.filter { !installed.contains($0.bundleID) }
        return (present + absent).map(\.app)
    }
}
