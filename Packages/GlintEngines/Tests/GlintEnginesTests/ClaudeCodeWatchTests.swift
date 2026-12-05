//  ClaudeCodeWatchTests.swift — the Claude Code watch (ENGINES §3.13), and
//  the proofs that it says what it should.
//
//  `ClaudeCodeWatchTests` is the gated suite: with `GLINT_CLAUDE_WATCH=1` it
//  runs Glint's own start-up checks against the installed `claude` (or
//  `GLINT_CLAUDE_PATH`) — `Tools/claude-code-watch.sh` and the scheduled
//  `claude-code-watch.yml` run it — and goes red, naming the refusal, when
//  Glint would refuse that CLI. Unset, it is silent and green.
//
//  `ClaudeCodeWatchFakeProofs` and `ClaudeCodeWatchGuardTests` always run,
//  against `Tools/fake-claude.sh --protocol` only: green on its normal modes,
//  red on its failure modes, and the guard that keeps every user message —
//  and so every model turn — away from the CLI. The real `claude` is never
//  located or run here.

import Darwin
import Foundation
import GlintCore
import Testing
@testable import GlintEngines

// MARK: - The gated suite

@Suite("The Claude Code watch, against the installed Claude Code (GLINT_CLAUDE_WATCH=1)", .serialized)
struct ClaudeCodeWatchTests {
    /// Glint's start-up checks, Read mode's and act discovery's, against the
    /// real CLI: free (`/clear` and `/config` only), signed out. Red when
    /// Glint would refuse it — each reason recorded — or when the gate is on
    /// and no CLI can be found.
    @Test(.timeLimit(.minutes(10)))
    func theInstalledClaudeCodeIsOneGlintAccepts() async throws {
        let environment = ProcessInfo.processInfo.environment
        let cli: URL
        switch await ClaudeCodeWatch.gate(environment: environment, locate: { await ClaudeCodeWatch.productionLocate() }) {
        case .off:
            // Every ordinary `swift test` and CI: silent and green.
            return
        case let .unusable(sentence):
            Issue.record(Comment(rawValue: sentence))
            return
        case let .on(url):
            cli = url
        }
        let outcome = await ClaudeCodeWatch.run(cli: cli)
        let report = ClaudeCodeWatch.report(outcome)
        if let path = environment["GLINT_CLAUDE_WATCH_REPORT"], !path.isEmpty {
            do {
                try Data(report.utf8).write(to: URL(fileURLWithPath: path), options: [.atomic])
            } catch {
                Issue.record("the report could not be written to GLINT_CLAUDE_WATCH_REPORT (\(path)): \(error)")
            }
        }
        for reason in outcome.refusals {
            Issue.record(Comment(rawValue: reason))
        }
    }
}

// MARK: - The fakes it is proved on

/// One `claude` that answers both recipes the way the CLI does: the
/// read-only recipe (`--safe-mode`) in `read`'s protocol mode, the act recipe
/// in `act`'s, and `auth status` as `auth` says — by default as 2.1.323
/// answers signed out (measured by the lead, 2026-11-17): a JSON object with
/// `loggedIn: false`, exit 1.
struct WatchFake {
    enum Auth {
        /// 2.1.323's own signed-out answer.
        case signedOut
        case signedIn
        /// What fake-claude.sh says to a subcommand: a note on stderr, nothing
        /// on stdout, exit 2 — an answer that confirms nothing.
        case unreadable
        /// JSON, but `loggedIn` the number 0: not the JSON boolean.
        case numberZero
    }

    let cli: FakeClaudeCLI
    let binary: URL

