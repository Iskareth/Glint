//  FakeCapture.swift — one recorded turn, as a timeline.
//
//  WHY TIMINGS COME FROM A RECORDING
//  A prototype whose deltas arrive on invented sleeps teaches the wrong thing:
//  the M1 sign-off gate is the user judging the *feel* on their own Mac
//  (PLAN §7 M1), and the feel is mostly the shape of the first second. So
//  every offset here is either read out of a capture at load time or copied
//  from one of the measured anchors in ENGINES §4a.
//
//  HOW A CAPTURE IS TURNED INTO A TIMELINE
//  A capture holds **no per-line receive timestamp** — the only timestamps
//  inside the recorded lines are on `assistant` lines, three in a 22-line
//  turn, which would collapse a 1.6 s turn into 90 ms. The `.meta` sidecar is
//  what carries real time: per turn it records `init_ms`, `ttft_ms`,
//  `message_stop_ms` and `result_ms`, measured from the moment the message was
//  written to stdin. So, exactly as `Tools/fake-claude.sh` does it:
//
//    - the first text delta is pinned at `ttft_ms`;
//    - `message_stop` is pinned at `message_stop_ms`;
//    - the lines between those two pins are spread evenly across the gap;
//    - `.done` is pinned at `result_ms`.
//
//  The turn's start latency, its time to first token and its total duration
//  are therefore the recorded measurements. **The spacing of individual deltas
//  inside the stream is an even fill, not the recorded spacing** — the capture
//  cannot say more than that, and this comment is here so nobody later reads
//  an even fill as a measurement.
//
//  WHAT IS NOT REPLAYED
//  The model's words. A capture is real model output and is gitignored
//  (`*.local.*`); the built-in captures below pair **recorded timings and
//  recorded chunk boundaries** with text written for this file. Nothing the
//  model actually wrote is committed (CLAUDE.md, "Never do this").

import Foundation
import GlintCore

/// One turn, replayable.
public struct FakeCapture: Sendable, Equatable {
    public struct Delta: Sendable, Equatable {
        public let text: String
        /// From the moment the request was sent.
        public let offset: Duration

        public init(text: String, offset: Duration) {
            self.text = text
            self.offset = offset
        }
    }

    public let deltas: [Delta]
    /// When `.done` arrives, from the moment the request was sent.
    public let completion: Duration
    public let usage: Usage?
    /// Where these numbers came from, in one line. Printed by the Inspector
    /// and by the tests, so a reader never has to guess whether a figure is
    /// measured or invented.
    public let provenance: String

    public init(deltas: [Delta], completion: Duration, usage: Usage?, provenance: String) {
        self.deltas = deltas
        self.completion = completion
        self.usage = usage
        self.provenance = provenance
    }

    public var text: String { deltas.map(\.text).joined() }

    /// Time to first token — the number the product promise is judged on
    /// (PLAN §3.1 principle 2).
    public var timeToFirstToken: Duration? { deltas.first?.offset }
}

// MARK: - Building one from measured anchors

public extension FakeCapture {
    /// The even-fill construction described at the top of this file.
    ///
    /// - Parameters:
    ///   - chunks: the delta texts, in order.
    ///   - firstDelta: measured `ttft_ms`.
    ///   - lastDelta: when the final delta lands. Derived from
    ///     `message_stop_ms` by the loader; stated directly by the built-ins.
    ///   - completion: measured `result_ms`.
    static func evenlyPaced(
        chunks: [String],
        firstDelta: Duration,
        lastDelta: Duration,
        completion: Duration,
        usage: Usage?,
        provenance: String
    ) -> FakeCapture {
        guard !chunks.isEmpty else {
            return FakeCapture(deltas: [], completion: completion, usage: usage, provenance: provenance)
        }
        let first = Double(firstDelta.milliseconds)
        let last = max(Double(lastDelta.milliseconds), first)
        let step = chunks.count > 1 ? (last - first) / Double(chunks.count - 1) : 0

        let deltas = chunks.enumerated().map { index, text in
            Delta(text: text, offset: .milliseconds(Int((first + step * Double(index)).rounded())))
        }
        return FakeCapture(
            deltas: deltas,
            completion: max(completion, deltas.last?.offset ?? .zero),
            usage: usage,
            provenance: provenance
        )
    }

    /// Split `text` at the recorded chunk boundaries of a real turn.
    ///
    /// The lengths are what the provider actually emitted; the characters are
    /// not. That is the whole trick that lets a committed fixture have a real
    /// rhythm without carrying real output.
    static func chunk(_ text: String, atLengths lengths: [Int]) -> [String] {
        var chunks: [String] = []
        var remaining = Substring(text)
        for length in lengths.dropLast() {
            guard !remaining.isEmpty else { break }
            let cut = remaining.index(remaining.startIndex, offsetBy: max(0, length), limitedBy: remaining.endIndex)
                ?? remaining.endIndex
            chunks.append(String(remaining[remaining.startIndex ..< cut]))
            remaining = remaining[cut...]
        }
        if !remaining.isEmpty { chunks.append(String(remaining)) }
        return chunks
    }
}

