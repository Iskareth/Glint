//  ActWiringGrepTests.swift — act mode's App wiring, held by reading it (M8
//  lane C). `App/` has no test target (CLAUDE.md), so the rules App must run
//  as written are held here, by the source: every rule itself is a tested
//  value elsewhere (`ActAuto`, `ActCardModel`, `KeyMap`, GlintEngines'
//  `ActRules`), and these check that App asks them, in order, and does not
//  decide around them.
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

/// The lines of the function whose declaration line contains `signature`,
/// up to the next line that declares another at the same indent.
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

/// One `case` of a `switch` in `lines`: from the line containing `label` up
/// to the next `case` at its indent, or the switch's end.
private func branch(_ label: String, in lines: [String]) -> [String] {
    guard let start = lines.firstIndex(where: { $0.contains(label) }) else { return [] }
    let indent = lines[start].prefix { $0 == " " }.count
    var out: [String] = [lines[start]]
    for line in lines[(start + 1)...] {
        let lineIndent = line.prefix { $0 == " " }.count
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if lineIndent <= indent, trimmed.hasPrefix("case ") || trimmed.hasPrefix("}") || trimmed.hasPrefix("default") {
            break
        }
        out.append(line)
    }
    return out
}

@Suite("Act mode's App wiring")
struct ActWiringGrepTests {
    static let wiring = "App/Wiring/ActWiring.swift"
    static let connect = "App/Wiring/ActWiring+Connect.swift"
    static let entry = "App/Coordinator+Act.swift"
    static let connections = "App/Wiring/ActWiring+Connections.swift"
    static let conversation = "App/Wiring/ActWiring+Conversation.swift"
    /// The Connect card (2026-11-17; `ActConnectWiringGrepTests` holds its joins).
    static let connectCard = "App/Wiring/ActWiring+ConnectCard.swift"

    /// `ActRules.AutoVerdict` becomes `ActAuto.RequestShape.measured` in one
    /// place only, and only from `.mayAllow`: no other verdict can let auto
    /// go (`ActAuto`'s guard 6).
    @Test func onlyMayAllowBecomesMeasured() throws {
        let lines = try source(Self.wiring).filter { names($0, "measured") }
        #expect(lines.count == 1, "\(lines)")
        #expect(lines.first?.contains("case .mayAllow:") == true, "\(lines)")
        for path in [Self.connect, Self.entry, Self.connections, Self.conversation] {
            #expect(!(try source(path)).contains { names($0, "measured") }, "\(path)")
        }
    }

    /// Auto commits in one place, reached from `ActAuto.verdict`'s `.allow`
    /// alone, with the sanitised values.
    @Test func autoCommitsOnlyOnItsVerdict() throws {
        let lines = try source(Self.wiring)
        let calls = lines.indices.filter { names(lines[$0], "sendWithoutReview") && !lines[$0].contains("func ") }
        #expect(calls.count == 1, "auto's commit is called from \(calls.count) places")
        if let call = calls.first {
            #expect(lines[call - 1].contains("case .allow:"), "auto's commit follows \(lines[call - 1])")
            #expect(lines[call].contains("sanitised.values"))
        }
        let verdict = lines.filter { $0.contains("ActAuto.verdict(") }
        #expect(verdict.count == 1)
        // Only the auto path says so to the card.
        let autoTrue = lines.filter { $0.contains("auto: true") }
        #expect(autoTrue.count == 1 && autoTrue.first?.contains("commit(input") == true, "\(autoTrue)")
    }

    /// ⌘⏎ is judged by lane A's rule — a key-down after the card turned Ready
    /// on screen, no repeat, no marked text — before anything is committed,
    /// and against the instant the card was shown, not the session's stamp.
    @Test func aKeyCommitIsJudgedByTheRuleFirst() throws {
        let pressed = body(of: "func commitPressed(", in: try source(Self.wiring))
        let rule = pressed.firstIndex { $0.contains("ActRules.keyMayCommit(") }
        let commit = pressed.firstIndex { $0.contains("commit(input, of: invocation, auto: false)") }
        #expect(rule != nil && commit != nil)
        if let rule, let commit { #expect(rule < commit) }
        #expect(pressed.contains { $0.contains("readyAt: invocation.readyShownAt") })
        #expect(pressed.contains { $0.contains("card.status.mayCommit") })
        #expect(pressed.contains { $0.contains("card.commitProblem") })
    }

    /// The values turn is a run of the draft kind — never recorded, never
    /// detached — in a conversation of its own, and only before the session
    /// has sent anything.
    @Test func theValuesTurnIsADraftRunInAConversationOfItsOwn() throws {
        let turns = body(of: "func beginActValues(", in: try source("App/Coordinator+Turns.swift"))
        #expect(turns.contains { $0.contains("send(.requestedDraft(") })
        #expect(!turns.contains { $0.contains("send(.requested(") })
        #expect(turns.contains { $0.contains("isDraft: true") })
        #expect(turns.contains { $0.contains("conversationEngine == nil") && $0.contains("attachedRun == nil") })
        #expect(turns.contains { $0.contains("let conversation = UUID()") })
        // A first turn, never a follow-up: the engine starts it with the
        // request built from no `TurnInputs`, in the lane behind every reset
        // a closed session queued (`RunBook`), and none of the session's
        // inputs replaces it.
        #expect(turns.contains { $0.contains("kind: .first(request)") })
        #expect(!turns.contains { $0.contains(".followUp(") })
        #expect(!turns.contains { $0.contains("PromptBuilder.request(") })
    }

    /// ⌘⏎ on an expired card starts the act again and commits on the new
    /// Ready only what the card still shows, on screen: the card stays
    /// editable while it reconnects, so an edit since — or a close — leaves
    /// it Ready for a ⌘⏎ of its own (M8 integration; lane C's note 7).
    @Test func aRecommitSendsOnlyWhatTheCardStillShows() throws {
        let lines = try source(Self.wiring)
        let calls = lines.indices.filter { lines[$0].contains("commit(recommit.values, of: invocation, auto: false)") }
        #expect(calls.count == 1)
        guard let call = calls.first else { return }
        let condition = lines[max(0, call - 4) ..< call].joined()
        for part in ["if onScreen,", "ActRules.mayRecommit(previous: recommit.previous, next: ready)",
                     "card.status == .ready", "invocation.binding.input(with: card.values) == recommit.values"]
        {
            #expect(condition.contains(part), "the recommit does not check \(part)")
        }
    }

    /// Before the card (the M8 review's COMMIT-1, CARD-4): every event goes
    /// to the session model, which keeps it for the card and says an end at
    /// once; App stops the values turn where the session answers that no
    /// card will follow, makes the card only through the session — never
    /// moving it itself — and stamps Ready and asks auto only for a card the
    /// session drew Ready. A withdrawal leaves nothing Ready and no auto.
    @Test func whatTheActSaysBeforeTheCardIsTheSessionsToKeep() throws {
        let lines = try source(Self.wiring)
        #expect(!lines.contains { $0.contains("card.apply(") }, "App moves a card itself")
        let checked = body(of: "func valuesChecked(", in: lines)
        let order = [
            "host.session.showActCard(ActCardModel.make(binding: binding, sanitised: sanitised))",
            "guard host.session.actCard?.status == .ready else { return }",
            "invocation.readyShownAt = .now",
            "decideAuto(invocation)",
        ].map { part in checked.firstIndex { $0.contains(part) } }
        #expect(!order.contains(nil), "\(order)")
        let found = order.compactMap { $0 }
        #expect(found == found.sorted(), "\(found)")

        let handle = body(of: "private func handle(", in: lines)
        let ready = branch("case let .ready(ready):", in: handle)
        #expect(ready.contains { $0.contains("host?.session.applyActEvent(.ready(Self.shape(ready.autoVerdict)))") })
        #expect(!ready.contains { $0.contains("actCard != nil") }, "a Ready before the card is dropped")
        // The only stamps of "the card drew it": both after the session was
        // told, one past the check that it drew it, one on a restart — only
        // ever on a card, the press on it having started that process.
        let stamps = ready.indices.filter { ready[$0].contains("invocation.readyShownAt = .now") }
        #expect(stamps.count == 2, "\(stamps)")
        if let restart = stamps.first {
            #expect(ready[restart - 1].contains("if onScreen { host?.session.applyActEvent(.ready("), "\(ready[restart - 1])")
            #expect(ready[..<restart].contains { $0.contains("if let recommit = invocation.recommit {") })
        }
        #expect(lines.filter { $0.contains("invocation.readyShownAt = .now") }.count == 3,
                "another place says the card drew a Ready")
        let stamp = ready.lastIndex { $0.contains("invocation.readyShownAt = .now") }
        let drawn = ready.firstIndex { $0.contains("guard host?.session.actCard?.status == .ready else { return }") }
        #expect(stamp != nil && drawn != nil)
        if let stamp, let drawn { #expect(drawn < stamp) }

        let may = branch("case let .mayHaveHappened(violation):", in: handle).joined(separator: "\n")
        #expect(may.contains("applyActEvent(.mayHaveHappened(Self.mayHaveHappened(violation))) == .stopValues"))
        #expect(may.contains("host?.stopActValues()"))
        // Said in the menu bar too, whatever the card or the line said: the
        // popover may be gone, or about to be. The act is over, and a spill
        // after its last word is noted, not lost.
        #expect(may.contains("note(.mayHaveHappened(label: invocation.label))"))
        #expect(may.contains("finish(invocation)"))
        #expect(branch("case .spilled:", in: handle).contains { $0.contains("note(.spilled)") })
        let refused = branch("case let .refused(refusal):", in: handle).joined(separator: "\n")
        #expect(refused.contains("host?.session.applyActEvent(.stopped(stop))"))
        #expect(refused.contains("host?.stopActValues()"))

        let withdrawing = branch("case .withdrawing:", in: handle).joined(separator: "\n")
        for part in ["invocation.ready = nil", "invocation.readyShownAt = nil", "invocation.autoDecided = true",
                     "if onScreen { host?.session.applyActEvent(.withdrawing) }"]
        {
            #expect(withdrawing.contains(part), "a withdrawal does not do \(part)")
        }

        // Every event reaches the session, only while its popover is on
        // screen: `ActBeforeCard` keeps only what it is told, and a last word
        // it answers `.stopValues` to stops the values turn.
        #expect(handle.first?.contains("private func handle(") == true)
        #expect(handle.contains { $0.contains("let onScreen = isOnScreen(invocation)") })
        #expect(branch("case .connecting:", in: handle)
            .contains { $0.contains("if onScreen { host?.session.applyActEvent(.connecting) }") })
        let sent = branch("case let .sent(sent):", in: handle).joined(separator: "\n")
        #expect(sent.contains("if onScreen {"))
        #expect(sent.contains("let outcome = host?.session.applyActEvent(.sent(reply: sent.reply, tooLongToShow: sent.tooLongToShow))"))
        #expect(sent.contains("if outcome == .stopValues { host?.stopActValues() }"))
        let vendor = branch("case let .vendorError(reply):", in: handle).joined(separator: "\n")
        #expect(vendor.contains("if onScreen {"))
        #expect(vendor.contains("if host?.session.applyActEvent(.vendorError(reply: reply)) == .stopValues { host?.stopActValues() }"))
        #expect(may.contains("if onScreen,"))
        #expect(refused.contains("if onScreen, !invocation.stopped {"))
        #expect(body(of: "func decideAuto(", in: lines).contains { $0.contains("card.status == .ready") })
    }

