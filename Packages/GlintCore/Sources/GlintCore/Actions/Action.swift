//  Action.swift — one chip, as `actions.json` describes it (PLAN §3.4, M5
//  lane A1).
//
//  An action is a title the chip row shows, the modes it is offered in, an
//  instruction template, and two optional narrowings: where its answer goes
//  (`output`, never wider than the mode's own) and which engine and model run
//  it (`model`, "claude", "claude:opus", "chatgpt:<id>"). Its `effect` is
//  `text`, the only one v1 has: an action never acts on anything but the text
//  it answers with (PLAN §3.4, §11 — act mode is v1.1).
//
//  Only GlintCore makes one — `ActionsFile.parse` after validating every key,
//  and `ActionDefaults` — so an `Action` anywhere else has passed the
//  validator (THREAT-MODEL T15), as a `Voice` has.

import Foundation

public struct Action: Sendable, Equatable, Identifiable {
    /// `[a-z0-9._-]{1,40}`, unique in its file.
    public let id: String
    /// The chip's title: non-empty, one line, at most 40 characters, nothing
    /// hidden. It is the sent-prompt row of a chip run on an empty field, and
    /// it names the action in What's sent; it is never the instruction.
    public let title: String
    /// An SF Symbol name for a later editor; the chip row draws no icons
    /// (DESIGN §5).
    public let symbol: String?
    /// The modes it is offered in, in the file's order, each once.
    public let modes: [Mode]
    /// What a run of it asks, with `{selection}`, `{context}` and `{language}`
    /// as fixed references (`ActionTemplate.expand`).
    public let template: ActionTemplate
    /// Where ⏎ sends its answer, when that narrows the mode's own; `nil` is
    /// the mode's own (`Destination.resolve`).
    public let output: Destination?
    /// The engine, and optionally the model, it runs on; `nil` runs on the
    /// session's engine.
    public let pin: EnginePin?
    public let effect: ActionEffect
    /// The one connector tool the action acts on (M8), read from the keys v1
    /// reserved for it and passed by `ActFields` (`ActBinding.read`); `nil`
    /// for an action that only answers with text, every default among them.
    public let actBinding: ActBinding?

    init(
        id: String,
        title: String,
        symbol: String? = nil,
        modes: [Mode],
        template: ActionTemplate,
        output: Destination? = nil,
        pin: EnginePin? = nil,
        effect: ActionEffect = .text,
        actBinding: ActBinding? = nil
    ) {
        self.id = id
        self.title = title
        self.symbol = symbol
        self.modes = modes
        self.template = template
        self.output = output
        self.pin = pin
        self.effect = effect
        self.actBinding = actBinding
    }
}

/// What an action does with its answer. v1 has exactly one effect: text,
/// shown and applied only by the user's key press. `tool`, `fields` and
/// `extractionPrompt` are reserved for act mode (M8) and refused on sight
/// (`ActionsFile`), except an action's own `tool` and `fields` holding a
/// binding the rules pass (`ActBinding.read`): an action with one still says
/// `"effect": "text"`, and its act is the binding's, never its answer's.
public enum ActionEffect: String, Sendable, Equatable {
    case text
}

/// An action's `model`: an engine, and optionally one of that engine's
/// models — `"claude"`, `"claude:opus"`, `"chatgpt"`, `"chatgpt:<id>"`. The
/// model applies only on its own engine (`EngineChoice.requestModel` [UI]),
/// so a Claude model id never reaches Codex.
public struct EnginePin: Sendable, Equatable {
    public let engine: EngineID
    /// `nil` runs the engine's model as the user chose it (Engine ▸ Model).
    public let model: String?

    init(engine: EngineID, model: String?) {
        self.engine = engine
        self.model = model
    }

    /// The value as `actions.json` writes it.
    public var rawValue: String {
        guard let model else { return engine.rawValue }
        return "\(engine.rawValue):\(model)"
    }
}
