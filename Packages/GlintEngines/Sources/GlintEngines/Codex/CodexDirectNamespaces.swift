//  CodexDirectNamespaces.swift — the namespaces an act lists in
//  `features.code_mode.direct_only_tool_namespaces`, as a value (run 707;
//  the owner's decision A of 2026-12-04).
//
//  Nothing on the wire reports the namespace Codex gives an app's tools, so
//  this is a mirror of Codex's own rule, as the act probe mirrors it
//  (`Tools/spike-codex-act.py`'s `rust_trim`, `connector_name_of`,
//  `sanitize_name` and `codex_apps_namespace`, measured on the wire in
//  707-2): a connector's name, trimmed of Unicode White_Space as Rust's
//  `str::trim` does, sanitised to ASCII letters and digits, and prefixed with
//  `mcp__codex_apps__`. `Tools/fixtures/codex-namespace-vectors.json` holds
//  the vectors both read.
//
//  Codex buckets every `codex_apps` connector id by its namespace — Codex's
//  own apps included — and gives every id in a bucket of two or more a hash
//  suffix (codex-mcp/src/tools.rs, `append_namespace_hash_suffix`, 12 hex):
//  a listed namespace would then match nothing. So `plan` buckets every app
//  and leaves out an app of the user's whose namespace is shared, or looks
//  like another bucket's hashed one. It takes no id: the classifier
//  (`CodexActApps`) groups the tools by id and hands in only names.

import Foundation
import GlintCore

public enum CodexDirectNamespaces {
    static let prefix = CodexActWire.CodeMode.namespacePrefix
    /// Codex keeps a namespace of at most 113 bytes whole: 17 for the prefix
    /// and 96 for the name part.
    static let maxNamePart = 96
    /// At most this many apps in one list.
    static let maxCount = 64
    /// Codex's hash suffix: `_` and 12 lowercase hex digits.
    static let hashSuffixDigits = 12

    // MARK: - The list

    /// The direct namespaces as an act's one array flag: non-empty, distinct,
    /// at most `maxCount`, each of the pinned form
    /// (`^mcp__codex_apps__[a-z0-9_]{1,96}$`), kept sorted. Built only by
    /// `plan`, and validated again here, so no value of another form — a
    /// quote, a bracket, a second key — can reach `-c`.
    public struct List: Sendable, Equatable {
        public let namespaces: [String]

        init?(_ namespaces: [String]) {
            guard !namespaces.isEmpty, namespaces.count <= CodexDirectNamespaces.maxCount,
                  Set(namespaces).count == namespaces.count,
                  namespaces.allSatisfy(CodexDirectNamespaces.isPinnedForm)
            else { return nil }
            self.namespaces = namespaces.sorted()
        }
    }

    /// `^mcp__codex_apps__[a-z0-9_]{1,96}$`, by Unicode scalar.
    static func isPinnedForm(_ namespace: String) -> Bool {
        let scalars = Array(namespace.unicodeScalars)
        let head = Array(prefix.unicodeScalars)
        guard scalars.count > head.count, Array(scalars.prefix(head.count)) == head else { return false }
        let part = scalars.dropFirst(head.count)
        guard part.count <= maxNamePart else { return false }
        return part.allSatisfy(isNamePartScalar)
    }

    private static func isNamePartScalar(_ scalar: Unicode.Scalar) -> Bool {
        ("a" ... "z").contains(scalar) || ("0" ... "9").contains(scalar) || scalar == "_"
    }

    // MARK: - Codex's rules, mirrored

    /// Rust's `str::trim`: the Unicode `White_Space` property, from both
    /// ends — U+0085, U+00A0, U+2028 and U+3000 among them, U+200B not.
    /// Never `CharacterSet.whitespacesAndNewlines`, which differs.
    static func rustTrim(_ text: String) -> String {
        let scalars = text.unicodeScalars
        guard let start = scalars.firstIndex(where: { !$0.properties.isWhitespace }),
              let end = scalars.lastIndex(where: { !$0.properties.isWhitespace })
        else { return "" }
        return String(scalars[start ... end])
    }

    /// Codex's `sanitize_slug`, then `-` to `_` (utils/plugins/src/
    /// mcp_connector.rs `sanitize_name`, rust-v0.172.0): every Unicode scalar
    /// an ASCII letter or digit, lowercased, or a `-`; `-` trimmed from both
    /// ends; `app` if nothing is left. Runs are never collapsed, and a
    /// decomposed `é` is two scalars, so two `-`.
    static func sanitize(_ name: String) -> String {
        var slug = ""
        for scalar in name.unicodeScalars {
            if scalar.isASCII, ("a" ... "z").contains(scalar) || ("0" ... "9").contains(scalar) {
                slug.unicodeScalars.append(scalar)
            } else if scalar.isASCII, ("A" ... "Z").contains(scalar) {
                slug.unicodeScalars.append(Unicode.Scalar(scalar.value + 32) ?? scalar)
            } else {
                slug.unicodeScalars.append("-")
            }
        }
        let trimmed = slug.unicodeScalars.drop { $0 == "-" }.reversed().drop { $0 == "-" }.reversed()
        let kept = String(String.UnicodeScalarView(trimmed))
        return (kept.isEmpty ? "app" : kept).replacingOccurrences(of: "-", with: "_")
    }

