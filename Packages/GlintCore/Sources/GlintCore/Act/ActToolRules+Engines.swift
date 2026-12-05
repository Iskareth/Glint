//  ActToolRules+Engines.swift — each engine's tool rules, kept apart (lane N
//  of acting with ChatGPT, 2026-12-01; the act design's §3; THREAT-MODEL
//  T29, and the draft T45 (3)).
//
//  A rule is for a tool of one engine (`ActToolRef`): Claude's live in
//  `act.toolRules` as they always have, by full tool name; ChatGPT's in
//  `act.chatgpt.toolRules`, by connection and tool. Nothing reads one
//  engine's for another's call — not the store (`ActToolRuleStore.rules(_:)`,
//  one key each), not the value an act keeps (`ActToolRuleSet`, which
//  answers Ask for another engine's tool) — so a Claude Always allow on
//  `Linear`'s `save_issue` never sends ChatGPT's, nor the other way round.
//  The web reads switch is each engine's too: absent is off.
//
//  Nothing is migrated, because nothing moves: Claude's key, its shape and
//  its meaning are unchanged, and ChatGPT starts with no rules.

import Foundation

extension ActToolRules {
    /// A tool's name as `engine` writes it: Claude's full name
    /// (`isToolName(_:)`, S8); Codex's own name for an app's tool — 1 to 128
    /// of `A–Z a–z 0–9 _ - .`, MCP's guidance for a tool's name. A name off
    /// the rule never holds a rule and is never cached: a tool so named runs
    /// under its kind's default, and a write asks.
    public static func isToolName(_ name: String, engine: EngineID) -> Bool {
        switch engine {
        case .claude: isToolName(name)
        case .chatgpt: name.wholeMatch(of: /[A-Za-z0-9_.-]{1,128}/) != nil
        }
    }
}

/// One engine's rules as the user set them, at one moment: what an act keeps
/// for its whole life, as a running Claude conversation keeps its own lists.
/// It holds that engine's keys only, and asked about another engine's tool
/// it answers **Ask** — no rule of one engine ever decides another's call
/// (T29), and every doubt is one more question.
public struct ActToolRuleSet: Sendable, Equatable {
    public let engine: EngineID
    /// The user's overrides, sparse; only `engine`'s keys.
    public let overrides: [ActToolRef.Key: ActToolRule]
    /// Whether this engine's web reads run without asking.
    public let webReadsUnasked: Bool

    public init(engine: EngineID, overrides: [ActToolRef.Key: ActToolRule], webReadsUnasked: Bool) {
        self.engine = engine
        self.overrides = overrides.filter { $0.key.engine == engine }
        self.webReadsUnasked = webReadsUnasked
    }

    /// The user's own rule for `ref`, if any — never one for another engine.
    public func override(for ref: ActToolRef) -> ActToolRule? {
        guard ref.engine == engine else { return nil }
        return overrides[ref.key]
    }

    /// The rule `ref` runs under: the user's, or its kind's default under
    /// this engine's web reads switch. Ask for another engine's tool.
    public func rule(for ref: ActToolRef) -> ActToolRule {
        guard ref.engine == engine else { return .ask }
        return overrides[ref.key] ?? ActToolRules.defaultRule(for: ref.kind, webReadsUnasked: webReadsUnasked)
    }

    /// The rule a held call of `connection`'s `tool` on `engine` runs under,
    /// by the names the call came with — what App asks for every held call
    /// (the lane N review's important 3). **Ask** when the names make no ref
    /// of `engine`'s (`ActToolRef.init`), and for another engine's call:
    /// the fallback is the seam's, never each caller's, and every doubt is one
    /// more question. For a name that makes a ref it is `rule(for:)`, so
    /// Claude's call runs under exactly the rule it always has.
    public func rule(engine: EngineID, connection: String, tool: String) -> ActToolRule {
        guard let ref = ActToolRef(engine: engine, connection: connection, tool: tool) else { return .ask }
        return rule(for: ref)
    }

    /// No rule of the user's and web reads asking: what a call runs under
    /// when the store is not there to read, each kind by its default — as
    /// App's empty overrides and `false` have always meant.
    public static func byDefault(_ engine: EngineID) -> ActToolRuleSet {
        ActToolRuleSet(engine: engine, overrides: [:], webReadsUnasked: false)
    }
}

extension ActToolRulesCodec {
    /// `engine`'s rules as stored: Claude's `[full tool name: rule]`, exactly
    /// `encode(_:)`; ChatGPT's `[connection: [tool: rule]]`. A key of another
    /// engine is left out.
    public static func encode(_ overrides: [ActToolRef.Key: ActToolRule], engine: EngineID) -> [String: Any] {
        switch engine {
        case .claude:
            var flat: [String: ActToolRule] = [:]
            for case let (.claude(tool), rule) in overrides {
                flat[tool] = rule
            }
            return encode(flat)
        case .chatgpt:
            var nested: [String: [String: String]] = [:]
            for case let (.chatgpt(connection, tool), rule) in overrides {
                nested[connection, default: [:]][tool] = rule.rawValue
            }
            return nested
        }
    }

    /// What was stored for `engine`, every entry checked: Claude's exactly as
    /// `decode(_:)` reads it; ChatGPT's a connection that is a name, a tool
    /// that is one of Codex's names (`ActToolRef`), and one of the three
    /// rules — anything else drops that entry, and more than `maxEntries` in
    /// all drops every one.
    public static func decode(_ value: Any?, engine: EngineID) -> [ActToolRef.Key: ActToolRule] {
        switch engine {
        case .claude:
            var keyed: [ActToolRef.Key: ActToolRule] = [:]
            for (tool, rule) in decode(value) {
                keyed[.claude(tool: tool)] = rule
            }
            return keyed
        case .chatgpt:
            guard let connections = value as? [String: Any] else { return [:] }
            var out: [ActToolRef.Key: ActToolRule] = [:]
            var count = 0
            for (connection, tools) in connections {
                guard let tools = tools as? [String: Any] else { continue }
                count += tools.count
                guard count <= maxEntries else { return [:] }
                for (tool, raw) in tools {
                    guard let ref = ActToolRef(engine: .chatgpt, connection: connection, tool: tool),
                          let text = raw as? String, let rule = ActToolRule(rawValue: text)
                    else { continue }
                    out[ref.key] = rule
                }
            }
            return out
        }
    }
}
