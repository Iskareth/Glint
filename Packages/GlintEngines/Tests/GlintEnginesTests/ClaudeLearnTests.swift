//  ClaudeLearnTests.swift — the rules read mode runs on a Claude Code it has
//  not seen, as values (lane A, 2026-11-27; the resilience design's CR-1 to
//  CR-17, §5.1, §5.4 and §5.7).
//
//  Every assertion here is a rule the engine runs (CLAUDE.md pattern 2), and
//  each safety one names the mutant that turns it red (pattern 3).
//  `ClaudeResilienceTests` runs the same rules on the engine.

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("Claude read mode's resilience rules, as values")
struct ClaudeLearnTests {
    static func initEvent(tools: [String] = [], servers: [String] = [], plugins: [InitPlugin] = [],
                          version: String? = "2.1.400") -> InitEvent
    {
        InitEvent(sessionID: nil, model: nil, cliVersion: version, apiKeySource: "none", tools: tools,
                  mcpServers: servers, plugins: plugins, capabilities: [])
    }

    // MARK: - Names (CR-1)

    /// A leftover tool's name: a letter, then letters and digits, at most 64.
    /// Mutation: allow `_` in the name — `mcp__x__y` passes and this goes red;
    /// drop the `mcp__` check and widen the characters — the same.
    @Test func aToolNameIsABuiltInsAndNothingElse() {
        for name in ["EndConversation", "WebSearch", "Bash", "Tool2", String(repeating: "a", count: 64)] {
            #expect(ClaudeLearn.isBuiltInToolName(name), "\(name)")
        }
        for name in ["", "mcp__x__y", "mcp__*", "*", "Bash(git:*)", "-p", "--dangerously-skip-permissions",
                     "2Tool", "End Conversation", "Web-Search", "web_search", "Tool\n", "Ēnd",
                     String(repeating: "a", count: 65)]
        {
            #expect(!ClaudeLearn.isBuiltInToolName(name), "\(name)")
        }
    }

    // MARK: - One report (§5.1)

