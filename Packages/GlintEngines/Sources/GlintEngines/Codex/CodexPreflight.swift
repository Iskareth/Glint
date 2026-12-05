//  CodexPreflight.swift — the G1 analogue: what the live server must report
//  before anything of the user's is sent (PLAN §4.4 layer 3, THREAT-MODEL
//  T19, ENGINES §4.8).
//
//  Claude's `init` lists the tools the model can call; nothing Codex reports
//  does. So the assertion is assembled from what can be read: `codexHome` is
//  Glint's, no managed policy is in force, the effective config is Glint's
//  file alone with web search disabled, no skill, hook, plugin, app or MCP
//  server is enabled, the thread is read-only, ephemeral, unreviewed by any
//  subagent and loaded no instruction file, and every enabled feature is on
//  an allow-list — so a new default-on tool in a later Codex is refused,
//  not trusted. Each check is a value: what the server answered in, a
//  sentence out when it fails, so every one is unit-tested apart from the
//  engine and mutation-tested on its own (CLAUDE.md pattern 2).
//
//  The sentences become `EngineError.message` ("ChatGPT engine needs
//  attention: …") and reach the Inspector and the log. They name methods,
//  flags, layers and item types — never a path, an email or anything a
//  server echoed of the user's.

import Foundation
import GlintCore

enum CodexPreflight {
    // MARK: - The process

    /// `initialize`: the server's `CODEX_HOME` is Glint's — the one direct
    /// proof that layout (b) took effect (ENGINES §4.8).
    static func initialize(_ result: JSONValue, codexHome: URL) -> CodexStop? {
        guard let reported = result.text("codexHome") else {
            return .cliChanged("initialize did not report a codexHome")
        }
        guard CodexPath.same(reported, codexHome) else {
            return .safety("Codex is not using Glint's own CODEX_HOME")
        }
        return nil
    }

    /// `configRequirements/read`: `null`, or a managed policy — MDM, a
    /// `requirements.toml` — is in force, and it may override Glint's
    /// settings: allowed web-search modes, sandboxes, approval policies,
    /// feature requirements, extra developer instructions (m4-protocol §4.1
    /// A1). Not something Glint can check around, so it refuses.
    static func requirements(_ result: JSONValue) -> CodexStop? {
        guard let requirements = result["requirements"] else {
            return .cliChanged("configRequirements/read did not say whether a managed policy is in force")
        }
        guard requirements.isNull else {
            return .managed("a managed Codex policy is in force on this Mac, and it can override Glint's settings")
        }
        return nil
    }

    /// `config/read {cwd, includeLayers: true}`: web search disabled, and
    /// every setting from Glint's own `config.toml`.
    ///
    /// - Every origin names Glint's file as a user layer: nothing in effect
    ///   came from anywhere else.
    /// - Glint's file is a layer, and no project, MDM, enterprise or legacy
    ///   managed layer is loaded at all.
    /// - Any other layer contributes nothing. The 0.155.1 server lists the
    ///   system layer (`/etc/codex/config.toml`) with an empty config even
    ///   where no such file exists (the probe, ENGINES §4.8), so an empty
    ///   one is no evidence of anything; one with settings in it is refused.
    /// - No MCP server and no web-search tool config is in effect.
    /// - There are origins, `web_search`'s among them: an empty map passed
    ///   "every origin names Glint's file" with nothing in it (the
    ///   2026-10-06 review). The probe reported 45, one per key Glint
    ///   writes.
    static func config(_ result: JSONValue, configFile: URL) -> CodexStop? {
        guard let config = result["config"], config.objectValue != nil else {
            return .cliChanged("config/read did not report the effective config")
        }
        guard config["web_search"]?.stringValue == "disabled" else {
            return .safety("web search is not disabled")
        }
        if let tools = config["tools"], !tools.isNull, let search = tools["web_search"], !search.isNull {
            return .safety("a web-search tool is configured")
        }
        if let servers = config["mcp_servers"], !servers.isNull, servers.objectValue?.isEmpty != true {
            return .safety("an MCP server is configured")
        }
        guard let layers = result["layers"]?.arrayValue else {
            return .cliChanged("config/read did not report its layers")
        }
        var foundGlints = false
        for layer in layers {
            let source = layer["name"]
            guard let type = source?["type"]?.stringValue else {
                return .cliChanged("config/read reported a layer Glint cannot read")
            }
            switch type {
            case "user":
                guard let file = source?.text("file"), CodexPath.same(file, configFile) else {
                    return .safety("a user config other than Glint's is loaded")
                }
                foundGlints = true
            case "system", "packagedDefaults", "sessionFlags":
                guard isEmpty(layer["config"]) else {
                    return .safety("a \(CodexProtocol.word(type)) config layer adds settings to Glint's")
                }
            case "project":
                return .safety("a project config layer is loaded")
            case "mdm", "enterpriseManaged", "legacyManagedConfigTomlFromFile", "legacyManagedConfigTomlFromMdm":
                // An organisation's settings, which may override Glint's.
                return .managed("a \(CodexProtocol.word(type)) config layer is loaded")
            default:
                // A source a later Codex adds (XR-10): tolerated only when it
                // says it holds nothing — a `config` that is present and an
                // empty object. Absent, null, or anything else could be
                // settings Glint cannot see the origin of.
                guard isEmptyObject(layer["config"]) else {
                    return .cliChanged("a \(CodexProtocol.word(type)) config layer Glint does not know is loaded")
                }
            }
        }
        guard foundGlints else {
            return .safety("Glint's config.toml is not among the loaded layers")
        }
        guard let origins = result["origins"]?.objectValue, origins["web_search"] != nil else {
            return .cliChanged("config/read did not report where its settings came from")
        }
        for origin in origins.values {
            guard origin["name"]?["type"]?.stringValue == "user",
                  let file = origin["name"]?.text("file"), CodexPath.same(file, configFile)
            else {
                return .safety("a setting in effect does not come from Glint's config.toml")
            }
        }
        return nil
    }

    /// Present, and an empty object: what an unknown layer must say of itself
    /// (XR-10). Stricter than `isEmpty`, which a known empty layer passes.
    private static func isEmptyObject(_ value: JSONValue?) -> Bool {
        value?.objectValue?.isEmpty == true
    }

