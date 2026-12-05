//  ActCardModel.swift — what the Review card shows (M8 design §0.5; research
//  §2.5; PLAN §3.9 constraints 4–6; DESIGN decisions 190–193).
//
//  One card per act, before anything is sent: the verb in words, with "as
//  you" for anything that posts; the destination — its frozen value and the
//  user's own label; where the tool comes from; the CLI's reason, verbatim,
//  when it gave one; anything sanitising found; every field with its class,
//  the model-filled ones editable; who is reached; the residue sentence; and,
//  always in view, the status — "Waiting for Linear…", Ready, or why not
//  (`ActCardModel.scrolledLines`, `pinnedLines`).
//
//  KEYS (§0.5; `KeyMap.actAction`): ⌘⏎ commits — only in `ready` (or
//  `expired`, where it starts again), and App lets it through only for a
//  key-down after the card turned Ready on screen, never a repeat, never
//  with marked IME text (GlintEngines' `ActRules.keyMayCommit`) — and ⏎
//  never does: in a field it is a new line. Esc closes, which denies; so
//  does losing key status. Focus starts on the first editable field, with no
//  default button. A held key never acts.
//
//  Built from the binding (`ActBinding`) and the sanitised values
//  (`ActSanitised`) by `make`, and moved by the act session's events, which
//  App maps into `ActCardEvent` — GlintUI cannot see GlintEngines' `ActEvent`
//  — and `apply` turns into the status. Model-filled values are content:
//  `.private` in any log, never on disk.

import Foundation
import GlintCore

public struct ActCardModel: Sendable, Equatable {
    /// Where the act stands.
    public enum Status: Sendable, Equatable {
        /// "Waiting for <vendor>…": the act process is connecting, or the
        /// model has not made its call. ⌘⏎ is dropped, never queued.
        case waiting
        /// The bound call passed the gate and waits for ⌘⏎.
        case ready
        /// ⌘⏎ was pressed and the allow written: the vendor is answering.
        /// From here any end "may have happened".
        case sending
        /// The CLI took its request back; the act's last word follows, once
        /// Glint has seen whether anything ran (`ActRules.afterWithdrawal`).
        case withdrawing
        /// The vendor's reply, inert — `nil` when it was too long to show.
        case sent(reply: String?)
        /// The vendor answered with an error, shown inert, never retried.
        case vendorError(reply: String?)
        /// Nothing was approved and nothing sent: the sentence why.
        case refused(String)
        /// "May have happened — check <destination>": the sentence.
        case mayHaveHappened(String)
        /// Five minutes without a commit: denied, the process ended, the
        /// card kept with its values; ⌘⏎ starts a new process.
        case expired

        /// The act is over: nothing on the card can change what was done.
        public var isFinal: Bool {
            switch self {
            case .sent, .vendorError, .refused, .mayHaveHappened: true
            case .waiting, .ready, .sending, .withdrawing, .expired: false
            }
        }

        /// The model-filled fields may be edited: nothing is approved yet,
        /// and nothing will be until ⌘⏎.
        public var isEditable: Bool {
            switch self {
            case .waiting, .ready, .expired: true
            case .sending, .withdrawing, .sent, .vendorError, .refused, .mayHaveHappened: false
            }
        }

        /// ⌘⏎ means something: commit in `ready`, start again in `expired`.
        public var mayCommit: Bool {
            switch self {
            case .ready, .expired: true
            default: false
            }
        }

        /// ⏎ with words asks Claude for a change to this card's call (the act
        /// conversation, the build spec §6): **only while it is Ready** — on
        /// screen, held, nothing approved. Once ⌘⏎'s allow is out, or the call
        /// ended, a change would be about a call that is gone. A switch with no
        /// `default`, so a new status decides this.
        public var takesTypedChange: Bool {
            switch self {
            case .ready: true
            case .waiting, .expired, .refused, .vendorError, .sending, .withdrawing, .sent, .mayHaveHappened: false
            }
        }
    }

