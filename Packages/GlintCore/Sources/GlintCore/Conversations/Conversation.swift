//  Conversation.swift — what Glint keeps of a conversation: the turns as they
//  were sent and received (PLAN §3.10, M5 lane C).
//
//  A conversation lives in memory — the recall list, at most 20, until quit or
//  24 h of disuse — and on disk only when the user has pinned it
//  (`PinnedConversationStore`). Either way it holds **what was sent and what
//  came back**, and nothing else: the selection as the envelope sent it
//  (after its cap; a turn pinned before M10a also has the text around it,
//  which no turn sends since), what was asked, the answer, how the
//  turn ended. Continuing a conversation replays these turns through the
//  envelope's `<earlier>` frame (`toEarlierTurn`, `ReplayBudget`).
//
//  **Never kept:** the image — a screenshot is a `ScreenshotPlaceholder`, its
//  size and app, never its bytes (owner, 2026-10-07) — the pasteboard, a pid
//  or bundle id, AX ranges or bounds, the read strategy, an engine's session
//  or thread id, usage, and a turn that was refused. No file under
//  `Conversations/` names the attachment type: lane D's grep holds every file
//  that names it to writing nothing.

import Foundation

/// How a turn ended, as recall and replay need it.
public enum TurnOutcome: Sendable, Equatable {
    /// The engine finished the answer.
    case complete
    /// The user stopped it; the answer is what had arrived.
    case stopped
    /// It failed, timed out or was cut off by sleep; the answer is what had
    /// arrived. The kind is the error that ended it.
    case incomplete(EngineError.Kind)

    /// The outcome replay names (`<turn outcome="…">`).
    public var earlier: EarlierOutcome {
        switch self {
        case .complete: .complete
        case .stopped: .stopped
        case .incomplete: .incomplete
        }
    }
}

/// One turn of a conversation, as it was sent and received.
public struct ConversationTurn: Sendable, Equatable {
    public enum Kind: String, Sendable, Codable {
        /// A request over the selection (or none, in Compose and Ask).
        case first
        /// A follow-up in the engine's conversation: the selection was not
        /// sent again.
        case followUp
    }

    public var kind: Kind
    public var time: Date
    /// The engine's id (`EngineID.rawValue`); kept as text so a conversation
    /// pinned with an engine a later Glint no longer has still reads.
    public var engine: String
    /// The model the turn was routed to; `""` is the engine's own default.
    public var model: String
    /// The skills' **names**, in the order sent — never a body (M9; M5's
    /// one `voiceName`, which a file written before M9 still carries and
    /// the decoder reads into this). Stored, never replayed: a continued
    /// conversation uses the skills on now (DESIGN decision 68).
    public var skillNames: [String]
    /// The memories the turn sent, by `glint-id` only — never a title or a
    /// word of the note, which would outlive its Forget (M9). `[]` for a
    /// follow-up, which sends none, and in every file written before M9.
    public var memoryIDs: [String]
    public var app: String
    public var windowTitle: String?
    public var mode: Mode
    /// The text either side of the selection as the envelope sent it until
    /// M10a, after its 2,000-character caps. Read from files pinned before
    /// M10a and written back as read; `nil` for every turn since, because no
    /// document text beyond the selection is sent (D1). Never replayed
    /// (`EarlierTurns`).
    public var before: String?
    public var after: String?
    /// The selection as the envelope sent it, after its 20,000-character cap;
    /// `""` when none was sent.
    public var selection: String
    /// The typed prompt, or `{Action}: {typed}` for a chip.
    public var asked: String
    public var answer: String
    public var outcome: TurnOutcome
    /// What the turn's screenshots were — never the images.
    public var screenshots: [ScreenshotPlaceholder]

    public init(
        kind: Kind,
        time: Date,
        engine: String,
        model: String,
        skillNames: [String] = [],
        memoryIDs: [String] = [],
        app: String,
        windowTitle: String? = nil,
        mode: Mode,
        before: String? = nil,
        after: String? = nil,
        selection: String,
        asked: String,
        answer: String,
        outcome: TurnOutcome,
        screenshots: [ScreenshotPlaceholder] = []
    ) {
        self.kind = kind
        self.time = time
        self.engine = engine
        self.model = model
        self.skillNames = skillNames
        self.memoryIDs = memoryIDs
        self.app = app
        self.windowTitle = windowTitle
        self.mode = mode
        self.before = before
        self.after = after
        self.selection = selection
        self.asked = asked
        self.answer = answer
        self.outcome = outcome
        self.screenshots = screenshots
    }

