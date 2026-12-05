//  ImageInputTests.swift — a screenshot on the wire, for both engines and the
//  fake (PLAN §3.11, lane E).
//
//  What is pinned: a turn without a screenshot is the line M4 wrote, byte for
//  byte; a turn with one sends it in front of the text, inline as base64 —
//  Claude's image block, Codex's `ImageUserInput` data URL — held to the
//  pinned schema with its objects closed; nothing names a path or a file;
//  Codex's models say whether they read images, absent meaning yes; a model
//  that says no is refused before anything of the turn is written; the echo
//  of a screenshot turn neither trips nor outgrows the inbound line cap.

import CryptoKit
import Foundation
@testable import GlintCore
@testable import GlintEngines
import Testing

/// Every object key and every string value in `value`, however deep.
private func keysAndStrings(_ value: JSONValue) -> (keys: [String], strings: [String]) {
    switch value {
    case let .object(members):
        var keys = Array(members.keys)
        var strings: [String] = []
        for member in members.values {
            let inner = keysAndStrings(member)
            keys += inner.keys
            strings += inner.strings
        }
        return (keys, strings)
    case let .array(elements):
        return elements.map(keysAndStrings).reduce(into: ([], [])) { $0.keys += $1.keys; $0.strings += $1.strings }
    case let .string(text):
        return ([], [text])
    default:
        return ([], [])
    }
}

private let envelope = "Rewrite the text inside <selection>.\n\n<selection>hi / there</selection>"

// MARK: - Claude: the stream-json line

@Suite("a screenshot on Claude's wire")
struct ClaudeImageLineTests {
    /// No screenshot, no change: the line is `userMessage(text)` byte for
    /// byte — the M4 line every fixture, `WireFixtures` and
    /// `fake-claude.sh --protocol` were written against — for the user's text
    /// and for both fixed commands.
    @Test func claudeLineWithoutImagesIsUnchanged() throws {
        let texts = [envelope, ClaudeRecipe.clear, ClaudeRecipe.thinkingOff, "naïve — “quoted” \u{1F600}\n\ttab"]
        for text in texts {
            #expect(StreamJSONOutbound.userMessage(text, images: []) == StreamJSONOutbound.userMessage(text))
        }
        #expect(StreamJSONOutbound.userMessage(ClaudeRecipe.clear, images: [])
            == #"{"message":{"content":"\/clear","role":"user"},"type":"user"}"# + "\n")
    }

    /// The image blocks first, in order, then the text: the Messages API's
    /// own blocks, the bytes inline as base64 — nothing that names a file.
    @Test func claudeImagesComeBeforeText() throws {
        let png = try TestImages.attachment(.png, bytes: 4_096, seed: 1)
        let jpeg = try TestImages.attachment(.jpeg, bytes: 2_048, seed: 2)
        let line = try #require(StreamJSONOutbound.userMessage(envelope, images: [png, jpeg]))
        #expect(line.hasSuffix("\n") && !line.dropLast().contains("\n"), "not one line")

        let value = try #require(JSONValue(parsing: String(line.dropLast())))
        #expect(value["type"] == "user")
        #expect(value["message"]?["role"] == "user")
        let blocks = try #require(value["message"]?["content"]?.arrayValue)
        #expect(blocks == [
            ["type": "image", "source": ["type": "base64", "media_type": "image/png", "data": .string(png.base64)]],
            ["type": "image", "source": ["type": "base64", "media_type": "image/jpeg", "data": .string(jpeg.base64)]],
            ["type": "text", "text": .string(envelope)],
        ])
        let (keys, _) = keysAndStrings(value)
        #expect(!keys.contains("path") && !keys.contains("url") && !keys.contains("file_id"))
        // What the fake reads back is what was sent: the decoded content.
        #expect(FakeClaudeProcess.decode(line) == .userWithImages(text: envelope, images: 2))
    }
}

