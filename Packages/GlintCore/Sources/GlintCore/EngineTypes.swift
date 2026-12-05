//  EngineTypes.swift — the values that cross the engine boundary.
//
//  These are the contract M3 (Claude) and M4 (Codex) are written against.
//  They live here, not in GlintEngines, because Coordinator, Settings › AI and
//  the popover all name them, and ARCHITECTURE §2 places any type named in more
//  than one module's public API in GlintCore. GlintEngines owns the machinery
//  that *produces* these values; it does not own the values.
//
//  The wire shapes these are decoded from live in docs/ENGINES.md, and some of
//  those are still marked unverified there. Nothing in this file encodes a wire
//  shape — that asymmetry is deliberate, so a provider changing its JSON cannot
//  ripple past the engine that speaks it.

import Foundation

// MARK: - What goes in

/// The declared capability set that the `system/init` invariants assert against
/// (PLAN §4.2, §11; ARCHITECTURE §3.4 G1).
///
/// The type existed from the first commit so that a second profile is not an
/// engine-layer rewrite: a profile change is a respawn, never a flag flip on a
/// live process (§3.3). Adding a case is a milestone decision taken on the
/// record, never a convenience — and `.act` is M8's (PLAN §3.9 decision 2,
/// after M8's act-mode threat-model review).
///
/// **Payload-free on purpose.** The act profile's binding — the one server and
/// tool it may reach — travels in the act session's own request value
/// (GlintEngines' `ActRequest`), never in `Request` and never in a
/// warm-process key: an act process is spawned per act and never kept warm
/// (M8 review, P10). A `Request` naming `.act` is refused by every Read-mode
/// engine before anything is written.
public enum EngineProfile: String, Sendable, CaseIterable {
    /// Text in, text out. Declared capability set empty.
    case readOnly
    /// One bound tool of one claude.ai connector, asserted on every `init` by
    /// the act invariant (GlintEngines' `ActInvariant`), and run only by the
    /// act session — never through `Engine.start`.
    case act
}

public extension EngineProfile {
    /// The tool names an `init` payload may report for this profile. Empty
    /// for `.act` too: its one tool is the binding's, asserted by the act
    /// invariant, never a set the profile declares.
    var expectedTools: Set<String> {
        switch self {
        case .readOnly, .act: []
        }
    }

    /// The MCP server names an `init` payload may report for this profile.
    /// Empty for `.act`, as `expectedTools` is.
    var expectedServers: Set<String> {
        switch self {
        case .readOnly, .act: []
        }
    }

    /// Whether only the act invariant can say an `init` is this profile's.
    /// G1 (`InitEvent.invariantFailure(for:)` in GlintEngines) fails every
    /// `init` for such a profile, so a Read-mode check handed one fails
    /// closed.
    var isCheckedByActInvariantOnly: Bool {
        switch self {
        case .readOnly: false
        case .act: true
        }
    }
}

/// Reasoning effort. These are the levels `claude --help` lists on 2.1.278.
/// v1 ships `.low`, where PLAN §2.2 measured the latency; Codex maps its own
/// set onto these in M4.
public enum Effort: String, Sendable, CaseIterable {
    case low, medium, high, xhigh, max
}

/// One request to an engine.
///
/// `system`, `model`, `effort` and `profile` are **session-level**: an engine
/// that receives a `Request` differing from its live session must end that
/// session first (§3.3). Only `user` and `images` change from turn to turn:
/// the voice and the app's hints are in `system`, while an action's
/// instruction, a screenshot and a continued conversation's earlier turns
/// travel in the turn itself (ARCHITECTURE §3.3, M5).
public struct Request: Sendable {
    public let profile: EngineProfile
    public let system: String
    /// The text part of the turn: `PromptBuilder`'s envelope, fixed
    /// instruction line first. G8 is checked on this, never on an image.
    public let user: String
    /// Screenshots the user drew, held in memory only and sent with this turn
    /// (PLAN §3.11). Turn-level: they never change the session. At most one
    /// in v1. An engine that cannot send them refuses the turn with
    /// `.imagesUnsupported` before anything is written.
    public let images: [ImageAttachment]
    /// One of the engine's `listModels()` ids — or `engineDefaultModel`, the
    /// engine's own choice: the model `warm()` spawns with, which is the one
    /// `preferModel` last named, or the engine's default before any. (Not
    /// necessarily the model a running process has: a request that named
    /// another one may have respawned it.) Model
    /// names are provider knowledge and stay inside the engines (ARCHITECTURE
    /// §2.1 rule 2), so a caller with no choice of its own names none.
    public let model: String
    public let effort: Effort

