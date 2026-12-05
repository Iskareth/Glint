//  SessionModel+Act.swift — act mode in the popover (M8 lane C; DESIGN
//  decisions 190–193): the Act state, the line it shows while the values
//  turn writes the fields, the Review card, and its status as the act
//  session moves it. `Coordinator` [App] calls these from `Coordinator+Act`;
//  every rule they follow is `ActCardModel`'s and `KeyMap`'s.

import Foundation
import GlintCore

/// The Act state's line while there is no card.
public enum ActLine: Sendable, Equatable {
    /// "Writing the fields for ENG triage…": the values turn is running.
    case writing(String)
    /// Why the act stopped before there was a card: nothing was sent.
    case stopped(String)
    /// "This may have happened — check ENG triage." — the act's last word
    /// came before its card (the M8 review's COMMIT-1, CARD-4): the act
    /// process and the values turn run at once, and a call something else
    /// approved can end first. It outranks a stop: "nothing was sent" is
    /// never said over it.
    case mayHaveHappened(String)

    public var text: String {
        switch self {
        case let .writing(text), let .stopped(text), let .mayHaveHappened(text): text
        }
    }
}

/// What App does after an act session's event (`SessionModel.applyActEvent`).
public enum ActEventOutcome: Sendable, Equatable {
    /// Nothing more: the act goes on, or the card says how it ended.
    case continues
    /// The act is over before its card: stop the values turn, which has no
    /// card left to fill.
    case stopValues
}

/// What the act session said while there was no card yet (the M8 review's
/// COMMIT-1, CARD-4, CARD-10). The act process and the values turn run at
/// once (the design's §0), so the act can turn Ready, be withdrawn, expire or
/// end before the values are in. Every event is kept, in order, and moves
/// `status` by the card's own rule (`ActCardModel.Status.after`): the card,
/// when it comes, is moved through the same events, so it is drawn as the act
/// stands — never Ready for a request the CLI took back, never waiting on a
/// process that has ended — and an end before it is said at once.
public struct ActBeforeCard: Sendable, Equatable {
    /// Every event since the act began, in order.
    public private(set) var events: [ActCardEvent] = []
    /// Where the act stands, as a card would say it.
    public private(set) var status: ActCardModel.Status = .waiting

    public init() {}

    public mutating func record(_ event: ActCardEvent, label: String) {
        events.append(event)
        status = status.after(event, label: label)
    }

    /// `card`, made from the values, moved through everything said before it.
    public func applied(to card: ActCardModel) -> ActCardModel {
        var card = card
        for event in events { card.apply(event) }
        return card
    }
}

/// Where an act writes, as What's sent says it: `Writes to: ENG triage
/// (save_issue)` (DESIGN decision 196). The label is the user's; the tool its
/// own name. Never a url or an id.
public struct ActDisclosure: Sendable, Equatable {
    public let label: String
    public let tool: String
    /// A conversation's: what its rules let Claude do without asking.
    public let reach: ActConversationReach
    /// The engine the conversation acts with: what What's sent names.
    public let engine: EngineID

    public init(label: String, tool: String, reach: ActConversationReach = .defaults, engine: EngineID = .claude) {
        self.label = label
        self.tool = tool
        self.reach = reach
        self.engine = engine
    }
}

/// What an act conversation's rules let Claude do without asking, as What's
/// sent says it (`Copy.Context.canUse`): read off the very lists its process
/// is set up with (`ActToolLists`), never the defaults — a write the user set
/// to Always allow can go unread, and a lookup that opens web addresses asks
/// unless the user let it run (the act review's AC-WHATSSENT).
public struct ActConversationReach: Sendable, Equatable {
    /// Lookups that open web addresses (`ActToolKind.webRead`) in the
    /// conversation.
    public enum WebLookups: Sendable, Equatable {
        /// None of its tools is one.
        case none
        /// Each asks first.
        case ask
        /// At least one runs without asking.
        case unasked
    }