// MARK: - Codex: turn/start

@Suite("a screenshot in Codex's turn/start")
struct CodexImageInputTests {
    private static func turnStartLine(images: [ImageAttachment]) -> String? {
        JSONRPCOutbound.request(id: .int(7), method: CodexProtocol.Method.turnStart,
                                params: CodexProtocol.turnStart(threadID: "thread-1", text: envelope, images: images,
                                                                effort: "low"))
    }

    /// Against the pinned 0.155.1 schema, objects closed and the method on
    /// the allow-list (`CodexConformance`): with no screenshot, one, and two.
    @Test func codexImageTurnValidatesAgainstPinnedSchema() async throws {
        let png = try TestImages.attachment(.png, bytes: 4_096, seed: 3)
        let jpeg = try TestImages.attachment(.jpeg, bytes: 2_048, seed: 4)
        for images in [[], [png], [png, jpeg]] {
            let line = try #require(Self.turnStartLine(images: images))
            #expect(await CodexConformance.outboundRequest(line) == [], "\(images.count) image(s)")
        }
        let params = CodexProtocol.turnStart(threadID: "thread-1", text: envelope, images: [png], effort: nil)
        #expect(params["input"] == [
            ["type": "image", "url": .string("data:image/png;base64," + png.base64), "detail": "high"],
            ["type": "text", "text": .string(envelope)],
        ])
    }

    /// No input names a path, a file or the schema's on-disk image variant:
    /// a screenshot is a data URL of the attachment's own bytes, and the only
    /// item types are text and image (PLAN §3.11: never on disk).
    @Test func noTurnStartNamesAPathOrLocalImage() throws {
        let onDisk = ["local" + "Image", "local" + "_image", "Local" + "Image"]
        for images in [[], [try TestImages.attachment(.png)], [try TestImages.attachment(.jpeg),
                                                              try TestImages.attachment(.png, seed: 9)]] {
            let params = CodexProtocol.turnStart(threadID: "thread-1", text: envelope, images: images, effort: "low")
            let (keys, strings) = keysAndStrings(params)
            #expect(!keys.contains("path"), "a turn/start names a path")
            #expect(!strings.contains { text in onDisk.contains { text.contains($0) } })
            let input = try #require(params["input"]?.arrayValue)
            #expect(input.compactMap { $0["type"]?.stringValue } == Array(repeating: "image", count: images.count)
                + ["text"])
            for (item, image) in zip(input, images) {
                #expect(item["url"] == .string(image.dataURL))
                #expect(item["url"]?.stringValue?.hasPrefix("data:\(image.mediaType);base64,") == true)
            }
        }
    }
}

// MARK: - Codex: which models read images

@Suite("Codex's inputModalities")
struct CodexModalitiesTests {
    private static func model(_ modalities: JSONValue?) -> JSONValue {
        var model: JSONValue = [
            "id": "gpt-x", "model": "gpt-x", "displayName": "GPT-X", "isDefault": false, "hidden": false,
            "description": "", "defaultReasoningEffort": "low",
            "supportedReasoningEfforts": [["reasoningEffort": "low", "description": ""]],
        ]
        if let modalities { model = model.with("inputModalities", modalities) }
        return model
    }

    /// The schema's default is `["text","image"]`: a model that says
    /// nothing — no member, or `null` — reads images. Only a list without
    /// `image`, or one Glint cannot read, says it does not.
    @Test func missingInputModalitiesAcceptsImages() throws {
        let cases: [(JSONValue?, Bool)] = [
            (nil, true), (.null, true), (["text", "image"], true), (["image"], true),
            (["text"], false), ([], false), (["text", "audio"], false), ("image", false),
        ]
        for (modalities, accepts) in cases {
            let model = try #require(CodexModel(Self.model(modalities)))
            #expect(model.acceptsImages == accepts, "\(String(describing: modalities))")
            #expect(model.info.acceptsImages == accepts)
        }
    }

