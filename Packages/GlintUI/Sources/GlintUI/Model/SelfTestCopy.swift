//  SelfTestCopy.swift — what `Run self-test` says (DESIGN §9.5).
//
//  Since M6a the result is a row in Settings › AI, under the button, not an
//  alert (D23): the pane the test is run from — or opened on, from an error
//  row's `Run self-test` — holds the engine's card just above it, so a test
//  that finds the engine not installed or not signed in points there.
//
//  Its own file rather than a section of `Copy`, but under the same rule: every
//  string is in DESIGN §9 verbatim, and everything here is a pure function of
//  values, so it is unit-tested.

import Foundation
import GlintCore

public enum SelfTestCopy {
    /// A result: a title, one or two sentences, and whether it reports a
    /// failure.
    public struct Message: Sendable, Equatable {
        public let title: String
        public let detail: String
        public let isFailure: Bool

        public init(title: String, detail: String, isFailure: Bool) {
            self.title = title
            self.detail = detail
            self.isFailure = isFailure
        }
    }

    /// The popover is open: the self-test would reset a conversation that may
    /// be the user's, so it does not start.
    public static let busy = Message(
        title: "Close the popover first",
        detail: "The self-test resets the engine's conversation, and one is open.",
        isFailure: true
    )

    /// What a report says. The timings are the point when it passes — "first
    /// word" is the acceptance number of PLAN M3 — and a replayed run says it
    /// was replayed, so a recording's timing is never read as a measurement.
    public static func message(for report: SelfTestReport, engine: EngineID) -> Message {
        let name = Copy.label(engine)
        switch report.outcome {
        case .passed:
            return Message(title: "\(name) works", detail: timings(report), isFailure: false)
        case .unexpectedAnswer:
            return Message(
                title: "\(name) answered, but not as asked",
                detail: "The engine works end to end; it replied with something other than the one word it "
                    + "was asked to repeat. " + timings(report),
                isFailure: false
            )
        case let .notReady(status):
            return notReady(status, name: name)
        case let .failed(error):
            return Message(
                title: "\(name) self-test failed",
                detail: Copy.error(.engine(kind: error.kind, engine: engine, otherEngineReady: false,
                                           providerMessage: error.message)).sentence,
                isFailure: true
            )
        }
    }

    private static func notReady(_ status: EngineStatus, name: String) -> Message {
        switch status {
        case .notInstalled:
            Message(title: "\(name) isn't installed",
                    detail: "Its card above shows how to install it.", isFailure: true)
        case .notSignedIn:
            Message(title: "\(name) isn't signed in",
                    detail: "Its card above shows how to sign in.", isFailure: true)
        case let .error(text):
            Message(title: "\(name)'s status check failed", detail: text, isFailure: true)
        case .ready:
            // A report is never `notReady(.ready)`; said plainly if it ever is.
            Message(title: "\(name) works", detail: "The engine reported ready.", isFailure: false)
        }
    }

    static func timings(_ report: SelfTestReport) -> String {
        var sentence: String
        switch (report.firstToken, report.total) {
        case let (first?, total?):
            sentence = "First word in \(seconds(first)), whole answer in \(seconds(total)), on a warm engine."
        case let (nil, total?):
            sentence = "Whole answer in \(seconds(total)), on a warm engine."
        default:
            sentence = "No timing was recorded."
        }
        if report.simulated {
            sentence += " These timings are replayed from a recording, not measured."
        }
        return sentence
    }

    /// "0.84 s": two decimals, because the budget it is read against is
    /// 1.2 s and a tenth would hide the difference that matters.
    static func seconds(_ duration: Duration) -> String {
        let (whole, fraction) = duration.components
        let value = Double(whole) + Double(fraction) / 1e18
        return String(format: "%.2f s", value)
    }
}
