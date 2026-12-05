//  FakeCaptureTests.swift — the timeline, and where its numbers come from.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

@Suite("FakeCapture: building a timeline")
struct FakeCaptureTests {
    @Test("chunking at recorded lengths loses nothing")
    func chunking() {
        let text = "Thanks for the nudge. The revised section is nearly done."
        let chunks = FakeCapture.chunk(text, atLengths: [2, 23, 18, 29])
        #expect(chunks.joined() == text)
        #expect(chunks.first == "Th")
        #expect(chunks.count <= 4)

        // Degenerate inputs do not lose characters either.
        #expect(FakeCapture.chunk(text, atLengths: [1]).joined() == text)
        #expect(FakeCapture.chunk("", atLengths: [5, 5]).isEmpty)
    }

    @Test("an even fill puts the first delta on ttft and the last on the stop anchor")
    func evenFill() throws {
        let capture = FakeCapture.evenlyPaced(
            chunks: ["a", "b", "c", "d", "e"],
            firstDelta: .milliseconds(1000),
            lastDelta: .milliseconds(1400),
            completion: .milliseconds(1600),
            usage: nil,
            provenance: "test"
        )
        #expect(capture.deltas.map { $0.offset.milliseconds } == [1000, 1100, 1200, 1300, 1400])
        #expect(capture.completion == .milliseconds(1600))
        #expect(capture.timeToFirstToken == .milliseconds(1000))
    }

    @Test("completion is never before the last delta")
    func completionIsMonotonic() {
        let capture = FakeCapture.evenlyPaced(
            chunks: ["a", "b"],
            firstDelta: .milliseconds(500),
            lastDelta: .milliseconds(900),
            completion: .milliseconds(100),
            usage: nil,
            provenance: "test"
        )
        #expect(capture.completion >= (capture.deltas.last?.offset ?? .zero))
    }

    @Test("the built-in captures carry the measured anchors of ENGINES §4a")
    func builtInAnchors() {
        // These are the numbers the M1 sign-off is judged against, so they are
        // pinned here rather than left to drift with an edit.
        #expect(FakeCapture.rewrite.deltas.count == 11)
        #expect(FakeCapture.rewrite.timeToFirstToken == .milliseconds(1036))
        #expect(FakeCapture.rewrite.completion == .milliseconds(1623))

        #expect(FakeCapture.reply.deltas.count == 14)
        #expect(FakeCapture.reply.timeToFirstToken == .milliseconds(671))
        #expect(FakeCapture.reply.completion == .milliseconds(1262))

        #expect(FakeCapture.summary.deltas.count == 11)
        #expect(FakeCapture.summary.timeToFirstToken == .milliseconds(655))
        #expect(FakeCapture.summary.completion == .milliseconds(1193))

        // Every measured TTFT in the run is inside the L1 range for the three
        // task turns (655–1036 ms). A capture outside it would be inventing a
        // latency the product has not earned.
        for capture in [FakeCapture.rewrite, FakeCapture.reply, FakeCapture.summary] {
            let ttft = capture.timeToFirstToken?.milliseconds ?? 0
            #expect((655 ... 1036).contains(ttft))
            #expect(!capture.text.isEmpty)
            #expect(capture.provenance.contains("ENGINES §4a"))
        }
    }

    @Test("the long answer streams at the measured cadence, not a stretched one")
    func longAnswerCadence() {
        // This is the capture the interrupt demo is watched on, so it is the
        // one turn the user looks at long enough to form an impression of
        // streaming speed. Its length is invented; its pacing must not be.
        let capture = FakeCapture.longAnswer
        let offsets = capture.deltas.map { $0.offset.milliseconds }
        let gaps = zip(offsets, offsets.dropFirst()).map { $1 - $0 }
        let meanGap = Double(gaps.reduce(0, +)) / Double(gaps.count)

        // The three §4a task turns ran at 34.1, 37.7 and 39.9 ms per line.
        #expect((34.0 ... 40.0).contains(meanGap), "mean gap \(meanGap) ms is outside the measured band")

        let span = Double((offsets.last ?? 0) - (offsets.first ?? 0)) / 1000
        let charactersPerSecond = Double(capture.text.count) / span
        // ~350 characters a second on the measured turns.
        #expect((300.0 ... 400.0).contains(charactersPerSecond), "\(charactersPerSecond) chars/s")

        #expect(capture.timeToFirstToken == .milliseconds(703), "ttft is the one recorded anchor it keeps")
        #expect(capture.completion > .seconds(8), "long enough to press Esc against")
        #expect(capture.provenance.contains("cadence"), "the provenance has to disclose where the pacing came from")
    }

    @Test("deltas arrive in order and never go backwards")
    func monotonicOffsets() {
        for capture in [FakeCapture.rewrite, FakeCapture.reply, FakeCapture.summary, FakeCapture.longAnswer] {
            let offsets = capture.deltas.map { $0.offset.milliseconds }
            #expect(offsets == offsets.sorted(), "\(capture.provenance) is out of order")
        }
    }
}

// MARK: - Against the real captures, when this machine has them

@Suite(
    "FakeCapture: loaded from a live capture",
    .enabled(if: LocalCaptures.areAvailable, "no Tools/fixtures/*.local.jsonl on this machine")
)
struct FakeCaptureLoadingTests {
    @Test("a real turn loads with its measured anchors")
    func loadRewriteTurn() throws {
        let capture = try #require(LocalCaptures.captures.first { $0.lastPathComponent.contains("sonnet") })
        let timeline = try FakeCapture.load(
            captureURL: capture,
            metaURL: LocalCaptures.sidecar(for: capture),
            phase: "task:rewrite#1"
        )

        #expect(timeline.deltas.count == 11)
        // ttft_ms 1036.43 and result_ms 1622.89, rounded to the millisecond.
        #expect(timeline.timeToFirstToken == .milliseconds(1036))
        #expect(timeline.completion == .milliseconds(1623))
        #expect(timeline.usage?.outputTokens == 47)
        #expect(timeline.provenance.contains("task:rewrite#1"))

        // The built-in capture is this one, with the words replaced — so the
        // shape must match exactly.
        #expect(timeline.deltas.map(\.offset) == FakeCapture.rewrite.deltas.map(\.offset))
        #expect(timeline.deltas.map(\.text.count) == FakeCapture.rewrite.deltas.map(\.text.count))
    }

    @Test("an unknown phase names the ones that exist")
    func unknownPhase() throws {
        let capture = try #require(LocalCaptures.captures.first)
        #expect(throws: FakeCaptureError.self) {
            try FakeCapture.load(
                captureURL: capture,
                metaURL: LocalCaptures.sidecar(for: capture),
                phase: "task:nonesuch"
            )
        }
    }

    @Test("a missing file is an error, not a crash")
    func missingFile() {
        #expect(throws: FakeCaptureError.self) {
            try FakeCapture.load(
                captureURL: URL(fileURLWithPath: "/nonexistent/capture.jsonl"),
                metaURL: URL(fileURLWithPath: "/nonexistent/capture.meta.jsonl"),
                phase: "task:rewrite#1"
            )
        }
    }
}