    /// One field as the card shows it.
    public struct Field: Sendable, Equatable {
        public let path: ActFieldPath
        /// The name shown: the field's own, or a table's plainer one.
        public let name: String
        public let fieldClass: ActFieldClass
        public let kind: ActFieldKind
        /// A model-filled field's current value, as the user edits it; a
        /// frozen field's literal as text; `nil` for an absent one, which the
        /// card lists by name under "Not set".
        public var text: String?

        public init(path: ActFieldPath, name: String, fieldClass: ActFieldClass, kind: ActFieldKind,
                    text: String?)
        {
            self.path = path
            self.name = name
            self.fieldClass = fieldClass
            self.kind = kind
            self.text = text
        }

        /// A long text — a body, a description, a message — gets the taller
        /// editor; a title, a name, a summary the shorter one.
        public var isLong: Bool {
            switch path.placeholder?.lowercased() {
            case "title", "name", "summary", "subject": false
            default: true
            }
        }
    }

    /// The verb in words: "Create a Linear issue as you".
    public var verb: String
    /// The destination's frozen value, as text: the team, the channel.
    /// Empty when the binding has none to show (a private Notion draft).
    public var destination: String
    /// The user's own label for it, from binding time.
    public var label: String
    /// Where the tool comes from: "claude.ai connector · Linear".
    public var provenance: String
    /// Every field the binding names, in its order.
    public var fields: [Field]
    /// What sanitising did.
    public var report: ActSanitiserReport
    /// Who is reached: "Posts to the channel now; its members get their
    /// usual notifications. No one is @-mentioned."
    public var reach: String
    /// The CLI's reason, verbatim — ANSI codes and control characters
    /// stripped (`ActReasonText.clean`) — when the request carried one
    /// (constraint 4). It is on the card from the moment ⌘⏎ is live.
    public var cliReason: String?
    /// The residue sentence for this act (THREAT-MODEL §6).
    public var residue: String
    public var status: Status

    // Lane C's additions to the seam's shape.

    /// The vendor, for "Waiting for Linear…".
    public var vendor: String
    /// What ⌘⏎ does, for the footer: `Create issue`.
    public var commitLabel: String
    /// Why an action that asked for auto shows the card (`ActAuto.Why`).
    public var autoNote: String?
    /// Sent by auto, without the card: the card then shows, read-only, the
    /// whole of what Glint sent (§0.6).
    public var sentWithoutReview: Bool
    /// What the last ⌘⏎ found wrong — a hidden character, values the act
    /// session would not take. The card stays, its values with it.
    public var problem: String?
    /// In `expired`: ⌘⏎ may send on the new Ready, because this card drew a
    /// Ready it could have answered (`ActExpiry`). False, it only starts
    /// again, and the new Ready waits for a ⌘⏎ of its own. The card's words
    /// and footer say which (the M8 review's CR-1).
    public var restartSends: Bool

    // The act conversation's preview (the owner's block of 2026-11-12).

    /// Which card this is: a bound action's Review card, or a conversation's
    /// preview of a held call: a question, one quiet line, the fixed lines, the
    /// editors, and three buttons (`scrolledLines`, `pinnedLines`).
    public enum Style: Sendable, Equatable {
        case bound, typed
    }

    public var style: Style = .bound
    /// The held call's `can_use_tool` request: what ⌘⏎, Always allow, Cancel
    /// and a change answer. Empty for a bound card.
    public var id = ""
    /// The held call's `tool_use_id`: what its end is said by.
    public var toolUseID = ""
    /// The tool's own name: `save_issue`.
    public var toolPart = ""
    /// The preview's question: `Create a Linear issue?` (`ActTitle`).
    public var title = ""
    /// `Linear · ENG · as you` (`ActTitle`).
    public var whereLine = ""
    /// The fixed leaves the call goes to (`ActTitle.destinations`): drawn
    /// first of the fixed lines.
    public var destinations: [ActFieldPath] = []
    /// Always allow is on offer for this tool, as it stands: not for a call
    /// someone else's rule asked about, nor under a managed policy or any
    /// request not the measured shape (spec §5; constraint 4).
    public var alwaysAllowOffered = false
    /// Over the buttons while Always allow is offered on a **web read** — a
    /// lookup that opens web addresses (`ActToolRules.kind`): pressed, its tool
    /// runs unasked from the next conversation on, so the card says what the
    /// Settings switch says (THREAT-MODEL T37; the act review's
    /// AC-WEBREAD-ALWAYS). `nil` for any other tool.
    public var alwaysAllowWarning: String?
    /// A typed change replaced it: drawn dimmed, read-only, until the next
    /// card comes (`ActConversationModel`).
    public var isSuperseded = false
    /// Folded once decided (`isFolded`, M10a): its fold is open, listing what
    /// it held (`ActFold`). Toggled by `ActConversationModel.toggleFold`.
    public var foldOpen = false
    /// The engine whose call the card holds (acting with ChatGPT, §6). A
    /// ChatGPT call is approved or turned down as it is: every value fixed
    /// (`ActProposal.Editing.none`), its findings marked.
    public var engine: EngineID = .claude
    /// Why the step has **no approve path at all** (acting with ChatGPT's M4):
    /// no Approve, no Always allow, ⌘⏎ inert, `commitProblem` first. Only
    /// Cancel and typing a change are left. `nil` on every Claude card.
    public var withheld: ActSanitiserReport.Withheld?

