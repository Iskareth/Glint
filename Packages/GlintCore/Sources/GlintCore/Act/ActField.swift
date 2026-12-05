//  ActField.swift — one field of a bound tool's input, and how it is filled
//  (M8 design §0.3; research §3.1's F1–F5).
//
//  Every field a binding names is one of three things, and nothing else
//  reaches the vendor:
//
//    - MODEL-FILLED: the values turn writes it from the selection, the
//      sanitiser goes over it, the card shows it editable. A JSON string only
//      (F2), never an identity or destination field (F3), and for a learned
//      tool only a top-level field in §0.3's content allowlist — `ActFields`
//      (lane B) holds those rules.
//    - FROZEN: a literal set at binding time — Linear's `team`, Slack's
//      `channel_id`, Notion's `creation_mode: "draft"` — sent exactly as
//      stored, shown read-only. A learned tool's example values never
//      pre-fill one (S8).
//    - ABSENT: never sent; the card lists it by name ("Not set: assignee").
//
//  Seam types for lanes B and C, M8: the shape is fixed here; the rules that
//  decide which class a field may have are lane B's (`ActFields`).

import Foundation

/// A field's JSON type: what the learn step read from the model's example
/// call (GlintEngines' `ActRules.LearnedField.Kind` is this type), or what a
/// known table states.
public enum ActFieldKind: String, Sendable, Equatable, CaseIterable {
    case string, number, boolean, object, array, null
}

/// How a field is filled.
public enum ActFieldClass: Sendable, Equatable {
    /// Written by the values turn, sanitised, editable on the card; a string.
    case modelFilled
    /// This literal, exactly, every time; read-only on the card.
    case frozen(JSONValue)
    /// Never sent.
    case absent
}

/// One field of a binding.
public struct ActField: Sendable, Equatable {
    /// Where it sits in the tool's input. A model-filled field's placeholder
    /// in the act message is its last key (`ActFieldPath.placeholder`).
    public let path: ActFieldPath
    public let fieldClass: ActFieldClass
    public let kind: ActFieldKind

    public init(path: ActFieldPath, fieldClass: ActFieldClass, kind: ActFieldKind) {
        self.path = path
        self.fieldClass = fieldClass
        self.kind = kind
    }

    /// Whether the values turn writes it.
    public var isModelFilled: Bool {
        if case .modelFilled = fieldClass { true } else { false }
    }

    /// Its frozen literal, if it has one.
    public var frozenValue: JSONValue? {
        if case let .frozen(value) = fieldClass { value } else { nil }
    }
}
