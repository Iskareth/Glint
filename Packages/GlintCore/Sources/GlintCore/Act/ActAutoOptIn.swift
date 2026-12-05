//  ActAutoOptIn.swift — the user's opt-in to auto for one bound action, kept
//  outside `actions.json` (M8 design §0.6; S3, S12, P2; the full M8
//  review's CARD-5).
//
//  `mode: auto` in `actions.json` is only a request: a file can be edited,
//  copied from a stranger, or written by another program. Auto takes effect
//  only while an opt-in set in Settings covers the action — its id and a
//  digest of the action as the user opted it in: its binding (the engine,
//  the server, the tool, the table, the label, and every field with its
//  class, kind and frozen value) and everything else the file says about it
//  — its title, its prompt, its modes, its output, model, symbol and effect.
//  The prompt is the values turn's instruction (`PromptBuilder
//  .actValuesInstruction`), so it decides the words auto posts as the user;
//  an `ask` added to the modes runs the act with no selection at all. Change
//  any of them and the digest no longer matches, so the action is manual
//  again until the user opts in once more. (The binding's mode is left out:
//  it is the request the opt-in answers.) Save digests the action as it was
//  written and read back; auto digests the action the chip ran — the one the
//  values turn was built from — with the same function. A send-class tool
//  (`ActKnownTable.sendsAtOnce`) also needs the second confirmation, "Sends
//  without review to <label> as you", recorded here.
//
//  The opt-in is necessary, never sufficient: at the act, every other guard
//  of §0.6 must hold too (a known table, a clean sanitiser report, the
//  invocation still live, no auto act on the action in the last 10 s, the
//  request's measured shape, no managed policy — `ActRules.autoVerdict` and
//  lane C's `ActAuto`).
//
//  The store keeps the opt-ins in `UserDefaults` under `act.autoOptIns`
//  (`GlintPreferenceKey`): an action's id, a digest and a switch — never a
//  value, a label or a tool's name. What is read back is checked like any
//  stored preference, and anything malformed reads as no opt-in, so a
//  damaged entry costs auto, never more. In simulated mode nothing is
//  written (D37): an opt-in given while looking at a replayed popover does
//  not follow the owner into his next live launch.

import CryptoKit
import Foundation

public struct ActAutoOptIn: Sendable, Equatable {
    /// The action's `id` in `actions.json`.
    public let actionID: String
    /// SHA-256, hex, of the canonical action (`digest(of:)`).
    public let digest: String
    /// The send-class second confirmation was given.
    public let sendConfirmed: Bool

    public init(actionID: String, digest: String, sendConfirmed: Bool) {
        self.actionID = actionID
        self.digest = digest
        self.sendConfirmed = sendConfirmed
    }

    /// The opt-in Settings stores when the user turns auto on for `action`,
    /// as it was written and read back — `nil` when it has no binding, the
    /// binding may not run in auto (a learned tool), or a send-class tool
    /// lacks `sendConfirmed`.
    public static func make(action: Action, sendConfirmed: Bool) -> ActAutoOptIn? {
        guard let binding = action.actBinding, let table = binding.knownTable, ActAutoOptIns.isActionID(action.id),
              !table.sendsAtOnce || sendConfirmed, let digest = digest(of: action)
        else { return nil }
        return ActAutoOptIn(actionID: action.id, digest: digest, sendConfirmed: sendConfirmed)
    }

    /// Whether auto is on for `binding`, run as `action` — the action a chip
    /// ran, whose prompt the values turn was sent — as far as the opt-in
    /// goes: `binding` is the action's own, it asks for auto, it is a known
    /// table's, and this opt-in names the same action, the same digest and —
    /// for a send-class tool — the confirmation.
    public func covers(_ binding: ActBinding, of action: Action) -> Bool {
        guard action.actBinding == binding, binding.mode == .auto, let table = binding.knownTable,
              action.id == actionID, digest == Self.digest(of: action)
        else { return false }
        return !table.sendsAtOnce || sendConfirmed
    }

