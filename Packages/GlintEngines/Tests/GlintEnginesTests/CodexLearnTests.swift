//  CodexLearnTests.swift — the learn rule as values: what is switched off,
//  what never is, the feature and skill checks it reads, the store, and the
//  reviewed 0.172.0 table held to all of it (the owner's rule of 2026-11-26,
//  O1 and O2 a–d).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

private func fixtureFeatures() throws -> [JSONValue] {
    let result = try #require(CodexWireFixtures.result(for: "experimentalFeature/list", [:]))
    return result["data"]?.arrayValue ?? []
}

/// The 0.155.1 fixture with every flag of `shape` on by default, the config
/// switching off `off`.
private func later(_ shape: CodexVersionShape = .codex0172, off: Set<String> = []) throws -> [JSONValue] {
    var data = try fixtureFeatures()
    func put(_ name: String, stage: String, enabled: Bool, defaultEnabled: Bool = true) {
        let entry: JSONValue = ["name": .string(name), "stage": .string(stage), "enabled": .bool(enabled),
                                "defaultEnabled": .bool(defaultEnabled)]
        if let index = data.firstIndex(where: { $0["name"]?.stringValue == name }) {
            data[index] = entry
        } else {
            data.append(entry)
        }
    }
    for flag in shape.flags {
        put(flag.name, stage: flag.stage, enabled: !(off.contains(flag.name) && flag.stage != "removed"))
    }
    for name in shape.removedEnabled { put(name, stage: "removed", enabled: true) }
    return data
}

private func entry(_ name: String, enabled: Bool, stage: String = "stable", defaultEnabled: Bool = true) -> JSONValue {
    ["name": .string(name), "enabled": .bool(enabled), "stage": .string(stage), "defaultEnabled": .bool(defaultEnabled)]
}

@Suite("codex learn: the rule")
struct CodexLearnRuleTests {
    @Test("a learnable name is the CLI's word and nothing else: [a-z0-9_]{1,64} for a flag, [a-z0-9-] for a skill")
    func names() {
        #expect(CodexLearn.isFeatureName("cli_daybreak"))
        #expect(CodexLearn.isFeatureName("mcp_2026_07_28"))
        #expect(CodexLearn.isFeatureName(String(repeating: "a", count: 64)))
        for bad in ["", String(repeating: "a", count: 65), "Cli_Daybreak", "cli-daybreak", "a b", "a=false",
                    "a.b", "[mcp_servers]", "a\nb", "é", "a\"b"]
        {
            #expect(!CodexLearn.isFeatureName(bad), "\(bad)")
        }
        #expect(CodexLearn.isSkillName("create-statusline"))
        for bad in ["", "-x", "a_b", "A", "a/b", "../x", "a\"b", String(repeating: "a", count: 65)] {
            #expect(!CodexLearn.isSkillName(bad), "\(bad)")
        }
    }

    @Test("never switched off: the reviewed list and every protection word; in an act also mcp, app, connector, tool_call, oauth")
    func neverSwitchedOff() {
        for name in CodexLearn.keptAtDefault {
            #expect(CodexLearn.keepsAtDefault(name, profile: .read), "\(name)")
            #expect(!CodexLearn.mayLearnOff(name, profile: .read), "\(name)")
        }
        for word in CodexLearn.protectionWords {
            let name = "new_\(word)_thing"
            #expect(CodexLearn.keepsAtDefault(name, profile: .read), "\(name)")
            #expect(!CodexLearn.mayLearnOff(name, profile: .read), "\(name)")
            #expect(!CodexLearn.mayLearnOff(name, profile: .act), "\(name)")
        }
        for word in CodexLearn.actOnlyWords {
            let name = "new_\(word)_thing"
            #expect(CodexLearn.mayLearnOff(name, profile: .read), "\(name): read mode switches it off")
            #expect(CodexLearn.keepsAtDefault(name, profile: .act), "\(name)")
            #expect(!CodexLearn.mayLearnOff(name, profile: .act), "\(name)")
        }
        for name in CodexLearn.actEnabledFeatures {
            #expect(!CodexLearn.mayLearnOff(name, profile: .act), "\(name): an act turns it on")
        }
        // Glint's own lists are never a learned name: it writes, allows or
        // turns them on already.
        for name in CodexRecipe.disabledFeatures + CodexRecipe.enabledFeatures
            + Array(CodexRecipe.allowedEnabledFeatures) + Array(CodexRecipe.removedFeaturesKnownEnabled)
        {
            #expect(!CodexLearn.mayLearnOff(name, profile: .read), "\(name)")
        }
        #expect(CodexLearn.mayLearnOff("cli_daybreak", profile: .read))
        #expect(CodexLearn.mayLearnOff("cli_daybreak", profile: .act))
    }

