//  CodexActWireTests.swift — the ChatGPT act path's wire words, held three
//  ways: the Swift constants to `Tools/fixtures/codex-act-wire.json` (either
//  changed alone fails), every key set and method to the pinned 0.172.0
//  schema, and every word to the act probe and its fake, which the owner's
//  paid checks and the act tests run. Plus the one safety rule that lives
//  here: Glint sends only Allow or Cancel, and no product source names a
//  remembering label (M6). Nothing here executes anything.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

enum CodexActWireFixture {
    static let url = LocalCaptures.fixturesDirectory.appending(path: "codex-act-wire.json")

    static func load() throws -> [String: JSONValue] {
        let text = try String(contentsOf: url, encoding: .utf8)
        guard let members = JSONValue(parsing: text)?.objectValue else { throw CocoaError(.fileReadCorruptFile) }
        return members
    }

    /// The two labels Codex offers only in auto mode, written out again
    /// rather than read from the fixture, so a label dropped from it fails
    /// here. They are never sent and no product source may name them.
    static let rememberingLabels = ["Allow for this session", "Allow and don't ask me again"]

    /// The members that only explain; every other member is a word.
    static let documentation: Set<String> = ["about", "sources"]

    static func sorted(_ set: Set<String>) -> JSONValue { .array(set.sorted().map(JSONValue.string)) }
    static func strings(_ list: [String]) -> JSONValue { .array(list.map(JSONValue.string)) }

    /// The fixture's words as the Swift constants say they read: sets
    /// sorted, lists in order, an unmeasured value null.
    static var expected: [String: JSONValue] {
        typealias Wire = CodexActWire
        return [
            "codexVersion": .string(Wire.codexVersion),
            "appsServer": .string(Wire.appsServer),
            "approval": [
                "method": .string(Wire.Approval.method),
                "questionIdPrefix": .string(Wire.Approval.questionIDPrefix),
                "questionHeader": .string(Wire.Approval.questionHeader),
                "labels": ["sent": strings(Wire.Approval.sentLabels), "remembering": strings(rememberingLabels)],
                "requestKeys": sorted(Wire.Approval.requestKeys),
                "requiredRequestKeys": sorted(Wire.Approval.requiredRequestKeys),
                "questionKeys": sorted(Wire.Approval.questionKeys),
                "optionKeys": sorted(Wire.Approval.optionKeys),
            ],
            "item": [
                "type": .string(Wire.Item.type),
                "progressMethod": .string(Wire.Item.progressMethod),
                "keys": sorted(Wire.Item.keys),
                "requiredKeys": sorted(Wire.Item.requiredKeys),
                "appContextKeys": sorted(Wire.Item.appContextKeys),
                "statuses": sorted(Wire.Item.statuses),
            ],
            "ended": [
                "cancelText": .string(Wire.Ended.cancelText),
                "preDispatchTexts": sorted(Wire.Ended.preDispatchTexts),
            ],
            "resources": [
                "tools": sorted(Wire.Resources.tools),
                "listTools": sorted(Wire.Resources.listTools),
                "serverArgument": .string(Wire.Resources.serverArgument),
                "unnamedListServer": .string(Wire.Resources.unnamedListServer),
            ],
            "steer": [
                "method": .string(Wire.Steer.method),
                "requiredParams": sorted(Wire.Steer.requiredParams),
                "notSteerable": .string(Wire.Steer.notSteerable),
            ],
            "catalogueSignals": [
                "appListUpdated": .string(Wire.CatalogueSignal.appListUpdated),
                "startupStatusUpdated": .string(Wire.CatalogueSignal.startupStatusUpdated),
                "ready": .string(Wire.CatalogueSignal.ready),
                "toolListMeta": .string(Wire.CatalogueSignal.toolListMeta),
            ],
            "toolMeta": [
                "connectorName": .string(Wire.ToolMeta.connectorName),
                "connectorId": .string(Wire.ToolMeta.connectorID),
            ],
            "fileParams": [
                "metaKey": .string(Wire.FileParams.metaKey),
                "descriptionMarker": .string(Wire.FileParams.descriptionMarker),
            ],
            "codeMode": [
                "enabledKey": .string(Wire.CodeMode.enabledKey),
                "directNamespacesKey": .string(Wire.CodeMode.directNamespacesKey),
                "namespacePrefix": .string(Wire.CodeMode.namespacePrefix),
                "namePartPattern": .string(Wire.CodeMode.namePartPattern),
                "tableKeys": sorted(Wire.CodeMode.tableKeys),
            ],
            "notices": [
                "codeModeUnavailablePrefix": .string(Wire.Notices.codeModeUnavailablePrefix),
                "codeModeUnavailableLabel": .string(Wire.Notices.codeModeUnavailableLabel),
            ],
            "appMeta": [
                "connectorId": .string(Wire.AppMeta.connectorID),
                "connectorName": .string(Wire.AppMeta.connectorName),
                "connectorDisplayName": .string(Wire.AppMeta.connectorDisplayName),
                "linkId": .string(Wire.AppMeta.linkID),
                "codexApps": .string(Wire.AppMeta.codexApps),
                "requiresExplicitLinkId": .string(Wire.AppMeta.requiresExplicitLinkID),
                "syntheticLink": .string(Wire.AppMeta.syntheticLink),
                "listMetaApps": .string(Wire.AppMeta.listMetaApps),
                "listMetaConnectorId": .string(Wire.AppMeta.listMetaConnectorID),
                "listMetaConnectorName": .string(Wire.AppMeta.listMetaConnectorName),
                "implicitLinkPrefix": .string(Wire.AppMeta.implicitLinkPrefix),
                "firstPartyIdPrefix": .string(Wire.AppMeta.firstPartyIDPrefix),
            ],
            "measured": [
                "707": ["itemKeyOrder": Wire.Measured.itemKeyOrder.map(strings) ?? .null],
                "708": ["requestKeys": Wire.Measured.requestKeys.map(sorted) ?? .null],
                "709": ["cancelText": Wire.Measured.cancelText.map(JSONValue.string) ?? .null],
            ],
        ]
    }
}

