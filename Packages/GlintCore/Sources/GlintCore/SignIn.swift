//  SignIn.swift — what an engine's in-app sign-in reports, as values
//  (`SetupGuide.Connect.inApp`; PLAN §4.4, THREAT-MODEL T6).
//
//  Codex signs in through its own `account/login/start`: since 2026-11-29 its
//  browser sign-in first (`BrowserSignIn.swift`), and this file's device-code
//  flow as the fallback — the official binary asks OpenAI for a verification
//  page and a one-time code, Glint shows both, and the user finishes in their
//  browser. The binary performs and stores the auth; Glint never sees a
//  password or a token and never drives the browser (PLAN §11).
//
//  What Glint *does* see is the challenge, and THREAT-MODEL A3 says what that
//  is: a bearer credential until it is redeemed — whoever enters the code
//  first decides which account Glint's engine is signed in to. So the
//  challenge's every textual form is redacted (T6: "never logged — not even at
//  debug level"); a stray `String(describing:)` in a log line, an `os.Logger`
//  interpolation or a `dump` prints the type's name and nothing of its
//  content. Only the card shows it, because showing it is the point.
//
//  The challenge is also checked before it is shown. The verification URL is
//  the one thing on the card the user is asked to trust with their account,
//  and it arrives from a process that speaks for a server Glint does not
//  control; a page on any other host would be a phishing page with Glint's
//  frame around it. `rejection` is the check, and both the engine (before it
//  yields the challenge) and the card (before it shows one) run it.
//
//  These live in GlintCore because the engine produces them and the UI shows
//  them (ARCHITECTURE §2). Nothing here encodes a wire shape: the engine maps
//  `loginId`, `verificationUrl` and `userCode` onto these and keeps the
//  `loginId` to itself.

import Foundation

/// One step of an in-app sign-in, in the order an attempt reports them: at
/// most one `challenge` (a device code) or `browserPage` (a browser
/// sign-in), then exactly one of the endings.
///
/// The endings Glint itself knows the reason for are typed, not sentences:
/// the card draws DESIGN §9.5's own words for them (`EngineSetup`, GlintUI),
/// so an engine cannot put words of its own on the screen in their place —
/// it once did, for all three (M4 review, finding 9).
public enum SignInEvent: Sendable, Equatable {
    /// The page to open and the code to enter on it. Shown, never logged.
    case challenge(DeviceCodeChallenge)
    /// The browser sign-in's page, already checked
    /// (`BrowserSignInPage.validated`): opened in the user's browser once, on
    /// their own press (`DeviceCodeSignIn`, GlintUI), and again only on `Open
    /// the page again`. Never drawn as text, logged or copied.
    case browserPage(BrowserSignInPage)
    /// The provider reports the sign-in finished. Whether the engine is now
    /// signed in is still the engine's `status()` to say.
    case completed
    /// The attempt ended without a sign-in, and the provider said why: its
    /// sentence, never a code or a URL. **Empty** when it gave none Glint
    /// will show — the card then says its own `Sign-in didn't finish.`
    case failed(String)
    /// The provider offered a page that failed `DeviceCodeChallenge.rejection`,
    /// so the challenge was never yielded — never shown, never opened — and
    /// the attempt is over. `host` is `refusedHost`: the page's host when it
    /// is the reason and can be named — so the owner can say which host it
    /// was and the allow-list be widened from that (ENGINES §5.2 Q2) — and
    /// `nil` otherwise. Never the path, the query or the code.
    case rejectedPage(host: String?)
    /// The engine stopped — its process ended — before the sign-in did.
    case stopped
    /// The provider would not start the sign-in: it refused `account/login/
    /// start` — a Codex whose policy allows another sign-in only, or one that
    /// no longer offers this one — or answered in a shape Glint cannot read.
    /// Typed, so the card says DESIGN §9.5's words, never the provider's
    /// refusal, and offers the other way in.
    case notStarted
    /// The engine stopped waiting for the browser and cancelled the sign-in
    /// (`CodexEngine.Configuration.browserSignInTimeout`).
    case timedOut
    /// The attempt was cancelled, by the user or the engine.
    case cancelled
}

