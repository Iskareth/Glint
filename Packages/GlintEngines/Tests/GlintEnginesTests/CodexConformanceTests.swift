//  CodexConformanceTests.swift — the conformance helpers the Codex engine's
//  tests will stand on, shown to pass what the schema allows and to fail
//  what it does not.
//
//  Every message below is **hand-written from the pinned schema**, not
//  captured: no live run of codex app-server has sent a turn (ENGINES §4.8).
//  The point is the helpers, not the messages. Ids, thread ids and text are
//  placeholders.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

private func request(_ method: String, _ params: JSONValue? = nil, id: Int64 = 1) throws -> String {
    try #require(JSONRPCOutbound.request(id: .int(id), method: method, params: params))
}

/// What ClientRequest.json alone says of an outbound line — no allowlist, no
/// envelope rule — so a test can show which rule a failure came from.
private func schemaAlone(_ line: String, closed: Bool = false) async throws -> [SchemaValidator.Failure] {
    let value = try #require(JSONValue(parsing: String(line.dropLast())))
    let validator = try #require(await PinnedSchemas.validator("ClientRequest.json"))
    return await validator.failures(of: value, closedObjects: closed)
}

@Suite("codex conformance: lines Glint writes")
struct CodexOutboundConformanceTests {
    @Test("JSONRPCOutbound's lines for the engine's calls conform to ClientRequest.json")
    func encodedRequestsConform() async throws {
        let lines = try [
            request("initialize", ["clientInfo": ["name": "glint", "title": "Glint", "version": "0.4.0"],
                                   "capabilities": ["experimentalApi": false]]),
            request("thread/start", ["ephemeral": true, "cwd": "/tmp/glint-codex-cwd", "approvalPolicy": "never",
                                     "sandbox": "read-only", "developerInstructions": "You are Glint."]),
            request("turn/start", ["threadId": "thread-1",
                                   "input": [["type": "text", "text": "Rewrite the text inside <selection>."]]]),
            request("turn/interrupt", ["threadId": "thread-1", "turnId": "turn-1"]),
            request("thread/unsubscribe", ["threadId": "thread-1"]),
            request("model/list", ["includeHidden": false, "limit": 50]),
            request("account/read", ["refreshToken": false]),
            request("account/login/start", ["type": "chatgptDeviceCode"]),
            request("account/rateLimits/read"),
            request("configRequirements/read"),
        ]
        for line in lines {
            #expect(await CodexConformance.outboundRequest(line) == [], "\(line)")
        }
    }

