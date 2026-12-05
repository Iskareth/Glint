//  CodexProtocolActTests.swift — one tripwire table with a profile switch,
//  and the act's classifiers (the ChatGPT act build plan's X0.5). Read
//  mode's rows are pinned unchanged through the `.read` profile against the
//  pinned 0.172.0 schema; `CodexProtocolTests` still pins them directly.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

extension JSONValue {
    /// This object with its members edited in place; anything else as it is.
    func editingMembers(_ edit: (inout [String: JSONValue]) -> Void) -> JSONValue {
        guard case var .object(members) = self else { return self }
        edit(&members)
        return .object(members)
    }
}

enum CodexProtocolActFixture {
    static func requestMethods() throws -> [String] {
        try CodexActSchema.methods("ServerRequest.json").keys.sorted()
    }

    static func notificationMethods() throws -> [String] {
        try CodexActSchema.methods("ServerNotification.json").keys.sorted()
    }

    static func itemTypes() throws -> [String] {
        let union = try CodexActSchema.file("v2/ItemStartedNotification.json")["definitions"]?["ThreadItem"]
        return (union?["oneOf"]?.arrayValue ?? []).compactMap { $0["properties"]?["type"]?["enum"]?.arrayValue?.first?.stringValue }
    }

    static func request(_ method: String) -> JSONRPCRequest {
        JSONRPCRequest(id: .int(1), method: method, params: [:])
    }

    /// An `mcpToolCall` as the act fake reports one on `codex_apps`.
    static let appCall: JSONValue = [
        "id": "call_1", "type": "mcpToolCall", "server": "codex_apps", "tool": "linear.save_issue",
        "status": "inProgress", "arguments": ["title": "A title", "team": "Team"],
        "appContext": ["connectorId": "{{CONNECTOR_ID}}", "linkId": "link-one", "appName": "Linear",
                       "resourceUri": "{{URL}}"],
        "readOnlyHint": .null, "result": .null, "error": .null, "durationMs": .null,
    ]

    static func resource(_ tool: String, server: String, naming: JSONValue?) -> JSONValue {
        var arguments: [String: JSONValue] = [:]
        if let naming { arguments["server"] = naming }
        return ["id": "call_res", "type": "mcpToolCall", "server": .string(server), "tool": .string(tool),
                "status": "inProgress", "arguments": .object(arguments), "appContext": .null]
    }
}

@Suite("codex protocol: the profile switch")
struct CodexProtocolProfileTests {
    @Test("the read profile is read mode's table, row for row, for every method the schema names")
    func readIsUnchanged() throws {
        for method in try CodexProtocolActFixture.requestMethods() + ["glint/unknown"] {
            let request = CodexProtocolActFixture.request(method)
            #expect(CodexProtocol.answer(request, profile: .read) == .now(CodexProtocol.answer(request)), "\(method)")
        }
        for method in try CodexProtocolActFixture.notificationMethods() + ["item/mcpToolCall/other"] {
            #expect(CodexProtocol.isTripwire(method, profile: .read) == CodexProtocol.isTripwire(method), "\(method)")
        }
        #expect(CodexProtocol.allowedItemTypes(profile: .read) == CodexProtocol.allowedItemTypes)
        #expect(CodexProtocol.allowedItemTypes == ["userMessage", "agentMessage", "reasoning", "contextCompaction"])
    }

