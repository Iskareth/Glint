//  LineFramer.swift — newline framing for a child process's stdout.
//
//  Both engines speak a newline-delimited protocol: `claude` writes
//  stream-json (ENGINES §3.5), `codex app-server` writes JSON-RPC (ENGINES
//  §4.2). stdout arrives in arbitrary chunks — a line may be split across
//  three reads, and one line can be megabytes long — so something has to hold
//  the tail until its newline arrives, and cap what it holds so a runaway line
//  cannot exhaust memory. This is that something, extracted from
//  `StreamJSONParser` so the JSON-RPC decoder frames lines exactly the way the
//  stream-json parser always has rather than with a second, drifting copy.
//
//  It knows nothing about JSON. A frame is a line or the admission that a line
//  was too long to keep; what a line means is the caller's job.

import Foundation

public struct LineFramer: Sendable {
    /// One unit of output.
    public enum Frame: Sendable, Equatable {
        /// One complete line, without its `\n` and without a trailing `\r`.
        /// Never blank: an empty line, or one of only spaces and tabs, is not
        /// a frame at all — a blank line is not drift.
        case line(Data)
        /// A line of more than `maxLineBytes` bytes before its newline,
        /// thrown away rather than buffered. `bytes` is how much of it had
        /// been seen when it was dropped — the whole line if it arrived in one
        /// read; otherwise the rest is discarded up to its newline, unseen.
        case oversized(bytes: Int)
    }

    private static let newline: UInt8 = 0x0A
    private static let carriageReturn: UInt8 = 0x0D

    public let maxLineBytes: Int
    private var buffer = Data()
    /// True while the remainder of an over-long line is being thrown away.
    private var discardingLine = false

    public init(maxLineBytes: Int) {
        self.maxLineBytes = maxLineBytes
    }

    /// Bytes held back waiting for a newline. An engine logs this on a stall;
    /// it is a count, never content.
    public var bufferedByteCount: Int { buffer.count }

    /// The cap is a property of the **line**, not of the read it arrived in:
    /// a line of more than `maxLineBytes` bytes before its newline is dropped
    /// whether it came whole in one read or split across many. It used to be
    /// checked only on a tail still waiting for its newline, so the same
    /// output produced a line or a drop depending on where the pipe split it
    /// (`LineFramerTests`).
    ///
    /// Only the new bytes are searched for a newline; the held tail never
    /// has one, so a long line arriving in many reads costs one pass, not
    /// one per read.
    public mutating func feed(_ data: Data) -> [Frame] {
        var frames: [Frame] = []
        var rest = data[...]

        while let newlineIndex = rest.firstIndex(of: Self.newline) {
            let piece = rest[rest.startIndex ..< newlineIndex]
            rest = rest[rest.index(after: newlineIndex)...]
            if discardingLine {
                // The dropped line ends here; it was reported when dropped.
                discardingLine = false
                continue
            }
            let length = buffer.count + piece.count
            if length > maxLineBytes {
                frames.append(.oversized(bytes: length))
                buffer.removeAll(keepingCapacity: false)
                continue
            }
            let line = buffer.isEmpty ? Data(piece) : buffer + piece
            buffer.removeAll(keepingCapacity: false)
            if let frame = Self.frame(from: line) { frames.append(frame) }
        }

        // What is left has no newline: hold it, unless holding it takes the
        // line past the cap — then drop it now, and its tail as it arrives.
        guard !discardingLine else { return frames }
        if buffer.count + rest.count > maxLineBytes {
            frames.append(.oversized(bytes: buffer.count + rest.count))
            buffer.removeAll(keepingCapacity: false)
            discardingLine = true
        } else {
            buffer.append(rest)
        }
        return frames
    }

    /// Flush whatever is left when the process's stdout closes.
    ///
    /// A final line without a trailing newline is a complete line: a process
    /// may exit on stdin close (ENGINES §4a L4) and its last write need not
    /// end in `\n`. Whether those bytes are a whole message is the caller's
    /// question — a partial one is what a mid-stream death looks like. The
    /// framer is empty and reusable afterwards.
    public mutating func finish() -> [Frame] {
        defer {
            buffer.removeAll(keepingCapacity: false)
            discardingLine = false
        }
        guard !discardingLine, !buffer.isEmpty else { return [] }
        guard let frame = Self.frame(from: buffer) else { return [] }
        return [frame]
    }

    /// One raw line → one frame: a trailing `\r` stripped (CRLF output), and
    /// `nil` for a blank line.
    private static func frame(from rawLine: Data) -> Frame? {
        var line = rawLine
        if line.last == carriageReturn { line.removeLast() }
        guard line.contains(where: { $0 != 0x20 && $0 != 0x09 }) else { return nil }
        return .line(line)
    }
}