    /// The layer types a layer's name says, for the log: an unknown one
    /// tolerated by XR-10 is named there, so the owner reads which.
    static func unknownLayerTypes(_ result: JSONValue) -> [String] {
        let known: Set<String> = ["user", "system", "packagedDefaults", "sessionFlags", "project", "mdm",
                                  "enterpriseManaged", "legacyManagedConfigTomlFromFile",
                                  "legacyManagedConfigTomlFromMdm"]
        return (result["layers"]?.arrayValue ?? []).compactMap { $0["name"]?["type"]?.stringValue }
            .filter { !known.contains($0) }.map(CodexProtocol.word)
    }

    private static func isEmpty(_ value: JSONValue?) -> Bool {
        guard let value else { return true }
        if value.isNull { return true }
        return value.objectValue?.isEmpty == true
    }

    /// `skills/list {cwds:[cwd]}`: no skill enabled. The six Codex seeds
    /// report `enabled: false` once Glint's config disables them (ENGINES
    /// §4.8). A learnable failure is a refusal here; the engine reads
    /// `skillCheck`.
    static func skills(_ result: JSONValue, cwd: URL) -> String? {
        skillCheck(result, cwd: cwd, codexHome: nil).refusal
    }

    /// What `skills/list` said, with the one failure a learn may fix told
    /// apart (XR-5, XR-6).
    enum SkillCheck: Equatable, Sendable {
        case passed
        /// Every enabled skill is one Codex ships — scope `system`, no
        /// plugin, at `<CODEX_HOME>/skills/.system/<name>/SKILL.md` — with a
        /// name `CodexLearn.mayLearnSkillOff` passes, and none of them is one
        /// Glint's config already switches off: a later Codex seeded a skill
        /// Glint's list predates (0.172.0's `create-statusline`). The names,
        /// sorted.
        case learnable([String])
        case refused(String)

        /// The sentence when no learn may fix it.
        var refusal: String? {
            switch self {
            case .passed: nil
            case .learnable: "a Codex skill is enabled"
            case let .refused(reason): reason
            }
        }
    }

    /// `skills/list`, read for a learn. `switchedOff` is every skill the
    /// config Glint wrote switches off by name — its six and every one
    /// learned — and one of them enabled is a switch that did not work, which
    /// no second learn can fix. Without `codexHome` nothing is learnable.
    static func skillCheck(_ result: JSONValue, cwd: URL, codexHome: URL?,
                           switchedOff: Set<String> = Set(CodexRecipe.disabledSkills)) -> SkillCheck
    {
        guard let skills = onlyEntry(result, for: cwd)?["skills"]?.arrayValue else {
            return .refused("skills/list did not report the skills of Glint's folder")
        }
        let enabled = skills.filter { $0["enabled"]?.boolValue != false }
        guard !enabled.isEmpty else { return .passed }
        guard let codexHome else { return .refused("a Codex skill is enabled") }
        var names: [String] = []
        for skill in enabled {
            guard let name = skill.text("name"), CodexLearn.mayLearnSkillOff(name), !switchedOff.contains(name),
                  skill["scope"]?.stringValue == "system",
                  skill["pluginId"] == nil || skill["pluginId"]?.isNull == true,
                  let path = skill.text("path"),
                  CodexPath.same(path, codexHome.appendingPathComponent("skills/.system/\(name)/SKILL.md"))
            else { return .refused("a Codex skill is enabled") }
            names.append(name)
        }
        return .learnable(Array(Set(names)).sorted())
    }

    /// `hooks/list {cwds:[cwd]}`: no hook at all, enabled or not.
    static func hooks(_ result: JSONValue, cwd: URL) -> CodexStop? {
        guard let hooks = onlyEntry(result, for: cwd)?["hooks"]?.arrayValue else {
            return .cliChanged("hooks/list did not report the hooks of Glint's folder")
        }
        return hooks.isEmpty ? nil : .safety("a Codex hook is configured")
    }

    /// The one entry a `{cwds:[cwd]}` call answers, if that is all it
    /// answered: an empty `data` reported nothing about Glint's folder, and
    /// passed every check of it (the 2026-10-06 review). The probe answered
    /// exactly one, for its cwd.
    private static func onlyEntry(_ result: JSONValue, for cwd: URL) -> JSONValue? {
        guard let entries = result["data"]?.arrayValue, entries.count == 1, let entry = entries.first,
              let reported = entry.text("cwd"), CodexPath.same(reported, cwd)
        else { return nil }
        return entry
    }

    /// `plugin/installed`: no plugin installed or enabled in any marketplace.
    /// An empty `marketplaces` is the probe's own answer — no marketplace is
    /// configured in Glint's `CODEX_HOME` — so it passes; unlike the calls
    /// above, this one is not asked about a folder it must name.
    static func plugins(_ result: JSONValue) -> CodexStop? {
        guard let marketplaces = result["marketplaces"]?.arrayValue else {
            return .cliChanged("plugin/installed did not report its plugins")
        }
        for marketplace in marketplaces {
            guard let plugins = marketplace["plugins"]?.arrayValue else {
                return .cliChanged("plugin/installed did not report its plugins")
            }
            if plugins.contains(where: { $0["installed"]?.boolValue != false || $0["enabled"]?.boolValue != false }) {
                return .safety("a Codex plugin is installed")
            }
        }
        return nil
    }

    // MARK: - The thread

    /// What a passing `thread/start` answer told Glint.
    struct StartedThread: Equatable {
        let id: String
        /// The model the server chose — the request's, or its default.
        let model: String?
        /// The CLI's version, logged on every thread (ARCHITECTURE G11).
        let cliVersion: String?
        /// How the model it reported stands to the one asked for (XR-23).
        var modelEcho: ModelEcho = .notAsked
    }

    /// The model `thread/start` reported, against the one Glint asked for
    /// (XR-23): never a refusal — which model answers is not a safety
    /// property, and a screenshot still goes only to a model the list says
    /// reads images (`CodexEngine.imagesRefusal`).
    enum ModelEcho: String, Sendable, Equatable {
        /// None was asked for: the server's default.
        case notAsked
        case same
        /// `model/list`'s entry for the one asked names it (its `id` or its
        /// `model`): an alias.
        case alias
        /// The entry's `upgrade`, or its `upgradeInfo.model`: a successor.
        case upgrade
        /// Anything else: logged, for the owner's amber read.
        case other
    }

    static func modelEcho(asked: String?, reported: String?, listed: [CodexModel]?) -> ModelEcho {
        guard let asked else { return .notAsked }
        if reported == asked { return .same }
        guard let reported, let entry = listed?.first(where: { $0.isNamed(asked) }) else { return .other }
        if entry.isNamed(reported) { return .alias }
        if entry.successors.contains(reported) { return .upgrade }
        return .other
    }

