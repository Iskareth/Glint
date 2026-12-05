//  JSONRPCMessage.swift — JSON-RPC lines, classified.
//
//  `codex app-server` speaks newline-delimited JSON-RPC over stdio (ENGINES
//  §4.2). The 0.155.1 schema (`Tools/fixtures/codex-schema/0.155.1/`,
//  `JSONRPCMessage.json`) defines four envelopes and nothing else:
//
//      request        {id, method, params?, trace?}
//      notification   {method, params?}
//      response       {id, result}
//      error          {id, error: {code, message, data?}}
//
//  **No `jsonrpc` member appears in any of them**, though JSON-RPC 2.0
//  requires `"jsonrpc":"2.0"` — and none appears on the wire: the no-usage
//  probe of 2026-10-05 read thirteen answers and a notification from 0.155.1
//  without one, to requests sent without one (VERIFIED, ENGINES §4.8). The
//  decoder therefore neither requires nor reads it — a later server that
//  adds it is not drift — and `JSONRPCOutbound` omits it. It does **count**
//  the lines that carry one (`linesWithJSONRPCMember`): the probe saw only
//  the pre-flight's answers, and whether a turn's or a sign-in's messages
//  carry one is the owner's log read (ENGINES §4.9 item 8).
//
//  Generic on purpose: nothing here names a Codex method. Which notifications
//  matter, and what a result means, is the engine's business — provider-
//  specific code stays inside its engine (CLAUDE.md).
//
//  Like `StreamJSONParser`, the decoder **degrades, never throws**: every
//  input produces messages, and a shape it cannot classify is `.drift`, never
//  a guess. A batch array is drift too: the schema has no batch envelope, so a
//  server that started sending them would be speaking a protocol this client
//  was not written against (G11).

import Foundation
import GlintCore

// MARK: - Ids

/// A request id: `string | int64` (`RequestId.json`).
///
/// Kept as the JSON type it arrived with, because an answer must echo the id
/// exactly: `"7"` and `7` are different ids, and a server matching its pending
/// requests would not find one answered under the other.
public enum JSONRPCID: Sendable, Hashable, CustomStringConvertible {
    case int(Int64)
    case string(String)

    /// `nil` for anything the schema does not allow: `null`, `1.5`, `1.0`, a
    /// boolean, an object.
    public init?(_ value: JSONValue) {
        switch value {
        case let .int(number): self = .int(number)
        case let .string(text): self = .string(text)
        default: return nil
        }
    }

    public var json: JSONValue {
        switch self {
        case let .int(number): .int(number)
        case let .string(text): .string(text)
        }
    }

    /// For logs. Ids are chosen by Glint or by the server, never by the
    /// user, so they may be logged in the clear.
    public var description: String {
        switch self {
        case let .int(number): String(number)
        case let .string(text): "\"\(text)\""
        }
    }
}

// MARK: - Messages

/// A request: from the server, when the connection reads one.
public struct JSONRPCRequest: Sendable, Equatable {
    public let id: JSONRPCID
    public let method: String
    /// `nil` when the member is absent; `.null` when it is present and null.
    public let params: JSONValue?

    public init(id: JSONRPCID, method: String, params: JSONValue? = nil) {
        self.id = id
        self.method = method
        self.params = params
    }
}

public struct JSONRPCNotification: Sendable, Equatable {
    public let method: String
    /// `nil` when the member is absent; `.null` when it is present and null.
    public let params: JSONValue?

    public init(method: String, params: JSONValue? = nil) {
        self.method = method
        self.params = params
    }
}

/// The body of an error response (`JSONRPCErrorError.json`).
public struct JSONRPCErrorObject: Sendable, Equatable, Error {
    public let code: Int64
    public let message: String
    public let data: JSONValue?

    public init(code: Int64, message: String, data: JSONValue? = nil) {
        self.code = code
        self.message = message
        self.data = data
    }

    // The 0.155.1 schema defines no error codes at all; these are JSON-RPC
    // 2.0's own, the ones a client sends when it must refuse.
    public static let parseErrorCode: Int64 = -32700
    public static let invalidRequestCode: Int64 = -32600
    public static let methodNotFoundCode: Int64 = -32601
    public static let invalidParamsCode: Int64 = -32602
    public static let internalErrorCode: Int64 = -32603
}

