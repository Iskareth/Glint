//  CodexDirectNamespacesTests.swift — the owner's decision A (2026-12-04) as
//  values: Codex's naming rules mirrored (`CodexDirectNamespaces`) and which
//  apps are the user's own (`CodexActApps`), read against the vectors the act
//  probe's tests read too (`Tools/fixtures/codex-namespace-vectors.json`), so
//  the two mirrors cannot drift. Nothing here executes anything.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

enum CodexNamespaceVectors {
    static let url = LocalCaptures.fixturesDirectory.appending(path: "codex-namespace-vectors.json")

    static func load() throws -> JSONValue {
        let text = try String(contentsOf: url, encoding: .utf8)
        guard let value = JSONValue(parsing: text) else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }

    static func section(_ name: String) throws -> [JSONValue] {
        try #require(load()[name]?.arrayValue)
    }

    /// A catalogue vector's tools as `mcpServerStatus/list` lists them.
    static func tools(_ vector: JSONValue) -> [String: JSONValue] {
        var tools: [String: JSONValue] = [:]
        for tool in vector["tools"]?.arrayValue ?? [] {
            guard let key = tool.text("key") else { continue }
            tools[key] = ["name": .string(key), "_meta": tool["_meta"] ?? [:]]
        }
        return tools
    }

    /// Every string leaf of a value's description, for the no-id walk.
    static func strings(in value: Any) -> [String] {
        var out: [String] = []
        func walk(_ any: Any) {
            if let text = any as? String { out.append(text); return }
            let mirror = Mirror(reflecting: any)
            for child in mirror.children { walk(child.value) }
        }
        walk(value)
        return out
    }
}

@Suite("codex direct namespaces: Codex's naming rules, mirrored")
struct CodexDirectNamespacesTests {
    typealias Names = CodexDirectNamespaces

    @Test("sanitize is Codex's sanitize_name by Unicode scalar: the shared vectors")
    func sanitize() throws {
        let vectors = try CodexNamespaceVectors.section("sanitize")
        #expect(vectors.count >= 15)
        for vector in vectors {
            let name = try #require(vector.text("name") ?? (vector["name"] == "" ? "" : nil))
            #expect(Names.sanitize(name) == vector.text("want"), "\(vector)")
        }
        // A decomposed é is two scalars, so two dashes; composed, one.
        #expect(Names.sanitize("Cafe\u{301}x") == "cafe_x")
        #expect(Names.sanitize("Caf\u{E9}x") == "caf_x")
        #expect(Names.sanitize("e\u{301}\u{301}") == "e")
    }

    @Test("rustTrim trims the Unicode White_Space property, never Foundation's set")
    func rustTrim() throws {
        for vector in try CodexNamespaceVectors.section("rustTrim") {
            let text = vector["text"]?.stringValue ?? ""
            #expect(Names.rustTrim(text) == vector["want"]?.stringValue, "\(vector)")
        }
        for scalar in ["\u{85}", "\u{A0}", "\u{2028}", "\u{3000}"] {
            #expect(Names.rustTrim(scalar + "x" + scalar) == "x", "\(scalar.unicodeScalars.first?.value ?? 0)")
        }
        #expect(Names.rustTrim("\u{200B}x") == "\u{200B}x")
    }

    @Test("connectorName is the probe's connector_name_of: the name, else the display name, trimmed")
    func connectorName() throws {
        for vector in try CodexNamespaceVectors.section("connectorName") {
            #expect(Names.connectorName(vector["meta"]) == vector["want"]?.stringValue, "\(vector)")
        }
    }

