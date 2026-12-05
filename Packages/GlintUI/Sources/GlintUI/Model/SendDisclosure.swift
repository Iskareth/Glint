//  SendDisclosure.swift — what a turn sends, as the popover draws it (M10a;
//  PLAN §3.1 principle 5; THREAT-MODEL A2, T12, T18, T33, §7).
//
//  **No tag in the field** (the owner, 2026-11-23, after the glass probe: D2
//  reversed — the source pill read oddly and could grow long). What a press
//  would send is said in four places, every one drawn from this value:
//
//    · **the model & effort list's first line** (`firstLine`), behind the
//      sliders icon: `142 words from Mail — 'Re: Q3 budget'`, ` · truncated`
//      past the cap, `From Mail — 'Re: Q3 budget'` with nothing selected —
//      above the model, the effort and `What's sent ⌘I`;
//    · **the memory icon** at the field's right end (`memoryNotes`), there
//      while a note goes along, typing or not; its list names each note, and
//      ⌫ on a row drops that note whatever the field holds (T33);
//    · a screenshot, small in its **exchange's own line** once sent
//      (`Exchange.screenshots`; while unsent it is the preview above the
//      field, T18);
//    · `2 earlier left out`, a quiet line atop a **continued conversation**
//      (`earlierLeftOut`; `Exchange.earlier` once sent).
//
//  It is made from `SendSummary` [Core] — a projection of the manifest
//  `PromptBuilder` makes from the same inputs as the request — and from the
//  memory control's titles, matched by the id the manifest names each note
//  by. So what is drawn at ⏎ is the request's (`SendDisclosureTests`, and
//  `SendSummaryTests` [Core] against the request's own text). Counts and
//  names only, never a word of the selection, a note or an answer.

import Foundation
import GlintCore

public struct SendDisclosure: Sendable, Equatable {
    /// The model & effort list's first line; for a follow-up, that only the
    /// reply goes (and any screenshot).
    public let firstLine: String
    /// The first line as VoiceOver reads it, the window title said whole.
    public let firstLineLabel: String
    /// The notes the turn sends, in the order sent, each named — by the
    /// memory control's title, or `Copy.MemoryIcon.unnamedNote` for one it
    /// does not show, so the list counts every note that goes. Empty: no
    /// memory icon.
    public let memoryNotes: [MemoryControlState.Note]
    /// The screenshots the turn sends, in the order sent.
    public let screenshots: [SendManifest.ImageSummary]
    /// `2 earlier left out`, atop a continued conversation; nil when nothing
    /// of it was left out or shortened, or none is continued.
    public let earlierLeftOut: String?

    public init(firstLine: String, firstLineLabel: String, memoryNotes: [MemoryControlState.Note],
                screenshots: [SendManifest.ImageSummary], earlierLeftOut: String?)
    {
        self.firstLine = firstLine
        self.firstLineLabel = firstLineLabel
        self.memoryNotes = memoryNotes
        self.screenshots = screenshots
        self.earlierLeftOut = earlierLeftOut
    }

    /// The memory icon is drawn: a note goes along.
    public var showsMemoryIcon: Bool { !memoryNotes.isEmpty }

    /// What `summary` says, with the notes named from `shown` — the memory
    /// control's notes (`MemoryControlState.notes`).
    public static func of(_ summary: SendSummary, memoryNotes shown: [MemoryControlState.Note] = []) -> SendDisclosure {
        let notes = summary.memoryIDs.map { id in
            MemoryControlState.Note(id: id, title: shown.first { $0.id == id }?.title ?? Copy.MemoryIcon.unnamedNote)
        }
        let firstLine: String
        let label: String
        if let source = summary.source {
            firstLine = Copy.ModelEffort.firstLine(source)
            label = Copy.ModelEffort.firstLineLabel(source)
        } else {
            firstLine = Copy.ModelEffort.followUpFirstLine(screenshots: summary.screenshots.count)
            label = firstLine
        }
        return SendDisclosure(firstLine: firstLine, firstLineLabel: label, memoryNotes: notes,
                              screenshots: summary.screenshots,
                              earlierLeftOut: summary.continues.flatMap(Copy.PastConversations.earlierLeftOut))
    }
}