    /// ⌘⏎ on an expired card always starts again (§0.5; the M8 review's
    /// COMMIT-6, CARD-10): held to the last Ready the card **drew** (CR-1),
    /// kept across a restart that expired before its own (`ActExpiry`), and
    /// with none, committing nothing. `readyShownAt` says whether it drew
    /// this one, so it is read before it is cleared, and only a Ready the
    /// session drew stamps it (`whatTheActSaysBeforeTheCardIsTheSessionsToKeep`).
    /// The card is told what the press will do once that is known. Each expiry
    /// drops a restart's pending recommit and asks auto no more.
    @Test func anExpiredCardAlwaysStartsAgain() throws {
        let lines = try source(Self.wiring)
        let expiredLines = branch("case .expired:", in: body(of: "private func handle(", in: lines))
        let expired = expiredLines.joined(separator: "\n")
        let inOrder = ["invocation.expiry.expired(ready: invocation.ready, drawnOnCard: invocation.readyShownAt != nil)",
                       "if onScreen { host?.session.applyActEvent(.expired(restartSends: invocation.expiry.heldTo != nil)) }",
                       "invocation.recommit = nil", "invocation.ready = nil", "invocation.readyShownAt = nil",
                       "invocation.autoDecided = true"]
            .map { part in expiredLines.firstIndex { $0.contains(part) } }
        #expect(!inOrder.contains(nil), "\(expired)")
        let found = inOrder.compactMap { $0 }
        #expect(found == found.sorted(), "\(found)")
        #expect(!lines.contains { $0.contains("expired(holding:") }, "the Ready before the card held again")
        let pressed = body(of: "func commitPressed(", in: lines)
        let restart = pressed.firstIndex { $0.contains("if card.status == .expired {") }
        let held = pressed.firstIndex { $0.contains("invocation.recommit = invocation.expiry.heldTo.map { ($0, input) }") }
        let waits = pressed.firstIndex { $0.contains("host?.session.applyActEvent(.connecting)") }
        let start = pressed.firstIndex { $0.contains("startProcess(invocation)") }
        #expect(restart != nil && held != nil && waits != nil && start != nil)
        if let restart, let held, let waits, let start { #expect(restart < held && held < waits && waits < start) }
        // Nothing between the branch and the restart may return without one
        // but the press rule itself.
        if let restart, let start {
            let returns = pressed[restart ..< start].filter { $0.contains("return") }
            #expect(returns.count == 1 && returns.first?.contains("guard !press.isRepeat, !press.hasMarkedText else")
                == true, "\(returns)")
        }
        #expect(!lines.contains { $0.contains("expiredReady") })
    }