    /// A lookup that opens no web address runs without asking.
    public var looksUpUnasked: Bool
    public var webLookups: WebLookups
    /// A write is set to Always allow: up to three a message go unread
    /// (`ActAlways`).
    public var changesUnasked: Bool

    public init(looksUpUnasked: Bool, webLookups: WebLookups, changesUnasked: Bool) {
        self.looksUpUnasked = looksUpUnasked
        self.webLookups = webLookups
        self.changesUnasked = changesUnasked
    }

    /// What the default rules allow, before the lists are made.
    public static let defaults = ActConversationReach(looksUpUnasked: true, webLookups: .none, changesUnasked: false)

    /// The reach of `lists`, the process's own, for `connections`: a read in
    /// the allow list looks things up unasked — a web read there opens web
    /// addresses unasked — a web read in the ask list asks, and a write in the
    /// ask list that `overrides` sets to Always allow may go unread. A tool in
    /// no list is not loaded and says nothing.
    public static func make(connections: [ActConnection], lists: ActToolLists,
                            overrides: [String: ActToolRule]) -> ActConversationReach
    {
        let allowed = Set(lists.allowed)
        let asked = Set(lists.asked)
        var reach = ActConversationReach(looksUpUnasked: false, webLookups: .none, changesUnasked: false)
        for connection in connections {
            for tool in connection.tools {
                let kind = ActToolRules.kind(toolName: tool, serverName: connection.name)
                if allowed.contains(tool) {
                    if kind == .webRead { reach.webLookups = .unasked } else { reach.looksUpUnasked = true }
                } else if asked.contains(tool) {
                    if kind == .webRead, reach.webLookups == .none { reach.webLookups = .ask }
                    if kind == .write, overrides[tool] == .allow { reach.changesUnasked = true }
                }
            }
        }
        return reach
    }

    /// ChatGPT's reach (acting with ChatGPT, §6): what its own rules — the
    /// ones its conversation keeps for its life — let it do unasked, each
    /// tool by its own names (`ActToolRef`). A read they allow looks things
    /// up unasked, a web read they allow opens web addresses unasked, a web
    /// read that asks asks, and a write set to Always allow may go unread. A
    /// name that makes no ref of the rules' engine is not one it can call,
    /// and says nothing.
    public static func make(connections: [ActConnection], rules: ActToolRuleSet) -> ActConversationReach {
        var reach = ActConversationReach(looksUpUnasked: false, webLookups: .none, changesUnasked: false)
        for connection in connections {
            for tool in connection.tools {
                guard let ref = ActToolRef(engine: rules.engine, connection: connection.name, tool: tool) else {
                    continue
                }
                let kind = ref.kind
                switch rules.rule(for: ref) {
                case .allow where kind == .write: reach.changesUnasked = true
                case .allow where kind == .webRead: reach.webLookups = .unasked
                case .allow: reach.looksUpUnasked = true
                case .ask where kind == .webRead: if reach.webLookups == .none { reach.webLookups = .ask }
                case .ask, .never: break
                }
            }
        }
        return reach
    }
}

extension SessionModel {
    /// A chip bound to a tool was pressed: Prompt → Act. The chip's title
    /// stands where a sent prompt would, with `engineNote` — ` · Claude`
    /// while another engine is selected, since the values turn runs on the
    /// binding's (DESIGN decision L18; the M8 review's BINDINGS-3); the
    /// fields are being written. The prompt field, the chips, any list and
    /// any card go.
    public func beginAct(sentPrompt: String, label: String, disclosure: ActDisclosure, engineNote: String?) {
        closeMemoryCard()
        closeList()
        state = .act
        self.sentPrompt = sentPrompt
        sentPromptEngineNote = engineNote
        statusLineOverride = nil
        error = nil
        isThinking = false
        canRegenerate = false
        resultIsApplicable = false
        endedUnderStop = false
        actConversation = nil
        boundActCard = nil
        connectCard = nil
        actBeforeCard = ActBeforeCard()
        actLine = .writing(Copy.Act.writing(label: label))
        actDisclosure = disclosure
        clearField()
        result.beginTurn()
        focus = .field
    }

