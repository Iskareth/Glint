//  TestSupport.swift — shared helpers.
//
//  Nothing in this test target spawns a process, opens a socket or contacts a
//  provider. The only files it reads are the recorded captures under
//  `Tools/fixtures/`, and only when they are present on the machine running
//  the tests.

import Foundation
import GlintCore
@testable import GlintEngines

// MARK: - Short tags, so a sequence assertion reads like the wire

extension StreamJSONMessage {
    /// A one-word name per message, for asserting an event *sequence* without
    /// writing out every payload.
    var tag: String {
        switch self {
        case .initialized: "init"
        case let .apiRetry(event): "api_retry(\(event.error))"
        case .status: "system:status"
        case let .systemOther(subtype): "system:\(subtype ?? "-")"
        case .permissionRequest: "can_use_tool"
        case .elicitation: "elicitation"
        case .controlCancel: "control_cancel"
        case let .user(line): line.toolResults.isEmpty ? "user" : "user:tool_result"
        case .textDelta: "delta"
        case .thinkingDelta: "thinking"
        case .messageStart: "message_start"
        case .messageStop: "message_stop"
        case .streamEventIgnored: "stream:ignored"
        case let .contentBlockStart(type): "block:\(type ?? "-")"
        case let .assistantMessage(message): message.isSynthetic ? "assistant:synthetic" : "assistant"
        case .result: "result"
        case .rateLimit: "rate_limit"
        case .conversationReset: "conversation_reset"
        case .controlResponse: "control_response"
        case let .ignored(type, _): "ignored:\(type)"
        case let .drift(drift): "drift:\(drift.tag)"
        }
    }
}

extension ProtocolDrift {
    var tag: String {
        switch self {
        case .invalidJSON: "invalid_json"
        case .notAnObject: "not_an_object"
        case .missingType: "missing_type"
        case .oversizedLine: "oversized_line"
        case .undecodableInit: "undecodable_init"
        case .undecodableResult: "undecodable_result"
        case let .unknownControlSubtype(direction, subtype): "control_\(direction.rawValue):\(subtype ?? "-")"
        }
    }
}

extension [StreamJSONMessage] {
    var tags: [String] { map(\.tag) }

    /// Everything a consumer would have shown the user.
    var deltaText: String {
        compactMap { if case let .textDelta(text) = $0 { text } else { nil } }.joined()
    }

    var drifts: [ProtocolDrift] {
        compactMap { if case let .drift(drift) = $0 { drift } else { nil } }
    }

    var results: [ResultEvent] {
        compactMap { if case let .result(result) = $0 { result } else { nil } }
    }

    var inits: [InitEvent] {
        compactMap { if case let .initialized(event) = $0 { event } else { nil } }
    }
}

/// Feed a whole capture through one parser, the way a process's stdout would
/// arrive.
func parseAll(_ lines: [String], chunkedBy chunkSize: Int? = nil) -> [StreamJSONMessage] {
    var parser = StreamJSONParser()
    var messages: [StreamJSONMessage] = []
    let text = lines.joined(separator: "\n") + "\n"

    if let chunkSize {
        var data = Data(text.utf8)
        while !data.isEmpty {
            let take = Swift.min(chunkSize, data.count)
            messages += parser.feed(data.prefix(take))
            data = data.dropFirst(take)
        }
    } else {
        messages += parser.feed(text)
    }
    messages += parser.finish()
    return messages
}

// MARK: - Requests

enum Fixture {
    /// A request shaped the way `PromptBuilder` will shape one: the fixed
    /// instruction line first, then the envelope (PLAN §4.5, G8).
    static func request(user: String = "Rewrite the text inside <selection>.\n\n<selection>hi</selection>")
        -> Request
    {
        Request(profile: .readOnly, system: "You are Glint.", user: user, model: "sonnet", effort: .low)
    }
}

// MARK: - The live captures, when this machine has them

