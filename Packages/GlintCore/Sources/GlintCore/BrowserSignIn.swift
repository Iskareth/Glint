//  BrowserSignIn.swift — Codex's browser sign-in, as values (PLAN §4.4,
//  THREAT-MODEL T6; the owner's decision of 2026-11-29).
//
//  ChatGPT refused Codex's device-code sign-in on the owner's own account on
//  2026-11-29: its page asked him to switch device-code sign-in on in
//  ChatGPT's security settings first. So Glint's ChatGPT sign-in is Codex's
//  own browser flow now — the one `codex login` and the Codex app use — and
//  the device code is the fallback. `account/login/start {type: "chatgpt"}`
//  answers a `loginId` and an `authUrl`, the "URL the client should open in a
//  browser to initiate the OAuth flow" (the pinned schema); the user signs in
//  there, in their own browser; the browser hands the result to Codex on this
//  Mac, on a loopback address; Codex stores the auth and says so with
//  `account/login/completed`. Glint never sees a password, a token or the
//  authorisation code (PLAN §5, §11).
//
//  What Glint does see is the page's link. It is not a code to type, but it
//  carries the flow's state and code challenge, and a browser that completes
//  it signs Codex in to whichever account signs in there: a link that leaves
//  this Mac lets someone else choose the account Glint's engine runs on. So
//  it is treated as the device code is (THREAT-MODEL A3): every textual form
//  of the value is redacted, and the link is opened — on the user's own press
//  — and never logged, shown as text, copied or stored.
//
//  It is checked before anything opens it, by the device-code page's rules —
//  https, a host on the same allow-list, no user or password, no port — and
//  two more, so the result can only come back to Codex on this Mac: its query
//  names a `redirect_uri`, and every one is http on a loopback host; and it
//  carries no request object (`request`, `request_uri`), which a server reads
//  in place of the query and which can name a redirect Glint cannot see. A
//  link with no `redirect_uri` is refused, not trusted: where its result went
//  would be the server's choice for that client, not something Glint checked
//  (the 2026-11-29 review).

import Foundation

/// Which of an engine's in-app sign-ins an attempt is (`Engine.beginSignIn`
/// [Engines]).
public enum SignInMethod: String, Sendable, Equatable, CaseIterable {
    /// The provider's own browser sign-in — for Codex, `account/login/start
    /// {type: "chatgpt"}`: its page opens in the user's browser, and the
    /// provider's binary receives the result on this Mac.
    case browser
    /// The fallback: a page and a one-time code the user enters there
    /// (`DeviceCodeChallenge`). ChatGPT accepts it only once the user has
    /// switched device-code sign-in on in its security settings.
    case deviceCode
}

/// The page of a browser sign-in (Codex `account/login/start {type:
/// "chatgpt"}` → `authUrl`; ENGINES §4.2). Opened, never drawn as text.
public struct BrowserSignInPage: Sendable, Equatable {
    public let url: URL

    /// Builds the value as the engine received it. It is not checked here, so
    /// that a page can always be represented and then refused — run
    /// `rejection` (or `validated`) before opening one.
    public init(url: URL) {
        self.url = url
    }
}

// MARK: - Redaction (THREAT-MODEL T6)

extension BrowserSignInPage: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The type's name and nothing else, as `DeviceCodeChallenge.redacted` is:
    /// not `description`, which `os.Logger` and interpolation use, not
    /// `debugDescription`, which `print` of an optional or of a `SignInEvent`
    /// uses, and not the mirror `dump` walks.
    public static let redacted = "BrowserSignInPage(redacted)"

    public var description: String { Self.redacted }
    public var debugDescription: String { Self.redacted }
    public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

// MARK: - What may be opened

public extension BrowserSignInPage {
    /// The hosts the page may be on: the device-code page's list itself
    /// (`DeviceCodeChallenge.allowedVerificationHosts`), never a copy, so the
    /// owner's sign-in widens both at once. **INFERRED**, as that list is:
    /// 0.172.0's strings name `https://auth.openai.com` beside `/auth/callback`,
    /// and no browser sign-in has run here yet.
    static var allowedHosts: Set<String> { DeviceCodeChallenge.allowedVerificationHosts }

    /// OAuth's name for where the page sends its result (RFC 6749 §3.1.2),
    /// compared without case. The page must name one.
    static let redirectParameter = "redirect_uri"

    /// A request object by value or by reference (RFC 9101 §5, RFC 9126 §4),
    /// compared without case: the server reads the request from it in place
    /// of the query, so it can name a redirect the query does not show.
    /// Codex's own link carries neither.
    static let requestObjectParameters: Set<String> = ["request", "request_uri"]

    /// The hosts a `redirect_uri` may name: this Mac's loopback, by name or
    /// address. Compared with the host as it travels (`encodedHost`), so
    /// `127.0.0.%31` is not `127.0.0.1`; `[::1]` with its brackets, as
    /// Foundation reports it, and without, should another version not.
    static let loopbackHosts: Set<String> = ["localhost", "127.0.0.1", "[::1]", "::1"]