    init(read: String, act: String = "act-discovery", extra: [String] = [], auth: Auth = .signedOut) throws {
        cli = try FakeClaudeCLI()
        let received = RealProcess.quoted(cli.folder.path + "/received-") + #""$$.jsonl""#
        let options = extra.map(RealProcess.quoted).joined(separator: " ")
        let answer: String? = switch auth {
        case .signedOut: #"echo '{"loggedIn":false,"authMethod":"none","apiProvider":"firstParty"}'; exit 1;"#
        case .signedIn: #"echo '{"loggedIn":true,"authMethod":"claude.ai","subscriptionType":"max"}'; exit 0;"#
        case .numberZero: #"echo '{"loggedIn":0}'; exit 1;"#
        case .unreadable: nil
        }
        let auth = answer.map { #"[ "$1" = "auth" ] && { "# + $0 + " }" } ?? ""
        binary = try RealProcess.script("""
        \(auth)
        mode=\(RealProcess.quoted(act))
        for argument in "$@"; do
          [ "$argument" = "--safe-mode" ] && mode=\(RealProcess.quoted(read))
        done
        exec \(RealProcess.quoted(FakeClaudeCLI.script.path)) --protocol "$mode" \(options) --quiet \
          --received \(received) "$@"
        """, named: "claude", in: cli.folder)
    }

    /// Every user message any process of this fake read, in order per file.
    var userTexts: [String] {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: cli.folder.path)) ?? []
        return names.filter { $0.hasPrefix("received-") }.sorted().flatMap { name -> [String] in
            let pid = Int32(name.dropFirst("received-".count).dropLast(".jsonl".count)) ?? -1
            return cli.userTexts(by: pid)
        }
    }

    /// Short bounds: a fake that never answers should cost seconds, not the
    /// production budget.
    static let quick = ClaudeCodeWatch.Configuration(
        commandTimeout: .seconds(5), settingTimeout: .seconds(3), statusTimeout: RealProcess.firstAnswerBound,
        actCommandTimeout: .seconds(5), actFirstAnswerMargin: .seconds(1),
        actWildcardPolls: [.milliseconds(300), .milliseconds(600)], loginShellTimeout: RealProcess.firstAnswerBound
    )
}

@Suite("The Claude Code watch, proved on Tools/fake-claude.sh", .serialized)
struct ClaudeCodeWatchFakeProofs {
    /// Green on the fake's normal modes: Read mode's start-up check passes,
    /// discovery lists the fake's connectors, nothing but `/clear` and
    /// `/config thinking=false` is written, and the report says so. Mutation:
    /// make `refusals` ignore `read.verified` — still green here, red in
    /// `aCLIWhoseClearBringsNoInitIsRed`; make it report every outcome as
    /// accepted — red in every test below.
    @Test(.timeLimit(.minutes(3)), arguments: ["answer", "cli-2.1.323"])
    func greenAgainstTheFakesNormalModes(read: String) async throws {
        let fake = try WatchFake(read: read)
        let outcome = await ClaudeCodeWatch.run(cli: fake.binary, configuration: WatchFake.quick)
        #expect(outcome.refusals.isEmpty, "\(outcome.refusals)")
        #expect(outcome.read.verified)
        #expect(outcome.read.thinkingVerdict == true, "the fake answers /config locally")
        guard case let .listed(connectors, bindable, _) = outcome.act else {
            Issue.record("discovery did not list: \(outcome.act)")
            return
        }
        #expect(connectors == 4 && bindable == 3)
        #expect(Set(outcome.written.keys) == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff])
        #expect(Set(fake.userTexts) == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff])
        #expect(outcome.spawned.first == .status, "the sign-in check runs before anything is started")
        #expect(outcome.spawned.contains(.readOnly) && outcome.spawned.contains(.act))
        let report = ClaudeCodeWatch.report(outcome)
        #expect(report.contains("**Glint would accept this Claude Code.**"))
        #expect(report.contains("the pre-flight `/clear`'s init passed G1"))
        #expect(report.contains("answered locally"))
        #expect(!report.contains("/glint-fixture/"), "a path from the CLI's init reached the report")
    }

    /// A built-in plugin Glint has not measured is learned — one respawn —
    /// and named in the report as new; Glint still accepts the CLI.
    @Test(.timeLimit(.minutes(3)))
    func aNewBuiltInIsLearnedAndReported() async throws {
        let builtIns = ClaudeBuiltInPlugins.measured + ["cc-plugin-new-thing@builtin"]
        let fake = try WatchFake(read: "cli-2.1.323", extra: ["--builtin-plugins", builtIns.joined(separator: ",")])
        let outcome = await ClaudeCodeWatch.run(cli: fake.binary, configuration: WatchFake.quick)
        #expect(outcome.refusals.isEmpty, "\(outcome.refusals)")
        #expect(outcome.learnedBuiltIns == ["cc-plugin-new-thing@builtin"])
        #expect(outcome.read.builtInRespawns == 1)
        let report = ClaudeCodeWatch.report(outcome)
        #expect(report.contains("**New since 2.1.323:** `cc-plugin-new-thing@builtin`"))
    }

