//  CopyResilienceTests.swift — lane W's words and the one link (the
//  resilience design's §5.7 and AL-5): the breaker's sentences, "Tell
//  Glint's maker" under a stop that offers it and nowhere else, its keys
//  and its stop in the ring, and the first install on a CLI this build was
//  not verified on reading the changed words, never "Run self-test"
//  (draft OWNER-CHECKS 750).

import Foundation
@testable import GlintCore
import Testing
@testable import GlintUI

@Suite("Copy.Resilience: the breaker's words")
struct CopyResilienceWordsTests {
    @Test("the sentences, word for word")
    func sentences() {
        #expect(Copy.Resilience.breakerTripped(.claude, connections: "Linear")
            == "Claude may have made a change in Linear without asking you, so Glint has turned off Claude actions "
            + "until its next update.")
        #expect(Copy.Resilience.breakerHolds(.chatgpt)
            == "ChatGPT may have made a change without asking you, so Glint has turned off ChatGPT actions until "
            + "its next update. Nothing was sent.")
        #expect(Copy.Act.stopped(.breakerTripped) == Copy.Resilience.breakerHolds(.claude))
        #expect(Copy.Resilience.tellMaker == "Tell Glint's maker")
        #expect(Copy.Resilience.tellMakerHint.contains("Nothing is sent unless you submit it"))
    }

    /// 750: a CLI changed in a way this build does not know reads the
    /// changed words and offers the other engine where no updater runs
    /// (the simulated, Debug and beta builds the check runs in), `Close`
    /// when the other is not ready — never "Run self-test". Release builds
    /// keep `Check for updates` first (O12 declined).
    @Test("a changed CLI never offers the self-test", arguments: EngineID.allCases)
    func firstInstallWords(engine: EngineID) {
        let offered = Copy.error(.engine(kind: .cliChanged, engine: engine, otherEngineReady: true,
                                         providerMessage: nil, canCheckForUpdates: false))
        #expect(offered.sentence.hasPrefix(engine == .claude ? "Claude Code changed" : "Codex changed"))
        #expect(offered.action == .useOtherEngine(engine.other))
        let alone = Copy.error(.engine(kind: .cliChanged, engine: engine, otherEngineReady: false,
                                       providerMessage: nil, canCheckForUpdates: false))
        #expect(alone.action == .close)
        let release = Copy.error(.engine(kind: .cliChanged, engine: engine, otherEngineReady: true,
                                         providerMessage: nil, canCheckForUpdates: true))
        #expect(release.action == .checkForUpdates)
        for presentation in [offered, alone, release] {
            if case .runSelfTest = presentation.action { Issue.record("\(engine) offered the self-test") }
        }
    }
}

@Suite("Tell Glint's maker: the link under a stop")
struct ReportLinkTests {
    @MainActor
    private func ended(_ end: ActConversationModel.End, offersReport: Bool) -> SessionModel {
        let model = PopoverFixtures.model(for: .actChatWorking)
        model.actConversationEnded(end, offersReport: offersReport)
        return model
    }

    /// The link is the stop's last closing line, only when offered, and
    /// never under a plain close. Mutation: drop the `offersReport` line in
    /// `closingLines` — the first expectation fails; take the flag on a
    /// close — the last.
    @MainActor
    @Test("drawn under a stop that offers it, and nowhere else")
    func drawnOnlyWhenOffered() throws {
        let breaker = ended(.refused(Copy.Act.stopped(.breakerTripped)), offersReport: true)
        let lines = try #require(breaker.actConversation?.closingLines)
        #expect(lines.last == .report(Copy.Resilience.tellMaker))
        #expect(lines.dropLast().last == .alert(Copy.Act.stopped(.breakerTripped)))
        #expect(breaker.showsReportLink)

        let plain = ended(.refused(Copy.Act.stopped(.cancelled)), offersReport: false)
        #expect(!(plain.actConversation?.closingLines.contains(.report(Copy.Resilience.tellMaker)) ?? true))
        #expect(!plain.showsReportLink)
        #expect(!plain.focusOrder.contains(.reportLink))

        let closed = ended(.closed, offersReport: true)
        #expect(closed.actConversation?.offersReport == false, "a plain close offers nothing")
    }

    /// Tab reaches it; ⏎ and ␣ on it ask App to open the report, held once;
    /// outside the Act state a stale stop does nothing. Mutations: the link
    /// dropped from the Act ring; ⏎ on it mapped to the state's own ⏎; the
    /// router calling App without the conversation offering it.
    @MainActor
    @Test("Tab reaches it, and ⏎ or ␣ opens the report")
    func keys() throws {
        let model = ended(.mayHaveHappened(Copy.Resilience.breakerTripped(.claude, connections: "Linear")),
                          offersReport: true)
        #expect(model.focusOrder.last == .reportLink || model.focusOrder.contains(.reportLink),
                "Tab cannot reach the link: \(model.focusOrder)")
        var opened = 0
        model.callbacks.tellMaker = { opened += 1 }
        model.focus = .reportLink
        for key in [KeyChord(.enterOrReturn), KeyChord(.space)] {
            #expect(KeyMap.action(for: key, in: model.keyContext) == .tellMaker, "\(key)")
        }
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: model.keyContext, isRepeat: true) == .inert)
        #expect(KeyMap.action(for: KeyChord(.tab), in: model.keyContext) == .focusNext)
        let router = PopoverKeyRouter(model: model)
        #expect(router.handle(KeyChord(.enterOrReturn)))
        #expect(opened == 1)
        router.performClick(.tellMaker)
        #expect(opened == 2)
        var context = model.keyContext
        context.state = .result
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: context) == .inert)

        // A conversation that offers no report: the action reaches nothing.
        let plain = ended(.refused(Copy.Act.stopped(.cancelled)), offersReport: false)
        var never = 0
        plain.callbacks.tellMaker = { never += 1 }
        PopoverKeyRouter(model: plain).perform(.tellMaker)
        #expect(never == 0)
    }

    @MainActor
    @Test("the footer says what ⏎ does on it")
    func hint() {
        let model = ended(.refused(Copy.Act.stopped(.cliChanged)), offersReport: true)
        model.focus = .reportLink
        let footer = Copy.footer(model.keyContext) ?? ""
        #expect(footer.contains("⏎ " + Copy.Resilience.tellMaker), "\(footer)")
    }

    @Test("the focus ring puts it after the folds and the card's buttons")
    func ring() {
        let order = FocusRing.order(state: .act, hasResultArea: false, folds: ["t1"], hasReportLink: true)
        #expect(order == [.fold("t1"), .reportLink])
        #expect(!FocusRing.order(state: .act, hasResultArea: false, folds: ["t1"]).contains(.reportLink))
    }
}
