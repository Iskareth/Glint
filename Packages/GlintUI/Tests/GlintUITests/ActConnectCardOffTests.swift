//  ActConnectCardOffTests.swift — the off card (acting with ChatGPT, D13 and
//  §8): the Connect card's own route, saying acting with ChatGPT is off, with
//  Ask without acting and, when Claude is set up, Use Claude instead. It never
//  offers Connect, and nothing on it starts an act.

import Foundation
import GlintCore
import Testing
@testable import GlintUI

@MainActor
@Suite("Acting with ChatGPT: the off card")
struct ActConnectCardOffTests {
    static let words = "create a linear issue out of this"
    static let off = ActConnectSubject.actingOff(.chatgpt)

    static func shown(claudeIsSetUp: Bool) -> SessionModel {
        let session = SessionModel()
        session.showConnectCard(sentPrompt: words, subject: off, wayIn: nil, claudeIsSetUp: claudeIsSetUp)
        return session
    }

    @Test func itSaysActingIsOffAndHowToTurnItOn() {
        #expect(Copy.Act.Connect.sentence(Self.off)
            == "Acting with ChatGPT is off until you turn it on in Settings › Connections.")
        let card = ActConnectCard(subject: Self.off, words: Self.words, wayIn: nil, phase: .shown, shownAt: .now)
        #expect(card.isActingOff)
        // Its sentence alone: nothing to connect, no way in to press again.
        #expect(card.lines == [.heading("Acting with ChatGPT is off until you turn it on in Settings › Connections.")])
        #expect(Copy.Act.Connect.announcement(card)
            == "Acting with ChatGPT is off until you turn it on in Settings › Connections.")
        #expect(Copy.Act.Connect.footerStatement(Self.off) == "Acting with ChatGPT is off")
        // It is never listed, so nothing carries it on.
        #expect(!Self.off.isConnected(in: [ActConnection(name: "ChatGPT", status: "connected", tools: [])]))
    }

    /// Ask without acting always; Use Claude instead only with Claude set up;
    /// Connect never. Ask without acting is the primary, where focus starts.
    @Test func itsButtonsNeverConnect() {
        let with = ActConnectCard(subject: Self.off, words: Self.words, wayIn: nil, phase: .shown, shownAt: .now,
                                  claudeIsSetUp: true)
        let without = ActConnectCard(subject: Self.off, words: Self.words, wayIn: nil, phase: .shown, shownAt: .now)
        #expect(with.buttons == [.useClaude, .askWithout])
        #expect(without.buttons == [.askWithout])
        #expect(with.drawnButtons == with.buttons && without.drawnButtons == without.buttons)
        #expect(with.primary == .askWithout && without.primary == .askWithout)
        for card in [with, without] {
            #expect(!card.buttons.contains(.connect))
        }
        #expect(Copy.Act.Connect.button(.askWithout, Self.off) == "Ask without acting")
        #expect(Copy.Act.Connect.button(.useClaude, Self.off) == "Use Claude instead")
        #expect(Copy.Act.Connect.buttonHint(.askWithout) == "Sends your words as an ordinary question instead.")
        // A Connect card is as it was.
        let linear = ActConnectSubject(service: "Linear", product: nil, kind: .notConnected, listedAs: ["linear"])
        let connect = ActConnectCard(subject: linear, words: "x", wayIn: nil, phase: .shown, shownAt: .now,
                                     claudeIsSetUp: true)
        #expect(connect.buttons == [.askWithout, .connect] && connect.primary == .connect)
        #expect(connect.drawnButtons == [.askWithout, .connect])
    }

    /// The keys: ⏎ presses the focused button; a button the card does not
    /// have stays inert — Connect above all.
    @Test func theKeysPressOnlyItsOwnButtons() {
        let session = Self.shown(claudeIsSetUp: true)
        #expect(session.focus == .connectButton(.askWithout))
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: session.keyContext) == .pressConnectCard(.askWithout))
        session.focus = .connectButton(.useClaude)
        #expect(KeyMap.action(for: KeyChord(.space), in: session.keyContext) == .pressConnectCard(.useClaude))
        session.focus = .connectButton(.connect)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: session.keyContext) == .inert)
        let alone = Self.shown(claudeIsSetUp: false)
        alone.focus = .connectButton(.useClaude)
        #expect(KeyMap.action(for: KeyChord(.enterOrReturn), in: alone.keyContext) == .inert)
        #expect(alone.focusOrder.contains(.connectButton(.askWithout)))
        #expect(!alone.focusOrder.contains(.connectButton(.useClaude)))
        #expect(!alone.focusOrder.contains(.connectButton(.connect)))
    }

    /// The router sends each press to its own callback, after the card was
    /// drawn: Use Claude instead to App's switch, never to Connect.
    @Test func theRouterSendsEachPressToItsOwnCallback() {
        let session = Self.shown(claudeIsSetUp: true)
        var connected = 0
        var askedWithout = 0
        var usedClaude = 0
        session.callbacks.connectService = { connected += 1 }
        session.callbacks.askWithoutService = { askedWithout += 1 }
        session.callbacks.useClaudeInstead = { usedClaude += 1 }
        let router = PopoverKeyRouter(model: session)
        router.perform(.pressConnectCard(.useClaude))
        #expect(usedClaude == 0, "no press behind it")
        router.performClick(.pressConnectCard(.useClaude))
        #expect(usedClaude == 1)
        router.performClick(.pressConnectCard(.askWithout))
        #expect(askedWithout == 1)
        #expect(connected == 0)
    }

    /// Nothing is sent: no manifest, so What's sent has nothing to say.
    @Test func nothingIsSent() {
        let session = Self.shown(claudeIsSetUp: false)
        #expect(session.state == .act)
        #expect(session.manifest == nil)
        #expect(session.actConversation == nil)
        #expect(session.footerText == "⏎ Ask without acting · ⇥ Next · esc Close")
    }

    /// The stop, if an act is refused because the switch is off.
    @Test func theStopSaysSo() {
        #expect(Copy.Act.stopped(.actingOff(.chatgpt), engine: .chatgpt)
            == "Acting with ChatGPT is off until you turn it on in Settings › Connections. Nothing was sent.")
    }
}