    /// Lane A's fix round (CR-4): built-ins listed with no `source` are
    /// learned as `<name>@builtin` — one respawn — and the report shows the
    /// shape change beside the word. Mutation: read `source` alone again —
    /// the watch refuses, red.
    @Test(.timeLimit(.minutes(3)))
    func aNewBuiltInWithNoSourceIsLearnedAndReported() async throws {
        let builtIns = ClaudeBuiltInPlugins.measured + ["cc-plugin-new-thing@builtin"]
        let fake = try WatchFake(read: "cli-2.1.323",
                                 extra: ["--builtin-plugins", builtIns.joined(separator: ","), "--sourceless-builtins"])
        let outcome = await ClaudeCodeWatch.run(cli: fake.binary, configuration: WatchFake.quick)
        #expect(outcome.refusals.isEmpty, "\(outcome.refusals)")
        #expect(outcome.learnedBuiltIns == ["cc-plugin-new-thing@builtin"])
        #expect(outcome.read.builtInRespawns == 1)
        let report = ClaudeCodeWatch.report(outcome)
        #expect(report.contains("`cc-plugin-new-thing@builtin (no source)`"), "\(report)")
        #expect(report.contains("**New since 2.1.323:** `cc-plugin-new-thing@builtin`"))
    }

    /// Lane A: a leftover built-in tool is learned into `--disallowedTools`
    /// — one respawn — and Glint accepts the CLI; the report says it
    /// adapted, for the amber channel. Mutation: leave `learnedTools` out of
    /// `adapted` — no marker — red.
    @Test(.timeLimit(.minutes(3)))
    func aLeftoverToolIsLearnedAndTheReportSaysGlintAdapted() async throws {
        let fake = try WatchFake(read: "leftover-tool")
        let outcome = await ClaudeCodeWatch.run(cli: fake.binary, configuration: WatchFake.quick)
        #expect(outcome.refusals.isEmpty, "\(outcome.refusals)")
        #expect(outcome.read.learnedTools == ["EndConversation"])
        let report = ClaudeCodeWatch.report(outcome)
        #expect(report.contains("**Glint would accept this Claude Code.**"))
        #expect(report.contains(ClaudeCodeWatch.adaptedMarker))
        #expect(report.contains("**learned** `EndConversation`"))
        #expect(Set(fake.userTexts) == [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff])
    }

    /// Lane A part 2: act discovery on a Claude Code whose inits lack a
    /// measured capability (O3) or list `EndConversation` (O7) is green, and
    /// the report says Glint adapted, for the amber channel. Mutation: leave
    /// `actAdaptation` out of the marker's condition — red.
    @Test(.timeLimit(.minutes(3)), arguments: ["act-capability-gone", "act-end-conversation"])
    func actDiscoveryOnAnUnseenClaudeCodeIsAmber(act: String) async throws {
        let fake = try WatchFake(read: "answer", act: act)
        let outcome = await ClaudeCodeWatch.run(cli: fake.binary, configuration: WatchFake.quick)
        #expect(outcome.refusals.isEmpty, "\(outcome.refusals)")
        #expect(!outcome.read.adapted)
        #expect(outcome.actAdaptation.adapted)
        let report = ClaudeCodeWatch.report(outcome)
        #expect(report.contains("**Glint would accept this Claude Code.**"))
        #expect(report.contains(ClaudeCodeWatch.adaptedMarker))
        if act == "act-capability-gone" {
            #expect(outcome.actAdaptation.missingCapabilities == ["msg_lifecycle_v1"])
            #expect(report.contains("**Measured capabilities gone, reported, not refused** (O3): `msg_lifecycle_v1`"))
        } else {
            #expect(outcome.actAdaptation.acceptedBuiltIns == ["EndConversation"])
            #expect(report.contains("**Accepted as they are** (O7): `EndConversation`."))
        }
        #expect(Set(fake.userTexts).isSubset(of: [ClaudeRecipe.clear, ClaudeRecipe.thinkingOff]))
    }

    /// Lane A: a comfort flag refused at start-up on real stderr — through
    /// the watch's guarded process — is dropped, and Glint accepts; a safety
    /// flag is red. Mutation: stop forwarding `startupErrorNames` in
    /// `GuardedProcess` — the comfort row goes red.
    @Test(.timeLimit(.minutes(3)), arguments: [("--effort", true), ("--safe-mode", false)])
    func aRefusedFlagIsGreenOnlyWhenItIsAComfort(flag: String, accepted: Bool) async throws {
        let fake = try WatchFake(read: "reject-flag", extra: ["--reject-flag", flag])
        let outcome = await ClaudeCodeWatch.run(cli: fake.binary, configuration: WatchFake.quick)
        #expect(outcome.refusals.isEmpty == accepted, "\(outcome.refusals)")
        if accepted {
            #expect(outcome.read.comfortsDropped == ["noEffort"])
            #expect(ClaudeCodeWatch.report(outcome).contains(ClaudeCodeWatch.adaptedMarker))
        } else {
            #expect(outcome.read.failure?.kind == .cliChanged, "\(String(describing: outcome.read.failure))")
        }
    }