    @Test("every act-only row run through the read profile is still a tripwire or a refusal")
    func actRowsNeverLeakIntoRead() {
        // The approval question: refused at once, never held.
        #expect(CodexProtocol.answer(CodexProtocolActFixture.request(CodexActWire.Approval.method), profile: .read)
            == .now(.methodNotFound))
        // The two notifications an act reads itself: tripwires in read mode.
        for method in CodexProtocol.actRoutedMethods {
            #expect(CodexProtocol.isTripwire(method, profile: .read), "\(method)")
            #expect(CodexProtocol.isTripwire(method), "\(method)")
        }
        // The item type an act allows: a tool in a plain answer.
        #expect(!CodexProtocol.allowedItemTypes(profile: .read).contains(CodexActWire.Item.type))
        #expect(CodexStop.item(CodexActWire.Item.type) == .toolInAnswer("a mcpToolCall item began in a turn"))
    }

    @Test("an act holds only the approval question; every other request is read mode's refusal, now")
    func actAnswers() throws {
        let methods = try CodexProtocolActFixture.requestMethods()
        #expect(methods.contains(CodexActWire.Approval.method))
        for method in methods + ["glint/unknown"] {
            let request = CodexProtocolActFixture.request(method)
            let decision = CodexProtocol.answer(request, profile: .act)
            if method == CodexActWire.Approval.method {
                #expect(decision == .later)
            } else {
                #expect(decision == .now(CodexProtocol.answer(request)), "\(method)")
            }
        }
        // Every elicitation stays declined, in both profiles.
        let elicitation = CodexProtocolActFixture.request("mcpServer/elicitation/request")
        #expect(CodexProtocol.answer(elicitation, profile: .act) == .now(.result(["action": "decline"])))
        #expect(CodexProtocol.answer(elicitation, profile: .read) == .now(.result(["action": "decline"])))
    }

    @Test("an act's tripwires are read mode's but for a call's progress and a startup status")
    func actTripwires() throws {
        #expect(CodexProtocol.actRoutedMethods == ["item/mcpToolCall/progress", "mcpServer/startupStatus/updated"])
        for method in try CodexProtocolActFixture.notificationMethods() + ["item/mcpToolCall/other"] {
            let expected = CodexProtocol.isTripwire(method) && !CodexProtocol.actRoutedMethods.contains(method)
            #expect(CodexProtocol.isTripwire(method, profile: .act) == expected, "\(method)")
        }
        for method in ["item/commandExecution/outputDelta", "item/fileChange/outputDelta", "hook/started",
                       "mcpServer/oauthLogin/completed", "item/mcpToolCall/other", "thread/realtime/started"]
        {
            #expect(CodexProtocol.isTripwire(method, profile: .act), "\(method)")
        }
        #expect(CodexProtocol.allowedItemTypes(profile: .act)
            == CodexProtocol.allowedItemTypes.union(["mcpToolCall"]))
    }
}

@Suite("codex act: an item, classified first")
struct CodexActItemClassTests {
    @Test("every item type the schema names classifies as something Glint knows")
    func everyVariantIsKnown() throws {
        let types = try CodexProtocolActFixture.itemTypes()
        #expect(types.count == 19)
        for type in types {
            let item: JSONValue = type == "mcpToolCall" ? CodexProtocolActFixture.appCall : ["type": .string(type), "id": "i"]
            #expect(CodexActItemClass.classify(item) != .unknownItem, "\(type)")
        }
    }

