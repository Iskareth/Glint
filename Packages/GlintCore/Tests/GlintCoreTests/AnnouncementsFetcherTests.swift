//  AnnouncementsFetcherTests.swift — the one request Glint's own code makes
//  (M7; THREAT-MODEL §7).
//
//  A `URLProtocol` stands in for the network, so nothing leaves the Mac: it
//  answers the two constant endpoints from a table and records each request
//  as the session hands it over. Serialised, because both endpoints are
//  constants every test asks for.

import Foundation
import Testing
@testable import GlintCore

/// How the stub answers a URL.
private struct StubAnswer {
    var status = 200
    var headers: [String: String] = [:]
    var body = Data()
    /// A redirect to this URL instead of an answer.
    var redirect: URL?
    /// The URL the response says it is for, when not the request's.
    var responseURL: URL?
}

private final class StubProtocol: URLProtocol, @unchecked Sendable {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var answers: [String: StubAnswer] = [:]
    nonisolated(unsafe) private static var seen: [URLRequest] = []

    static func answer(_ url: URL?, with answer: StubAnswer) {
        guard let url else { return }
        lock.withLock { answers[url.absoluteString] = answer }
    }

    static func reset() {
        lock.withLock {
            answers = [:]
            seen = []
        }
    }

    static var requests: [URLRequest] { lock.withLock { seen } }

    override class func canInit(with _: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        let request = self.request
        let answer = Self.lock.withLock { () -> StubAnswer? in
            Self.seen.append(request)
            return request.url.flatMap { Self.answers[$0.absoluteString] }
        }
        guard let url = request.url, let answer else {
            client?.urlProtocol(self, didFailWithError: URLError(.cannotFindHost))
            return
        }
        var headers = answer.headers
        if let redirect = answer.redirect { headers["Location"] = redirect.absoluteString }
        guard let response = HTTPURLResponse(url: answer.responseURL ?? url, statusCode: answer.redirect == nil ? answer.status : 302,
                                             httpVersion: "HTTP/1.1", headerFields: headers)
        else { return }
        if let redirect = answer.redirect {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: redirect), redirectResponse: response)
        }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: answer.body)
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

private func fetcher() -> URLSessionAnnouncementsFetcher {
    URLSessionAnnouncementsFetcher(appVersion: "1.0.0", protocolClasses: [StubProtocol.self])
}

private func failure(_ resource: AnnouncementsResource) async -> AnnouncementsFetchFailure? {
    do {
        _ = try await fetcher().fetch(resource)
        return nil
    } catch {
        return error
    }
}

@Suite(.serialized)
struct AnnouncementsFetcherTests {
    init() {
        StubProtocol.reset()
    }

