//  SendManifest.swift — what a turn sends, as counts and names, never as
//  content (THREAT-MODEL T12, DESIGN decision L18).
//
//  "What's sent" in the popover (lane A2) and the Inspector render this. It
//  is made only by `PromptBuilder.manifest`, from the same `TurnInputs` and
//  the same cuts as the request itself, so the disclosure cannot drift from
//  the envelope: `ManifestTests` checks it against both the inputs and the
//  text the request actually carries.
//
//  It holds no selected text, no prompt, no answer and no image — only how
//  much of each, and where it goes. From M10a (D1) no text around the
//  selection is sent, so there is nothing of it to count.

import Foundation

public struct SendManifest: Sendable, Equatable {
    /// One attached screenshot.
    public struct ImageSummary: Sendable, Equatable {
        public var pixelWidth: Int
        public var pixelHeight: Int
        /// The app the screenshot shows, which need not be the one Glint was
        /// invoked in.
        public var appName: String
        public var windowTitle: String?

        public init(pixelWidth: Int, pixelHeight: Int, appName: String, windowTitle: String?) {
            self.pixelWidth = pixelWidth
            self.pixelHeight = pixelHeight
            self.appName = appName
            self.windowTitle = windowTitle
        }
    }

    /// The earlier turns of a continued conversation.
    public struct EarlierSummary: Sendable, Equatable {
        public var title: String
        public var included: Int
        public var omitted: Int
        public var characters: Int
        public var shortened: EarlierTurns.Shortening?

        public init(title: String, included: Int, omitted: Int, characters: Int,
                    shortened: EarlierTurns.Shortening?)
        {
            self.title = title
            self.included = included
            self.omitted = omitted
            self.characters = characters
            self.shortened = shortened
        }
    }

    /// Where the text goes: the route's engine and model
    /// (`Request.engineDefaultModel` for the engine's own choice).
    public var engine: EngineID
    public var model: String
    public var mode: Mode
    public var appName: String
    public var windowTitle: String?
    /// 0 when nothing selected is sent.
    public var selectionCharacters: Int
    public var selectionWords: Int
    /// The reader cut the selection at its cap, or the envelope did.
    public var selectionWasTruncated: Bool
    /// The skills the system prompt carries, by name, in the order sent —
    /// never their bodies or descriptions. `[]` for none.
    public var skillNames: [String]
    /// The memories the user message carries, by `glint-id` only — never a
    /// title, which is content and would outlive the note's Forget (M9). `[]`
    /// for none, and always for a follow-up.
    public var memoryIDs: [String]
    public var actionTitle: String?
    public var hasTypedPrompt: Bool
    public var images: [ImageSummary]
    public var earlier: EarlierSummary?
    /// A follow-up into the conversation the route's engine holds
    /// (`PromptBuilder.manifest(followUp:…)`): it sends only the typed words
    /// and any screenshot. Nothing of the selection, the
    /// skills, a memory, an action or earlier turns goes with it — those
    /// fields are empty — because the conversation has them already. `mode` and
    /// `appName` are the session's, and nothing of them is sent either.
    public var isFollowUp: Bool

    public init(
        engine: EngineID,
        model: String,
        mode: Mode,
        appName: String,
        windowTitle: String?,
        selectionCharacters: Int,
        selectionWords: Int,
        selectionWasTruncated: Bool,
        skillNames: [String],
        memoryIDs: [String],
        actionTitle: String?,
        hasTypedPrompt: Bool,
        images: [ImageSummary],
        earlier: EarlierSummary?,
        isFollowUp: Bool = false
    ) {
        self.isFollowUp = isFollowUp
        self.engine = engine
        self.model = model
        self.mode = mode
        self.appName = appName
        self.windowTitle = windowTitle
        self.selectionCharacters = selectionCharacters
        self.selectionWords = selectionWords
        self.selectionWasTruncated = selectionWasTruncated
        self.skillNames = skillNames
        self.memoryIDs = memoryIDs
        self.actionTitle = actionTitle
        self.hasTypedPrompt = hasTypedPrompt
        self.images = images
        self.earlier = earlier
    }

    /// Words, counted the way the context line counts them (DESIGN decision
    /// 48): `enumerateSubstrings(options: .byWords)`, never a whitespace
    /// split, so the two never disagree about the same selection.
    public static func words(in text: String) -> Int {
        var words = 0
        text.enumerateSubstrings(in: text.startIndex ..< text.endIndex, options: [.byWords, .localized]) { _, _, _, _ in
            words += 1
        }
        return words
    }
}
