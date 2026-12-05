//  ConversationCodec.swift — a pinned conversation's file (M5 lane C).
//
//  `{"format": "glint.conversation", "version": 1, …}`, UTF-8 JSON with
//  sorted keys and ISO 8601 dates. The format and version are read before
//  anything else, so a file another version of Glint wrote is recognised as
//  such — listed as unreadable and offered Forget, never rewritten, never
//  removed on its own (`PinnedConversationStore`).

import Foundation

public enum ConversationCodec {
    /// Why a file is not a conversation this Glint can read. Never carries
    /// content.
    public enum Failure: Error, Equatable, Sendable {
        /// Not JSON, or not a Glint conversation.
        case notAConversation
        /// A Glint conversation of a version this Glint does not read.
        case unsupportedVersion(Int)
        /// The right format and version, but a field is missing or wrong.
        case malformed
        /// Not written: the newest turn alone would make a file over the cap.
        case tooLarge
    }

    public static func encode(_ conversation: Conversation) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(Self.dateFormatter().string(from: date))
        }
        return try encoder.encode(conversation)
    }

    /// A file written to fit a cap, and how many of the oldest turns it left
    /// out.
    public struct Fitted: Sendable, Equatable {
        public let data: Data
        public let droppedTurns: Int
    }

    /// The conversation's file, never over `cap` bytes, so a reader held to
    /// the same cap reads back every file written (`PinnedConversationStore`):
    /// the whole conversation when it fits; otherwise its newest turns that
    /// fit, the oldest leaving the file — replay sends the newest turns, and
    /// the history opens the last answer. Throws `.tooLarge` when the newest
    /// turn alone does not fit, so the caller keeps the file it has.
    public static func encode(_ conversation: Conversation, fittingIn cap: Int) throws -> Fitted {
        let whole = try encode(conversation)
        guard whole.count > cap else { return Fitted(data: whole, droppedTurns: 0) }
        // The fewest oldest turns to leave out, by bisection: a file only
        // shrinks as turns leave it.
        var fewest = 1
        var most = conversation.turns.count - 1
        var best: Fitted?
        while fewest <= most {
            let dropped = (fewest + most) / 2
            var trimmed = conversation
            trimmed.turns.removeFirst(dropped)
            let data = try encode(trimmed)
            if data.count <= cap {
                best = Fitted(data: data, droppedTurns: dropped)
                most = dropped - 1
            } else {
                fewest = dropped + 1
            }
        }
        guard let best else { throw Failure.tooLarge }
        return best
    }

    public static func decode(_ data: Data) throws -> Conversation {
        let header: Header
        do {
            header = try JSONDecoder().decode(Header.self, from: data)
        } catch {
            throw Failure.notAConversation
        }
        guard header.format == Conversation.format else { throw Failure.notAConversation }
        // The version is the type's own check (`Conversation.init(from:)`),
        // so a conversation decoded any other way is held to it too.

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let text = try container.decode(String.self)
            guard let date = Self.dateFormatter().date(from: text) else {
                throw DecodingError.dataCorruptedError(in: container, debugDescription: "not an ISO 8601 date")
            }
            return date
        }
        do {
            return try decoder.decode(Conversation.self, from: data)
        } catch let failure as Failure {
            throw failure
        } catch {
            throw Failure.malformed
        }
    }

    /// The field read before the rest.
    private struct Header: Decodable {
        let format: String
    }

    /// One per call: `ISO8601DateFormatter` is not `Sendable`.
    private static func dateFormatter() -> ISO8601DateFormatter {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }
}
