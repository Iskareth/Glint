//  SignInTests.swift — the device-code challenge: never printed, and shown
//  only from a page Glint recognises (THREAT-MODEL T6, A3; PLAN §4.4).

import Foundation
import Testing
@testable import GlintCore

/// Placeholder values in the shape the schema describes. Distinctive, so a
/// leak of any part of them is a substring a test can find.
private let code = "QWER-7531"
private let page = "https://auth.openai.com/codex/device"

private func makeChallenge(_ url: String = page, code userCode: String = code) throws -> DeviceCodeChallenge {
    DeviceCodeChallenge(verificationURL: try #require(URL(string: url)), userCode: userCode)
}

/// Every way a value turns into text by accident — interpolation and
/// `os.Logger` use `description`; `print` of an optional, of an enum payload
/// or of a collection uses `debugDescription`; `dump` walks the mirror.
private func everyTextualForm(of value: some Any) -> [String] {
    var dumped = ""
    dump(value, to: &dumped)
    return [
        String(describing: value),
        String(reflecting: value),
        "\(value)",
        dumped,
    ]
}

private func leaks(_ text: String) -> Bool {
    text.contains(code) || text.contains("7531") || text.contains("auth.openai.com") || text.contains("codex/device")
}

// MARK: - Redaction (T6: "never logged — not even at debug level")

@Test func aChallengeNeverPrintsItsCodeOrItsPage() throws {
    let challenge = try makeChallenge()
    for text in everyTextualForm(of: challenge) {
        #expect(!leaks(text), "leaked: \(text)")
        #expect(text.contains("redacted"), "\(text)")
    }
}

/// The places it actually travels: inside the event the engine yields, in an
/// optional, in an array — each of which prints its payload through
/// `debugDescription` or the mirror, not through `description`.
@Test func aChallengeStaysRedactedInsideTheValuesThatCarryIt() throws {
    let challenge = try makeChallenge()
    let carriers: [Any] = [
        SignInEvent.challenge(challenge),
        Optional(challenge) as Any,
        [challenge],
        ["challenge": challenge],
        Result<DeviceCodeChallenge, DeviceCodeChallenge.Rejection>.success(challenge),
    ]
    for carrier in carriers {
        for text in everyTextualForm(of: carrier) {
            #expect(!leaks(text), "leaked: \(text)")
        }
    }
}

/// Redaction is a textual matter only: the card still has the values to show.
@Test func aRedactedChallengeStillHoldsWhatTheCardShows() throws {
    let challenge = try makeChallenge()
    #expect(challenge.userCode == code)
    #expect(challenge.verificationURL.absoluteString == page)
    #expect(try challenge == makeChallenge())
    #expect(try challenge != makeChallenge(code: "ZXCV-2468"))
}

// MARK: - What may be shown

/// The allow-list is the check, so widening it is a decision, made in this
/// file's history, from the owner's live sign-in (ENGINES §5.2 Q2).
@Test func theAllowedHostsAreExactlyTheTwoDocumentedOnes() {
    #expect(DeviceCodeChallenge.allowedVerificationHosts == ["auth.openai.com", "chatgpt.com"])
}

@Test func aChallengeFromAnAllowedPageIsShown() throws {
    for url in [page, "https://chatgpt.com/device", "https://AUTH.OpenAI.com/codex/device",
                "https://auth.openai.com/codex/device?user_code=QWER-7531"] {
        #expect(try makeChallenge(url).rejection == nil, "\(url)")
        let validated = DeviceCodeChallenge.validated(verificationURL: url, userCode: code)
        #expect((try? validated.get()) == (try makeChallenge(url)), "\(url)")
    }
}

@Test func aPageThatIsNotHTTPSIsRefused() {
    for url in ["http://auth.openai.com/codex/device", "ftp://auth.openai.com/", "/codex/device",
                "auth.openai.com/codex/device"] {
        #expect(DeviceCodeChallenge.validated(verificationURL: url, userCode: code) == .failure(.notHTTPS), "\(url)")
    }
}

/// Exact host matches only: a subdomain, a suffix trick, a trailing dot and
/// a look-alike are all someone else's server.
@Test func aPageOnAnyOtherHostIsRefused() {
    let hosts = [
        "https://example.com/codex/device",
        "https://evil.auth.openai.com/codex/device",
        "https://auth.openai.com.example.com/codex/device",
        "https://auth.openai.com./codex/device",
        "https://openai.com/codex/device",
        "https://chatgpt.co/device",
        "https://xn--chatgt-l0a.com/device",
        "https:///codex/device",
        "not a url at all",
    ]
    for url in hosts {
        let result = DeviceCodeChallenge.validated(verificationURL: url, userCode: code)
        #expect(result == .failure(.hostNotAllowed) || result == .failure(.notHTTPS), "\(url) → \(result)")
        #expect((try? result.get()) == nil, "\(url) was accepted")
    }
}

/// `https://auth.openai.com@example.com/` reads as OpenAI and is
/// example.com; with credentials on an allowed host it is still refused.
@Test func aPageWithCredentialsInItsURLIsRefused() {
    #expect(DeviceCodeChallenge.validated(verificationURL: "https://auth.openai.com@example.com/device",
                                          userCode: code) == .failure(.hasCredentials))
    #expect(DeviceCodeChallenge.validated(verificationURL: "https://user:pass@auth.openai.com/device",
                                          userCode: code) == .failure(.hasCredentials))
}