    /// The fewest letters and digits a query value has before a refused host
    /// is checked for it (`refusedHost`): the flow's state and code challenge
    /// run to dozens; `code` and `S256` cannot carry a secret.
    static let shortestQuerySecret = 8

    /// Why a page may not be opened. No case carries the URL: a rejection is
    /// logged, and the link is credential material until it is used.
    enum Rejection: Error, Sendable, Equatable {
        /// Not `https`: the sign-in would happen on a page anyone on the
        /// network path could have served.
        case notHTTPS
        /// No host, or one off `allowedHosts`.
        case hostNotAllowed
        /// `user:password@` in the URL — the classic way to make a foreign
        /// host read as a trusted one at a glance.
        case hasCredentials
        /// An explicit port: no sign-in page needs one, and it makes the same
        /// host a different server.
        case hasPort
        /// A `redirect_uri` that is not http on a loopback host, or holds a
        /// user or a password: the browser would hand the sign-in's result to
        /// a server that is not Codex on this Mac.
        case redirectNotLoopback
        /// No `redirect_uri` at all: where the result goes would be the
        /// server's choice for whichever client the link names, not something
        /// Glint has checked.
        case noRedirect
        /// A `request` or `request_uri`: a request object the server reads in
        /// place of the query, whose redirect Glint cannot see.
        case requestObject
    }

    /// `nil` when the page may be opened; otherwise why not.
    var rejection: Rejection? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return .hostNotAllowed
        }
        return Self.rejection(of: components)
    }

    /// The page, built from the string the engine received, if it may be
    /// opened; the reason otherwise. The engine runs this before it yields a
    /// `SignInEvent.browserPage`.
    static func validated(authURL: String) -> Result<BrowserSignInPage, Rejection> {
        guard let components = URLComponents(string: authURL), let url = components.url else {
            return .failure(.hostNotAllowed)
        }
        if let rejection = rejection(of: components) {
            return .failure(rejection)
        }
        return .success(BrowserSignInPage(url: url))
    }

    /// Whether `address` is somewhere the page may send its result: http, a
    /// loopback host, no user and no password. Any port and path: Codex
    /// chooses its own.
    static func isLoopbackRedirect(_ address: String) -> Bool {
        guard let components = URLComponents(string: address),
              components.scheme?.lowercased() == "http",
              components.user == nil, components.password == nil,
              let host = components.encodedHost?.lowercased()
        else { return false }
        return loopbackHosts.contains(host)
    }

    // MARK: Naming a refused host

    /// The host of a page that was refused, when it can be named: what
    /// `DeviceCodeChallenge.isNameableRefusedHost` names — lowercased, off the
    /// allow-list, a plain DNS name — and holding nothing of the link's
    /// query values or of the login's id, compared without case or
    /// punctuation, so a host that spells the state out is never logged.
    /// `nil` otherwise. The engine names it with the strings it received
    /// (`SignInEvent.rejectedPage`); the card, from a page it refused itself.
    static func refusedHost(authURL: String, loginID: String?) -> String? {
        guard let components = URLComponents(string: authURL) else { return nil }
        return refusedHost(of: components, loginID: loginID)
    }

    /// `refusedHost(authURL:loginID:)` for a page already built, whose login
    /// id the holder does not know.
    var refusedHost: String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        return Self.refusedHost(of: components, loginID: nil)
    }

    private static func refusedHost(of components: URLComponents, loginID: String?) -> String? {
        guard let host = components.encodedHost?.lowercased(),
              DeviceCodeChallenge.isNameableRefusedHost(host)
        else { return nil }
        let secrets = (components.queryItems ?? []).compactMap(\.value).map(alphanumerics)
            .filter { $0.count >= shortestQuerySecret }
            + [loginID].compactMap { $0 }.map(alphanumerics).filter { !$0.isEmpty }
        // Both forms: the decoded one is what an international name spells.
        for form in [host, components.host ?? ""] {
            let letters = alphanumerics(form)
            if secrets.contains(where: { letters.contains($0) }) { return nil }
        }
        return host
    }

    private static func alphanumerics(_ text: String) -> String {
        String(text.unicodeScalars.filter(CharacterSet.alphanumerics.contains)).lowercased()
    }

    private static func rejection(of components: URLComponents) -> Rejection? {
        guard components.scheme?.lowercased() == "https" else { return .notHTTPS }
        guard components.user == nil, components.password == nil else { return .hasCredentials }
        guard components.port == nil else { return .hasPort }
        guard let host = components.host?.lowercased(), allowedHosts.contains(host) else {
            return .hostNotAllowed
        }
        let items = components.queryItems ?? []
        // A request object first: with one, the query's redirect may not be
        // the one the server uses.
        guard !items.contains(where: { requestObjectParameters.contains($0.name.lowercased()) }) else {
            return .requestObject
        }
        // Every `redirect_uri`, in any case: a server may read the first, the
        // last or one spelled differently.
        let redirects = items.filter { $0.name.lowercased() == redirectParameter }
        guard !redirects.isEmpty else { return .noRedirect }
        for item in redirects {
            guard let value = item.value, isLoopbackRedirect(value) else { return .redirectNotLoopback }
        }
        return nil
    }
}