    /// An expired card has no process behind it (the M8 review's CARD-10), so
    /// nothing will say a last word: its close ends the act here, or every
    /// later chip would say "busy" until a relaunch. An act closed with a
    /// process running ends with that process's stream; a restart's earlier
    /// process, cancelled, changes nothing.
    @Test func anActWithNoProcessLeavesWhenItsPopoverDoes() throws {
        let lines = try source(Self.wiring)
        #expect(body(of: "func sessionEnded(", in: lines).contains { $0.contains("chipSessionEnded()") })
        let ended = body(of: "func chipSessionEnded(", in: lines)
        let guarded = ended.firstIndex { $0.contains("guard invocation.processRunning else {") }
        let finish = ended.firstIndex { $0.contains("finish(invocation)") }
        let cancel = ended.firstIndex { $0.contains("await session?.cancel()") }
        #expect(guarded != nil && finish != nil && cancel != nil)
        if let guarded, let finish, let cancel { #expect(guarded < finish && finish < cancel) }
        let process = body(of: "private func processEnded(", in: lines).joined(separator: "\n")
        for part in ["guard generation == invocation.processGeneration else { return }",
                     "invocation.processRunning = false", "if !invocation.open { finish(invocation) }"]
        {
            #expect(process.contains(part), "a process's end does not do \(part)")
        }
        let start = body(of: "private func startProcess(", in: lines).joined(separator: "\n")
        #expect(start.contains("invocation.processRunning = true"))
        #expect(start.contains("invocation.processGeneration += 1"))
    }

    /// The note an act leaves is added to what is not dismissed yet, never
    /// put in its place (the M8 review's COMMIT-4, CARD-9): a spill after a
    /// "may have happened", or a second act's note, keeps the first's label
    /// in the menu bar and in Settings › Actions until Dismiss. Dismiss alone
    /// empties it.
    @Test func aNoteIsAddedToWhatIsNotDismissed() throws {
        let note = body(of: "func note(", in: try source(Self.wiring))
        #expect(note.contains { $0.contains("let kept = ActAttention.note(attention, after: connect.note)") }, "\(note)")
        #expect(note.contains { $0.contains("connect.note = kept") })
        #expect(note.contains { $0.contains("attentionChanged(kept)") })
        for path in [Self.wiring, Self.connect] {
            for line in try source(path) where line.contains("connect.note =") {
                #expect(line.contains("connect.note = kept") || line.contains("connect.note = nil"),
                        "\(path) writes the note another way: \(line)")
            }
        }
        #expect(body(of: "func dismissActNote(", in: try source(Self.connect)).contains { $0.contains("connect.note = nil") })
    }