    @Test("the initialized notification conforms to ClientNotification.json")
    func initialized() async throws {
        let line = try #require(JSONRPCOutbound.notification(method: "initialized"))
        #expect(await CodexConformance.outboundNotification(line) == [])
        #expect(await !CodexConformance.outboundNotification(try #require(
            JSONRPCOutbound.notification(method: "initialised")
        )).isEmpty)
    }

    @Test("what the schema corrected in the docs fails: turn/interrupt without its turnId")
    func turnInterruptNeedsTurnID() async throws {
        // ENGINES §4.8: `turn/interrupt` takes `{threadId, turnId}`, both
        // required — the docs before the schema gave it no params at all.
        let problems = await CodexConformance.outboundRequest(try request("turn/interrupt", ["threadId": "thread-1"]))
        #expect(!problems.isEmpty)
        #expect(problems.contains { $0.contains("turnId") })
    }

    @Test("a missing required param, a wrong enum, a wrong type and an unknown method each fail")
    func requestFailures() async throws {
        #expect(await !CodexConformance.outboundRequest(try request("turn/start", ["input": []])).isEmpty)
        #expect(await !CodexConformance.outboundRequest(try request("turn/start", [
            "threadId": "thread-1", "input": [["type": "text"]],
        ])).isEmpty)
        #expect(await !CodexConformance.outboundRequest(try request("thread/start", ["sandbox": "read-mostly"])).isEmpty)
        #expect(await !CodexConformance.outboundRequest(try request("thread/start", ["ephemeral": "yes"])).isEmpty)
        #expect(await !CodexConformance.outboundRequest(try request("model/list", ["limit": .double(50)])).isEmpty)
        #expect(await !CodexConformance.outboundRequest(try request("thread/doesNotExist")).isEmpty)
        #expect(await !CodexConformance.outboundRequest(try request("initialize", ["capabilities": nil])).isEmpty)
        // A device-code sign-in is the only kind Glint may start (THREAT-MODEL
        // T6); the schema's own spelling is the one that conforms.
        #expect(await !CodexConformance.outboundRequest(try request("account/login/start", ["mode": "device_code"])).isEmpty)
    }

    @Test("a jsonrpc member conforms to the schema's letter, but not to what Glint writes")
    func versionMemberIsRefused() async throws {
        let line = #"{"id":1,"jsonrpc":"2.0","method":"thread/unsubscribe","params":{"threadId":"t"}}"# + "\n"
        #expect(try await schemaAlone(line) == [])
        let problems = await CodexConformance.outboundRequest(line)
        #expect(problems.first == "member `jsonrpc` is not part of the 0.155.1 envelope")
        // The closed envelope and the closed request say so too — and say
        // nothing else.
        #expect(problems.count == 3)
        #expect(problems.allSatisfy { $0.contains("`jsonrpc`") }, "\(problems)")
    }

    @Test("a misspelled or undeclared param fails, named — the schema read open lets every one through")
    func undeclaredParams() async throws {
        // What the 2026-10-05 review measured passing: safety params spelled
        // wrong, which the server would ignore (INFERRED) and leave at their
        // defaults — a persisted thread, a writable sandbox.
        let misspelled = try request("thread/start", [
            "ephmeral": true, "sandboxMode": "read-only", "approval_policy": "never",
        ])
        #expect(try await schemaAlone(misspelled) == [])
        let problems = await CodexConformance.outboundRequest(misspelled)
        for name in ["ephmeral", "sandboxMode", "approval_policy"] {
            #expect(problems.contains { $0.contains("/params/\(name): unexpected member `\(name)`") }, "\(problems)")
        }

        let tools = try request("turn/start", [
            "threadId": "thread-1", "input": [["type": "text", "text": "x"]], "tools": ["shell"],
        ])
        #expect(try await schemaAlone(tools) == [])
        #expect(await CodexConformance.outboundRequest(tools).contains { $0.contains("unexpected member `tools`") })

        // Nested: a capability spelled wrong.
        let capability = try request("initialize", [
            "clientInfo": ["name": "glint", "version": "0"], "capabilities": ["experimentalAPI": false],
        ])
        #expect(await CodexConformance.outboundRequest(capability)
            .contains { $0.contains("/params/capabilities/experimentalAPI: unexpected member") })

        // A map the schema leaves free-form (`additionalProperties: true`)
        // stays free-form.
        #expect(await CodexConformance.outboundRequest(try request("thread/start", [
            "ephemeral": true, "config": ["anything": ["at": "all"]],
        ])) == [])
    }

    @Test("a method Glint does not call fails though the schema has it: command/exec, mcpServer/tool/call")
    func methodsGlintNeverCalls() async throws {
        let lines = try [
            request("command/exec", ["command": ["ls"]]),
            request("mcpServer/tool/call", ["server": "s", "threadId": "thread-1", "tool": "t"]),
        ]
        for line in lines {
            // Valid by the schema, closed as well: what fails is the allowlist.
            #expect(try await schemaAlone(line, closed: true) == [], "\(line)")
            let problems = await CodexConformance.outboundRequest(line)
            #expect(problems.count == 1, "\(problems)")
            #expect(problems.first?.hasSuffix("is not a method Glint calls (`responseSchemas`; PLAN §3.9)") == true)
        }
        // Every method in the allowlist is one ClientRequest.json has
        // (`CodexConformanceTableTests.responseTable`), so the allowlist
        // refuses nothing the engine is meant to send.
    }

    @Test("a line that is not exactly one newline-terminated JSON object fails before any schema")
    func lineShape() async {
        let body = #"{"id":1,"method":"configRequirements/read"}"#
        #expect(await CodexConformance.outboundRequest(body + "\n") == [])
        #expect(await CodexConformance.outboundRequest(body).count == 1)
        #expect(await CodexConformance.outboundRequest(body + "\n\n").count == 1)
        #expect(await CodexConformance.outboundRequest("[1]\n").count == 1)
        #expect(await CodexConformance.outboundRequest("{nope\n").count == 1)
    }

    @Test("Glint's refusals of server requests are answers the server can read")
    func answersToServerRequests() async throws {
        let cancel = try #require(JSONRPCOutbound.response(id: .int(7), result: ["decision": "cancel"]))
        #expect(await CodexConformance.answer(cancel, toServerRequest: "item/commandExecution/requestApproval") == [])
        #expect(await CodexConformance.answer(cancel, toServerRequest: "item/fileChange/requestApproval") == [])
        let abort = try #require(JSONRPCOutbound.response(id: .string("s"), result: ["decision": "abort"]))
        #expect(await CodexConformance.answer(abort, toServerRequest: "execCommandApproval") == [])
        #expect(await CodexConformance.answer(abort, toServerRequest: "applyPatchApproval") == [])
        let decline = try #require(JSONRPCOutbound.response(id: .int(8), result: ["action": "decline"]))
        #expect(await CodexConformance.answer(decline, toServerRequest: "mcpServer/elicitation/request") == [])

        // A JSON-RPC error answers any of them — what the connection sends
        // when it has no handler.
        let notFound = try #require(JSONRPCOutbound.errorResponse(
            id: .int(9), error: JSONRPCErrorObject(code: JSONRPCErrorObject.methodNotFoundCode, message: "Method not found")
        ))
        // And "Invalid Request", for a line that asked but could not be read.
        let invalid = try #require(JSONRPCOutbound.errorResponse(
            id: .string("s"), error: JSONRPCErrorObject(code: JSONRPCErrorObject.invalidRequestCode, message: "Invalid Request")
        ))
        for method in CodexConformance.answerSchemas.keys.sorted() {
            #expect(await CodexConformance.answer(notFound, toServerRequest: method) == [], "\(method)")
            #expect(await CodexConformance.answer(invalid, toServerRequest: method) == [], "\(method)")
        }

        // And a decision the schema does not have is caught.
        let maybe = try #require(JSONRPCOutbound.response(id: .int(7), result: ["decision": "maybe"]))
        #expect(await !CodexConformance.answer(maybe, toServerRequest: "item/commandExecution/requestApproval").isEmpty)
        #expect(await !CodexConformance.answer(cancel, toServerRequest: "execCommandApproval").isEmpty)

        // So is a member no schema declares, in a result or in an error.
        let refusal: JSONValue = ["decision": "cancel", "reason": "no"]
        let answerSchema = try #require(await PinnedSchemas.validator("CommandExecutionRequestApprovalResponse.json"))
        #expect(await answerSchema.failures(of: refusal) == [])
        let chatty = try #require(JSONRPCOutbound.response(id: .int(7), result: refusal))
        #expect(await CodexConformance.answer(chatty, toServerRequest: "item/commandExecution/requestApproval")
            == ["result: /result/reason: unexpected member `reason`: the schema does not declare it"])
        let wordy = #"{"error":{"code":-32601,"message":"Method not found","hint":"x"},"id":9}"# + "\n"
        #expect(await CodexConformance.answer(wordy, toServerRequest: "attestation/generate")
            == ["envelope: /error/hint: unexpected member `hint`: the schema does not declare it"])
    }
}

