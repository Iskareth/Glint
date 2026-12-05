//  ActionStoreBoundTests.swift — an action bound to a tool, written into
//  `actions.json` (M8 lane C; `ActionStore.addBound`): only over a file that
//  loads clean, only what reads back with its binding whole, and with a
//  fresh id. On a real file system, in a fresh temporary folder per test,
//  with synthetic content only.
//
//  Lane B's encoder writes a binding's keys, so a binding `ActFields.bind`
//  makes is written and reads back whole — every known table and a learned
//  tool (`addBoundRoundTripsEveryTableAndALearnedTool`, M8 integration); one
//  that would not read back as it was is refused `bindingNotKept`, and
//  nothing touches the disk.

import Foundation
import Testing
@testable import GlintCore

private final class BoundScratch {
    let root: URL
    let glint: URL

    init() {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("glint-bound-\(UUID().uuidString)", isDirectory: true)
        glint = root.appendingPathComponent("Glint", isDirectory: true)
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    var file: URL { glint.appendingPathComponent("actions.json", isDirectory: false) }

    func write(_ data: Data) throws {
        try FileManager.default.createDirectory(at: glint, withIntermediateDirectories: true,
                                                attributes: [.posixPermissions: 0o700])
        try data.write(to: file)
    }

    var onDisk: Data? { try? Data(contentsOf: file) }
}

/// A binding `ActFields.bind` makes: Linear's table, every row.
private func binding() -> ActBinding { ActFixture.linear() }

/// One `ActFields.bind` would never make — Linear's table with its
/// `description` row left out — built through the internal initialiser, so
/// the read back (which binds through `ActFields`) refuses it.
private func unbindable() -> ActBinding {
    ActBinding(engine: .claude, serverName: "claude.ai Linear", toolName: "mcp__claude_ai_Linear__save_issue",
               knownTable: .linearSaveIssueCreate,
               fields: [ActField(path: ActFieldPath(key: "title"), fieldClass: .modelFilled, kind: .string),
                        ActField(path: ActFieldPath(key: "team"), fieldClass: .frozen("ENG"), kind: .string)],
               label: "ENG triage", mode: .manual)
}

private let custom = ActionsJSON.file([ActionsJSON.action(id: "mine", title: "Mine")])

@Suite("Act mode: writing a bound action")
struct ActionStoreBoundTests {
    /// What would be written must read back with the binding whole: a binding
    /// the read back does not give back as it was is never written as a plain
    /// text action under a title that says it acts — nor at all.
    @Test func aBindingThatDoesNotReadBackIsNeverWritten() throws {
        let scratch = BoundScratch()
        try scratch.write(custom)
        let store = ActionStore(folder: scratch.glint)
        let before = scratch.onDisk
        let wrong = unbindable()
        // Not one the rules make…
        guard case .refused = ActFields.bind(engine: wrong.engine, serverName: wrong.serverName,
                                             toolName: wrong.toolName, knownTable: wrong.knownTable,
                                             fields: wrong.fields, label: wrong.label, mode: wrong.mode)
        else {
            Issue.record("the unbindable fixture binds")
            return
        }
        // …so it does not read back, and nothing touches the disk.
        #expect(throws: ActionsWriteFailure.bindingNotKept) {
            try store.addBound(title: "File in Linear", binding: wrong)
        }
        #expect(scratch.onDisk == before, "the file changed although nothing was to be written")
        #expect(store.actions.map(\.id) == ["mine"])
    }