    /// The `model` that asks for the engine's own choice.
    public static let engineDefaultModel = ""

    public init(profile: EngineProfile, system: String, user: String, model: String, effort: Effort,
                images: [ImageAttachment] = [])
    {
        self.profile = profile
        self.system = system
        self.user = user
        self.model = model
        self.effort = effort
        self.images = images
    }
}

/// A follow-up turn in the same conversation.
///
/// The initialiser is deliberately not public: only `PromptBuilder` may build
/// one, which is what keeps G8 true on the follow-up path as well as the first
/// turn — a user message carrying user content must never begin with "/", or
/// the CLI intercepts it as a command and the model never sees it
/// (PLAN §4.5, measured: `/model opus` returned in 0.01 s with no output).
public struct FollowUp: Sendable {
    public let user: String
    /// A screenshot drawn for this follow-up: the same rules as
    /// `Request.images`.
    public let images: [ImageAttachment]
    /// The words the user typed, as typed, for an act conversation's reply
    /// only (`PromptBuilder.actFollowUp`): what a session that sanitises its
    /// own held calls adds to every word the user sent, the one place a
    /// link on its card may survive from besides the selection. Never sent:
    /// `user` is what goes. `nil` on every other follow-up.
    public let actWords: String?

    init(user: String, images: [ImageAttachment] = [], actWords: String? = nil) {
        self.user = user
        self.images = images
        self.actWords = actWords
    }
}

// MARK: - What comes back

public struct Account: Sendable, Equatable {
    /// `claude auth status` → `email`; Codex `account/read`.
    public let email: String?
    /// For example "max". `nil` when the provider does not say.
    public let plan: String?

    public init(email: String?, plan: String?) {
        self.email = email
        self.plan = plan
    }
}

public enum EngineStatus: Sendable, Equatable {
    case notInstalled
    case notSignedIn
    case ready(Account)
    /// The provider's own text, unmodified.
    case error(String)
}

public extension EngineStatus {
    /// The sentence a Claude Code sign-in answer Glint cannot read is
    /// reported with (CR-14): not JSON, no `loggedIn`, a value of another
    /// type. Glint's own words, never the CLI's text.
    static let unreadableSignInSentence = "Claude Code's sign-in status could not be read."

    /// That answer as a status: unknown, neither signed in nor signed out.
    static func unreadableSignIn(exitStatus: Int32) -> EngineStatus {
        .error("\(unreadableSignInSentence) (exit \(exitStatus))")
    }

    /// Whether this is an unreadable sign-in answer rather than a check that
    /// failed. A CLI that reshaped `auth status` may still answer, and its
    /// turn's own `init` is checked before anything of the user's is
    /// written, so the popover opens its prompt for it (`PopoverGate` [UI],
    /// the 2026-11-29 fix round's READ-3); a shell or a status command that
    /// did not answer is a check that failed.
    var isUnreadableSignIn: Bool {
        guard case let .error(text) = self else { return false }
        return text.hasPrefix(Self.unreadableSignInSentence)
    }
}

public struct ModelInfo: Sendable, Identifiable, Equatable {
    /// "sonnet" (alias) or Codex's model id.
    public let id: String
    public let displayName: String
    public let isDefault: Bool
    /// Whether the model reads an attached screenshot. `true` unless the
    /// provider says otherwise (Codex's `inputModalities`): a model whose
    /// listing says nothing keeps the capture button, and a turn it cannot
    /// take is still refused, as `.imagesUnsupported`, before anything is
    /// written.
    public let acceptsImages: Bool

    public init(id: String, displayName: String, isDefault: Bool, acceptsImages: Bool = true) {
        self.id = id
        self.displayName = displayName
        self.isDefault = isDefault
        self.acceptsImages = acceptsImages
    }
}

public struct Usage: Sendable, Equatable {
    public let inputTokens: Int?
    public let outputTokens: Int?
    public let cacheReadTokens: Int?

    public init(inputTokens: Int?, outputTokens: Int?, cacheReadTokens: Int?) {
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheReadTokens = cacheReadTokens
    }
}

public enum EngineEvent: Sendable {
    case textDelta(String)
    /// `usage` is nil when the provider did not report it.
    case done(Usage?)
    case error(EngineError)
}