    @Test("a learned set read back keeps only what may be written, sorted and unique")
    func validated() {
        let raw = CodexLearned(features: ["cli_daybreak", "write_stdin_approval", "cli_daybreak", "Bad", "apps",
                                          "mcp_lazy_stdio_startup"],
                               skills: ["create-statusline", "imagegen", "-x", "create-statusline"])
        #expect(raw.validated(profile: .read) == CodexLearned(features: ["cli_daybreak", "mcp_lazy_stdio_startup"],
                                                              skills: ["create-statusline"]))
        #expect(raw.validated(profile: .act).features == ["cli_daybreak"])
    }
}

@Suite("codex learn: the reviewed 0.172.0 table")
struct CodexLearnTableTests {
    @Test("the table's lists are the code's")
    func lists() throws {
        let table = try CodexVersionShape.table("0.172.0")
        let rules = try #require(table["rules"])
        #expect(Set(rules["keepAtDefault"]?.arrayValue?.compactMap(\.stringValue) ?? []) == CodexLearn.keptAtDefault)
        #expect(rules["protectionWords"]?.arrayValue?.compactMap(\.stringValue) == CodexLearn.protectionWords)
        #expect(rules["actOnlyWords"]?.arrayValue?.compactMap(\.stringValue) == CodexLearn.actOnlyWords)
    }

    @Test("every verdict in the table is the rule's, in read mode and in an act")
    func verdicts() throws {
        let table = try CodexVersionShape.table("0.172.0")
        let flags = try #require(table["flags"]?.arrayValue)
        #expect(flags.count == 29, "OWNER-CHECKS 702's 29")
        func verdict(_ name: String, _ stage: String, _ profile: CodexLearn.Profile) -> String {
            if stage == "removed" { return "removedStage" }
            if CodexLearn.keepsAtDefault(name, profile: profile) { return "keepAtDefault" }
            return CodexLearn.mayLearnOff(name, profile: profile) ? "switchOff" : "refused"
        }
        var counts: [String: Int] = [:]
        for flag in flags {
            let name = try #require(flag.text("name"))
            let stage = try #require(flag.text("stage"))
            #expect(flag.text("read") == verdict(name, stage, .read), "\(name)")
            #expect(flag.text("act") == verdict(name, stage, .act), "\(name)")
            counts[verdict(name, stage, .read), default: 0] += 1
        }
        #expect(counts == ["switchOff": 21, "keepAtDefault": 6, "removedStage": 2], "the design's §5.2 count")
    }

    @Test("on the 0.172.0 shape, read mode's check fails only on the 21 it may switch off, and passes once they are")
    func theShape() throws {
        let table = try CodexVersionShape.table("0.172.0")
        let switchOff = (table["flags"]?.arrayValue ?? []).filter { $0.text("read") == "switchOff" }
            .compactMap { $0.text("name") }.sorted()
        let kept = (table["flags"]?.arrayValue ?? []).filter { $0.text("read") == "keepAtDefault" }
            .compactMap { $0.text("name") }.sorted()

        let before = CodexPreflight.featureCheck(try later())
        #expect(before.outcome == .learnable(switchOff))
        #expect(before.keptAtDefault == kept)
        #expect(before.removedByStage == ["realtime_conversation", "worktrees"])
        // The one-shot wrapper still refuses, naming them: no learn ran.
        #expect(CodexPreflight.features(try later())?.hasPrefix("a Codex feature Glint does not allow is enabled (") == true)

        let learned = CodexLearned(features: switchOff)
        let after = CodexPreflight.featureCheck(try later(off: Set(switchOff)),
                                                rules: .read(forVersion: learned, written: learned))
        #expect(after.outcome == .passed)
        #expect(after.keptAtDefault == kept, "still on, still reported")
    }
}