    /// `thread/start`: what the server says it set, never what Glint asked
    /// for (ARCHITECTURE §3.4 G1).
    static func threadStart(_ result: JSONValue, cwd: URL, model: String?,
                            listed: [CodexModel]? = nil) -> Result<StartedThread, Failure>
    {
        func fail(_ stop: CodexStop) -> Result<StartedThread, Failure> { .failure(Failure(stop)) }
        guard let thread = result["thread"], let id = thread.text("id") else {
            return fail(.cliChanged("thread/start did not report a thread"))
        }
        // The response's `sandbox` is the camelCase policy, not the
        // kebab-case mode the request named (m4-protocol §13 item 6).
        if let failure = safety(sandbox: result["sandbox"], approvalPolicy: result["approvalPolicy"],
                                reviewer: result["approvalsReviewer"], reportedCWD: result.text("cwd"), cwd: cwd)
        {
            return fail(.safety(failure))
        }
        if let sources = result["instructionSources"], !sources.isNull, sources.arrayValue?.isEmpty != true {
            return fail(.safety("the thread loaded an instruction file"))
        }
        guard thread["ephemeral"]?.boolValue == true else {
            return fail(.safety("the thread is not ephemeral"))
        }
        if let path = thread["path"], !path.isNull {
            return fail(.safety("the thread has a path on disk"))
        }
        let reportedModel = result.text("model")
        return .success(StartedThread(id: id, model: reportedModel, cliVersion: thread.text("cliVersion"),
                                      modelEcho: modelEcho(asked: model, reported: reportedModel, listed: listed)))
    }

    /// `thread/settings/updated {threadId, threadSettings}`: a thread's
    /// settings changed under it. Glint changes none of these — the effort a
    /// first `turn/start` carries is not among them — so the safety settings
    /// must still read as `thread/start` set them (m4-protocol §7.1: "re-run
    /// the A3 checks"). The model, the effort and the rest are not checked:
    /// they move with Glint's own requests.
    static func threadSettings(_ params: JSONValue, cwd: URL) -> CodexStop? {
        guard let settings = params["threadSettings"], settings.objectValue != nil else {
            return .cliChanged("thread/settings/updated did not report the thread's settings")
        }
        return safety(sandbox: settings["sandboxPolicy"], approvalPolicy: settings["approvalPolicy"],
                      reviewer: settings["approvalsReviewer"], reportedCWD: settings.text("cwd"), cwd: cwd)
            .map(CodexStop.safety)
    }

    /// What a thread must keep, wherever its settings are reported: a
    /// read-only sandbox with no network, the approval policy Glint set,
    /// approvals reviewed by the user — Glint, which refuses them all — and
    /// Glint's empty folder.
    private static func safety(sandbox: JSONValue?, approvalPolicy: JSONValue?, reviewer: JSONValue?,
                               reportedCWD: String?, cwd: URL) -> String?
    {
        guard let sandbox, sandbox["type"]?.stringValue == "readOnly" else {
            return "the thread's sandbox is not read-only"
        }
        if let network = sandbox["networkAccess"], !network.isNull, network.boolValue != false {
            return "the thread's sandbox has network access"
        }
        guard approvalPolicy?.stringValue == "untrusted" else {
            return "the thread's approval policy is not the one Glint set"
        }
        // `auto_review` and `guardian_subagent` answer approvals with a
        // model; only the user — Glint, which refuses them all — may.
        guard reviewer?.stringValue == "user" else {
            return "the thread's approvals are reviewed by something other than Glint"
        }
        guard let reportedCWD, CodexPath.same(reportedCWD, cwd) else {
            return "the thread is not in Glint's empty folder"
        }
        return nil
    }

    /// `experimentalFeature/list {threadId}` with nothing learned: the
    /// refusal sentence, or `nil` when it passes (`featureCheck`, whose
    /// learnable failure is a refusal here).
    static func features(_ entries: [JSONValue]) -> String? {
        featureCheck(entries).refusal
    }

    /// What the feature check is held to: the profile, the flags allowed on,
    /// the flags the config Glint wrote for this version switches off — each
    /// of which must be **reported** off — and the flags it has ever
    /// switched off.
    struct FeatureRules: Sendable, Equatable {
        var profile: CodexLearn.Profile
        /// Allowed enabled, by name.
        var allowed: Set<String>
        /// Must be reported off: Glint's own and those learned for the
        /// version the thread named.
        var reportedOff: [String]
        /// What the written config switches off, on any version: one of them
        /// reported on is a switch that did not work, which a second learn
        /// cannot fix.
        var writtenOff: Set<String>
        /// Every flag Glint has ever switched off (XR-4).
        var everSwitchedOff: Set<String>

        /// Read mode's rules, with what was learned for the thread's version
        /// (`forVersion`), what every spawn writes (`written`) and the store's
        /// ever-switched-off set.
        static func read(forVersion learned: CodexLearned = .none, written: CodexLearned = .none,
                         everSwitchedOff: Set<String> = []) -> FeatureRules
        {
            let own = CodexRecipe.disabledFeatures
            return FeatureRules(profile: .read, allowed: CodexRecipe.allowedEnabledFeatures,
                                reportedOff: own + learned.validated().features.filter { !own.contains($0) },
                                writtenOff: Set(own + written.validated().features + learned.validated().features),
                                everSwitchedOff: everSwitchedOff)
        }
    }

    /// What `experimentalFeature/list` said (THREAT-MODEL T19 layer 3; the
    /// owner's rule of 2026-11-26).
    struct FeatureCheck: Sendable, Equatable {
        enum Outcome: Sendable, Equatable {
            case passed
            /// Fails **only** because these enabled flags are off the
            /// allow-list, and each may be switched off (`CodexLearn
            /// .mayLearnOff`). Sorted.
            case learnable([String])
            case refused(String)
        }

        let outcome: Outcome
        /// Enabled, off the allow-list, and never switched off (O2 b, d):
        /// left at Codex's default, allowed, reported. Sorted.
        let keptAtDefault: [String]
        /// Enabled at stage `removed`, not among those 0.155.1 reported, and
        /// never switched off by Glint: allowed by the stage alone (XR-3),
        /// reported. Sorted.
        let removedByStage: [String]
        /// Flags Glint switched off on an earlier Codex that this one does not
        /// report at all — deleted outright (the owner's R5, 2026-11-27):
        /// reported for the watch's amber read, never a stop. A flag of
        /// Glint's own list deleted outright is not here: it must be reported
        /// off, and refuses. Sorted, schema words.
        var goneSinceLearned: [String] = []