    @Test func itFetchesTheConstantEndpoints() async throws {
        StubProtocol.answer(UpdateEndpoints.announcements, with: StubAnswer(body: Data("doc".utf8)))
        StubProtocol.answer(UpdateEndpoints.announcementsSignature, with: StubAnswer(body: Data("sig".utf8)))
        let glint = fetcher()
        #expect(try await glint.fetch(.document) == Data("doc".utf8))
        #expect(try await glint.fetch(.signature) == Data("sig".utf8))
        #expect(StubProtocol.requests.map { $0.url?.absoluteString } == [
            UpdateEndpoints.announcementsString, UpdateEndpoints.announcementsSignatureString,
        ])
    }

    /// `Glint/<version>` and `Accept-Language: en`, set on the request, and
    /// no cookie, no authorisation, no other header Glint adds.
    @Test func theRequestCarriesTheVersionAndNothingElse() async throws {
        StubProtocol.answer(UpdateEndpoints.announcements, with: StubAnswer(body: Data("doc".utf8)))
        _ = try await fetcher().fetch(.document)
        let request = try #require(StubProtocol.requests.first)
        #expect(request.httpMethod == "GET")
        #expect(request.value(forHTTPHeaderField: "User-Agent") == "Glint/1.0.0")
        #expect(request.value(forHTTPHeaderField: "Accept-Language") == "en")
        #expect(request.value(forHTTPHeaderField: "Cookie") == nil)
        #expect(request.value(forHTTPHeaderField: "Authorization") == nil)
        let headers = request.allHTTPHeaderFields ?? [:]
        let names = Set(headers.keys.map { $0.lowercased() })
        #expect(names.isSubset(of: ["user-agent", "accept-language"]), "the request carries \(headers)")
        #expect(request.httpBody == nil)
        #expect(!request.httpShouldHandleCookies)
    }

    @Test func theUserAgentCarriesOnlyAVersion() {
        #expect(URLSessionAnnouncementsFetcher.userAgent(appVersion: "1.0.0") == "Glint/1.0.0")
        #expect(URLSessionAnnouncementsFetcher.userAgent(appVersion: "1.0 (beta; user@example.com)")
            == "Glint/1.0")
        #expect(URLSessionAnnouncementsFetcher.userAgent(appVersion: "") == "Glint/0")
        #expect(URLSessionAnnouncementsFetcher.userAgent(appVersion: String(repeating: "9", count: 40)).count
            == "Glint/".count + 20)
    }

    /// Nothing kept, nothing sent from before.
    @Test func theSessionKeepsNothing() {
        let configuration = URLSessionAnnouncementsFetcher.configuration(protocolClasses: nil)
        #expect(configuration.urlCache == nil)
        #expect(configuration.httpCookieStorage == nil)
        #expect(configuration.urlCredentialStorage == nil)
        #expect(!configuration.httpShouldSetCookies)
        #expect(configuration.httpCookieAcceptPolicy == .never)
        #expect(configuration.requestCachePolicy == .reloadIgnoringLocalCacheData)
        #expect(configuration.timeoutIntervalForRequest == 15)
        #expect(configuration.timeoutIntervalForResource == 30)
        #expect(!configuration.waitsForConnectivity)
        #expect(configuration.httpAdditionalHeaders == nil)
        // Ephemeral: CFNetwork keeps it in memory only.
        #expect(configuration.identifier == nil)
    }

    @Test func aStatusOtherThanOKFails() async {
        for status in [404, 500, 204, 206] {
            StubProtocol.answer(UpdateEndpoints.announcements, with: StubAnswer(status: status, body: Data("x".utf8)))
            #expect(await failure(.document) == .status(status))
        }
    }

    /// A redirect is not followed: the request never reaches the other host.
    @Test func aRedirectIsRefused() async {
        let elsewhere = URL(string: "https://evil.example/notices.json")
        StubProtocol.answer(UpdateEndpoints.announcements, with: StubAnswer(redirect: elsewhere))
        StubProtocol.answer(elsewhere, with: StubAnswer(body: Data("hostile".utf8)))
        #expect(await failure(.document) == .status(302))
        #expect(!StubProtocol.requests.contains { $0.url == elsewhere }, "the redirect was followed")
    }

    /// A response for another URL than the endpoint asked for is refused,
    /// however it came about.
    @Test func aResponseForAnotherURLFails() async {
        StubProtocol.answer(UpdateEndpoints.announcements,
                            with: StubAnswer(body: Data("x".utf8), responseURL: URL(string: "https://evil.example/n")))
        #expect(await failure(.document) == .wrongURL)
    }

    /// A `Content-Length` over the cap is refused before the body is read —
    /// here a short body, so only the declared length can refuse it.
    @Test func aDeclaredLengthOverTheCapFails() async {
        let cap = AnnouncementsResource.document.limit
        StubProtocol.answer(UpdateEndpoints.announcements,
                            with: StubAnswer(headers: ["Content-Length": "\(cap + 1)"], body: Data("{}".utf8)))
        #expect(await failure(.document) == .tooLarge)
    }

    /// A body that runs past the cap with no length declared is cut off.
    @Test func aBodyOverTheCapFails() async throws {
        let cap = AnnouncementsResource.signature.limit
        StubProtocol.answer(UpdateEndpoints.announcementsSignature,
                            with: StubAnswer(body: Data(repeating: 0x41, count: cap + 1)))
        #expect(await failure(.signature) == .tooLarge)
        StubProtocol.answer(UpdateEndpoints.announcementsSignature,
                            with: StubAnswer(body: Data(repeating: 0x41, count: cap)))
        #expect(try await fetcher().fetch(.signature).count == cap)
    }

    @Test func theCapsAreTheReadersOwn() {
        #expect(AnnouncementsResource.document.limit == AnnouncementFeed.maxDocumentBytes)
        #expect(AnnouncementsResource.signature.limit == AnnouncementSignature.maxSignatureFileBytes)
        #expect(AnnouncementsResource.document.url == UpdateEndpoints.announcements)
        #expect(AnnouncementsResource.signature.url == UpdateEndpoints.announcementsSignature)
    }
}