/// The pinned 0.172.0 schema, read as JSON (`Tools/fixtures/codex-schema/
/// 0.172.0/`, pinned by its `SHA256SUMS`).
enum CodexActSchema {
    static let folder = LocalCaptures.fixturesDirectory.appending(path: "codex-schema").appending(path: "0.172.0")

    static func file(_ path: String) throws -> JSONValue {
        let text = try String(contentsOf: folder.appending(path: path), encoding: .utf8)
        guard let value = JSONValue(parsing: text) else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }

    static func propertyNames(_ object: JSONValue?) -> Set<String> {
        Set(object?["properties"]?.objectValue.map { Array($0.keys) } ?? [])
    }

    static func required(_ object: JSONValue?) -> Set<String> {
        Set((object?["required"]?.arrayValue ?? []).compactMap(\.stringValue))
    }

    /// A method union (`ServerRequest.json`, `ClientRequest.json`,
    /// `ServerNotification.json`): each method, with the name of the
    /// definition its params refer to.
    static func methods(_ path: String) throws -> [String: String] {
        var methods: [String: String] = [:]
        for entry in try file(path)["oneOf"]?.arrayValue ?? [] {
            guard let method = entry["properties"]?["method"]?["enum"]?.arrayValue?.first?.stringValue else { continue }
            let reference = entry["properties"]?["params"]?["$ref"]?.stringValue ?? ""
            methods[method] = reference.components(separatedBy: "/").last ?? ""
        }
        return methods
    }