// MARK: - Loading one from a real capture on disk

public enum FakeCaptureError: Error, Sendable, Equatable {
    case unreadable(path: String)
    case noSuchPhase(String, available: [String])
    case noDeltas(phase: String)
    case unreadableSidecar(path: String)
}

public extension FakeCapture {
    /// Load one turn out of a `spike-claude.py --record` capture and its
    /// `.meta` sidecar.
    ///
    /// This is the path the tests drive over the real captures on the dev Mac
    /// (`Tools/fixtures/claude-*.local.jsonl`). It reads files; it never
    /// spawns anything and never touches the network.
    static func load(
        captureURL: URL,
        metaURL: URL,
        phase: String
    ) throws -> FakeCapture {
        guard let captureText = try? String(contentsOf: captureURL, encoding: .utf8) else {
            throw FakeCaptureError.unreadable(path: captureURL.path)
        }
        guard let metaText = try? String(contentsOf: metaURL, encoding: .utf8) else {
            throw FakeCaptureError.unreadableSidecar(path: metaURL.path)
        }

        let turns = TurnRecord.all(inSidecar: metaText)
        guard let turn = turns.first(where: { $0.phase == phase }) else {
            throw FakeCaptureError.noSuchPhase(phase, available: turns.map(\.phase))
        }

        let lines = captureText.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        // The sidecar's line numbers are 1-based and inclusive.
        let start = max(1, turn.lineStart) - 1
        let end = min(lines.count, turn.lineEnd)
        guard start < end else { throw FakeCaptureError.noDeltas(phase: phase) }

        var parser = StreamJSONParser()
        var chunks: [String] = []
        var deltaLineNumbers: [Int] = []
        var messageStopLine: Int?
        var usage: Usage?

        for index in start ..< end {
            let lineNumber = index + 1
            for message in parser.feed(lines[index] + "\n") {
                switch message {
                case let .textDelta(text):
                    chunks.append(text)
                    deltaLineNumbers.append(lineNumber)
                case .messageStop:
                    messageStopLine = lineNumber
                case let .result(result):
                    usage = result.usage ?? usage
                default:
                    continue
                }
            }
        }

        guard !chunks.isEmpty, let firstDeltaLine = deltaLineNumbers.first else {
            throw FakeCaptureError.noDeltas(phase: phase)
        }

        // Pin the first delta at ttft, `message_stop` at message_stop_ms, and
        // spread the lines between them evenly — then the last delta lands
        // wherever that fill puts it.
        let ttft = turn.ttftMilliseconds ?? 0
        let stop = turn.messageStopMilliseconds ?? turn.resultMilliseconds ?? ttft
        let lineGaps = max(1, (messageStopLine ?? (deltaLineNumbers.last ?? firstDeltaLine)) - firstDeltaLine)
        let perLine = (stop - ttft) / Double(lineGaps)
        let lastDelta = ttft + perLine * Double((deltaLineNumbers.last ?? firstDeltaLine) - firstDeltaLine)

        return .evenlyPaced(
            chunks: chunks,
            firstDelta: .milliseconds(Int(ttft.rounded())),
            lastDelta: .milliseconds(Int(lastDelta.rounded())),
            completion: .milliseconds(Int((turn.resultMilliseconds ?? stop).rounded())),
            usage: usage,
            provenance: "\(captureURL.lastPathComponent) phase \(phase) (anchors from the .meta sidecar)"
        )
    }

    /// One `turn` record of a `.meta` sidecar — the four measured offsets and
    /// the line range they apply to.
    struct TurnRecord: Sendable, Equatable {
        public let phase: String
        public let lineStart: Int
        public let lineEnd: Int
        public let ttftMilliseconds: Double?
        public let messageStopMilliseconds: Double?
        public let resultMilliseconds: Double?

        static func all(inSidecar text: String) -> [TurnRecord] {
            text.split(separator: "\n").compactMap { line in
                guard let data = line.data(using: .utf8),
                      let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      object["record"] as? String == "turn",
                      let phase = object["phase"] as? String,
                      let lineStart = object["line_start"] as? Int,
                      let lineEnd = object["line_end"] as? Int
                else { return nil }
                return TurnRecord(
                    phase: phase,
                    lineStart: lineStart,
                    lineEnd: lineEnd,
                    ttftMilliseconds: object["ttft_ms"] as? Double,
                    messageStopMilliseconds: object["message_stop_ms"] as? Double,
                    resultMilliseconds: object["result_ms"] as? Double
                )
            }
        }
    }
}