/// One line from the server, classified.
public enum JSONRPCMessage: Sendable, Equatable {
    /// `id` and `method`: the server asks the client something, and waits.
    case request(JSONRPCRequest)
    /// `method` without `id`.
    case notification(JSONRPCNotification)
    /// `id` and `result`. A `null` result is a result.
    case response(id: JSONRPCID, result: JSONValue)
    /// `id` and a well-formed `error`.
    case errorResponse(id: JSONRPCID, error: JSONRPCErrorObject)
    /// Not one of the four envelopes.
    case drift(JSONRPCDrift)
}

/// A line that is not a message this client understands.
public enum JSONRPCDrift: Sendable, Equatable {
    case invalidJSON(bytes: Int)
    /// Valid JSON, but a bare string, number, boolean or null.
    case notAnObject(bytes: Int)
    /// A JSON-RPC batch. The schema has none (file header).
    case batch(count: Int)
    /// Longer than the decoder's cap, and dropped unread (`LineFramer`).
    case oversizedLine(bytes: Int)
    /// An `id` member that is not a string or an `int64` — `null` included.
    case invalidID(bytes: Int)
    /// A `method` member that is not a non-empty string. `id` is the line's
    /// id when it has one that can be echoed (`unreadableRequestID`).
    case invalidMethod(bytes: Int, id: JSONRPCID?)
    /// `method` alongside `result` or `error`: a line that both asks and
    /// answers. Neither reading can be trusted. `id` as for `invalidMethod`.
    case ambiguous(bytes: Int, id: JSONRPCID?)
    /// An answer to call `id` that is neither a result nor a well-formed
    /// error.
    case malformedResponse(id: JSONRPCID, problem: ResponseProblem)
    /// Neither `method` nor `id`.
    case unclassifiable(bytes: Int)

    public enum ResponseProblem: String, Sendable, Equatable {
        case resultAndError
        case malformedError
        case noResultOrError
    }

    /// The call this drift was an answer to, if it names one. The connection
    /// fails that call at once rather than leaving it to its timer.
    public var answeredID: JSONRPCID? {
        if case let .malformedResponse(id, _) = self { id } else { nil }
    }

    /// The id of a line that asks something — it has a `method` — under an
    /// id that can be echoed, but cannot be read as a request. The server
    /// may be waiting on it, so the connection answers it "Invalid Request"
    /// rather than leave it unanswered (`JSONRPCConnection`).
    public var unreadableRequestID: JSONRPCID? {
        switch self {
        case let .invalidMethod(_, id), let .ambiguous(_, id): id
        default: nil
        }
    }

    /// A short name for logs: a shape, never content.
    public var kind: String {
        switch self {
        case .invalidJSON: "invalid JSON"
        case .notAnObject: "not an object"
        case .batch: "batch"
        case .oversizedLine: "oversized line"
        case .invalidID: "invalid id"
        case .invalidMethod: "invalid method"
        case .ambiguous: "ambiguous"
        case let .malformedResponse(_, problem): "malformed response (\(problem.rawValue))"
        case .unclassifiable: "unclassifiable"
        }
    }
}

// MARK: - The decoder

/// Bytes in, messages out: `LineFramer` for the framing, then one
/// classification per line.
public struct JSONRPCDecoder: Sendable {
    /// The same headroom as stream-json's: a `thread/start` response or a
    /// completed agent message runs to tens of KB (INFERRED from the schema),
    /// and 8 MiB is still bounded.
    public static let defaultMaxLineBytes = 8 * 1024 * 1024

    private var framer: LineFramer

    /// Every line read, oversized ones included: a count, never content.
    public private(set) var linesRead = 0
    /// The lines whose top-level object carried a `jsonrpc` member, whatever
    /// its value (file header).
    public private(set) var linesWithJSONRPCMember = 0

    public init(maxLineBytes: Int = defaultMaxLineBytes) {
        framer = LineFramer(maxLineBytes: maxLineBytes)
    }