@Suite("codex conformance: lines the server writes")
struct CodexInboundConformanceTests {
    @Test("the notifications the engine reads conform to ServerNotification.json")
    func notificationsConform() async {
        let lines = [
            #"{"method":"item/agentMessage/delta","params":{"delta":"Hel","itemId":"i1","threadId":"t1","turnId":"u1"}}"#,
            #"{"method":"turn/started","params":{"threadId":"t1","turn":{"id":"u1","items":[],"status":"inProgress"}}}"#,
            #"{"method":"turn/completed","params":{"threadId":"t1","turn":{"id":"u1","items":[],"status":"completed"}}}"#,
            #"{"method":"thread/closed","params":{"threadId":"t1"}}"#,
            #"{"method":"account/login/completed","params":{"loginId":null,"success":false,"error":"cancelled"}}"#,
            #"{"emittedAtMs":1789862400000,"method":"thread/closed","params":{"threadId":"t1"}}"#,
        ]
        for line in lines {
            #expect(await CodexConformance.inboundNotification(line) == [], "\(line)")
        }
    }

    @Test("the server's lines are read open: a member the schema does not name is the server's business")
    func inboundIsOpen() async {
        #expect(await CodexConformance.inboundNotification(
            #"{"method":"thread/closed","params":{"threadId":"t1","reason":"new in a later codex"}}"#
        ) == [])
    }

    @Test("a delta carrying `text`, the docs' old name, fails; so does an unknown method")
    func notificationFailures() async {
        let oldName = #"{"method":"item/agentMessage/delta","params":{"text":"Hel","itemId":"i1","threadId":"t1","turnId":"u1"}}"#
        #expect(await CodexConformance.inboundNotification(oldName).contains { $0.contains("ServerNotification") })
        #expect(await !CodexConformance.inboundNotification(#"{"method":"turn/teleported","params":{}}"#).isEmpty)
        #expect(await !CodexConformance.inboundNotification(
            #"{"method":"turn/completed","params":{"threadId":"t1","turn":{"id":"u1","items":[],"status":"done"}}}"#
        ).isEmpty)
        #expect(await !CodexConformance.inboundNotification(#"{"id":1,"result":{}}"#).isEmpty)
    }

    @Test("responses to the engine's calls conform to each method's response schema")
    func responses() async {
        #expect(await CodexConformance.response(#"{"id":1,"result":{"status":"unsubscribed"}}"#, to: "thread/unsubscribe") == [])
        #expect(await CodexConformance.response(#"{"id":1,"result":{}}"#, to: "turn/interrupt") == [])
        #expect(await CodexConformance.response(#"{"id":1,"result":{"requirements":null}}"#, to: "configRequirements/read") == [])
        #expect(await !CodexConformance.response(#"{"id":1,"result":null}"#, to: "configRequirements/read").isEmpty)
        #expect(await CodexConformance.response(#"{"id":1,"result":{"status":"canceled"}}"#, to: "account/login/cancel") == [])
        #expect(await CodexConformance.response(
            #"{"id":1,"result":{"codexHome":"/tmp/codex-home","platformFamily":"unix","platformOs":"macos","userAgent":"codex/0.155.1"}}"#,
            to: "initialize"
        ) == [])
        // An error answers any call.
        #expect(await CodexConformance.response(#"{"id":1,"error":{"code":-32600,"message":"bad"}}"#, to: "thread/start") == [])
    }

    @Test("a response the method's schema does not allow fails, and an unpinned method is named")
    func responseFailures() async {
        #expect(await !CodexConformance.response(#"{"id":1,"result":{"status":"gone"}}"#, to: "thread/unsubscribe").isEmpty)
        #expect(await !CodexConformance.response(#"{"id":1,"result":{"codexHome":"/tmp"}}"#, to: "initialize").isEmpty)
        #expect(await !CodexConformance.response(#"{"id":1,"result":{"status":"canceled"},"error":{"code":1,"message":"x"}}"#,
                                           to: "account/login/cancel").isEmpty)
        #expect(await CodexConformance.response(#"{"id":1,"result":{}}"#, to: "fs/readFile")
            == ["no response schema is pinned for fs/readFile"])
    }

    @Test("a fake server's requests conform to ServerRequest.json, and a malformed one does not")
    func serverRequests() async {
        let approval = #"{"id":3,"method":"item/fileChange/requestApproval","params":{"itemId":"i1","startedAtMs":1,"threadId":"t1","turnId":"u1"}}"#
        #expect(await CodexConformance.inboundServerRequest(approval) == [])
        #expect(await CodexConformance.inboundServerRequest(#"{"id":"a","method":"attestation/generate","params":{}}"#) == [])
        #expect(await !CodexConformance.inboundServerRequest(
            #"{"id":3,"method":"item/fileChange/requestApproval","params":{"itemId":"i1","threadId":"t1","turnId":"u1"}}"#
        ).isEmpty)
        #expect(await !CodexConformance.inboundServerRequest(#"{"method":"attestation/generate","params":{}}"#).isEmpty)
    }
}

