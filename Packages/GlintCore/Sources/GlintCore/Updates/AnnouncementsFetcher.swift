//  AnnouncementsFetcher.swift — the one network request Glint's own code
//  makes (M7; PLAN §4.10, THREAT-MODEL §7 "Network only through the CLIs").
//
//  Sparkle fetches the appcast; this fetches the announcements and their
//  signature, and nothing else: a `AnnouncementsResource` is one of the two
//  constant endpoints (`UpdateEndpoints`), so no caller can point it
//  anywhere.
//
//  The request carries the IP (unavoidable), the time, and the app version in
//  `User-Agent: Glint/<version>` — and nothing more Glint can withhold:
//
//  - an **ephemeral** session with no URL cache, no cookie storage, no
//    credential storage, `httpShouldSetCookies` off and cookies never
//    accepted, so nothing is sent from an earlier request and nothing is
//    kept for a later one, and nothing is written to disk
//    (`ARCHITECTURE.md` §9 has the measurement);
//  - an explicit `User-Agent`, which replaces CFNetwork's own (that one names
//    the CFNetwork and Darwin versions), and a fixed `Accept-Language: en`,
//    which replaces the user's preferred languages;
//  - **no redirect is followed** — a 3xx is a failure, so a moved or
//    hijacked Pages site cannot send the request on to another host;
//  - a short timeout, and the size cap enforced **while receiving** — a
//    `Content-Length` over it is refused before any byte is read, and a body
//    that runs past it is cut off at the first byte over.
//
//  When it runs is the App's (`UpdateController`): from Sparkle's
//  `updater(_:didFinishLoading:)`, so it rides Sparkle's daily cadence and
//  the user's opt-in, and Glint has no timer of its own for it.

import Foundation

/// What the fetcher may request: the announcements, or their signature.
public enum AnnouncementsResource: Sendable, CaseIterable {
    case document
    case signature

    public var url: URL? {
        switch self {
        case .document: UpdateEndpoints.announcements
        case .signature: UpdateEndpoints.announcementsSignature
        }
    }

    /// The most bytes it may be.
    public var limit: Int {
        switch self {
        case .document: AnnouncementFeed.maxDocumentBytes
        case .signature: AnnouncementSignature.maxSignatureFileBytes
        }
    }
}

public enum AnnouncementsFetchFailure: Error, Equatable, Sendable {
    /// The constant did not make a URL — never, but not force-unwrapped.
    case noURL
    case transport
    case notHTTP
    /// Any status but 200 — a refused redirect lands here with its 3xx.
    case status(Int)
    /// The response came from somewhere other than the endpoint asked for.
    case wrongURL
    case tooLarge
}

public protocol AnnouncementsFetching: Sendable {
    /// `resource`'s body, whole, at most `resource.limit` bytes.
    func fetch(_ resource: AnnouncementsResource) async throws(AnnouncementsFetchFailure) -> Data
}

/// The fetcher over Foundation's `URLSession`.
public final class URLSessionAnnouncementsFetcher: AnnouncementsFetching {
    private let session: URLSession
    private let userAgent: String

    /// The request's limits.
    public static let requestTimeout: TimeInterval = 15
    public static let resourceTimeout: TimeInterval = 30

    /// `appVersion` is the bundle's `CFBundleShortVersionString`.
    /// `protocolClasses` is for tests: a stub that answers in place of the
    /// network.
    public init(appVersion: String, protocolClasses: [AnyClass]? = nil) {
        userAgent = Self.userAgent(appVersion: appVersion)
        session = URLSession(configuration: Self.configuration(protocolClasses: protocolClasses),
                             delegate: RedirectRefuser(), delegateQueue: nil)
    }

    deinit {
        session.invalidateAndCancel()
    }

    /// `Glint/<version>`: the version's leading digits and dots, at most 20,
    /// so nothing else can ride in the header.
    static func userAgent(appVersion: String) -> String {
        let version = String(appVersion.prefix { $0.isASCII && ($0.isNumber || $0 == ".") }.prefix(20))
        return "Glint/\(version.isEmpty ? "0" : version)"
    }

    /// An ephemeral session that keeps nothing and sends nothing kept.
    static func configuration(protocolClasses: [AnyClass]?) -> URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.httpCookieAcceptPolicy = .never
        configuration.urlCredentialStorage = nil
        configuration.timeoutIntervalForRequest = requestTimeout
        configuration.timeoutIntervalForResource = resourceTimeout
        configuration.waitsForConnectivity = false
        configuration.tlsMinimumSupportedProtocolVersion = .TLSv12
        if let protocolClasses { configuration.protocolClasses = protocolClasses }
        return configuration
    }

    /// The request for `url`: a GET with Glint's two headers and no others.
    static func request(for url: URL, userAgent: String) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData,
                                 timeoutInterval: requestTimeout)
        request.httpMethod = "GET"
        request.httpShouldHandleCookies = false
        request.setValue(userAgent, forHTTPHeaderField: "User-Agent")
        request.setValue("en", forHTTPHeaderField: "Accept-Language")
        return request
    }

    public func fetch(_ resource: AnnouncementsResource) async throws(AnnouncementsFetchFailure) -> Data {
        guard let url = resource.url else { throw .noURL }
        let request = Self.request(for: url, userAgent: userAgent)
        let bytes: URLSession.AsyncBytes
        let response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request)
        } catch {
            throw .transport
        }
        guard let http = response as? HTTPURLResponse else {
            bytes.task.cancel()
            throw .notHTTP
        }
        guard http.statusCode == 200 else {
            bytes.task.cancel()
            throw .status(http.statusCode)
        }
        guard http.url?.absoluteString == url.absoluteString else {
            bytes.task.cancel()
            throw .wrongURL
        }
        guard http.expectedContentLength <= Int64(resource.limit) else {
            bytes.task.cancel()
            throw .tooLarge
        }
        var data = Data()
        do {
            for try await byte in bytes {
                guard data.count < resource.limit else {
                    bytes.task.cancel()
                    throw AnnouncementsFetchFailure.tooLarge
                }
                data.append(byte)
            }
        } catch let failure as AnnouncementsFetchFailure {
            throw failure
        } catch {
            throw .transport
        }
        return data
    }
}

/// Refuses every redirect: the response that asked for one is the answer.
private final class RedirectRefuser: NSObject, URLSessionTaskDelegate, Sendable {
    func urlSession(_: URLSession, task _: URLSessionTask, willPerformHTTPRedirection _: HTTPURLResponse,
                    newRequest _: URLRequest) async -> URLRequest?
    {
        nil
    }
}
