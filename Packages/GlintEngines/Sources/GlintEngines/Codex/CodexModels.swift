//  CodexModels.swift — `model/list` for the picker, and Glint's effort on a
//  model's own scale.
//
//  Models are discovered live, never hard-coded (ENGINES §4.2): the 0.155.1
//  probe listed them before any sign-in (ENGINES §4.8). Each advertises the
//  reasoning efforts it supports as open strings — `low` … `max`, and on
//  some an `ultra` that "automatically delegates" — so Glint's `Effort` is
//  mapped onto that list, never sent blind.

import Foundation
import GlintCore

struct CodexModel: Sendable, Equatable {
    let id: String
    let model: String
    let displayName: String
    let isDefault: Bool
    let hidden: Bool
    let supportedEfforts: [String]
    /// Whether the model reads an attached screenshot: its `inputModalities`
    /// include `image` (`acceptsImages(_:)`).
    let acceptsImages: Bool
    /// The model that follows this one: `upgrade`, then `upgradeInfo.model`
    /// (both in the 0.155.1 and 0.172.0 schemas). `thread/start` may report
    /// one of them for this model (XR-23).
    let successors: [String]
    /// `upgradeInfo.retirementAt`, "informational Unix timestamp for this
    /// upgrade's scheduled retirement, if known" (the schema).
    let retirementAt: Date?

    /// One `Model` of `model/list` (`v2/ModelListResponse.json`); `nil` when
    /// a field the schema requires is missing — a model Glint cannot
    /// describe is not offered.
    init?(_ value: JSONValue) {
        guard let id = value.text("id"), let model = value.text("model"),
              let displayName = value.text("displayName"),
              let isDefault = value["isDefault"]?.boolValue, let hidden = value["hidden"]?.boolValue,
              let efforts = value["supportedReasoningEfforts"]?.arrayValue
        else { return nil }
        self.id = id
        self.model = model
        self.displayName = displayName
        self.isDefault = isDefault
        self.hidden = hidden
        supportedEfforts = efforts.compactMap { $0.text("reasoningEffort") }
        acceptsImages = Self.acceptsImages(value["inputModalities"])
        let info = value["upgradeInfo"]
        successors = [value.text("upgrade"), info?.text("model")].compactMap { $0 }
        retirementAt = info?["retirementAt"]?.intValue.map { Date(timeIntervalSince1970: TimeInterval($0)) }
    }

    /// The model a thread asks for in place of `asked` (XR-23, MD-2): none —
    /// the server's own default — when the list was read and is empty; the
    /// first successor the list still offers when `asked` is listed with a
    /// retirement that has passed, else none; `asked` otherwise. A model the
    /// list does not name is asked for as it is: the user chose it, and
    /// `thread/start` says what the server made of it.
    static func substitute(_ asked: String, in listed: [CodexModel]?, now: Date) -> String? {
        guard let listed else { return asked }
        guard !listed.isEmpty else { return nil }
        guard let entry = listed.first(where: { $0.isNamed(asked) }), let retired = entry.retirementAt,
              retired <= now
        else { return asked }
        return entry.successors.first { successor in listed.contains { $0.isNamed(successor) } }
    }

    /// `inputModalities`, read as the 0.155.1 schema writes it: an array of
    /// `text`, `image` and `audio`, **defaulting to `["text","image"]`** —
    /// so a model that says nothing (absent, or `null`) reads images, as the
    /// server itself would take it. An array decides by whether it holds
    /// `image`. Anything else is a listing Glint cannot read, and is not
    /// taken to promise images: the screenshot is refused before it is sent
    /// rather than offered to a model that may not read it.
    static func acceptsImages(_ modalities: JSONValue?) -> Bool {
        switch modalities {
        case nil, .null?:
            true
        case let .array(values)?:
            values.contains(.string("image"))
        default:
            false
        }
    }

    /// `thread/start` takes the `id` (the probe's ids and model slugs were
    /// the same; which one the server keys on is ENGINES §5.2 Q3).
    var info: ModelInfo {
        ModelInfo(id: id, displayName: displayName, isDefault: isDefault, acceptsImages: acceptsImages)
    }

    /// Whether `name` — a request's model, or the one `thread/start`
    /// reported — is this model.
    func isNamed(_ name: String) -> Bool { name == id || name == model }

    /// Glint's effort on this model's scale: the same level if the model has
    /// it, else the nearest lower one it has, else nothing — and nothing
    /// leaves the model's own default in place. Never a higher level than
    /// asked for: effort is latency and usage the user did not choose.
    static func effort(_ effort: Effort, supported: [String]) -> String? {
        let levels = Effort.allCases
        guard let index = levels.firstIndex(of: effort) else { return nil }
        for level in levels[...index].reversed() where supported.contains(level.rawValue) {
            return level.rawValue
        }
        return nil
    }
}