    /// The turn a set of inputs sent, with what came back. Everything is read
    /// as `PromptBuilder` sent it — the selection after the envelope's cap —
    /// and a follow-up sent none, so it keeps none.
    public static func sent(
        _ inputs: TurnInputs,
        isFollowUp: Bool,
        engine: EngineID,
        model: String,
        answer: String,
        outcome: TurnOutcome,
        at time: Date
    ) -> ConversationTurn {
        ConversationTurn(
            kind: isFollowUp ? .followUp : .first,
            time: time,
            engine: engine.rawValue,
            model: model,
            skillNames: inputs.skills.map(\.name),
            memoryIDs: isFollowUp ? [] : inputs.memories.map(\.id),
            app: inputs.context.appName,
            windowTitle: PromptBuilder.nonEmpty(inputs.context.windowTitle),
            mode: inputs.mode,
            selection: isFollowUp ? "" : PromptBuilder.sentSelection(inputs.selection),
            asked: asked(inputs),
            answer: answer,
            outcome: outcome,
            screenshots: inputs.images.map(\.placeholder)
        )
    }

    /// What was asked: the typed prompt, or the chip's title with what was
    /// typed beside it — never the chip's expanded template, which is Glint's
    /// text, not the user's.
    static func asked(_ inputs: TurnInputs) -> String {
        guard let title = inputs.instruction?.title, !title.isEmpty else { return inputs.typedPrompt }
        return inputs.typedPrompt.isEmpty ? title : "\(title): \(inputs.typedPrompt)"
    }

    /// The engine, when this Glint still has it.
    public var engineID: EngineID? { EngineID(rawValue: engine) }

    /// The turn as replay sends it (`PromptBuilder`'s `<earlier>` frame).
    public func toEarlierTurn() -> EarlierTurn {
        EarlierTurn(app: app, mode: mode, windowTitle: windowTitle, selection: selection, asked: asked,
                    answered: answer, outcome: outcome.earlier, screenshots: screenshots)
    }
}

/// A conversation: a title and its turns, oldest first.
public struct Conversation: Sendable, Equatable, Identifiable {
    /// The file's `format` (`ConversationCodec`).
    public static let format = "glint.conversation"
    /// The file's `version`. A file of any other version is listed as
    /// unreadable and never rewritten or removed without the user's Forget.
    public static let version = 1
    /// The longest a default title runs, in characters.
    public static let maxTitleCharacters = 60

    public let id: UUID
    public var title: String
    public let createdAt: Date
    public var updatedAt: Date
    public var isPinned: Bool
    public var turns: [ConversationTurn]

    public init(id: UUID, title: String, createdAt: Date, updatedAt: Date, isPinned: Bool = false,
                turns: [ConversationTurn] = [])
    {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.isPinned = isPinned
        self.turns = turns
    }

    public var lastTurn: ConversationTurn? { turns.last }

    /// The earlier turns a continuation replays in one message, fitted to the
    /// owner's budget (`ReplayBudget.plan`); `nil` with no turns.
    public func earlierTurns(maxCharacters: Int = ReplayBudget.defaultMaxCharacters) -> EarlierTurns? {
        ReplayBudget.plan(turns.map { $0.toEarlierTurn() }, title: title, maxCharacters: maxCharacters)
    }

    /// The title a conversation starts with: the first line of what its first
    /// turn's sent-prompt row said, its whitespace collapsed, cut to
    /// `maxTitleCharacters` with an ellipsis.
    public static func defaultTitle(from sentPrompt: String) -> String {
        let firstLine = sentPrompt
            .components(separatedBy: .newlines)
            .first { !$0.trimmingCharacters(in: .whitespaces).isEmpty } ?? ""
        let collapsed = firstLine.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard collapsed.count > maxTitleCharacters else { return collapsed }
        return String(collapsed.prefix(maxTitleCharacters - 1)) + "…"
    }
}

// MARK: - Codable

extension TurnOutcome: Codable {
    private enum CodingKeys: String, CodingKey { case kind, reason }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        switch try container.decode(String.self, forKey: .kind) {
        case "complete":
            self = .complete
        case "stopped":
            self = .stopped
        case "incomplete":
            let name = try container.decode(String.self, forKey: .reason)
            guard let reason = Self.kind(named: name) else {
                throw DecodingError.dataCorruptedError(forKey: .reason, in: container,
                                                       debugDescription: "unknown reason")
            }
            self = .incomplete(reason)
        default:
            throw DecodingError.dataCorruptedError(forKey: .kind, in: container, debugDescription: "unknown kind")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .complete:
            try container.encode("complete", forKey: .kind)
        case .stopped:
            try container.encode("stopped", forKey: .kind)
        case let .incomplete(reason):
            try container.encode("incomplete", forKey: .kind)
            try container.encode(Self.name(of: reason), forKey: .reason)
        }
    }

    /// The stored name of each kind. Exhaustive, so a new kind is a compile
    /// error here rather than a file that cannot be read back.
    static func name(of kind: EngineError.Kind) -> String {
        switch kind {
        case .notInstalled: "notInstalled"
        case .notSignedIn: "notSignedIn"
        case .noPlanAccess: "noPlanAccess"
        case .shellUnavailable: "shellUnavailable"
        case .rateLimit: "rateLimit"
        case .overloaded: "overloaded"
        case .billing: "billing"
        case .authFailed: "authFailed"
        case .invariantFailed: "invariantFailed"
        case .processDied: "processDied"
        case .protocolDrift: "protocolDrift"
        case .cliChanged: "cliChanged"
        case .toolInAnswer: "toolInAnswer"
        case .managed: "managed"
        case .busy: "busy"
        case .imagesUnsupported: "imagesUnsupported"
        case .emptyResult: "emptyResult"
        case .timedOut: "timedOut"
        }
    }

    static let allKinds: [EngineError.Kind] = [
        .notInstalled, .notSignedIn, .noPlanAccess, .shellUnavailable, .rateLimit, .overloaded, .billing,
        .authFailed, .invariantFailed, .processDied, .protocolDrift, .cliChanged, .toolInAnswer, .managed, .busy,
        .imagesUnsupported, .emptyResult, .timedOut,
    ]

    static func kind(named name: String) -> EngineError.Kind? {
        allKinds.first { Self.name(of: $0) == name }
    }
}