/// The page and the code of a device-code sign-in (Codex
/// `account/login/start {type: "chatgptDeviceCode"}` → `verificationUrl`,
/// `userCode`; ENGINES §4.8). The schema reports **no expiry**, so nothing
/// here pretends to know one: the card offers a new code instead.
public struct DeviceCodeChallenge: Sendable, Equatable {
    public let verificationURL: URL
    public let userCode: String

    /// Builds the value as the engine received it. It is not checked here, so
    /// that a challenge can always be represented and then refused — run
    /// `rejection` (or `validated`) before showing one.
    public init(verificationURL: URL, userCode: String) {
        self.verificationURL = verificationURL
        self.userCode = userCode
    }
}

// MARK: - Redaction (THREAT-MODEL T6)

extension DeviceCodeChallenge: CustomStringConvertible, CustomDebugStringConvertible, CustomReflectable {
    /// The type's name and nothing else. A device code is a bearer credential
    /// until redeemed, so no textual form of this value carries it — not
    /// `description`, which `os.Logger` and string interpolation use, not
    /// `debugDescription`, which `print` of an optional or of a
    /// `SignInEvent` uses, and not the mirror `dump` walks.
    public static let redacted = "DeviceCodeChallenge(redacted)"

    public var description: String { Self.redacted }
    public var debugDescription: String { Self.redacted }
    public var customMirror: Mirror { Mirror(self, children: [], displayStyle: .struct) }
}

// MARK: - What may be shown

public extension DeviceCodeChallenge {
    /// The hosts a verification page may be on. **INFERRED**: the 0.155.1
    /// schema types `verificationUrl` as a plain string and no device-code
    /// sign-in has run here yet (ENGINES §5.2 Q2), so these are OpenAI's
    /// sign-in host and ChatGPT's own, not measured values. Exact matches
    /// only — no subdomain, no trailing dot — because the list is the check:
    /// widen it from the owner's live sign-in, which records the real host,
    /// never by loosening the comparison.
    static let allowedVerificationHosts: Set<String> = ["auth.openai.com", "chatgpt.com"]

    /// The longest user code that is shown. **INFERRED** from device-code
    /// practice (RFC 8628 §6.1 recommends short codes typed by hand); the
    /// real length is the owner's live sign-in to record.
    static let maximumUserCodeLength = 32

    /// Why a challenge may not be shown. No case carries the URL or the code:
    /// a rejection is logged, and they are credentials.
    enum Rejection: Error, Sendable, Equatable {
        /// Not `https`: the code would be entered on a page anyone on the
        /// network path could have served.
        case notHTTPS
        /// No host, or one off `allowedVerificationHosts`.
        case hostNotAllowed
        /// `user:password@` in the URL — the classic way to make a foreign
        /// host read as a trusted one at a glance.
        case hasCredentials
        /// An explicit port: no sign-in page needs one, and it makes the
        /// same host a different server.
        case hasPort
        /// Empty, too long, or holding anything but ASCII letters, digits
        /// and hyphens. The code is drawn large on the card; a "code" that
        /// could carry a sentence could carry an instruction.
        case unexpectedCode
    }

    /// `nil` when the challenge may be shown; otherwise why not.
    var rejection: Rejection? {
        guard let components = URLComponents(url: verificationURL, resolvingAgainstBaseURL: false) else {
            return .hostNotAllowed
        }
        return Self.rejection(of: components, userCode: userCode)
    }

