//  LoginShellParseTests.swift — reading what the login shell printed.

import Foundation
import Testing
@testable import GlintEngines

/// A login shell's whole answer: a profile's greeting, the marker, then
/// `env -0`, which ends every entry with a NUL. Bytes, so a test can put in
/// one that is not UTF-8.
enum ShellOutput {
    static func bytes(greeting: [UInt8] = Array("Welcome back!\n".utf8), _ entries: [[UInt8]]) -> Data {
        var bytes = greeting + [0] + Array(LoginShell.marker.utf8) + [0]
        for entry in entries { bytes += entry + [0] }
        return Data(bytes)
    }

    static func text(_ entries: [String]) -> Data {
        bytes(entries.map { Array($0.utf8) })
    }

    /// A capture from a profile that puts the CLI and its configuration
    /// where only the login shell knows them.
    static let captured = ["PATH=/Users/tester/.nvm/bin:/usr/bin:/bin", "HOME=/Users/tester",
                           "CLAUDE_CONFIG_DIR=/Users/tester/.claude-work"]
    static let capturedEnvironment = ["PATH": "/Users/tester/.nvm/bin:/usr/bin:/bin", "HOME": "/Users/tester",
                                      "CLAUDE_CONFIG_DIR": "/Users/tester/.claude-work"]
}

@Suite("LoginShell: parsing")
struct LoginShellParseTests {
    /// One byte that is not UTF-8 — in a profile's greeting, or in any one
    /// variable — used to throw the whole capture away, and with it `PATH`
    /// and `CLAUDE_CONFIG_DIR`. Now it costs only its own entry, as in the
    /// spike the parser was ported from.
    @Test func aByteThatIsNotUTF8BeforeTheMarkerCostsNothing() throws {
        let latin1Greeting = Array("Bienvenue, Ren".utf8) + [0xE9] + Array("\n".utf8)
        let output = ShellOutput.bytes(greeting: latin1Greeting, ShellOutput.captured.map { Array($0.utf8) })
        #expect(try #require(LoginShell.parse(output)) == ShellOutput.capturedEnvironment)
    }

    @Test func aByteThatIsNotUTF8InAValueCostsOnlyThatVariable() throws {
        let entries = [Array(ShellOutput.captured[0].utf8), Array("BROKEN=caf".utf8) + [0xE9],
                       Array("LANG=sv_SE.UTF-8".utf8)] + ShellOutput.captured.dropFirst().map { Array($0.utf8) }
        let parsed = try #require(LoginShell.parse(ShellOutput.bytes(entries)))
        #expect(parsed["PATH"] == "/Users/tester/.nvm/bin:/usr/bin:/bin")
        #expect(parsed["CLAUDE_CONFIG_DIR"] == "/Users/tester/.claude-work")
        #expect(parsed["LANG"] == "sv_SE.UTF-8")
        #expect(parsed["BROKEN"] == nil)
    }

    /// Only names a shell could export — the spike's `^[A-Za-z_][A-Za-z0-9_]*$`.
    /// Values keep everything, `=` and newlines included.
    @Test func onlyWellFormedNamesAreKept() throws {
        let parsed = try #require(LoginShell.parse(ShellOutput.text([
            "PATH=/usr/bin", "lower_case=1", "_LEADING=2", "B=x=y", "C=line1\nline2", "Z9=3",
            "1DIGIT=no", "HAS-DASH=no", "=no", "BASH_FUNC_f%%=() { :; }", "HAS SPACE=no", "NOEQUALS",
            "ÅÄÖ=no", "TAB\t=no",
        ])))
        #expect(parsed == ["PATH": "/usr/bin", "lower_case": "1", "_LEADING": "2", "B": "x=y",
                           "C": "line1\nline2", "Z9": "3"])
    }

    @Test func withoutTheMarkerThereIsNoEnvironment() {
        #expect(LoginShell.parse(Data("PATH=/usr/bin\u{0}".utf8)) == nil)
        #expect(LoginShell.parse(Data("\u{0}GLINT-ENV\u{0}PATH=/usr/bin\u{0}".utf8)) == nil)
        #expect(LoginShell.parse(Data()) == nil)
    }
}
