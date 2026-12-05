//  StreamJSONOutbound.swift — the two kinds of line Glint writes to stdin.
//
//  The other half of the router. Kept next to the parser so the request and
//  the receipt that answers it are read together (ENGINES §3.7).
//
//  Nothing here spawns or writes anything: these are pure encoders. M3's
//  `ProcessHost` is what puts a line on a file handle.

import Foundation
import GlintCore

public enum StreamJSONOutbound {
    /// `{"type":"user","message":{"role":"user","content":"…"}}`
    ///
    /// The `content` comes from `PromptBuilder` [Core] and **always begins
    /// with a fixed instruction line**, so a selection or a prompt starting
    /// with `/` can never be read as a CLI command (G8, PLAN §4.5). This
    /// encoder does not enforce that — `UserMessageGuard` at the engine
    /// boundary does — because the engine's own two fixed slash commands
    /// (`/clear`, `/config thinking=false`) go out through this same encoder
    /// and are never built from user text (ENGINES §3.6).
    public static func userMessage(_ content: String) -> String? {
        line(["type": "user", "message": ["role": "user", "content": content]])
    }

    /// A user message carrying screenshots: `content` is an array of blocks,
    /// every image first and the text last —
    /// `{"type":"image","source":{"type":"base64","media_type":"image/png","data":"…"}}`
    /// for each, then `{"type":"text","text":"…"}` — the Messages API's own
    /// image block, which the streaming-input mode takes as it is (ENGINES
    /// §4b I1, DOC; on Glint's recipe I2, unmeasured). The bytes go inline as
    /// base64, from memory: there is no path or file form here to choose
    /// (PLAN §3.11).
    ///
    /// **With no images it is `userMessage(content)` byte for byte**: content
    /// stays a string, so a turn without a screenshot — and both fixed
    /// commands — are the lines M4 wrote and `fake-claude.sh` answers.
    public static func userMessage(_ content: String, images: [ImageAttachment]) -> String? {
        guard !images.isEmpty else { return userMessage(content) }
        let blocks: [[String: Any]] = images.map { image in
            [
                "type": "image",
                "source": ["type": "base64", "media_type": image.mediaType, "data": image.base64],
            ]
        } + [["type": "text", "text": content]]
        return line(["type": "user", "message": ["role": "user", "content": blocks]])
    }

    /// `{"type":"control_request","request_id":"…","request":{"subtype":"…"}}`
    ///
    /// The receipt shape is measured: a top-level `control_response` with
    /// `response.subtype: "success"`, the matching `request_id` and body
    /// `{"still_queued": []}`, 1–13 ms later and **before** `result`
    /// (ENGINES §4a L6 / M13).
    public static func controlRequest(_ request: ControlRequest) -> String? {
        line([
            "type": "control_request",
            "request_id": request.id,
            "request": ["subtype": request.subtype.rawValue],
        ])
    }

    private static func line(_ object: [String: Any]) -> String? {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
              let text = String(data: data, encoding: .utf8)
        else {
            // Logged as a shape, never as content (CLAUDE.md).
            EngineLog.stream.error("could not encode an outbound stream-json line; the turn is refused")
            return nil
        }
        return text + "\n"
    }
}

/// One request on the control channel.
///
/// `interrupt` is the only subtype v1 sends. The type exists so that adding a
/// second one is a new case rather than a new code path — and so that
/// `interrupt` is not hard-coded as *the* control message (ENGINES §3.7).
public struct ControlRequest: Sendable, Equatable {
    public enum Subtype: String, Sendable, Equatable, CaseIterable {
        case interrupt
    }

    public let id: String
    public let subtype: Subtype

    public init(id: String = UUID().uuidString, subtype: Subtype) {
        self.id = id
        self.subtype = subtype
    }

    /// Gated on `init.capabilities` containing `interrupt_receipt_v1`, never
    /// on a version comparison (G11, ENGINES §3.4).
    public static let receiptCapability = "interrupt_receipt_v1"
}
