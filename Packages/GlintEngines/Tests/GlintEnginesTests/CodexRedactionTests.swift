//  CodexRedactionTests.swift — THREAT-MODEL T6: a sign-in's page, code and
//  id never reach a log, in any form.
//
//  T6 asks for "a test asserting that no field of an `account/login/*`
//  request or response reaches a log". Two halves: no log call in the Codex
//  engine's sources interpolates anything that holds one (a source scan, so
//  a log line added later is caught where it is written), and every textual
//  form of the challenge the engine hands the card is redacted.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

enum CodexSources {
    static let folder: URL = {
        var url = URL(fileURLWithPath: #filePath)
        // …/Packages/GlintEngines/Tests/GlintEnginesTests/CodexRedactionTests.swift
        for _ in 0 ..< 3 { url.deleteLastPathComponent() }
        return url.appending(path: "Sources/GlintEngines/Codex")
    }()

    static func files() throws -> [(name: String, text: String)] {
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path).filter { $0.hasSuffix(".swift") }
        return try names.sorted().map { ($0, try String(contentsOf: folder.appending(path: $0), encoding: .utf8)) }
    }

    /// Every `os.Logger` call in `text`: the call from its name to its
    /// closing parenthesis, string literals and all.
    static func logCalls(in text: String) -> [String] {
        let pattern = #"(EngineLog\.[a-z]+|\blog)\.(debug|info|notice|error|fault|warning|critical|trace|log)\("#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [] }
        let source = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: source.length)).map { match in
            let start = match.range.location + match.range.length
            var depth = 1
            var index = start
            while index < source.length, depth > 0 {
                let character = source.character(at: index)
                if character == 0x28 { depth += 1 }
                if character == 0x29 { depth -= 1 }
                index += 1
            }
            return source.substring(with: NSRange(location: match.range.location, length: index - match.range.location))
        }
    }

    /// What each `\( … )` in `call` interpolates.
    static func interpolations(in call: String) -> [String] {
        var found: [String] = []
        var rest = Substring(call)
        while let open = rest.range(of: "\\(") {
            var depth = 1
            var index = open.upperBound
            while index < rest.endIndex, depth > 0 {
                if rest[index] == "(" { depth += 1 }
                if rest[index] == ")" { depth -= 1 }
                index = rest.index(after: index)
            }
            found.append(String(rest[open.upperBound ..< rest.index(before: index)]))
            rest = rest[index...]
        }
        return found
    }

    /// The names a sign-in's values travel under in the engine: never in a
    /// log call.
    static let loginNames = ["loginID", "loginId", "userCode", "verificationURL", "verificationUrl", "challenge",
                             "attempt", "signIn", "cancelledLogins", "page", "code",
                             // The browser sign-in's (2026-11-29): its link and a stray login's id.
                             "authURL", "authUrl", "stray", "url"]
}

