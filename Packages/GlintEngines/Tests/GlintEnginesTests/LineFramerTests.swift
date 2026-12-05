//  LineFramerTests.swift — the newline framing both engines share.
//
//  `StreamJSONTests` already pins the framing through the stream-json parser;
//  these pin the framer on its own, because the JSON-RPC decoder relies on the
//  same contract without any of stream-json's routing in between.

import Foundation
import Testing
@testable import GlintEngines

/// Feeds `text` through a framer in `chunkSize`-byte reads, then finishes.
func frames(of text: String, chunkedBy chunkSize: Int? = nil, maxLineBytes: Int = 1 << 20)
    -> [LineFramer.Frame]
{
    var framer = LineFramer(maxLineBytes: maxLineBytes)
    var frames: [LineFramer.Frame] = []
    var data = Data(text.utf8)
    if let chunkSize {
        while !data.isEmpty {
            let take = min(chunkSize, data.count)
            frames += framer.feed(data.prefix(take))
            data = data.dropFirst(take)
        }
    } else {
        frames += framer.feed(data)
    }
    frames += framer.finish()
    return frames
}

extension LineFramer.Frame {
    /// The line as text, or a marker for a dropped one — for comparing
    /// sequences at a glance.
    var text: String {
        switch self {
        case let .line(data): String(decoding: data, as: UTF8.self)
        case .oversized: "<oversized>"
        }
    }
}

@Suite("LineFramer")
struct LineFramerTests {
    @Test("lines come out whole however the bytes are chunked")
    func chunkingDoesNotMatter() {
        let text = "{\"a\":1}\n{\"b\":\"two\"}\n\n{\"c\":[3]}\n"
        let whole = frames(of: text).map(\.text)
        #expect(whole == ["{\"a\":1}", "{\"b\":\"two\"}", "{\"c\":[3]}"])
        for size in [1, 2, 3, 5, 7, 64] {
            #expect(frames(of: text, chunkedBy: size).map(\.text) == whole)
        }
    }

    @Test("a half-written line yields nothing until its newline arrives")
    func noFrameBeforeNewline() {
        var framer = LineFramer(maxLineBytes: 1024)
        #expect(framer.feed(Data("{\"half\":".utf8)).isEmpty)
        #expect(framer.bufferedByteCount == 8)
        #expect(framer.feed(Data("true}\n".utf8)).map(\.text) == ["{\"half\":true}"])
        #expect(framer.bufferedByteCount == 0)
    }

    @Test("a trailing CR is stripped, and blank or whitespace-only lines are not frames")
    func crlfAndBlankLines() {
        #expect(frames(of: "\n\r\n  \t \n{\"x\":1}\r\n   \n").map(\.text) == ["{\"x\":1}"])
    }

    @Test("only one trailing CR is stripped; a CR inside a line is the line's")
    func onlyTheTrailingCR() {
        #expect(frames(of: "a\rb\r\r\n").map(\.text) == ["a\rb\r"])
    }

    @Test("finish() flushes a last line with no newline, then the framer is empty and reusable")
    func finishFlushesAndResets() {
        var framer = LineFramer(maxLineBytes: 1024)
        #expect(framer.feed(Data("{\"last\":1}".utf8)).isEmpty)
        #expect(framer.finish().map(\.text) == ["{\"last\":1}"])
        #expect(framer.finish().isEmpty)
        #expect(framer.bufferedByteCount == 0)
        #expect(framer.feed(Data("next\n".utf8)).map(\.text) == ["next"])
    }

    @Test("finish() on a blank tail yields nothing")
    func finishOnBlankTail() {
        var framer = LineFramer(maxLineBytes: 1024)
        #expect(framer.feed(Data("  \r".utf8)).isEmpty)
        #expect(framer.finish().isEmpty)
    }

    @Test("a line past the cap is dropped once, its tail discarded, and the next line survives")
    func oversizedLineIsDroppedAndTheStreamRecovers() {
        var framer = LineFramer(maxLineBytes: 16)
        let runaway = String(repeating: "x", count: 40)
        var out = framer.feed(Data(runaway.utf8))
        #expect(out == [.oversized(bytes: 40)])
        #expect(framer.bufferedByteCount == 0)
        // More of the same line: still discarded, and not reported twice.
        out = framer.feed(Data((runaway + "\n{\"ok\":1}\n").utf8))
        #expect(out.map(\.text) == ["{\"ok\":1}"])
    }

    @Test("finish() during a discarded line yields nothing, not the line's fragment")
    func finishWhileDiscarding() {
        var framer = LineFramer(maxLineBytes: 8)
        #expect(framer.feed(Data(String(repeating: "y", count: 20).utf8)) == [.oversized(bytes: 20)])
        #expect(framer.feed(Data("yyyy".utf8)).isEmpty)
        #expect(framer.finish().isEmpty)
        // And it is not still discarding afterwards.
        #expect(framer.feed(Data("z\n".utf8)).map(\.text) == ["z"])
    }

    @Test("a line past the cap is dropped however it is chunked — whole, split, or ended by finish()")
    func theCapDoesNotDependOnChunking() {
        let long = String(repeating: "x", count: 40)
        let text = "{\"before\":1}\n" + long + "\n{\"after\":2}\n"
        let expected = ["{\"before\":1}", "<oversized>", "{\"after\":2}"]
        // One read holds the whole long line *and* its newline: the cap must
        // still apply. Before this rule, it applied only to a line that was
        // still waiting for its newline, so the same stdout produced a line
        // or a drop depending on where the pipe happened to split it.
        #expect(frames(of: text, maxLineBytes: 16).map(\.text) == expected)
        for size in [1, 7, 16, 17, 41, 64] {
            #expect(frames(of: text, chunkedBy: size, maxLineBytes: 16).map(\.text) == expected)
        }
        // A last line with no newline is held to the same cap.
        #expect(frames(of: long, maxLineBytes: 16).map(\.text) == ["<oversized>"])
    }

    @Test("a line exactly at the cap is kept")
    func lineAtTheCapIsKept() {
        let exact = String(repeating: "k", count: 16)
        #expect(frames(of: exact + "\n", chunkedBy: 1, maxLineBytes: 16).map(\.text) == [exact])
        #expect(frames(of: exact, chunkedBy: 1, maxLineBytes: 16).map(\.text) == [exact])
    }
}