    /// `listModels()` carries it to the picker: the probe's models all read
    /// images; one listed text-only does not; one that says nothing does.
    @Test func theModelListSaysWhichModelsReadImages() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.modalities = ["gpt-5.6-sol": ["text"], "gpt-5.5": nil]
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let models = await engine.listModels()
        #expect(!models.isEmpty)
        for model in models {
            #expect(model.acceptsImages == (model.id != "gpt-5.6-sol"), "\(model.id)")
        }
        await engine.shutdown()
    }
}

// MARK: - The engines, in memory

@Suite("a screenshot turn on the engines", .timeLimit(.minutes(1)))
struct ImageTurnEngineTests {
    /// A model whose `inputModalities` lack `image`: the screenshot turn ends
    /// `.imagesUnsupported` and no `turn/start` is written — the thread was
    /// started, as for any turn, and carries nothing of the user's. A turn
    /// without the screenshot then runs on the same thread.
    @Test func modelWithoutImageRefusesBeforeWrite() async throws {
        var behaviour = CodexBehaviour.standard
        behaviour.modalities = [CodexWireFixtures.defaultModel: ["text"]]
        let host = FakeCodexHost(behaviour)
        let engine = CodexTestbed.engine(host)
        let request = Request(profile: .readOnly, system: "System A", user: envelope, model: Request.engineDefaultModel,
                              effort: .low, images: [try TestImages.attachment()])
        let refused = await ClaudeTestbed.collect(await engine.start(request))
        #expect(refused.map(\.errorKind) == [.imagesUnsupported])
        let process = try #require(host.last)
        #expect(!process.methods.contains("turn/start"), "a turn/start was written for a refused screenshot")
        #expect(!process.written.contains { $0.contains("hi / there") }, "the user's text reached the server")

        let text = await ClaudeTestbed.collect(await engine.start(CodexTestbed.request()))
        #expect(ClaudeTestbed.text(text) == CodexWireFixtures.answer)
        #expect(process.methods.filter { $0 == "turn/start" }.count == 1)
        await engine.shutdown()
        await conforms(host)
    }