    /// A file with an error — the user may be mid-edit — is never written
    /// over.
    @Test func aFileWithProblemsIsNeverWrittenOver() throws {
        let scratch = BoundScratch()
        let broken = Data("{\"version\": 1, \"actions\": [{\"id\": \"a\"}]}".utf8)
        try scratch.write(broken)
        let store = ActionStore(folder: scratch.glint)
        #expect(throws: ActionsWriteFailure.fileHasProblems) {
            try store.addBound(title: "File in Linear", binding: binding())
        }
        #expect(scratch.onDisk == broken)
    }

    /// The written path, now that lane B's encoder writes a binding: the file
    /// holds the old actions and the new one, which reads back whole and is
    /// in effect. A throw fails the test — it no longer returns early.
    @Test func addBoundWritesWhatReadsBack() throws {
        let scratch = BoundScratch()
        try scratch.write(custom)
        let store = ActionStore(folder: scratch.glint)
        let before = scratch.onDisk
        let action = try store.addBound(title: "File in Linear", binding: binding())
        #expect(action.id == "file-in-linear")
        #expect(action.modes == ActionStore.boundActionModes)
        #expect(action.actBinding == binding())
        #expect(store.actions.map(\.id) == ["mine", "file-in-linear"])
        #expect(store.actions.last?.actBinding == binding())
        #expect(store.report.errors.isEmpty)
        #expect(scratch.onDisk != before, "nothing was written")
        // A second store reads the same file from disk: the binding is there.
        let fresh = ActionStore(folder: scratch.glint)
        fresh.load()
        #expect(fresh.report.errors.isEmpty)
        #expect(fresh.actions.last?.actBinding == binding())
    }

    /// A bound action runs its values turn on its binding's engine, Claude,
    /// whatever is selected — so the action the binding screen writes says
    /// so, `"model": "claude"`, as a pinned action does, and reads back
    /// pinned (the M8 review's BINDINGS-3; DESIGN decision 196).
    @Test func addBoundPinsTheBindingsEngine() throws {
        let scratch = BoundScratch()
        try scratch.write(custom)
        let store = ActionStore(folder: scratch.glint)
        let action = try store.addBound(title: "File in Linear", binding: binding())
        #expect(action.pin == EnginePin(engine: .claude, model: nil))
        let written = String(decoding: try #require(scratch.onDisk), as: UTF8.self)
        #expect(written.contains(#""model": "claude""#) || written.contains(#""model" : "claude""#), "\(written)")
        let fresh = ActionStore(folder: scratch.glint)
        fresh.load()
        #expect(fresh.report.errors.isEmpty)
        #expect(fresh.actions.last?.pin?.engine == .claude)
        #expect(fresh.actions.last?.pin?.model == nil)
    }

    /// Every known table, in every shape a table allows — optional literals
    /// set, auto asked for — and a learned tool, written by `addBound` and
    /// read back from disk by another store, whole.
    @Test func addBoundRoundTripsEveryTableAndALearnedTool() throws {
        let bindings = [
            ActFixture.linear(), ActFixture.linear(labels: ["bug", "ios"], mode: .auto, label: "Bugs"),
            ActFixture.notion(), ActFixture.slack(.slackSendMessageDraft),
            ActFixture.slack(.slackSendMessage, mode: .auto), ActFixture.learned(),
        ]
        #expect(Set(bindings.compactMap(\.knownTable)) == Set(ActKnownTable.allCases), "a table is not covered")
        #expect(bindings.contains { $0.knownTable == nil })
        for binding in bindings {
            let scratch = BoundScratch()
            try scratch.write(custom)
            let store = ActionStore(folder: scratch.glint)
            let action = try store.addBound(title: "Bound \(binding.label)", binding: binding)
            let fresh = ActionStore(folder: scratch.glint)
            fresh.load()
            #expect(fresh.report.errors.isEmpty, "\(binding.toolName): \(fresh.report.errors)")
            #expect(fresh.actions.map(\.id) == ["mine", action.id])
            #expect(fresh.actions.last?.actBinding == binding, "\(binding.toolName) did not read back whole")
            #expect(fresh.actions.last?.template.source == ActionStore.boundActionPrompt)
        }
    }

    @Test func aBoundActionsIDIsMadeFromItsTitleAndIsFresh() {
        #expect(ActionStore.freshID(for: "File in Linear", taken: []) == "file-in-linear")
        #expect(ActionStore.freshID(for: "File in Linear", taken: ["file-in-linear"]) == "file-in-linear-2")
        #expect(ActionStore.freshID(for: "File in Linear", taken: ["file-in-linear", "file-in-linear-2"])
            == "file-in-linear-3")
        #expect(ActionStore.freshID(for: "  Post — to #eng!  ", taken: []) == "post-to-eng")
        #expect(ActionStore.freshID(for: "日本語", taken: []) == "act")
        let long = ActionStore.freshID(for: String(repeating: "a", count: 80), taken: [])
        #expect(long.count <= ActionsFile.maxIDLength - 4)
        // Every id it makes is one the file accepts.
        for title in ["File in Linear", "x", "Ünïcödé title", String(repeating: "ab ", count: 30)] {
            let id = ActionStore.freshID(for: title, taken: [])
            #expect(id.count <= ActionsFile.maxIDLength && !id.isEmpty)
            #expect(id.unicodeScalars.allSatisfy { ("a" ... "z").contains($0) || ("0" ... "9").contains($0) || $0 == "-" })
        }
    }

    /// The prompt a bound action carries is a valid template in its modes.
    @Test func theBoundPromptIsValidInItsModes() throws {
        let template = try #require(try? ActionTemplate.parse(ActionStore.boundActionPrompt).get())
        #expect(template.usesSelection)
        #expect(!ActionStore.boundActionModes.contains(.compose) && !ActionStore.boundActionModes.contains(.ask))
    }
}