    /// The values are written and sanitised: the card — moved through
    /// everything the act session said before it (`ActBeforeCard`), so it
    /// is drawn as the act stands — focus on its first editable field, and
    /// no default button. Not after the act ended or stopped before it. A
    /// bound chip's card only: a conversation's cards are its queue's
    /// (`enqueueActCard`).
    public func showActCard(_ card: ActCardModel) {
        guard state == .act, actConversation == nil, actLine.map(Self.isWriting) ?? true else { return }
        let shown = actBeforeCard.applied(to: card)
        boundActCard = shown
        actBeforeCard = ActBeforeCard()
        actLine = nil
        focus = shown.editableFieldIndices.first.map(FocusTarget.actField) ?? .field
        announce(shown.statusSentence)
    }

    /// The act stopped before there was a card: one sentence, nothing sent —
    /// never over a "may have happened", which stands.
    public func stopActBeforeCard(_ sentence: String) {
        guard state == .act, actCard == nil else { return }
        if case .mayHaveHappened? = actLine { return }
        actLine = .stopped(sentence)
        announce(sentence)
    }

    /// The act session moved the act. On the card: its status, which
    /// VoiceOver hears when it changes. Before the card (the M8 review's
    /// COMMIT-1, CARD-4): kept for the card (`ActBeforeCard`), and an end is
    /// said at once — "may have happened" over anything the line said, a
    /// refusal only over "Writing the fields…" (Glint's own stop stands) —
    /// with `.stopValues`, since no card will follow.
    @discardableResult
    public func applyActEvent(_ event: ActCardEvent) -> ActEventOutcome {
        guard state == .act else { return .continues }
        guard var card = actCard else { return actEventBeforeCard(event) }
        let before = card.status
        card.apply(event)
        actCard = card
        if card.status != before {
            // Leaving the editable statuses, the keyboard leaves the fields
            // only if they are gone; read-only, they can still be selected.
            announce(card.statusSentence)
        }
        return .continues
    }

    private func actEventBeforeCard(_ event: ActCardEvent) -> ActEventOutcome {
        let label = actDisclosure?.label ?? ""
        actBeforeCard.record(event, label: label)
        let line: ActLine
        switch actBeforeCard.status {
        case .waiting, .ready, .sending, .withdrawing, .expired:
            // Not over: the card, when the values come, says it.
            return .continues
        case let .mayHaveHappened(sentence):
            line = .mayHaveHappened(sentence)
        case .sent, .vendorError:
            // An allow needs a card, so a call that ran before one was
            // someone else's: never "Done", never "nothing was sent".
            line = .mayHaveHappened(Copy.Act.mayHaveHappened(.otherCall, label: label))
        case let .refused(sentence):
            guard case .writing? = actLine else { return .stopValues }
            line = .stopped(sentence)
        }
        if actLine != line {
            actLine = line
            announce(line.text)
        }
        return .stopValues
    }

    /// The user edited a model-filled field. Only while the card is
    /// editable; a frozen or absent field is never written.
    public func setActFieldText(_ index: Int, _ text: String) {
        guard var card = actCard, card.status.isEditable, card.fields.indices.contains(index),
              card.fields[index].fieldClass == .modelFilled, card.fields[index].text != text
        else { return }
        card.fields[index].text = text
        card.problem = nil
        actCard = card
    }

    /// ⌘⏎ found something wrong with the card as it is, or the act session
    /// would not take its values: the card stays, and says why.
    public func showActProblem(_ sentence: String) {
        guard var card = actCard else { return }
        card.problem = sentence
        actCard = card
        announce(sentence)
    }

    /// Why an action that asked for auto shows the card, or why a held call
    /// did not go unread (`ActAlways`).
    public func setActAutoNote(_ note: String?) {
        guard var card = actCard else { return }
        card.autoNote = note
        actCard = card
    }

    /// A field of the card took the keyboard — a click, or AppKit's own
    /// focus change — so focus follows it, as the prompt field's does.
    public func focusActField(_ index: Int) {
        guard state == .act, actCard?.editableFieldIndices.contains(index) == true,
              focus != .actField(index) else { return }
        focus = .actField(index)
    }

