//  CodexActApps.swift — which `codex_apps` apps are the user's own: the one
//  place decision A is decided (the owner, 2026-12-04).
//
//  A ChatGPT act offers all the user's own connected apps as direct tools,
//  and Codex's built-in apps never: never in the direct list, never a
//  connection the user can name or set a rule for. Codex's source has no
//  list of the built-ins (the hosted `codex_apps` server serves them), so an
//  app counts as the user's own only when every positive marker says so, and
//  unsure means left out — the user's app then unreachable, never a built-in
//  made reachable:
//
//  1. every tool carries a connector id, and every tool's Rust-trimmed
//     `connector_name` is the same non-empty name (the name the catalogue,
//     the scope, the rules and gate 0c all use); a catalogue override that
//     names it otherwise leaves it out;
//  2. its id, raw or trimmed, does not start with `connector_openai_`;
//  3. every tool carries one and the same account link, non-blank and not
//     an `implicit_link::` one the service made;
//  4. Codex's own `_codex_apps` markers (`requires_explicit_link_id`,
//     `synthetic_link`) are absent or exactly `false`;
//  5. its name, sanitised, is not one of the five 705 measured as Codex's own
//     at 0.172.0 — an extra AND, never the rule alone.
//
//  Then `CodexDirectNamespaces.plan` buckets every app, built-ins included,
//  and leaves out an app whose namespace would collide. A connector id is
//  read only here, compared as a local, and never returned, logged or kept;
//  so is a link. A value the tests hold (CLAUDE.md pattern 2): the session
//  only runs it.

import Foundation
import GlintCore

enum CodexActApps {
    /// The five apps 705 (2026-11-29, Codex 0.172.0, a Free personal
    /// account) listed as Codex's own, by sanitised name: Codex Document
    /// Control, Pets, Plugin Management, Safety Settings and Search Service.
    /// Version-pinned and fails open alone, so it is only ever an extra AND.
    static let codexOwnApps0172: Set<String> = [
        "codex_document_control", "pets", "plugin_management", "safety_settings", "search_service",
    ]

    /// One tool's place in the start's comparison: the namespace Codex gives
    /// it and whether it is offered. Never an id.
    struct Entry: Sendable, Equatable {
        let namespace: String
        let offered: Bool
        /// The connection it is offered under, when it is.
        let connection: String?
    }

    /// What the process that takes the turns must list exactly as the one
    /// the direct list was computed from: every `codex_apps` tool key, its
    /// namespace and whether it is offered.
    struct Signature: Sendable, Equatable {
        let tools: [String: Entry]
    }

    /// The listing, split. Ids are gone.
    struct Split: Sendable, Equatable {
        /// The user's own apps' tools: the only ones the act's catalogue
        /// holds.
        let offeredToolKeys: Set<String>
        /// Each offered tool's connection, by tool key.
        let connectionOf: [String: String]
        /// The offered connections, sorted.
        let offeredConnections: [String]
        /// Apps left out: Codex's own, unsure, or a colliding namespace.
        let leftOutApps: Int
        let tools: Int
        let direct: CodexDirectNamespaces.Plan
        let signature: Signature
        /// Whether the catalogue's `openai/apps` override was present in a
        /// shape Glint cannot read: logged, never trusted.
        let overrideUnread: Bool
    }

    enum Outcome: Sendable, Equatable {
        case split(Split)
        /// A tool with no connector id: Codex would not ask about it (A3,
        /// XA-5, T42 (1)). A must-stop, as before decision A.
        case connectorless
    }

    /// One connector's tools, grouped by the Rust-trimmed id. The id is the
    /// dictionary key in `split` and never leaves it.
    private struct Group {
        var keys: [String] = []
        var idIsFirstParty = false
        var names: [String?] = []
        var codexNames: Set<String> = []
        var links: Set<String> = []
        var linkRefused = false
        var markersRefused = false
    }