    /// Whether any object anywhere in `value` requires exactly `key`: how a
    /// `CodexErrorInfo` variant is written.
    static func hasVariant(_ key: String, in value: JSONValue) -> Bool {
        switch value {
        case let .object(members):
            if members["required"] == [.string(key)], members["properties"]?[key] != nil { return true }
            return members.values.contains { hasVariant(key, in: $0) }
        case let .array(values):
            return values.contains { hasVariant(key, in: $0) }
        default:
            return false
        }
    }
}

@Suite("codex act wire")
struct CodexActWireTests {
    // MARK: - The fixture is the Swift

    @Test("the fixture holds exactly the Swift constants' words, and documents every section")
    func theFixtureIsTheSwift() throws {
        let members = try CodexActWireFixture.load()
        let words = members.filter { !CodexActWireFixture.documentation.contains($0.key) }
        let expected = CodexActWireFixture.expected
        #expect(Set(words.keys) == Set(expected.keys), "a section only one of the two has")
        for (section, value) in expected {
            #expect(words[section] == value, "\(section)")
        }
        let sources = try #require(members["sources"]?.objectValue)
        #expect(Set(sources.keys) == Set(expected.keys).subtracting(["codexVersion", "measured"]),
                "every section says where its words come from")
        #expect(sources.values.allSatisfy { !($0.stringValue ?? "").isEmpty })
        let about = members["about"]?.arrayValue ?? []
        #expect(about.count > 0)
    }

    @Test("names and keys only: no address, no account, no id shape anywhere in the fixture")
    func theFixtureIsScrubbed() throws {
        var leaves: [String] = []
        func collect(_ value: JSONValue) {
            switch value {
            case let .string(text): leaves.append(text)
            case let .array(values): values.forEach(collect)
            case let .object(members): members.forEach { leaves.append($0.key); collect($0.value) }
            default: break
            }
        }
        try CodexActWireFixture.load().forEach { leaves.append($0.key); collect($0.value) }
        #expect(leaves.count > 100)
        for text in leaves {
            #expect(!text.contains("://"), "\(text)")
            #expect(!text.contains("@"), "\(text)")
            #expect(!text.contains("/Users/"), "\(text)")
            #expect(text.range(of: "[0-9A-Fa-f]{12,}", options: .regularExpression) == nil, "\(text)")
            #expect(text.range(of: "(connector|link|acct|asdk)[_-][A-Za-z0-9]*[0-9][A-Za-z0-9]*",
                               options: .regularExpression) == nil, "\(text)")
        }
    }

    // MARK: - Only Allow or Cancel (M6)

    @Test("Glint sends only Allow or Cancel, and no product source names a remembering label")
    func onlyAllowAndCancelAreEverSent() throws {
        #expect(CodexActWire.Approval.sentLabels == ["Allow", "Cancel"])
        #expect(CodexActWire.Approval.Answer.allCases.map(\.rawValue) == ["Allow", "Cancel"])
        let labels = try #require(CodexActWireFixture.load()["approval"]?["labels"])
        let remembering = (labels["remembering"]?.arrayValue ?? []).compactMap(\.stringValue)
        #expect(remembering == CodexActWireFixture.rememberingLabels)
        #expect(Set(remembering).isDisjoint(with: CodexActWire.Approval.sentLabels))

        let sources = ProductSources.swiftFiles()
        #expect(sources.count > 100, "the product sources were not found")
        #expect(sources.contains { $0.lastPathComponent == "CodexActWire.swift" })
        for file in sources {
            let text = try String(contentsOf: file, encoding: .utf8)
            for label in CodexActWireFixture.rememberingLabels {
                #expect(!text.contains(label), "\(file.lastPathComponent) names \(label)")
            }
        }
    }

    @Test("the answer is the schema's shape, keyed by the question, holding the one label")
    func theAnswer() throws {
        let questionID = CodexActWire.Approval.questionID(itemID: "call_1")
        #expect(questionID == "mcp_tool_call_approval_call_1")
        #expect(CodexActWire.Approval.result(.allow, questionID: questionID)
            == ["answers": ["mcp_tool_call_approval_call_1": ["answers": ["Allow"]]]])
        #expect(CodexActWire.Approval.result(.cancel, questionID: questionID).encoded()
            == #"{"answers":{"mcp_tool_call_approval_call_1":{"answers":["Cancel"]}}}"#)

        let response = try CodexActSchema.file("ToolRequestUserInputResponse.json")
        #expect(CodexActSchema.required(response) == ["answers"])
        #expect(response["properties"]?["answers"]?["additionalProperties"]?["$ref"]
            == "#/definitions/ToolRequestUserInputAnswer")
        let answer = response["definitions"]?["ToolRequestUserInputAnswer"]
        #expect(CodexActSchema.required(answer) == ["answers"])
        #expect(CodexActSchema.propertyNames(answer) == ["answers"])
        #expect(answer?["properties"]?["answers"]?["items"]?["type"] == "string")
    }

    // MARK: - The pinned schema

    @Test("the approval request's key sets are the pinned 0.172.0 schema's")
    func theRequestIsTheSchemas() throws {
        let params = try CodexActSchema.file("ToolRequestUserInputParams.json")
        #expect(CodexActSchema.propertyNames(params) == CodexActWire.Approval.requestKeys)
        #expect(CodexActSchema.required(params) == CodexActWire.Approval.requiredRequestKeys)
        let question = params["definitions"]?["ToolRequestUserInputQuestion"]
        #expect(CodexActSchema.propertyNames(question) == CodexActWire.Approval.questionKeys)
        let option = params["definitions"]?["ToolRequestUserInputOption"]
        #expect(CodexActSchema.propertyNames(option) == CodexActWire.Approval.optionKeys)
        #expect(try CodexActSchema.methods("ServerRequest.json")[CodexActWire.Approval.method]
            == "ToolRequestUserInputParams")
    }

    @Test("the app call's item is the pinned 0.172.0 schema's mcpToolCall")
    func theItemIsTheSchemas() throws {
        let started = try CodexActSchema.file("v2/ItemStartedNotification.json")
        let variants = started["definitions"]?["ThreadItem"]?["oneOf"]?.arrayValue ?? []
        let item = variants.first { $0["properties"]?["type"]?["enum"] == [.string(CodexActWire.Item.type)] }
        #expect(item != nil, "no mcpToolCall variant")
        #expect(CodexActSchema.propertyNames(item) == CodexActWire.Item.keys)
        #expect(CodexActSchema.required(item) == CodexActWire.Item.requiredKeys)
        let definitions = started["definitions"]
        #expect(CodexActSchema.propertyNames(definitions?["McpToolCallAppContext"]) == CodexActWire.Item.appContextKeys)
        let statuses = (definitions?["McpToolCallStatus"]?["enum"]?.arrayValue ?? []).compactMap(\.stringValue)
        #expect(Set(statuses) == CodexActWire.Item.statuses)
        #expect(try CodexActSchema.methods("ServerNotification.json")[CodexActWire.Item.progressMethod]
            == "McpToolCallProgressNotification")
    }

    @Test("steering and the catalogue signals are the pinned 0.172.0 schema's")
    func steerAndSignalsAreTheSchemas() throws {
        #expect(try CodexActSchema.methods("ClientRequest.json")[CodexActWire.Steer.method] == "TurnSteerParams")
        #expect(try CodexActSchema.required(CodexActSchema.file("v2/TurnSteerParams.json"))
            == CodexActWire.Steer.requiredParams)
        let notifications = try CodexActSchema.file("ServerNotification.json")
        #expect(CodexActSchema.hasVariant(CodexActWire.Steer.notSteerable, in: notifications),
                "no CodexErrorInfo variant activeTurnNotSteerable")

        let methods = try CodexActSchema.methods("ServerNotification.json")
        #expect(methods[CodexActWire.CatalogueSignal.appListUpdated] == "AppListUpdatedNotification")
        #expect(methods[CodexActWire.CatalogueSignal.startupStatusUpdated] == "McpServerStatusUpdatedNotification")
        let startup = try CodexActSchema.file("v2/McpServerStatusUpdatedNotification.json")
        let states = (startup["definitions"]?["McpServerStartupState"]?["enum"]?.arrayValue ?? [])
            .compactMap(\.stringValue)
        #expect(states.contains(CodexActWire.CatalogueSignal.ready))
        let status = try CodexActSchema.file("v2/ListMcpServerStatusResponse.json")["definitions"]?["McpServerStatus"]
        #expect(CodexActSchema.propertyNames(status).contains(CodexActWire.CatalogueSignal.toolListMeta))
    }

    // MARK: - The probe and the fake speak the same words

    /// The paid checks (707–713) measure what the act probe sends and
    /// matches; a word the product holds differently from the probe would
    /// make their result say nothing about the product.
    @Test("the act probe matches on the same words")
    func theProbeSpeaksTheseWords() throws {
        typealias Wire = CodexActWire
        let probe = try String(contentsOf: LocalCaptures.repositoryRoot.appending(path: "Tools/spike-codex-act.py"),
                               encoding: .utf8)
        #expect(PythonSource.string("QUESTION_PREFIX", in: probe) == Wire.Approval.questionIDPrefix)
        #expect(PythonSource.string("QUESTION_HEADER", in: probe) == Wire.Approval.questionHeader)
        #expect(PythonSource.string("LABEL_ALLOW", in: probe) == Wire.Approval.Answer.allow.rawValue)
        #expect(PythonSource.string("LABEL_CANCEL", in: probe) == Wire.Approval.Answer.cancel.rawValue)
        #expect(PythonSource.strings("REMEMBERING_LABELS", in: probe) == CodexActWireFixture.rememberingLabels)
        #expect(PythonSource.string("CANCEL_TEXT", in: probe) == Wire.Ended.cancelText)
        #expect(PythonSource.string("APPS_SERVER", in: probe) == Wire.appsServer)
        #expect(PythonSource.string("FILE_PARAMS_META", in: probe) == Wire.FileParams.metaKey)
        #expect(probe.contains(#"FILE_PARAM_SENTENCE = (""# + Wire.FileParams.descriptionMarker + ". "))
        #expect(Set(PythonSource.strings("RESOURCE_TOOLS", in: probe)) == Wire.Resources.tools)
        // Every text the product takes for "never left" is one the probe
        // takes for it too. The probe knows two more (approval policy
        // `never`, exec mode) that the act profile cannot produce; the
        // product leaves them out, so neither can pass for "never left".
        let interrupted = try #require(PythonSource.string("INTERRUPTED_TEXT", in: probe))
        let preDispatch = Set(PythonSource.strings("PRE_DISPATCH_TEXTS", in: probe) + [interrupted])
        #expect(preDispatch.isSuperset(of: Wire.Ended.preDispatchTexts))
        #expect(probe.contains("PRE_DISPATCH_TEXTS = (INTERRUPTED_TEXT,"))
    }

    @Test("the act fake speaks the same words")
    func theFakeSpeaksTheseWords() throws {
        typealias Wire = CodexActWire
        let fake = try String(contentsOf: LocalCaptures.repositoryRoot.appending(path: "Tools/fake-codex-act.py"),
                              encoding: .utf8)
        #expect(PythonSource.strings("LABELS", in: fake) == Wire.Approval.sentLabels)
        let auto = PythonSource.strings("AUTO_LABELS", in: fake)
        #expect(auto.filter { !Wire.Approval.sentLabels.contains($0) } == CodexActWireFixture.rememberingLabels)
        #expect(fake.contains(#"FILE_SENTENCE = (""# + Wire.FileParams.descriptionMarker + ". "))
        let quoted = [
            Wire.Approval.method, Wire.Approval.questionIDPrefix, Wire.Approval.questionHeader, Wire.Item.type,
            Wire.Item.progressMethod, Wire.Ended.cancelText, Wire.appsServer, Wire.Resources.unnamedListServer,
            Wire.Steer.method, Wire.Steer.notSteerable, Wire.CatalogueSignal.appListUpdated,
            Wire.CatalogueSignal.startupStatusUpdated, Wire.CatalogueSignal.ready, Wire.ToolMeta.connectorName,
            Wire.ToolMeta.connectorID, Wire.FileParams.metaKey, "MCP tool call blocked by app configuration",
            // The two resource tools the fake's scenarios call; it never
            // lists templates.
            "list_mcp_resources", "read_mcp_resource",
        ]
        for word in quoted {
            #expect(fake.contains("\"\(word)\""), "\(word)")
        }
        #expect(fake.contains(#"{"\#(Wire.Resources.serverArgument)": "\#(Wire.appsServer)"}"#))
    }

    // MARK: - The paid checks' slots

    /// The fit (707-2, 708, 709 run 2): each measured value agrees with the
    /// words the product already holds, so a fit cannot leave the operative
    /// constant behind.
    @Test("a measured value, once recorded, agrees with the words")
    func measuredValuesAgree() {
        typealias Wire = CodexActWire
        if let text = Wire.Measured.cancelText {
            #expect(text == Wire.Ended.cancelText)
        }
        if let keys = Wire.Measured.requestKeys {
            #expect(keys.isSuperset(of: Wire.Approval.requiredRequestKeys))
        }
        if let order = Wire.Measured.itemKeyOrder {
            #expect(Set(order).count == order.count, "a field listed twice")
            #expect(Set(order).isSuperset(of: Wire.Item.requiredKeys))
        }
    }

    /// What was measured, pinned beside the schema: the approval request's
    /// members are exactly the schema's (which turns on `.measured`, D5),
    /// the cancel text is the ledger's, and the item differs from the
    /// schema's keys only as 709 run 2 recorded — a change on the wire then
    /// shows as a red test, not silent drift.
    @Test("the fit: 708's keys are the schema's, 709's text the ledger's, 707's item differs as recorded")
    func theFitIsPinned() throws {
        typealias Wire = CodexActWire
        #expect(Wire.Measured.requestKeys == Wire.Approval.requestKeys)
        #expect(Wire.Measured.cancelText == Wire.Ended.cancelText)
        let order = Set(try #require(Wire.Measured.itemKeyOrder))
        #expect(order.subtracting(Wire.Item.keys) == ["startedAtMs", "completedAtMs"])
        #expect(Wire.Item.keys.subtracting(order) == ["mcpAppResourceUri"])
        // 709 run 2's question and option members are the pinned ones.
        #expect(Wire.Approval.questionKeys == ["id", "header", "question", "isOther", "isSecret", "options"])
        #expect(Wire.Approval.optionKeys == ["label", "description"])
    }

    /// Decision A's words, held to the probe and its fake: the switch-offs,
    /// the flags required listed off, the process bound, the warning's
    /// beginning and the markers.
    @Test("the probe and the fake hold decision A's words")
    func decisionAsWordsAreTheProbes() throws {
        typealias Wire = CodexActWire
        let root = LocalCaptures.repositoryRoot
        let probe = try String(contentsOf: root.appending(path: "Tools/spike-codex-act.py"), encoding: .utf8)
        let fake = try String(contentsOf: root.appending(path: "Tools/fake-codex-act.py"), encoding: .utf8)
        #expect(CodexRecipeActFixture.pythonList("ACT_SWITCHED_OFF", in: probe) == CodexRecipe.actSwitchedOffFeatures)
        #expect(CodexRecipeActFixture.pythonList("ACT_REQUIRED_OFF", in: probe) == CodexRecipe.actRequiredListedOff)
        #expect(probe.contains("\nACT_START_PROCESSES = 3\n"))
        #expect(PythonSource.string("CODE_MODE_ENABLED_KEY", in: probe) == Wire.CodeMode.enabledKey)
        #expect(PythonSource.string("DIRECT_NAMESPACES_KEY", in: probe) == Wire.CodeMode.directNamespacesKey)
        #expect(PythonSource.string("DIRECT_NAMESPACE_PREFIX", in: probe) == Wire.CodeMode.namespacePrefix)
        #expect(probe.contains(#"re.compile(r"mcp__codex_apps__\#(Wire.CodeMode.namePartPattern)")"#))
        #expect(probe.contains(#"("\#(Wire.Notices.codeModeUnavailableLabel)", "\#(Wire.Notices.codeModeUnavailablePrefix)")"#))
        #expect(fake.contains("\"\(Wire.Notices.codeModeUnavailablePrefix)"))
        #expect(PythonSource.string("IMPLICIT_LINK_PREFIX", in: probe) == Wire.AppMeta.implicitLinkPrefix)
        #expect(PythonSource.string("FIRST_PARTY_ID_PREFIX", in: probe) == Wire.AppMeta.firstPartyIDPrefix)
        #expect(PythonSource.string("CODEX_APPS_META", in: probe) == Wire.AppMeta.codexApps)
        #expect(PythonSource.strings("CODEX_APPS_MARKERS", in: probe)
            == [Wire.AppMeta.requiresExplicitLinkID, Wire.AppMeta.syntheticLink])
        #expect(Set(PythonSource.strings("CODEX_OWN_APPS_0172", in: probe)) == CodexActApps.codexOwnApps0172)
        for word in [Wire.AppMeta.implicitLinkPrefix, Wire.AppMeta.firstPartyIDPrefix, Wire.AppMeta.codexApps,
                     Wire.AppMeta.requiresExplicitLinkID, Wire.AppMeta.syntheticLink]
        {
            #expect(fake.contains(word), "\(word)")
        }
    }
}