    /// A model the list does not describe — asked for by name, the list
    /// silent on it — takes the screenshot: refusing it would hold back one
    /// Codex might read, while one it cannot read is an error it reports.
    @Test func aModelTheListDoesNotNameTakesTheImage() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let request = Request(profile: .readOnly, system: "System A", user: envelope, model: "gpt-unlisted",
                              effort: .low, images: [try TestImages.attachment()])
        let events = await ClaudeTestbed.collect(await engine.start(request))
        #expect(ClaudeTestbed.text(events) == CodexWireFixtures.answer)
        let input = host.last?.request("turn/start")?["params"]?["input"]?.arrayValue
        #expect(input?.first?["type"] == "image")
        await engine.shutdown()
        await conforms(host)
    }

    /// The server echoes the turn's input — the screenshot's data URL with
    /// it — as a `userMessage` item, started and completed: an item Glint
    /// allows, so the turn streams and ends, and nothing is refused after it.
    @Test func imageEchoDoesNotTrip() async throws {
        let host = FakeCodexHost()
        let engine = CodexTestbed.engine(host)
        let image = try TestImages.attachment(bytes: 64_000)
        let request = Request(profile: .readOnly, system: "System A", user: envelope,
                              model: Request.engineDefaultModel, effort: .low, images: [image])
        let events = await ClaudeTestbed.collect(await engine.start(request))
        #expect(ClaudeTestbed.text(events) == CodexWireFixtures.answer)
        #expect(events.last?.isDone == true)
        // The echo the fake sent did carry the image.
        let sent = host.last?.request("turn/start")?["params"]?["input"]
        let echo = FakeCodexServer.echoingImages(CodexWireFixtures.turn, input: sent)
        #expect(echo[1].contains(image.dataURL) && echo[2].contains(image.dataURL))
        let followUp = await ClaudeTestbed.collect(await engine.followUp(PromptBuilder.followUp(prompt: "more",
                                                                                               images: [image])))
        #expect(followUp.last?.isDone == true, "a refusal was left behind by the echo")
        await engine.shutdown()
        await conforms(host)
    }

    /// Every model Claude offers reads images, and Claude refuses no
    /// screenshot for its model — only ChatGPT does (`CodexEngine`). So an
    /// image refusal's other engine is Claude, whose model reads the image,
    /// and the image row's `Open setup` only ever stands for a Claude that is
    /// not ready, which setup does fix. For a ready engine whose model cannot
    /// read images it would fix nothing — setup has no model control — a gap
    /// accepted while it cannot arise (stage-3 review finding 1). A Claude
    /// model without images makes it arise, and this is where that shows.
    /// Mutation: one alias without images.
    @Test func everyClaudeModelReadsImages() async {
        let host = FakeClaudeHost()
        let engine = ClaudeTestbed.engine(host)
        let models = await engine.listModels()
        #expect(models.map(\.id) == ["sonnet", "opus", "haiku"])
        let withoutImages = models.filter { !$0.acceptsImages }.map(\.id)
        #expect(withoutImages.isEmpty)
        #expect(host.processes.isEmpty, "listing Claude's models spawned a process")
        await engine.shutdown()
    }

    /// Claude sends the screenshot with the first turn and with a follow-up,
    /// each in front of that turn's text; G8 still reads the text.
    @Test func claudeSendsTheImageWithItsTurn() async throws {
        let host = FakeClaudeHost()
        let engine = ClaudeTestbed.engine(host)
        let image = try TestImages.attachment()
        let request = Request(profile: .readOnly, system: "System A", user: envelope, model: "sonnet", effort: .low,
                              images: [image])
        let events = await ClaudeTestbed.collect(await engine.start(request))
        #expect(events.last?.isDone == true)
        let followUp = PromptBuilder.followUp(prompt: "and this?", images: [image])
        let more = await ClaudeTestbed.collect(await engine.followUp(followUp))
        #expect(more.last?.isDone == true)
        let written = try #require(host.last).written
        #expect(Array(written.suffix(2)) == [.userWithImages(text: request.user, images: 1),
                                             .userWithImages(text: followUp.user, images: 1)])
        await engine.shutdown()
    }

    /// Two screenshots in one turn — a Glint bug: the popover holds one
    /// capture — are refused before the turn is queued, on both engines:
    /// `.invariantFailed`, nothing spawned and nothing of it written. One is
    /// the most a turn carries because one is what Codex's echo of the turn
    /// was checked to fit the inbound cap with (ENGINES §4b I7). The refusal
    /// touches nothing: a turn with one runs after it, and so does a
    /// follow-up after a follow-up's refusal.
    @Test func moreThanOneImageIsRefusedBeforeAnythingIsWritten() async throws {
        let image = try TestImages.attachment()
        func request(_ images: [ImageAttachment], model: String) -> Request {
            Request(profile: .readOnly, system: "System A", user: envelope, model: model, effort: .low,
                    images: images)
        }
        let two = PromptBuilder.followUp(prompt: "and these?", images: [image, image])
        let one = PromptBuilder.followUp(prompt: "and this?", images: [image])

        let claudeHost = FakeClaudeHost()
        let claude = ClaudeTestbed.engine(claudeHost)
        let claudeRefused = await ClaudeTestbed.collect(await claude.start(request([image, image], model: "sonnet")))
        #expect(claudeRefused.map(\.errorKind) == [.invariantFailed])
        #expect(claudeHost.launches.isEmpty, "a refused turn spawned the CLI")
        #expect(await ClaudeTestbed.collect(await claude.start(request([image], model: "sonnet"))).last?.isDone == true)
        #expect(await ClaudeTestbed.collect(await claude.followUp(two)).map(\.errorKind) == [.invariantFailed])
        #expect(await ClaudeTestbed.collect(await claude.followUp(one)).last?.isDone == true)
        let sent = try #require(claudeHost.last).written.compactMap {
            if case let .userWithImages(_, images) = $0 { images } else { nil }
        }
        #expect(sent == [1, 1], "a turn with two screenshots reached the CLI")
        await claude.shutdown()

        let codexHost = FakeCodexHost()
        let codex = CodexTestbed.engine(codexHost)
        let codexRefused = await ClaudeTestbed.collect(await codex.start(request([image, image],
                                                                                 model: Request.engineDefaultModel)))
        #expect(codexRefused.map(\.errorKind) == [.invariantFailed])
        #expect(codexHost.launches.isEmpty, "a refused turn spawned the server")
        let codexOne = await ClaudeTestbed.collect(await codex.start(request([image],
                                                                             model: Request.engineDefaultModel)))
        #expect(codexOne.last?.isDone == true)
        #expect(await ClaudeTestbed.collect(await codex.followUp(two)).map(\.errorKind) == [.invariantFailed])
        #expect(await ClaudeTestbed.collect(await codex.followUp(one)).last?.isDone == true)
        let process = try #require(codexHost.last)
        let images = process.values.filter { $0["method"] == "turn/start" }.map {
            $0["params"]?["input"]?.arrayValue?.filter { $0["type"] == "image" }.count
        }
        #expect(images == [1, 1], "a turn with two screenshots reached the server")
        await codex.shutdown()
        await conforms(codexHost)
    }

    /// G8 on a screenshot turn: the text is what the CLI would read as a
    /// command, so a slash there refuses the turn — the image does not make
    /// it a message of blocks the guard skips.
    @Test func g8StillReadsTheTextOfAScreenshotTurn() async throws {
        let host = FakeClaudeHost()
        let engine = ClaudeTestbed.engine(host)
        let request = Request(profile: .readOnly, system: "System A", user: "/clear", model: "sonnet", effort: .low,
                              images: [try TestImages.attachment()])
        let events = await ClaudeTestbed.collect(await engine.start(request))
        #expect(events.map(\.errorKind) == [.invariantFailed])
        #expect(host.launches.isEmpty)
    }
}