    /// A passing `init` learns nothing.
    @Test func aPassingInitPasses() {
        #expect(ClaudeLearn.judge(Self.initEvent(), profile: .readOnly, switchedOffTools: [], switchedOffPlugins: [],
                                  unremovable: [], mayLearn: true) == .passes)
    }

    /// Everything learnable in one report is learned in one respawn: tools
    /// and built-in plugins together, even beside a server or a plugin that
    /// is not a built-in (§5.1 a). Mutation: return `.refuse` whenever
    /// something unlearnable is listed (the old "only built-ins fail" rule) —
    /// the second row goes red.
    @Test func oneReportLearnsEverythingLearnableInOneRespawn() {
        let both = Self.initEvent(tools: ["EndConversation"], plugins: [.builtIn("cc-plugin-new@builtin")])
        #expect(ClaudeLearn.judge(both, profile: .readOnly, switchedOffTools: [], switchedOffPlugins: [],
                                  unremovable: [], mayLearn: true)
            == .learn(tools: ["EndConversation"], plugins: ["cc-plugin-new@builtin"]))
        let beside = Self.initEvent(tools: ["mcp__plugin_cc-plugin-new_helper__run"],
                                    servers: ["plugin:cc-plugin-new:helper"],
                                    plugins: [.builtIn("cc-plugin-new@builtin"), .named])
        #expect(ClaudeLearn.judge(beside, profile: .readOnly, switchedOffTools: [], switchedOffPlugins: [],
                                  unremovable: [], mayLearn: true)
            == .learn(tools: [], plugins: ["cc-plugin-new@builtin"]))
    }

    /// Nothing learnable: refused at once. A server, a server's tool, a
    /// plugin that is not a built-in, a tool whose name fails the check.
    @Test func nothingLearnableIsRefusedAtOnce() {
        for event in [Self.initEvent(servers: ["x"]), Self.initEvent(tools: ["mcp__x__y"]),
                      Self.initEvent(plugins: [.named]), Self.initEvent(tools: ["Bash(git:*)"])]
        {
            #expect(ClaudeLearn.judge(event, profile: .readOnly, switchedOffTools: [], switchedOffPlugins: [],
                                      unremovable: [], mayLearn: true) == .refuse(unremovable: []))
        }
    }

    /// Only a pre-flight `init` of a spawn that may still respawn learns —
    /// never a turn's own `init`, never the respawn's (§5.1 a). Mutation:
    /// ignore `mayLearn` — red.
    @Test func noLearnWithoutLeave() {
        let event = Self.initEvent(tools: ["EndConversation"])
        #expect(ClaudeLearn.judge(event, profile: .readOnly, switchedOffTools: [], switchedOffPlugins: [],
                                  unremovable: [], mayLearn: false) == .refuse(unremovable: []))
    }

    /// A name this spawn switched off and the `init` still lists is stuck:
    /// refused at once and marked, never a reason to respawn (§5.1 d), even
    /// beside a new learnable name. Mutation: drop the stuck check — the
    /// respawn's still-listed tool is learned again, `.learn` — red.
    @Test func aNameTheSwitchDidNotRemoveIsStuck() {
        let event = Self.initEvent(tools: ["EndConversation", "WebSearch"], plugins: [.builtIn("cc-plugin-x@builtin")])
        #expect(ClaudeLearn.judge(event, profile: .readOnly, switchedOffTools: ["EndConversation"],
                                  switchedOffPlugins: ["cc-plugin-x@builtin"], unremovable: [], mayLearn: true)
            == .refuse(unremovable: ["EndConversation", "cc-plugin-x@builtin"]))
    }

    /// A built-in listed with no `source` (CR-4) is learned as the
    /// `<name>@builtin` it is tried as, beside a leftover tool, in the one
    /// respawn; still listed after that respawn switched it off, it is stuck
    /// and marked like any other (§5.1 d). Mutation: learn from listed
    /// sources only (`pluginEntries` reading `source` alone) — the first row
    /// is `.learn(tools: ["EndConversation"], plugins: [])` and the second
    /// `.refuse(unremovable: [])`, red.
    @Test func aBuiltInWithNoSourceIsLearnedAndCanBeStuck() throws {
        let line = WireFixtures.init2_1_323(plugins: [#"{"name":"cc-plugin-new","path":"builtin"}"#])
            .replacingOccurrences(of: #""tools":[]"#, with: #""tools":["EndConversation"]"#)
        let event = try #require(parseAll([line]).inits.first)
        #expect(ClaudeLearn.judge(event, profile: .readOnly, switchedOffTools: [], switchedOffPlugins: [],
                                  unremovable: [], mayLearn: true)
            == .learn(tools: ["EndConversation"], plugins: ["cc-plugin-new@builtin"]))
        let respawn = try #require(parseAll([WireFixtures.init2_1_323(
            plugins: [#"{"name":"cc-plugin-new","path":"builtin"}"#]
        )]).inits.first)
        #expect(ClaudeLearn.judge(respawn, profile: .readOnly, switchedOffTools: ["EndConversation"],
                                  switchedOffPlugins: ["cc-plugin-new@builtin"], unremovable: [], mayLearn: false)
            == .refuse(unremovable: ["cc-plugin-new@builtin"]))
    }

    /// A name marked unremovable on this version is never learned again, so
    /// a third spawn on it does not respawn (§5.1 d). Mutation: ignore
    /// `unremovable` — `.learn` — red.
    @Test func anUnremovableNameIsNeverLearnedAgain() {
        let event = Self.initEvent(tools: ["EndConversation"])
        #expect(ClaudeLearn.judge(event, profile: .readOnly, switchedOffTools: [], switchedOffPlugins: [],
                                  unremovable: ["EndConversation"], mayLearn: true) == .refuse(unremovable: []))
    }

    /// The act profile is the act invariant's: never learned here.
    @Test func theActProfileIsNeverLearnedHere() {
        let event = Self.initEvent(tools: ["EndConversation"])
        let act = EngineProfile.act
        #expect(ClaudeLearn.judge(event, profile: act, switchedOffTools: [], switchedOffPlugins: [], unremovable: [],
                                  mayLearn: true) == .refuse(unremovable: []))
    }

    /// The plugin entries `BuiltInPluginTests` decodes, judged by the rule
    /// that runs (carried over from the retired `onlyBuiltInPluginsFail`,
    /// which no caller ran): a built-in listed with its source, without one
    /// or with a `null` one is learned, several in the one respawn; a string
    /// entry, or any entry that does not make a built-in, never is; and the
    /// act profile learns none. Mutations: learn a plugin whose `path` is not
    /// `builtin` (drop the `isBuiltIn` filter) — the refused rows go red;
    /// learn sources only (drop CR-4's tried name) — the `null` and mixed
    /// rows go red.
    @Test func everyPluginShapeIsJudgedByTheStrictRule() throws {
        func judge(_ line: String, profile: EngineProfile = .readOnly) throws -> ClaudeLearn.Verdict {
            let event = try #require(parseAll([line]).inits.first, "\(line)")
            return ClaudeLearn.judge(event, profile: profile, switchedOffTools: [], switchedOffPlugins: [],
                                     unremovable: [], mayLearn: true)
        }
        let builtIn = WireFixtures.init2_1_323(builtIns: ["cc-plugin-new@builtin"])
        #expect(try judge(builtIn) == .learn(tools: [], plugins: ["cc-plugin-new@builtin"]))
        #expect(try judge(builtIn, profile: .act) == .refuse(unremovable: []))
        #expect(try judge(WireFixtures.clear2_1_323[2]) == .passes)
        #expect(try judge(BuiltInPluginTests.initLine(plugins: #"["a-mod"]"#)) == .refuse(unremovable: []))
        for entry in [#"{"name":"cc-plugin-new","path":"builtin"}"#,
                      #"{"name":"cc-plugin-new","path":"builtin","source":null}"#]
        {
            #expect(try judge(WireFixtures.init2_1_323(plugins: [entry]))
                == .learn(tools: [], plugins: ["cc-plugin-new@builtin"]), "\(entry)")
        }
        let mixed = WireFixtures.init2_1_323(plugins: [
            #"{"name":"cc-plugin-a","path":"builtin","source":"cc-plugin-a@builtin"}"#,
            #"{"name":"cc-plugin-new","path":"builtin"}"#,
        ])
        #expect(try judge(mixed) == .learn(tools: [], plugins: ["cc-plugin-a@builtin", "cc-plugin-new@builtin"]))
        let refused = [
            #"{"name":"a-mod","path":"/glint-fixture/plugins/a-mod"}"#,
            #"{"name":"a-mod"}"#,
            #"{"name":"a-mod","path":"builtin","source":"a-mod@market"}"#,
            #"{"name":"a-mod","path":"builtin","source":""}"#,
            #"{"name":"a-mod","path":"builtin","source":7}"#,
            #"{"name":"a-mod","path":"builtin","source":{"name":"a-mod"}}"#,
            #"{"path":"builtin"}"#,
            #"{"name":null,"path":"builtin"}"#,
            #"{"name":7,"path":"builtin"}"#,
            #"{"name":"cc-plugin-new","path":"Builtin"}"#,
        ]
        for entry in refused {
            #expect(try judge(WireFixtures.init2_1_323(plugins: [entry])) == .refuse(unremovable: []), "\(entry)")
        }
    }

    // MARK: - What is written (§5.1 c)

    /// A learned value only ever switches something off: a tool is an argv
    /// element after `--disallowedTools` and nothing else, and a forged one
    /// never reaches argv. Mutation: drop the filter in `arguments` —
    /// `--dangerously-skip-permissions` reaches argv and this goes red.
    @Test func aLearnedToolOnlyEverSwitchesSomethingOff() {
        let paths = ClaudeTestbed.paths()
        let forged = ["EndConversation", "--dangerously-skip-permissions", "mcp__*", "Bash(rm:*)", "WebSearch"]
        let arguments = ClaudeRecipe.arguments(.init(), paths: paths, disallowedTools: forged)
        let index = arguments.firstIndex(of: "--disallowedTools") ?? 0
        let denied = Array(arguments[(index + 1)...].prefix { !$0.hasPrefix("--") })
        #expect(denied == ["mcp__*", "EndConversation", "WebSearch"])
        #expect(!arguments.contains("--dangerously-skip-permissions"))
        #expect(!arguments.contains("Bash(rm:*)"))
        #expect(arguments.filter { $0 == "mcp__*" }.count == 1)
    }

    /// The comfort flags a version refused are left out; nothing else is.
    @Test func comfortsLeaveOutTheirFlagsOnly() {
        let paths = ClaudeTestbed.paths()
        let all = ClaudeRecipe.arguments(.init(), paths: paths)
        let none = ClaudeRecipe.arguments(.init(), paths: paths,
                                          comforts: [.noEffort, .noFallbackModel, .noPartialMessages])
        #expect(Set(all).subtracting(none) == ["--effort", "low", "--fallback-model", "haiku",
                                               "--include-partial-messages"])
        #expect(Set(none).isSubset(of: Set(all)))
        for flag in ["--safe-mode", "--tools", "--disallowedTools", "--permission-prompts", "--setting-sources",
                     "--strict-mcp-config", "--no-session-persistence", "--settings", "--system-prompt-file"]
        {
            #expect(none.contains(flag), "\(flag)")
        }
    }

    /// CR-17: hooks off twice, prompt history off twice.
    @Test func hooksAndHistoryHaveASecondSwitch() {
        let settings = ClaudeRecipe.settingsArgument(disabling: ClaudeBuiltInPlugins.measured)
        #expect(JSONValue(parsing: settings)?["disableAllHooks"] == true)
        #expect(JSONValue(parsing: settings)?["enabledPlugins"]?.objectValue?.count == 3)
        #expect(ClaudeRecipe.environment(from: ["CLAUDE_CODE_SKIP_PROMPT_HISTORY": "0"])["CLAUDE_CODE_SKIP_PROMPT_HISTORY"]
            == "1")
    }

    // MARK: - A start-up that died (CR-12a, CR-12b)

    /// Quoted as commander quotes them, so one flag is never found inside
    /// another. Mutation: drop the quotes — `--settings` is found in a line
    /// naming `--setting-sources` — red.
    @Test func startUpWordsAreQuotedFlags() {
        let words = ClaudeRecipe.startupErrorWords(ClaudeRecipe.arguments(.init(), paths: ClaudeTestbed.paths()))
        let line = "error: unknown option '--setting-sources'"
        #expect(words.filter { line.contains($0.word) }.map(\.flag) == ["--setting-sources"])
        #expect(words.contains { $0.word == "'-p'" && $0.flag == "-p" })
        #expect(!words.contains { $0.flag == "stream-json" || $0.flag.isEmpty })
    }

    /// Only comfort flags are dropped, once; a safety flag never is.
    /// Mutation: let `.withoutComforts` take a safety flag — red.
    @Test func onlyComfortsAreDroppedAndOnlyOnce() {
        #expect(ClaudeStartupDeath.verdict(named: [], mayDrop: true) == .stopped)
        #expect(ClaudeStartupDeath.verdict(named: ["--effort"], mayDrop: true) == .withoutComforts(.noEffort))
        #expect(ClaudeStartupDeath.verdict(named: ["--effort", "--fallback-model"], mayDrop: true)
            == .withoutComforts([.noEffort, .noFallbackModel]))
        #expect(ClaudeStartupDeath.verdict(named: ["--effort"], mayDrop: false) == .refusedFlags(["--effort"]))
        #expect(ClaudeStartupDeath.verdict(named: ["--effort", "--safe-mode"], mayDrop: true)
            == .refusedFlags(["--effort", "--safe-mode"]))
        for flag in ["--safe-mode", "--tools", "--disallowedTools", "--settings", "--no-session-persistence",
                     "--strict-mcp-config", "--setting-sources", "--permission-prompts", "-p"]
        {
            #expect(ClaudeStartupDeath.verdict(named: [flag], mayDrop: true) == .refusedFlags([flag]), "\(flag)")
        }
    }

    @Test func theVersionIsTheFirstWordOfVersion() {
        #expect(ClaudeRecipe.version(fromVersionOutput: Data("2.1.323 (Claude Code)\n".utf8)) == "2.1.323")
        #expect(ClaudeRecipe.version(fromVersionOutput: Data("2.1.278 (recorded by Claude Code, replayed)".utf8))
            == "2.1.278")
        #expect(ClaudeRecipe.version(fromVersionOutput: Data("Claude Code 2.1.323".utf8)) == nil)
        #expect(ClaudeRecipe.version(fromVersionOutput: Data()) == nil)
    }

    // MARK: - Content blocks (CR-16)

    /// Only text and thinking pass; a tool's block is a tool; anything else
    /// is unknown. Mutation: let `server_tool_use` pass — red; treat an
    /// unknown block as text — red.
    @Test func onlyTextAndThinkingPass() {
        for type in ["text", "thinking", "redacted_thinking"] {
            #expect(ClaudeContentBlocks.verdict(type) == .passes, "\(type)")
        }
        for type in ["tool_use", "server_tool_use", "mcp_tool_use", "tool_result", "web_search_tool_result",
                     "code_execution_tool_result", "mcp_tool_result", "bash_code_execution_tool_result",
                     "future_tool_use"]
        {
            #expect(ClaudeContentBlocks.verdict(type) == .tool, "\(type)")
        }
        for type in ["image", "document", "citations", "glint_fixture_block", "", nil] as [String?] {
            #expect(ClaudeContentBlocks.verdict(type) == .unknown, "\(type ?? "nil")")
        }
        #expect(ClaudeContentBlocks.firstFailure(["text", "glint_fixture_block", "server_tool_use"])?.verdict == .tool)
        #expect(ClaudeContentBlocks.firstFailure(["text", "thinking"]) == nil)
    }

    /// The parser carries every block's type; a bare string is text.
    @Test func theParserCarriesBlockTypes() {
        var parser = StreamJSONParser()
        let lines = ClaudeBehaviour.turnWithBlock("server_tool_use")
        let messages = parser.feed(lines.joined(separator: "\n") + "\n")
        #expect(messages.contains(.contentBlockStart(blockType: "server_tool_use")))
        let assistant = messages.compactMap { if case let .assistantMessage(message) = $0 { message } else { nil } }
        #expect(assistant.first?.blockTypes == ["server_tool_use", "text"])
    }

    // MARK: - Words (§5.7, R8, EP-2)

    /// "Needs attention" only on the version that last completed a turn — or,
    /// with no history, one this build was verified on. Mutation: compare
    /// with the last version seen instead (R8 declined it) — red.
    @Test func aSafetyRefusalIsWordedByTheLastVersionThatCompletedATurn() {
        #expect(!ReadModeStop.versionChanged("2.1.400", lastCompleted: "2.1.400"))
        #expect(ReadModeStop.versionChanged("2.1.401", lastCompleted: "2.1.400"))
        #expect(!ReadModeStop.versionChanged("2.1.323", lastCompleted: nil))
        #expect(ReadModeStop.versionChanged("2.1.400", lastCompleted: nil))
        #expect(!ReadModeStop.versionChanged(nil, lastCompleted: "2.1.400"))
        let refusal = ReadModeStop.initFailed("tools reported 1 entries, profile declares 0")
        #expect(refusal.engineError(versionChanged: false, older: false).kind == .invariantFailed)
        #expect(refusal.engineError(versionChanged: true, older: false).kind == .cliChanged)
        #expect(refusal.engineError(versionChanged: true, older: true).kind == .protocolDrift)
        #expect(ReadModeStop.unreadableInit.engineError(versionChanged: false, older: false).kind == .cliChanged)
    }

    /// "How to update" only for a CLI older than every verified version.
    /// Mutation: `older` when older than any one — 2.1.300 goes red.
    @Test func howToUpdateIsForAnOlderCLIOnly() {
        let verified = ["2.1.278", "2.1.323"]
        #expect(ReadModeStop.isOlder("2.1.200", than: verified))
        #expect(ReadModeStop.isOlder("2.0.999", than: verified))
        #expect(ReadModeStop.isOlder("1.9", than: verified))
        #expect(!ReadModeStop.isOlder("2.1.278", than: verified))
        #expect(!ReadModeStop.isOlder("2.1.300", than: verified))
        #expect(!ReadModeStop.isOlder("2.2.0", than: verified))
        #expect(!ReadModeStop.isOlder("beta", than: verified))
        #expect(!ReadModeStop.isOlder(nil, than: verified))
        #expect(!ReadModeStop.isOlder("2.1.200", than: []))
        #expect(ReadModeStop.isOlder("2.1.200-beta", than: verified))
    }

    // MARK: - The pause (§5.4)

    /// It holds only for its version and build; no version on the same build
    /// holds. Mutation: hold on any build — red.
    @Test func thePauseHoldsForItsVersionAndBuildOnly() {
        let pause = ClaudePause(reason: .toolInAnswer, cliVersion: "2.1.400", glintBuild: "1.0 (1)", since: Date())
        #expect(pause.holds(cliVersion: "2.1.400", glintBuild: "1.0 (1)"))
        #expect(pause.holds(cliVersion: nil, glintBuild: "1.0 (1)"))
        #expect(!pause.holds(cliVersion: "2.1.401", glintBuild: "1.0 (1)"))
        #expect(!pause.holds(cliVersion: "2.1.400", glintBuild: "1.0 (2)"))
        #expect(pause.stop.engineError.kind == .toolInAnswer)
    }

    /// The stored shape is `engines.chatgpt.pause`'s exactly, so lane W's
    /// `EnginePause` reads both; a forged value is no pause at all.
    /// Mutation: write the version under another key — red.
    @Test func thePauseIsStoredInCodexPausesShape() throws {
        try withScratchDefaults("claudePauseStore") { defaults in
            let store = UserDefaultsClaudeLearnStore(defaults: defaults)
            let since = Date(timeIntervalSince1970: 1_800_000_000)
            store.setPause(ClaudePause(reason: .toolInAnswer, cliVersion: "2.1.400", glintBuild: "1.0 (1)", since: since))
            let raw = try #require(defaults.dictionary(forKey: GlintPreferenceKey.claudePause.rawValue))
            #expect(Set(raw.keys) == ["reason", "cliVersion", "glintBuild", "since"])
            #expect(raw["reason"] as? String == "toolInAnswer")
            #expect(raw["cliVersion"] as? String == "2.1.400")
            #expect(raw["glintBuild"] as? String == "1.0 (1)")
            #expect(raw["since"] as? Double == 1_800_000_000)
            #expect(UserDefaultsClaudeLearnStore(defaults: defaults).pause()
                == ClaudePause(reason: .toolInAnswer, cliVersion: "2.1.400", glintBuild: "1.0 (1)", since: since))
            for forged: [String: Any] in [
                ["reason": "toolInAnswer", "cliVersion": "../x", "glintBuild": "1.0 (1)", "since": 1.0],
                ["reason": "lifted", "cliVersion": "2.1.400", "glintBuild": "1.0 (1)", "since": 1.0],
                ["reason": "toolInAnswer", "cliVersion": "2.1.400", "glintBuild": "1.0\n(1)", "since": 1.0],
                ["reason": "toolInAnswer", "cliVersion": "2.1.400", "glintBuild": "1.0 (1)"],
            ] {
                defaults.set(forged, forKey: GlintPreferenceKey.claudePause.rawValue)
                #expect(store.pause() == nil, "\(forged)")
            }
        }
    }

    // MARK: - The store (§5.1 b)

    /// What one launch learned, the next reads back — each name checked
    /// again, so a forged value can only ever switch a built-in off.
    /// Mutation: drop `validated()` on read — the forged names come back.
    @Test func theStoreReadsBackOnlyWhatTheRuleAllows() throws {
        try withScratchDefaults("claudeLearnStore") { defaults in
            UserDefaultsClaudeLearnStore(defaults: defaults).record(
                ClaudeLearned(tools: ["EndConversation"], unremovable: ["WebSearch", "cc-plugin-x@builtin"],
                              marks: .clearNotLocal), forCLIVersion: "2.1.400"
            )
            UserDefaultsClaudeLearnStore(defaults: defaults).record(.noEffort, forCLIVersion: "2.1.400")
            let again = UserDefaultsClaudeLearnStore(defaults: defaults)
            #expect(again.learned(forCLIVersion: "2.1.400")
                == ClaudeLearned(tools: ["EndConversation"], unremovable: ["WebSearch", "cc-plugin-x@builtin"],
                                 marks: .clearNotLocal))
            #expect(again.allLearnedTools() == ["EndConversation"])
            #expect(again.comforts(forCLIVersion: "2.1.400") == .noEffort)

            defaults.set(["2.1.400": ["tools": ["EndConversation", "--dangerously-skip-permissions", "mcp__x"],
                                      "unremovable": ["a b"], "marks": ["clearNotLocal", "lifted"]],
                          "evil key": ["tools": ["WebFetch"]]],
                         forKey: GlintPreferenceKey.claudeLearned.rawValue)
            #expect(again.allLearnedTools() == ["EndConversation"])
            #expect(again.learned(forCLIVersion: "2.1.400").unremovable.isEmpty)
            #expect(again.learned(forCLIVersion: "2.1.400").marks == .clearNotLocal)
            defaults.set(["2.1.400": ["noEffort", "--safe-mode"]], forKey: GlintPreferenceKey.claudeComfortsDropped.rawValue)
            #expect(again.comforts(forCLIVersion: "2.1.400") == .noEffort)

            again.recordSeen(cliVersion: "2.1.401")
            again.recordCompleted(cliVersion: "2.1.400")
            again.recordSeen(cliVersion: "not a version")
            #expect(again.versions() == ClaudeVersionsSeen(lastSeen: "2.1.401", lastCompleted: "2.1.400"))
            #expect(Set((defaults.dictionary(forKey: GlintPreferenceKey.claudeVersionsSeen.rawValue) ?? [:]).keys)
                == ["lastSeen", "lastCompleted"])
        }
    }

    /// Only ever added to: a version's names are never taken away.
    @Test func theStoreOnlyAdds() {
        let store = InMemoryClaudeLearnStore()
        store.record(ClaudeLearned(tools: ["EndConversation"]), forCLIVersion: "2.1.400")
        store.record(ClaudeLearned(tools: ["WebSearch"], marks: .freshProcessPerConversation), forCLIVersion: "2.1.400")
        store.record(ClaudeLearned(tools: ["Bash"]), forCLIVersion: "../evil")
        #expect(store.learned(forCLIVersion: "2.1.400")
            == ClaudeLearned(tools: ["EndConversation", "WebSearch"], marks: .freshProcessPerConversation))
        #expect(store.allLearnedTools() == ["EndConversation", "WebSearch"])
    }

    // MARK: - Sign-in (CR-14)

    /// Only `loggedIn: false` is signed out; an answer Glint cannot read is
    /// unknown, never signed out. Mutation: read a missing `loggedIn` as
    /// false — red.
    @Test func anUnreadableSignInIsUnknownNeverSignedOut() {
        #expect(ClaudeAuthStatus.status(from: Data(#"{"loggedIn":false}"#.utf8), exitStatus: 1) == .notSignedIn)
        #expect(ClaudeAuthStatus.status(from: Data(#"{"loggedIn":true,"email":"a@b"}"#.utf8), exitStatus: 0)
            == .ready(Account(email: "a@b", plan: nil)))
        for output in [#"{"logged_in":false}"#, #"{"loggedIn":0}"#, #"{"loggedIn":"false"}"#, "Not logged in", ""] {
            let status = ClaudeAuthStatus.status(from: Data(output.utf8), exitStatus: 1)
            guard case .error = status else {
                Issue.record("\(output) read as an answer")
                continue
            }
            // Marked, so the popover opens its prompt for it rather than
            // setup's card (READ-3, `PopoverGateTests`). Mutation: build it
            // as a plain `.error` of another sentence — red.
            #expect(status.isUnreadableSignIn, "\(output)")
        }
    }

    // MARK: - The init's counts (CR-13)

    @Test func skillsAndAgentsAreCountedNeverNamed() throws {
        var parser = StreamJSONParser()
        let line = WireFixtures.clear2_1_323[2]
        guard case let .initialized(event)? = parser.feed(line + "\n").first else {
            Issue.record("the 2.1.323 init did not decode")
            return
        }
        let object = try #require(try JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])
        #expect(event.skillCount == (object["skills"] as? [Any])?.count ?? 0)
        #expect(event.agentCount == (object["agents"] as? [Any])?.count ?? 0)
    }
}
