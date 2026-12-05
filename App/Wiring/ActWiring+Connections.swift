//  ActWiring+Connections.swift — Settings › Connections, and what the field's
//  words may name (typed acts, 2026-11; the act conversation, the build spec
//  §7, §9; DESIGN decisions 265, 266).
//
//  Discovery is free, `/clear` only, and it spawns a `claude`, so it runs only
//  with Claude selected and answering that it is set up: a ChatGPT user starts
//  no process. It runs at launch, on a selection of Claude, when the pane opens
//  and on Refresh, one at a time. Names, statuses and tool names go into
//  `act.connections` and, read back strictly, everywhere else: the first
//  sentence of a session routes from the cache, with no spawn.
//
//  Nothing here signs in: the one button opens claude.ai's connectors page in
//  the browser, and Refresh reads the answer back. Each tool's rule is the
//  user's (`ActToolRuleStore` [Core]): Settings sets it, resets it, and turns
//  the web-reads switch. The rules are `ActRoute`'s, `ActToolRules`' and
//  `ConnectionsState`'s; this file runs them.
//
//  PER ENGINE (acting with ChatGPT, §6): with ChatGPT selected and acting with
//  it offered, the pane is ChatGPT's — its Experimental switch at the top and,
//  only while it is on, its own connections, rules and discovery, through its
//  own act session. **While it is off nothing of ChatGPT's is listed and no
//  discovery runs**; turning it off ends what its session was doing. Claude's
//  are exactly as they were.

import AppKit
import Foundation
import GlintCore
import GlintEngines
import GlintUI

extension ActWiring: ConnectionsActions {
    /// claude.ai's connectors page: a constant, never anything a connector or a
    /// model said (OWNER-CHECKS item 504 confirms the page).
    private static let connectorsPage = "https://claude.ai/settings/connectors"

    /// Discovery, if it may run and none is running. An act begun meanwhile
    /// waits for it (`openStream`): the act session runs one thing at a time.
    func discoverConnections() {
        if host?.registry.selected == .chatgpt {
            discoverChatGPTConnections()
            return
        }
        guard let host, host.registry.selected == .claude, connectionsTask == nil, let session else { return }
        let registry = host.registry
        connectionsState.refreshing = true
        connectionsTask = Task { @MainActor [weak self] in
            // Shared with any check already running; asked again because a
            // `claude` with no account would list nothing, over a good cache.
            await registry.refreshStatus(of: .claude)
            var outcome: ActDiscoveryOutcome?
            if case .ready = registry.statuses[.claude], registry.selected == .claude {
                outcome = await session.discover()
            }
            self?.connectionsListed(outcome, engine: .claude)
        }
    }

    /// ChatGPT's discovery, through its own act session: only with ChatGPT
    /// selected, **only while acting with it is on** — asked again after the
    /// status check — and only once it answers that it is set up, so a ChatGPT
    /// user who has not turned acting on starts no act process.
    private func discoverChatGPTConnections() {
        guard let host, host.registry.selected == .chatgpt, actingIsOn(.chatgpt), connectionsTask == nil,
              let session = session(for: .chatgpt)
        else { return }
        let registry = host.registry
        connectionsState.refreshing = true
        connectionsTask = Task { @MainActor [weak self] in
            await registry.refreshStatus(of: .chatgpt)
            var outcome: ActDiscoveryOutcome?
            if case .ready = registry.statuses[.chatgpt], registry.selected == .chatgpt,
               self?.actingIsOn(.chatgpt) == true
            {
                outcome = await session.discover()
            }
            self?.connectionsListed(outcome, engine: .chatgpt)
        }
    }

