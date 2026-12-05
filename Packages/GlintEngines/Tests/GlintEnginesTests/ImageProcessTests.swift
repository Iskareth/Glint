//  ImageProcessTests.swift — long lines and screenshot turns through the real
//  pipes: `ClaudeCodeEngine` against `Tools/fake-claude.sh --protocol`,
//  `CodexEngine` against `Tools/fake-codex.sh --protocol`, both on the real
//  `FoundationProcessHost` and its stdin writer.
//
//  They prove the plumbing — a line of megabytes handed over off the actor,
//  read whole by a real child, and Codex's echo of it read back whole under
//  the inbound cap — not what either CLI does with an image: that is the
//  owner's live check (ENGINES §4b I2, I4). The fakes note an image as a
//  digest, so no image reaches the disk (`--received`); the images here are
//  synthetic bytes behind a real signature (`TestImages`).
//
//  Serialized, as the other real-process suites are: each test starts
//  Python.

import Foundation
@testable import GlintCore
@testable import GlintEngines
import Testing

/// An envelope of about 60,000 characters — longer than the selection's cap
/// and the replay budget together — with every escape JSON has in it.
private func longMessage() -> String {
    let filler = String(repeating: "Lorem ipsum \"quoted\" \\ back/slash — naïve 😀\n\t", count: 1_400)
    return "Rewrite the text inside <selection>.\n\n<selection>" + filler + "</selection>"
}

@Suite("long lines through the fakes", .serialized, .timeLimit(.minutes(3)))
struct LongLineTests {
    @Test func aLongMessageReachesFakeClaudeWhole() async throws {
        let message = longMessage()
        #expect(message.count > 60_000)
        let rig = try ClaudeProcessTestbed.rig(["answer"])
        let request = ClaudeTestbed.request(user: message)
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(request)))
        #expect(events.last?.isDone == true)
        let pid = try #require(rig.host.processes.first).processIdentifier
        let received = rig.cli.userTexts(by: pid).last
        #expect(received == message, "\(received?.count ?? 0) characters arrived of \(message.count)")
        await rig.engine.shutdown()
    }

    @Test func aLongMessageReachesFakeCodexWhole() async throws {
        let message = longMessage()
        let rig = try CodexProcessTestbed.rig(["normal"])
        let events = try #require(await CodexProcessTestbed.collect(
            await rig.engine.start(CodexTestbed.request(user: message))
        ))
        #expect(events.last?.isDone == true)
        let pid = try #require(rig.host.processes.first).processIdentifier
        let turn = rig.cli.lines(by: pid).last(where: { $0["method"]?.stringValue == "turn/start" })
        let received = turn?["params"]?["input"]?.arrayValue?.last?["text"]?.stringValue
        #expect(received == message, "\(received?.count ?? 0) characters arrived of \(message.count)")
        await rig.engine.shutdown()
    }
}

@Suite("screenshot turns through the fakes", .serialized, .timeLimit(.minutes(3)))
struct RealImageTurnTests {
    /// A screenshot at the cap — 3.5 MB, about 4.7 MB of base64 — on a line
    /// fake-claude reads whole and answers by its shape; its digest is the
    /// image's, so every byte arrived.
    @Test func anImageTurnThroughFakeClaude() async throws {
        let image = try TestImages.atTheCap()
        let rig = try ClaudeProcessTestbed.rig(["answer"])
        let request = Request(profile: .readOnly, system: PromptBuilder.systemPrompt(),
                              user: "Rewrite the text inside <selection>.\n\n<selection>hi</selection>",
                              model: Request.engineDefaultModel, effort: .low, images: [image])
        let events = try #require(await ClaudeProcessTestbed.collect(await rig.engine.start(request)),
                                  "the screenshot turn did not end")
        #expect(ClaudeTestbed.text(events) == WireFixtures.rewriteAnswer)
        #expect(events.last?.isDone == true)

        let pid = try #require(rig.host.processes.first).processIdentifier
        #expect(rig.cli.received(by: pid).last == .userWithImages(text: request.user, images: 1))
        let line = try #require(rig.cli.rawLines(by: pid).last.flatMap { JSONValue(parsing: $0) })
        let source = line["message"]?["content"]?.arrayValue?.first?["source"]
        #expect(source?["media_type"] == "image/png")
        #expect(source?["data"]?.stringValue == fakeDigest(image.base64), "the image did not arrive whole")
        await rig.engine.shutdown()
    }

    /// The same screenshot to fake-codex: it checks the data URL, starts the
    /// turn, and echoes it — a `userMessage` line of about 4.7 MB, started
    /// and completed — which the connection reads whole, under its 8 MiB
    /// cap, and lets pass: the turn streams and ends.
    @Test func anImageTurnThroughFakeCodex() async throws {
        let image = try TestImages.atTheCap(.jpeg)
        let rig = try CodexProcessTestbed.rig(["normal"])
        let request = Request(profile: .readOnly, system: "System A",
                              user: "Rewrite the text inside <selection>.\n\n<selection>hi</selection>",
                              model: Request.engineDefaultModel, effort: .low, images: [image])
        let events = try #require(await CodexProcessTestbed.collect(await rig.engine.start(request)),
                                  "the screenshot turn did not end")
        #expect(ClaudeTestbed.text(events) == CodexWireFixtures.answer)
        #expect(events.last?.isDone == true)

        let pid = try #require(rig.host.processes.first).processIdentifier
        let turn = rig.cli.lines(by: pid).last(where: { $0["method"]?.stringValue == "turn/start" })
        let input = try #require(turn?["params"]?["input"]?.arrayValue)
        #expect(input.count == 2)
        #expect(input.first?["type"] == "image")
        #expect(input.first?["detail"] == "high")
        #expect(input.first?["url"]?.stringValue == fakeDigest(image.dataURL), "the image did not arrive whole")
        #expect(input.last?["text"]?.stringValue == request.user)
        // A follow-up on the same thread: nothing the echo did left a refusal.
        let more = try #require(await CodexProcessTestbed.collect(
            await rig.engine.followUp(PromptBuilder.followUp(prompt: "and now?"))
        ))
        #expect(more.last?.isDone == true)
        await rig.engine.shutdown()
    }
}