@Suite("codex conformance: the tables agree with the schema")
struct CodexConformanceTableTests {
    /// The methods a union file names, read from its `oneOf` branches.
    private func methods(in file: String) async throws -> Set<String> {
        let document = try #require(await PinnedSchemas.validator(file)).document
        let branches = try #require(document["oneOf"]?.arrayValue)
        return Set(branches.compactMap { $0["properties"]?["method"]?["enum"]?.arrayValue?.first?.stringValue })
    }

    @Test("every method with a pinned response is a client method, and its response file is pinned")
    func responseTable() async throws {
        let clientMethods = try await methods(in: "ClientRequest.json")
        #expect(clientMethods.count == 102)
        let pins = try CodexSchema.pins()
        for (method, file) in CodexConformance.responseSchemas {
            #expect(clientMethods.contains(method), "\(method) is not in ClientRequest.json")
            #expect(pins[file] != nil, "\(file) is not pinned")
        }
    }

    @Test("a pinned file is parsed once, however many tests ask for it at the same moment")
    func loadedOnce() async {
        let files = ["ClientRequest.json", "ServerNotification.json", "v2/HooksListParams.json"]
        await withTaskGroup(of: Void.self) { group in
            for _ in 0 ..< 12 {
                for file in files {
                    group.addTask { _ = await PinnedSchemas.validator(file) }
                }
            }
        }
        for file in files {
            #expect(await PinnedSchemas.loadCount(of: file) == 1, "\(file)")
        }
    }

    @Test("every server request has a pinned answer schema, and nothing else does")
    func answerTable() async throws {
        let serverMethods = try await methods(in: "ServerRequest.json")
        #expect(serverMethods.count == 10)
        #expect(Set(CodexConformance.answerSchemas.keys) == serverMethods)
        let pins = try CodexSchema.pins()
        for file in CodexConformance.answerSchemas.values {
            #expect(pins[file] != nil, "\(file) is not pinned")
        }
    }
}
