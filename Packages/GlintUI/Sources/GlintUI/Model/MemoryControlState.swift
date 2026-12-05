//  MemoryControlState.swift — the context line's `Memory · n` control (M9;
//  the seam's placeholder, lane M's from here on).
//
//  One control, at most 120 pt like every context-line control (DESIGN
//  decision 47), that opens the in-panel memories list
//  (`PanelList.Kind.memories`) — never an `NSMenu` (DESIGN §3). It says how
//  many memories the next first turn sends; the list names them. The seam
//  sets none, so `SessionModel.memoryControl` stays nil, the control is in
//  no Tab order and `ContextLineView` draws nothing for it.

import Foundation

public struct MemoryControlState: Sendable, Equatable {
    /// One note shown: its `glint-id` — what `SendManifest.memoryIDs`
    /// [Core] names it by — and its title, which the memory icon's list names
    /// it by (M10a; `SendDisclosure.memoryNotes`). Titles go to the screen
    /// and VoiceOver only; the manifest never holds one (T12).
    public struct Note: Sendable, Equatable {
        public var id: String
        public var title: String

        public init(id: String, title: String) {
            self.id = id
            self.title = title
        }
    }

    /// How many memories the next first turn sends.
    public var count: Int
    /// The notes shown, in order; empty where only a count was given.
    public var notes: [Note]

    public init(count: Int) {
        self.count = count
        notes = []
    }

    /// The notes shown, named (M10a's memory icon).
    public init(notes: [Note]) {
        count = notes.count
        self.notes = notes
    }

    /// The title of the note `id`, when it is shown.
    public func title(of id: String) -> String? {
        notes.first { $0.id == id }?.title
    }
}