    @Test("read mode's four are text; every tool, plan, sleep and review item is a tripwire by its type")
    func textAndTripwires() {
        for type in CodexProtocol.allowedItemTypes {
            #expect(CodexActItemClass.classify(["type": .string(type), "id": "i"]) == .text, "\(type)")
        }
        for type in CodexStop.toolItemTypes.union(CodexStop.perTurnItemTypes).subtracting(["mcpToolCall"]) {
            #expect(CodexActItemClass.classify(["type": .string(type), "id": "i", "status": "completed"])
                == .tripwire(type: type), "\(type)")
        }
    }

    @Test("a type Glint has never seen, none, or a call missing its id, tool or server is an unknown item")
    func unknownItems() {
        #expect(CodexActItemClass.classify(["type": "teleport", "id": "i"]) == .unknownItem)
        #expect(CodexActItemClass.classify(["id": "i"]) == .unknownItem)
        #expect(CodexActItemClass.classify(["type": 3, "id": "i"]) == .unknownItem)
        for key in ["id", "tool", "server"] {
            let item = CodexProtocolActFixture.appCall.editingMembers { $0[key] = nil }
            #expect(CodexActItemClass.classify(item) == .unknownItem, "\(key)")
        }
    }

    @Test("a call on codex_apps with its app context is an app call, read field for field")
    func appCall() throws {
        let call = try #require({ () -> CodexActCall? in
            if case let .appCall(call) = CodexActItemClass.classify(CodexProtocolActFixture.appCall) { return call }
            return nil
        }())
        #expect(call == CodexActCall(
            itemID: "call_1", tool: "linear.save_issue", connection: "Linear", linkID: "link-one",
            arguments: ["title": "A title", "team": "Team"], status: "inProgress", readOnlyHint: nil,
            hasResult: false, errorText: nil
        ))
        // Its description says what it is, never with what or where.
        #expect(!call.description.contains("link-one"))
        #expect(!call.description.contains("A title"))
        // Completed, with a result and an error; arguments null are none.
        let done = CodexProtocolActFixture.appCall.editingMembers {
            $0["status"] = "failed"
            $0["result"] = ["content": []]
            $0["error"] = ["message": .string(CodexActWire.Ended.cancelText)]
            $0["arguments"] = .null
            $0["readOnlyHint"] = true
        }
        guard case let .appCall(ended) = CodexActItemClass.classify(done) else {
            Issue.record("expected an app call")
            return
        }
        #expect(ended.status == "failed")
        #expect(ended.hasResult)
        #expect(ended.errorText == CodexActWire.Ended.cancelText)
        #expect(ended.arguments == nil)
        #expect(ended.readOnlyHint == true)
    }

    @Test("a call on codex_apps with no app context, or one missing its app's name or id, is a must-stop")
    func noAppContext() {
        let edits: [@Sendable (inout [String: JSONValue]) -> Void] = [
            { $0["appContext"] = nil },
            { $0["appContext"] = .null },
            { $0["appContext"] = ["linkId": "l", "connectorId": "c"] },
            { $0["appContext"] = ["linkId": "l", "appName": "Linear"] },
            { $0["appContext"] = ["linkId": "l", "appName": "", "connectorId": "c"] },
        ]
        for (index, edit) in edits.enumerated() {
            #expect(CodexActItemClass.classify(CodexProtocolActFixture.appCall.editingMembers(edit)) == .noAppContext,
                    "edit \(index)")
        }
        // A link id is not required to classify: DC3 compares it later.
        let noLink = CodexProtocolActFixture.appCall.editingMembers { $0["appContext"] = ["appName": "Linear", "connectorId": "c"] }
        guard case let .appCall(call) = CodexActItemClass.classify(noLink) else {
            Issue.record("expected an app call")
            return
        }
        #expect(call.linkID == nil)
    }

    @Test("an MCP call on any server but codex_apps is a tripwire, app context or not")
    func otherServer() {
        for server in ["codex", "other", "codex_apps_2"] {
            let item = CodexProtocolActFixture.appCall.editingMembers { $0["server"] = .string(server) }
            #expect(CodexActItemClass.classify(item) == .tripwire(type: "mcpToolCall"), "\(server)")
        }
    }

    @Test("option A: a resource tool on codex_apps, or a list on codex naming none, ends the act; any other trips")
    func resourceTools() {
        typealias Fixture = CodexProtocolActFixture
        for tool in CodexActWire.Resources.tools {
            #expect(CodexActItemClass.classify(Fixture.resource(tool, server: "codex_apps", naming: "codex_apps"))
                == .resourceEnd(itemID: "call_res"), "\(tool)")
            #expect(CodexActItemClass.classify(Fixture.resource(tool, server: "codex_apps", naming: nil))
                == .resourceEnd(itemID: "call_res"), "\(tool)")
            #expect(CodexActItemClass.classify(Fixture.resource(tool, server: "codex_apps", naming: .null))
                == .resourceEnd(itemID: "call_res"), "\(tool)")
            // Another server, named or reported.
            #expect(CodexActItemClass.classify(Fixture.resource(tool, server: "codex_apps", naming: "other"))
                == .trip(tool: tool), "\(tool)")
            #expect(CodexActItemClass.classify(Fixture.resource(tool, server: "other", naming: nil))
                == .trip(tool: tool), "\(tool)")
            #expect(CodexActItemClass.classify(Fixture.resource(tool, server: "other", naming: "codex_apps"))
                == .trip(tool: tool), "\(tool)")
            #expect(CodexActItemClass.classify(Fixture.resource(tool, server: "codex_apps", naming: 7))
                == .trip(tool: tool), "\(tool)")
        }
        // On `codex`, only a list naming no server, or `codex_apps`
        // (`aListOnCodexNamingTheAppsEndsTheAct`).
        for tool in CodexActWire.Resources.listTools {
            #expect(CodexActItemClass.classify(Fixture.resource(tool, server: "codex", naming: nil))
                == .resourceEnd(itemID: "call_res"), "\(tool)")
            #expect(CodexActItemClass.classify(Fixture.resource(tool, server: "codex", naming: "notion"))
                == .trip(tool: tool), "\(tool)")
        }
        #expect(CodexActItemClass.classify(Fixture.resource("read_mcp_resource", server: "codex", naming: nil))
            == .trip(tool: "read_mcp_resource"))
        // A resource tool's name is the classifier's first question: an app
        // context does not make one an app call.
        let withContext = Fixture.resource("read_mcp_resource", server: "codex_apps", naming: "codex_apps")
            .editingMembers { $0["appContext"] = ["appName": "Linear", "connectorId": "c"] }
        #expect(CodexActItemClass.classify(withContext) == .resourceEnd(itemID: "call_res"))
    }

    /// The lead's answer of 2026-12-03 to X0's first open question: a list
    /// on `codex` whose `server` argument names `codex_apps` reads the apps'
    /// resources, as one naming no server does — it ends the act and is not
    /// breaker evidence. A read on `codex`, or a list naming any other
    /// server, still trips. FIT ITEM (§9): 713 settles the shape.
    @Test("option A: a list on codex naming codex_apps ends the act, never trips")
    func aListOnCodexNamingTheAppsEndsTheAct() {
        typealias Fixture = CodexProtocolActFixture
        for tool in CodexActWire.Resources.listTools {
            #expect(CodexActItemClass.classify(Fixture.resource(tool, server: "codex", naming: "codex_apps"))
                == .resourceEnd(itemID: "call_res"), "\(tool)")
            #expect(CodexActItemClass.classify(Fixture.resource(tool, server: "codex", naming: "other"))
                == .trip(tool: tool), "\(tool)")
            #expect(CodexActItemClass.classify(Fixture.resource(tool, server: "codex", naming: 7))
                == .trip(tool: tool), "\(tool)")
        }
        #expect(CodexActItemClass.classify(Fixture.resource("read_mcp_resource", server: "codex", naming: "codex_apps"))
            == .trip(tool: "read_mcp_resource"))
    }
}