/// Written by hand since M9's seam, so a file pinned before it still reads
/// under the same `Conversation.version` (a bump would list every pin as
/// unreadable): its one `voiceName`, or none, becomes `skillNames`, and its
/// missing `memoryIDs` none. A new file writes both lists and never
/// `voiceName`; every other key is as the synthesized conformance wrote it.
extension ConversationTurn: Codable {
    private enum CodingKeys: String, CodingKey {
        case kind, time, engine, model, skillNames, memoryIDs, app, windowTitle, mode, before, after, selection,
             asked, answer, outcome, screenshots
        /// M5's one voice, read from a file written before M9 and never
        /// written again.
        case voiceName
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        kind = try container.decode(Kind.self, forKey: .kind)
        time = try container.decode(Date.self, forKey: .time)
        engine = try container.decode(String.self, forKey: .engine)
        model = try container.decode(String.self, forKey: .model)
        if let names = try container.decodeIfPresent([String].self, forKey: .skillNames) {
            skillNames = names
        } else {
            skillNames = try container.decodeIfPresent(String.self, forKey: .voiceName).map { [$0] } ?? []
        }
        memoryIDs = try container.decodeIfPresent([String].self, forKey: .memoryIDs) ?? []
        app = try container.decode(String.self, forKey: .app)
        windowTitle = try container.decodeIfPresent(String.self, forKey: .windowTitle)
        mode = try container.decode(Mode.self, forKey: .mode)
        before = try container.decodeIfPresent(String.self, forKey: .before)
        after = try container.decodeIfPresent(String.self, forKey: .after)
        selection = try container.decode(String.self, forKey: .selection)
        asked = try container.decode(String.self, forKey: .asked)
        answer = try container.decode(String.self, forKey: .answer)
        outcome = try container.decode(TurnOutcome.self, forKey: .outcome)
        screenshots = try container.decode([ScreenshotPlaceholder].self, forKey: .screenshots)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(kind, forKey: .kind)
        try container.encode(time, forKey: .time)
        try container.encode(engine, forKey: .engine)
        try container.encode(model, forKey: .model)
        try container.encode(skillNames, forKey: .skillNames)
        try container.encode(memoryIDs, forKey: .memoryIDs)
        try container.encode(app, forKey: .app)
        try container.encodeIfPresent(windowTitle, forKey: .windowTitle)
        try container.encode(mode, forKey: .mode)
        try container.encodeIfPresent(before, forKey: .before)
        try container.encodeIfPresent(after, forKey: .after)
        try container.encode(selection, forKey: .selection)
        try container.encode(asked, forKey: .asked)
        try container.encode(answer, forKey: .answer)
        try container.encode(outcome, forKey: .outcome)
        try container.encode(screenshots, forKey: .screenshots)
    }
}

extension Conversation: Codable {
    private enum CodingKeys: String, CodingKey {
        case format, version, id, title, createdAt, updatedAt, isPinned, turns
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        guard try container.decode(String.self, forKey: .format) == Self.format else {
            throw ConversationCodec.Failure.notAConversation
        }
        let version = try container.decode(Int.self, forKey: .version)
        guard version == Self.version else { throw ConversationCodec.Failure.unsupportedVersion(version) }
        id = try container.decode(UUID.self, forKey: .id)
        title = try container.decode(String.self, forKey: .title)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        updatedAt = try container.decode(Date.self, forKey: .updatedAt)
        isPinned = try container.decode(Bool.self, forKey: .isPinned)
        turns = try container.decode([ConversationTurn].self, forKey: .turns)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(Self.format, forKey: .format)
        try container.encode(Self.version, forKey: .version)
        try container.encode(id, forKey: .id)
        try container.encode(title, forKey: .title)
        try container.encode(createdAt, forKey: .createdAt)
        try container.encode(updatedAt, forKey: .updatedAt)
        try container.encode(isPinned, forKey: .isPinned)
        try container.encode(turns, forKey: .turns)
    }
}