    /// The challenge, built from the strings the engine received, if it may
    /// be shown; the reason otherwise. The engine runs this before it yields
    /// a `SignInEvent.challenge`.
    static func validated(verificationURL: String, userCode: String) -> Result<DeviceCodeChallenge, Rejection> {
        guard let components = URLComponents(string: verificationURL), let url = components.url else {
            return .failure(.hostNotAllowed)
        }
        if let rejection = rejection(of: components, userCode: userCode) {
            return .failure(rejection)
        }
        return .success(DeviceCodeChallenge(verificationURL: url, userCode: userCode))
    }

    // MARK: Naming a refused host

    /// The host of a page that was refused, when the host is why and it can
    /// be named: lowercased, off `allowedVerificationHosts`, a plain DNS name
    /// (ASCII letters, digits, hyphens and dots, at most 253 characters) and
    /// holding nothing of the code — compared without case or punctuation, so
    /// `qwer-7531.example.com` holds `QWER7531`. `nil` otherwise: a page
    /// refused for its scheme, its port or its code is on an allowed host,
    /// and naming that host would say the list was wrong when it was not.
    ///
    /// A host is not a credential — the code and a link that carries it are
    /// (THREAT-MODEL A3) — so this one may be logged and shown; a host that
    /// holds the code is neither. The engine names it with the strings it
    /// received (`SignInEvent.rejectedPage`); the card, from a challenge it
    /// refused itself.
    static func refusedHost(verificationURL: String, userCode: String) -> String? {
        guard let components = URLComponents(string: verificationURL) else { return nil }
        return refusedHost(of: components, userCode: userCode)
    }

    /// `refusedHost(verificationURL:userCode:)` for a challenge already built.
    var refusedHost: String? {
        guard let components = URLComponents(url: verificationURL, resolvingAgainstBaseURL: false) else {
            return nil
        }
        return Self.refusedHost(of: components, userCode: userCode)
    }

    /// Whether `host` is one `refusedHost` could have named — what the card
    /// checks a host it is handed against, whichever engine named it. It
    /// cannot check the code, which it never sees: the engine did that.
    static func isNameableRefusedHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.count <= 253, host == host.lowercased(),
              !allowedVerificationHosts.contains(host)
        else { return false }
        return host.unicodeScalars.allSatisfy { scalar in
            switch scalar {
            case "a" ... "z", "0" ... "9", "-", ".": true
            default: false
            }
        }
    }

    /// The host as it travels — `encodedHost`, so an international name is
    /// named in its `xn--` form, which cannot pass for an allowed host the
    /// way its rendering can, and a percent-escape is not a plain name.
    private static func refusedHost(of components: URLComponents, userCode: String) -> String? {
        guard let host = components.encodedHost?.lowercased(), isNameableRefusedHost(host) else { return nil }
        let code = alphanumerics(userCode)
        if !code.isEmpty {
            // Both forms: the decoded one is what an international name spells.
            for form in [host, components.host ?? ""] where alphanumerics(form).contains(code) {
                return nil
            }
        }
        return host
    }

    private static func alphanumerics(_ text: String) -> String {
        String(text.unicodeScalars.filter(CharacterSet.alphanumerics.contains)).lowercased()
    }

    private static func rejection(of components: URLComponents, userCode: String) -> Rejection? {
        guard components.scheme?.lowercased() == "https" else { return .notHTTPS }
        guard components.user == nil, components.password == nil else { return .hasCredentials }
        guard components.port == nil else { return .hasPort }
        guard let host = components.host?.lowercased(), allowedVerificationHosts.contains(host) else {
            return .hostNotAllowed
        }
        guard isExpectedCode(userCode) else { return .unexpectedCode }
        return nil
    }

    private static func isExpectedCode(_ code: String) -> Bool {
        guard !code.isEmpty, code.count <= maximumUserCodeLength else { return false }
        return code.unicodeScalars.allSatisfy { scalar in
            switch scalar {
            case "A" ... "Z", "a" ... "z", "0" ... "9", "-": true
            default: false
            }
        }
    }
}