    private static func isWriting(_ line: ActLine) -> Bool {
        if case .writing = line { return true }
        return false
    }
}

// MARK: - The act conversation (the owner's block of 2026-11-12; the build spec §6, §9)

extension SessionModel {
    /// The prompt field's words routed to an act (`ActRoute`): Prompt → Act,
    /// connecting to `connections` (their whole names). The sent prompt is the
    /// words; the field stays below, where the user keeps talking; What's sent
    /// names the connections Claude can use.
    public func beginActConversation(sentPrompt: String, connections: [String], engine: EngineID = .claude) {
        closeMemoryCard()
        closeList()
        let names = connections.map { ActProposal.connectionName($0, engine: engine) }
        state = .act
        self.sentPrompt = sentPrompt
        sentPromptEngineNote = nil
        statusLineOverride = nil
        error = nil
        isThinking = false
        canRegenerate = false
        resultIsApplicable = false
        endedUnderStop = false
        boundActCard = nil
        actBeforeCard = ActBeforeCard()
        actLine = nil
        connectCard = nil
        actDisclosure = ActDisclosure(label: Copy.Act.names(names, shown: nil), tool: "", engine: engine)
        actConversation = ActConversationModel(connections: names, engine: engine)
        result.beginTurn()
        focus = .field
        announce(Copy.Act.Conversation.connecting(names), priority: .low)
    }

    /// A reply went: the sent prompt is its words, Claude's answer begins
    /// again, and the message's steps are its own. Never on a typed change,
    /// which is part of the turn it changes.
    public func beginActFollowUp(sentPrompt: String) {
        guard state == .act, actConversation?.phase == .idle else { return }
        self.sentPrompt = sentPrompt
        actConversation?.followUp()
        result.beginTurn()
        focus = .field
    }

    /// What the conversation's rules let Claude do without asking, once App
    /// has made its lists: What's sent says it from here on.
    public func actConversationReach(_ reach: ActConversationReach) {
        guard state == .act, let disclosure = actDisclosure, disclosure.tool.isEmpty else { return }
        actDisclosure = ActDisclosure(label: disclosure.label, tool: "", reach: reach)
    }

    /// The pre-flight passed and the first message went.
    public func actConnected() {
        actConversation?.connected()
    }

    /// A read began: the live line says which.
    public func actLooking(_ step: ActStep) {
        actConversation?.looking(step)
    }

    /// A held call's card joins the queue. The keyboard stays where the user
    /// is — in the field, where a change is typed — and VoiceOver hears the
    /// card's question when it is the one on screen.
    public func enqueueActCard(_ card: ActCardModel) {
        guard state == .act, actConversation != nil else { return }
        let wasEmpty = actConversation?.head == nil
        actConversation?.enqueue(card)
        if wasEmpty, actConversation?.head?.id == card.id { announce(card.title) }
    }

    /// The allow for card `id` was written: it is being sent.
    public func actCardCommitted(id: String) {
        actConversation?.committed(id: id)
        keepActFocusValid()
    }

    /// A held call went unread (`ActAlways`), with every word it sent.
    public func actSendingUnread(_ step: ActStep, words: [String]) {
        actConversation?.sendingUnread(step, words: words)
    }

    /// Call `id` (its `tool_use_id`) ended.
    public func actCallEnded(id: String, _ outcome: ActStep.Outcome) {
        let before = actConversation?.head?.id
        actConversation?.callEnded(id: id, outcome)
        keepActFocusValid()
        if let head = actConversation?.head, head.id != before { announce(head.title) }
    }

    /// The CLI withdrew held request `requestID`.
    public func actHoldWithdrawn(requestID: String) {
        actConversation?.holdWithdrawn(requestID: requestID)
        keepActFocusValid()
    }

    /// The turn ended: idle, a reply next. `note` when it was not simply an
    /// answer.
    public func actTurnEnded(note: String?) {
        actConversation?.turnEnded(note: note)
        keepActFocusValid()
        if let note { announce(note) }
    }