    /// Lane A: stray lines are skipped — green, and adapted; a hook's line
    /// with no managed settings is red.
    @Test(.timeLimit(.minutes(3)))
    func strayLinesAreGreenAndAHookLineIsRed() async throws {
        let stray = try WatchFake(read: "stray-lines")
        let skipped = await ClaudeCodeWatch.run(cli: stray.binary, configuration: WatchFake.quick)
        #expect(skipped.refusals.isEmpty, "\(skipped.refusals)")
        #expect(skipped.read.toleratedLines > 0)

        let hook = try WatchFake(read: "hook-line")
        let refused = await ClaudeCodeWatch.run(cli: hook.binary, configuration: WatchFake.quick)
        if ActRules.managedPolicyOnThisMac() {
            // This Mac has Claude Code's managed settings: the hook's line is
            // their residue, accepted — the app does the same here.
            #expect(refused.read.hookLinesUnderManagedSettings > 0)
        } else {
            #expect(refused.read.failure?.kind == .invariantFailed, "\(String(describing: refused.read.failure))")
        }
    }

    /// G1 against a tool in `init`: red, naming the safety refusal.
    @Test(.timeLimit(.minutes(3)))
    func aToolInInitIsRed() async throws {
        let fake = try WatchFake(read: "tool-in-init")
        let outcome = await ClaudeCodeWatch.run(cli: fake.binary, configuration: WatchFake.quick)
        #expect(outcome.read.failure?.kind == .invariantFailed)
        #expect(outcome.refusals.contains { $0.hasPrefix("Read mode refused this Claude Code: `invariantFailed`") },
                "\(outcome.refusals)")
        #expect(Set(fake.userTexts) == [ClaudeRecipe.clear])
    }

    /// A plugin that is not a built-in: refused at once by both recipes.
    @Test(.timeLimit(.minutes(3)))
    func anInstalledPluginIsRedInBothRecipes() async throws {
        let fake = try WatchFake(read: "cli-2.1.323", act: "act-discovery",
                                 extra: ["--installed-plugin", "someone-elses@market"])
        let outcome = await ClaudeCodeWatch.run(cli: fake.binary, configuration: WatchFake.quick)
        #expect(outcome.read.failure?.kind == .invariantFailed)
        #expect(outcome.act == .refused(label: "unexpectedSetup", detail: "plugins"))
        #expect(outcome.refusals.count == 2, "\(outcome.refusals)")
    }

    /// A CLI that dies while the start-up check waits: red.
    @Test(.timeLimit(.minutes(3)))
    func aDeathAtStartIsRed() async throws {
        let fake = try WatchFake(read: "die-at-start")
        let outcome = await ClaudeCodeWatch.run(cli: fake.binary, configuration: WatchFake.quick)
        #expect(outcome.read.failure?.kind == .processDied, "\(String(describing: outcome.read.failure))")
        #expect(!outcome.refusals.isEmpty)
        #expect(!ClaudeCodeWatch.report(outcome).contains("**Glint would accept"))
    }

    /// A CLI that answers nothing: red on both recipes, within the bounds.
    @Test(.timeLimit(.minutes(3)))
    func silenceIsRed() async throws {
        let fake = try WatchFake(read: "silent", act: "silent")
        let outcome = await ClaudeCodeWatch.run(cli: fake.binary, configuration: WatchFake.quick)
        #expect(outcome.read.failure?.kind == .processDied, "\(String(describing: outcome.read.failure))")
        #expect(outcome.act == .refused(label: "couldNotStart", detail: nil), "\(outcome.act)")
        #expect(outcome.refusals.count == 2, "\(outcome.refusals)")
    }

    /// Act discovery whose `/clear` reaches the model: Claude Code changed —
    /// red, with the act refusal named.
    @Test(.timeLimit(.minutes(3)))
    func aClearAnsweredByTheModelIsRed() async throws {
        let fake = try WatchFake(read: "answer", act: "act-clear-not-local")
        let outcome = await ClaudeCodeWatch.run(cli: fake.binary, configuration: WatchFake.quick)
        guard case let .refused(label, _) = outcome.act else {
            Issue.record("discovery was not refused: \(outcome.act)")
            return
        }
        #expect(label == "cliShape")
        #expect(outcome.refusals.contains { $0.hasPrefix("Act mode's discovery refused this Claude Code: `cliShape`") })
    }

    /// The pre-flight `/clear` with no `init`: nothing could be checked
    /// before a user's text — red, as the app stops there (ENGINES §5.1 Q10;
    /// the fix round's READ-2b, whose stop a warm reports as its failure,
    /// so a run reaches this branch only if a warm left no failure and no
    /// checked process). `clear-unanswered` answers the first `/clear` with one; a
    /// fake that answers none is the in-memory engine's — so this checks the
    /// verdict on the outcome itself. Mutation: drop the `!read.verified`
    /// branch of `refusals` and this goes red.
    @Test func aCLIWhoseClearBringsNoInitIsRed() {
        let outcome = ClaudeCodeWatch.Outcome(
            cli: URL(fileURLWithPath: "/x"),
            read: .init(signIn: .confirmed(exitStatus: 1), failure: nil, verified: false, running: true, thinking: "applies",
                        thinkingVerdict: true, builtInRespawns: 0),
            act: .listed(connectors: 0, bindable: 0, otherServers: 0), learnedBuiltIns: [], inits: [], commands: [],
            written: [:], violations: [], spawned: []
        )
        #expect(outcome.refusals.count == 1)
        #expect(outcome.refusals.first?.hasPrefix("Read mode's start-up /clear brought no init") == true)
    }

    /// An answer that does not say `loggedIn: false` confirms nothing: no
    /// JSON, or a `loggedIn` that is not the JSON boolean, stops the watch
    /// before anything is started, red — a release that broke `auth status`
    /// must never go green and be remembered (the review of 2026-11-17).
    /// Mutation: take "not explicitly signed in" as signed out (`signOut`
    /// returning `.confirmed` for anything but `true`) — red.
    @Test(.timeLimit(.minutes(3)), arguments: [WatchFake.Auth.unreadable, .numberZero])
    func anAuthStatusThatConfirmsNothingIsRed(auth: WatchFake.Auth) async throws {
        let fake = try WatchFake(read: "answer", auth: auth)
        let outcome = await ClaudeCodeWatch.run(cli: fake.binary, configuration: WatchFake.quick)
        #expect(outcome.spawned == [.status], "\(outcome.spawned)")
        #expect(fake.userTexts.isEmpty)
        #expect(outcome.refusals.count == 1)
        #expect(outcome.refusals.first?.hasPrefix("Could not confirm Claude Code is signed out") == true,
                "\(outcome.refusals)")
        #expect(ClaudeCodeWatch.report(outcome).contains("**could not confirm it is signed out**"))
    }

    /// The reading itself: only the JSON boolean `false` is signed out, with
    /// whatever exit status (2.1.323 exits 1).
    @Test func theSignOutIsReadStrictly() {
        func read(_ text: String, _ status: Int32 = 1) -> ClaudeCodeWatch.SignOut {
            ClaudeCodeWatch.signOut(output: Data(text.utf8), exitStatus: status)
        }
        #expect(read(#"{"loggedIn": false, "authMethod": "none", "apiProvider": "firstParty"}"#) == .confirmed(exitStatus: 1))
        #expect(read(#"{"loggedIn":false}"#, 0) == .confirmed(exitStatus: 0))
        #expect(read(#"{"loggedIn":true,"email":"someone@example.com"}"#, 0) == .signedIn)
        for unconfirmed in ["", "Not logged in", #"{"logged_in":false}"#, #"{"loggedIn":0}"#, #"{"loggedIn":"false"}"#,
                            #"{"loggedIn":null}"#, "[false]"]
        {
            guard case .unconfirmed = read(unconfirmed, 2) else {
                Issue.record("taken as an answer: \(unconfirmed)")
                continue
            }
        }
    }

    /// Signed in under the empty configuration folder: nothing is started
    /// after `claude auth status`, and the watch is red. Mutation: let the
    /// run go on whatever the status — `spawned` grows and this goes red.
    @Test(.timeLimit(.minutes(3)))
    func aSignedInCLIIsNeverStarted() async throws {
        let fake = try WatchFake(read: "answer", auth: .signedIn)
        let outcome = await ClaudeCodeWatch.run(cli: fake.binary, configuration: WatchFake.quick)
        #expect(outcome.spawned == [.status], "\(outcome.spawned)")
        #expect(fake.userTexts.isEmpty)
        #expect(outcome.refusals.contains { $0.contains("signed in") }, "\(outcome.refusals)")
        let report = ClaudeCodeWatch.report(outcome)
        #expect(!report.contains("max"), "the account's details reached the report")
    }

    /// A run the guard had to stop never claims that nothing but Glint's
    /// local commands was written, and is red. Mutation: always print the
    /// "No model turn" line — red.
    @Test func aReportWithAGuardStopSaysSo() {
        let outcome = ClaudeCodeWatch.Outcome(
            cli: URL(fileURLWithPath: "/x"),
            read: .init(signIn: .confirmed(exitStatus: 1), failure: nil, verified: true, running: true, thinking: "applies",
                        thinkingVerdict: true, builtInRespawns: 0),
            act: .listed(connectors: 0, bindable: 0, otherServers: 0), learnedBuiltIns: [], inits: [], commands: [],
            written: [ClaudeRecipe.clear: 1],
            violations: ["the guard stopped a user message of blocks on its way to a read-only process"], spawned: []
        )
        let report = ClaudeCodeWatch.report(outcome)
        #expect(!report.contains("No model turn"))
        #expect(report.contains("**The guard stopped 1 thing(s)**"))
        #expect(outcome.refusals == ["The watch's guard: the guard stopped a user message of blocks on its way to a "
                + "read-only process."])
    }

    /// The report names capabilities the act recipe relies on that are gone,
    /// those added since the last measurement, and `init` keys Glint does not
    /// know — never a value. Mutation: compare against an empty measured set
    /// — the "added" line lists all eighteen and this goes red.
    @Test func theReportNamesCapabilitiesAndUnknownKeys() {
        let measured = ClaudeCodeWatch.lastMeasured
        let shape = ClaudeCodeWatch.InitShape(
            recipe: .act, keys: Array(measured.keys) + ["brand_new_key"], version: "9.9.9",
            capabilities: measured.capabilities.filter { $0 != "msg_lifecycle_v1" } + ["shiny_v1"],
            pluginSources: [], toolCount: 0, serverCount: 0, permissionMode: "default", apiKeySource: "none"
        )
        let outcome = ClaudeCodeWatch.Outcome(
            cli: URL(fileURLWithPath: "/x"),
            read: .init(signIn: .confirmed(exitStatus: 1), failure: nil, verified: true, running: true, thinking: "applies",
                        thinkingVerdict: true, builtInRespawns: 0),
            act: .refused(label: "cliChanged", detail: nil), learnedBuiltIns: [], inits: [shape], commands: [],
            written: [ClaudeRecipe.clear: 2], violations: [], spawned: []
        )
        let report = ClaudeCodeWatch.report(outcome)
        #expect(report.contains("# Claude Code watch — Claude Code 9.9.9"))
        #expect(report.contains("**missing** `msg_lifecycle_v1` — reported, not refused (O3, 2026-11-26): acts still run."))
        #expect(report.contains("Added since 2.1.323 (allowed): `shiny_v1`."))
        #expect(report.contains("Gone since 2.1.323: `msg_lifecycle_v1`."))
        #expect(report.contains("- `brand_new_key`."))
        #expect(report.contains("Act mode's discovery refused this Claude Code: `cliChanged`."))
    }
}