// MARK: - The inbound cap

/// The echo of a turn's screenshots at the cap — as many as a turn may
/// carry (`ImageInputGuard.maxImagesPerTurn`, one), each
/// `ImageLimits.maxEncodedBytes` as a data URL — in the `item/completed` line
/// Codex sends for it, with a text part far larger than any envelope Glint
/// builds: under the 8 MiB line cap the connection reads with
/// (`JSONRPCDecoder.defaultMaxLineBytes`), so the turn's own echo is never
/// dropped as an oversized line, which would end the turn as drift. Two
/// would not fit (about 9.33 MB): raising the most a turn carries makes this
/// fail first.
@Test func base64AtCapPlusEnvelopeFitsInboundCap() throws {
    let image = try TestImages.atTheCap()
    // 100,000 characters of three UTF-8 bytes each, a quote among them: more
    // than the selection's 20,000 (M5's 4,000 of surroundings, retired in M10a, too) and the replay's
    // 30,000 together, in the costliest bytes.
    let text = String(repeating: "€", count: 99_999) + "\""
    let images = Array(repeating: image, count: ImageInputGuard.maxImagesPerTurn).map { image -> JSONValue in
        ["type": "image", "url": .string(image.dataURL), "detail": "high"]
    }
    let input = JSONValue.array(images + [["type": "text", "text": .string(text)]])
    let filled = CodexWireFixtures.turn.map {
        CodexWireFixtures.filled($0, ["THREAD_ID": "019a0000-0000-7000-8000-000000000000",
                                      "TURN_ID": "019a0000-0000-7000-8000-000000000001"])
    }
    let echoes = FakeCodexServer.echoingImages(filled, input: input).filter { $0.contains(image.dataURL) }
    #expect(echoes.count == 2, "the echo did not carry the image")
    for echo in echoes {
        let bytes = echo.utf8.count + 1
        #expect(bytes < JSONRPCDecoder.defaultMaxLineBytes,
                "\(bytes) bytes against a cap of \(JSONRPCDecoder.defaultMaxLineBytes)")
        var decoder = JSONRPCDecoder()
        let messages = decoder.feed(echo + "\n")
        guard case let .notification(notification)? = messages.first else {
            Issue.record("the echo was not read as a notification: \(messages.count) message(s)")
            continue
        }
        #expect(notification.params?["item"]?["type"] == "userMessage")
    }
}

