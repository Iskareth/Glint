//  SendSummary.swift — what a turn sends, as the popover says it (M10a; PLAN
//  §3.1 principle 5; THREAT-MODEL A2, T12, T18, T33, §7).
//
//  From M10a the popover opens as a bare field, with **no tag in it** (the
//  owner, 2026-11-23, after the glass probe: D2 reversed). Principle 5 — the
//  popover always shows what will be sent — is kept by four things this one
//  value feeds:
//
//    · the **first line of the model & effort list**, `142 words from Mail —
//      'Re: Q3 budget'` (characters where a word count says nothing, ` ·
//      truncated` past the 20,000-character cap), and `From Mail — 'Re: Q3
//      budget'` with nothing selected — the app's name and the window title
//      go with every first turn, so they are said with every first turn;
//    · the **memory icon** at the field's right end, there while a note goes
//      along, whose list names each note (T33's guard);
//    · a sent screenshot, small in its **exchange's own line** (T18);
//    · `2 earlier left out`, a quiet line atop a **continued conversation**.
//
//  It is a projection of `SendManifest` and nothing else, which
//  `PromptBuilder` makes from the same `TurnInputs` as the request — so the
//  popover cannot say something the envelope does not do. `SendSummaryTests`
//  checks it against the two oracles What's sent is checked by
//  (`ManifestTests.manifestMatchesEnvelopeAndInputs`): the inputs, and the
//  text the request carries. Counts and names only, never a word of the
//  selection, a note or an answer. The words are GlintUI's (`Copy
//  .ModelEffort.firstLine`, `Copy.MemoryIcon`); GlintUI draws them through
//  `SendDisclosure`.

import Foundation

public struct SendSummary: Sendable, Equatable {
    /// Where the question comes from — the app and the window, which every
    /// first turn's `<context>` names — and how much of the selection goes:
    /// `characters == 0` with nothing selected (Ask, Compose at a caret).
    public struct Source: Sendable, Equatable {
        public var words: Int
        public var characters: Int
        /// The reader cut it at its cap, or the envelope did.
        public var truncated: Bool
        public var appName: String
        /// The window's title, as the `<context>` element carries it; nil
        /// with none.
        public var windowTitle: String?

        public init(words: Int, characters: Int, truncated: Bool, appName: String, windowTitle: String?) {
            self.words = words
            self.characters = characters
            self.truncated = truncated
            self.appName = appName
            self.windowTitle = windowTitle
        }

        /// Something is selected, and goes in `<selection>`.
        public var hasSelection: Bool { characters > 0 }
    }

    /// A continued conversation's earlier turns.
    public struct Continues: Sendable, Equatable {
        public var title: String
        public var included: Int
        public var omitted: Int
        public var shortened: Bool

        public init(title: String, included: Int, omitted: Int, shortened: Bool) {
            self.title = title
            self.included = included
            self.omitted = omitted
            self.shortened = shortened
        }
    }

    /// Every first turn's — its `<context>` names the app, and the title
    /// when there is one, whatever is selected (THREAT-MODEL A2). `nil` on a
    /// follow-up, which sends neither.
    public var source: Source?
    /// The memories the turn carries, by `glint-id`, in the order sent;
    /// `[]` for none — and then no memory icon.
    public var memoryIDs: [String]
    /// The screenshots the turn carries, in the order sent.
    public var screenshots: [SendManifest.ImageSummary]
    /// `nil` unless the turn replays a conversation's earlier turns.
    public var continues: Continues?
    /// A follow-up into the conversation the engine holds: only the words and
    /// any screenshot go (`SendManifest.isFollowUp`).
    public var isFollowUp: Bool

    public init(source: Source?, memoryIDs: [String], screenshots: [SendManifest.ImageSummary],
                continues: Continues?, isFollowUp: Bool)
    {
        self.source = source
        self.memoryIDs = memoryIDs
        self.screenshots = screenshots
        self.continues = continues
        self.isFollowUp = isFollowUp
    }

    /// What `manifest` — the turn a press would send, as
    /// `PromptBuilder.manifest` described it — sends.
    public static func of(_ manifest: SendManifest) -> SendSummary {
        // A first turn always names the app (and the title, when there is
        // one) in `<context>`, so its source is said even with nothing
        // selected — the review's finding: the request carried them while
        // the popover showed nothing for them.
        let source: Source? = manifest.isFollowUp ? nil
            : Source(words: manifest.selectionWords, characters: manifest.selectionCharacters,
                     truncated: manifest.selectionWasTruncated, appName: manifest.appName,
                     windowTitle: manifest.windowTitle)
        let continues = manifest.earlier.map {
            Continues(title: $0.title, included: $0.included, omitted: $0.omitted, shortened: $0.shortened != nil)
        }
        return SendSummary(source: source, memoryIDs: manifest.memoryIDs, screenshots: manifest.images,
                           continues: continues, isFollowUp: manifest.isFollowUp)
    }

    /// Nothing to say: a follow-up of words alone. A first turn always has
    /// its source.
    public var isEmpty: Bool {
        source == nil && memoryIDs.isEmpty && screenshots.isEmpty && continues == nil
    }
}
