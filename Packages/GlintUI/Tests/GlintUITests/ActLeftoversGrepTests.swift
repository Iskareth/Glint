//  ActLeftoversGrepTests.swift — what App must run of the act process's
//  fixes (M8 review lane P), held by reading App's source: the rules are
//  GlintEngines' and GlintCore's tested values (`ActTarget(binding:)`,
//  `ActDiscoveryOutcome.recipeLists`, `ActBinding.withRecipeLists`,
//  `ActSession.sweepLeftovers`), and these check that App asks them.
//
//  Comment lines are skipped (`codeLines`, from `AppSplitGrepTests`).

import Foundation
import Testing

private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

private func source(_ path: String) throws -> [String] {
    let lines = codeLines(of: try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8))
    #expect(lines.count > 10, "\(path) was not read")
    return lines
}

/// The lines from the one containing `signature` to the next declaration at
/// its indent.
private func body(of signature: String, in lines: [String]) -> [String] {
    guard let start = lines.firstIndex(where: { $0.contains(signature) }) else { return [] }
    let indent = lines[start].prefix { $0 == " " }.count
    var out: [String] = [lines[start]]
    for line in lines[(start + 1)...] {
        let lineIndent = line.prefix { $0 == " " }.count
        if lineIndent == indent, line.trimmingCharacters(in: .whitespaces).hasPrefix("}") {
            out.append(line)
            break
        }
        out.append(line)
    }
    return out
}

@Suite("The act process's fixes in App")
struct ActLeftoversGrepTests {
    static let wiring = "App/Wiring/ActWiring.swift"
    static let connect = "App/Wiring/ActWiring+Connect.swift"

    /// PROCESS-1: an act's target is made from the binding, lists and all —
    /// never from its parts, which leave the lists out.
    @Test func anActsTargetCarriesTheBindingsLists() throws {
        let begin = body(of: "func begin(action: Action, binding: ActBinding", in: try source(Self.wiring))
        #expect(begin.contains { $0.contains("try? ActTarget(binding: binding)") }, "\(begin)")
        let made = try source(Self.wiring).filter { $0.contains("ActTarget(") }
        #expect(made.allSatisfy { $0.contains("ActTarget(binding:") }, "\(made)")
        // The one other: learn's, which names the tool alone, and its lists.
        let learn = try source(Self.connect).filter { $0.contains("ActTarget(") }
        #expect(learn.count == 1 && learn.allSatisfy { $0.contains("ActTarget(serverName: connector.name") }, "\(learn)")
    }