    public init(verb: String, destination: String, label: String, provenance: String, fields: [Field],
                report: ActSanitiserReport, reach: String, cliReason: String?, residue: String, status: Status,
                vendor: String = "", commitLabel: String = "", autoNote: String? = nil,
                sentWithoutReview: Bool = false, problem: String? = nil, restartSends: Bool = false)
    {
        self.verb = verb
        self.destination = destination
        self.label = label
        self.provenance = provenance
        self.fields = fields
        self.report = report
        self.reach = reach
        self.cliReason = cliReason
        self.residue = residue
        self.status = status
        self.vendor = vendor
        self.commitLabel = commitLabel
        self.autoNote = autoNote
        self.sentWithoutReview = sentWithoutReview
        self.problem = problem
        self.restartSends = restartSends
    }

    /// The editable fields' indices in `fields`, in order: the only values a
    /// `FocusTarget.actField` may hold, and the first is where focus starts.
    public var editableFieldIndices: [Int] {
        // A folded card draws no editor, so the keyboard has none to reach
        // (M10a, card B's fold).
        guard !isFolded else { return [] }
        let editable = fields.indices.filter { fields[$0].fieldClass == .modelFilled }
        // A conversation's card draws the short ones first, and Tab follows it.
        guard style == .typed else { return editable }
        return editable.filter { !fields[$0].isLong } + editable.filter { fields[$0].isLong }
    }
}

// MARK: - Made from the binding

extension ActCardModel {
    /// The card for `binding`, its model-filled fields holding `sanitised`'s
    /// values. Absent fields are listed under "Not set"; frozen ones show
    /// their literal, read-only.
    public static func make(binding: ActBinding, sanitised: ActSanitised, status: Status = .waiting)
        -> ActCardModel
    {
        let table = binding.knownTable
        let fields = binding.fields.map { field -> Field in
            let text: String? = switch field.fieldClass {
            case .modelFilled: sanitised.values[field.path] ?? ""
            case let .frozen(value): Copy.Act.literal(value)
            case .absent: nil
            }
            return Field(path: field.path, name: Copy.Act.fieldName(field.path, table: table),
                         fieldClass: field.fieldClass, kind: field.kind, text: text)
        }
        return ActCardModel(
            verb: Copy.Act.verb(table: table, serverName: binding.serverName, toolName: binding.toolName),
            destination: destination(binding),
            label: binding.label,
            provenance: Copy.Act.provenance(binding.serverName),
            fields: fields,
            report: sanitised.report,
            reach: Copy.Act.reach(table, serverName: binding.serverName),
            cliReason: nil,
            residue: Copy.Act.residue(for: table, managedPolicy: false),
            status: status,
            vendor: Copy.Act.vendor(binding.serverName),
            commitLabel: Copy.Act.commitLabel(table)
        )
    }