@Test func aPageOnAnExplicitPortIsRefused() {
    #expect(DeviceCodeChallenge.validated(verificationURL: "https://auth.openai.com:8443/codex/device",
                                          userCode: code) == .failure(.hasPort))
}

/// The code is drawn large: it may hold letters, digits and hyphens, and
/// nothing that could carry a sentence.
@Test func aCodeThatCouldCarryASentenceIsRefused() {
    let limit = DeviceCodeChallenge.maximumUserCodeLength
    let refused = ["", "QWER 7531", "QWER-7531\n", "Visit-example.com", "QWER_7531", "ＱＷＥＲ-7531",
                   String(repeating: "A", count: limit + 1)]
    for bad in refused {
        #expect(DeviceCodeChallenge.validated(verificationURL: page, userCode: bad) == .failure(.unexpectedCode),
                "\(bad.debugDescription)")
    }
    let longest = String(repeating: "A", count: limit)
    #expect((try? DeviceCodeChallenge.validated(verificationURL: page, userCode: longest).get()) != nil)
    #expect((try? DeviceCodeChallenge.validated(verificationURL: page, userCode: "abcd-0123").get()) != nil)
}

/// The card checks the value it is handed with `rejection`, the engine the
/// strings it received with `validated`; the two must agree.
@Test func aBuiltChallengeIsJudgedAsItsStringsAre() throws {
    let cases: [(String, String)] = [
        (page, code), ("http://auth.openai.com/", code), ("https://example.com/", code),
        ("https://user@chatgpt.com/", code), ("https://chatgpt.com:1/", code), (page, "two words"),
    ]
    for (url, userCode) in cases {
        let built = try makeChallenge(url, code: userCode)
        switch DeviceCodeChallenge.validated(verificationURL: url, userCode: userCode) {
        case .success: #expect(built.rejection == nil, "\(url)")
        case let .failure(reason): #expect(built.rejection == reason, "\(url)")
        }
    }
}

// MARK: - Naming a refused host (M4 review, finding 9)

