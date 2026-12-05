//  ActWiring+Connect.swift — Settings › Actions' "Connect an action to a
//  tool" (M8 lane C; the design's §0.3; DESIGN decision 195).
//
//  Runs the flow `ActConnectFlow` [UI] decides: discovery on the act session
//  (free, `/clear` only), learning a learned tool's fields only on the user's
//  press after the cost is on screen, `ActFields.bind` — the one way a
//  binding is made — and the write into `actions.json` (`ActionsWiring
//  .addBound`), then the auto opt-in, kept outside the file
//  (`ActAutoOptIn`). GlintEngines' answers are mapped into the flow's words
//  here; nothing is decided here.

import Foundation
import GlintCore
import GlintEngines
import GlintUI

extension ActWiring: ActConnectActions {
    func beginConnecting() {
        guard let session = host?.registry.actSession else { return }
        connect.flow = ActConnectFlow(step: .discovering)
        discovered = nil
        connectingTask?.cancel()
        connectingTask = Task { @MainActor [weak self] in
            let outcome = await session.discover()
            guard let self, connect.flow?.step == .discovering else { return }
            // Kept for the save: what a binding made from it keeps out of its
            // act process (PROCESS-1).
            discovered = outcome
            switch outcome {
            case let .servers(servers, others):
                connect.flow?.showConnectors(servers.map(Self.connector), otherServers: others.count)
            case let .refused(refusal):
                connect.flow?.step = .failed(Copy.Act.stopped(Self.stop(refusal, vendor: "")))
            }
        }
    }

    func chooseConnector(_ connector: ActConnectFlow.Connector) {
        connect.flow?.choose(connector)
    }

    func chooseTool(_ tool: ActConnectFlow.Tool, of connector: ActConnectFlow.Connector) {
        connect.flow?.choose(tool, of: connector)
    }

    /// `Learn its fields`, after the cost was on screen: one small Claude
    /// turn under `dontAsk`, which Claude Code refuses itself (§0.3).
    func learnFields() {
        guard case let .learnOffer(connector, tool)? = connect.flow?.step,
              let session = host?.registry.actSession
        else { return }
        // The learn's target names the tool alone; its input is never used.
        // Its lists keep the discovery's other servers and tools out from the
        // first spawn, as an act's do (PROCESS-1).
        let lists = discovered?.recipeLists(serverName: connector.name, toolName: tool.toolName)
        guard let target = try? ActTarget(serverName: connector.name, toolName: tool.toolName,
                                          constantInput: .object([:]), modelFilled: [],
                                          otherServers: lists?.otherServers ?? [], otherTools: lists?.otherTools ?? [])
        else {
            connect.flow?.step = .failed(Copy.ActConnect.learnRefused)
            return
        }
        connect.flow?.learning()
        connectingTask = Task { @MainActor [weak self] in
            let outcome = await session.learnFields(target)
            guard let self else { return }
            switch outcome {
            case let .fields(learned):
                connect.flow?.learned(learned.map { ActToolField(name: $0.name, kind: $0.kind) })
            case .refused(.breakerTripped):
                // Acting with Claude is off while its breaker holds (lane W):
                // learn is acting, and nothing spawned.
                connect.flow?.learnEnded(Copy.Act.stopped(.breakerTripped), violation: false)
            case .refused:
                connect.flow?.learnEnded(Copy.ActConnect.learnRefused, violation: false)
            case let .violation(_, spilled, ranUnasked):
                // The example call came back other than Claude Code's own
                // denial: the session tripped the breaker (CA-14), and the
                // card says where it may have run and that acting is off.
                let vendor = Copy.Act.vendor(connector.name)
                let sentence = ranUnasked && actIsTripped
                    ? Copy.Resilience.breakerTripped(.claude, connections: vendor)
                    : Copy.ActConnect.learnViolation(tool: tool.shortName, vendor: vendor)
                connect.flow?.learnEnded(sentence, violation: true)
                // The call may have run, and its reply is still on disk where
                // Glint would not remove it (PROCESS-5).
                if spilled { noteLeftOnDisk() }
            }
        }
    }

    /// `Save action`: the draft's fields, `ActFields.bind`, the file, then the
    /// opt-in. Any refusal stays on the draft, one sentence a reason.
    func saveBinding() {
        guard case let .draft(draft)? = connect.flow?.step, let host else { return }
        let fields: [ActField]
        switch draft.bindingFields() {
        case let .success(made): fields = made
        case let .failure(problems):
            connect.flow?.editDraft { $0.problems = problems.sentences }
            return
        }
        let title = draft.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, title.count <= ActionsFile.maxTitleCharacters, !title.contains(where: \.isNewline),
              !InvisibleCharacters.containsHidden(title)
        else {
            connect.flow?.editDraft { $0.problems = [Copy.ActConnect.titleNeeded] }
            return
        }
        var binding: ActBinding
        switch ActFields.bind(engine: .claude, serverName: draft.serverName, toolName: draft.toolName,
                              knownTable: draft.knownTable, fields: fields, label: draft.label, mode: draft.mode)
        {
        case let .bindable(made): binding = made
        case let .refused(problems):
            let sentences = problems.map(Copy.ActConnect.problem)
            connect.flow?.editDraft { $0.problems = sentences.isEmpty ? [Copy.ActConnect.problem(.toolNotBindable)]
                : sentences }
            return
        }
        // What this discovery listed besides the tool, kept with the binding
        // so its act's first process keeps them out (PROCESS-1); only names
        // the binding's rules take are listed.
        if let lists = discovered?.recipeLists(serverName: binding.serverName, toolName: binding.toolName),
           let listed = binding.withRecipeLists(otherServers: lists.otherServers, otherTools: lists.otherTools)
        {
            binding = listed
        }
        connect.flow?.step = .saving
        switch host.actions.addBound(title: title, binding: binding) {
        case let .success(action):
            // The mode switch and, for a tool that posts at once, the send
            // confirmation are the opt-in, kept outside `actions.json` and
            // bound to the digest of the action as written and read back —
            // its binding, prompt, title and modes (`ActAutoOptIn.make`);
            // Manual — or an opt-in the rules will not make — keeps none.
            if binding.mode == .auto, let optIn = ActAutoOptIn.make(action: action, sendConfirmed: draft.sendConfirmed) {
                optIns.set(optIn)
            } else {
                optIns.remove(actionID: action.id)
            }
            connect.flow?.step = .saved(title: title)
        case let .failure(notSaved):
            var back = draft
            back.problems = [notSaved.sentence]
            connect.flow?.step = .draft(back)
        }
    }

    func endConnecting() {
        connectingTask?.cancel()
        connectingTask = nil
        connect.flow = nil
        discovered = nil
    }

    func dismissActNote() {
        connect.note = nil
        attentionChanged(nil)
    }

    /// `DiscoveredServer` [Engines] as the flow names it.
    static func connector(_ server: DiscoveredServer) -> ActConnectFlow.Connector {
        ActConnectFlow.Connector(name: server.name, status: server.status, tools: server.tools,
                                 bindable: server.bindable)
    }
}