        /// The sentence when no learn may fix it.
        var refusal: String? {
            switch outcome {
            case .passed: nil
            case let .learnable(names): CodexPreflight.notAllowed(names)
            case let .refused(reason): reason
            }
        }
    }

    static func notAllowed(_ names: [String]) -> String {
        "a Codex feature Glint does not allow is enabled (\(names.map(CodexProtocol.word).sorted().joined(separator: ", ")))"
    }

    /// `experimentalFeature/list {threadId}` — every page's entries — against
    /// `rules`:
    ///
    /// - Every enabled feature is allowed by name, or `unified_exec` while
    ///   `shell_tool` is reported disabled, or at stage `removed`, or kept at
    ///   Codex's default by `CodexLearn.keepsAtDefault`. Any other is either
    ///   learnable — a name `CodexLearn.mayLearnOff` passes that the written
    ///   config does not already switch off — or refused.
    /// - Every feature the config switches off for this version is
    ///   **reported**, switched off.
    /// - No flag Glint has ever switched off is reported at stage `removed`,
    ///   on or on by default: a removed flag "is useless but kept for
    ///   backward compatibility reason" (features/src/lib.rs, rust-v0.172.0),
    ///   so Glint's `false` no longer switches anything (XR-4).
    ///
    /// The second half is what makes the first mean anything: an allow-list
    /// of what is enabled passes an empty list, and a server that stopped
    /// reporting its flags — a moved protocol, a later Codex — would pass
    /// with every tool on. The 0.155.1 probe reported 142 entries, every one
    /// of `CodexRecipe.disabledFeatures` among them and all but
    /// `unified_exec` off (ENGINES §4.8), so the real server passes.
    ///
    /// It is the same check before and after a learn: a learn changes the
    /// config, and with it what the server reports, never the rules but for
    /// adding the learned names to those that must be reported off.
    static func featureCheck(_ entries: [JSONValue], rules: FeatureRules = .read()) -> FeatureCheck {
        func refused(_ reason: String) -> FeatureCheck {
            FeatureCheck(outcome: .refused(reason), keptAtDefault: [], removedByStage: [])
        }
        var enabled: [(name: String, stage: String?)] = []
        var reportedOff: Set<String> = []
        var permanent: Set<String> = []
        let ever = rules.everSwitchedOff.union(rules.writtenOff).union(rules.reportedOff)
        for entry in entries {
            guard let name = entry.text("name"), let isEnabled = entry["enabled"]?.boolValue else {
                return refused("experimentalFeature/list reported a feature Glint cannot read")
            }
            let stage = entry["stage"]?.stringValue
            if stage == "removed", ever.contains(name),
               isEnabled || entry["defaultEnabled"]?.boolValue != false
            {
                permanent.insert(name)
            }
            if isEnabled {
                enabled.append((name, stage))
            } else {
                reportedOff.insert(name)
            }
        }
        guard permanent.isEmpty else {
            let names = permanent.map(CodexProtocol.word).sorted().joined(separator: ", ")
            return refused("a feature Glint switches off has become permanent in this Codex (\(names))")
        }
        let shellToolDisabled = reportedOff.contains(CodexRecipe.shellFeature)
        var refusedNames: [String] = []
        var learnable: [String] = []
        var kept: [String] = []
        var removed: [String] = []
        for feature in enabled {
            if rules.allowed.contains(feature.name) { continue }
            if feature.name == CodexRecipe.shellGatedFeature, shellToolDisabled { continue }
            if feature.stage == "removed" {
                // Never one Glint switched off: those are refused above.
                if !CodexRecipe.removedFeaturesKnownEnabled.contains(feature.name) {
                    removed.append(feature.name)
                }
                continue
            }
            if rules.writtenOff.contains(feature.name) {
                // Switched off, and still on: no learn can fix it.
                refusedNames.append(feature.name)
            } else if CodexLearn.keepsAtDefault(feature.name, profile: rules.profile) {
                kept.append(feature.name)
            } else if CodexLearn.mayLearnOff(feature.name, profile: rules.profile) {
                learnable.append(feature.name)
            } else {
                refusedNames.append(feature.name)
            }
        }
        let report = (kept: kept.map(CodexProtocol.word).sorted(), removed: removed.map(CodexProtocol.word).sorted())
        // R5: what an earlier Codex taught Glint to switch off and this one no
        // longer has at all. Only names Glint learned — its own list is in
        // `reportedOff` and must be reported — and only those this version
        // need not report: they are switched off by a key this Codex skips.
        let reported = reportedOff.union(enabled.map(\.name))
        let gone = ever.subtracting(rules.reportedOff).subtracting(CodexRecipe.disabledFeatures)
            .filter { !reported.contains($0) }.map(CodexProtocol.word).sorted()
        func outcome(_ outcome: FeatureCheck.Outcome) -> FeatureCheck {
            FeatureCheck(outcome: outcome, keptAtDefault: report.kept, removedByStage: report.removed,
                         goneSinceLearned: gone)
        }
        guard refusedNames.isEmpty else { return outcome(.refused(notAllowed(refusedNames + learnable))) }
        // `unified_exec` has its own rule above: it stays enabled with every
        // flag off (ENGINES §4.8).
        let unreported = rules.reportedOff.filter {
            $0 != CodexRecipe.shellGatedFeature && !reportedOff.contains($0)
        }
        guard unreported.isEmpty else {
            // Not "only" the learnable ones: refused, naming them first, as
            // before a learn existed.
            if !learnable.isEmpty { return outcome(.refused(notAllowed(learnable))) }
            let names = unreported.count <= 3
                ? unreported.map(CodexProtocol.word).joined(separator: ", ")
                : "\(unreported.count) of them, \(unreported.prefix(2).map(CodexProtocol.word).joined(separator: ", ")) among them"
            return outcome(.refused(
                "experimentalFeature/list did not report every feature Glint switches off as off (\(names))"))
        }
        if !learnable.isEmpty { return outcome(.learnable(Array(Set(learnable)).sorted())) }
        return outcome(.passed)
    }

    /// What the log keeps of a thread's feature list that passed: the
    /// enabled features by name, and which of them are at stage `removed` —
    /// the nine the probe saw are allowed by stage alone, and whether they
    /// stay the ones a live server reports is the owner's log read (ENGINES
    /// §4.9 item 2). Schema words only, sorted.
    static func enabledFeatures(_ entries: [JSONValue]) -> (enabled: [String], removed: [String]) {
        let enabled = entries.filter { $0["enabled"]?.boolValue == true }
        func names(_ entries: [JSONValue]) -> [String] {
            entries.compactMap { $0.text("name").map(CodexProtocol.word) }.sorted()
        }
        return (names(enabled), names(enabled.filter { $0["stage"]?.stringValue == "removed" }))
    }