    /// A bound action's values turn runs on its binding's engine, Claude,
    /// whatever is selected (the M8 review's BINDINGS-3): its chip names
    /// that engine as a pinned chip does — the footer, tooltip and VoiceOver
    /// hint all read `ChipItem.engineName` — the sent prompt ends ` · Claude`,
    /// and What's sent names it from the press on.
    @Test func aBoundChipSaysItRunsOnClaude() throws {
        let chips = body(of: "func chips() ->", in: try source("App/Wiring/ActionsWiring.swift"))
        #expect(chips.contains { $0.contains("engineName: Copy.Actions.chipEngineName(for: action, selected: selected)") })
        #expect(!chips.contains { $0.contains("chipEngineName(pin:") })
        let begin = body(of: "func begin(action:", in: try source(Self.wiring)).joined(separator: "\n")
        #expect(begin.contains(
            "engineNote: Copy.Actions.engineNote(ranOn: binding.engine, selected: host.registry.selected)"))
        #expect(begin.contains("engine: binding.engine, model: values.model"))
        #expect(begin.contains("guard let engine = host.registry.engine(binding.engine)"))
        // What's sent, in Prompt, describes a typed prompt on the selected
        // engine: it is given the chips, so the one that goes elsewhere says so.
        let whatsSent = body(of: "func showWhatsSent(", in: try source("App/Wiring/ContextWiring.swift"))
            .joined(separator: "\n")
        #expect(whatsSent.contains("chips: session.state == .prompt ? session.chips : []"), "\(whatsSent)")
    }

    /// The values turn carries the chip's own instruction — never the fixed
    /// prompt a bound action is written with — and the sanitiser keeps a
    /// link only from the selection exactly as that turn sent it (M8
    /// integration; lane B's notes 2 and 3).
    @Test func theValuesTurnCarriesTheChipsInstructionAndTheSentSelection() throws {
        let begin = body(of: "func begin(action:", in: try source(Self.wiring))
        let instruction = begin.firstIndex { $0.contains("PromptBuilder.actValuesInstruction(for: action, language:") }
        let request = begin.firstIndex { $0.contains("PromptBuilder.actValuesRequest(") }
        #expect(instruction != nil && request != nil)
        if let instruction, let request {
            #expect(instruction < request)
            #expect(begin[request ... min(request + 1, begin.count - 1)].contains { $0.contains("instruction: instruction)") })
        }
        let given = begin.filter { $0.contains("sentSelection:") }
        #expect(given.count == 1 && given.first?.contains("sentSelection: PromptBuilder.actValuesSelection(selection)")
            == true, "the sanitiser is told another selection than the one sent: \(given)")
        // Nothing of the session's other inputs reaches the values turn.
        for word in ["voices.", "memory.", "context.", "capture.", "skill"] {
            #expect(!begin.contains { $0.contains("PromptBuilder.") && $0.contains(word) }, "\(word)")
        }
        #expect(begin.contains { $0.contains("skillNames: [], memoryIDs: []") })
        #expect(begin.contains { $0.contains("images: [],") })
    }

    /// The values are parsed and sanitised off the main actor, and only
    /// applied back on it to the invocation they were asked for, still on
    /// screen, not stopped, still without a card (CLAUDE.md pattern 5).
    @Test func theValuesAreCheckedOffTheMainActorAndReCheckedAfter() throws {
        let lines = try source(Self.wiring)
        let arrived = body(of: "func valuesArrived(", in: lines)
        #expect(arrived.contains { $0.contains("Task.detached") })
        #expect(arrived.contains { $0.contains("Self.check(reply, binding: binding, sentSelection: sentSelection") })
        #expect(lines.contains { $0.contains("private nonisolated static func check(") })
        // The parser and the sanitiser run in `check` alone.
        let check = body(of: "static func check(", in: lines)
        for call in ["ActValuesParser.parse(", "ActSanitiser.sanitise("] {
            #expect(lines.filter { $0.contains(call) }.count == 1, "\(call) is called outside check")
            #expect(check.contains { $0.contains(call) }, "\(call)")
        }
        let checked = body(of: "func valuesChecked(", in: lines)
        let guardLine = checked.firstIndex { $0.contains("current === invocation") }
        let shown = checked.firstIndex { $0.contains("showActCard(") }
        #expect(guardLine != nil && shown != nil)
        if let guardLine, let shown {
            #expect(guardLine < shown)
            let guarded = checked[guardLine ... min(guardLine + 1, checked.count - 1)].joined()
            for condition in ["isOnScreen(invocation)", "!invocation.stopped", "actCard == nil"] {
                #expect(guarded.contains(condition), "\(condition)")
            }
        }
    }

    /// Lane B's opt-in store is the one auto asks: assembled in memory only
    /// when simulated and in `UserDefaults` otherwise, given to `ActWiring`
    /// once, written only by the save — the mode switch and the send
    /// confirmation through `ActAutoOptIn.make` — and pruned after every load
    /// of `actions.json` (M8 integration; lane C's note 1).
    @Test func theOptInStoreIsLaneBsAndWiredThrough() throws {
        let registry = body(of: "static func assemble(simulated:", in: try source("App/EngineRegistry.swift"))
        let memoryOnly = registry.firstIndex { $0.contains("actOptIns: ActAutoOptInStore(writes: false)") }
        let production = registry.firstIndex { $0.contains("productionEngines(builtInPlugins: builtInPlugins)") }
        let written = registry.firstIndex { $0.contains("actOptIns: ActAutoOptInStore(writes: true)") }
        #expect(memoryOnly != nil && production != nil && written != nil)
        if let memoryOnly, let production, let written { #expect(memoryOnly < production && production <= written) }

        #expect(body(of: "init(access:", in: try source("App/Coordinator.swift"))
            .contains { $0.contains("act = ActWiring(optIns: registry.actOptIns)") })
        let wiring = try source(Self.wiring)
        #expect(wiring.contains { $0.contains("let optIns: any ActOptInStore") })
        #expect(wiring.contains { $0.contains("extension ActAutoOptInStore: ActOptInStore {}") })
        // No other store stands in for it anywhere in App.
        let app = root.appendingPathComponent("App")
        let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        var conformances = 0
        for file in files {
            conformances += codeLines(of: try String(contentsOf: file, encoding: .utf8))
                .filter { $0.contains(": ActOptInStore") || $0.contains(", ActOptInStore") }.count
        }
        #expect(conformances == 1, "\(conformances) types conform to ActOptInStore")

        // Auto asks it, for this binding as the action the chip ran — the
        // one whose prompt the values turn was built from — and the save
        // makes it from the action as written and read back: the one digest,
        // over the action's prompt, title and modes too (the full M8
        // review's CARD-5).
        let decide = body(of: "func decideAuto(", in: wiring)
        #expect(decide.contains { $0.contains("optIns.optIn(for: invocation.actionID)") })
        #expect(decide.contains { $0.contains("covers(binding, of: invocation.action)") })
        #expect(decide.contains { $0.contains("requestShape: Self.shape(ready.autoVerdict)") })
        let begin = body(of: "func begin(action:", in: wiring)
        #expect(begin.contains { $0.contains("Invocation(number: invocationCounter, action: action, binding: binding") })
        #expect(begin.contains { $0.contains("PromptBuilder.actValuesInstruction(for: action, language:") })
        #expect(wiring.contains { $0.contains("let action: Action") })

        // The save writes it — set for auto, removed for manual.
        let save = body(of: "func saveBinding(", in: try source(Self.connect))
        let made = save.firstIndex { $0.contains("ActAutoOptIn.make(action: action, sendConfirmed:") }
        let set = save.firstIndex { $0.contains("optIns.set(optIn)") }
        let removed = save.firstIndex { $0.contains("optIns.remove(actionID: action.id)") }
        #expect(made != nil && set != nil && removed != nil)
        #expect(save.contains { $0.contains("binding.mode == .auto") })
        #expect(save.contains { $0.contains("sendConfirmed: draft.sendConfirmed") })
        for line in try source(Self.connect) + wiring where line.contains("optIns.set(") {
            #expect(line.contains("optIns.set(optIn)"), "another write of an opt-in: \(line)")
        }
        #expect((try source(Self.connect) + wiring).filter { $0.contains("optIns.set(") }.count == 1)

        // Every load of `actions.json` prunes it.
        #expect(body(of: "func actionsLoaded(", in: wiring).contains { $0.contains("optIns.prune(keeping: ids)") })
        let actions = try source("App/Wiring/ActionsWiring.swift")
        for signature in ["func reload()", "func addBound("] {
            let lines = body(of: signature, in: actions)
            let load = lines.firstIndex { $0.contains("store.load()") || $0.contains("store.addBound(") }
            let prune = lines.firstIndex { $0.contains("host?.act.actionsLoaded(Set(store.actions.map(\\.id)))") }
            #expect(load != nil && prune != nil, "\(signature)")
            if let load, let prune { #expect(load < prune, "\(signature)") }
        }
    }

    /// A close, sleep and quit end the act.
    @Test func everyEndOfTheSessionEndsTheAct() throws {
        let turns = try source("App/Coordinator+Turns.swift")
        #expect(body(of: "func endSessionAndIdle(", in: turns).contains { $0.contains("act.sessionEnded()") })
        #expect(body(of: "func enginesWillStop(", in: turns).contains { $0.contains("act.enginesWillStop()") })
        #expect(body(of: "func shutdown()", in: try source("App/Coordinator.swift"))
            .contains { $0.contains("await act.shutdown()") })
        #expect(try source("App/Coordinator+Callbacks.swift").contains { $0.contains("commitAct:") })
    }

    /// A chip bound to a tool never becomes a text turn.
    @Test func aBoundChipActsAndIsNeverATurn() throws {
        let run = body(of: "func runChip(", in: try source("App/Coordinator+Request.swift"))
        let act = run.firstIndex { $0.contains("if let binding = action.actBinding") }
        let turn = run.firstIndex { $0.contains("beginTurn(") }
        #expect(act != nil && turn != nil)
        if let act, let turn {
            #expect(act < turn)
            #expect(run[act + 1 ..< turn].contains { $0.contains("return") })
        }
    }

    /// The act session is reached through `ActWiring` alone, and nothing in
    /// App writes `updatedPermissions` or sends `mcp_call`/`mcp_status`.
    @Test func theActSessionIsReachedThroughActWiringAlone() throws {
        let app = root.appendingPathComponent("App")
        let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        #expect(files.count > 20)
        let allowed = ["EngineRegistry.swift", "ActWiring.swift", "ActWiring+Connect.swift"]
        for file in files {
            let lines = codeLines(of: try String(contentsOf: file, encoding: .utf8))
            if !allowed.contains(file.lastPathComponent) {
                #expect(!lines.contains { names($0, "actSession") }, "\(file.lastPathComponent) reaches the act session")
            }
            for word in ["updatedPermissions", "mcp_call", "mcp_status"] {
                #expect(!lines.contains { $0.contains(word) }, "\(file.lastPathComponent) names \(word)")
            }
        }
    }

    /// The act files touch no turn state: the values run is `+Turns`' (as
    /// `requestNamesNoTurnStateField` holds `+Request`).
    @Test func theActFilesNameNoTurnStateField() throws {
        for path in [Self.wiring, Self.connect, Self.entry, Self.connections, Self.conversation, Self.connectCard] {
            for line in try source(path) {
                for field in turnStateFields where names(line, field) {
                    Issue.record("\(path) names the turn-state field `\(field)`: \(line)")
                }
            }
        }
    }

    /// No act value, field, reply, label or name is logged in the clear: a
    /// public interpolation is a case name or a count.
    @Test func nothingOfAnActIsLoggedInTheClear() throws {
        // `reason.rawValue`: why a pending connect went, a case name (2026-11-17).
        let allowedPublic = ["refusal.label", "violation.label", "String(describing: refusal)", "reason.rawValue"]
        var seen = 0
        for path in [Self.wiring, Self.connect, Self.connections, Self.conversation, Self.connectCard] {
            for line in try source(path) where line.contains("privacy: .public") {
                var rest = Substring(line)
                while let open = rest.range(of: "\\(") {
                    let after = rest[open.upperBound...]
                    guard let close = after.range(of: ", privacy: .public)") else { break }
                    let expression = String(after[..<close.lowerBound])
                    if !expression.contains("privacy:") {
                        seen += 1
                        #expect(allowedPublic.contains(expression), "\(path) logs `\(expression)` in the clear")
                    }
                    rest = after[close.upperBound...]
                }
            }
        }
        #expect(seen >= 3, "only \(seen) public interpolations found — the scan is not seeing them")
    }

    // MARK: - The act conversation (the owner's block of 2026-11-12; the build spec §6, §9)

    /// Every App file, as code lines.
    private static func appFiles() throws -> [(name: String, lines: [String])] {
        let app = root.appendingPathComponent("App")
        let files = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil)?
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" } ?? []
        #expect(files.count > 20)
        return try files.map { ($0.lastPathComponent, codeLines(of: try String(contentsOf: $0, encoding: .utf8))) }
    }

    /// Only the typed field routes. `ActRoute.decide` is asked once in App, in
    /// `send`, of the field's own words; a chip, a follow-up and the act's own
    /// wiring never reach it, and only `send` begins a conversation.
    @Test func theRouteReadsTheFieldAlone() throws {
        var routes: [String] = []
        var begins: [String] = []
        for file in try Self.appFiles() {
            routes += file.lines.filter { $0.contains("ActRoute.decide(") }.map { _ in file.name }
            begins += file.lines.filter { $0.contains("act.beginConversation(") }.map { _ in file.name }
        }
        #expect(routes == ["Coordinator+Request.swift"], "\(routes)")
        #expect(begins == ["Coordinator+Request.swift"], "\(begins)")
        let request = try source("App/Coordinator+Request.swift")
        let send = body(of: "func send(_ text:", in: request)
        #expect(send.contains { $0.contains("ActRoute.decide(typed: prompt, connections:") }, "\(send)")
        #expect(send.contains { $0.contains("act.beginConversation(typed: prompt, connections: connections)") },
                "\(send)")
        for signature in ["func runChip(", "func sendFollowUp(", "func regenerate(", "func replay("] {
            let lines = body(of: signature, in: request)
            #expect(!lines.isEmpty, "\(signature)")
            #expect(!lines.contains { $0.contains("ActRoute") || $0.contains("beginConversation") }, "\(signature)")
        }
    }

    /// The route asks what the footer asks, so the key and the hint cannot
    /// differ: in Prompt, in Read or Edit, over text, and never with a
    /// screenshot waiting, which an act would drop unseen (decision L22).
    @Test func anActWaitsForNothingTheFooterDoesNot() throws {
        let send = body(of: "func send(_ text:", in: try source("App/Coordinator+Request.swift"))
        for part in ["session.state == .prompt", "mode == .read || mode == .edit", "selection?.hasText == true",
                     "!session.hasUnsentAttachment"]
        {
            #expect(send.contains { $0.contains(part) }, "the route does not ask \(part)")
        }
        let route = send.firstIndex { $0.contains("ActRoute.decide(") }
        let turn = send.firstIndex { $0.contains("beginTurn(") }
        #expect(route != nil && turn != nil)
        if let route, let turn { #expect(route < turn) }
    }

    /// The first message comes only from `PromptBuilder.actConversationMessage`:
    /// the words, the selection in its frame and its context, nothing else — no
    /// `TurnInputs`, so no memory, skill or screenshot. One request is made in
    /// App, of that message, and started; the reply is `PromptBuilder.actFollowUp`'s,
    /// whose message is `followUp`'s word for word (`PromptBuilderActFollowUpTests`).
    @Test func theFirstMessageComesOnlyFromPromptBuilder() throws {
        var made: [String] = []
        var messages: [String] = []
        for file in try Self.appFiles() {
            made += file.lines.filter { $0.contains("ActConversationRequest(") }
            messages += file.lines.filter { $0.contains("actConversationMessage(") }
        }
        #expect(made.count == 1 && made.first?.contains("ActConversationRequest(scope: scope, message: message)") == true,
                "\(made)")
        #expect(messages.count == 1, "\(messages)")
        let lines = try source(Self.conversation)
        let begin = body(of: "func beginConversation(", in: lines)
        let message = begin.firstIndex { $0.contains("guard let message = PromptBuilder.actConversationMessage(") }
        let request = begin.firstIndex { $0.contains("ActConversationRequest(scope: scope, message: message)") }
        let started = begin.firstIndex { $0.contains("session.startConversation(request)") }
        #expect(message != nil && request != nil && started != nil, "\(begin)")
        if let message, let request, let started { #expect(message < request && request < started) }
        #expect(!lines.contains { $0.contains("TurnInputs(") || $0.contains("makeTurnInputs") })
        // Nothing of the session's other inputs reaches it.
        for word in ["voices.", "memory.", "capture.", "skill"] {
            #expect(!begin.contains { $0.contains("PromptBuilder.") && $0.contains(word) }, "\(word)")
            #expect(!begin.contains { $0.contains("host.\(word)") }, "\(word)")
        }
        #expect(begin.contains { $0.contains("skillNames: [], memoryIDs: []") && $0.contains("actionTitle: nil") })
        let reply = body(of: "func followUp(", in: lines)
        #expect(reply.contains { $0.contains("PromptBuilder.actFollowUp(prompt: words)") }, "\(reply)")
        #expect(reply.contains { $0.contains("session.send(followUp)") }, "\(reply)")
        // Only with Claude selected: the selected engine is checked first.
        #expect(begin.contains { $0.contains("host.registry.selected == .claude") }, "\(begin)")
    }

    /// A hold is sanitised off the main actor, and on the way back the
    /// conversation and that very hold are checked again before anything is
    /// drawn or sent (CLAUDE.md pattern 5): by its own number, so another
    /// call's end meanwhile never drops it, and a hold gone never draws.
    @Test func aHoldIsCheckedAgainAfterItsAwait() throws {
        let lines = try source(Self.conversation)
        let arrived = body(of: "private func holdArrived(", in: lines)
        #expect(arrived.contains { $0.contains("Task.detached") }, "\(arrived)")
        // The proposal's own sanitising, which reads its fixed values too
        // (the act review's AC-FROZEN-SANITISE) — never the bound path's.
        #expect(arrived.contains { $0.contains("ActSanitiser.sanitise(proposal, sentSelection: selection") })
        let guardLine = arrived.firstIndex { $0.contains("guard let self, self.conversation === conversation") }
        let decided = arrived.firstIndex { $0.contains("sanitisedHold(") && !$0.contains("func ") }
        #expect(guardLine != nil && decided != nil, "\(arrived)")
        if let guardLine, let decided {
            #expect(guardLine < decided)
            let guarded = arrived[guardLine ..< decided].joined()
            for condition in ["self.conversation === conversation", "conversation.open", "!conversation.ended",
                              "!conversation.cancelled", "conversation.holds[ready.requestID]?.sequence == sequence"]
            {
                #expect(guarded.contains(condition), "the hold is not checked for \(condition)")
            }
        }
        #expect(lines.filter { $0.contains("ActSanitiser.sanitise(") }.count == 1)
        #expect(arrived.contains { $0.contains("conversation.holdCounter += 1") })
        #expect(!lines.contains { $0.contains("generation") }, "a count shared by every hold drops one for another's end")
    }

    /// The one way to an unread write: `ActAlways.verdict`'s `.allow`, with the
    /// sanitised values, the facts read as they stand — `askedByGlint` among
    /// them, so a call someone else's rule asked about never goes without a
    /// press.
    @Test func autoCommitsOnlyOnActAlwaysAllow() throws {
        let lines = try source(Self.conversation)
        #expect(lines.filter { $0.contains("ActAlways.verdict(") }.count == 1)
        let calls = lines.indices.filter { names(lines[$0], "sendUnread") && !lines[$0].contains("func ") }
        #expect(calls.count == 1, "the unread write is reached from \(calls.count) places")
        if let call = calls.first {
            #expect(lines[call - 1].contains("case .allow:"), "\(lines[call - 1])")
            #expect(lines[call].contains("values: sanitised.values"))
        }
        let held = body(of: "private func sanitisedHold(", in: lines).joined(separator: "\n")
        // The facts read as they stand — `askedByGlint` beside the rule, where
        // the card's own copy of it cannot answer for the verdict's.
        let facts = held.components(separatedBy: "ActAlways.Facts(").dropFirst().first ?? ""
        #expect(facts.contains("rule: rule, askedByGlint: ready.askedByGlint, requestShape: shape"), "\(facts)")
        for fact in ["requestShape: shape", "report: sanitised.report",
                     "frozenAddresses: proposal.frozenAddresses",
                     "invocationLive: conversation.open && conversation.live",
                     "turnedDownThisTurn: model.turnedDownThisTurn", "unreadThisTurn: model.unreadThisTurn"]
        {
            #expect(held.contains(fact), "ActAlways is not told \(fact)")
        }
        // ActAuto's `.measured` comes from `.mayAllow` alone, in one place.
        #expect(held.contains("let shape = Self.shape(ready.autoVerdict)"))
    }

    /// A hold with `askedByGlint == false` is never committed without a press:
    /// the only allow written without one is `sendUnread`'s, which only
    /// `ActAlways`' `.allow` reaches, and every press is judged by the key rule
    /// first, against when the card was drawn — and, from M10a, against its
    /// reading time on screen (`ActCardSighting.commitFrom`, fed the queue's
    /// stamp `hold.shownAt` and the session's sighting of this very card —
    /// `SessionModel.actCardSighting`, none while a list covers it, never the
    /// conversation's own, which the card's view updates only after the list
    /// is drawn (the M10a lane P1 review's F1); THREAT-MODEL T24).
    @Test func someoneElsesAskIsNeverCommittedWithoutAPress() throws {
        let lines = try source(Self.conversation)
        let allows = lines.filter { $0.contains("decide(.allow(") }
        #expect(allows.count == 2, "\(allows)")
        let unread = body(of: "private func sendUnread(", in: lines)
        #expect(unread.contains { $0.contains("session.decide(.allow(token, values: input))") })
        let pressed = body(of: "private func answerHead(", in: lines)
        let sighting = pressed.firstIndex {
            $0.contains("let readyAt = ActCardSighting.commitFrom(drawnAt: hold.shownAt,")
                && $0.contains("sighting: host.session.actCardSighting,")
        }
        let ofThisCard = pressed.firstIndex { $0.contains("card: card.id)") }
        let rule = pressed.firstIndex { $0.contains("ActRules.keyMayCommit(key, readyAt: readyAt)") }
        let allow = pressed.firstIndex { $0.contains("decide(.allow(token, values: input)") }
        #expect(sighting != nil && ofThisCard != nil && rule != nil && allow != nil, "\(pressed)")
        if let sighting, let ofThisCard, let rule, let allow {
            #expect(sighting <= ofThisCard && ofThisCard < rule && rule < allow)
        }
        #expect(!pressed.contains { $0.contains("readyAt: hold.shownAt)") }, "the bare stamp no longer decides")
        #expect(!lines.contains { $0.contains("actConversation?.sighting") },
                "a sighting read past the list that covers the card")
        #expect(pressed.contains { $0.contains("ActAlways.pressApproves(card: card, keyMayCommit: mayCommit)") })
        #expect(pressed.contains { $0.contains("card.commitProblem") })
        #expect(pressed.contains { $0.contains("card.status == .ready") })
        // The card shows whose ask it was; App passes it through untouched.
        #expect(lines.contains { $0.contains("askedByGlint: ready.askedByGlint)") && $0.contains("shape: shape") })
    }

    /// Always allow's rule is stored only once its call has gone: a refusal, a
    /// vendor's error or a "may have happened" leaves none, nor does an allow
    /// the session would not write. Settings is the only other writer.
    @Test func theRuleIsStoredOnlyOnSent() throws {
        var writes: [String] = []
        for file in try Self.appFiles() {
            writes += file.lines.filter { $0.contains("toolRules?.set(") }.map { "\(file.name): \($0)" }
        }
        #expect(writes.count == 2, "\(writes)")
        #expect(writes.contains { $0.contains("ActWiring+Conversation.swift") && $0.contains("set(.allow, for: tool)") })
        #expect(writes.contains { $0.contains("ActWiring+Connections.swift") && $0.contains("set(rule, for: tool)") })
        let lines = try source(Self.conversation)
        let ended = body(of: "private func callEnded(", in: lines)
        let sent = ended.firstIndex { $0.contains("if case .sent = outcome, let tool {") }
        let kept = ended.firstIndex { $0.contains("keepAlwaysAllow(tool)") }
        #expect(sent != nil && kept != nil, "\(ended)")
        if let sent, let kept { #expect(kept == sent + 1) }
        #expect(lines.filter { $0.contains("keepAlwaysAllow(") && !$0.contains("func ") }.count == 1)
        // The press asks for one; what the session would not write unasks it.
        #expect(body(of: "private func answerHead(", in: lines)
            .contains { $0.contains("if alwaysAllow { conversation.ruleOnSent[hold.ready.toolUseID]") })
        let decide = body(of: "private func decide(", in: lines)
        for label in ["case .notReady:", "case .stale:", "case let .rejected(refusal):"] {
            #expect(branch(label, in: decide).contains { $0.contains("clearRule(for: decision, in: conversation)") },
                    "\(label)")
        }
    }

    /// A change typed, Cancel and a reply never approve anything.
    @Test func aChangeNeverCommits() throws {
        let lines = try source(Self.conversation)
        for signature in ["func typedChange(", "func declinePressed(", "func followUp("] {
            let answer = body(of: signature, in: lines)
            #expect(answer.count > 3, "\(signature)")
            for word in [".allow(", "Allow", "commit"] {
                #expect(!answer.contains { $0.contains(word) }, "\(signature) says \(word)")
            }
        }
        #expect(body(of: "func typedChange(", in: lines).contains { $0.contains("decide(.change(") })
        #expect(body(of: "func declinePressed(", in: lines).contains { $0.contains("decide(.decline(") })
        let callbacks = try source("App/Coordinator+Callbacks.swift")
        for wired in ["typedActChange: { [weak self] text in self?.act.typedChange(text) }",
                      "alwaysAllowAct: { [weak self] press in self?.act.alwaysAllowPressed(press) }",
                      "declineAct: { [weak self] in self?.act.declinePressed() }",
                      "actFollowUp: { [weak self] text in self?.act.followUp(text) }"]
        {
            #expect(callbacks.contains { $0.contains(wired) }, "\(wired)")
        }
    }

    /// Every end of the session ends the conversation: a close cancels it, and
    /// sleep and quit go through the same doors as the chip's act.
    @Test func everyEndOfTheSessionEndsTheConversation() throws {
        let wiring = try source(Self.wiring)
        #expect(body(of: "func sessionEnded(", in: wiring).contains { $0.contains("conversationSessionEnded()") })
        let sleep = body(of: "func enginesWillStop(", in: wiring)
        #expect(sleep.contains { $0.contains("conversationWillSleep()") }, "\(sleep)")
        #expect(sleep.contains { $0.contains("chipSessionEnded()") }, "\(sleep)")
        #expect(body(of: "func shutdown()", in: wiring).contains { $0.contains("conversation?.open = false") })
        #expect(body(of: "func activityElsewhere(", in: wiring).contains { $0.contains("conversation?.live = false") })
        let ended = body(of: "func conversationSessionEnded(", in: try source(Self.conversation))
        #expect(ended.contains { $0.contains("conversation.open = false") })
        #expect(ended.contains { $0.contains("await session?.cancel()") })
        // "May have happened" reaches the menu bar whatever the popover shows.
        let handle = body(of: "private func handle(", in: try source(Self.conversation))
        let end = branch("case let .ended(end):", in: handle).joined(separator: "\n")
        #expect(end.contains("note(.mayHaveHappened(label:"), "\(end)")
        #expect(!end.contains("if onScreen { note("), "the note waits for the popover")
    }

    /// Sleep does not close the popover, so a conversation it cancels stays
    /// open there — no longer live, answering nothing more — and the session's
    /// last word reaches it: never a conversation that looks alive and drops
    /// what is typed into it (the review's F4). Nothing on the sleep path
    /// closes it, and only Glint's own close or quit does.
    @Test func sleepDrawsTheConversationsEnd() throws {
        let wiring = try source(Self.wiring)
        let sleep = body(of: "func enginesWillStop(", in: wiring)
        #expect(!sleep.contains { $0.contains("conversationSessionEnded()") || $0.contains(" sessionEnded()") },
                "sleep closes the conversation: \(sleep)")
        #expect(!body(of: "func chipSessionEnded(", in: wiring).contains { $0.contains("conversation") })
        let lines = try source(Self.conversation)
        let willSleep = body(of: "func conversationWillSleep(", in: lines)
        for part in ["conversation.live = false", "conversation.cancelled = true", "await session?.cancel()"] {
            #expect(willSleep.contains { $0.contains(part) }, "sleep does not do \(part): \(willSleep)")
        }
        #expect(!willSleep.contains { $0.contains("open = false") }, "\(willSleep)")
        var closes: [String] = []
        for file in try Self.appFiles() {
            closes += file.lines.filter { $0.contains("conversation.open = false") || $0.contains("conversation?.open = false") }
                .map { "\(file.name): \($0)" }
        }
        #expect(closes.count == 2, "\(closes)")
        #expect(body(of: "func conversationSessionEnded(", in: lines).contains { $0.contains("conversation.open = false") })
        #expect(body(of: "func shutdown()", in: wiring).contains { $0.contains("conversation?.open = false") })
        // A cancelled conversation answers nothing more, and draws no card.
        for signature in ["private func answerHead(", "func declinePressed(", "func typedChange(", "func followUp("] {
            let guarded = body(of: signature, in: lines).prefix(4).joined()
            #expect(guarded.contains("!conversation.cancelled"), "\(signature)")
        }
        #expect(body(of: "private func holdArrived(", in: lines).contains { $0.contains("!conversation.cancelled") })
    }

    /// ⏎ clears the field before it hands over the words: a reply or a change
    /// that cannot go puts them back, whatever stopped it (F4).
    @Test func wordsThatCannotGoAreGivenBack() throws {
        let lines = try source(Self.conversation)
        for signature in ["func typedChange(", "func followUp("] {
            let answer = body(of: signature, in: lines)
            let open = answer.firstIndex { $0.contains("guard ") }
            let back = answer.firstIndex { $0.contains("giveBack(text)") }
            let decided = answer.firstIndex { $0.contains("decide(.change(") || $0.contains("session.send(") }
            #expect(open != nil && back != nil && decided != nil, "\(signature)")
            if let open, let back, let decided {
                #expect(open < back && back < decided, "\(signature) gives nothing back where its guard fails")
                #expect(answer[open ..< back].contains { $0.contains("else {") }, "\(signature)")
            }
        }
        let back = body(of: "private func giveBack(", in: lines).joined(separator: "\n")
        #expect(back.contains("host?.session.promptText.isEmpty == true"), "a draft typed since is never replaced")
        #expect(back.contains("host?.session.promptText = text"))
        // A change that reached the session and wrote nothing — not ready,
        // stale or rejected — gives its words back too, after the switch over
        // every answer, and with no session at all (the act review's F7).
        let decide = body(of: "private func decide(", in: lines)
        let noSession = decide.firstIndex { $0.contains("guard let session else {") }
        let after = decide.firstIndex { $0.contains("if answer != .written, onScreen, let text { giveBack(text) }") }
        let awaited = decide.firstIndex { $0.contains("await session.decide(decision)") }
        let switched = decide.firstIndex { $0.contains("switch answer {") }
        #expect(noSession != nil && after != nil && awaited != nil && switched != nil, "\(decide)")
        if let noSession, let awaited { #expect(decide[noSession ..< awaited].contains { $0.contains("giveBack(text)") }) }
        if let switched, let after { #expect(switched < after) }
        // Only the one give-back: no branch restores the field its own way.
        #expect(!decide.contains { $0.contains("promptText = text") }, "\(decide)")
        #expect(lines.filter { $0.contains("promptText = text") }.count == 1)
    }

    /// What's sent's sentence is made from the very lists the conversation's
    /// process is set up with, and the user's own rules — never the defaults'
    /// (the act review's AC-WHATSSENT).
    @Test func whatsSentIsMadeFromTheConversationsLists() throws {
        let begin = body(of: "func beginConversation(", in: try source(Self.conversation))
        let lists = begin.firstIndex { $0.contains("let lists = ActToolLists.make(connections: named, store: rules)") }
        let scope = begin.firstIndex { $0.contains("ActConversationScope.make(connections: named, lists: lists") }
        let reach = begin.firstIndex {
            $0.contains("host.session.actConversationReach(ActConversationReach.make(connections: named, lists: lists,")
        }
        #expect(lists != nil && scope != nil && reach != nil, "\(begin)")
        if let lists, let scope, let reach { #expect(lists < scope && scope < reach) }
        #expect(begin.contains { $0.contains("overrides: rules.overrides") }, "\(begin)")
        #expect(begin.filter { $0.contains("ActToolLists.make(") }.count == 1, "one set of lists, for both")
    }

    /// Discovery spawns a `claude`: only with Claude selected, one at a time,
    /// and only once it answers that it is set up, so a ChatGPT user starts no
    /// process.
    @Test func discoveryRunsOnlyWithClaudeSelected() throws {
        let path = "App/Wiring/ActWiring+Connections.swift"
        let discover = body(of: "func discoverConnections(", in: try source(path))
        let selected = discover.firstIndex { $0.contains("host.registry.selected == .claude") }
        let asked = discover.firstIndex { $0.contains("registry.statuses[.claude]") }
        let spawned = discover.firstIndex { $0.contains("session.discover()") }
        #expect(selected != nil && asked != nil && spawned != nil, "\(discover)")
        if let selected, let asked, let spawned { #expect(selected < asked && asked < spawned) }
        #expect(discover.contains { $0.contains("connectionsTask == nil") }, "\(discover)")
        #expect(body(of: "func launch()", in: try source(Self.wiring)).contains { $0.contains("discoverConnections()") })
        #expect(body(of: "func select(_ id:", in: try source("App/EngineRegistry.swift"))
            .contains { $0.contains("selectionChanged?(id)") })
        let delegate = try source("App/AppDelegate.swift")
        #expect(delegate.contains { $0.contains("registry.selectionChanged =") })
        #expect(delegate.contains { $0.contains("act.discoverConnections()") })
        let library = body(of: "func routeDidChange(", in: try source("App/Companion/LibrarySettings.swift"))
        #expect(library.contains { $0.contains("act.discoverConnections()") }, "\(library)")
    }

    /// With ChatGPT selected What's sent says ChatGPT, so the words must go there:
    /// `send` and the footer read the one list, it holds every connection only
    /// while Claude is selected, and it is published again when the selection
    /// moves.
    @Test func aChatGPTUsersWordsNeverRoute() throws {
        let path = "App/Wiring/ActWiring+Connections.swift"
        let lines = try source(path)
        let routable = body(of: "var routableConnections", in: lines)
        #expect(routable.contains { $0.contains("ActRoute.routable(connectionsStore?.connections ?? []")
                && $0.contains("host.registry.selected") }, "\(routable)")
        let publish = body(of: "func publishConnections()", in: lines)
        #expect(publish.contains { $0.contains("host?.session.actConnections = routableConnections") }, "\(publish)")
        let send = body(of: "func send(_ text:", in: try source("App/Coordinator+Request.swift"))
        #expect(send.contains { $0.contains("connections: act.routableConnections") }, "\(send)")
        let delegate = try source("App/AppDelegate.swift")
        let closure = try #require(delegate.firstIndex { $0.contains("registry.selectionChanged =") })
        let next = Array(delegate[closure ..< min(closure + 4, delegate.count)])
        #expect(next.contains { $0.contains("act.publishConnections()") }, "\(next)")
        #expect(next.contains { $0.contains("act.discoverConnections()") }, "\(next)")
    }

    /// A listing of nothing, or one still connecting, keeps what was known: the
    /// cache has one writer, through the rule.
    @Test func aListingKeepsWhatWasKnown() throws {
        var writers: [String] = []
        for file in try Self.appFiles() {
            writers += file.lines.filter { $0.contains(".replace(") && $0.contains("connectionsStore") }
        }
        #expect(writers.count == 1, "\(writers)")
        #expect(writers.first?.contains("ActConnectionsCache.merged(listed, over:") == true, "\(writers)")
    }

    /// What left `connected` takes its Always allow overrides with it, only
    /// from a listing: a refusal, a busy session or an engine not set up prunes
    /// nothing.
    @Test func aListingPrunesWhatLeft() throws {
        let listed = body(of: "private func connectionsListed(", in: try source(Self.connections))
        let servers = branch("case let .servers(servers, _)?:", in: listed)
        let still = servers.firstIndex { $0.contains("if let still = ActConnectionsCache.stillConnected(in: listed) {") }
        let pruned = servers.firstIndex { $0.contains("toolRules?.pruneAllows(stillConnected: still)") }
        #expect(still != nil && pruned != nil, "\(servers)")
        if let still, let pruned { #expect(still < pruned) }
        #expect(!branch("case let .refused(refusal)?:", in: listed).contains { $0.contains("prune") })
        #expect(!branch("case nil:", in: listed).contains { $0.contains("prune") })
    }

    /// Claude Code 2.1.323's built-in plugins (ENGINES §4f): one
    /// `UserDefaults` store, made only in the live assembly, given to both
    /// Claude readers — the read-only engine and the act session — so what
    /// one learns the other's next spawn turns off. The simulated assembly has
    /// none: it spawns nothing.
    @Test func theBuiltInPluginStoreIsSharedByBothClaudeReaders() throws {
        let file = try source("App/EngineRegistry.swift")
        let registry = body(of: "static func assemble(simulated:", in: file)
        let made = registry.indices.filter { registry[$0].contains("let builtInPlugins = UserDefaultsBuiltInPluginStore()") }
        let simulatedEnd = registry.firstIndex { $0.contains("actToolRules: ActToolRuleStore(writes: false)") }
        #expect(made.count == 1, "\(registry)")
        if let made = made.first, let simulatedEnd { #expect(simulatedEnd < made, "the simulated assembly made a store") }
        #expect(file.filter { $0.contains("UserDefaultsBuiltInPluginStore(") }.count == 1)
        #expect(registry.contains { $0.contains("productionEngines(builtInPlugins: builtInPlugins)") })
        // Since lane A part 2 the act session's own learn store follows it
        // (`UserDefaultsClaudeActLearnStore`, ENGINES §4.12), made only here,
        // and lane W's breaker store on the line after.
        let session = registry.firstIndex {
            $0.contains("actSession: ClaudeActSession(configuration: .init(builtInPlugins: builtInPlugins,")
        }
        let actLearned = registry.firstIndex { $0.contains("actLearned: actLearned,") }
        let actBreakers = registry.firstIndex { $0.contains("actBreakers: actBreakers)),") }
        let actMade = registry.firstIndex { $0.contains("let actLearned = UserDefaultsClaudeActLearnStore()") }
        #expect(session != nil && actLearned != nil && actBreakers != nil && actMade != nil, "\(registry)")
        if let session, let actLearned, let actBreakers {
            #expect(actLearned == session + 1)
            #expect(actBreakers == actLearned + 1)
        }
        if let actMade, let simulatedEnd { #expect(simulatedEnd < actMade, "the simulated assembly made a store") }
        #expect(file.filter { $0.contains("UserDefaultsClaudeActLearnStore(") }.count == 1)
        let engines = body(of: "private static func productionEngines(builtInPlugins:", in: file)
        let claude = engines.firstIndex { $0.contains(".claude: ClaudeCodeEngine(configuration: .init(") }
        // Since lane A the read-only engine's own learn store follows it
        // (`UserDefaultsClaudeLearnStore`, ENGINES §4.12).
        let store = engines.firstIndex { $0.contains("builtInPlugins: builtInPlugins,") }
        let learn = engines.firstIndex { $0.contains("learnStore: UserDefaultsClaudeLearnStore())") }
        #expect(claude != nil && store != nil && learn != nil, "\(engines)")
        if let claude, let store, let learn {
            #expect(store == claude + 1)
            #expect(learn == store + 1)
        }
    }

    /// Lane A part 2 (CA-10, the review's S2-9): a refusal GlintEngines calls
    /// Claude Code having changed (`ActRefusal.isCLIChange` — an unseen
    /// inbound request, a `can_use_tool` it cannot read, a setup refusal on a
    /// version no act completed on) is said as "Claude Code changed…" before
    /// any case is mapped, so none of them can reach "didn't set up the action
    /// as Glint asked". Mutation: move the line after the `switch`, or drop it
    /// — red.
    @Test func aCLIChangeIsSaidBeforeAnyCaseIsMapped() throws {
        let stop = body(of: "static func stop(_ refusal: ActRefusal, vendor: String)", in: try source("App/Wiring/ActWiring.swift"))
        let change = stop.firstIndex { $0.contains("if refusal.isCLIChange { return .cliChanged }") }
        let mapped = stop.firstIndex { $0.contains("return switch refusal {") }
        #expect(change != nil && mapped != nil, "\(stop)")
        if let change, let mapped { #expect(change < mapped) }
        #expect(stop.contains { $0.contains("case .cliChanged, .cliShape: .cliChanged") })
    }

    /// The tool rules are assembled with the act session: in memory only when
    /// simulated, in `UserDefaults` otherwise; and what earlier designs kept is
    /// removed at a live launch only.
    @Test func theToolRulesAreAssembledWithTheSession() throws {
        let registry = body(of: "static func assemble(simulated:", in: try source("App/EngineRegistry.swift"))
        let memoryOnly = registry.firstIndex { $0.contains("actToolRules: ActToolRuleStore(writes: false)") }
        let retired = registry.firstIndex { $0.contains("ActRetiredPreferences.remove(from: .standard)") }
        let production = registry.firstIndex { $0.contains("productionEngines(builtInPlugins: builtInPlugins)") }
        let written = registry.firstIndex { $0.contains("actToolRules: ActToolRuleStore(writes: true)") }
        #expect(memoryOnly != nil && retired != nil && production != nil && written != nil, "\(registry)")
        if let memoryOnly, let retired, let production, let written {
            #expect(memoryOnly < retired && retired < production && production < written)
        }
        let settings = try source(Self.connections)
        for function in ["func setRule(", "func setWebReadsUnasked(", "func resetRules("] {
            let lines = body(of: function, in: settings)
            #expect(lines.contains { $0.contains("toolRules?.") }, "\(function)")
            #expect(lines.contains { $0.contains("publishRules()") }, "\(function)")
        }
    }

    /// A chip bound to a tool is hidden in 1.0 and its code kept: the filter
    /// runs before any chip is made, and Settings › Actions draws no flow.
    @Test func boundChipsAreNotOffered() throws {
        let chips = body(of: "func chips() ->", in: try source("App/Wiring/ActionsWiring.swift"))
        let filter = chips.firstIndex { $0.contains(".filter { $0.actBinding == nil }") }
        let made = chips.firstIndex { $0.contains("ChipItem(") }
        #expect(filter != nil && made != nil, "\(chips)")
        if let filter, let made { #expect(filter < made) }
        let library = try source("App/Companion/LibrarySettings.swift")
        #expect(library.contains { $0.contains("act: nil,") }, "\(library)")
        #expect(library.contains { $0.contains("ConnectionsPane(state: services.coordinator.act.connectionsState)") })
    }
}