/// A page refused for its host names that host, so the owner can say which
/// one it was and the allow-list be widened from it (ENGINES §5.2 Q2): the
/// host alone, lowercased — never the path, the query or the code.
@Test func aPageOffTheAllowListNamesItsHostAndNothingElse() throws {
    let cases: [(String, String)] = [
        ("https://example.com/codex/device?user_code=QWER-7531", "example.com"),
        ("https://Auth.OpenAI.com.Example.com/codex/device", "auth.openai.com.example.com"),
        ("https://auth.openai.com./codex/device", "auth.openai.com."),
        ("https://xn--chatgt-l0a.com/device", "xn--chatgt-l0a.com"),
        // A Cyrillic `р` for the Latin `p`: named as it travels, which no
        // one can mistake for chatgpt.com.
        ("https://chatg\u{0440}t.com/device", "xn--chatgt-frf.com"),
        // Refused for its scheme or its port first, but its host is off the
        // list as well: still named.
        ("http://example.com/device", "example.com"),
        ("https://example.com:8443/device", "example.com"),
    ]
    for (url, host) in cases {
        #expect(DeviceCodeChallenge.refusedHost(verificationURL: url, userCode: code) == host, "\(url)")
        #expect(try makeChallenge(url).refusedHost == host, "\(url)")
    }
}

/// A host on the list was not why the page was refused — its scheme, its
/// port, its credentials or its code were — so naming it would say the list
/// was wrong when it was not.
@Test func aPageRefusedForAnythingButItsHostNamesNoHost() throws {
    let refused = [
        "http://auth.openai.com/codex/device",
        "https://auth.openai.com:8443/codex/device",
        "https://user:pass@chatgpt.com/device",
        "https://AUTH.OPENAI.COM/codex/device",
    ]
    for url in refused {
        #expect(DeviceCodeChallenge.refusedHost(verificationURL: url, userCode: code) == nil, "\(url)")
        #expect(try makeChallenge(url).refusedHost == nil, "\(url)")
    }
    #expect(DeviceCodeChallenge.refusedHost(verificationURL: page, userCode: "two words") == nil)
}

/// A host that holds the code — compared without case or punctuation, the
/// way the card's address is (`EngineSetup.shownAddress`) — is credential
/// material, and is never named; nor is anything but a plain DNS name.
@Test func aHostThatHoldsTheCodeOrIsNotAPlainNameIsNeverNamed() throws {
    let unnamed = [
        "https://qwer-7531.example.com/device",
        "https://QWER7531.example.com/device",
        "https://login.qwer7531x.example/device",
        "https:///codex/device",
        "not a url at all",
        "https://exa_mple.com/device",
        "https://exa%41mple.com/device",
        "https://" + String(repeating: "a", count: 250) + ".com/device",
    ]
    for url in unnamed {
        #expect(DeviceCodeChallenge.refusedHost(verificationURL: url, userCode: code) == nil, "\(url)")
    }
    // A code with a letter only the decoded form spells — refused for its
    // code, but what the host holds is still the code.
    #expect(DeviceCodeChallenge.refusedHost(verificationURL: "https://\u{E4}1234.example/x", userCode: "\u{E4}1234") == nil)
    // An empty code holds nothing to leak.
    #expect(DeviceCodeChallenge.refusedHost(verificationURL: "https://example.com/", userCode: "") == "example.com")
}

/// What the card checks a host it is handed against: the shape alone, since
/// it never sees the code.
@Test func onlyAPlainLowercaseHostOffTheListIsNameable() {
    #expect(DeviceCodeChallenge.isNameableRefusedHost("example.com"))
    #expect(DeviceCodeChallenge.isNameableRefusedHost("auth.openai.com."))
    for host in ["", "auth.openai.com", "chatgpt.com", "Example.com", "exa mple.com", "example.com/x",
                 "example.com:8443", "user@example.com", "ëxample.com", String(repeating: "a", count: 254)] {
        #expect(!DeviceCodeChallenge.isNameableRefusedHost(host), "\(host)")
    }
}

/// The typed endings carry nothing of a code or a page.
@Test func theTypedEndingsCarryNoCodeOrPage() {
    let endings: [SignInEvent] = [.rejectedPage(host: "example.com"), .rejectedPage(host: nil), .stopped, .failed("")]
    for ending in endings {
        for text in everyTextualForm(of: ending) {
            #expect(!leaks(text), "leaked: \(text)")
        }
    }
}