    /// Codex's `connector_name_of` (rmcp-client/src/rmcp_client.rs
    /// `meta_string`): `_meta.connector_name`, Rust-trimmed, a blank one as
    /// none; else `connector_display_name` the same way. The name Codex
    /// computes a tool's namespace from; the act probe's, unchanged.
    static func connectorName(_ meta: JSONValue?) -> String? {
        for key in [CodexActWire.AppMeta.connectorName, CodexActWire.AppMeta.connectorDisplayName] {
            guard let value = meta?[key]?.stringValue else { continue }
            let trimmed = rustTrim(value)
            if !trimmed.isEmpty { return trimmed }
        }
        return nil
    }

    /// The namespace Codex gives a tool whose connector is named `name`.
    static func namespace(of name: String) -> String { prefix + sanitize(name) }

    /// Whether `namespace` is another bucket's base with Codex's hash suffix
    /// (`_` and 12 lowercase hex digits).
    static func isHashed(_ namespace: String, from bases: some Sequence<String>) -> Bool {
        let scalars = Array(namespace.unicodeScalars)
        let tail = hashSuffixDigits + 1
        guard scalars.count > tail, scalars[scalars.count - tail] == "_" else { return false }
        let digits = scalars.suffix(hashSuffixDigits)
        guard digits.allSatisfy({ ("0" ... "9").contains($0) || ("a" ... "f").contains($0) }) else { return false }
        let head = String(String.UnicodeScalarView(scalars.dropLast(tail)))
        return bases.contains { $0 == head && $0 != namespace }
    }

    // MARK: - The plan

    /// One `codex_apps` connector, by what it may be named — never its id.
    struct App: Sendable, Equatable {
        /// Every name Codex may give it (a tool's `connector_name_of`, a
        /// catalogue override): its id is bucketed under each.
        var candidates: Set<String>
        /// The name it would be offered under, or `nil` when the classifier
        /// left it out (not the user's own, or unsure).
        var offeredName: String?
    }

    /// What an act lists: the namespaces, the connections they offer, and
    /// how many of the user's apps a namespace left out. Never an id.
    struct Plan: Sendable, Equatable {
        /// `nil` when nothing is offered, or when more than `maxCount` would
        /// be (`tooMany`).
        let list: List?
        /// The offered connections' names, sorted.
        let offered: [String]
        /// Per app, in the order given: whether it is offered.
        let verdicts: [Bool]
        /// The user's apps left out by a shared or hash-shaped namespace or
        /// a name part over `maxNamePart`.
        let leftOutByNamespace: Int
        /// More than `maxCount` apps would be offered: the act refuses in its
        /// own words.
        let tooMany: Bool

        static let empty = Plan(list: nil, offered: [], verdicts: [], leftOutByNamespace: 0, tooMany: false)
    }

    /// Buckets every app under every name it may have (Codex's own apps
    /// included), then offers an app of the user's only when its namespace's
    /// bucket holds it alone, no other bucket's hashed form equals it, and
    /// its name part fits. A left-out app only adds its names to the buckets.
    static func plan(_ apps: [App]) -> Plan {
        var buckets: [String: Set<Int>] = [:]
        for (index, app) in apps.enumerated() {
            var names = app.candidates
            if let offered = app.offeredName { names.insert(offered) }
            for name in names { buckets[namespace(of: name), default: []].insert(index) }
        }
        var verdicts = Array(repeating: false, count: apps.count)
        var offered: [(name: String, namespace: String)] = []
        var leftOut = 0
        for (index, app) in apps.enumerated() {
            guard let name = app.offeredName else { continue }
            let space = namespace(of: name)
            let shared = (buckets[space]?.count ?? 0) > 1
            let fits = sanitize(name).unicodeScalars.count <= maxNamePart
            guard !shared, fits, !isHashed(space, from: buckets.keys) else {
                leftOut += 1
                continue
            }
            verdicts[index] = true
            offered.append((name, space))
        }
        guard offered.count <= maxCount else {
            return Plan(list: nil, offered: offered.map(\.name).sorted(), verdicts: verdicts,
                        leftOutByNamespace: leftOut, tooMany: true)
        }
        return Plan(list: List(offered.map(\.namespace)), offered: offered.map(\.name).sorted(), verdicts: verdicts,
                    leftOutByNamespace: leftOut, tooMany: false)
    }
}