public struct EngineError: Sendable, Equatable, Error {
    /// The **only** thing the UI switches on. The sentence shown to the user
    /// comes from DESIGN §9.4 keyed on this; `message` is diagnostic and is
    /// never rendered verbatim in the popover.
    public enum Kind: Sendable, Equatable {
        // Setup problems — these route to onboarding.
        case notInstalled, notSignedIn, noPlanAccess
        /// The user's login shell did not answer, so the CLI could not be
        /// looked for on its PATH: not "not installed" — it may well be — and
        /// it heals itself when a later capture succeeds (ENGINES §3.2).
        case shellUnavailable
        // Quota and account problems — these trigger the other-engine offer.
        case rateLimit, overloaded, billing
        case authFailed
        /// A G1 assertion failed, or a Glint-side envelope bug.
        case invariantFailed
        // Transport problems.
        case processDied, protocolDrift
        /// The provider's CLI answered in a shape this Glint was not written
        /// against — a start-up `init` it cannot read, a `/clear` it no longer
        /// answers itself, a line of a kind never measured — so the engine
        /// stopped before anything of the user's was sent, or stopped the
        /// turn. Not a safety refusal: a tool, a server or a plugin the CLI
        /// reports stays `.invariantFailed`. The fix is a Glint update, never
        /// the CLI's (the owner, 2026-11-17; PLAN §4.11 "Claude Code watch").
        case cliChanged
        /// The CLI used a tool inside a plain answer — a command, a file
        /// change, a web search, an MCP call — which Read mode never runs. A
        /// safety stop, and a sticky one: the engine's answers are paused for
        /// that CLI version until the CLI or Glint updates (the owner's rule
        /// of 2026-11-26; the resilience design's §5.4). Its own words, so the
        /// row never offers `Try again` on a version that would only pause
        /// again.
        case toolInAnswer
        /// The user's organisation manages the CLI on this Mac — a managed
        /// policy that can override Glint's settings — so Glint does not use
        /// it here. Not something the user or Glint can fix from the popover.
        case managed
        /// A turn is already in flight (G12).
        case busy
        /// The turn carries a screenshot and the engine, or the model it
        /// would run on, cannot send one. Refused before anything is written,
        /// so nothing of the turn — text or image — reached the provider.
        case imagesUnsupported
        /// Synthesised by `Coordinator`, never emitted by an engine: it owns
        /// the no-delta deadline and the empty-result decision (§3.2).
        case emptyResult, timedOut
    }

    public let kind: Kind
    /// Diagnostic only: the provider's own text where there is one, a
    /// Glint-side description otherwise. Inspector and redacted log, not the
    /// popover.
    public let message: String
    /// Parsed from the provider's reset field; nil if absent or unparseable.
    public let resetAt: Date?
    /// Whether the engine refused the turn — one of its own checks stopped
    /// it — rather than the turn failing. Whatever the turn streamed is then
    /// thrown away and never recorded, **whatever words `kind` picks**
    /// (`SessionRules.discardsStreamedText(_:)` [UI]): a safety refusal on a
    /// Claude Code older than every version a build was verified on reads
    /// "How to update" (`.protocolDrift`), a kind whose text is otherwise
    /// kept (the 2026-11-29 fix round's WORDS-OLDER).
    public let isRefusal: Bool

    public init(kind: Kind, message: String, resetAt: Date? = nil, isRefusal: Bool = false) {
        self.kind = kind
        self.message = message
        self.resetAt = resetAt
        self.isRefusal = isRefusal
    }
}

public extension EngineError.Kind {
    /// Whether this kind should offer the other engine rather than onboarding
    /// (G10, PLAN §3.6).
    var offersOtherEngine: Bool {
        switch self {
        case .rateLimit, .overloaded, .authFailed: true
        default: false
        }
    }

    /// Whether this kind means the user has setup left to do.
    var routesToOnboarding: Bool {
        switch self {
        case .notInstalled, .notSignedIn, .noPlanAccess, .shellUnavailable: true
        default: false
        }
    }
}

/// Which provider an engine speaks to. Provider-specific behaviour lives behind
/// this in GlintEngines and nowhere else (PLAN §11).
public enum EngineID: String, Sendable, CaseIterable, Identifiable {
    case claude
    case chatgpt

    public var id: String { rawValue }

    /// Plain text naming is permitted; the provider's marks are not used as
    /// Glint's own branding (PLAN §11).
    public var displayName: String {
        switch self {
        case .claude: "Claude Code CLI"
        case .chatgpt: "Codex CLI"
        }
    }

    /// The engine offered when this one hits a quota or auth problem
    /// (G10, PLAN §3.6).
    ///
    /// Lives here rather than at each call site because "the other one" is a
    /// fact about the set, not a decision either the registry or the copy layer
    /// should be making — and a two-case ternary duplicated across modules is
    /// exactly what silently becomes wrong when a third engine arrives.
    public var other: EngineID {
        switch self {
        case .claude: .chatgpt
        case .chatgpt: .claude
        }
    }
}