    /// PROCESS-1: the connect flow keeps its discovery, a learn's target
    /// carries its lists, and the save writes them with the binding.
    @Test func theConnectFlowKeepsItsDiscoverysLists() throws {
        let lines = try source(Self.connect)
        let begin = body(of: "func beginConnecting()", in: lines)
        #expect(begin.contains { $0.contains("discovered = outcome") }, "\(begin)")
        let learn = body(of: "func learnFields()", in: lines)
        #expect(learn.contains { $0.contains("discovered?.recipeLists(serverName: connector.name") }, "\(learn)")
        #expect(learn.contains { $0.contains("otherServers: lists?.otherServers") && $0.contains("lists?.otherTools") },
                "\(learn)")
        let save = body(of: "func saveBinding()", in: lines)
        let listed = save.firstIndex { $0.contains("binding.withRecipeLists(") }
        let written = save.firstIndex { $0.contains("host.actions.addBound(title: title, binding: binding)") }
        #expect(save.contains { $0.contains("discovered?.recipeLists(serverName: binding.serverName") }, "\(save)")
        #expect((listed ?? .max) < (written ?? .min), "the lists are not kept before the write")
    }

    /// PROCESS-5: a learn whose example call may have run, and left
    /// something on disk, raises the note an act's `.spilled` raises.
    @Test func aLearnThatLeftSomethingSaysSo() throws {
        let learn = body(of: "func learnFields()", in: try source(Self.connect))
        #expect(learn.contains { $0.contains("case let .violation(_, spilled, ranUnasked):") }, "\(learn)")
        #expect(learn.contains { $0.contains("if spilled { noteLeftOnDisk() }") }, "\(learn)")
        let note = body(of: "func noteLeftOnDisk()", in: try source(Self.wiring))
        #expect(note.contains { $0.contains("note(.spilled)") }, "\(note)")
    }

    /// PROCESS-6: the launch sweeps, and says what it would not remove.
    @Test func theLaunchSweepsWhatACrashLeft() throws {
        let launch = body(of: "func launch()", in: try source(Self.wiring))
        #expect(launch.contains { $0.contains("await session.sweepLeftovers() == .kept") && $0.contains("noteLeftOnDisk()") },
                "\(launch)")
        let delegate = try source("App/AppDelegate.swift")
        #expect(delegate.contains { $0.trimmingCharacters(in: .whitespaces) == "coordinator.act.launch()" })
    }

    /// The typed design is gone (the owner's block of 2026-11-12), from App and
    /// from every package's sources: no marker, no classifier, no remembered
    /// place, no narrow Always allow rule, no typed request, start, scope or
    /// message, and no refusal for want of a place. Tests may still name the
    /// marker as data — that it is no longer special is what they check.
    @Test func noTypedDesignRemains() throws {
        let gone = ["GLINT-FILLS-THIS", "ActProposal.marker", "ActProposal.classify", "ActPlaceStore",
                    "ActAllowRuleStore", "ActAllowRule", "ActPlace(", "ActPlaces", "startTyped", "runTyped",
                    "beginTyped", "ActTypedRequest", "ActScope(", "ActScope.make", "typedSystemPrompt",
                    "typedFirstLine", "requestWinsLine", "ActMessage.typed", "needsPlace", "Copy.Act.Typed",
                    "typedRequest(", "rememberPlace", "keepAllowRule", "lastTyped", "holdTyped", "beginTypedValues",
                    "showsTypedActField", "actTyped:", "actTyped =", "context.actTyped", "alwaysAllowableTool",
                    "alwaysAllowVerbs", "typedActKeeps", ".actPlaces", ".actAlwaysAllow"]
        var places: [String: [String]] = [:]
        for folder in ["App", "Packages/GlintUI/Sources", "Packages/GlintCore/Sources", "Packages/GlintEngines/Sources"] {
            let directory = root.appendingPathComponent(folder)
            let files = FileManager.default.enumerator(at: directory, includingPropertiesForKeys: nil)?
                .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
            #expect(files.count > 20, "\(folder) was not read")
            for file in files {
                places[folder + "/" + file.lastPathComponent] = codeLines(of: try String(contentsOf: file, encoding: .utf8))
            }
        }
        #expect(places.keys.contains("Packages/GlintEngines/Sources/ClaudeActSession+Conversation.swift"),
                "the engine's sources were not read")
        for (path, lines) in places {
            for word in gone {
                #expect(!lines.contains { $0.contains(word) }, "\(path) still names \(word)")
            }
        }
        // fake-claude plays no typed act any more.
        let fake = try String(contentsOf: root.appendingPathComponent("Tools/fake-claude.sh"), encoding: .utf8)
        #expect(fake.contains("act-chat"), "Tools/fake-claude.sh was not read")
        for word in ["act-typed", "ACT_TYPED", "typed_call"] {
            #expect(!fake.contains(word), "Tools/fake-claude.sh still names \(word)")
        }
    }

    /// COMMIT-2: a call nobody asked Glint about is "something else
    /// approved it", as a result without an allow is — and, since lane A
    /// part 2, a result in a `non_execution_kind` Glint has not measured
    /// (CA-13), where no breaker sentence is drawn.
    @Test func anUnansweredCallIsApprovedElsewhere() throws {
        let lines = try source(Self.wiring)
        #expect(lines.contains {
            $0.contains("case .resultWithoutAllow, .unansweredCall, .unknownNonExecutionKind: .approvedElsewhere")
        })
    }

    /// The merge's seam (CA-13 meets CA-14): a conversation whose end tripped
    /// the breaker — a result without an allow, a foreign result, or one in
    /// a kind Glint has not measured — says the breaker's sentence, chosen by
    /// `tripsBreaker` and before the generic words, so no case of them can
    /// fall through to "something else approved it". Mutation: key it on
    /// `.resultWithoutAllow` alone, or move it after the generic case — red.
    @Test func aTripsEndSaysTheBreakersSentence() throws {
        let lines = try source("App/Wiring/ActWiring+Conversation.swift")
        let breaker = lines.firstIndex {
            $0.contains("case let .mayHaveHappened(violation) where violation.tripsBreaker && actIsTripped:")
        }
        let generic = lines.firstIndex { $0.trimmingCharacters(in: .whitespaces) == "case let .mayHaveHappened(violation):" }
        #expect(breaker != nil && generic != nil)
        if let breaker, let generic {
            #expect(breaker < generic)
            #expect(lines[breaker ... generic].contains { $0.contains("Copy.Resilience.breakerTripped(.claude,") })
        }
    }
}
