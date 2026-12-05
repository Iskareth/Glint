//  CodexErrors.swift — a failed Codex turn or call, as the `EngineError` the
//  UI switches on (ARCHITECTURE §3.4 G10; m4-architecture §3.11).
//
//  The kind is the only thing the popover reads; the provider's own text
//  rides along in `message` for the Inspector and is logged `.private`. A
//  reset time comes only from the last rate-limit snapshot — no Codex error
//  carries one (m4-protocol §6), the same split as Claude's (ENGINES §3.11).

import Foundation
import GlintCore

enum CodexErrors {
    /// A turn that ended `failed`, from its `TurnError` — or from the
    /// `error` notification that announced it, when the completion carries
    /// none.
    static func turnError(_ error: JSONValue?, rateLimits: CodexUsage) -> EngineError {
        let message = error?.text("message") ?? "Codex reported an error and gave no reason."
        let kind = kind(of: error?["codexErrorInfo"])
        let resetAt = kind == .rateLimit ? rateLimits.resetAt : nil
        return EngineError(kind: kind, message: message, resetAt: resetAt)
    }

    /// `CodexErrorInfo` → the kind. The schema's plain values and its
    /// single-key objects (`v2/ThreadStartResponse.json#/definitions/
    /// CodexErrorInfo`); a value it does not name is `.processDied`, never a
    /// guess at something more specific.
    static func kind(of info: JSONValue?) -> EngineError.Kind {
        guard let info, !info.isNull else { return .processDied }
        if let plain = info.stringValue {
            switch plain {
            case "usageLimitExceeded", "rateLimitExceeded": return .rateLimit
            case "serverOverloaded": return .overloaded
            case "unauthorized": return .authFailed
            case "badRequest": return .protocolDrift
            // A sandbox error means something tried to run in the sandbox:
            // a tool, which the engine treats as its tripwire
            // (`isToolEvidence`). **INFERRED** from the name.
            case "sandboxError": return .invariantFailed
            default:
                // contextWindowExceeded, sessionBudgetExceeded, cyberPolicy,
                // misalignmentPolicyViolation, internalServerError,
                // threadRollbackFailed, other: no fitting kind; the
                // provider's message says which (m4-architecture §3.11).
                return .processDied
            }
        }
        guard let object = info.objectValue, object.count == 1, let (name, body) = object.first else {
            return .processDied
        }
        switch name {
        case "activeTurnNotSteerable":
            return .busy
        case "httpConnectionFailed", "responseStreamConnectionFailed", "responseStreamDisconnected",
             "responseTooManyFailedAttempts":
            // **INFERRED**: an HTTP status forwarded from the backend says
            // more than the transport failure that carried it.
            switch body["httpStatusCode"]?.intValue {
            case 429: return .rateLimit
            case 401, 403: return .authFailed
            case let status? where (500 ... 599).contains(status): return .overloaded
            default: return .processDied
            }
        default:
            return .processDied
        }
    }

    /// Whether a failed turn's error says a tool tried to run.
    static func isToolEvidence(_ error: JSONValue?) -> Bool {
        error?["codexErrorInfo"]?.stringValue == "sandboxError"
    }

    /// A call the server refused with a JSON-RPC error: the schema defines no
    /// codes (m4-protocol §1), so any of them on a call Glint makes as the
    /// schema describes it means Codex changed — the update is Glint's, never
    /// the CLI's (the resilience design's §5.7; it read "ChatGPT engine needs
    /// an update" before). The method is named; the server's text is the
    /// provider's, for the Inspector.
    static func callError(_ error: JSONRPCErrorObject, method: String) -> EngineError {
        EngineError(kind: .cliChanged, message: "Codex changed: \(method) was refused (error \(error.code)): \(error.message)")
    }

    /// A refusal of a request's params: JSON-RPC's −32602, and −32600, which
    /// is what `codex app-server` answers when a request does not
    /// deserialize — "Invalid request: …" (`deserialize_client_request`,
    /// app-server/src/message_processor.rs at rust-v0.172.0, read as text).
    static func isInvalidParams(_ error: JSONRPCErrorObject) -> Bool {
        error.code == -32602 || error.code == -32600
    }
}