// MARK: - The fake

@Suite("FakeEngine and a screenshot", .timeLimit(.minutes(1)))
struct FakeEngineImageTests {
    /// It plays a screenshot turn as any other, and keeps what it carried as
    /// counts: how many images, and their encoded bytes. A turn with two is
    /// refused as the engines refuse it, and neither plays nor counts.
    @Test func theFakeRecordsImagesAndPlaysTheTurn() async throws {
        let engine = FakeEngine(script: .always(.stream(.rewrite)), sleeper: { _ in })
        let image = try TestImages.attachment(bytes: 1_234)
        let first = Request(profile: .readOnly, system: "S", user: envelope, model: "sonnet", effort: .low,
                            images: [image])
        let events = await ClaudeTestbed.collect(await engine.start(first))
        #expect(events.last?.isDone == true)
        let two = PromptBuilder.followUp(prompt: "more", images: [image, image])
        let refused = await ClaudeTestbed.collect(await engine.followUp(two))
        #expect(refused.map(\.errorKind) == [.invariantFailed])
        let followUp = PromptBuilder.followUp(prompt: "more", images: [try TestImages.attachment(bytes: 2_468)])
        _ = await ClaudeTestbed.collect(await engine.followUp(followUp))
        _ = await ClaudeTestbed.collect(await engine.start(EngineSelfTest.request(model: "sonnet")))
        #expect(await engine.receivedImages == [FakeImageRecord(count: 1, bytes: 1_234),
                                                FakeImageRecord(count: 1, bytes: 2_468),
                                                FakeImageRecord(count: 0, bytes: 0)])
        #expect(await engine.turnsStarted == 3)
    }

    /// Scripted to stand in for a model that cannot read images, it refuses
    /// a screenshot turn as a real engine does — one `.imagesUnsupported`,
    /// nothing played or recorded — and still plays a turn without one.
    @Test func theFakeCanBeScriptedToRefuseImages() async throws {
        let engine = FakeEngine(script: .always(.stream(.rewrite)), refusesImages: true, sleeper: { _ in })
        let request = Request(profile: .readOnly, system: "S", user: envelope, model: "sonnet", effort: .low,
                              images: [try TestImages.attachment()])
        let refused = await ClaudeTestbed.collect(await engine.start(request))
        #expect(refused.map(\.errorKind) == [.imagesUnsupported])
        #expect(await engine.turnsStarted == 0)
        #expect(await engine.receivedImages.isEmpty)

        let plain = await ClaudeTestbed.collect(await engine.start(EngineSelfTest.request(model: "sonnet")))
        #expect(plain.last?.isDone == true)
        await engine.setRefusesImages(false)
        let taken = await ClaudeTestbed.collect(await engine.start(request))
        #expect(taken.last?.isDone == true)
    }
}

/// SHA-256 of `text`'s UTF-8, as the fakes note an image (`--received`).
func fakeDigest(_ text: String) -> String {
    let hash = SHA256.hash(data: Data(text.utf8)).map { String(format: "%02x", $0) }.joined()
    return "sha256:\(hash):\(text.utf8.count)"
}