@Suite("codex learn: the feature check")
struct CodexLearnFeatureCheckTests {
    @Test("learnable only when that is the whole failure")
    func onlyLearnable() throws {
        let base = try fixtureFeatures()
        #expect(CodexPreflight.featureCheck(base + [entry("brand_new", enabled: true)]).outcome == .learnable(["brand_new"]))
        // With a name no learn may write: refused, naming both.
        #expect(CodexPreflight.featureCheck(base + [entry("brand_new", enabled: true), entry("Odd", enabled: true)])
            .outcome == .refused("a Codex feature Glint does not allow is enabled (Odd, brand_new)"))
        // With a flag Glint switches off reported on: refused.
        let viewImageOn = base.map { $0["name"]?.stringValue == "view_image" ? $0.with("enabled", true) : $0 }
        #expect(CodexPreflight.featureCheck(viewImageOn + [entry("brand_new", enabled: true)]).outcome
            == .refused("a Codex feature Glint does not allow is enabled (brand_new, view_image)"))
        // With a switched-off flag not reported: refused, naming the
        // learnable one as before a learn existed.
        let noViewImage = base.filter { $0["name"]?.stringValue != "view_image" }
        #expect(CodexPreflight.featureCheck(noViewImage + [entry("brand_new", enabled: true)]).outcome
            == .refused("a Codex feature Glint does not allow is enabled (brand_new)"))
    }

    @Test("a flag already switched off and still reported on is refused, never learned again")
    func stuckOn() throws {
        let learned = CodexLearned(features: ["brand_new"])
        let entries = try fixtureFeatures() + [entry("brand_new", enabled: true)]
        #expect(CodexPreflight.featureCheck(entries, rules: .read(forVersion: learned, written: learned)).outcome
            == .refused("a Codex feature Glint does not allow is enabled (brand_new)"))
        // Learned on another version, written into this spawn's config, and
        // on here: the switch does not work on this one either.
        #expect(CodexPreflight.featureCheck(entries, rules: .read(written: learned)).outcome
            == .refused("a Codex feature Glint does not allow is enabled (brand_new)"))
    }

    @Test("every flag learned for the version must be reported off")
    func learnedMustBeReported() throws {
        let learned = CodexLearned(features: ["brand_new"])
        let rules = CodexPreflight.FeatureRules.read(forVersion: learned, written: learned)
        #expect(CodexPreflight.featureCheck(try fixtureFeatures(), rules: rules).outcome == .refused(
            "experimentalFeature/list did not report every feature Glint switches off as off (brand_new)"))
        #expect(CodexPreflight.featureCheck(try fixtureFeatures() + [entry("brand_new", enabled: false)], rules: rules)
            .outcome == .passed)
        // Learned for another version only: not required here.
        #expect(CodexPreflight.featureCheck(try fixtureFeatures(), rules: .read(written: learned)).outcome == .passed)
    }

    @Test("a protection word is left at Codex's default, allowed and reported; an act's words only in an act")
    func keptAtDefault() throws {
        let base = try fixtureFeatures()
        let check = CodexPreflight.featureCheck(base + [entry("auto_approve_shell", enabled: true)])
        #expect(check.outcome == .passed)
        #expect(check.keptAtDefault == ["auto_approve_shell"])
        let act = CodexPreflight.FeatureRules(profile: .act, allowed: CodexRecipe.allowedEnabledFeatures,
                                              reportedOff: CodexRecipe.disabledFeatures,
                                              writtenOff: Set(CodexRecipe.disabledFeatures), everSwitchedOff: [])
        #expect(CodexPreflight.featureCheck(base + [entry("mcp_lazy_stdio_startup", enabled: true)]).outcome
            == .learnable(["mcp_lazy_stdio_startup"]))
        let inAnAct = CodexPreflight.featureCheck(base + [entry("mcp_lazy_stdio_startup", enabled: true)], rules: act)
        #expect(inAnAct.outcome == .passed)
        #expect(inAnAct.keptAtDefault == ["mcp_lazy_stdio_startup"])
    }

    @Test("a flag Glint ever switched off, reported at stage removed and on or on by default, stops answers")
    func permanent() throws {
        let base = try fixtureFeatures()
        let rules = CodexPreflight.FeatureRules.read(everSwitchedOff: ["cli_daybreak"])
        let sentence = "a feature Glint switches off has become permanent in this Codex (cli_daybreak)"
        #expect(CodexPreflight.featureCheck(base + [entry("cli_daybreak", enabled: true, stage: "removed")],
                                            rules: rules).outcome == .refused(sentence))
        // Reported off, but on by default: Glint's `false` no longer means anything.
        #expect(CodexPreflight.featureCheck(base + [entry("cli_daybreak", enabled: false, stage: "removed")],
                                            rules: rules).outcome == .refused(sentence))
        // Retired off: off and off by default. Nothing to stop for.
        #expect(CodexPreflight.featureCheck(base + [entry("cli_daybreak", enabled: false, stage: "removed",
                                                          defaultEnabled: false)], rules: rules).outcome == .passed)
        // One Glint never switched off is allowed by its stage (XR-3).
        #expect(CodexPreflight.featureCheck(base + [entry("cli_daybreak", enabled: true, stage: "removed")]).outcome
            == .passed)
        // One of Glint's own lists counts too.
        let viewImageRemoved = base.map { $0["name"]?.stringValue == "view_image" ? $0.with("stage", "removed") : $0 }
        #expect(CodexPreflight.featureCheck(viewImageRemoved).outcome
            == .refused("a feature Glint switches off has become permanent in this Codex (view_image)"))
    }
}