    @Test("the list takes only the pinned form: distinct, at most 64, sorted, nothing that could break out")
    func theListIsPinned() {
        let good = Names.List(["mcp__codex_apps__notion", "mcp__codex_apps__linear"])
        #expect(good?.namespaces == ["mcp__codex_apps__linear", "mcp__codex_apps__notion"])
        #expect(Names.List(["mcp__codex_apps__" + String(repeating: "a", count: 96)]) != nil)
        let bad: [[String]] = [
            [], ["mcp__codex_apps__linear", "mcp__codex_apps__linear"], ["codex_apps__linear"],
            ["mcp__codex_apps__Linear"], ["mcp__codex_apps__"], ["mcp__codex_apps__" + String(repeating: "a", count: 97)],
            [#"mcp__codex_apps__a","b"#], ["mcp__codex_apps__a]"], ["mcp__codex_apps__a\n"], ["mcp__codex_apps__a b"],
            ["mcp__other__linear"], ["mcp__codex_apps__l\u{131}near"], ["mcp__codex_apps__a-b"],
        ]
        for list in bad {
            #expect(Names.List(list) == nil, "\(list)")
        }
        let many = (0 ..< 65).map { "mcp__codex_apps__app\($0)" }
        #expect(Names.List(Array(many.prefix(64))) != nil)
        #expect(Names.List(many) == nil)
    }

    @Test("plan buckets every app, built-ins too: a shared or hash-shaped namespace leaves the user's app out")
    func planLeavesCollisionsOut() {
        func app(_ names: Set<String>, offered: String? = nil) -> Names.App {
            Names.App(candidates: names, offeredName: offered)
        }
        // Two of the user's apps whose names sanitise alike: both out.
        let twins = Names.plan([app(["Linear"], offered: "Linear"), app(["Linear."], offered: "Linear."),
                                app(["Notion"], offered: "Notion")])
        #expect(twins.list?.namespaces == ["mcp__codex_apps__notion"])
        #expect(twins.verdicts == [false, false, true] && twins.leftOutByNamespace == 2 && !twins.tooMany)
        // The user's app beside a left-out built-in of the same namespace.
        let builtIn = Names.plan([app(["Search Service"]), app(["Search-Service"], offered: "Search-Service")])
        #expect(builtIn.list == nil && builtIn.offered.isEmpty && builtIn.leftOutByNamespace == 1)
        // A left-out app's every name joins the buckets.
        let override = Names.plan([app(["Linear", "Notion"]), app(["Notion"], offered: "Notion")])
        #expect(override.list == nil && override.leftOutByNamespace == 1)
        // Shaped like another bucket's hashed namespace.
        let hashed = Names.plan([app(["Linear"], offered: "Linear"),
                                 app(["Linear 0123456789ab"], offered: "Linear 0123456789ab")])
        #expect(hashed.list?.namespaces == ["mcp__codex_apps__linear"] && hashed.leftOutByNamespace == 1)
        let notHex = Names.plan([app(["Linear"], offered: "Linear"),
                                 app(["Linear 0123456789xy"], offered: "Linear 0123456789xy")])
        #expect(notHex.list?.namespaces.count == 2)
        // A name part over 96 is left out; exactly 96 is offered.
        let long = String(repeating: "a", count: 97)
        let longPlan = Names.plan([app([long], offered: long), app(["Linear"], offered: "Linear")])
        #expect(longPlan.list?.namespaces == ["mcp__codex_apps__linear"] && longPlan.leftOutByNamespace == 1)
        // No app of the user's: nothing listed.
        #expect(Names.plan([app(["Pets"]), app(["Search Service"])]) == Names.Plan(
            list: nil, offered: [], verdicts: [false, false], leftOutByNamespace: 0, tooMany: false
        ))
        #expect(Names.plan([]) == .empty)
    }

    @Test("more than 64 of the user's apps: no list, and the act refuses in its own words")
    func tooMany() {
        let apps = (0 ..< 65).map { Names.App(candidates: ["App \($0)"], offeredName: "App \($0)") }
        let plan = Names.plan(apps)
        #expect(plan.tooMany && plan.list == nil && plan.offered.count == 65)
        #expect(Names.plan(Array(apps.prefix(64))).list?.namespaces.count == 64)
        let refusal = CodexActSession.directRefusal(plan, offered: plan.offered,
                                                    scope: ActChatGPTScope(connections: [], rules: .byDefault(.chatgpt)))
        #expect(refusal == .unexpectedSetup("more of your apps are connected to ChatGPT than Glint can offer at once"))
    }
}

