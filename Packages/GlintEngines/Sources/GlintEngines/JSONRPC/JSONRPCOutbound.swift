//  JSONRPCOutbound.swift — the lines Glint writes to a JSON-RPC server.
//
//  Pure encoders, like `StreamJSONOutbound`: nothing here writes anything.
//  Each returns one line ending in exactly one `\n`, or `nil` when the value
//  cannot be JSON (a NaN or an infinity), which is logged as a shape and
//  refused — never sent half-encoded. Keys are sorted, so a line is the same
//  bytes every time and a fixture can pin it byte for byte.

import Foundation
import GlintCore

public enum JSONRPCOutbound {
    /// Whether a line carries `"jsonrpc":"2.0"`.
    ///
    /// JSON-RPC 2.0 requires the member; the codex 0.155.1 schema has it in
    /// no envelope at all (`JSONRPCRequest.json`, `JSONRPCNotification.json`,
    /// `JSONRPCResponse.json`, `JSONRPCError.json`), and app-server does not
    /// need it — VERIFIED (ENGINES §4.8): the no-usage probe of 2026-10-05
    /// sent thirteen requests without it, `initialize` and `thread/start`
    /// among them, and every one was answered. What it did not send is a
    /// turn: if the owner's live run shows `turn/start` or `turn/interrupt`
    /// refused without the member, this is the line to change. A test pins
    /// the value, so that change names itself.
    public static let includesVersionMember = false

    /// `{"id":…,"method":"…","params":…}` — `params` omitted when `nil`.
    public static func request(id: JSONRPCID, method: String, params: JSONValue? = nil) -> String? {
        var members: [String: JSONValue] = ["id": id.json, "method": .string(method)]
        if let params { members["params"] = params }
        return line(members)
    }

    /// `{"method":"…","params":…}` — `params` omitted when `nil`.
    public static func notification(method: String, params: JSONValue? = nil) -> String? {
        var members: [String: JSONValue] = ["method": .string(method)]
        if let params { members["params"] = params }
        return line(members)
    }

    /// `{"id":…,"result":…}` — an answer to a server's request, echoing its
    /// id with the JSON type it came with.
    public static func response(id: JSONRPCID, result: JSONValue) -> String? {
        line(["id": id.json, "result": result])
    }

    /// `{"id":…,"error":{"code":…,"message":"…","data":…}}` — `data`
    /// omitted when `nil`.
    public static func errorResponse(id: JSONRPCID, error: JSONRPCErrorObject) -> String? {
        var body: [String: JSONValue] = ["code": .int(error.code), "message": .string(error.message)]
        if let data = error.data { body["data"] = data }
        return line(["id": id.json, "error": .object(body)])
    }

    private static func line(_ members: [String: JSONValue]) -> String? {
        var members = members
        if includesVersionMember { members["jsonrpc"] = "2.0" }
        guard let text = JSONValue.object(members).encoded() else {
            // A shape, never content (CLAUDE.md).
            EngineLog.jsonrpc.error("could not encode an outbound JSON-RPC line (a non-finite number); not sent")
            return nil
        }
        return text + "\n"
    }
}