// MARK: - The built-in captures

public extension FakeCapture {
    /// An act's values turn (M8, DESIGN decision 199): one JSON object whose
    /// keys are exactly `keys`, each a string, in `ActValuesParser`'s
    /// contract, so `Tools/run.sh --simulated` shows the Review card at no
    /// cost. The words are written for this file, about nothing real, and
    /// hold no link, address, mention or issue key, so the sanitiser finds
    /// nothing and auto can be walked too. The timings are the reply's.
    static func actValues(keys: [String]) -> FakeCapture {
        var members: [String: JSONValue] = [:]
        for key in keys {
            members[key] = .string(actValuesSample(for: key))
        }
        let reply = JSONValue.object(members).encoded() ?? "{}"
        return .evenlyPaced(
            chunks: chunk(reply, atLengths: Array(repeating: 40, count: reply.count / 40 + 1)),
            firstDelta: .milliseconds(671),
            lastDelta: .milliseconds(1115),
            completion: .milliseconds(1262),
            usage: Usage(inputTokens: 3, outputTokens: 40, cacheReadTokens: 0),
            provenance: "timings: ENGINES §4a, sonnet task:reply#1, 2026-09-19; text: act values written for this file"
        )
    }

    /// A short line for a title-like field, a sentence for anything else.
    private static func actValuesSample(for key: String) -> String {
        switch key.lowercased() {
        case "title", "name", "summary":
            "Revised section goes out this afternoon"
        default:
            "The revised section is nearly done and goes out this afternoon. Anything still open is flagged with it."
        }
    }


    /// ⌘S's draft (M9 lane M): a reply in `MemoryDraft`'s five-line
    /// contract, so `Tools/run.sh --simulated` shows the card at no cost.
    /// The timings are the reply's (`reply` below); the text is written for
    /// this file, about nothing real.
    static let memoryDraft = FakeCapture.evenlyPaced(
        chunks: chunk(
            "TITLE: Revised section timing\nNOTE: The revised section is nearly done and goes out this "
                + "afternoon. Anything still open will be flagged with it.\nPEOPLE: none\nPROJECTS: Revised "
                + "section\nTOPICS: Deadlines",
            atLengths: [30, 40, 40, 40, 40, 40]
        ),
        firstDelta: .milliseconds(671),
        lastDelta: .milliseconds(1115),
        completion: .milliseconds(1262),
        usage: Usage(inputTokens: 3, outputTokens: 40, cacheReadTokens: 0),
        provenance: "timings: ENGINES §4a, sonnet task:reply#1, 2026-09-19; text: a memory draft written for this file"
    )

    /// A rewrite, the headline task of the product.
    ///
    /// Anchors and chunk boundaries: `claude-sonnet-20260919-224804`, phase
    /// `task:rewrite#1` (ENGINES §4a L1) — `ttft_ms` 1036.4,
    /// `message_stop_ms` 1595.0, `result_ms` 1622.9; 11 text deltas on lines
    /// 5–15 with `message_stop` on line 19, so the even fill is 39.9 ms per
    /// line and the last delta lands at 1435 ms. Text written for this file.
    static let rewrite = FakeCapture.evenlyPaced(
        // 139 characters, the length the recorded chunk boundaries add up to,
        // so the eleventh chunk is the recorded 23 and not a remainder.
        chunks: chunk(
            "Thanks for the nudge. The revised section is very nearly done — I'll send it over this "
                + "afternoon and flag anything that is still left open.",
            atLengths: [2, 23, 18, 29, 19, 3, 11, 5, 3, 3, 23]
        ),
        firstDelta: .milliseconds(1036),
        lastDelta: .milliseconds(1435),
        completion: .milliseconds(1623),
        usage: Usage(inputTokens: 2, outputTokens: 47, cacheReadTokens: 0),
        provenance: "timings: ENGINES §4a, sonnet task:rewrite#1, 2026-09-19; text: written for this file"
    )

    /// A short reply. Same run, phase `task:reply#1`: `ttft_ms` 671.3,
    /// `message_stop_ms` 1251.6, `result_ms` 1261.7; 14 deltas on lines 30–43
    /// with `message_stop` on line 47, so 34.1 ms per line and the last delta
    /// at 1115 ms.
    static let reply = FakeCapture.evenlyPaced(
        // 174 characters, again the sum of the recorded chunk lengths.
        chunks: chunk(
            "Happy to help. Tuesday afternoon works nicely on this side — shall we say two o'clock? "
                + "I'll bring the revised numbers with me, and a short summary of where the review landed.",
            atLengths: [16, 10, 3, 9, 11, 15, 15, 5, 6, 23, 15, 19, 24, 3]
        ),
        firstDelta: .milliseconds(671),
        lastDelta: .milliseconds(1115),
        completion: .milliseconds(1262),
        usage: Usage(inputTokens: 3, outputTokens: 52, cacheReadTokens: 0),
        provenance: "timings: ENGINES §4a, sonnet task:reply#1, 2026-09-19; text: written for this file"
    )