    /// The conversation is over: its last word, which "may have happened"
    /// outranks. The field goes; Esc closes.
    public func actConversationEnded(_ end: ActConversationModel.End, offersReport: Bool = false) {
        guard actConversation != nil else { return }
        actConversation?.ended(end, offersReport: offersReport)
        if case .ended = actConversation?.phase { focus = .field }
        keepActFocusValid()
        if let end = actConversation?.end, end != .closed { announce(Copy.Act.Conversation.ended(end)) }
    }

    /// The folded lookups, opened or closed.
    public func toggleActTrail() {
        actConversation?.trailOpen.toggle()
    }

    /// A decided card's fold, opened or closed (M10a, card B).
    public func toggleActFold(_ id: String) {
        actConversation?.toggleFold(id)
    }

    /// "Tell Glint's maker" is drawn under the ended conversation's stop, in
    /// the Act state (lane W, AL-5): a stop in the ring.
    var showsReportLink: Bool {
        state == .act && actConversation?.phase == .ended && actConversation?.offersReport == true
    }

    /// The folds the keyboard reaches, in the order they are drawn: the
    /// steps' folds, then the head card's once it is decided, then any in
    /// the closing lines (M10a lane P1; lane C's question — Tab could not
    /// reach a fold). Only in the Act state, only folds on screen.
    var actFoldIDs: [String] {
        guard state == .act, let conversation = actConversation else { return [] }
        func ids(_ lines: [ActStepLine]) -> [String] {
            lines.compactMap { line in
                if case let .fold(fold) = line { return fold.id }
                return nil
            }
        }
        var folds = ids(conversation.stepLines)
        if actCardLines != nil, let card = actCard, card.isFolded { folds.append(card.sendingFold.id) }
        folds += ids(conversation.closingLines)
        return folds
    }

    /// The head card's view saw it come on screen, or leave it
    /// (`ActCardSightingAnchor`; THREAT-MODEL T24): what ⌘⏎ is held to.
    /// Written only when it changes. **A card under an open list is not on
    /// screen** (`listCoversConversation`): the list takes the
    /// conversation's place, so a report of coming on screen then is dropped
    /// — the view is told so too (`ActCardView`), and says the card left.
    public func actCardSeen(_ id: String, onScreen: Bool) {
        guard state == .act, var conversation = actConversation else { return }
        if onScreen, listCoversConversation { return }
        guard conversation.sawCard(id, onScreen: onScreen, at: .now) else { return }
        actConversation = conversation
    }

    /// **What ⌘⏎, Approve and Always allow are held to** (App's
    /// `answerHead`; `ActCardSighting.commitFrom`): the conversation's
    /// sighting of its head card — none while a list covers the
    /// conversation, whatever the card's view last said (the M10a lane P1
    /// review's F1, K1; THREAT-MODEL T24). The list hides the card at once,
    /// and the view's report that it left comes after the next update; this
    /// holds in between; the view's report that it is back, once the list
    /// has closed, starts the reading time again.
    public var actCardSighting: ActCardSighting? {
        guard state == .act, !listCoversConversation else { return nil }
        return actConversation?.sighting
    }

    /// The working line while an act conversation runs (M10a; DESIGN decision
    /// 332): what Claude is doing, and what its rules let it do unasked — the
    /// reach sentence, built from the very lists the process runs with
    /// (`ActConversationReach`, THREAT-MODEL T37). Nil once the turn is over.
    public var actWorkingLine: ActWorkingLine? {
        guard state == .act, let conversation = actConversation else { return nil }
        return ActWorkingLine.make(conversation: conversation, disclosure: actDisclosure)
    }