    /// SHA-256, hex, of `action`'s canonical JSON — sorted keys, one line —
    /// with its binding but not the binding's mode; `nil` for an action with
    /// no binding.
    public static func digest(of action: Action) -> String? {
        guard let binding = action.actBinding else { return nil }
        let fields: [JSONValue] = binding.fields.map { field in
            var object: [String: JSONValue] = [
                "path": .array(field.path.components.map { component in
                    switch component {
                    case let .key(key): .string(key)
                    case let .index(index): .int(Int64(index))
                    }
                }),
                "class": .string(ActBinding.className(field.fieldClass)),
                "kind": .string(field.kind.rawValue),
            ]
            if let value = field.frozenValue { object["value"] = value }
            return .object(object)
        }
        let canonical: JSONValue = .object([
            "engine": .string(binding.engine.rawValue),
            "server": .string(binding.serverName),
            "tool": .string(binding.toolName),
            "table": binding.knownTable.map { JSONValue.string($0.rawValue) } ?? JSONValue.null,
            "label": .string(binding.label),
            "fields": .array(fields),
            // Everything else the file says about the action: the prompt —
            // the values turn's instruction — the title it expands with, the
            // modes it runs in, and the rest, so any edit is a new action.
            "action": .object([
                "title": .string(action.title),
                "prompt": .string(action.template.source),
                "modes": .array(action.modes.map { JSONValue.string($0.rawValue) }),
                "output": action.output.map { JSONValue.string($0.rawValue) } ?? JSONValue.null,
                "model": action.pin.map { JSONValue.string($0.rawValue) } ?? JSONValue.null,
                "symbol": action.symbol.map { JSONValue.string($0) } ?? JSONValue.null,
                "effect": .string(action.effect.rawValue),
            ]),
        ])
        guard let text = canonical.encoded() else { return nil }
        return SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

/// `act.autoOptIns` as stored: a property list keyed by action id, each
/// entry `sha256` and `sendConfirmed`, so it reads in `defaults read` as
/// what it is.
public enum ActAutoOptIns {
    public static func encode(_ optIns: [ActAutoOptIn]) -> [String: [String: Any]] {
        var plist: [String: [String: Any]] = [:]
        for optIn in optIns {
            plist[optIn.actionID] = ["sha256": optIn.digest, "sendConfirmed": optIn.sendConfirmed]
        }
        return plist
    }

    /// What was stored, every entry checked: an id that is not an action's
    /// id, a digest that is not 64 lowercase hex digits, or a confirmation
    /// that is not a boolean is dropped — read as never given.
    public static func decode(_ value: Any?) -> [String: ActAutoOptIn] {
        guard let plist = value as? [String: Any] else { return [:] }
        var optIns: [String: ActAutoOptIn] = [:]
        for (id, entry) in plist {
            guard isActionID(id), let fields = entry as? [String: Any], let digest = fields["sha256"] as? String,
                  isDigest(digest), let confirmed = fields["sendConfirmed"] as? NSNumber,
                  CFGetTypeID(confirmed) == CFBooleanGetTypeID()
            else { continue }
            optIns[id] = ActAutoOptIn(actionID: id, digest: digest, sendConfirmed: confirmed.boolValue)
        }
        return optIns
    }

    /// `actions.json`'s id rule: `[a-z0-9._-]{1,40}`.
    static func isActionID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= ActionsFile.maxIDLength && id.unicodeScalars.allSatisfy {
            ("a" ... "z").contains($0) || ("0" ... "9").contains($0) || $0 == "." || $0 == "_" || $0 == "-"
        }
    }

    static func isDigest(_ text: String) -> Bool {
        text.count == 64 && text.unicodeScalars.allSatisfy { ("0" ... "9").contains($0) || ("a" ... "f").contains($0) }
    }
}

/// The opt-ins, in `UserDefaults` — or, in simulated mode, in memory only.
@MainActor
public final class ActAutoOptInStore {
    public static let key = GlintPreferenceKey.actAutoOptIns.rawValue

    private let defaults: UserDefaults
    /// False in simulated mode: then the opt-ins live in `memory` and die
    /// with the process.
    public let writes: Bool
    private var memory: [String: ActAutoOptIn] = [:]

    public init(defaults: UserDefaults = .standard, writes: Bool) {
        self.defaults = defaults
        self.writes = writes
        if !writes { memory = ActAutoOptIns.decode(defaults.object(forKey: Self.key)) }
    }

    /// Every opt-in held, by action id.
    public var optIns: [String: ActAutoOptIn] {
        writes ? ActAutoOptIns.decode(defaults.object(forKey: Self.key)) : memory
    }

    /// The opt-in for `actionID`, if one was given.
    public func optIn(for actionID: String) -> ActAutoOptIn? {
        optIns[actionID]
    }

    /// Whether auto is on for `action`'s own binding as far as the action
    /// and the opt-in go (`ActAutoOptIn.covers`). Every other guard of §0.6
    /// is still to be asked at the act.
    public func isAuto(_ action: Action) -> Bool {
        guard let binding = action.actBinding else { return false }
        return optIn(for: action.id)?.covers(binding, of: action) ?? false
    }

    /// Keeps `optIn`, replacing any for its action.
    public func set(_ optIn: ActAutoOptIn) {
        var all = optIns
        all[optIn.actionID] = optIn
        store(all)
    }

    /// Drops the opt-in for `actionID`: that action is manual from now on.
    public func remove(actionID: String) {
        var all = optIns
        all[actionID] = nil
        store(all)
    }

    /// Drops every opt-in whose action is not among `actionIDs` — after a
    /// reload of `actions.json`, so a later action of the same id starts
    /// manual.
    public func prune(keeping actionIDs: Set<String>) {
        store(optIns.filter { actionIDs.contains($0.key) })
    }

    private func store(_ all: [String: ActAutoOptIn]) {
        if writes {
            defaults.set(ActAutoOptIns.encode(Array(all.values)), forKey: Self.key)
        } else {
            memory = all
        }
    }
}