// MARK: - The guard, and the gate

@Suite("The Claude Code watch's guard and gate", .serialized)
struct ClaudeCodeWatchGuardTests {
    /// Only Glint's two local commands and the recipes' own control messages
    /// pass — byte for byte as Glint encodes them — and nothing a user typed,
    /// in any shape.
    @Test func theRuleAllowsOnlyGlintsLocalCommandsAndControls() throws {
        typealias Rule = ClaudeCodeWatch.StdinRule
        let allowed: [(String?, String)] = [
            (StreamJSONOutbound.userMessage(ClaudeRecipe.clear), ClaudeRecipe.clear),
            (StreamJSONOutbound.userMessage(ClaudeRecipe.thinkingOff), ClaudeRecipe.thinkingOff),
            (StreamJSONOutbound.controlRequest(ControlRequest(subtype: .interrupt)), "interrupt"),
            (ActRules.deny(requestID: "r1"), "deny"),
            (ActRules.declineElicitation(requestID: "r2"), "decline"),
        ]
        for (line, label) in allowed {
            #expect(Rule.judge(try #require(line)) == .allowed(label), "\(label)")
        }
        let request = ClaudeTestbed.request()
        let refused: [String?] = [
            StreamJSONOutbound.userMessage(request.user),
            StreamJSONOutbound.userMessage("hello"),
            StreamJSONOutbound.userMessage("/clear "),
            StreamJSONOutbound.userMessage("/config thinking=true"),
            StreamJSONOutbound.userMessage("/model opus"),
            StreamJSONOutbound.userMessage(ClaudeRecipe.clear, images: [try TestImages.attachment()]),
            #"{"type":"user","message":{"role":"user","content":"/clear"},"priority":"now"}"#,
            #"{"type":"control_request","request_id":"x","request":{"subtype":"initialize"}}"#,
            #"{"type":"control_request","request_id":"x","request":{"subtype":"mcp_call","tool":"t"}}"#,
            #"{"type":"control_response","response":{"subtype":"success","request_id":"x","response":{"behavior":"allow","updatedInput":{}}}}"#,
            (StreamJSONOutbound.userMessage(ClaudeRecipe.clear) ?? "") + (StreamJSONOutbound.userMessage("hi") ?? ""),
            "not json\n",
        ]
        for line in refused {
            guard case .refused = Rule.judge(try #require(line)) else {
                Issue.record("let through: \(String(describing: line))")
                continue
            }
        }
    }

