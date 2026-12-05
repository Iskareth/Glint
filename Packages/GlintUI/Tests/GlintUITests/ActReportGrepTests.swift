//  ActReportGrepTests.swift — lane W's App wiring, held by reading it:
//  acting's breaker is asked before an act starts and settled when one ends,
//  the act session and `EnginePauses` share one breaker store (in memory when
//  simulated), and "Tell Glint's maker" opens only `MakerReport`'s page, on
//  a press. `App/` has no test target (CLAUDE.md pattern 2): every rule is a
//  tested value in GlintCore or GlintEngines, and this holds that App runs
//  them.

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

/// The lines of the function whose declaration contains `signature`, to the
/// closing brace at its indent.
private func body(of signature: String, in lines: [String]) -> [String] {
    guard let start = lines.firstIndex(where: { $0.contains(signature) }) else { return [] }
    let indent = lines[start].prefix { $0 == " " }.count
    var out: [String] = [lines[start]]
    for line in lines[(start + 1)...] {
        out.append(line)
        if line.prefix(while: { $0 == " " }).count == indent, line.trimmingCharacters(in: .whitespaces).hasPrefix("}") {
            break
        }
    }
    return out
}

@Suite("Lane W's App wiring")
struct ActReportGrepTests {
    static let report = "App/Wiring/ActWiring+Report.swift"
    static let conversation = "App/Wiring/ActWiring+Conversation.swift"
    static let registry = "App/EngineRegistry.swift"

    /// The gate comes before anything spawns, and says the breaker's stop
    /// with the report offered. Mutation: the guard removed — the order
    /// check fails.
    @Test func theGateComesBeforeTheConversationStarts() throws {
        let begin = body(of: "func beginConversation(", in: try source(Self.conversation))
        let gate = begin.firstIndex { $0.contains("guard actMayStart() else {") }
        let start = begin.firstIndex { $0.contains("session.startConversation(request)") }
        #expect(gate != nil && start != nil, "\(begin)")
        if let gate, let start { #expect(gate < start) }
        #expect(begin.contains {
            $0.contains("actConversationEnded(.refused(Copy.Act.stopped(.breakerTripped)), offersReport: true)")
        })
        // The rule is `EnginePause.mayStartTurn`, asked of a state read afresh.
        let may = body(of: "func actMayStart()", in: try source(Self.report))
        #expect(may.contains { $0.contains("let state = refreshedState()") })
        #expect(may.contains { $0.contains("guard !state.mayStartTurn else {") })
    }

    /// Every end is settled, and its row is told whether it offers a report.
    @Test func everyEndIsSettled() throws {
        let lines = try source(Self.conversation)
        #expect(lines.contains { $0.contains("let offersReport = settle(end)") })
        #expect(lines.contains {
            $0.contains("actConversationEnded(conversationEnd(end, of: conversation), offersReport: offersReport)")
        })
        let settle = body(of: "func settle(", in: try source(Self.report))
        #expect(settle.contains { $0.contains("guard state.offersReport(in: .acts) else {") })
        #expect(settle.contains { $0.contains("pauses.note(.cliChanged") })
        #expect(settle.contains { $0.contains("pauses.ran(") })
    }

    /// The page is `MakerReport`'s alone, opened once, from the pending
    /// report's fields and Glint's build — nothing else of the act's.
    @Test func onlyTheReportsPageIsOpened() throws {
        var opens: [String] = []
        let app = root.appendingPathComponent("App")
        let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        for file in files {
            let lines = codeLines(of: try String(contentsOf: file, encoding: .utf8))
            opens += lines.filter { $0.contains("MakerReport(") }.map { _ in file.lastPathComponent }
        }
        #expect(opens == ["ActWiring+Report.swift"], "\(opens)")
        let tell = body(of: "func tellMaker()", in: try source(Self.report))
        #expect(tell.contains { $0.contains("guard let pending = pendingReport else { return }") })
        #expect(tell.contains {
            $0.contains("MakerReport(engine: pending.engine, cliVersion: version, glintBuild: GlintBuild.current,")
        })
        #expect(tell.contains { $0.contains("stop: pending.stop)") })
        #expect(tell.filter { $0.contains("NSWorkspace.shared.open(") } == ["            NSWorkspace.shared.open(url)"])
        #expect(tell.contains { $0.contains("guard let url = report.url else {") })
        // Nothing of it is logged in the clear.
        #expect(!(try source(Self.report)).contains { $0.contains("privacy: .public") })
    }

    /// Learn its fields (the fix round, CA-14): a learn the breaker refused
    /// says the breaker's sentence, and one whose example call came back
    /// other than a denial — the session tripped it — says where it may have
    /// run and that acting is off. Mutations: the refusal case dropped (the
    /// generic sentence), `ranUnasked` ignored, the store not asked — each
    /// fails a line here.
    @Test func aLearnThatTrippedOrWasRefusedSaysTheBreakersWords() throws {
        let learn = body(of: "func learnFields()", in: try source("App/Wiring/ActWiring+Connect.swift"))
        let refusal = learn.firstIndex { $0.contains("case .refused(.breakerTripped):") }
        let generic = learn.firstIndex { $0.trimmingCharacters(in: .whitespaces) == "case .refused:" }
        #expect(refusal != nil && generic != nil, "\(learn)")
        if let refusal, let generic {
            #expect(refusal < generic, "the generic refusal would catch the breaker's first")
        }
        #expect(learn.contains {
            $0.contains("connect.flow?.learnEnded(Copy.Act.stopped(.breakerTripped), violation: false)")
        })
        #expect(learn.contains { $0.contains("let sentence = ranUnasked && actIsTripped") })
        #expect(learn.contains { $0.contains("? Copy.Resilience.breakerTripped(.claude, connections: vendor)") })
        #expect(learn.contains { $0.contains(": Copy.ActConnect.learnViolation(tool: tool.shortName, vendor: vendor)") })
        #expect(learn.contains { $0.contains("connect.flow?.learnEnded(sentence, violation: true)") })
    }

    /// One breaker store per assembly, shared by the act session and the
    /// pauses App reads; simulated keeps it in memory (D37).
    @Test func oneBreakerStoreIsShared() throws {
        let lines = try source(Self.registry)
        #expect(lines.contains { $0.contains("let simulatedBreakers = InMemoryActBreakerStore()") })
        #expect(lines.contains { $0.contains("actSession: FakeActSession(breakers: simulatedBreakers),") })
        #expect(lines.contains { $0.contains("pauseStore: BreakerPauseStore(breakers: simulatedBreakers)") })
        #expect(lines.contains { $0.contains("let actBreakers = UserDefaultsActBreakerStore()") })
        #expect(lines.contains { $0.contains("actBreakers: actBreakers)),") })
        #expect(lines.contains { $0.contains("pauseStore: UserDefaultsEnginePauseStore())") })
        // The callback reaches only the wiring's `tellMaker`.
        let callbacks = try source("App/Coordinator+Callbacks.swift")
        #expect(callbacks.contains { $0.contains("session.callbacks.tellMaker = { [weak self] in self?.act.tellMaker() }") })
    }
}
