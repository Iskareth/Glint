//  LiveCaptureTests.swift — the parser against the unscrubbed M0 captures.
//
//  These run only on a machine that has `Tools/fixtures/*.local.jsonl`: the
//  captures hold real model output, so they are gitignored and absent in CI.
//  `WireFixtures` covers the same shapes and always runs; what these add is
//  volume — 150 and 284 lines exactly as the CLI wrote them, including every
//  event type the run produced.
//
//  They read files. They spawn nothing, and they never re-run a spike: the
//  captures on disk are the measurement (CLAUDE.md, "Spikes").

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

@Suite(
    "stream-json against the live M0 captures",
    .enabled(if: LocalCaptures.areAvailable, "no Tools/fixtures/*.local.jsonl on this machine")
)
struct LiveCaptureTests {
    @Test("every line of every capture parses, and none of it is drift")
    func noDrift() throws {
        for capture in LocalCaptures.captures {
            let lines = LocalCaptures.lines(of: capture)
            #expect(lines.count > 100, "\(capture.lastPathComponent) looks truncated")

            let messages = parseAll(lines)
            #expect(messages.count == lines.count, "\(capture.lastPathComponent): a line went missing")
            #expect(
                messages.drifts.isEmpty,
                "\(capture.lastPathComponent) drifted: \(messages.drifts.map(\.tag))"
            )
        }
    }

    @Test("every init in both captures passes the read-only invariants")
    func everyInitPassesG1() throws {
        var initCount = 0
        for capture in LocalCaptures.captures {
            for event in parseAll(LocalCaptures.lines(of: capture)).inits {
                initCount += 1
                #expect(event.invariantFailure(for: .readOnly) == nil)
                #expect(event.apiKeySource == "none", "the run must have been on subscription auth")
                #expect(event.cliVersion == "2.1.278")
                #expect(event.advertises(ControlRequest.receiptCapability))
            }
        }
        // 15 Sonnet + 14 Haiku (ENGINES §5.1 Q6).
        #expect(initCount == 29, "expected the 29 recorded init events, saw \(initCount)")
    }

    @Test("each capture holds exactly one interrupted turn, and its result has no text")
    func interruptedResults() throws {
        for capture in LocalCaptures.captures {
            let results = parseAll(LocalCaptures.lines(of: capture)).results
            let interrupted = results.filter(\.isInterruptedTurn)

            #expect(interrupted.count == 1, "\(capture.lastPathComponent)")
            #expect(interrupted.first?.text == nil)
            // The only error result in the whole run is that interrupt
            // (ENGINES §5.1 Q5).
            #expect(results.filter(\.isError).count == 1)
        }
    }

    @Test("the local_command results are recognised as not being model turns")
    func localCommands() throws {
        for capture in LocalCaptures.captures {
            let results = parseAll(LocalCaptures.lines(of: capture)).results
            let local = results.filter(\.isLocalCommand)

            #expect(local.count >= 5, "\(capture.lastPathComponent): five /clear results per run")
            for result in local {
                #expect(result.numTurns == 0)
                #expect(result.durationAPIMilliseconds == 0)
            }
        }
    }

    @Test("a thinking model's deltas never reach the text stream")
    func thinkingIsNotText() throws {
        let haiku = LocalCaptures.captures.first { $0.lastPathComponent.contains("haiku") }
        guard let haiku else { return }

        let messages = parseAll(LocalCaptures.lines(of: haiku))
        let thinking = messages.filter { $0.tag == "thinking" }
        // 30 thinking deltas in 8 turns (ENGINES §4a L2).
        #expect(thinking.count == 30)
        #expect(!messages.deltaText.contains("\u{0000}"))
        #expect(messages.filter { $0.tag == "delta" }.count == 95)
    }

    @Test("the capture parses identically however the bytes are chunked")
    func chunkingIsIrrelevant() throws {
        for capture in LocalCaptures.captures {
            let lines = LocalCaptures.lines(of: capture)
            let whole = parseAll(lines)
            #expect(parseAll(lines, chunkedBy: 1).tags == whole.tags)
            #expect(parseAll(lines, chunkedBy: 8192).deltaText == whole.deltaText)
        }
    }

    @Test("the control receipt and the conversation reset are both recognised")
    func controlAndReset() throws {
        for capture in LocalCaptures.captures {
            let tags = parseAll(LocalCaptures.lines(of: capture)).tags
            #expect(tags.filter { $0 == "control_response" }.count == 1)
            #expect(tags.filter { $0 == "conversation_reset" }.count == 5)
            #expect(tags.contains("rate_limit"))
        }
    }
}
