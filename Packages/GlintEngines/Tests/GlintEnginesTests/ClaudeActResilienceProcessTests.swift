//  ClaudeActResilienceProcessTests.swift — acting with Claude on a Claude
//  Code Glint has not seen, on real child processes (lane A part 2).
//
//  `ClaudeActSession` on Foundation's `Process` against `Tools/fake-claude.sh
//  --protocol` modes that edit the act fixture's own lines in place: a
//  capability gone (CA-1), `/clear` without `local_command` (CA-2),
//  `EndConversation` no switch removes (CA-9), a built-in the respawn removes
//  or cannot (CA-8), a request of a kind no CLI has sent (CA-10). It proves the
//  process plumbing, not the CLI (ENGINES §5.1).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintEngines

@Suite("Acting with Claude on an unseen Claude Code, on a real child process", .serialized)
struct ClaudeActResilienceProcessTests {
    /// Runs one act to its Ready, commits the card's values, and returns the
    /// last word; `nil` when no Ready came.
    static func send(_ rig: ActProcessTestbed.Rig) async throws -> ActEvent? {
        let stream = await rig.session.start(ActProcessTestbed.request)
        let events = try #require(await ActProcessTestbed.events(stream, until: ActSessionTestbed.isReady))
        guard let ready = ActProcessTestbed.ready(events),
              let token = ActRules.token(for: ready, values: ActProcessTestbed.values)
        else { return events.last }
        #expect(await rig.session.commit(token, values: ActProcessTestbed.values) == .allowed)
        return await ActProcessTestbed.events(stream)?.last
    }

    static func isSent(_ event: ActEvent?) -> Bool {
        if case .sent = event { true } else { false }
    }

    /// CA-1 (O3): every init without a measured capability — the act runs
    /// and sends, and the capability is reported.
    @Test(.timeLimit(.minutes(2)))
    func aMissingCapabilityIsReportedAndTheActSends() async throws {
        let rig = try ActProcessTestbed.rig(["act-capability-gone"])
        #expect(Self.isSent(try await Self.send(rig)))
        #expect(await rig.session.lastAdaptation.missingCapabilities == ["msg_lifecycle_v1"])
        #expect(rig.host.processes.count == 1)
    }

    /// CA-2: `/clear` answered locally with no `local_command`: the act runs.
    @Test(.timeLimit(.minutes(2)))
    func aClearWithoutLocalCommandPasses() async throws {
        let rig = try ActProcessTestbed.rig(["act-clear-unmarked"])
        #expect(Self.isSent(try await Self.send(rig)))
    }

    /// CA-9 (O7): `EndConversation`, which `--disallowedTools` does not
    /// remove, is accepted on the one spawn and never put in argv.
    @Test(.timeLimit(.minutes(2)))
    func endConversationIsAcceptedOnTheOneSpawn() async throws {
        let rig = try ActProcessTestbed.rig(["act-end-conversation"])
        #expect(Self.isSent(try await Self.send(rig)))
        #expect(rig.host.processes.count == 1)
        let spec = try #require(rig.host.specs.first)
        #expect(!DriftingActHost.disallowed(in: spec.arguments).contains("EndConversation"))
        #expect(await rig.session.lastAdaptation.acceptedBuiltIns == ["EndConversation"])
    }

    /// CA-8: a built-in the respawn removes is kept for the version, and the
    /// next act's first spawn turns it off — two spawns, then one.
    @Test(.timeLimit(.minutes(3)))
    func aRemovedBuiltInIsRememberedAcrossActs() async throws {
        let store = InMemoryClaudeActLearnStore()
        let rig = try ActProcessTestbed.rig(["act-builtin-tool"], actLearned: store)
        #expect(Self.isSent(try await Self.send(rig)))
        #expect(rig.host.processes.count == 2)
        #expect(store.learned(forCLIVersion: "2.1.278").tools == ["ListMcpResourcesTool"])
        #expect(Self.isSent(try await Self.send(rig)))
        #expect(rig.host.processes.count == 3, "the second act spent a respawn")
    }

    /// CA-8, CA-9: a built-in no switch removes refuses in the changed words,
    /// marked for the version; the next act refuses on its one spawn.
    @Test(.timeLimit(.minutes(3)))
    func anUnremovableBuiltInRefusesAtOnceNextTime() async throws {
        let store = InMemoryClaudeActLearnStore()
        let rig = try ActProcessTestbed.rig(["act-builtin-sticky"], actLearned: store)
        let refusal = ActEvent.refused(.cliShape("a built-in tool Glint cannot turn off"))
        #expect(try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
            == [.connecting, refusal])
        #expect(rig.host.processes.count == 2)
        #expect(store.learned(forCLIVersion: "2.1.278").unremovable == ["ListMcpResourcesTool"])
        #expect(try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
            == [.connecting, refusal])
        #expect(rig.host.processes.count == 3)
        for process in rig.host.processes {
            #expect(ActProcessTestbed.userTexts(ActProcessTestbed.received(rig, pid: process.processIdentifier))
                == [ClaudeRecipe.clear], "nothing but the pre-flight was written")
        }
    }

    /// CA-10: a request of a kind no CLI has sent ends the act in the changed
    /// words, and the process goes.
    @Test(.timeLimit(.minutes(2)))
    func anUnseenRequestIsTheChangedWords() async throws {
        let rig = try ActProcessTestbed.rig(["act-unseen-request"])
        let events = try #require(await ActProcessTestbed.events(await rig.session.start(ActProcessTestbed.request)))
        #expect(events == [.connecting, .refused(.cliShape("an inbound request of a kind Glint has never seen"))])
        let process = try #require(rig.host.processes.first)
        #expect(await RealProcess.isGone(process.processIdentifier))
    }
}