    /// `mcpServerStatus/list {threadId}`: no MCP server at all.
    static func mcpServers(_ result: JSONValue) -> CodexStop? {
        guard let servers = result["data"]?.arrayValue else {
            return .cliChanged("mcpServerStatus/list did not report its servers")
        }
        return servers.isEmpty ? nil : .safety("an MCP server is loaded")
    }

    /// `app/installed {threadId}`: no app (connector) enabled or callable.
    static func apps(_ result: JSONValue) -> CodexStop? {
        guard let apps = result["apps"]?.arrayValue else { return .cliChanged("app/installed did not report its apps") }
        if apps.contains(where: { $0["enabled"]?.boolValue != false || $0["callable"]?.boolValue != false }) {
            return .safety("a Codex app is enabled")
        }
        return nil
    }

    // MARK: - The account

    enum AccountCheck: Equatable {
        case signedIn(Account)
        case notSignedIn
        /// Signed in, but not with a ChatGPT subscription: an API key bills
        /// per token, which Glint never does (PLAN §5). The account's type.
        case notSubscription(String)
        case unreadable
    }

    /// `account/read`, never `auth.json` (G3, PLAN §5).
    static func account(_ result: JSONValue) -> AccountCheck {
        guard let account = result["account"] else { return .unreadable }
        if account.isNull { return .notSignedIn }
        guard let type = account.text("type") else { return .unreadable }
        guard type == "chatgpt" else { return .notSubscription(type) }
        return .signedIn(Account(email: account.text("email"), plan: account.text("planType")))
    }

    /// The sentence a refused, non-ChatGPT account becomes.
    static func notSubscriptionMessage(_ type: String) -> String {
        let what = type == "apiKey" ? "an API key" : "a \(CodexProtocol.word(type)) account"
        return "ChatGPT engine needs attention: Codex is signed in with \(what). "
            + "Glint uses only a ChatGPT sign-in, never per-token billing."
    }

    /// Why a check failed, and which words it shows (`CodexStop`).
    struct Failure: Error, Equatable {
        let stop: CodexStop
        var reason: String { stop.reason }
        init(_ stop: CodexStop) { self.stop = stop }
    }
}

// MARK: - The act profile (the build plan's X0.4)

//  One pre-flight, two profiles. Read mode's checks run unchanged; an act
//  runs the same ones where the two agree — `initialize`, the managed policy,
//  skills, hooks, plugins, the thread — and its own where an act differs:
//  the session flags Glint passed (`CodexRecipe.actSessionFlags`) must be
//  exactly the `sessionFlags` layer, `apps` holds only `_default` in prompt
//  mode, the feature rules are the act's (`FeatureRules.act`), the account's
//  plan is read (D10), and `codex_apps` must be the one MCP server, every
//  tool on it carrying a connector's name and id — a tool without one is a
//  must-stop, never a drop (B1, T42 (1), XA-5). What passes is frozen: the
//  catalogue, the plan, the thread.

extension CodexPreflight {
    /// Which profile a check is held to.
    enum Profile: Sendable, Equatable {
        case read
        case act(ActExpectations)
    }

    /// What an act's checks expect: the exact `-c` flags it was spawned with,
    /// and the direct namespaces among them — only on the process that takes
    /// the turns (decision A); the discovery process must show none.
    struct ActExpectations: Sendable, Equatable {
        let sessionFlags: [CodexRecipe.SessionFlag]
        let namespaces: CodexDirectNamespaces.List?

        init(sessionFlags: [CodexRecipe.SessionFlag], namespaces: CodexDirectNamespaces.List? = nil) {
            self.sessionFlags = sessionFlags
            self.namespaces = namespaces
        }

        init(slot: URL, namespaces: CodexDirectNamespaces.List? = nil) {
            self.init(sessionFlags: CodexRecipe.actSessionFlags(slot: slot, namespaces: namespaces),
                      namespaces: namespaces)
        }

        /// The flags as `config/read`'s session layer reports them: dotted
        /// keys, JSON values.
        var dotted: [String: JSONValue] {
            Dictionary(sessionFlags.map { ($0.key, $0.value.json) }, uniquingKeysWith: { first, _ in first })
        }

        /// The flags whose value is a folder: compared as folders, as the
        /// server may report `/private/var/…` for `/var/…`.
        static let pathKeys: Set<String> = ["sqlite_home", "log_dir"]
    }

    /// `config/read`, held to `profile`: read mode's check, or an act's.
    static func config(_ result: JSONValue, configFile: URL, profile: Profile) -> CodexStop? {
        switch profile {
        case .read: config(result, configFile: configFile)
        case let .act(expectations): actConfig(result, configFile: configFile, expectations: expectations)
        }
    }