@Suite("codex learn: the skill check")
struct CodexLearnSkillCheckTests {
    static let home = URL(fileURLWithPath: "/tmp/glint-learn-home")
    static let cwd = URL(fileURLWithPath: "/tmp/glint-learn-cwd")

    private func answer(_ skills: [JSONValue]) -> JSONValue {
        ["data": [["cwd": .string(Self.cwd.path), "errors": [], "skills": .array(skills)]]]
    }

    private func bundled(_ name: String, enabled: Bool = true) -> JSONValue {
        ["name": .string(name), "enabled": .bool(enabled), "scope": "system", "pluginId": nil,
         "path": .string(Self.home.path + "/skills/.system/\(name)/SKILL.md"), "description": "d"]
    }

    @Test("a bundled skill Glint's list predates is learnable; nothing else is")
    func learnable() {
        func check(_ skills: [JSONValue], home: URL? = CodexLearnSkillCheckTests.home,
                   off: Set<String> = Set(CodexRecipe.disabledSkills))
            -> CodexPreflight.SkillCheck
        {
            CodexPreflight.skillCheck(answer(skills), cwd: Self.cwd, codexHome: home, switchedOff: off)
        }
        #expect(check([bundled("imagegen", enabled: false)]) == .passed)
        #expect(check([bundled("create-statusline"), bundled("imagegen", enabled: false)])
            == .learnable(["create-statusline"]))
        let refused = CodexPreflight.SkillCheck.refused("a Codex skill is enabled")
        // A skill of the user's.
        #expect(check([bundled("create-statusline").with("scope", "user")]) == refused)
        // Bundled by scope, somewhere else on disk.
        #expect(check([bundled("create-statusline").with("path", "/Users/tester/.agents/skills/x/SKILL.md")]) == refused)
        // At another skill's path.
        #expect(check([bundled("create-statusline").with("path", .string(Self.home.path + "/skills/.system/other/SKILL.md"))])
            == refused)
        // A plugin's.
        #expect(check([bundled("create-statusline").with("pluginId", "p")]) == refused)
        // One the config already switches off: the switch did not work.
        #expect(check([bundled("imagegen")]) == refused)
        #expect(check([bundled("create-statusline")], off: ["create-statusline"]) == refused)
        // A name no learn may write.
        #expect(check([bundled("Create_Statusline")]) == refused)
        // With any one of these beside a learnable one: refused.
        #expect(check([bundled("create-statusline"), bundled("x").with("scope", "user")]) == refused)
        // Not asked for a learn.
        #expect(check([bundled("create-statusline")], home: nil) == refused)
        #expect(CodexPreflight.skills(answer([bundled("create-statusline")]), cwd: Self.cwd)
            == "a Codex skill is enabled")
    }
}

