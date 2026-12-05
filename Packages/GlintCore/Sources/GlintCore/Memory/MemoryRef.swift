//  MemoryRef.swift — one remembered note, as a first turn carries it (M9,
//  PLAN §3.10).
//
//  A memory is a Markdown note Glint wrote into the folder the user chose,
//  when they asked (⌘S on an answer, then ⏎ on the card). What a turn
//  carries is this value: the note's `glint-id`, its title for the in-panel
//  list, and the text that goes inside the user message's `<memory>` frame
//  — data, never instructions, and never in the system prompt.
//
//  **Named by its id, never its title.** A manifest (`SendManifest
//  .memoryIDs`) and a pinned conversation (`ConversationTurn.memoryIDs`) name
//  a memory only by its `glint-id`: a title is content, written by the user
//  or the model, and one kept in a pinned file would outlive the note's
//  Forget.
//
//  The initialiser is internal, as `Voice`'s is: only GlintCore code —
//  retrieval (`MemoryPick.ref`), which holds a note to the ledger, the caps
//  and the folder's rules — makes one, so App and the UI can pass a memory
//  along and never invent one.

import Foundation

public struct MemoryRef: Sendable, Equatable, Identifiable {
    /// The note's `glint-id` property: a UUID string, the only way a
    /// manifest or a pinned file names it.
    public let id: String
    /// What the in-panel list shows. Content: never in a manifest, a pinned
    /// file or a log line in the clear.
    public let title: String
    /// What is sent, inside the `<memory>` frame: the note's words, at most
    /// `MemoryBudget.perNote` of them.
    public let text: String
    /// The note was longer than `text`: the frame says so.
    public let shortened: Bool
    /// When the note was saved, as its `created` property says; the frame
    /// gives the day.
    public let saved: Date?

    init(id: String, title: String, text: String, shortened: Bool = false, saved: Date? = nil) {
        self.id = id
        self.title = title
        self.text = text
        self.shortened = shortened
        self.saved = saved
    }
}