    /// What discovery answered, for the engine whose session listed it. Only a
    /// listing touches that engine's cache, and it keeps what was known
    /// (`ActConnectionsCache.merged`): a refusal, a busy session, an engine not
    /// set up or a listing of nothing leaves the list as it was. Freshness is
    /// `engine`'s: a listing or a refusal that lands after a switch to the
    /// other engine leaves the selected engine's as it was
    /// (`ActListingFreshness`).
    private func connectionsListed(_ outcome: ActDiscoveryOutcome?, engine: EngineID) {
        connectionsTask = nil
        connectionsState.refreshing = false
        switch outcome {
        case let .servers(servers, _)?:
            // What the Connect card may say "isn't connected" from (2026-11-17).
            if let host { listingFreshness.listed(engine: engine, selected: host.registry.selected) }
            let listed = servers.map { ActConnection(name: $0.name, status: $0.status, tools: $0.tools) }
            connectionsStore?.replace(ActConnectionsCache.merged(listed, over: connectionsStore?.connections(engine) ?? []),
                                      engine: engine)
            // What left `connected` takes its Always allow overrides with it:
            // the display name is all Glint has, and what comes back under it
            // may be another account (T29). Ask and Never stay — dropping them
            // would loosen. A listing of nothing says nothing. Each engine's
            // own: a ChatGPT listing never prunes Claude's.
            if let still = ActConnectionsCache.stillConnected(in: listed) {
                switch engine {
                case .claude: toolRules?.pruneAllows(stillConnected: still)
                case .chatgpt: toolRules?.pruneAllows(.chatgpt, stillConnected: still)
                }
            }
            publishConnections()
        case let .refused(refusal)?:
            log.notice("the connections were not listed: \(refusal.label, privacy: .public)")
            // The cache is what was, not what is: no Connect card from it.
            if let host { listingFreshness.refused(engine: engine, selected: host.registry.selected) }
            publishConnections()
        case nil:
            break
        }
    }

    /// The stored connections, read back strictly, to everything that shows them
    /// or decides by them. At launch, before any discovery: the cache routes. On
    /// a change of engine too, whose discovery may not run: the footer must never
    /// promise a preview that ⏎ would not give.
    func publishConnections() {
        // A change of engine since the last listing makes it stale for the
        // Connect card until the next (2026-11-17).
        if let host { listingFreshness.selected(host.registry.selected) }
        let engine = paneEngine
        connectionsState.engine = engine
        connectionsState.actingSwitchOffered = ActActingSwitch.isOffered(.chatgpt,
                                                                         hasActSession: session(for: .chatgpt) != nil)
        connectionsState.actingOn = actingIsOn(.chatgpt)
        // While acting with ChatGPT is off its pane lists nothing.
        connectionsState.connections = engine == .claude || actingIsOn(engine)
            ? connectionsStore?.connections(engine) ?? [] : []
        publishRules()
        host?.session.actConnections = routableConnections
        // A connect waiting for the user is Claude's: a switch away ends it
        // (`ActRoute.routable`'s rule, 2026-11-17).
        if host?.registry.selected != .claude { dropPendingConnect(.engineChanged) }
    }

    /// The user's tool rules, to the pane that shows them.
    func publishRules() {
        connectionsState.overrides = toolRules?.overrides ?? [:]
        connectionsState.chatGPTOverrides = toolRules?.rules(.chatgpt).overrides ?? [:]
        connectionsState.webReadsUnasked = toolRules?.webReadsUnasked(paneEngine) ?? false
    }

    /// The engine Settings › Connections shows: ChatGPT's while it is selected
    /// and acting with it is offered (`ActActingSwitch`), Claude's otherwise,
    /// as before.
    var paneEngine: EngineID {
        guard host?.registry.selected == .chatgpt,
              ActActingSwitch.isOffered(.chatgpt, hasActSession: session(for: .chatgpt) != nil)
        else { return .claude }
        return .chatgpt
    }

