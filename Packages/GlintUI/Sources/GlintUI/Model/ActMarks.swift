//  ActMarks.swift — what a ChatGPT card marks in its read-only values (acting
//  with ChatGPT, §6 and §8: "Check the highlighted names, addresses and issue
//  keys before you approve").
//
//  A ChatGPT step is approved or turned down as it is (`ActProposal.Editing
//  .none`), so nothing in it is rewritten: what the sanitiser found is only
//  counted (`ActSanitiserReport.fixedLinks`, `.fixedFindings`). The marks are
//  for the eye — every link the report lists, and every mention, address and
//  issue key read off the value as the sanitiser's S4 pass names them. **They
//  decide nothing**: the card's approve path is the report's (`withheld`,
//  `isClean`), never these.

import Foundation
import GlintCore

public enum ActMarks {
    /// The stretches of `value` to mark, in order and without overlap: each
    /// link the report lists that the value holds, then each mention
    /// (`@ana`, Slack's `<@U123>`), address (`ana@example.com`) and issue key
    /// (`ENG-142`) the value holds outside them.
    public static func ranges(in value: String, links: [String]) -> [Range<String.Index>] {
        var found: [Range<String.Index>] = []
        for link in links where !link.isEmpty {
            var start = value.startIndex
            while start < value.endIndex, let range = value.range(of: link, range: start ..< value.endIndex) {
                found.append(range)
                start = range.upperBound
            }
        }
        for pattern in patterns {
            for match in value.matches(of: pattern) where !found.contains(where: { $0.overlaps(match.range) }) {
                found.append(match.range)
            }
        }
        return found.sorted { $0.lowerBound < $1.lowerBound }
    }

    /// The marked words themselves, for VoiceOver and the tests.
    public static func words(in value: String, links: [String]) -> [String] {
        ranges(in: value, links: links).map { String(value[$0]) }
    }

    /// Every link the report lists, in full.
    public static func links(of report: ActSanitiserReport) -> [String] {
        report.fixedLinks + report.keptURLs.map(\.target) + report.removedURLs
    }

    /// Slack's sequences, addresses, mentions and issue keys, in that order:
    /// an address is read before the mention inside it.
    static var patterns: [Regex<Substring>] {
        [
            /<[@#!][^<>\s]+>/,
            /[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/,
            // A mention inside an address is the address's: found first.
            /@[A-Za-z0-9._\-]+/,
            /\b[A-Z][A-Z0-9]{1,9}-[0-9]+\b/,
        ]
    }
}