@Suite("codex act apps: which apps are the user's own (decision A)")
struct CodexActAppsTests {
    @Test("every catalogue vector: offered, the direct list and the left-out counts")
    func theVectors() throws {
        let vectors = try CodexNamespaceVectors.section("catalogues")
        #expect(vectors.count >= 30)
        for vector in vectors {
            let label = vector.text("label") ?? "?"
            let want = try #require(vector["want"])
            let outcome = CodexActApps.split(tools: CodexNamespaceVectors.tools(vector),
                                             toolListMeta: vector["toolListMeta"])
            if want["connectorless"] == .bool(true) {
                #expect(outcome == .connectorless, "\(label)")
                continue
            }
            guard case let .split(split) = outcome else {
                Issue.record("\(label): \(outcome)")
                continue
            }
            let offered = (want["offered"]?.arrayValue ?? []).compactMap(\.stringValue)
            #expect(split.offeredConnections == offered, "\(label)")
            #expect(split.direct.offered == offered, "\(label)")
            if let namespaces = want["namespaces"] {
                #expect(split.direct.list.map { JSONValue.array($0.namespaces.map(JSONValue.string)) } ?? .null
                    == namespaces, "\(label)")
            } else {
                #expect(split.direct.list?.namespaces
                    == (offered.isEmpty ? nil : offered.map { "mcp__codex_apps__" + CodexDirectNamespaces.sanitize($0) }
                        .sorted()), "\(label)")
            }
            if case let .int(count)? = want["leftOutApps"] {
                #expect(split.leftOutApps == Int(count), "\(label)")
            }
            if case let .int(count)? = want["leftOutByNamespace"] {
                #expect(split.direct.leftOutByNamespace == Int(count), "\(label)")
            }
            // Only offered apps' tools are offered, each under its one name.
            for (key, connection) in split.connectionOf {
                #expect(offered.contains(connection) && split.offeredToolKeys.contains(key), "\(label)")
            }
            #expect(split.signature.tools.count == split.tools, "\(label)")
        }
    }

    @Test("each marker alone leaves an otherwise passing app out")
    func eachMarkerAlone() {
        func meta(_ edit: (inout [String: JSONValue]) -> Void) -> [String: JSONValue] {
            var members: [String: JSONValue] = ["connector_id": "id-helper", "connector_name": "Helper",
                                                "link_id": "link-helper"]
            edit(&members)
            return ["helper_tool": ["name": "helper_tool", "_meta": .object(members)]]
        }
        let passing = CodexActApps.split(tools: meta { _ in }, toolListMeta: nil)
        guard case let .split(base) = passing else {
            Issue.record("\(passing)")
            return
        }
        #expect(base.offeredConnections == ["Helper"])
        let markers: [(String, (inout [String: JSONValue]) -> Void)] = [
            ("an OpenAI id", { $0["connector_id"] = "connector_openai_helper" }),
            ("an implicit link", { $0["link_id"] = "implicit_link::helper" }),
            ("no link", { $0["link_id"] = nil }),
            ("a blank link", { $0["link_id"] = "  " }),
            ("a numeric link", { $0["link_id"] = 7 }),
            ("requires an explicit link", { $0["_codex_apps"] = ["requires_explicit_link_id": true] }),
            ("requires one, not plainly false", { $0["_codex_apps"] = ["requires_explicit_link_id": 0] }),
            ("a synthetic link", { $0["_codex_apps"] = ["synthetic_link": true] }),
            ("markers not an object", { $0["_codex_apps"] = ["synthetic_link"] }),
            ("no name", { $0["connector_name"] = nil }),
            ("a blank name", { $0["connector_name"] = " " }),
        ]
        for (label, edit) in markers {
            guard case let .split(split) = CodexActApps.split(tools: meta(edit), toolListMeta: nil) else {
                Issue.record("\(label)")
                continue
            }
            #expect(split.offeredConnections.isEmpty && split.direct.list == nil, "\(label)")
            #expect(split.leftOutApps == 1 && split.connectionOf.isEmpty, "\(label)")
        }
        for name in ["Codex Document Control", "Pets", "Plugin Management", "Safety Settings", "Search Service",
                     "SEARCH-SERVICE", " pets "]
        {
            guard case let .split(split) = CodexActApps.split(tools: meta { $0["connector_name"] = .string(name) },
                                                              toolListMeta: nil)
            else { continue }
            #expect(split.offeredConnections.isEmpty, "\(name)")
        }
        // Mixed links across one app's tools.
        let mixed: [String: JSONValue] = [
            "a": ["name": "a", "_meta": ["connector_id": "id-h", "connector_name": "Helper", "link_id": "link-1"]],
            "b": ["name": "b", "_meta": ["connector_id": "id-h", "connector_name": "Helper", "link_id": "link-2"]],
        ]
        guard case let .split(split) = CodexActApps.split(tools: mixed, toolListMeta: nil) else {
            Issue.record("mixed")
            return
        }
        #expect(split.offeredConnections.isEmpty)
        // One tool's link explicit and another's missing, blank or the
        // service's own: one bad link leaves the whole app out.
        for other: JSONValue? in [nil, "  ", "implicit_link::h", 7] {
            var second: [String: JSONValue] = ["connector_id": "id-h", "connector_name": "Helper"]
            second["link_id"] = other
            let partly: [String: JSONValue] = [
                "a": ["name": "a", "_meta": ["connector_id": "id-h", "connector_name": "Helper", "link_id": "link-1"]],
                "b": ["name": "b", "_meta": .object(second)],
            ]
            guard case let .split(partial) = CodexActApps.split(tools: partly, toolListMeta: nil) else {
                Issue.record("partly linked: \(String(describing: other))")
                continue
            }
            #expect(partial.offeredConnections.isEmpty && partial.leftOutApps == 1, "\(String(describing: other))")
        }
        // A tool with no id is still the must-stop.
        #expect(CodexActApps.split(tools: meta { $0["connector_id"] = nil }, toolListMeta: nil) == .connectorless)
    }

    @Test("no id or link survives the split: a walk over everything it returns finds none")
    func noIDSurvives() throws {
        for vector in try CodexNamespaceVectors.section("catalogues") {
            guard case let .split(split) = CodexActApps.split(tools: CodexNamespaceVectors.tools(vector),
                                                              toolListMeta: vector["toolListMeta"])
            else { continue }
            var planted: Set<String> = []
            for tool in vector["tools"]?.arrayValue ?? [] {
                for key in ["connector_id", "link_id"] {
                    if let text = tool["_meta"]?[key]?.stringValue {
                        planted.insert(text)
                        planted.insert(CodexDirectNamespaces.rustTrim(text))
                    }
                }
            }
            planted.remove("")
            let held = CodexNamespaceVectors.strings(in: split) + [String(describing: split)]
            for id in planted {
                #expect(!held.contains { $0 == id || $0.contains(id) }, "\(vector.text("label") ?? "?"): \(id)")
            }
        }
    }

    @Test("the five names 705 measured are pinned by their sanitised form, an extra AND only")
    func theFiveNames() {
        #expect(CodexActApps.codexOwnApps0172 == [
            "codex_document_control", "pets", "plugin_management", "safety_settings", "search_service",
        ])
        for name in CodexActApps.codexOwnApps0172 {
            #expect(CodexDirectNamespaces.sanitize(name) == name)
        }
    }
}