    /// What the field's words may name: **every connection** — a conversation
    /// can look things up with one whose tools only read, and one with no tools
    /// listed routes, to say why it cannot act. **And nothing unless Claude is
    /// selected** (`ActRoute.routable`): an act runs on Claude, and What's sent
    /// names the selected engine, so the two would differ about where the
    /// selection goes. The Connect card only on a listing the last discovery
    /// made (`ActListingFreshness`).
    ///
    /// With ChatGPT selected (§6): nothing without its act session, as
    /// before; while acting with it is off, only the off card, by the narrow
    /// grammar; while it is on, its own connections, and no Connect card.
    var routableConnections: ActRoute.Routable {
        guard let host else { return .nothing }
        if host.registry.selected == .chatgpt {
            return ActRoute.routable(connectionsStore?.connections(.chatgpt) ?? [], selected: .chatgpt,
                                     listingIsFresh: listingFreshness.isFresh,
                                     hasActSession: session(for: .chatgpt) != nil,
                                     experimental: actingIsOn(.chatgpt))
        }
        return ActRoute.routable(connectionsStore?.connections ?? [], selected: host.registry.selected,
                                 listingIsFresh: listingFreshness.isFresh)
    }

    // MARK: ConnectionsActions

    func refresh() {
        discoverConnections()
    }

    func connect(name _: String) {
        guard let page = URL(string: Self.connectorsPage) else { return }
        NSWorkspace.shared.open(page)
    }

    /// A tool's rule chosen in Settings, either engine's; `nil` returns it to
    /// its default. The next conversation's lists are made from it; one
    /// running keeps its own. Settings' one writer of a rule: Claude's by the
    /// full tool name, exactly as before, ChatGPT's by its ref.
    func setRule(_ rule: ActToolRule?, target tool: ActRuleTarget) {
        toolRules?.set(rule, for: tool)
        publishRules()
    }

    func setRule(tool: String, rule: ActToolRule?) {
        setRule(rule, target: .claude(tool))
    }

    func setRule(_ rule: ActToolRule?, for ref: ActToolRef) {
        guard ref.engine == .chatgpt, actingIsOn(.chatgpt) else { return }
        setRule(rule, target: .ref(ref))
    }

    /// The switch for lookups that open web addresses.
    func setWebReadsUnasked(_ on: Bool) {
        toolRules?.setWebReadsUnasked(on)
        publishRules()
    }

    /// ChatGPT's switch for lookups that open web addresses: its own.
    func setWebReadsUnasked(_ on: Bool, engine: EngineID) {
        guard engine == .chatgpt, actingIsOn(.chatgpt) else { return }
        toolRules?.setWebReadsUnasked(on, engine: .chatgpt)
        publishRules()
    }

    /// `Reset to defaults` on a connection: every override of its tools goes.
    func resetRules(connection: String) {
        toolRules?.resetRules(serverName: connection)
        publishRules()
    }

    /// ChatGPT's `Reset to defaults`: its own overrides of that connection.
    func resetRules(engine: EngineID, connection: String) {
        guard engine == .chatgpt else { return }
        toolRules?.resetRules(.chatgpt, connection: connection)
        publishRules()
    }

    /// Acting with ChatGPT turned on or off, only where the switch is offered.
    /// Off, whatever its session was doing ends — a discovery, a conversation
    /// — and nothing of it is listed; its session reads the switch again
    /// before every spawn. On, its connections are listed.
    func setActing(_ on: Bool, engine: EngineID) {
        guard engine == .chatgpt, let host,
              ActActingSwitch.isOffered(.chatgpt, hasActSession: session(for: .chatgpt) != nil)
        else { return }
        host.registry.actExperimental.set(on)
        publishConnections()
        guard on else {
            // A conversation it was running ends as a cancel ends it, and says
            // so where it is drawn.
            log.notice("acting with ChatGPT was turned off")
            Task { [chatGPT = session(for: .chatgpt)] in await chatGPT?.cancel() }
            return
        }
        log.notice("acting with ChatGPT was turned on")
        discoverConnections()
    }

    func dismissNote() {
        dismissActNote()
        connectionsState.note = nil
    }
}
