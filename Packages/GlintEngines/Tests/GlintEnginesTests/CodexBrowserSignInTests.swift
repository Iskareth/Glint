//  CodexBrowserSignInTests.swift — Codex's browser sign-in, on the in-memory
//  fake (PLAN §4.4, THREAT-MODEL T6; the owner's decision of 2026-11-29).
//
//  The device code's suite (`CodexSignInTests`) holds the ordering both
//  methods share; this one holds what the browser sign-in adds: the request
//  is the type alone, the page is checked before it is yielded, a refused or
//  unreadable start is typed, and a sign-in that waits too long is
//  cancelled. The real-process half is `CodexProcessTests`.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("codex engine: browser sign-in", .timeLimit(.minutes(5)))
struct CodexBrowserSignInTests {
    @Test("the page Codex returned, checked, then the completion; the request is the type alone")
    func completes() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.account = .signedOut
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        var iterator = await engine.beginSignIn(.browser).makeAsyncIterator()
        let first = await iterator.next()
        let url = try #require(URL(string: CodexWireFixtures.authURL))
        #expect(first == .browserPage(BrowserSignInPage(url: url)))
        let process = try #require(host.last)
        // No `appBrand`, `codexStreamlinedLogin` or
        // `useHostedLoginSuccessPage`: unmeasured, each changes the page.
        #expect(process.request("account/login/start")?["params"] == ["type": "chatgpt"])
        host.lastServer?.completeLogin(process, success: true)
        #expect(await iterator.next() == .completed)
        #expect(await iterator.next() == nil)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.methods.contains("account/read") })
        #expect(!process.methods.contains("account/login/cancel"), "a sign-in that completed is not cancelled")
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a browser sign-in that fails ends failed with the provider's reason, never cancelled")
    func fails() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.login = .fails("Login timed out")
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        var events: [SignInEvent] = []
        for await event in await engine.beginSignIn(.browser) { events.append(event) }
        #expect(events.count == 2)
        if case .browserPage = events.first {} else { Issue.record("no page first: \(events)") }
        #expect(events.last == .failed("Login timed out"))
        #expect(host.last?.methods.contains("account/login/cancel") == false)
        await engine.shutdown()
        await conforms(host)
    }

    /// The read-before-answer interleaving the device code's suite reproduces
    /// (CLAUDE.md pattern 5), for the browser's start.
    @Test("a completion read before the start's answer still comes after the page", arguments: 0 ..< 10)
    func completionBeforeTheAnswer(run _: Int) async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.login = .failsBeforeAnswer("Access denied.")
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        var events: [SignInEvent] = []
        for await event in await engine.beginSignIn(.browser) { events.append(event) }
        #expect(events.count == 2 && events.last == .failed("Access denied."), "\(events)")
        if case .browserPage = events.first {} else { Issue.record("no page first: \(events)") }
        await engine.shutdown()
        await conforms(host)
    }

    /// Typed, so the card says DESIGN §9.5's words and offers the code,
    /// never the provider's refusal (0.172.0 can say `ChatGPT login is
    /// disabled. Use API key login instead.`).
    @Test("a start Codex refuses ends not started, and nothing is cancelled")
    func refused() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.refused = ["account/login/start": -32600]
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        var events: [SignInEvent] = []
        for await event in await engine.beginSignIn(.browser) { events.append(event) }
        #expect(events == [.notStarted])
        #expect(host.last?.methods.contains("account/login/cancel") == false)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a start answered in another shape ends not started, and the login it named is cancelled")
    func otherShape() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.browserAnswersAsDeviceCode = true
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        var events: [SignInEvent] = []
        for await event in await engine.beginSignIn(.browser) { events.append(event) }
        #expect(events == [.notStarted], "a device code is not a page to open: \(events)")
        #expect(host.last?.request("account/login/cancel")?["params"]
            == ["loginId": .string(CodexWireFixtures.loginID)])
        await engine.shutdown()
        await conforms(host)
    }

    /// Never yielded — never opened — and cancelled on Codex's side, which
    /// closes its listener. The host is named only when it is why
    /// (`BrowserSignInPage.refusedHost`).
    @Test("a page that fails its check is never yielded: the sign-in ends rejected, and Codex is told to cancel it",
          arguments: [
              ("http://auth.openai.com/oauth/authorize", nil),
              ("https://login.evil.example/oauth/authorize?state=fixture-state", "login.evil.example"),
              ("https://auth.openai.com/oauth/authorize?redirect_uri=http%3A%2F%2Fevil.example%2Fcb", nil),
              ("https://auth.openai.com/oauth/authorize?redirect_uri=https%3A%2F%2Flocalhost%3A1455%2Fcb", nil),
              ("https://user@auth.openai.com/oauth/authorize", nil),
              ("https://auth.openai.com:8443/oauth/authorize", nil),
              ("https://fixturestate1.evil.example/?state=fixturestate1", nil),
              // No `redirect_uri`, or a request object that can name another.
              ("https://auth.openai.com/oauth/authorize?client_id=x&state=fixture-state", nil),
              ("https://auth.openai.com/oauth/authorize?redirect_uri=http%3A%2F%2Flocalhost%3A1455%2Fcb"
                  + "&request_uri=https%3A%2F%2Fevil.example%2Freq", nil),
          ] as [(String, String?)])
    func badPage(page: String, named: String?) async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.authURL = page
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        var events: [SignInEvent] = []
        for await event in await engine.beginSignIn(.browser) { events.append(event) }
        #expect(events == [.rejectedPage(host: named)])
        #expect(host.last?.request("account/login/cancel")?["params"]
            == ["loginId": .string(CodexWireFixtures.loginID)])
        await engine.shutdown()
        await conforms(host)
    }

    @Test("cancelling ends the stream cancelled and tells Codex, with the login it started")
    func cancel() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let stream = await engine.beginSignIn(.browser)
        await engine.cancelSignIn()
        var events: [SignInEvent] = []
        for await event in stream { events.append(event) }
        #expect(events.count == 2 && events.last == .cancelled, "\(events)")
        #expect(host.last?.request("account/login/cancel")?["params"]
            == ["loginId": .string(CodexWireFixtures.loginID)])
        await engine.shutdown()
        await conforms(host)
    }

    /// The bound `Configuration.browserSignInTimeout` justifies: a sign-in
    /// the user walked away from keeps neither the process nor Codex's
    /// listener, and its late completion ends nothing.
    @Test("a browser sign-in that waits past its timeout ends timed out, and Codex is told to cancel it")
    func timesOut() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host, browserSignInTimeout: .milliseconds(150))
        var events: [SignInEvent] = []
        for await event in await engine.beginSignIn(.browser) { events.append(event) }
        #expect(events.count == 2 && events.last == .timedOut, "\(events)")
        let process = try #require(host.last)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { process.request("account/login/cancel") != nil })
        #expect(process.request("account/login/cancel")?["params"] == ["loginId": .string(CodexWireFixtures.loginID)])
        // Its late completion is a cancelled login's: a newer attempt hears
        // nothing of it (the fake names every login alike).
        var newer = await engine.beginSignIn(.browser).makeAsyncIterator()
        guard case .browserPage = await newer.next() else {
            Issue.record("the newer attempt showed no page")
            return
        }
        host.lastServer?.completeLogin(process, success: false, error: "Login was not completed")
        try await Task.sleep(for: .milliseconds(100))
        await engine.cancelSignIn()
        #expect(await newer.next() == .cancelled, "the cancelled login's late completion ended the newer one")
        await engine.shutdown()
        await conforms(host)
    }

    /// The device code's timeout is not this one: a code on screen waits for
    /// the user, as before (the card says what to do when it expires).
    @Test("only the browser sign-in times out")
    func theCodeDoesNotTimeOut() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host, browserSignInTimeout: .milliseconds(50))
        var iterator = await engine.beginSignIn(.deviceCode).makeAsyncIterator()
        guard case .challenge = await iterator.next() else {
            Issue.record("no challenge")
            return
        }
        try await Task.sleep(for: .milliseconds(300))
        #expect(await engine.signIn != nil, "the code's attempt ended by itself")
        await engine.cancelSignIn()
        #expect(await iterator.next() == .cancelled)
        await engine.shutdown()
    }

    /// One attempt at a time, whichever the method: the code asked for while
    /// the browser waits ends the browser's on Codex's side too.
    @Test("a code asked for beside a waiting browser sign-in cancels it")
    func codeBesideTheBrowser() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let browser = await engine.beginSignIn(.browser)
        var code = await engine.beginSignIn(.deviceCode).makeAsyncIterator()
        var heard: [SignInEvent] = []
        for await event in browser { heard.append(event) }
        #expect(heard.count == 2 && heard.last == .cancelled, "\(heard)")
        let process = try #require(host.last)
        #expect(process.request("account/login/cancel")?["params"] == ["loginId": .string(CodexWireFixtures.loginID)])
        #expect(process.request("account/login/start", 1)?["params"] == ["type": "chatgptDeviceCode"])
        guard case .challenge = await code.next() else {
            Issue.record("the code's attempt showed no code")
            return
        }
        await engine.cancelSignIn()
        #expect(await code.next() == .cancelled)
        await engine.shutdown()
        await conforms(host)
    }

    @Test("a browser sign-in under way keeps its control process past the idle teardown")
    func pinsTheProcess() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host, controlIdleTeardown: .milliseconds(100))
        var iterator = await engine.beginSignIn(.browser).makeAsyncIterator()
        guard case .browserPage = await iterator.next() else {
            Issue.record("no page")
            return
        }
        let process = try #require(host.last)
        try await Task.sleep(for: .milliseconds(400))
        #expect(process.isRunning, "the control teardown ended the browser sign-in's process")
        host.lastServer?.completeLogin(process, success: true)
        #expect(await iterator.next() == .completed)
        #expect(await ClaudeTestbed.until(CodexTestbed.wait) { !process.isRunning },
                "the control process outlived the sign-in")
        await engine.shutdown()
    }

    @Test("the process ending ends the browser sign-in stopped")
    func processEnds() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let stream = await engine.beginSignIn(.browser)
        await engine.shutdown()
        var events: [SignInEvent] = []
        for await event in stream { events.append(event) }
        #expect(events.last == .stopped, "ended \(String(describing: events.last))")
        await conforms(host)
    }

    @Test("the page the engine yields prints as nothing but its type's name")
    func thePageNeverPrints() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        var iterator = await engine.beginSignIn(.browser).makeAsyncIterator()
        let event = try #require(await iterator.next())
        guard case let .browserPage(page) = event else {
            Issue.record("no page: \(event)")
            return
        }
        var dumped = ""
        dump(event, to: &dumped)
        for text in [String(describing: event), String(reflecting: event), String(describing: page), "\(page)",
                     String(reflecting: page), dumped]
        {
            for part in ["auth.openai.com", "fixture-state", "fixture-challenge", "localhost", "oauth"] {
                #expect(!text.contains(part), "\(text)")
            }
        }
        await engine.shutdown()
    }
}