    /// `config/read {cwd, includeLayers: true}` in an act:
    ///
    /// - web search disabled, no web-search tool, no MCP server configured;
    /// - Glint's `config.toml` is the user layer; a system or packaged
    ///   layer adds nothing; no project or managed layer; an unknown layer
    ///   says it holds nothing (XR-10);
    /// - the `sessionFlags` layer is **exactly** the act's `-c` flags, key
    ///   for key and value for value — `features.code_mode.enabled` false and,
    ///   on the process that takes the turns, the direct namespaces as the
    ///   one ordered array (a list on the discovery process refuses);
    /// - `code_mode_host` is never a table, in any layer or in effect — its
    ///   `enabled` could fall back to Codex's default, which is on — and
    ///   Glint's own layer reads it exactly `false`: the only guard against
    ///   model-written JavaScript once code mode is a `code_mode_only`
    ///   model's way to tools (run 707);
    /// - the effective `code_mode` is absent, `false`, or its table form
    ///   with `enabled` false, the list absent or exactly the act's, and no
    ///   other key;
    /// - `apps` holds only `_default`, in prompt mode, reviewed by the user —
    ///   any other key is an id, so it is counted and never read;
    /// - the top-level reviewer is the user, and the model's own
    ///   `request_user_input` tool is off where the config shows it;
    /// - every setting in effect comes from Glint's file or the act's flags.
    static func actConfig(_ result: JSONValue, configFile: URL, expectations: ActExpectations) -> CodexStop? {
        guard let config = result["config"], config.objectValue != nil else {
            return .cliChanged("config/read did not report the effective config")
        }
        guard config["web_search"]?.stringValue == "disabled" else {
            return .safety("web search is not disabled")
        }
        if let tools = config["tools"], !tools.isNull, let search = tools["web_search"], !search.isNull {
            return .safety("a web-search tool is configured")
        }
        if let servers = config["mcp_servers"], !servers.isNull, servers.objectValue?.isEmpty != true {
            return .safety("an MCP server is configured")
        }
        guard let layers = result["layers"]?.arrayValue else {
            return .cliChanged("config/read did not report its layers")
        }
        var foundGlints = false
        var session: [String: JSONValue]?
        for layer in layers {
            let source = layer["name"]
            guard let type = source?["type"]?.stringValue else {
                return .cliChanged("config/read reported a layer Glint cannot read")
            }
            if codeModeHost(in: layer["config"])?.objectValue != nil {
                return .safety("a config layer sets code_mode_host as a table")
            }
            switch type {
            case "user":
                guard let file = source?.text("file"), CodexPath.same(file, configFile) else {
                    return .safety("a user config other than Glint's is loaded")
                }
                guard codeModeHost(in: layer["config"]) == .bool(false) else {
                    return .safety("Glint's config.toml layer does not read code_mode_host = false")
                }
                foundGlints = true
            case "sessionFlags":
                guard session == nil else { return .cliChanged("config/read reported two session-flag layers") }
                guard let content = layer["config"], content.objectValue != nil else {
                    return .cliChanged("config/read reported a session-flag layer Glint cannot read")
                }
                session = dotted(content)
            case "system", "packagedDefaults":
                guard isEmptyLayer(layer["config"]) else {
                    return .safety("a \(CodexProtocol.word(type)) config layer adds settings to Glint's")
                }
            case "project":
                return .safety("a project config layer is loaded")
            case "mdm", "enterpriseManaged", "legacyManagedConfigTomlFromFile", "legacyManagedConfigTomlFromMdm":
                return .managed("a \(CodexProtocol.word(type)) config layer is loaded")
            default:
                guard layer["config"]?.objectValue?.isEmpty == true else {
                    return .cliChanged("a \(CodexProtocol.word(type)) config layer Glint does not know is loaded")
                }
            }
        }
        guard foundGlints else {
            return .safety("Glint's config.toml is not among the loaded layers")
        }
        guard let session else {
            return .safety("the act's session flags are not a config layer")
        }
        if let failure = sessionFlags(session, expected: expectations) { return failure }
        if let failure = codeMode(config, expected: expectations) { return failure }
        if let failure = actApps(config, origins: result["origins"]) { return failure }
        if let reviewer = config["approvals_reviewer"], !reviewer.isNull, reviewer.stringValue != "user" {
            return .safety("the top-level approvals reviewer is not the user")
        }
        if let tool = config["tools"]?["experimental_request_user_input"], !tool.isNull,
           tool["enabled"]?.boolValue != false
        {
            return .safety("the model's own request_user_input tool is not off")
        }
        guard let origins = result["origins"]?.objectValue, origins["web_search"] != nil else {
            return .cliChanged("config/read did not report where its settings came from")
        }
        for origin in origins.values {
            let type = origin["name"]?["type"]?.stringValue
            if type == "sessionFlags" { continue }
            guard type == "user", let file = origin["name"]?.text("file"), CodexPath.same(file, configFile) else {
                return .safety("a setting in effect comes from neither Glint's config.toml nor the act's flags")
            }
        }
        return nil
    }

    /// The session layer against the act's flags: the same keys, and each
    /// value as set. Key names are Glint's own words, so a missing one may
    /// be named; an extra one is only counted.
    private static func sessionFlags(_ session: [String: JSONValue], expected: ActExpectations) -> CodexStop? {
        let want = expected.dotted
        let extra = Set(session.keys).subtracting(want.keys)
        guard extra.isEmpty else {
            return .safety("the session-flag layer holds \(extra.count) settings Glint did not pass")
        }
        let missing = Set(want.keys).subtracting(session.keys).sorted()
        guard missing.isEmpty else {
            return .safety("the session-flag layer is missing Glint's \(missing.prefix(3).joined(separator: ", "))")
        }
        for flag in expected.sessionFlags {
            guard let got = session[flag.key] else { continue }
            let same: Bool = if ActExpectations.pathKeys.contains(flag.key), case let .string(folder) = flag.value {
                got.stringValue.map { CodexPath.same($0, URL(fileURLWithPath: folder, isDirectory: true)) } ?? false
            } else {
                got == flag.value.json
            }
            guard same else { return .safety("the session flag \(flag.key) does not read as Glint set it") }
        }
        return nil
    }

    /// `features.code_mode_host` in a config tree, or `nil`.
    static func codeModeHost(in tree: JSONValue?) -> JSONValue? {
        tree?["features"]?["code_mode_host"]
    }

    /// The effective config's code mode (run 707): `code_mode_host` absent or
    /// `false`, never a table; `code_mode` absent, `false`, or its table
    /// form — keys only `enabled` and the direct list, `enabled` false, the
    /// list absent on the discovery process and exactly the act's on the one
    /// that takes the turns.
    private static func codeMode(_ config: JSONValue, expected: ActExpectations) -> CodexStop? {
        if let host = codeModeHost(in: config), !host.isNull {
            if host.objectValue != nil { return .safety("the effective config sets code_mode_host as a table") }
            guard host == .bool(false) else { return .safety("the effective config does not read code_mode_host = false") }
        }
        guard let mode = config["features"]?["code_mode"], !mode.isNull, mode != .bool(false) else { return nil }
        guard let table = mode.objectValue, table["enabled"] == .bool(false) else {
            return .safety("the effective config does not read code_mode as off")
        }
        guard Set(table.keys).isSubset(of: CodexActWire.CodeMode.tableKeys) else {
            return .safety("the effective code_mode holds \(table.count) settings, more than Glint knows")
        }
        let list = table["direct_only_tool_namespaces"]
        let want = expected.namespaces.map { JSONValue.array($0.namespaces.map(JSONValue.string)) }
        guard list == want else {
            return .safety("the effective config's direct tool namespaces are not exactly the act's")
        }
        return nil
    }