@Suite("codex learn: the store")
struct CodexLearnStoreTests {
    @Test("in memory: per version, checked again, and every flag ever learned kept")
    func inMemory() {
        let store = InMemoryCodexLearnStore()
        store.record(CodexLearned(features: ["cli_daybreak", "write_stdin_approval"], skills: ["create-statusline"]),
                     forCLIVersion: "0.172.0")
        store.record(CodexLearned(features: ["tui_workspace"]), forCLIVersion: "0.173.0")
        store.record(CodexLearned(features: ["ignored"]), forCLIVersion: "not a version")
        #expect(store.learned(forCLIVersion: "0.172.0")
            == CodexLearned(features: ["cli_daybreak"], skills: ["create-statusline"]))
        #expect(store.allLearned() == CodexLearned(features: ["cli_daybreak", "tui_workspace"], skills: ["create-statusline"]))
        #expect(store.everSwitchedOff() == ["cli_daybreak", "tui_workspace"])
        #expect(store.learned(forCLIVersion: "0.171.0") == .none)
    }

    @Test("UserDefaults: survives a new store, and a forged value is dropped on read-back")
    func userDefaults() throws {
        // A fixed suite (`withScratchDefaults`): one named afresh each run
        // left a plist behind every time (`TestDefaultsGrepTests` [UI]).
        try withScratchDefaults("codexLearnStore") { defaults in
            UserDefaultsCodexLearnStore(defaults: defaults)
                .record(CodexLearned(features: ["cli_daybreak"], skills: ["create-statusline"]), forCLIVersion: "0.172.0")
            let again = UserDefaultsCodexLearnStore(defaults: defaults)
            #expect(again.learned(forCLIVersion: "0.172.0")
                == CodexLearned(features: ["cli_daybreak"], skills: ["create-statusline"]))
            #expect(again.everSwitchedOff() == ["cli_daybreak"])

            // Something else wrote the keys: only what the rule allows comes back.
            defaults.set(["0.172.0": ["features": ["cli_daybreak", "write_stdin_approval", "x = 1\n[mcp]"],
                                      "skills": ["../evil", "create-statusline"]],
                          "evil key": ["features": ["tui_workspace"]]],
                         forKey: UserDefaultsCodexLearnStore.learnedKey)
            defaults.set(["cli_daybreak", "Bad Name"], forKey: UserDefaultsCodexLearnStore.everKey)
            #expect(again.allLearned() == CodexLearned(features: ["cli_daybreak"], skills: ["create-statusline"]))
            #expect(again.everSwitchedOff() == ["cli_daybreak"])

            // The ever-switched-off set outlives the per-version map.
            defaults.removeObject(forKey: UserDefaultsCodexLearnStore.learnedKey)
            #expect(again.allLearned() == .none)
            #expect(again.everSwitchedOff() == ["cli_daybreak"])
            #expect(UserDefaultsCodexLearnStore.learnedKey == "engines.chatgpt.learned")
            #expect(UserDefaultsCodexLearnStore.everKey == "engines.chatgpt.everSwitchedOff")
        }
    }
}
