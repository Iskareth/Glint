//  BrowserSignInTests.swift — the browser sign-in's page: never printed, and
//  opened only when Glint recognises it and its result can only come back to
//  this Mac (THREAT-MODEL T6, A3; PLAN §4.4; the owner's decision of
//  2026-11-29).
//
//  Each rule of `BrowserSignInPage.rejection` and `refusedHost` has a test
//  here that goes red without it (mutation-tested when the page was added).

import Foundation
import Testing
@testable import GlintCore

/// A page in the shape Codex's own browser sign-in builds (INFERRED from
/// 0.172.0's strings: `https://auth.openai.com` and `/auth/callback` on
/// `http://localhost:`): distinctive values, so a leak of any part of them is
/// a substring a test can find.
private let state = "Zq8Wn3StateValueThatIsLong"
private let challengeValue = "K7mPcodeChallengeValue42"
private let callback = "http%3A%2F%2Flocalhost%3A1455%2Fauth%2Fcallback"
private let page = "https://auth.openai.com/oauth/authorize?response_type=code&client_id=app_fixture"
    + "&redirect_uri=\(callback)&code_challenge=\(challengeValue)&code_challenge_method=S256&state=\(state)"

private func makePage(_ url: String = page) throws -> BrowserSignInPage {
    BrowserSignInPage(url: try #require(URL(string: url)))
}

private func validated(_ url: String) -> Result<BrowserSignInPage, BrowserSignInPage.Rejection> {
    BrowserSignInPage.validated(authURL: url)
}

/// `page` with its redirect replaced (already percent-encoded where needed).
private func redirecting(to redirect: String) -> String {
    "https://auth.openai.com/oauth/authorize?response_type=code&redirect_uri=\(redirect)&state=\(state)"
}

/// Every way a value turns into text by accident (`SignInTests`' list).
private func everyTextualForm(of value: some Any) -> [String] {
    var dumped = ""
    dump(value, to: &dumped)
    return [String(describing: value), String(reflecting: value), "\(value)", dumped]
}

private func leaks(_ text: String) -> Bool {
    text.contains(state) || text.contains(challengeValue) || text.contains("auth.openai.com")
        || text.contains("localhost") || text.contains("oauth/authorize")
}

@Suite("browser sign-in page (THREAT-MODEL T6)")
struct BrowserSignInPageTests {
    // MARK: - Redaction (T6)

    @Test func aPageNeverPrintsItsLink() throws {
        let built = try makePage()
        for text in everyTextualForm(of: built) {
            #expect(!leaks(text), "leaked: \(text)")
            #expect(text.contains("redacted"), "\(text)")
        }
    }

    /// Where it travels: inside the event the engine yields, in an optional, a
    /// collection and a result — each of which prints through
    /// `debugDescription` or the mirror, not `description`.
    @Test func aPageStaysRedactedInsideTheValuesThatCarryIt() throws {
        let built = try makePage()
        let carriers: [Any] = [
            SignInEvent.browserPage(built),
            Optional(built) as Any,
            [built],
            ["page": built],
            Result<BrowserSignInPage, BrowserSignInPage.Rejection>.success(built),
            validated(page),
        ]
        for carrier in carriers {
            for text in everyTextualForm(of: carrier) {
                #expect(!leaks(text), "leaked: \(text)")
            }
        }
    }

    /// The new typed endings carry nothing at all.
    @Test func theBrowserEndingsCarryNothing() {
        for ending in [SignInEvent.notStarted, .timedOut] {
            for text in everyTextualForm(of: ending) {
                #expect(!leaks(text), "leaked: \(text)")
            }
        }
    }

    /// Redaction is textual only: the opener still has the link.
    @Test func aRedactedPageStillHoldsTheLinkItOpens() throws {
        let built = try makePage()
        #expect(built.url.absoluteString == page)
        #expect((try? validated(page).get()) == built)
    }

    // MARK: - What may be opened

    /// The device-code page's list itself, not a copy: one decision widens both.
    @Test func theAllowedHostsAreTheDeviceCodePagesOwn() {
        #expect(BrowserSignInPage.allowedHosts == DeviceCodeChallenge.allowedVerificationHosts)
        #expect(BrowserSignInPage.allowedHosts == ["auth.openai.com", "chatgpt.com"])
    }

    @Test func aPageOnAnAllowedHostWithALoopbackRedirectIsOpened() throws {
        let allowed = [
            page,
            "https://chatgpt.com/auth/login?redirect_uri=http%3A%2F%2F127.0.0.1%3A1455%2Fauth%2Fcallback",
            "https://AUTH.OpenAI.com/oauth/authorize?redirect_uri=\(callback)",
            redirecting(to: "http%3A%2F%2F127.0.0.1%3A1455%2Fauth%2Fcallback"),
            redirecting(to: "http%3A%2F%2F%5B%3A%3A1%5D%3A1455%2Fauth%2Fcallback"),
            redirecting(to: "HTTP%3A%2F%2FLOCALHOST%2Fauth%2Fcallback"),
            // Unencoded in the query, as some servers write it.
            "https://auth.openai.com/oauth/authorize?redirect_uri=http://localhost:1455/auth/callback",
        ]
        for url in allowed {
            #expect(try makePage(url).rejection == nil, "\(url)")
            #expect((try? validated(url).get()) == (try makePage(url)), "\(url)")
        }
    }

    @Test func aPageThatIsNotHTTPSIsRefused() {
        for url in ["http://auth.openai.com/oauth/authorize", "ftp://auth.openai.com/", "/oauth/authorize",
                    "auth.openai.com/oauth/authorize"] {
            #expect(validated(url) == .failure(.notHTTPS), "\(url)")
        }
    }

    /// Exact host matches only: a subdomain, a suffix trick, a trailing dot and
    /// a look-alike are all someone else's server.
    @Test func aPageOnAnyOtherHostIsRefused() {
        let urls = [
            "https://example.com/oauth/authorize",
            "https://evil.auth.openai.com/oauth/authorize",
            "https://auth.openai.com.example.com/oauth/authorize",
            "https://auth.openai.com./oauth/authorize",
            "https://openai.com/oauth/authorize",
            "https://xn--chatgt-l0a.com/",
            "https:///oauth/authorize",
        ]
        for url in urls {
            #expect(validated(url) == .failure(.hostNotAllowed), "\(url) → \(validated(url))")
        }
        #expect((try? validated("not a url at all").get()) == nil)
    }

    /// `https://auth.openai.com@example.com/` reads as OpenAI and is example.com;
    /// a user, or a password, on an allowed host is refused too.
    @Test func aPageWithAUserOrAPasswordIsRefused() {
        #expect(validated("https://auth.openai.com@example.com/oauth") == .failure(.hasCredentials))
        #expect(validated("https://user@auth.openai.com/oauth") == .failure(.hasCredentials))
        #expect(validated("https://:secret@auth.openai.com/oauth") == .failure(.hasCredentials))
        #expect(validated("https://user:pass@auth.openai.com/oauth") == .failure(.hasCredentials))
    }

    @Test func aPageOnAnExplicitPortIsRefused() {
        #expect(validated("https://auth.openai.com:8443/oauth/authorize") == .failure(.hasPort))
        #expect(validated("https://auth.openai.com:443/oauth/authorize") == .failure(.hasPort))
    }

    /// The result goes where `redirect_uri` says: only to Codex on this Mac.
    @Test func aRedirectOffThisMacIsRefused() {
        let refused = [
            "https%3A%2F%2Flocalhost%3A1455%2Fauth%2Fcallback", // https: Codex listens on plain http
            "http%3A%2F%2Fexample.com%2Fauth%2Fcallback",
            "http%3A%2F%2Flocalhost.example.com%2Fcallback",
            "http%3A%2F%2F127.0.0.1.example.com%2Fcallback",
            "http%3A%2F%2F127.0.0.2%2Fcallback",
            "http%3A%2F%2F0.0.0.0%3A1455%2Fcallback",
            "http%3A%2F%2F10.0.0.1%3A1455%2Fcallback",
            "http%3A%2F%2F127.0.0.%2531%2Fcallback", // 127.0.0.%31: not the address as it travels
            "http%3A%2F%2Flocalhost%252Eexample.com%2Fcallback",
            "http%3A%2F%2Flocalhost%3A1455%40example.com%2Fcallback", // user `localhost`, host example.com
            "%2Fauth%2Fcallback", // relative: whose host?
            "localhost%3A1455%2Fauth%2Fcallback",
            "",
        ]
        for redirect in refused {
            let url = redirecting(to: redirect)
            #expect(validated(url) == .failure(.redirectNotLoopback), "\(redirect) → \(validated(url))")
        }
    }

    /// A loopback host with a user or a password in it is still refused: an
    /// address dressed up to mislead.
    @Test func aRedirectWithAUserOrAPasswordIsRefused() {
        for redirect in ["http%3A%2F%2Fuser%40localhost%3A1455%2Fcallback",
                         "http%3A%2F%2F%3Apass%40127.0.0.1%2Fcallback",
                         "http%3A%2F%2Fu%3Ap%40%5B%3A%3A1%5D%2Fcallback"] {
            #expect(validated(redirecting(to: redirect)) == .failure(.redirectNotLoopback), "\(redirect)")
        }
    }

    /// Every `redirect_uri`, in any case, and one with no value: a server may
    /// read the first, the last, or the one spelled differently.
    @Test func everyRedirectIsCheckedWhateverItsCaseOrPlace() {
        let loopback = "http%3A%2F%2Flocalhost%3A1455%2Fauth%2Fcallback"
        let elsewhere = "http%3A%2F%2Fexample.com%2Fcallback"
        let urls = [
            "https://auth.openai.com/oauth/authorize?redirect_uri=\(loopback)&redirect_uri=\(elsewhere)",
            "https://auth.openai.com/oauth/authorize?redirect_uri=\(elsewhere)&redirect_uri=\(loopback)",
            "https://auth.openai.com/oauth/authorize?redirect_uri=\(loopback)&Redirect_URI=\(elsewhere)",
            "https://auth.openai.com/oauth/authorize?REDIRECT_URI=\(elsewhere)",
            "https://auth.openai.com/oauth/authorize?state=x&redirect_uri",
        ]
        for url in urls {
            #expect(validated(url) == .failure(.redirectNotLoopback), "\(url)")
        }
        // Two loopback ones are both Codex's.
        let twice = "https://auth.openai.com/oauth/authorize?redirect_uri=\(loopback)&redirect_uri=\(loopback)"
        #expect(validated(twice).map { _ in true } == .success(true))
        // A parameter that only contains the name is not it.
        let other = "https://auth.openai.com/oauth/authorize?not_redirect_uri=\(elsewhere)&redirect_uri=\(loopback)"
        #expect(validated(other).map { _ in true } == .success(true))
    }

    /// A link that names no `redirect_uri` leaves where its result goes to the
    /// server's registration for whichever client it names — not something
    /// Glint checked — so it is refused, whatever else it carries (the
    /// 2026-11-29 review's links among them).
    @Test func aPageThatNamesNoRedirectIsRefused() {
        let elsewhere = "http%3A%2F%2Fexample.com%2Fcallback"
        let urls = [
            "https://auth.openai.com/oauth/authorize",
            "https://AUTH.OpenAI.com/oauth/authorize",
            "https://chatgpt.com/auth/login",
            "https://auth.openai.com/oauth/authorize?client_id=x&state=abc",
            "https://auth.openai.com/log-in?continue=https://evil.example",
            "https://chatgpt.com/auth/login?next=https://evil.example",
            "https://auth.openai.com/oauth/authorize?not_redirect_uri=\(elsewhere)",
            "https://auth.openai.com/oauth/authorize?redirect_urix=\(callback)&redirect=\(callback)",
            // Only the query reaches the server; a fragment is not it.
            "https://auth.openai.com/oauth/authorize?state=abc#redirect_uri=\(callback)",
            "https://auth.openai.com/oauth/authorize#redirect_uri=\(callback)",
        ]
        for url in urls {
            #expect(validated(url) == .failure(.noRedirect), "\(url) → \(validated(url))")
        }
    }

    /// A request object — by value (`request`) or by reference
    /// (`request_uri`, pushed or not) — is read by the server in place of the
    /// query, so the loopback `redirect_uri` beside it may not be the one
    /// used. Refused in any case or spelling, with a value or without.
    @Test func aPageWithARequestObjectIsRefused() {
        let base = "https://auth.openai.com/oauth/authorize?redirect_uri=\(callback)&state=\(state)"
        let objects = [
            "request_uri=https%3A%2F%2Fevil.example%2Freq",
            "request_uri=https://evil.example/req",
            "request_uri=urn%3Aietf%3Aparams%3Aoauth%3Arequest_uri%3Abwc4JK",
            "request=eyJhbGciOiJub25lIn0.eyJyZWRpcmVjdF91cmkiOiJodHRwczovL2V2aWwuZXhhbXBsZSJ9.",
            "Request_URI=https%3A%2F%2Fevil.example%2Freq",
            "REQUEST=x",
            "request%5Furi=https%3A%2F%2Fevil.example%2Freq",
            "request_uri",
            "request=",
        ]
        for object in objects {
            for url in [base + "&" + object, "https://auth.openai.com/oauth/authorize?\(object)&redirect_uri=\(callback)"] {
                #expect(validated(url) == .failure(.requestObject), "\(url) → \(validated(url))")
            }
        }
        // Checked before the redirect: one with no redirect at all is a
        // request object too.
        #expect(validated("https://auth.openai.com/oauth/authorize?request_uri=x") == .failure(.requestObject))
        // A parameter that only contains the name is not one.
        for other in ["requester=x", "request_type=x", "not_request_uri=x", "requests=x"] {
            #expect(validated(base + "&" + other).map { _ in true } == .success(true), "\(other)")
        }
    }

    @Test func theLoopbackHostsAreExactlyThisMacs() {
        #expect(BrowserSignInPage.loopbackHosts == ["localhost", "127.0.0.1", "[::1]", "::1"])
        #expect(BrowserSignInPage.isLoopbackRedirect("http://localhost:1455/auth/callback"))
        #expect(BrowserSignInPage.isLoopbackRedirect("http://127.0.0.1/"))
        #expect(BrowserSignInPage.isLoopbackRedirect("http://[::1]:1455/"))
        for address in ["https://localhost/", "http://localhost./", "http://[0:0:0:0:0:0:0:1]/", "file://localhost/x",
                        "http://user@localhost/", "http://:p@localhost/", "//localhost/"] {
            #expect(!BrowserSignInPage.isLoopbackRedirect(address), "\(address)")
        }
    }

    /// The opener checks the value it is handed with `rejection`, the engine the
    /// string it received with `validated`; the two must agree.
    @Test func aBuiltPageIsJudgedAsItsStringIs() throws {
        let urls = [
            page, "http://auth.openai.com/", "https://example.com/", "https://user@chatgpt.com/", "https://chatgpt.com:1/",
            redirecting(to: "http%3A%2F%2Fexample.com%2F"), redirecting(to: "http%3A%2F%2Flocalhost%2F"),
            "https://auth.openai.com/oauth/authorize?state=abc", redirecting(to: callback) + "&request_uri=x",
        ]
        for url in urls {
            let built = try makePage(url)
            switch validated(url) {
            case .success: #expect(built.rejection == nil, "\(url)")
            case let .failure(reason): #expect(built.rejection == reason, "\(url)")
            }
        }
    }

    // MARK: - Naming a refused host

    /// A page refused for its host names that host — through the device-code
    /// page's own rule, `isNameableRefusedHost` — so the owner can say which one
    /// it was and the allow-list be widened; never the path or the query.
    @Test func aPageOffTheAllowListNamesItsHostAndNothingElse() throws {
        let cases: [(String, String)] = [
            ("https://login.example.com/oauth/authorize?state=\(state)", "login.example.com"),
            ("https://Auth.OpenAI.com.Example.com/oauth", "auth.openai.com.example.com"),
            ("https://chatg\u{0440}t.com/oauth", "xn--chatgt-frf.com"),
            ("http://example.com/oauth", "example.com"),
        ]
        for (url, host) in cases {
            #expect(BrowserSignInPage.refusedHost(authURL: url, loginID: "login-1") == host, "\(url)")
            #expect(try makePage(url).refusedHost == host, "\(url)")
        }
    }

    /// A page refused for its scheme, port, user or redirect is on an allowed
    /// host: naming it would say the list was wrong when it was not.
    @Test func aPageRefusedForAnythingButItsHostNamesNoHost() throws {
        for url in ["http://auth.openai.com/oauth", "https://auth.openai.com:8443/oauth", "https://u:p@chatgpt.com/",
                    redirecting(to: "http%3A%2F%2Fexample.com%2F"), "https://auth.openai.com/oauth?state=\(state)",
                    redirecting(to: callback) + "&request_uri=x"] {
            #expect(BrowserSignInPage.refusedHost(authURL: url, loginID: nil) == nil, "\(url)")
            #expect(try makePage(url).refusedHost == nil, "\(url)")
        }
    }

    /// A host that spells out one of the link's query values — the state, the
    /// code challenge — or the login's id is never named: it would put them in
    /// the log. Compared without case or punctuation.
    @Test func aHostThatHoldsAQueryValueOrTheLoginIDIsNeverNamed() {
        let stateHost = "https://\(state.lowercased()).example.com/oauth?state=\(state)"
        #expect(BrowserSignInPage.refusedHost(authURL: stateHost, loginID: nil) == nil)
        let punctuated = "https://zq8wn3-statevaluethatislong.example/oauth?state=\(state)"
        #expect(BrowserSignInPage.refusedHost(authURL: punctuated, loginID: nil) == nil)
        let challengeHost = "https://x\(challengeValue.lowercased()).example/?code_challenge=\(challengeValue)"
        #expect(BrowserSignInPage.refusedHost(authURL: challengeHost, loginID: nil) == nil)
        let loginHost = "https://login-7f3a9c.example/oauth"
        #expect(BrowserSignInPage.refusedHost(authURL: loginHost, loginID: "LOGIN-7F3A9C") == nil)
        #expect(BrowserSignInPage.refusedHost(authURL: loginHost, loginID: "another-id") == "login-7f3a9c.example")
        // A value only the decoded form of an international host spells.
        let decoded = "https://\u{E4}12345678.example/oauth?state=\u{E4}12345678"
        #expect(BrowserSignInPage.refusedHost(authURL: decoded, loginID: nil) == nil)
        // Short values — `code`, `S256` — carry no secret, and do not hide a host.
        let short = "https://codex.example/oauth?response_type=code&code_challenge_method=S256"
        #expect(BrowserSignInPage.refusedHost(authURL: short, loginID: nil) == "codex.example")
        // Nor does anything but a plain DNS name get named.
        for url in ["https:///oauth", "not a url at all", "https://exa_mple.com/", "https://exa%41mple.com/"] {
            #expect(BrowserSignInPage.refusedHost(authURL: url, loginID: nil) == nil, "\(url)")
        }
    }
}