    /// A summary — the longest of the three, and the one that makes the panel
    /// grow while streaming. Same run, phase `task:summary#1`: `ttft_ms`
    /// 655.3, `message_stop_ms` 1182.6, `result_ms` 1192.7; 11 deltas on lines
    /// 57–67 with `message_stop` on line 71, so 37.7 ms per line and the last
    /// delta at 1032 ms.
    static let summary = FakeCapture.evenlyPaced(
        // 227 characters, the sum of the recorded chunk lengths.
        chunks: chunk(
            "The thread agrees on the scope but not on the date. Two people want the review before the "
                + "release and one wants it after, and nobody has picked an owner yet. The decision that "
                + "is actually waiting on someone is who signs it off.",
            atLengths: [18, 31, 20, 26, 19, 16, 14, 22, 23, 11, 27]
        ),
        firstDelta: .milliseconds(655),
        lastDelta: .milliseconds(1032),
        completion: .milliseconds(1193),
        usage: Usage(inputTokens: 4, outputTokens: 61, cacheReadTokens: 0),
        provenance: "timings: ENGINES §4a, sonnet task:summary#1, 2026-09-19; text: written for this file"
    )

    /// A turn that produces only whitespace. `Coordinator` is what turns this
    /// into `.emptyResult` — an engine never emits that kind
    /// (ARCHITECTURE §3.2) — so the fake emits a well-formed `.done` and lets
    /// the app make the decision it owns.
    static let empty = FakeCapture(
        deltas: [Delta(text: "\n  \n", offset: .milliseconds(655))],
        completion: .milliseconds(700),
        usage: Usage(inputTokens: 4, outputTokens: 1, cacheReadTokens: 0),
        provenance: "shape only: a turn whose text is all whitespace (DESIGN §4.2)"
    )

    /// The long turn the interrupt probe used. Its recorded half is
    /// `interrupt:long`: `ttft_ms` 702.6, **no `message_stop`** (the turn was
    /// interrupted), `result_ms` 1122.1. Here it runs long enough for a person
    /// to press Esc — this is the turn the interrupt demo is watched on.
    ///
    /// **Its length is extended; its cadence is not.** The duration comes from
    /// the number of chunks, at the measured per-delta spacing — not from
    /// stretching the spacing to fill a chosen duration, which would show the
    /// user a stream at a fraction of the rate the product delivers and teach
    /// the wrong thing in the one turn they watch long enough to form an
    /// impression of streaming speed. (It is not the turn that exercises the
    /// 20 s no-delta deadline either: `FakeTurn.stalls` owns that.)
    static let longAnswer: FakeCapture = {
        // 40 repetitions of a 73-character sentence — 2,920 characters, which
        // is what 21 repetitions of the recorded `rewrite` chunk pattern
        // (139 characters a cycle, 231 chunks) consume.
        let chunks = FakeCapture.chunk(
            String(repeating: "This answer keeps going so that an interrupt has something to interrupt. ", count: 40),
            atLengths: Array(repeating: [2, 23, 18, 29, 19, 3, 11, 5, 3, 3, 23], count: 21).flatMap { $0 }
        )
        // 37 ms per delta: the mean of the three measured per-line figures
        // (39.9 / 34.1 / 37.7 ms on rewrite / reply / summary), which puts this
        // capture at ~343 characters a second, inside the ~350 of §4a.
        let lastDelta = Duration.milliseconds(703 + 37 * (chunks.count - 1))
        return FakeCapture.evenlyPaced(
            chunks: chunks,
            firstDelta: .milliseconds(703),
            // 165 ms of settle after the last delta: the mean of the three
            // measured last-delta → `result` gaps (188 / 147 / 161 ms).
            lastDelta: lastDelta,
            completion: lastDelta + .milliseconds(165),
            usage: nil,
            provenance: "ttft: ENGINES §4a, sonnet interrupt:long, 2026-09-19; cadence: the 34–40 ms/delta "
                + "measured on the three task turns; length extended on purpose"
        )
    }()
}

// MARK: - Duration helpers

extension Duration {
    var milliseconds: Int {
        let components = self.components
        return Int(components.seconds * 1000 + components.attoseconds / 1_000_000_000_000_000)
    }
}