    /// The guard on a real process: Glint's engine, through the guarded
    /// host, against the fake — warm passes, then a real turn's message is
    /// stopped before the CLI can read it, the process killed and the watch
    /// red. **This is the guard's mutation test**: let `judge` allow every
    /// line and the fake reads the user's words — red.
    @Test(.timeLimit(.minutes(3)))
    func aUserMessageNeverReachesTheCLI() async throws {
        let fake = try WatchFake(read: "answer")
        let recorder = ClaudeCodeWatch.Recorder()
        let host = ClaudeCodeWatch.GuardedHost(recorder: recorder)
        let path = fake.binary.path
        let engine = ClaudeCodeEngine(
            host: host,
            locator: CLILocator(fileProbe: CLILocator.FileProbe { $0 == path }, loginShell: { _ in URL(fileURLWithPath: path) }),
            shell: try ClaudeProcessTestbed.loginShell(timeout: RealProcess.firstAnswerBound),
            configuration: ClaudeCodeEngine.Configuration(paths: ClaudeTestbed.paths(),
                                                          commandTimeout: RealProcess.firstAnswerBound,
                                                          respawnBackoff: [.zero])
        )
        await engine.warm()
        #expect(recorder.violations.isEmpty, "\(recorder.violations)")
        let request = ClaudeTestbed.request(system: PromptBuilder.systemPrompt())
        let events = await ClaudeProcessTestbed.collect(await engine.start(request))
        await engine.shutdown()

        #expect(!fake.userTexts.contains(request.user), "the user's words reached the CLI")
        #expect(events?.contains { if case .textDelta = $0 { true } else { false } } == false,
                "a model's answer came back")
        #expect(recorder.violations.contains { $0.contains("a user message that is not one of Glint's local commands") },
                "\(recorder.violations)")
    }

    /// `/config thinking=false` — the one command a CLI might send to the
    /// model — goes only to a process whose `init` said `apiKeySource:
    /// "none"`. Here a process reports an API key: `/clear` goes in, the
    /// setting never does, and the process is killed. With `"none"` both go
    /// in. Mutation: drop the `apiKeySource` case from `admit` — the first
    /// half goes red.
    @Test(.timeLimit(.minutes(1)), arguments: ["ANTHROPIC_API_KEY", "none"])
    func theSettingGoesOnlyWhereNoAPIKeyCouldPay(apiKeySource: String) async throws {
        let folder = try RealProcess.temporaryFolder("watch-api-key")
        let received = folder.appendingPathComponent("received.jsonl")
        let initLine = #"{"type":"system","subtype":"init","tools":[],"mcp_servers":[],"plugins":[],"apiKeySource":"\#(apiKeySource)"}"#
        let recorder = ClaudeCodeWatch.Recorder()
        let host = ClaudeCodeWatch.GuardedHost(recorder: recorder)
        let process = try host.launch(RealProcess.spec("/bin/sh", [
            "-c", "printf '%s\\n' \(RealProcess.quoted(initLine)); exec /bin/cat > \(RealProcess.quoted(received.path))",
        ]))
        // The tap reads each chunk before the consumer gets it: once the
        // init's line is out, the guard has seen it.
        var output = process.output.makeAsyncIterator()
        _ = await output.next()
        let clear = try #require(StreamJSONOutbound.userMessage(ClaudeRecipe.clear))
        let setting = try #require(StreamJSONOutbound.userMessage(ClaudeRecipe.thinkingOff))
        let outcomes = WriteOutcomes()
        process.enqueue(clear) { outcomes.add($0) }
        process.enqueue(setting) { outcomes.add($0) }
        let refused = apiKeySource != "none"
        if refused {
            #expect(await RealProcess.isGoneElseKill(process.processIdentifier), "the process outlived the refusal")
            #expect(recorder.violations.contains { $0.contains("`/config thinking=false` where no init had said") },
                    "\(recorder.violations)")
        } else {
            // Both written before stdin closes: a close drops what has not
            // begun.
            let deadline = ContinuousClock.now + .seconds(10)
            while outcomes.written.count < 2, ContinuousClock.now < deadline {
                try? await Task.sleep(for: .milliseconds(10))
            }
            process.closeInput()
            #expect(await RealProcess.within(.seconds(10)) { await process.exitStatus() } == 0)
            #expect(recorder.violations.isEmpty, "\(recorder.violations)")
        }
        let read = (try? String(contentsOf: received, encoding: .utf8)) ?? ""
        // Killed at once, the process may not have read `/clear` either;
        // what matters is that the setting never reached it.
        if !refused { #expect(read.contains(#""content":"\/clear""#), "\(read)") }
        #expect(read.contains("thinking=false") == !refused, "\(read)")
        #expect(recorder.written[ClaudeRecipe.thinkingOff] == (refused ? nil : 1))
        #expect(outcomes.written.contains(false) == refused, "\(outcomes.written)")
    }

    /// What each line handed to `enqueue` became, in the order they came.
    final class WriteOutcomes: @unchecked Sendable {
        private let lock = NSLock()
        private var all: [Bool] = []

        func add(_ outcome: WriteOutcome) { lock.withLock { all.append(outcome.isWritten) } }
        var written: [Bool] { lock.withLock { all } }
    }

    /// The output tap: a model turn beginning — here a `stream_event`, as a
    /// real turn's first line is — kills the process and is recorded.
    @Test(.timeLimit(.minutes(1)))
    func aModelTurnBeginningKillsTheProcess() async throws {
        let recorder = ClaudeCodeWatch.Recorder()
        let host = ClaudeCodeWatch.GuardedHost(recorder: recorder)
        let process = try host.launch(RealProcess.spec("/bin/sh", ["-c", #"printf '{"type":"stream_event","event":{}}\n'; exec /bin/sleep 30"#]))
        let pid = process.processIdentifier
        let drained = Task { for await _ in process.output {} }
        #expect(await RealProcess.isGoneElseKill(pid), "the process outlived a model turn's first line")
        drained.cancel()
        #expect(recorder.violations.contains { $0.contains("a model turn began") }, "\(recorder.violations)")
    }

    /// The gate: unset is silent; `1` with nothing usable is a sentence;
    /// `1` with a usable path runs it. The app's search is asked only when
    /// no path is given.
    @Test func theGateIsSilentUnsetAndASentenceWhenUnusable() async throws {
        let folder = try RealProcess.temporaryFolder("watch-gate")
        let binary = try RealProcess.script("exit 0", named: "claude", in: folder)
        let nothing: @Sendable () async -> Result<CLILocator.Located, CLILocator.Failure> = {
            .failure(.notFound(tool: "claude", searched: []))
        }
        let found: @Sendable () async -> Result<CLILocator.Located, CLILocator.Failure> = {
            .success(.init(url: binary, source: .knownPath))
        }
        #expect(await ClaudeCodeWatch.gate(environment: [:], locate: found) == .off)
        #expect(await ClaudeCodeWatch.gate(environment: ["GLINT_CLAUDE_WATCH": "0"], locate: found) == .off)
        #expect(await ClaudeCodeWatch.gate(environment: ["GLINT_CLAUDE_PATH": binary.path], locate: found) == .off)
        #expect(await ClaudeCodeWatch.gate(environment: ["GLINT_CLAUDE_WATCH": "1"], locate: found) == .on(binary))
        #expect(await ClaudeCodeWatch.gate(environment: ["GLINT_CLAUDE_WATCH": "1", "GLINT_CLAUDE_PATH": binary.path],
                                           locate: nothing) == .on(URL(fileURLWithPath: binary.path)))
        for environment in [["GLINT_CLAUDE_WATCH": "1"],
                            ["GLINT_CLAUDE_WATCH": "1", "GLINT_CLAUDE_PATH": "/no/such/claude"],
                            ["GLINT_CLAUDE_WATCH": "1", "GLINT_CLAUDE_PATH": "claude"],
                            ["GLINT_CLAUDE_WATCH": "1", "GLINT_CLAUDE_PATH": folder.path]]
        {
            guard case let .unusable(sentence) = await ClaudeCodeWatch.gate(environment: environment, locate: nothing) else {
                Issue.record("not unusable: \(environment)")
                continue
            }
            #expect(sentence.hasPrefix("GLINT_CLAUDE_WATCH=1, but "), "\(sentence)")
        }
    }
}