/// The `.local.jsonl` captures from the M0 spike run (ENGINES §4a).
///
/// They are gitignored — they contain real model output — so every test that
/// uses them is gated on their presence and is simply absent in CI. The
/// scrubbed `WireFixtures` cover the same shapes and always run; these add the
/// one thing a scrub cannot: the full 150- and 284-line streams exactly as the
/// CLI wrote them.
enum LocalCaptures {
    /// Whether the owner's checklist, a private working file until 1.0, is
    /// in this checkout: the public repository has none, and the tests that
    /// read it are skipped there.
    static var hasOwnerChecks: Bool {
        FileManager.default.fileExists(atPath: repositoryRoot.appending(path: "docs/OWNER-CHECKS.md").path)
    }

    static let repositoryRoot: URL = {
        var url = URL(fileURLWithPath: #filePath)
        // …/Packages/GlintEngines/Tests/GlintEnginesTests/TestSupport.swift
        for _ in 0 ..< 5 { url.deleteLastPathComponent() }
        return url
    }()

    static var fixturesDirectory: URL {
        repositoryRoot.appending(path: "Tools").appending(path: "fixtures")
    }

    /// The capture files, without their `.meta` sidecars. Only the M0 spike's
    /// (`claude-*.local.jsonl`): `spike-act.py`'s captures (`act-*`) are of
    /// sessions with tools and connectors loaded, which these Read-mode
    /// assertions must not be run on — on the owner's Mac they sit beside
    /// the M0 ones.
    static var captures: [URL] {
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: fixturesDirectory,
            includingPropertiesForKeys: nil
        )) ?? []
        return contents
            .filter { $0.lastPathComponent.hasPrefix("claude-") }
            .filter { $0.lastPathComponent.hasSuffix(".local.jsonl") }
            .filter { !$0.lastPathComponent.contains(".meta.") }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func sidecar(for capture: URL) -> URL {
        let name = capture.lastPathComponent.replacingOccurrences(
            of: ".local.jsonl",
            with: ".meta.local.jsonl"
        )
        return capture.deletingLastPathComponent().appending(path: name)
    }

    static var areAvailable: Bool { !captures.isEmpty }

    static func lines(of capture: URL) -> [String] {
        guard let text = try? String(contentsOf: capture, encoding: .utf8) else { return [] }
        return text.split(separator: "\n", omittingEmptySubsequences: true).map(String.init)
    }
}

// MARK: - Deterministic sleeping

/// Records what a component asked to sleep for, and returns instantly.
///
/// The durations are the assertion: a test proves the fake asked for 30 s of
/// silence without the suite taking 30 s.
final class SleepRecorder: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Duration] = []

    var durations: [Duration] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    private func record(_ duration: Duration) {
        lock.lock()
        recorded.append(duration)
        lock.unlock()
    }

    var sleeper: @Sendable (Duration) async throws -> Void {
        { [self] duration in record(duration) }
    }
}

/// Returns instantly the first time, then parks.
///
/// This is how a test makes a **cancellation** the thing that ends a turn: one
/// delta lands, the playback then waits, and whatever the test does next is
/// unambiguously what terminated the stream. Without the park, an instant
/// sleeper can finish the whole capture first, the stream terminates as
/// `.finished`, and a test about cancellation asserts nothing.
///
/// It parks **exactly once**, on the second tick, and is instant either side of
/// that — so a test that starts a further turn on the same engine (to prove it
/// is not stuck on `.busy`) does not wait again. The park is cancellable, and
/// it gives up rather than waiting forever, so a cancellation that never
/// arrives fails in seconds instead of hanging the suite.
final class ParkAfterFirstTick: @unchecked Sendable {
    private let lock = NSLock()
    private var ticks = 0

    private func tick() -> Int {
        lock.lock()
        defer { lock.unlock() }
        ticks += 1
        return ticks
    }

    var sleeper: @Sendable (Duration) async throws -> Void {
        { [self] _ in
            guard tick() == 2 else { return }
            try await Task.sleep(for: .seconds(5))
            throw CancellationError()
        }
    }
}