    /// `apps` in an act: only `_default`, prompt mode, reviewed by the user.
    /// `config/read.apps` is experimental and a client without the
    /// experimental API may not be served it; absent, the origins say which
    /// `apps.` keys are in effect, and only `apps._default.` ones may be.
    /// Any other key is an id: counted, never read.
    private static func actApps(_ config: JSONValue, origins: JSONValue?) -> CodexStop? {
        if let apps = config["apps"], !apps.isNull {
            guard let members = apps.objectValue, members.count == 1, let entry = members["_default"] else {
                let count = apps.objectValue?.count ?? 0
                return .safety("the apps config holds \(count) keys, not exactly the default")
            }
            guard entry["default_tools_approval_mode"]?.stringValue == "prompt",
                  entry["approvals_reviewer"]?.stringValue == "user"
            else { return .safety("the default app policy is not prompt mode reviewed by the user") }
            return nil
        }
        let keys = origins?.objectValue.map { Array($0.keys) } ?? []
        let other = keys.filter { $0 == "apps" || ($0.hasPrefix("apps.") && !$0.hasPrefix("apps._default.")) }
        guard other.isEmpty else {
            return .safety("\(other.count) apps settings other than the default are in effect")
        }
        return nil
    }

    /// A layer's config as dotted keys: nested tables joined with `.`, an
    /// empty table kept as a key of its own.
    static func dotted(_ value: JSONValue, prefix: String = "") -> [String: JSONValue] {
        guard let members = value.objectValue else { return prefix.isEmpty ? [:] : [prefix: value] }
        var out: [String: JSONValue] = [:]
        for (key, member) in members {
            let path = prefix.isEmpty ? key : "\(prefix).\(key)"
            if let inner = member.objectValue, !inner.isEmpty {
                out.merge(dotted(member, prefix: path)) { first, _ in first }
            } else {
                out[path] = member
            }
        }
        return out
    }

    private static func isEmptyLayer(_ value: JSONValue?) -> Bool {
        guard let value else { return true }
        if value.isNull { return true }
        return value.objectValue?.isEmpty == true
    }

    // MARK: Features

    /// An act's feature rules: read mode's, built the same way, with
    /// `apps` and the two reviewed MCP flags turned on, the act's newer
    /// switch-offs added to what the config switches off, and what was
    /// learned read as the act reads it (`CodexLearned.validated(profile:
    /// .act)`: a flag naming an act word is left at Codex's default in an
    /// act, so it is not held to read mode's learned `false`).
    ///
    /// A new default-on flag the lists predate is learnable for that
    /// version — one respawn — never refused (`featureCheck`'s
    /// `.learnable`); one an act keeps at default is reported, not learned
    /// (`CodexLearn.keepsAtDefault`).
    static func actFeatureRules(forVersion learned: CodexLearned = .none, written: CodexLearned = .none,
                                everSwitchedOff: Set<String> = []) -> FeatureRules
    {
        let turnedOn = Set([CodexRecipe.appsFeature] + CodexRecipe.actSwitchedOnFeatures)
        let own = CodexRecipe.disabledFeatures.filter { !turnedOn.contains($0) }
        let learnedOff = learned.validated(profile: .act).features.filter { !turnedOn.contains($0) }
        let writtenOff = written.validated(profile: .act).features.filter { !turnedOn.contains($0) }
        // Run 707: code mode and the three namespace flags must be listed and
        // reported off — unlisted refuses as surely as on.
        let required = CodexRecipe.actRequiredListedOff.filter { !own.contains($0) }
        return FeatureRules(profile: .act, allowed: CodexRecipe.allowedEnabledFeatures.union(turnedOn),
                            reportedOff: own + required + learnedOff.filter { !own.contains($0) && !required.contains($0) },
                            writtenOff: Set(own + CodexRecipe.actSwitchedOffFeatures + writtenOff + learnedOff),
                            everSwitchedOff: everSwitchedOff.subtracting(turnedOn))
    }

    // MARK: The catalogue

    /// What `mcpServerStatus/list` said in an act.
    enum ActCatalogueCheck: Sendable, Equatable {
        case passed(CodexActCatalogue, CodexActApps.Split)
        case refused(CodexStop)
        case mustStop(CodexActMustStop)
    }

    /// `mcpServerStatus/list {threadId, detail: full}` — every page's
    /// entries — in an act: exactly `codex_apps`, connected, its catalogue
    /// read. Every tool must carry `_meta.connector_id`; one that does not
    /// is a must-stop for the whole act, never a tool quietly dropped (B1).
    /// Then `CodexActApps` splits the user's own apps from Codex's built-in
    /// ones (decision A), and the catalogue holds the user's own apps'
    /// tools only, each under its one trimmed connector name — so a call to
    /// a left-out app is not in it and ends the act at gate 0c. Names,
    /// annotations and input keys are kept; ids and links are dropped here.
    /// A tool declaring a file parameter is kept, marked, so gate 0a sees
    /// it. Resources are counted and never refuse (DC10).
    static func actCatalogue(_ servers: [JSONValue]) -> ActCatalogueCheck {
        guard servers.count == 1, let server = servers.first,
              server["name"]?.stringValue == CodexActWire.appsServer
        else {
            return .refused(.safety("the MCP servers are not exactly ChatGPT's apps (\(servers.count) listed)"))
        }
        if let status = server["runtimeStatus"], !status.isNull, status.stringValue != "connected" {
            return .refused(.safety("ChatGPT's apps are not connected"))
        }
        if let error = server["toolsError"], !error.isNull {
            return .refused(.safety("ChatGPT's apps did not list their tools"))
        }
        guard let listed = server["tools"]?.objectValue else {
            return .refused(.cliChanged("mcpServerStatus/list did not report the apps' tools"))
        }
        let split: CodexActApps.Split
        switch CodexActApps.split(tools: listed, toolListMeta: server[CodexActWire.CatalogueSignal.toolListMeta]) {
        case .connectorless: return .mustStop(.connectorlessTool)
        case let .split(value): split = value
        }
        var tools: [String: CodexActCatalogue.Tool] = [:]
        for (key, tool) in listed {
            guard let connection = split.connectionOf[key], let meta = tool["_meta"] else { continue }
            let annotations = tool["annotations"]
            let properties = tool["inputSchema"]?["properties"]?.objectValue ?? [:]
            tools[key] = CodexActCatalogue.Tool(
                name: key, connection: connection,
                readOnlyHint: annotations?["readOnlyHint"]?.boolValue,
                destructiveHint: annotations?["destructiveHint"]?.boolValue,
                inputKeys: Set(properties.keys), fileParams: fileParams(meta: meta, properties: properties)
            )
        }
        return .passed(CodexActCatalogue(
            tools: tools, resources: server["resources"]?.arrayValue?.count ?? 0,
            resourceTemplates: server["resourceTemplates"]?.arrayValue?.count ?? 0,
            toolListMetaDigest: CodexActCatalogue.digest(ofToolListMeta: server[CodexActWire.CatalogueSignal.toolListMeta])
        ), split)
    }