    /// A conversation's held call (the build spec §5): every leaf of its
    /// input under its own key, the editable ones holding `sanitised`'s
    /// values, the fixed ones read-only — a change to one goes by typing. The
    /// card is Ready: it is drawn when the call is held. `shape` is GlintEngines'
    /// `ActRules.AutoVerdict` as App maps it; `askedByGlint` whether Glint's own
    /// rules asked (`ActReady.askedByGlint`). Always allow is offered only on
    /// Glint's own ask in the measured shape; otherwise the card says why, and
    /// Approve is the only way through (constraint 4). The engine is the
    /// binding's own (`ActBinding.engine`), so a card can never say another
    /// engine's call; `approvalWithheld` is the act session's word that the
    /// step has no approve path (`ActReady.approvalWithheld` [Engines]),
    /// always `false` on Claude.
    public static func held(id: String, toolUseID: String, binding: ActBinding, sanitised: ActSanitised,
                            connection: String, approvalWithheld: Bool = false, toolPart: String,
                            shape: ActAuto.RequestShape, askedByGlint: Bool) -> ActCardModel
    {
        let engine = binding.engine
        let fields = binding.fields.map { field -> Field in
            let text: String? = switch field.fieldClass {
            case .modelFilled: sanitised.values[field.path] ?? ""
            case let .frozen(value): Copy.Act.literal(value)
            case .absent: nil
            }
            return Field(path: field.path, name: Copy.Act.Conversation.fieldLabel(field.path),
                         fieldClass: field.fieldClass, kind: field.kind, text: text)
        }
        var card = ActCardModel(verb: "", destination: "", label: connection, provenance: "", fields: fields,
                                report: sanitised.report, reach: "", cliReason: nil, residue: "", status: .waiting,
                                vendor: connection, commitLabel: Copy.Act.Conversation.approve)
        card.style = .typed
        card.id = id
        card.toolUseID = toolUseID
        card.toolPart = toolPart
        card.title = ActTitle.title(toolPart: toolPart, connection: connection,
                                    hasID: binding.fields.contains { $0.path == ActFieldPath(key: "id") })
        card.whereLine = ActTitle.whereLine(connection: connection, place: ActTitle.place(in: binding))
        card.destinations = ActTitle.destinations(in: binding)
        card.apply(.ready(shape))
        card.engine = engine
        card.withheld = withheldReason(sanitised.report, approvalWithheld: approvalWithheld)
        card.alwaysAllowOffered = askedByGlint && shape == .measured
        // Never on a withheld step, and on ChatGPT never on any finding: what
        // the card marks is for a person to read each time (§6, M4).
        if card.withheld != nil || (engine == .chatgpt && !sanitised.report.isClean) {
            card.alwaysAllowOffered = false
        }
        // What the tool is, by its own engine's names: Claude's exactly as it
        // always was, ChatGPT's by its connection and tool (`ActToolRef.kind`).
        let kind = engine == .claude
            ? ActToolRules.kind(toolName: binding.toolName, serverName: binding.serverName)
            : ActToolRef(engine: engine, connection: binding.serverName, tool: binding.toolName)?.kind
        if card.alwaysAllowOffered, kind == .webRead {
            card.alwaysAllowWarning = Copy.Act.Connections.alwaysAllowWebRead
        }
        guard engine == .claude else {
            card.autoNote = chatGPTNote(card: card, shape: shape)
            return card
        }
        if !askedByGlint {
            card.autoNote = Copy.Act.autoNote(.askedElsewhere)
        } else if case .managedPolicy = shape {
            card.autoNote = Copy.Act.autoNote(.managedPolicy)
        } else if case .showCard = shape {
            card.autoNote = Copy.Act.autoNote(.askedElsewhere)
        }
        return card
    }

    /// Why a step has no approve path: the first reason the sanitiser gave, in
    /// `Withheld`'s order, or — when only the act session withheld it
    /// (`ActReady.approvalWithheld` [Engines]), which reads what was typed
    /// since too — that Glint could not make it safe to show.
    public static func withheldReason(_ report: ActSanitiserReport,
                                      approvalWithheld: Bool) -> ActSanitiserReport.Withheld?
    {
        if let first = ActSanitiserReport.Withheld.allCases.first(where: report.withheld.contains) { return first }
        return approvalWithheld ? .didNotSettle : nil
    }

