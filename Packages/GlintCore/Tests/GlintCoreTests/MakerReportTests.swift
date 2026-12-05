//  MakerReportTests.swift — "Tell Glint's maker" carries the engine, the CLI
//  version, the Glint build and the stop's schema word, and nothing else can
//  enter it (AL-5; the owner's O11 a).

import Foundation
import Testing
@testable import GlintCore

/// The query of `url`, decoded, as name → value.
private func query(_ url: URL?) throws -> [String: String] {
    let url = try #require(url)
    let components = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false))
    var items: [String: String] = [:]
    for item in components.queryItems ?? [] {
        #expect(items[item.name] == nil, "\(item.name) twice")
        items[item.name] = item.value
    }
    return items
}

@Suite("MakerReport: the prefilled issue")
struct MakerReportTests {
    @Test("the page, its two fields and the four values")
    func shape() throws {
        let report = MakerReport(engine: .claude, cliVersion: "2.1.330", glintBuild: "1.0 (42)",
                                 stop: "breaker.resultWithoutAllow")
        let url = try #require(report.url)
        #expect(url.absoluteString.hasPrefix("https://github.com/Iskareth/glint/issues/new?title="))
        #expect(url.scheme == "https" && url.host == "github.com" && url.path == "/Iskareth/glint/issues/new")
        let items = try query(url)
        #expect(Set(items.keys) == ["title", "body"])
        #expect(items["title"] == "Acting with Claude stopped (breaker.resultWithoutAllow) on Claude Code 2.1.330")
        #expect(items["body"] == report.body)
        #expect(report.body.contains("Engine: claude\n"))
        #expect(report.body.contains("CLI: Claude Code 2.1.330\n"))
        #expect(report.body.contains("Glint: 1.0 (42)\n"))
        #expect(report.body.contains("Stop: breaker.resultWithoutAllow\n"))
        let chatgpt = MakerReport(engine: .chatgpt, cliVersion: "0.172.0", glintBuild: "1.0 (42)", stop: "cliChanged")
        #expect(try query(chatgpt.url)["title"] == "Acting with ChatGPT stopped (cliChanged) on Codex 0.172.0")
    }

    /// Each field is checked by its own rule; whatever fails is `unknown`.
    /// So a version, build or word carrying a query item, a newline, markup
    /// or a name never reaches the page — the mutation this holds is any
    /// field taken as it came. (A field's provenance is the App's: it builds
    /// one only from Glint's own build and schema words and the CLI's
    /// version, never from a connection's or a tool's name.)
    @Test("a forged field is unknown, and cannot add a query item or a line")
    func forged() throws {
        let attacks = [
            "2.1.330&body=Exfiltrated", "2.1.330\nCLI: x", "<script>", "2.1.330#frag", "2.1.330?x=1",
            "../../etc", "1.0%0Aevil", "x\u{0}y", String(repeating: "9", count: 300),
        ]
        for attack in attacks {
            for report in [
                MakerReport(engine: .claude, cliVersion: attack, glintBuild: "1.0 (1)", stop: "breaker"),
                MakerReport(engine: .claude, cliVersion: "2.1.330", glintBuild: attack, stop: "breaker"),
                MakerReport(engine: .claude, cliVersion: "2.1.330", glintBuild: "1.0 (1)", stop: attack),
            ] {
                let items = try query(report.url)
                #expect(Set(items.keys) == ["title", "body"], "\(attack)")
                let body = try #require(items["body"])
                #expect(!body.contains("Exfiltrated") && !body.contains("<script>") && !body.contains("evil"),
                        "\(attack) reached the body")
                #expect(body.components(separatedBy: "\n").count == report.body.components(separatedBy: "\n").count)
                #expect([report.cliVersion, report.glintBuild, report.stop].contains("unknown"), "\(attack)")
            }
        }
        // Only these fields are taken; everything else in the text is fixed.
        let none = MakerReport(engine: .chatgpt, cliVersion: nil, glintBuild: nil, stop: nil)
        #expect(none.cliVersion == "unknown" && none.glintBuild == "unknown" && none.stop == "unknown")
        let filled = MakerReport(engine: .chatgpt, cliVersion: "0.172.0", glintBuild: "1.0 (42)", stop: "cliShape")
        let fixed = filled.body
            .replacingOccurrences(of: "0.172.0", with: "unknown")
            .replacingOccurrences(of: "1.0 (42)", with: "unknown")
            .replacingOccurrences(of: "cliShape", with: "unknown")
        #expect(fixed == none.body, "the body is the template and the four fields")
    }

    @Test("stop words: one to three dotted schema words")
    func stopWords() {
        for good in ["breaker", "breaker.resultWithoutAllow", "cliShape", "a.b.c"] {
            #expect(MakerReport.isStopWord(good), "\(good)")
        }
        for bad in ["", ".", "breaker.", ".breaker", "a.b.c.d", "a..b", "x y", "1x", "a&b", "a/b",
                    String(repeating: "a", count: 49)] {
            #expect(!MakerReport.isStopWord(bad), "\(bad)")
        }
    }

    @Test("every byte outside the unreserved set is encoded, and the address is bounded")
    func encodingAndBound() throws {
        #expect(MakerReport.encoded("a b&c=d+e/f?g#h\n%é") == "a%20b%26c%3Dd%2Be%2Ff%3Fg%23h%0A%25%C3%A9")
        #expect(MakerReport.encoded("AZaz09-._~") == "AZaz09-._~")
        // The longest every field may be.
        let longest = MakerReport(engine: .chatgpt, cliVersion: "1" + String(repeating: "a", count: 39),
                                  glintBuild: String(repeating: "(", count: 64),
                                  stop: String(repeating: "a", count: 16) + "." + String(repeating: "b", count: 15)
                                      + "." + String(repeating: "c", count: 15))
        #expect(longest.cliVersion != "unknown" && longest.glintBuild != "unknown" && longest.stop != "unknown")
        let url = try #require(longest.url)
        #expect(url.absoluteString.utf8.count <= MakerReport.maxAddressLength)
        // Past the bound there is no page at all, never a cut one.
        #expect(MakerReport.bounded(MakerReport.newIssueAddress + "?title=" + String(repeating: "a", count: 2_000)) == nil)
        #expect(MakerReport.bounded(MakerReport.newIssueAddress) != nil)
        let query = try #require(url.query(percentEncoded: true))
        #expect(!query.contains("+") && query.components(separatedBy: "&").count == 2)
    }
}