    /// Focus on an editor or a button of a card that has gone, or on the field
    /// once it has, returns to what is still there.
    ///
    /// **A list over the conversation keeps the keyboard** (the M10a final
    /// review's L1; decision 339): its rows are in no ring, so a card's
    /// event while What's sent is open — a read ending, a card sent, a hold
    /// withdrawn, the turn's end — once moved the keyboard to the field and
    /// left the list up, and Tab then walked into the card it hides, where ␣
    /// declined a call no one could see. Under the list the keyboard stays
    /// on its row, or goes to it from anywhere else; the list closes only
    /// as the user closes it.
    func keepActFocusValid() {
        guard state == .act, let actConversation else { return }
        if listCoversConversation, let list {
            if Self.isListRow(focus) { return }
            if !list.rows.isEmpty {
                focus = .listRow(list.focusedIndex)
                return
            }
        }
        guard !focusOrder.contains(focus) else { return }
        // Once it has ended there is nothing to type in: the keyboard rests,
        // and only a Tab takes it to What's sent.
        focus = actConversation.phase == .ended ? .field : focusOrder.first ?? .field
    }
}

// MARK: - The card's lines

/// One line of the Review card, as it is drawn and counted (DESIGN decision
/// 192): the view frames each at the height `PopoverLayout.actCardLineHeight`
/// gives it, so the arithmetic that places the panel counts what is drawn.
/// **Every word sent is drawn** (the M8 review's CARD-2, CARD-3): an editor
/// is as tall as its text, a frozen literal and a quiet line wrap whole, and
/// a sentence with no line cap (`maxLines: nil`) is counted and drawn whole;
/// past the result area's cap the card's scrolled lines scroll and its pinned
/// lines stay (`ActCardModel.scrolledLines`, `pinnedLines`).
public enum ActCardLine: Sendable, Equatable {
    /// The verb in words.
    case heading(String)
    /// Card B's eyebrow (M10a): `Needs your OK`, small and quiet, over the
    /// question.
    case eyebrow(String)
    /// Card B's question beside the connection's badge (M10a): `Create a
    /// Linear issue?`, wrapped whole.
    case request(title: String, badge: String)
    /// Card B once decided (M10a): one flat line, which opens to list what it
    /// held (`ActFold`).
    case fold(ActFold)
    /// A quiet line, wrapped whole: the label and destination, the
    /// provenance, Not set, the auto line.
    case detail(String)
    /// A model-filled field: its name, and its editor — as tall as `text`,
    /// and never fewer than `minLines` lines.
    case field(index: Int, name: String, text: String, minLines: Int)
    /// A frozen field: its name and its literal, read-only, wrapped whole.
    case frozen(name: String, value: String)
    /// A typed act's fixed field: its name over its value, read-only, wrapped
    /// whole. Changed by typing, which restarts the act.
    case fixed(name: String, value: String)
    /// A wrapping line: what sanitising did, who is reached, the residue —
    /// up to `maxLines`, or whole when `nil`.
    case note(String, maxLines: Int?)
    /// A line to read before ⌘⏎: the CLI's reason, why auto did not go, a
    /// problem the last ⌘⏎ found — up to `maxLines`, or whole when `nil`.
    case warning(String, maxLines: Int?)
    /// The status sentence, whole.
    case status(String)
    /// The vendor's reply, inert.
    case reply(String)
    /// A typed act's preview: Cancel, Approve and, where it is offered,
    /// Always allow.
    case buttons(approveLive: Bool, offersAlwaysAllow: Bool)
    /// A ChatGPT step's fixed value with findings: drawn as `fixed`, with
    /// `ActMarks`' stretches marked for the eye.
    case checked(name: String, value: String, links: [String])
    /// A step with no approve path (`ActCardModel.withheld`): why, in place of
    /// Approve, over Cancel alone. Typing a change still works.
    case withheld(String)
}

extension ActCardModel {
    /// How many lines a field's editor shows at least: a title two, a body
    /// five. It grows past them with its text (`PopoverLayout.actEditorHeight`).
    public static func editorLines(_ field: Field) -> Int {
        field.isLong ? 5 : 2
    }

    /// The card's lines, top to bottom, from the model alone.
    public var lines: [ActCardLine] { scrolledLines + pinnedLines }