    /// A ChatGPT card's note (§8): none on the shape every ChatGPT step has
    /// (`.showCard("")`) and none on a withheld one, whose line says it all;
    /// with findings, to check them; on a workspace plan, that every step
    /// asks.
    static func chatGPTNote(card: ActCardModel, shape: ActAuto.RequestShape) -> String? {
        guard card.withheld == nil else { return nil }
        if !card.report.isClean { return Copy.Act.checkFindings }
        if case .managedPolicy = shape { return Copy.Act.workspacePlan }
        return nil
    }

    /// The destination's frozen value as text: the field a known table
    /// sends to — Linear's team, Slack's channel — or, for a learned tool,
    /// its first frozen string. Empty with none.
    static func destination(_ binding: ActBinding) -> String {
        let key: String? = switch binding.knownTable {
        case .linearSaveIssueCreate: "team"
        case .slackSendMessageDraft, .slackSendMessage: "channel_id"
        case .notionCreatePagesDraft: nil
        case nil: binding.fields.first { $0.frozenValue?.stringValue != nil }?.path.placeholder
        }
        guard let key, let value = binding.fields.first(where: { $0.path.placeholder == key })?.frozenValue
        else { return "" }
        return Copy.Act.literal(value)
    }

    /// The fields left out on purpose, by name.
    public var notSet: [String] {
        fields.filter { $0.fieldClass == .absent }.map(\.name)
    }

    /// The values the card holds now, for ⌘⏎: every model-filled field's
    /// text, as the user left it.
    public var values: ActValues {
        var values = ActValues()
        for field in fields where field.fieldClass == .modelFilled {
            values[field.path] = field.text ?? ""
        }
        return values
    }

    /// Why ⌘⏎ may not send the card as it is, before anything is asked of
    /// the act session: a field holding characters no one can see — which
    /// the user's own edits can bring in (research §3.1 S7). Refused, never
    /// cleaned: what is sent is what the card shows.
    public var commitProblem: Copy.Act.Stop? {
        // Withheld comes first: there is nothing to approve.
        if let withheld { return .withheld(withheld) }
        for field in fields where field.fieldClass == .modelFilled {
            if ActFields.hidesCharacters(in: field.text ?? "") { return .hiddenCharacters }
        }
        return nil
    }
}

// MARK: - Moved by the act session

/// The act session's events as the card needs them. App maps GlintEngines'
/// `ActEvent` [Engines] here with an exhaustive switch.
public enum ActCardEvent: Sendable, Equatable {
    /// Spawned; waiting for the connector and the model's call.
    case connecting
    /// The bound call passed the gate. `shape` is `ActRules.AutoVerdict`.
    case ready(ActAuto.RequestShape)
    /// The allow was written — by ⌘⏎, or by auto.
    case committed(auto: Bool)
    /// The CLI withdrew its request; the last word follows.
    case withdrawing
    /// The allowed call ran.
    case sent(reply: String?, tooLongToShow: Bool)
    /// The allowed call came back an error.
    case vendorError(reply: String?)
    /// Nothing was approved.
    case stopped(Copy.Act.Stop)
    /// It may have happened.
    case mayHaveHappened(Copy.Act.MayHaveHappened)
    /// Five minutes ran out with no commit. `restartSends`: ⌘⏎ may send on
    /// the new Ready, as App's `ActExpiry` holds it; said before the card
    /// too, where it is always false, since no Ready has been drawn.
    case expired(restartSends: Bool)
}