    /// `mcpServerStatus/list`'s `codex_apps` tools and its `toolListMeta`,
    /// split into the user's own apps and the rest.
    static func split(tools: [String: JSONValue], toolListMeta: JSONValue?) -> Outcome {
        let overrides = listOverrides(toolListMeta)
        var groups: [String: Group] = [:]
        var perTool: [String: (id: String, namespace: String)] = [:]
        for (key, tool) in tools {
            let meta = tool["_meta"]
            guard let raw = meta?[CodexActWire.AppMeta.connectorID]?.stringValue else { return .connectorless }
            let id = CodexDirectNamespaces.rustTrim(raw)
            guard !id.isEmpty else { return .connectorless }
            var group = groups[id] ?? Group()
            group.keys.append(key)
            if startsFirstParty(raw) || startsFirstParty(id) { group.idIsFirstParty = true }
            let name = meta?[CodexActWire.AppMeta.connectorName]?.stringValue.map(CodexDirectNamespaces.rustTrim)
            group.names.append(name.flatMap { $0.isEmpty ? nil : $0 })
            let codexName = CodexDirectNamespaces.connectorName(meta)
            if let codexName { group.codexNames.insert(codexName) }
            switch link(meta) {
            case let .some(value): group.links.insert(value)
            case .none: group.linkRefused = true
            }
            if !markersPlainlyFalse(meta) { group.markersRefused = true }
            groups[id] = group
            perTool[key] = (id, codexName.map(CodexDirectNamespaces.namespace(of:)) ?? "mcp__codex_apps")
        }
        let ids = groups.keys.sorted()
        var apps: [CodexDirectNamespaces.App] = []
        for id in ids {
            guard let group = groups[id] else { continue }
            var candidates = group.codexNames
            let overridden = overrides.names[id] ?? []
            candidates.formUnion(overridden)
            var offered: String?
            let names = Set(group.names.compactMap { $0 })
            if !group.names.contains(nil), names.count == 1, let name = names.first,
               overridden.isEmpty || overridden == [name],
               !group.idIsFirstParty, !group.linkRefused, group.links.count == 1, !group.markersRefused,
               !codexOwnApps0172.contains(CodexDirectNamespaces.sanitize(name))
            {
                offered = name
            }
            apps.append(CodexDirectNamespaces.App(candidates: candidates, offeredName: offered))
        }
        let plan = CodexDirectNamespaces.plan(apps)
        var offeredByID: [String: String] = [:]
        for (index, id) in ids.enumerated() where index < plan.verdicts.count && plan.verdicts[index] {
            if let name = apps[index].offeredName { offeredByID[id] = name }
        }
        var connectionOf: [String: String] = [:]
        var entries: [String: Entry] = [:]
        for (key, facts) in perTool {
            let connection = offeredByID[facts.id]
            if let connection { connectionOf[key] = connection }
            entries[key] = Entry(namespace: connection.map(CodexDirectNamespaces.namespace(of:)) ?? facts.namespace,
                                 offered: connection != nil, connection: connection)
        }
        return .split(Split(
            offeredToolKeys: Set(connectionOf.keys), connectionOf: connectionOf,
            offeredConnections: Array(Set(offeredByID.values)).sorted(),
            leftOutApps: ids.count - offeredByID.count, tools: tools.count, direct: plan,
            signature: Signature(tools: entries), overrideUnread: overrides.unread
        ))
    }

    /// Whether an id names OpenAI's first-party connectors, in any case.
    private static func startsFirstParty(_ id: String) -> Bool {
        id.lowercased().hasPrefix(CodexActWire.AppMeta.firstPartyIDPrefix)
    }

    /// A tool's account link, Rust-trimmed: `nil` when it is missing, not a
    /// string, blank, or one the service made (`implicit_link::`, raw or
    /// trimmed, in any case).
    private static func link(_ meta: JSONValue?) -> String? {
        guard let raw = meta?[CodexActWire.AppMeta.linkID]?.stringValue else { return nil }
        let trimmed = CodexDirectNamespaces.rustTrim(raw)
        let implicit = CodexActWire.AppMeta.implicitLinkPrefix
        guard !trimmed.isEmpty, !raw.lowercased().hasPrefix(implicit), !trimmed.lowercased().hasPrefix(implicit)
        else { return nil }
        return trimmed
    }

    /// `_meta._codex_apps`: absent, or an object whose two markers are each
    /// absent or exactly `false`. Anything else counts as set.
    private static func markersPlainlyFalse(_ meta: JSONValue?) -> Bool {
        guard let markers = meta?[CodexActWire.AppMeta.codexApps] else { return true }
        guard let members = markers.objectValue else { return false }
        for key in [CodexActWire.AppMeta.requiresExplicitLinkID, CodexActWire.AppMeta.syntheticLink] {
            if let value = members[key], value != .bool(false) { return false }
        }
        return true
    }

    /// The catalogue's `openai/apps` names by Rust-trimmed connector id, read
    /// from an array of `{connectorId, connectorName}` objects. Codex writes
    /// them into each tool's `connector_name` already, so they only ever
    /// leave an app out (a name that disagrees) and add names to its bucket.
    /// Any other shape is `unread`: logged, never trusted.
    private static func listOverrides(_ meta: JSONValue?) -> (names: [String: Set<String>], unread: Bool) {
        guard let entry = meta?[CodexActWire.AppMeta.listMetaApps], !entry.isNull else { return ([:], false) }
        guard let entries = entry.arrayValue else { return ([:], true) }
        var names: [String: Set<String>] = [:]
        var unread = false
        for item in entries {
            guard let raw = item[CodexActWire.AppMeta.listMetaConnectorID]?.stringValue,
                  let rawName = item[CodexActWire.AppMeta.listMetaConnectorName]?.stringValue
            else {
                unread = true
                continue
            }
            let id = CodexDirectNamespaces.rustTrim(raw)
            let name = CodexDirectNamespaces.rustTrim(rawName)
            guard !id.isEmpty, !name.isEmpty else { continue }
            names[id, default: []].insert(name)
        }
        return (names, unread)
    }
}
