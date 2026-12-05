//  Destination.swift — what ⏎ does with an answer, and where a turn goes.
//
//  Each mode has a default destination (DESIGN §4.3): Edit replaces, Compose
//  inserts, Read and Ask copy. An action may ask for less — PLAN §3.4's
//  optional `output` — but never for more: a chip in Read can never replace
//  someone else's email, and one in Compose can never overwrite anything
//  (the lead's default, 2026-10-07). `show` is the narrowest: ⏎ closes and
//  writes nothing.

import Foundation

public enum Destination: String, Sendable, CaseIterable, Codable {
    case replace
    case insert
    case copy
    /// Close and write nothing: the answer is only read.
    case show

    /// The mode's own destination.
    public static func `default`(for mode: Mode) -> Destination {
        switch mode {
        case .edit: .replace
        case .compose: .insert
        case .read, .ask: .copy
        }
    }

    /// How much of the user's world the destination writes to: replace 3,
    /// insert 2, copy 1, show 0.
    public var rank: Int {
        switch self {
        case .replace: 3
        case .insert: 2
        case .copy: 1
        case .show: 0
        }
    }

    /// Whether an action may name `output` in `mode`: only the mode's default
    /// or something narrower.
    public static func allows(_ output: Destination, in mode: Mode) -> Bool {
        output.rank <= Self.default(for: mode).rank
    }

    /// The destination a turn in `mode` ends at: `output` when the mode
    /// allows it, otherwise the mode's default — never anything wider than
    /// the default. `actions.json`'s validator refuses a wider `output` before
    /// it gets here (lane A1); this is the backstop.
    public static func resolve(mode: Mode, output: Destination?) -> Destination {
        guard let output, allows(output, in: mode) else { return Self.default(for: mode) }
        return output
    }

    /// The write ⏎ runs, or `nil` for `show`, which writes nothing.
    public var primaryAction: PrimaryAction? {
        switch self {
        case .replace: .replace
        case .insert: .insertAtCaret
        case .copy: .copy
        case .show: nil
        }
    }
}

/// Which engine and model a turn runs on — the selected engine, the session's
/// fallback, or an action's own pin (lane A1) — and whether that model reads
/// images. `PromptBuilder.request` takes only the model from it: the envelope
/// is the same for every engine (`requestsDifferOnlyInModelAcrossEngines`).
/// The manifest names the engine, so the user sees where the text goes.
public struct TurnRoute: Sendable, Equatable {
    public var engine: EngineID
    /// One of that engine's model ids, or `Request.engineDefaultModel`.
    public var model: String
    public var acceptsImages: Bool
    /// The effort a first turn on this route carries (M10a): the user's
    /// choice for the engine, Low unless chosen. Session-level, like the
    /// model (`Request.effort`); a follow-up carries none.
    public var effort: Effort

    public init(engine: EngineID, model: String, acceptsImages: Bool, effort: Effort = .low) {
        self.engine = engine
        self.model = model
        self.acceptsImages = acceptsImages
        self.effort = effort
    }
}
