//  CodexVersionShape.swift — a later Codex, as the reviewed table records it,
//  for the fakes.
//
//  `CodexWireFixtures` are 0.155.1's answers. A later Codex differs in what
//  it turns on by default: 0.172.0 turned on 29 flags and seeded one skill
//  Glint's 0.155.1 lists did not know, and dropped one it did (OWNER-CHECKS
//  702). This reads that difference from `Tools/fixtures/codex-features/
//  <version>.json` — the table the learn rule is reviewed against — so the
//  in-memory fake answers the way that version would by its source: a flag
//  on unless Glint's own `config.toml` sets it `false` (a removed one stays
//  on whatever the config says), a bundled skill on unless the config names
//  it off. Whether `[skills.bundled] enabled = false` alone hides a seeded
//  skill is not measured (the owner's probe, O13 2), so the fakes take the
//  worse case: it does not, and only the skill's own entry switches it off.
//
//  `Tools/fake-codex.sh`'s `codex-0.172.0` modes read the same table the
//  same way.

import Foundation
import GlintCore
@testable import GlintEngines

struct CodexVersionShape: Sendable {
    struct Flag: Sendable, Equatable {
        let name: String
        let stage: String
    }

    let cliVersion: String
    /// The flags the table lists, each on by default.
    let flags: [Flag]
    /// Removed flags the server reports enabled.
    let removedEnabled: [String]
    /// Bundled skills it seeds that 0.155.1 did not.
    let newSkills: [String]
    /// Bundled skills 0.155.1 seeded and it no longer does.
    let goneSkills: [String]
    /// Reported on whatever the config says: a switch that does not work.
    var stuckOn: Set<String> = []
    /// Reported at stage `removed`, enabled: a flag that became permanent.
    var graduated: Set<String> = []
    /// A skill of the user's own, enabled.
    var userSkill = false
    /// Bundled skills it seeds from the second `skills/list` on: one that
    /// appears on a live server after the pre-flight.
    var lateSkills: [String] = []

    /// The table for `version`, as committed.
    static func table(_ version: String) throws -> JSONValue {
        let url = LocalCaptures.fixturesDirectory.appending(path: "codex-features").appending(path: "\(version).json")
        let text = try String(contentsOf: url, encoding: .utf8)
        guard let value = JSONValue(parsing: text) else { throw CocoaError(.fileReadCorruptFile) }
        return value
    }

    static func load(_ version: String) -> CodexVersionShape {
        let table = (try? table(version)) ?? [:]
        let flags = (table["flags"]?.arrayValue ?? []).compactMap { entry -> Flag? in
            guard let name = entry.text("name"), let stage = entry.text("stage") else { return nil }
            return Flag(name: name, stage: stage)
        }
        return CodexVersionShape(
            cliVersion: version, flags: flags,
            removedEnabled: (table["removedStageEnabled"]?.arrayValue ?? []).compactMap { $0.text("name") },
            newSkills: (table["skills"]?.arrayValue ?? []).compactMap { $0.text("name") },
            goneSkills: (table["skillsGone"]?.arrayValue ?? []).compactMap(\.stringValue)
        )
    }

    static let codex0172 = load("0.172.0")
}

/// What Glint's `config.toml` sets in `[features]` and which skills it names
/// off, read line by line — the only two tables the fakes need, in the only
/// form `CodexRecipe.configTOML` writes them.
struct WrittenCodexConfig: Sendable, Equatable {
    var features: [String: Bool] = [:]
    var skillsOff: Set<String> = []
    var bundledOff = false

    static func read(codexHome: String) -> WrittenCodexConfig {
        let path = (codexHome as NSString).appendingPathComponent("config.toml")
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return WrittenCodexConfig() }
        return parse(text)
    }

    static func parse(_ text: String) -> WrittenCodexConfig {
        var config = WrittenCodexConfig()
        var table = ""
        var skillName: String?
        for raw in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") {
                table = line
                skillName = nil
                continue
            }
            let parts = line.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard parts.count == 2 else { continue }
            switch table {
            case "[features]":
                config.features[parts[0]] = parts[1] == "true"
            case "[skills.bundled]" where parts[0] == "enabled":
                config.bundledOff = parts[1] == "false"
            case "[[skills.config]]":
                if parts[0] == "name" { skillName = parts[1].trimmingCharacters(in: CharacterSet(charactersIn: "\"")) }
                if parts[0] == "enabled", parts[1] == "false", let skillName { config.skillsOff.insert(skillName) }
            default:
                break
            }
        }
        return config
    }
}