    /// A conversation's preview, top to bottom (the build spec §5): the
    /// question; where it goes; what there is to read before ⌘⏎ — why it is not
    /// going unread, the CLI's reason verbatim, every link kept or removed —
    /// when there is anything; **every fixed leaf**, read-only; then one editor
    /// per string leaf. What is to be read and what cannot be edited stand
    /// above the editors: an editor is as tall as its text, which Claude wrote
    /// and the selection can steer, so nothing below one could be pushed out
    /// of view with ⌘⏎ live (the M8 review's CR-2). A fixed value has no cap
    /// either, so **the fixed lines go where the call goes first** — its
    /// destination leaves (`destinations`) — then every other one short line,
    /// then the longer ones: no fixed value Claude wrote, however long, stands
    /// above the destination or a short id, recipient or number (the review's
    /// AC-WHERE). Every word is still drawn. A superseded card is drawn whole
    /// and read-only, its editors as fixed lines.
    ///
    /// **Card B (M10a; DESIGN decision 330)**: the eyebrow `Needs your OK` and
    /// the question beside the connection's badge come before the where-line,
    /// and nothing else moves: the fixed lines are drawn as locked chips and
    /// the editors as boxes, in the same order. A folded card — decided — has
    /// no scrolled lines: its one line is pinned (`typedPinnedLines`).
    private var typedScrolledLines: [ActCardLine] {
        if isFolded { return [] }
        var lines: [ActCardLine] = isSuperseded
            ? [.heading(title), .detail(whereLine)]
            : [.eyebrow(Copy.Cards.needsYourOK), .request(title: title, badge: ActBadge.letters(for: vendor)),
               .detail(whereLine)]
        if !isSuperseded {
            if let autoNote { lines.append(.warning(autoNote, maxLines: nil)) }
            if let cliReason { lines.append(.warning(Copy.Act.cliReason(cliReason, engine: engine), maxLines: nil)) }
            if !report.isClean {
                lines += Copy.Act.sanitising(report, engine: engine).map { .note($0, maxLines: nil) }
            }
        }
        let fixed = fields.filter { if case .frozen = $0.fieldClass { true } else { false } }
        let going = fixed.filter { destinations.contains($0.path) }
        let rest = fixed.filter { !destinations.contains($0.path) }
        func isShort(_ field: Field) -> Bool { (field.text ?? "").isEmpty || ActTitle.isOneShortLine(field.text ?? "") }
        let short = rest.filter(isShort)
        let long = rest.filter { !isShort($0) }
        // A ChatGPT step with findings marks them in its fixed values (§8).
        let marks = engine == .chatgpt && !report.isClean && !isSuperseded
        for field in going + short + long {
            lines.append(marks ? .checked(name: field.name, value: field.text ?? "", links: ActMarks.links(of: report))
                : .fixed(name: field.name, value: field.text ?? ""))
        }
        // The short ones — a title, a name — first, so a long body cannot push
        // them out of view.
        let editable = fields.indices.filter { fields[$0].fieldClass == .modelFilled }
        for index in editable.filter({ !fields[$0].isLong }) + editable.filter({ fields[$0].isLong }) {
            let field = fields[index]
            lines.append(isSuperseded ? .fixed(name: field.name, value: field.text ?? "")
                : .field(index: index, name: field.name, text: field.text ?? "", minLines: 1))
        }
        return lines
    }

    /// Below them, in view whatever the scroller does: what the last ⌘⏎ found,
    /// a web read's warning beside its Always allow, the buttons while they
    /// mean anything, and the status when it has anything to say. Nothing
    /// under a superseded card.
    private var typedPinnedLines: [ActCardLine] {
        guard !isSuperseded else { return [] }
        // Decided: one flat line, `Sending to Linear…` (M10a, card B's fold).
        if isFolded { return [.fold(sendingFold)] }
        var lines: [ActCardLine] = []
        if let problem { lines.append(.warning(problem, maxLines: 2)) }
        if alwaysAllowOffered, status == .ready, let alwaysAllowWarning {
            lines.append(.warning(alwaysAllowWarning, maxLines: nil))
        }
        if status.isEditable {
            // Withheld: why, over Cancel alone, never Approve (M4).
            if let withheld {
                lines.append(.withheld(Copy.Act.stopped(.withheld(withheld))))
            } else {
                lines.append(.buttons(approveLive: status == .ready,
                                      offersAlwaysAllow: alwaysAllowOffered && status == .ready))
            }
        }
        if let line = typedStatusLine { lines.append(.status(line)) }
        if let reply, !reply.isEmpty { lines.append(.reply(reply)) }
        return lines
    }

