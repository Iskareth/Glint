//  TurnInputs.swift — everything one first turn is built from (M5).
//
//  `Coordinator` [App] gathers these from the session and from each lane's
//  holder — the screenshot, the conversation being continued, the skills,
//  the memories (M9) — and hands them to
//  `PromptBuilder`, which is the only thing that turns them into text an
//  engine sees (`request`) and into the disclosure the user sees
//  (`manifest`). Building both from one value is what keeps "What's sent"
//  true to what is sent.

import Foundation

/// The inputs of one first turn. A follow-up carries only the user's words
/// and any new screenshot (`PromptBuilder.followUp`).
public struct TurnInputs: Sendable, Equatable {
    public var mode: Mode
    /// What was selected. Its text is `""` in Compose and Ask.
    public var selection: Selection
    /// The app and window title, always (DESIGN decision 46) — and nothing
    /// else of the document: no text around the selection is read or sent
    /// (M10a, D1; THREAT-MODEL T12).
    public var context: PromptBuilder.Context
    /// A chip's expanded template; `nil` for a typed prompt.
    public var instruction: ActionInstruction?
    /// What the user typed. `""` when a chip ran on an empty field, and for a
    /// screenshot sent on its own (DESIGN decision L22).
    public var typedPrompt: String
    /// Unsent screenshots only: an image already sent stays in the
    /// conversation and is never sent again. At most one in v1.
    public var images: [ImageAttachment]
    /// The earlier turns of a recalled or pinned conversation being
    /// continued, already fitted to `ReplayBudget`.
    public var earlier: EarlierTurns?
    /// The skills switched on, in the user's order, snapshotted once when the
    /// turn is assembled — never re-read after an `await`, so a skill changed
    /// mid-turn applies from the next turn (DESIGN decision L7). Until lane S
    /// of M9 builds several, this is the one active voice or none.
    public var skills: [Skill]
    /// The remembered notes this first turn carries, in the order shown
    /// (M9, PLAN §3.10). Picked once, for a first turn, from what the user
    /// sees; a follow-up carries none. `[]` until lane M fills it.
    public var memories: [MemoryRef]
    /// The source app's own hints (Slack formatting, an email's register).
    public var appHints: String?

    public init(
        mode: Mode,
        selection: Selection,
        context: PromptBuilder.Context,
        instruction: ActionInstruction? = nil,
        typedPrompt: String = "",
        images: [ImageAttachment] = [],
        earlier: EarlierTurns? = nil,
        skills: [Skill] = [],
        memories: [MemoryRef] = [],
        appHints: String? = nil
    ) {
        self.mode = mode
        self.selection = selection
        self.context = context
        self.instruction = instruction
        self.typedPrompt = typedPrompt
        self.images = images
        self.earlier = earlier
        self.skills = skills
        self.memories = memories
        self.appHints = appHints
    }
}

/// A chip's instruction, expanded from its `actions.json` template.
///
/// The initialiser is internal: only GlintCore code — lane A1's
/// `ActionTemplate.expand` — makes one, and that expansion takes no selection,
/// context or title text, so an instruction can never carry text from the
/// screen. Placeholders become fixed references to the frames that do
/// ("the selected text (in the <selection> block)").
public struct ActionInstruction: Sendable, Equatable {
    /// The chip's title: the sent-prompt row, the manifest, and `<asked>`
    /// when the turn is replayed.
    public let title: String
    /// The expanded template. Never holds selection, surrounding or title
    /// text.
    public let text: String

    init(title: String, text: String) {
        self.title = title
        self.text = text
    }
}