/// Every Swift file of the product: the packages' sources, the app and the
/// practice helper. Tests and the demo's fixtures are not product code.
enum ProductSources {
    static func swiftFiles() -> [URL] {
        let root = LocalCaptures.repositoryRoot
        let packages = (try? FileManager.default.contentsOfDirectory(
            at: root.appending(path: "Packages"), includingPropertiesForKeys: nil)) ?? []
        let folders = packages.map { $0.appending(path: "Sources") }
            + [root.appending(path: "App"), root.appending(path: "Practice")]
        return folders.flatMap { folder -> [URL] in
            guard let walk = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else {
                return []
            }
            return walk.compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        }
    }
}

/// The act probe and its fake keep their words as module constants:
/// `NAME = "text"` on one line, or a list, tuple or set of quoted strings.
enum PythonSource {
    static func string(_ name: String, in source: String) -> String? {
        let pattern = "(?m)^\(name)(?:: [A-Za-z\\[\\], ]+)? = \"([^\"]*)\"$"
        guard let match = source.range(of: pattern, options: .regularExpression) else { return nil }
        let line = String(source[match])
        guard let open = line.firstIndex(of: "\""), let close = line.lastIndex(of: "\""), open < close else {
            return nil
        }
        return String(line[line.index(after: open) ..< close])
    }

    /// The quoted strings of `NAME = (…)`, `[…]` or `{…}`, up to its closer.
    static func strings(_ name: String, in source: String) -> [String] {
        let pattern = "(?m)^\(name)(?:: [A-Za-z\\[\\], ]+)? = [\\[\\(\\{]"
        guard let start = source.range(of: pattern, options: .regularExpression) else { return [] }
        let rest = source[start.upperBound...]
        guard let end = rest.firstIndex(where: { "])}".contains($0) }) else { return [] }
        var words: [String] = []
        var current: String?
        for character in rest[..<end] {
            if character == "\"" {
                if let word = current { words.append(word); current = nil } else { current = "" }
            } else if current != nil {
                current?.append(character)
            }
        }
        return words
    }
}