extension ActCardModel.Status {
    /// Where the act stands after `event` — the card's whole rule for its
    /// status, asked of a card (`ActCardModel.apply`) and, before there is
    /// one, of the act as it stands (`ActBeforeCard`). A final status takes
    /// nothing more, but for one thing: "nothing was sent" gives way to a
    /// last word that says it may have happened — a stop Glint made itself
    /// can cross one (the M8 review's COMMIT-1). After the allow, an end that
    /// is not the vendor's answer is "may have happened" whatever it was
    /// called (§0.5). `label` is the destination's, for that sentence.
    public func after(_ event: ActCardEvent, label: String) -> Self {
        if isFinal {
            if case .refused = self, case let .mayHaveHappened(why) = event {
                return .mayHaveHappened(Copy.Act.mayHaveHappened(why, label: label))
            }
            return self
        }
        switch event {
        case .connecting:
            return self == .expired || self == .waiting ? .waiting : self
        case .ready:
            return self == .waiting || self == .expired ? .ready : self
        case .committed:
            return self == .ready ? .sending : self
        case .withdrawing:
            return self == .sending ? self : .withdrawing
        case let .sent(reply, tooLong):
            return .sent(reply: tooLong ? nil : reply)
        case let .vendorError(reply):
            return .vendorError(reply: reply)
        case let .stopped(stop):
            // Past the allow nothing is "nothing was sent": the vendor may
            // have it (§0.5).
            return self == .sending
                ? .mayHaveHappened(Copy.Act.mayHaveHappened(.endedBeforeAnswer, label: label))
                : .refused(Copy.Act.stopped(stop))
        case let .mayHaveHappened(why):
            return .mayHaveHappened(Copy.Act.mayHaveHappened(why, label: label))
        case .expired:
            return self == .waiting || self == .ready ? .expired : self
        }
    }
}

extension ActCardModel {
    /// The card after `event`: its status by `Status.after`; only a move to
    /// `ready` sets the CLI's reason, and only the managed policy changes the
    /// residue sentence; only a move to `sending` says whether auto sent it.
    public mutating func apply(_ event: ActCardEvent) {
        let before = status
        status = before.after(event, label: label)
        guard status != before else { return }
        // What the last ⌘⏎ found answered the status just left: its "Nothing
        // was sent." must not stand over "may have happened".
        problem = nil
        switch event {
        case let .committed(auto):
            sentWithoutReview = auto
        case let .ready(shape):
            switch shape {
            case .measured:
                cliReason = nil
            case let .showCard(reason):
                cliReason = Self.shown(reason)
            case let .managedPolicy(reason):
                // Constraint 4 holds on a managed Mac too: the CLI's own
                // reason beside the managed residue (the M8 review's CARD-1).
                cliReason = reason.flatMap(Self.shown)
                residue = Copy.Act.residue(for: nil, managedPolicy: true)
            }
        case let .expired(sends):
            restartSends = sends
        case .connecting, .withdrawing, .sent, .vendorError, .stopped, .mayHaveHappened:
            break
        }
    }

    /// The CLI's reason as the card shows it — cleaned, verbatim otherwise —
    /// or nil when nothing is left of it.
    static func shown(_ reason: String) -> String? {
        let cleaned = ActReasonText.clean(reason)
        return cleaned.isEmpty ? nil : cleaned
    }

    /// The status as one sentence, for the card's status line and for
    /// VoiceOver.
    public var statusSentence: String {
        switch status {
        case .waiting: Copy.Act.waiting(vendor: vendor)
        case .ready: withheld.map { Copy.Act.stopped(.withheld($0)) } ?? Copy.Act.ready
        case .sending: sentWithoutReview ? Copy.Act.sendingWithoutReview(label: label) : Copy.Act.sending(label: label)
        case .withdrawing: Copy.Act.withdrawing
        case let .sent(reply): reply == nil ? Copy.Act.tooLongToShow : Copy.Act.sent(vendor: vendor)
        case .vendorError: Copy.Act.vendorError(vendor: vendor)
        case let .refused(sentence), let .mayHaveHappened(sentence): sentence
        case .expired: restartSends ? Copy.Act.expired : Copy.Act.expiredBeforeReady
        }
    }

    /// The status as a conversation's preview draws it: nothing while Approve
    /// is live, since the buttons say all there is to say; VoiceOver still
    /// hears `statusSentence`, which names the key.
    public var typedStatusLine: String? {
        switch status {
        case .ready: nil
        case .waiting: Copy.Act.Conversation.connecting([vendor])
        case .sending: Copy.Act.Conversation.sending(vendor)
        case .withdrawing, .sent, .vendorError, .refused, .mayHaveHappened, .expired: statusSentence
        }
    }

    /// The vendor's reply, shown inert under the status, when there is one.
    public var reply: String? {
        switch status {
        case let .sent(reply), let .vendorError(reply): reply
        default: nil
        }
    }
}
