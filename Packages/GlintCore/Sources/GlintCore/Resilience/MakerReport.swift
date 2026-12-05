//  MakerReport.swift — "Tell Glint's maker": a prefilled issue the user may
//  choose to file (AL-5; the owner's O11 a, 2026-11-26).
//
//  For acting, the signed-out watch cannot see a change in how a CLI asks for
//  permission, and a breaker tripped on a user's Mac is invisible to the
//  owner. So a breaker's row and an act's stop because the CLI changed offer
//  one link. It opens the repository's new-issue page in the user's browser
//  with a title and a body that carry exactly four things: the engine, the
//  CLI version, the Glint build and the stop's schema word. NOTHING IS SENT by
//  Glint: the page is GitHub's, and only the user's own Submit files it.
//
//  NOTHING ELSE CAN ENTER IT. Each field is checked by the same rule its
//  store reads it back with — an engine is one of two words, a version and a
//  build their own shapes, the stop dotted schema words — and anything else is
//  `unknown`. The text around them is fixed. Every byte outside the
//  unreserved set is percent-encoded, so no field can add a query item, and
//  the whole address is bounded.

import Foundation

public struct MakerReport: Sendable, Equatable {
    /// The new-issue page of the public repository.
    public static let newIssueAddress = "https://github.com/Iskareth/glint/issues/new"
    /// The longest address this builds; every field is bounded, so it is
    /// never reached (`MakerReportTests`).
    public static let maxAddressLength = 2_000

    public let engine: EngineID
    /// The CLI version, or `unknown`.
    public let cliVersion: String
    /// The Glint build, or `unknown`.
    public let glintBuild: String
    /// The stop's schema word — `breaker`, `breaker.resultWithoutAllow`,
    /// `cliShape` — or `unknown`.
    public let stop: String

    public init(engine: EngineID, cliVersion: String?, glintBuild: String?, stop: String?) {
        self.engine = engine
        self.cliVersion = cliVersion.flatMap { EnginePause.isCLIVersion($0) ? $0 : nil } ?? "unknown"
        self.glintBuild = glintBuild.flatMap { EnginePause.isBuild($0) ? $0 : nil } ?? "unknown"
        self.stop = stop.flatMap { Self.isStopWord($0) ? $0 : nil } ?? "unknown"
    }

    /// One to three schema words joined by dots, at most 48 characters.
    public static func isStopWord(_ word: String) -> Bool {
        guard word.unicodeScalars.count <= 48 else { return false }
        let parts = word.split(separator: ".", omittingEmptySubsequences: false)
        return (1 ... 3).contains(parts.count) && parts.allSatisfy { EnginePause.isWord(String($0)) }
    }

    /// The CLI's product name, plain text.
    static func cliName(_ engine: EngineID) -> String {
        switch engine {
        case .claude: "Claude Code"
        case .chatgpt: "Codex"
        }
    }

    /// The engine as the popover names it.
    static func engineName(_ engine: EngineID) -> String {
        switch engine {
        case .claude: "Claude"
        case .chatgpt: "ChatGPT"
        }
    }

    /// `Acting with Claude stopped (breaker) on Claude Code 2.1.330`.
    public var title: String {
        "Acting with \(Self.engineName(engine)) stopped (\(stop)) on \(Self.cliName(engine)) \(cliVersion)"
    }

    /// The four fields, each on a line of its own, inside fixed words.
    public var body: String {
        """
        Glint stopped acting with \(Self.engineName(engine)) and offered this report.

        Engine: \(engine.rawValue)
        CLI: \(Self.cliName(engine)) \(cliVersion)
        Glint: \(glintBuild)
        Stop: \(stop)

        Glint filled in only the four lines above. Add anything you want to before you submit; \
        nothing is sent until you do.
        """
    }

    /// The new-issue page with `title` and `body` filled in, every byte
    /// outside the unreserved set percent-encoded; `nil` past
    /// `maxAddressLength`, which bounded fields never reach.
    public var url: URL? {
        Self.bounded("\(Self.newIssueAddress)?title=\(Self.encoded(title))&body=\(Self.encoded(body))")
    }

    /// `address` as a URL, or `nil` past `maxAddressLength`.
    static func bounded(_ address: String) -> URL? {
        guard address.utf8.count <= maxAddressLength else { return nil }
        return URL(string: address)
    }

    /// RFC 3986's unreserved characters as they are; every other UTF-8 byte
    /// as `%XX`. Stricter than `urlQueryAllowed`, which leaves `&`, `=` and
    /// `+` alone.
    static func encoded(_ text: String) -> String {
        var out = ""
        for byte in text.utf8 {
            let scalar = Unicode.Scalar(byte)
            if ("A" ... "Z").contains(scalar) || ("a" ... "z").contains(scalar) || ("0" ... "9").contains(scalar)
                || "-._~".unicodeScalars.contains(scalar)
            {
                out.unicodeScalars.append(scalar)
            } else {
                out += String(format: "%%%02X", byte)
            }
        }
        return out
    }
}