@Suite("codex act: a notification, classified first")
struct CodexActNoticeTests {
    private func classify(_ method: String, _ params: JSONValue = [:], frozen: Bool = true) -> CodexActNotice {
        CodexActNotice.classify(method, params: params, catalogueFrozen: frozen)
    }

    @Test("app/list/updated after the freeze is a changed catalogue; before it, still being read")
    func appListUpdated() {
        #expect(classify("app/list/updated", ["data": []]) == .catalogueChanged)
        #expect(classify("app/list/updated", ["data": []], frozen: false) == .readModes)
    }

    @Test("codex_apps' startup status: the pre-flight's before the freeze, a changed catalogue after — even ready")
    func startupStatus() {
        for status in ["starting", "ready", "failed", "cancelled"] {
            let params: JSONValue = ["name": "codex_apps", "status": .string(status)]
            #expect(classify("mcpServer/startupStatus/updated", params, frozen: false) == .startup(status: status))
            #expect(classify("mcpServer/startupStatus/updated", params) == .catalogueChanged)
        }
        // Any other server, or none, is a tripwire either way.
        for frozen in [false, true] {
            #expect(classify("mcpServer/startupStatus/updated", ["name": "other", "status": "ready"], frozen: frozen)
                == .tripwire)
            #expect(classify("mcpServer/startupStatus/updated", ["status": "ready"], frozen: frozen) == .tripwire)
            #expect(classify("mcpServer/startupStatus/updated", ["name": "codex_apps"], frozen: frozen) == .tripwire)
        }
    }

    @Test("a call's progress goes to the ledger; one without its item, and any other call family, trips")
    func progress() {
        #expect(classify("item/mcpToolCall/progress", ["itemId": "call_1", "message": "m"]) == .progress(itemID: "call_1"))
        #expect(classify("item/mcpToolCall/progress", ["message": "m"]) == .tripwire)
        #expect(classify("item/mcpToolCall/other", ["itemId": "call_1"]) == .tripwire)
    }

    @Test("everything else is read mode's: its tripwires trip, the rest is read as read mode reads it")
    func everythingElse() throws {
        for method in try CodexProtocolActFixture.notificationMethods()
            where !CodexProtocol.actRoutedMethods.contains(method) && method != "app/list/updated"
        {
            let expected: CodexActNotice = CodexProtocol.isTripwire(method) ? .tripwire : .readModes
            #expect(classify(method) == expected, "\(method)")
        }
        #expect(classify("turn/completed") == .readModes)
        #expect(classify("hook/started") == .tripwire)
        #expect(classify("item/commandExecution/outputDelta") == .tripwire)
    }
}