@Suite("codex redaction (THREAT-MODEL T6)", .timeLimit(.minutes(1)))
struct CodexRedactionTests {
    @Test("no log call in Codex/ interpolates a sign-in's page, code or id")
    func noLogNamesTheSignIn() throws {
        var calls = 0
        for (name, text) in try CodexSources.files() {
            for call in CodexSources.logCalls(in: text) {
                calls += 1
                for interpolation in CodexSources.interpolations(in: call) {
                    for forbidden in CodexSources.loginNames {
                        let pattern = "\\b\(forbidden)\\b"
                        #expect(interpolation.range(of: pattern, options: .regularExpression) == nil,
                                "\(name): a log call interpolates \(forbidden): \(interpolation)")
                    }
                }
            }
        }
        // Not vacuous: the scan found the engine's log calls.
        #expect(calls > 20, "only \(calls) log calls found")
    }

    @Test("the scan sees what it is for")
    func theScanWorks() {
        let call = #"EngineLog.codex.notice("started \(attempt.loginID ?? "", privacy: .private) for \(count)")"#
        let found = CodexSources.logCalls(in: "x\n" + call + "\nmore")
        #expect(found == [call])
        #expect(CodexSources.interpolations(in: call) == [#"attempt.loginID ?? "", privacy: .private"#, "count"])
        let multiline = "log.error(\"\"\"\n  a \\(userCode, privacy: .public) (b)\n  \"\"\")"
        #expect(CodexSources.interpolations(in: CodexSources.logCalls(in: multiline).first ?? "")
            == ["userCode, privacy: .public"])
    }

    @Test("the challenge the engine yields prints as nothing but its type's name", .timeLimit(.minutes(1)))
    func theChallengeNeverPrints() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        var iterator = await engine.beginSignIn(.deviceCode).makeAsyncIterator()
        let event = try #require(await iterator.next())
        guard case let .challenge(challenge) = event else {
            Issue.record("no challenge: \(event)")
            return
        }
        for text in [String(describing: event), String(reflecting: event), String(describing: challenge),
                     "\(challenge)", String(reflecting: challenge)]
        {
            #expect(!text.contains(CodexWireFixtures.userCode), "\(text)")
            #expect(!text.contains("auth.openai.com"), "\(text)")
        }
        var dumped = ""
        dump(event, to: &dumped)
        #expect(!dumped.contains(CodexWireFixtures.userCode) && !dumped.contains("auth.openai.com"))
        await engine.shutdown()
    }

    /// The one part of a sign-in that is logged (T6's exception): a refused
    /// page's host, which the owner reads to widen the allow-list when the
    /// card cannot hold it (OWNER-CHECKS item 27). Whole — `loggable` turns
    /// anything past 120 characters into `?`, and a DNS name runs to 253 —
    /// and only a host `DeviceCodeChallenge.refusedHost` could have named
    /// (M4 re-review, finding 1).
    @Test("a refused page's host is logged whole, and nothing else in its place")
    func aRefusedHostIsLoggedWhole() {
        let long = Array(repeating: String(repeating: "a", count: 60), count: 4).joined(separator: ".") + ".example"
        #expect(long.count == 251)
        #expect(DeviceCodeChallenge.refusedHost(verificationURL: "https://\(long)/codex/device", userCode: "QWER-7531")
            == long)
        #expect(CodexProtocol.loggable(long) == "?", "loggable is not the check for a host")
        #expect(CodexProtocol.loggableRefusedHost(long) == long)
        #expect(CodexProtocol.loggableRefusedHost("evil.example") == "evil.example")
        let unnameable: [String?] = [nil, "", "auth.openai.com", "chatgpt.com", "Evil.Example", "you@example.com",
                                     "evil.example/codex/device?user_code=QWER-7531", "evil example", long + ".aa"]
        for host in unnameable {
            #expect(CodexProtocol.loggableRefusedHost(host) == "not named", "\(host ?? "nil")")
        }
    }

    /// …and the engine's refusal names it through that check, not another:
    /// a helper no caller calls is CLAUDE.md pattern 2.
    @Test("the refusal's log line names its host through loggableRefusedHost")
    func theRefusalLogsItsHostThroughItsCheck() throws {
        var refusals: [String] = []
        for (_, text) in try CodexSources.files() {
            refusals += CodexSources.logCalls(in: text).filter { $0.contains("refused a device-code challenge") }
        }
        #expect(refusals.count == 1, "\(refusals)")
        expectNamedThroughItsCheck(refusals)
    }

    /// The browser sign-in's refusal too (2026-11-29): one line, whose host
    /// goes through the same check, and no part of the link.
    @Test("the browser page's refusal names its host through loggableRefusedHost, and nothing of the link")
    func theBrowserRefusalLogsItsHostThroughItsCheck() throws {
        var refusals: [String] = []
        var notStarted: [String] = []
        for (_, text) in try CodexSources.files() {
            refusals += CodexSources.logCalls(in: text).filter { $0.contains("refused a browser sign-in page") }
            notStarted += CodexSources.logCalls(in: text).filter { $0.contains("the browser sign-in was not started") }
        }
        #expect(refusals.count == 1, "\(refusals)")
        expectNamedThroughItsCheck(refusals)
        // A refused start is logged by its shape: never the server's
        // message, which can echo anything.
        #expect(notStarted.count == 1, "\(notStarted)")
        for call in notStarted {
            #expect(CodexSources.interpolations(in: call) == ["CodexProtocol.shape(of: outcome), privacy: .public"],
                    "\(CodexSources.interpolations(in: call))")
        }
    }

    private func expectNamedThroughItsCheck(_ refusals: [String]) {
        for call in refusals {
            let interpolations = CodexSources.interpolations(in: call)
            #expect(interpolations.contains { $0.hasPrefix("CodexProtocol.loggableRefusedHost(host)") },
                    "\(interpolations)")
            #expect(!interpolations.contains { $0.contains("loggable(") }, "\(interpolations)")
        }
    }
}
