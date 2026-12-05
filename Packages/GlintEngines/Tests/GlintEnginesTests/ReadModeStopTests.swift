//  ReadModeStopTests.swift — which of Read mode's stops say "Claude Code
//  changed" and which keep a safety refusal's words (the owner, 2026-11-17;
//  PLAN §4.11 "Claude Code watch").
//
//  The table, then the engine running it on the shapes that matter: an `init`
//  that cannot be read (2.1.323's case, ENGINES §4f) is `.cliChanged`; an
//  `init` reporting a tool, a server or a plugin that is not a built-in stays
//  `.invariantFailed`. Either way nothing of the user's is written.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

@Suite("Read mode's stops: Claude Code changed, or a safety refusal")
struct ReadModeStopTests {
    /// Every case, and which it is. Mutation: make `isCLIChange` true for
    /// `.initFailed` — a tool in `init` would then read as an update to wait
    /// for — and this goes red.
    @Test func everyStopIsOneOfTheTwo() {
        let changed: [ReadModeStop] = [
            .unreadableInit, .clearNotAnsweredLocally, .noInit,
            .lineDrift(.invalidJSON(bytes: 3)), .lineDrift(.undecodableResult(reason: "x")),
            .lineDrift(.unknownControlSubtype(direction: .response, subtype: nil)),
            .unknownBlock("fancy_block"), .startupFlagRefused(["--safe-mode"]),
        ]
        let refusals: [ReadModeStop] = [
            .initFailed("tools reported 1 entries, profile declares 0"), .permissionRequest,
            .unansweredRequest, .lineDrift(.unknownControlSubtype(direction: .request, subtype: "hook_callback")),
            .hookLine, .unremovable("tools reported 1 entries, profile declares 0"),
        ]
        // Since lane A a tool's result is a tool in a plain answer: its own
        // words, whatever the version (CR-16).
        let tools: [ReadModeStop] = [.toolResult, .toolInAnswer("a tool_use block"), .paused("paused")]
        for stop in tools {
            #expect(stop.isToolInAnswer, "\(stop)")
            #expect(!stop.isCLIChange, "\(stop)")
            #expect(stop.engineError.kind == .toolInAnswer, "\(stop)")
            #expect(stop.engineError(versionChanged: true, older: true).kind == .toolInAnswer, "\(stop)")
            #expect(stop.engineError.message.hasPrefix("Claude engine needs attention: "), "\(stop)")
        }
        for stop in changed {
            #expect(stop.isCLIChange, "\(stop)")
            #expect(stop.engineError.kind == .cliChanged, "\(stop)")
            #expect(stop.engineError.message.hasPrefix("Claude Code changed: "), "\(stop)")
        }
        for stop in refusals {
            #expect(!stop.isCLIChange, "\(stop)")
            #expect(stop.engineError.kind == .invariantFailed, "\(stop)")
            #expect(stop.engineError.message.hasPrefix("Claude engine needs attention: "), "\(stop)")
        }
        // Every stop is a refusal, whatever its words — on an older Claude
        // Code too, where a change or a safety refusal reads "How to update"
        // (`.protocolDrift`), a kind whose text a turn that merely failed
        // keeps (the fix round's WORDS-OLDER). Mutation: drop `isRefusal`
        // from `engineError` — every row red.
        for stop in changed + refusals + tools {
            for (versionChanged, older) in [(false, false), (true, false), (false, true), (true, true)] {
                let error = stop.engineError(versionChanged: versionChanged, older: older)
                #expect(error.isRefusal, "\(stop) versionChanged \(versionChanged) older \(older)")
            }
            #expect(stop.engineError(versionChanged: true, older: true).kind
                == (stop.isToolInAnswer ? .toolInAnswer : .protocolDrift), "\(stop)")
        }
    }

    /// The 2.1.323 shape: an `init` the decoder cannot read stops the engine
    /// before the user's text, as "Claude Code changed" — and every later turn
    /// is refused the same way until a respawn's `init` passes. Mutation:
    /// map `.undecodableInit` back to `.initFailed` in `handleDrift` and this
    /// goes red.
    @Test(.timeLimit(.minutes(1))) func anInitThatCannotBeReadIsClaudeCodeChanged() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.clearAnswer = [WireFixtures.clearResponse[0], Self.initWithoutTools, WireFixtures.clearResponse[1]]
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(events.count == 1 && events.first?.errorKind == .cliChanged, "\(events)")
        let again = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(again.last?.errorKind == .cliChanged, "\(again)")
        for process in host.processes {
            #expect(process.userTexts == [ClaudeRecipe.clear], "something of the user's reached a CLI Glint cannot read")
        }
        await engine.shutdown()
    }

    /// A safety refusal keeps its words: an MCP server in `init` is not
    /// "Claude Code changed", whatever version sent it.
    @Test(.timeLimit(.minutes(1))) func aServerInInitStaysASafetyRefusal() async {
        var behaviour = ClaudeBehaviour.standard
        behaviour.initLine = WireFixtures.rewriteTurn[0].replacingOccurrences(
            of: #""mcp_servers":[]"#, with: #""mcp_servers":[{"name":"x","status":"connected"}]"#
        )
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(events.count == 1 && events.first?.errorKind == .invariantFailed, "\(events)")
        await engine.shutdown()
    }

    /// A tool or a server in an `init` wins over whatever else failed to
    /// decode: the refusal stays the safety one, never "Claude Code changed"
    /// (the review of 2026-11-17). Only shape drift with nothing in `tools`
    /// and `mcp_servers` is a change. Mutation: compute `listsToolOrServer`
    /// as false — every "lists" row goes red.
    @Test func aToolOrServerWinsOverLaterDrift() {
        func drift(_ fields: [String: Any]) -> ProtocolDrift? {
            var object: [String: Any] = ["type": "system", "subtype": "init"]
            object.merge(fields) { $1 }
            guard let data = try? JSONSerialization.data(withJSONObject: object),
                  let line = String(data: data, encoding: .utf8)
            else { return nil }
            var parser = StreamJSONParser()
            guard case let .drift(drift)? = parser.feed(line + "\n").first else { return nil }
            return drift
        }
        let lists: [(String, [String: Any])] = [
            ("a tool, plugins gone", ["tools": ["Bash"], "mcp_servers": []]),
            ("tools as an object", ["tools": ["Bash": true], "mcp_servers": [], "plugins": []]),
            ("a server, plugins as a string", ["tools": [], "mcp_servers": [["name": "x"]], "plugins": "x"]),
        ]
        for (label, fields) in lists {
            let found = drift(fields)
            #expect(found.map { if case .undecodableInit(_, true) = $0 { true } else { false } } == true, "\(label)")
            #expect(found?.engineError.kind == .invariantFailed, "\(label)")
        }
        // CR-3 (lane A): an entry of another shape inside a list is decoded
        // and counted — never dropped, never "Claude Code changed" — so G1
        // refuses it as the tool, server or plugin it is.
        let reshaped: [(String, [String: Any])] = [
            ("tools of objects", ["tools": [["name": "Bash"]], "mcp_servers": [], "plugins": []]),
            ("a tool that is a number", ["tools": [7], "mcp_servers": [], "plugins": []]),
            ("a server without a name", ["tools": [], "mcp_servers": [["status": "connected"]], "plugins": []]),
            ("a server, a plugin of another shape", ["tools": [], "mcp_servers": [["name": "x"]], "plugins": [1]]),
            ("plugins of another shape", ["tools": [], "mcp_servers": [], "plugins": [1]]),
        ]
        for (label, fields) in reshaped {
            var object: [String: Any] = ["type": "system", "subtype": "init"]
            object.merge(fields) { $1 }
            let data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
            var parser = StreamJSONParser()
            guard case let .initialized(event)? = parser.feed(String(decoding: data, as: UTF8.self) + "\n").first else {
                Issue.record("\(label) did not decode")
                continue
            }
            #expect(event.invariantFailure(for: .readOnly) != nil, "\(label) passed G1")
        }
        let shapeOnly: [(String, [String: Any])] = [
            ("plugins gone", ["tools": [], "mcp_servers": []]),
            ("tools gone", ["mcp_servers": [], "plugins": []]),
            ("servers null", ["tools": [], "mcp_servers": NSNull(), "plugins": []]),
            ("plugins an object", ["tools": [], "mcp_servers": [], "plugins": ["x": 1]]),
        ]
        for (label, fields) in shapeOnly {
            let found = drift(fields)
            #expect(found.map { if case .undecodableInit(_, false) = $0 { true } else { false } } == true, "\(label)")
            #expect(found?.engineError.kind == .cliChanged, "\(label)")
        }
        #expect(ReadModeStop.unreadableInitListingToolOrServer.engineError.kind == .invariantFailed)
        #expect(ReadModeStop.lineDrift(.undecodableInit(reason: "x", listsToolOrServer: true)).engineError.message
            .hasPrefix("Claude engine needs attention: "))
    }

    /// The engine on it: a tool in an `init` whose `plugins` cannot be read is
    /// a safety refusal before anything of the user's is written. Mutation:
    /// map `listsToolOrServer` to `.unreadableInit` in `handleDrift` — red.
    @Test(.timeLimit(.minutes(1))) func anUnreadableInitWithAToolIsASafetyRefusal() async {
        var behaviour = ClaudeBehaviour.standard
        let withTool = WireFixtures.rewriteTurn[0].replacingOccurrences(of: #""tools":[]"#, with: #""tools":["Bash"]"#)
            .replacingOccurrences(of: #""plugins":[]"#, with: #""plugins":[7]"#)
        behaviour.clearAnswer = [WireFixtures.clearResponse[0], withTool, WireFixtures.clearResponse[1]]
        let host = FakeClaudeHost(behaviour)
        let engine = ClaudeTestbed.engine(host)
        let events = await ClaudeTestbed.collect(await engine.start(ClaudeTestbed.request()))
        #expect(events.count == 1 && events.first?.errorKind == .invariantFailed, "\(events)")
        #expect(host.processes.allSatisfy { $0.userTexts == [ClaudeRecipe.clear] })
        await engine.shutdown()
    }

    @Test func theToolFixtureReallyHasAToolAndABadPlugin() {
        let withTool = WireFixtures.rewriteTurn[0].replacingOccurrences(of: #""tools":[]"#, with: #""tools":["Bash"]"#)
            .replacingOccurrences(of: #""plugins":[]"#, with: #""plugins":[7]"#)
        #expect(withTool.contains(#""tools":["Bash"]"#) && withTool.contains(#""plugins":[7]"#))
    }

    /// `rewriteTurn[0]`, the measured `init`, with its required `tools` key
    /// gone: a shape the decoder refuses (ENGINES §3.4).
    static let initWithoutTools = WireFixtures.rewriteTurn[0].replacingOccurrences(of: #""tools":[],"#, with: "")

    @Test func theFixtureReallyLacksTools() {
        #expect(!Self.initWithoutTools.contains(#""tools""#))
        #expect(Self.initWithoutTools != WireFixtures.rewriteTurn[0])
    }
}

@Suite("Act mode's refusals: which say Claude Code changed")
struct ActRefusalCLIChangeTests {
    /// Only a capability gone (`cliChanged`) and the start-up shapes
    /// (`cliShape`) say "Claude Code changed"; the rest of `protocolDrift`, a
    /// stall, a call that differed, a Glint-side bug and every other stop
    /// keep their own words (`ActWiring.stop` [App] runs it). Mutation: put
    /// `.protocolDrift` back in `isCLIChange` and this goes red.
    @Test func onlyACapabilityGoneAndTheStartUpShapesAreClaudeCodeChanged() {
        #expect(ActRefusal.cliChanged.isCLIChange)
        #expect(ActRefusal.cliShape("/clear was not answered by the CLI itself").isCLIChange)
        let others: [ActRefusal] = [
            .busy, .couldNotStart("x"), .connectorNotReady(server: "s"), .reconnect(server: "s", status: "failed"),
            .connectorStatus(server: "s", status: nil), .notAnAccountConnector(server: "s"), .collision(server: "s"),
            .toolMissing(tool: "t"), .unexpectedSetup("plugins"), .invariant("cwd"),
            .protocolDrift("a request with no id"), .stalled, .wrongCall("w"), .deviation, .parallelCalls,
            .unexpectedRequest("hook_callback"), .modeChanged, .noCall, .cancelled, .withdrawn, .processDied,
            .inputRejected("x"),
        ]
        for refusal in others {
            #expect(!refusal.isCLIChange, "\(refusal.label)")
        }
        // The log's word is the case's name alone.
        #expect(ActRefusal.cliShape("an init that could not be read").label == "cliShape")
        #expect(ActRefusal.stalled.label == "stalled")
    }

    /// EVERY construction site of the refusals that once all read
    /// `protocolDrift`, in the act code and its fake, by case and words: the
    /// start-up shapes are `cliShape` ("Claude Code changed"); a request with
    /// no id, a turn that ended while a call waited, a result while idle and
    /// a call's input Glint cannot read stay `protocolDrift` with their old
    /// words; a Glint-side bug is `invariant`; a second request for one call
    /// is `parallelCalls`; a turn gone silent is `stalled`. A new site, or
    /// one moved between groups, turns this red until it is placed here.
    /// Mutation: change any one site's case — red.
    @Test func everyFormerProtocolDriftSiteIsInItsGroup() throws {
        var found: [String] = []
        let sources = try Self.actSources()
        for (file, text) in sources {
            for match in text.matches(of: /\.(protocolDrift|cliShape|invariant)\("([^"]*)"\)/) {
                found.append("\(match.output.1) \(file): \(match.output.2)")
            }
        }
        let expected = [
            // Claude Code changed: the shapes act mode reads at start-up.
            "cliShape ClaudeActSession+Conversation.swift: an init that could not be read",
            "cliShape ClaudeActSession.swift: /clear was refused by the CLI",
            "cliShape ClaudeActSession.swift: /clear went unanswered",
            // …and, since lane A part 2 (2026-11-27), a `can_use_tool` or an
            // inbound request Glint cannot read (CA-10), a status word it
            // does not know (CA-6), a built-in it cannot turn off (CA-9), and
            // a setup refusal on a version no act completed on (R8).
            "cliShape ActRules.swift: a can_use_tool whose server carries no name or source",
            "cliShape ActRules.swift: a can_use_tool with no input",
            "cliShape ActRules.swift: a can_use_tool with no request id",
            "cliShape ActRules.swift: a can_use_tool with no tool name",
            "cliShape ActRules.swift: a can_use_tool with no tool use id",
            "cliShape ActRules.swift: an inbound request of a kind Glint has never seen",
            "cliShape ActStopWords.swift: \\(changedPrefix)\\(refusal.label)",
            "cliShape ClaudeActSession.swift: a built-in tool Glint cannot turn off",
            "cliShape ClaudeActSession.swift: a connector status Glint does not know",
            "cliShape ClaudeActSession.swift: an init that could not be read",
            "cliShape ClaudeActSession.swift: an init that could not be read",
            "cliShape ClaudeActSession.swift: an init that could not be read",
            "cliShape ClaudeActSession.swift: no init",
            "cliShape ClaudeActSession.swift: the /clear brought no init",
            "cliShape ClaudeActSession.swift: the /clear brought no init",
            // Glint-side bugs, as read mode's are, and the invariant's own.
            "invariant ActInvariant.swift: memory_paths is not empty",
            "invariant ActInvariant.swift: the model is not the one asked for",
            "invariant ActInvariant.swift: the working folder is not the act's own",
            "invariant ClaudeActSession+Conversation.swift: a follow-up Glint will not send",
            "invariant ClaudeActSession+Conversation.swift: the act message could not be built",
            "invariant ClaudeActSession.swift: the act message could not be built",
            "invariant FakeActSession.swift: a follow-up Glint will not send",
            "invariant FakeActSession.swift: the act message could not be built",
            // The simulated ChatGPT act (lane C): Glint-side, never a CLI change.
            "invariant FakeActSession+ChatGPT.swift: a follow-up Glint will not send",
            "invariant FakeActSession+ChatGPT.swift: acting with ChatGPT has no bound acts",
            "invariant FakeActSession+ChatGPT.swift: the act message could not be built",
            // Protocol drift that is not Claude Code changing: the old words.
            // A request with no id moved to `cliShape` (CA-10).
            "protocolDrift ActRules+Conversation.swift: the turn ended while a call waited",
            "protocolDrift ActRules.swift: a field name Glint will not use",
            "protocolDrift ActRules.swift: no input object",
            "protocolDrift ClaudeActSession+Conversation.swift: a result while idle",
            "protocolDrift ClaudeActSession.swift: the turn ended while its call waited",
        ]
        #expect(found.sorted() == expected.sorted(), "\(found.sorted())")
        let conversation = try #require(sources.first { $0.file == "ClaudeActSession+Conversation.swift" })
        #expect(conversation.text.contains(#"await finish(failed(.parallelCalls, "a second request for one call"))"#))
        #expect(conversation.text.contains(#"await finish(failed(.stalled, "silent"))"#))
    }

    /// Each group says what it should: a start-up shape is "Claude Code
    /// changed", the rest of protocol drift is not.
    @Test func eachGroupMapsAsIntended() {
        for words in ["/clear was not answered by the CLI itself", "/clear went unanswered",
                      "an init that could not be read", "the /clear brought no init", "no init"]
        {
            #expect(ActRefusal.cliShape(words).isCLIChange, "\(words)")
        }
        for words in ["a request with no id", "the turn ended while a call waited", "the turn ended while its call waited",
                      "a result while idle", "no input object", "a field name Glint will not use"]
        {
            #expect(!ActRefusal.protocolDrift(words).isCLIChange, "\(words)")
        }
        #expect(!ActRefusal.invariant("the act message could not be built").isCLIChange)
        #expect(!ActRefusal.invariant("a follow-up Glint will not send").isCLIChange)
        #expect(!ActRefusal.parallelCalls.isCLIChange)
        #expect(!ActRefusal.stalled.isCLIChange)
    }

    /// The act code and its fake: every `.swift` file under Act/, Claude/
    /// and Fake/, by name.
    static func actSources() throws -> [(file: String, text: String)] {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 3 { root.deleteLastPathComponent() }
        let sources = root.appending(path: "Sources").appending(path: "GlintEngines")
        var files: [(file: String, text: String)] = []
        for folder in ["Act", "Claude", "Fake"] {
            let url = sources.appending(path: folder)
            for name in try FileManager.default.contentsOfDirectory(atPath: url.path).sorted()
                where name.hasSuffix(".swift")
            {
                files.append((name, try String(contentsOf: url.appending(path: name), encoding: .utf8)))
            }
        }
        #expect(files.count > 10, "only \(files.count) act sources read")
        return files
    }
}