    /// The parameters a tool would fill from a local file (report.md A1,
    /// rust-v0.172.0 core/src/mcp_openai_file.rs): those `_meta` lists, and
    /// those whose description begins with Codex's marker sentence. A
    /// `_meta` list Glint cannot read marks every input key: the gate then
    /// refuses any call to the tool that fills one.
    static func fileParams(meta: JSONValue, properties: [String: JSONValue]) -> Set<String> {
        var marked: Set<String> = []
        switch meta[CodexActWire.FileParams.metaKey] {
        case nil, .null?:
            break
        case let .string(name)?:
            marked.insert(name)
        case let .array(names)? where names.allSatisfy({ $0.stringValue != nil }):
            marked.formUnion(names.compactMap(\.stringValue))
        default:
            marked.formUnion(properties.keys)
        }
        for (name, schema) in properties {
            let description = schema["description"]?.stringValue?.trimmingCharacters(in: .whitespacesAndNewlines)
            if description?.hasPrefix(CodexActWire.FileParams.descriptionMarker) == true { marked.insert(name) }
        }
        return marked
    }

    // MARK: The whole act pre-flight

    /// Every answer an act's pre-flight read, in the order it asks them.
    struct ActAnswers: Sendable, Equatable {
        var initialize: JSONValue
        var requirements: JSONValue
        var config: JSONValue
        var skills: JSONValue
        var hooks: JSONValue
        var plugins: JSONValue
        var account: JSONValue
        var threadStart: JSONValue
        /// `experimentalFeature/list`: every page's entries.
        var features: [JSONValue]
        /// `mcpServerStatus/list`: every page's entries.
        var servers: [JSONValue]
    }

    /// What passed: frozen for the act (D10, B1).
    struct ActPass: Sendable, Equatable {
        /// The user's own apps' tools only (decision A).
        let catalogue: CodexActCatalogue
        let plan: CodexActPlan
        let thread: StartedThread
        let features: FeatureCheck
        /// The listing split into the user's own apps and the rest, with the
        /// direct namespaces and the start's signature. No id.
        let apps: CodexActApps.Split
    }

    /// Where an act may run, and what it was spawned with.
    struct ActSetting: Sendable, Equatable {
        let paths: CodexRecipe.Paths
        let expectations: ActExpectations
        /// The feature rules for the version, built with
        /// `actFeatureRules(forVersion:written:everSwitchedOff:)`.
        let rules: FeatureRules
        /// Every skill the written config switches off by name.
        let switchedOffSkills: Set<String>
    }

    /// The act pre-flight over its answers, in order; the first failure
    /// wins. A learnable flag or skill is learned only when nothing else
    /// failed, as in read mode.
    static func act(_ answers: ActAnswers, setting: ActSetting) -> CodexActPreflightOutcome {
        let paths = setting.paths
        if let stop = initialize(answers.initialize, codexHome: paths.codexHome) { return .refuse(stop) }
        if let stop = requirements(answers.requirements) { return .refuse(stop) }
        if let stop = config(answers.config, configFile: paths.configFile, profile: .act(setting.expectations)) {
            return .refuse(stop)
        }
        var learnableSkills: [String] = []
        switch skillCheck(answers.skills, cwd: paths.workingDirectory, codexHome: paths.codexHome,
                          switchedOff: setting.switchedOffSkills)
        {
        case .passed: break
        case let .learnable(names): learnableSkills = names
        case let .refused(reason): return .refuse(.cliChanged(reason))
        }
        if let stop = hooks(answers.hooks, cwd: paths.workingDirectory) { return .refuse(stop) }
        if let stop = plugins(answers.plugins) { return .refuse(stop) }
        let plan: CodexActPlan
        switch account(answers.account) {
        case let .signedIn(account): plan = CodexActPlan.of(planType: account.plan)
        case .notSignedIn: return .refuse(.safety("Codex is not signed in to ChatGPT"))
        case let .notSubscription(type):
            return .refuse(.safety("Codex is signed in without a ChatGPT subscription (\(CodexProtocol.word(type)))"))
        case .unreadable: return .refuse(.cliChanged("account/read did not report the account"))
        }
        let thread: StartedThread
        switch threadStart(answers.threadStart, cwd: paths.workingDirectory, model: nil) {
        case let .success(started): thread = started
        case let .failure(failure): return .refuse(failure.stop)
        }
        let features = featureCheck(answers.features, rules: setting.rules)
        var learnableFeatures: [String] = []
        switch features.outcome {
        case .passed: break
        case let .learnable(names): learnableFeatures = names
        case let .refused(reason): return .refuse(.cliChanged(reason))
        }
        // The act turned `apps` on; a server that does not say so is not
        // running the act Glint spawned.
        guard answers.features.contains(where: {
            $0.text("name") == CodexRecipe.appsFeature && $0["enabled"]?.boolValue == true
        }) else { return .refuse(.cliChanged("experimentalFeature/list did not report apps on")) }
        let catalogue: CodexActCatalogue
        let apps: CodexActApps.Split
        switch actCatalogue(answers.servers) {
        case let .passed(passed, split):
            catalogue = passed
            apps = split
        case let .refused(stop): return .refuse(stop)
        case let .mustStop(reason): return .mustStop(reason)
        }
        let learnable = CodexLearned(features: learnableFeatures, skills: learnableSkills)
        guard learnable.isEmpty else { return .learnable(learnable) }
        return .pass(ActPass(catalogue: catalogue, plan: plan, thread: thread, features: features, apps: apps))
    }
}

/// What an act's pre-flight comes to (lane X0's own enum; X1 maps it).
enum CodexActPreflightOutcome: Sendable, Equatable {
    /// Every check passed: the catalogue, the plan and the thread, frozen.
    case pass(CodexPreflight.ActPass)
    /// Refused in read mode's words (`CodexStop`): nothing of the user's is
    /// sent, and acting is not paused.
    case refuse(CodexStop)
    /// A shape only a changed Codex produces: the act ends and acting with
    /// ChatGPT pauses for this Codex version (D11).
    case mustStop(CodexActMustStop)
    /// Fails only because of flags or bundled skills a learn may switch
    /// off: switched off for this version, then one respawn and the same
    /// checks again.
    case learnable(CodexLearned)
}