    /// Bytes held back waiting for a newline: a count, never content.
    public var bufferedByteCount: Int { framer.bufferedByteCount }

    public mutating func feed(_ data: Data) -> [JSONRPCMessage] {
        framer.feed(data).map { message(for: $0) }
    }

    public mutating func feed(_ text: String) -> [JSONRPCMessage] {
        feed(Data(text.utf8))
    }

    /// Flush a last line with no newline when the server's stdout closes. A
    /// partial one is `.drift(.invalidJSON)`: what a death mid-line looks
    /// like.
    public mutating func finish() -> [JSONRPCMessage] {
        framer.finish().map { message(for: $0) }
    }

    private mutating func message(for frame: LineFramer.Frame) -> JSONRPCMessage {
        linesRead += 1
        switch frame {
        case let .line(line):
            guard let value = JSONValue(parsing: line) else { return .drift(.invalidJSON(bytes: line.count)) }
            if value["jsonrpc"] != nil { linesWithJSONRPCMember += 1 }
            return Self.message(from: value, bytes: line.count)
        case let .oversized(bytes):
            return .drift(.oversizedLine(bytes: bytes))
        }
    }

    /// One line → one message.
    public static func message(fromLine line: Data) -> JSONRPCMessage {
        guard let value = JSONValue(parsing: line) else { return .drift(.invalidJSON(bytes: line.count)) }
        return message(from: value, bytes: line.count)
    }

    /// The classification itself, on a parsed value. `bytes` is the line's
    /// length, carried into drift for the log.
    public static func message(from value: JSONValue, bytes: Int) -> JSONRPCMessage {
        let members: [String: JSONValue]
        switch value {
        case let .object(object): members = object
        case let .array(elements): return .drift(.batch(count: elements.count))
        default: return .drift(.notAnObject(bytes: bytes))
        }

        // `jsonrpc` and `trace` are deliberately not read (file header;
        // `JSONRPCRequest.json#/properties/trace` is tracing metadata).
        let hasResult = members["result"] != nil
        let hasError = members["error"] != nil

        if let methodValue = members["method"] {
            // Read before the method is judged: a line that asks under an id
            // the connection can echo is answered even when it cannot be read
            // (`JSONRPCDrift.unreadableRequestID`).
            let echoableID = members["id"].flatMap { JSONRPCID($0) }
            guard case let .string(method) = methodValue, !method.isEmpty else {
                return .drift(.invalidMethod(bytes: bytes, id: echoableID))
            }
            if hasResult || hasError { return .drift(.ambiguous(bytes: bytes, id: echoableID)) }
            let params = members["params"]
            guard let idValue = members["id"] else {
                return .notification(JSONRPCNotification(method: method, params: params))
            }
            guard let id = JSONRPCID(idValue) else { return .drift(.invalidID(bytes: bytes)) }
            return .request(JSONRPCRequest(id: id, method: method, params: params))
        }

        guard let idValue = members["id"] else { return .drift(.unclassifiable(bytes: bytes)) }
        guard let id = JSONRPCID(idValue) else { return .drift(.invalidID(bytes: bytes)) }

        switch (members["result"], members["error"]) {
        case (.some, .some):
            return .drift(.malformedResponse(id: id, problem: .resultAndError))
        case let (.some(result), .none):
            return .response(id: id, result: result)
        case let (.none, .some(error)):
            guard let object = errorObject(error) else {
                return .drift(.malformedResponse(id: id, problem: .malformedError))
            }
            return .errorResponse(id: id, error: object)
        case (.none, .none):
            return .drift(.malformedResponse(id: id, problem: .noResultOrError))
        }
    }

    /// `{code: int64, message: string, data?: any}` — both required
    /// (`JSONRPCErrorError.json#/required`). A code written as `1.0` is not
    /// an int64, and is not read as one.
    private static func errorObject(_ value: JSONValue) -> JSONRPCErrorObject? {
        guard let code = value["code"]?.intValue, let message = value["message"]?.stringValue else { return nil }
        return JSONRPCErrorObject(code: code, message: message, data: value["data"])
    }
}