    /// The lines that scroll past the result area's cap, top to bottom
    /// (research §2.5, and the M8 review's CR-2): the verb; the label with the
    /// destination; where the tool comes from; why auto did not go; the CLI's
    /// reason; anything sanitising found; every field — the model-filled ones
    /// editable, the frozen ones read-only, the absent ones named under Not
    /// set; that sanitising found nothing; who is reached; the residue.
    ///
    /// **What is to be read before ⌘⏎ stands above the fields.** An editor is
    /// as tall as its text, so anything after them moves with what the values
    /// turn wrote, which the selection can steer: below them, every link kept
    /// or removed, in full (constraint 3), and the CLI's reason, verbatim
    /// (constraint 4), could be pushed out of view with ⌘⏎ live.
    public var scrolledLines: [ActCardLine] {
        if style == .typed { return typedScrolledLines }
        var lines: [ActCardLine] = [.heading(verb)]
        lines.append(.detail(destination.isEmpty ? label : label + Copy.separator + destination))
        lines.append(.detail(provenance))
        if let autoNote { lines.append(.warning(autoNote, maxLines: 2)) }
        if let cliReason { lines.append(.warning(Copy.Act.cliReason(cliReason), maxLines: nil)) }
        if !report.isClean {
            lines += Copy.Act.sanitising(report).map { .note($0, maxLines: nil) }
        }
        for (index, field) in fields.enumerated() {
            switch field.fieldClass {
            case .modelFilled:
                lines.append(.field(index: index, name: field.name, text: field.text ?? "",
                                    minLines: Self.editorLines(field)))
            case .frozen:
                lines.append(.frozen(name: field.name, value: field.text ?? ""))
            case .absent:
                break
            }
        }
        if let notSet = Copy.Act.notSet(notSet) { lines.append(.detail(notSet)) }
        if report.isClean {
            lines += Copy.Act.sanitising(report).map { .note($0, maxLines: nil) }
        }
        lines.append(.note(reach, maxLines: nil))
        lines.append(.note(residue, maxLines: nil))
        return lines
    }

    /// The lines that stay in view below the scroller, whatever it does (the
    /// review's CR-2): a problem the last ⌘⏎ found; that auto sent it; the
    /// status; the vendor's reply. They are the answer to a press, which has
    /// nothing else in view to change.
    public var pinnedLines: [ActCardLine] {
        if style == .typed { return typedPinnedLines }
        var lines: [ActCardLine] = []
        if let problem { lines.append(.warning(problem, maxLines: 2)) }
        if sentWithoutReview, case .sent = status { lines.append(.detail(Copy.Act.sentWithoutReview)) }
        lines.append(.status(statusSentence))
        if let reply, !reply.isEmpty { lines.append(.reply(reply)) }
        return lines
    }
}

extension SessionModel {
    /// The card's lines in the Act state, or nil with no card.
    public var actCardLines: [ActCardLine]? {
        guard state == .act else { return nil }
        return actCard?.lines
    }

    /// The Act state's line, while there is no card.
    public var showsActLine: Bool { state == .act && actCard == nil && actLine != nil }

    /// The card's status as the keys and the footer read it: an act that
    /// stopped before its card is refused — nothing to cancel, Esc closes.
    var actCardStatusForKeys: ActCardModel.Status? {
        if let actCard { return actCard.status }
        switch actLine {
        case let .stopped(sentence)?: return .refused(sentence)
        case let .mayHaveHappened(sentence)?: return .mayHaveHappened(sentence)
        case .writing?, nil: return nil
        }
    }
}
