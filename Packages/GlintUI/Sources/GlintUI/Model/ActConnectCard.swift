//  ActConnectCard.swift — the popover's Connect card and the connect that
//  waits for the user to come back (the owner's decision of 2026-11-17, PLAN
//  §3.9: connect a missing service from the popover; DESIGN decisions
//  286–299; THREAT-MODEL T39).
//
//  Three values, each a rule App only runs (CLAUDE.md pattern 2):
//
//    · `ActConnectSubject` — what the card is about: a service **named from
//      Glint's own list** (`ConnectorDirectory`), or, for a listed connection
//      that needs signing in again, the name the account's own listing gives
//      it. Never the typed words verbatim, a model's or the selection's.
//    · `ActConnectCard` — the card on screen: its lines, its two buttons, and
//      when it was drawn, which a press must come after (`mayPress`). While
//      Glint looks for the service it is `Checking for Linear…` instead.
//    · `ActConnectPending` — what `Connect` leaves behind while the user signs
//      in at claude.ai: the service, the words, the selection's text and where
//      it came from. **In memory only** — not `Codable`, never written — and
//      for ten minutes at most. It carries on only on an explicit invocation
//      over the same text in the same app (`onInvocation`), and runs discovery
//      at most once when the source app comes back (`discoversOnActivation`).
//      It carries no choice about the text around the selection: from M10a
//      (D1) none is read or sent, so there is none to keep (THREAT-MODEL T39).

import Foundation
import GlintCore

/// What the Connect card is about.
public struct ActConnectSubject: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// The account has not connected the service.
        case notConnected
        /// A listed connection needs signing in again: `needs-auth`, `failed`
        /// or `disabled`.
        case signInAgain
        /// Acting with the engine is off: its Experimental switch (acting
        /// with ChatGPT, D13). The card says so and offers to ask without
        /// acting, or to use Claude instead; it never offers Connect.
        case actingOff(EngineID)
    }

    /// The service as the card says it: a directory entry's name, or a listed
    /// connection's own (`claude.ai` dropped).
    public let service: String
    /// The product the words named, where one connector covers several and it
    /// is not the service's own name: `Jira` under Atlassian.
    public let product: String?
    public let kind: Kind
    /// The lower-cased words a listed connection's name holds when it is this
    /// service: how the listing is matched to it once the user has connected.
    public let listedAs: [String]

    public init(service: String, product: String?, kind: Kind, listedAs: [String]) {
        self.service = service
        self.product = product
        self.kind = kind
        self.listedAs = listedAs
    }

    /// A directory service the account has not connected, named by `product`.
    static func notConnected(_ service: ConnectorService, named product: ConnectorProduct) -> ActConnectSubject {
        ActConnectSubject(service: service.name, product: product.name == service.name ? nil : product.name,
                          kind: .notConnected, listedAs: service.listedAs)
    }

    /// A listed connection that needs signing in again: its directory entry's
    /// name when it has one, otherwise the listing's own.
    static func signInAgain(_ connection: ActConnection) -> ActConnectSubject {
        if let service = ConnectorDirectory.service(listed: connection.name) {
            return ActConnectSubject(service: service.name, product: nil, kind: .signInAgain,
                                     listedAs: service.listedAs)
        }
        let name = ActProposal.connectionName(connection.name)
        return ActConnectSubject(service: name, product: nil, kind: .signInAgain,
                                 listedAs: ActRoute.words(of: name))
    }

    /// The off card's subject: acting with `engine` is off. Its service is the
    /// engine's name, and it lists as nothing, so no listing carries it on.
    public static func actingOff(_ engine: EngineID) -> ActConnectSubject {
        ActConnectSubject(service: Copy.label(engine), product: nil, kind: .actingOff(engine), listedAs: [])
    }

    /// Whether a listed connection — its display name — is this service.
    public func isListed(as connectionName: String) -> Bool {
        let words = Set(ActRoute.words(of: ActProposal.connectionName(connectionName)))
        return !listedAs.isEmpty && listedAs.allSatisfy(words.contains)
    }

    /// Whether the listing holds this service, connected or still connecting:
    /// what an act may name (`ActWiring.mayAct` [App]).
    public func isConnected(in listed: [ActConnection]) -> Bool {
        listed.contains { isListed(as: $0.name) && ($0.status == "connected" || $0.status == "pending") }
    }
}

/// Whether the connections Glint holds are what the last discovery actually
/// listed — the one listing the Connect card may say "isn't connected" from
/// (`ActRoute.routable`'s `listingIsFresh`). Not before the first listing
/// since launch, nor since the selected engine changed, nor after a refused
/// discovery: the cache is then what was, not what is, and the route is
/// decision 266's alone.
public struct ActListingFreshness: Sendable, Equatable {
    public private(set) var isFresh = false
    /// The engine selected when it was last told.
    private var engine: EngineID?

    public init() {}

    /// A discovery listed, with `engine` selected.
    public mutating func listed(engine: EngineID) {
        isFresh = true
        self.engine = engine
    }

    /// A discovery was refused.
    public mutating func refused() {
        isFresh = false
    }

    /// `engine`'s discovery listed, with `selected` selected now. Only the
    /// selected engine's own listing makes it fresh: one for the other engine
    /// — a listing that landed after a switch — changes nothing, so it never
    /// marks the selected engine's older listing fresh (acting with ChatGPT,
    /// the wire-up).
    public mutating func listed(engine: EngineID, selected: EngineID) {
        guard engine == selected else { return }
        listed(engine: engine)
    }

    /// `engine`'s discovery was refused, with `selected` selected now: only
    /// the selected engine's own refusal makes its listing stale.
    public mutating func refused(engine: EngineID, selected: EngineID) {
        guard engine == selected else { return }
        refused()
    }

    /// The engine selected now: a change since the listing makes it stale
    /// until the next listing.
    public mutating func selected(_ engine: EngineID) {
        guard engine != self.engine else { return }
        isFresh = false
        self.engine = engine
    }
}

/// The card's buttons. A Connect card has `askWithout` and `connect`; the off
/// card (`ActConnectSubject.Kind.actingOff`) has `askWithout` and, when Claude
/// is set up, `useClaude` — never `connect`.
public enum ActConnectButton: Sendable, Equatable, Hashable, CaseIterable {
    /// `Ask without Linear`, or the off card's `Ask without acting`: the same
    /// words as an ordinary question. The off card's primary.
    case askWithout
    /// `Connect Linear` / `Reconnect Linear`: claude.ai's connectors page, and
    /// the popover closes. The Connect card's primary.
    case connect
    /// `Use Claude instead`: the off card's other way on, offered only when
    /// Claude is set up. It selects Claude, as the Engine menu does, and puts
    /// the words back in the field; nothing is sent.
    case useClaude
}

/// The Connect card on screen.
public struct ActConnectCard: Sendable, Equatable {
    public enum Phase: Sendable, Equatable {
        /// Discovery is looking for the service: `Checking for Linear…`.
        case checking
        /// The card, its buttons live.
        case shown
    }

    public let subject: ActConnectSubject
    /// The words, as the user typed them: what carrying on, and `Ask without`,
    /// send.
    public let words: String
    /// What opens Glint for this user, for the line that says how to carry on.
    public let wayIn: KeyboardWayIn?
    public internal(set) var phase: Phase
    /// When the card was drawn: a press must come after it.
    public internal(set) var shownAt: ContinuousClock.Instant?
    /// Whether Claude is set up: the off card offers `Use Claude instead` only
    /// then. Nothing else reads it.
    public let claudeIsSetUp: Bool

    public init(subject: ActConnectSubject, words: String, wayIn: KeyboardWayIn?, phase: Phase,
                shownAt: ContinuousClock.Instant?, claudeIsSetUp: Bool = false)
    {
        self.subject = subject
        self.words = words
        self.wayIn = wayIn
        self.phase = phase
        self.shownAt = shownAt
        self.claudeIsSetUp = claudeIsSetUp
    }

    /// Whether this is the off card: acting with the engine is off.
    public var isActingOff: Bool {
        if case .actingOff = subject.kind { return true }
        return false
    }

    /// The card's lines, top to bottom: the sentence, the product it comes
    /// with, how to carry on. Drawn and counted as a held card's are
    /// (`ActCardRow`, `PopoverLayout.actCardLineHeight`).
    public var lines: [ActCardLine] {
        var lines: [ActCardLine] = [.heading(Copy.Act.Connect.sentence(subject))]
        // The off card is its sentence and its buttons: there is nothing to
        // connect, and no way in to press again.
        guard !isActingOff else { return lines }
        if let product = subject.product { lines.append(.detail(Copy.Act.Connect.partOf(product, service: subject.service))) }
        lines.append(.detail(Copy.Act.Connect.howToCarryOn(subject, wayIn: wayIn)))
        return lines
    }

    /// The buttons the keyboard can reach, in the order they are drawn — the
    /// secondary, then the primary at the trailing edge, as a Mac dialog
    /// draws them — while it is shown. Focus starts on the primary.
    public var buttons: [ActConnectButton] {
        guard phase == .shown else { return [] }
        guard isActingOff else { return [.askWithout, .connect] }
        return claudeIsSetUp ? [.useClaude, .askWithout] : [.askWithout]
    }

    /// The buttons as drawn, live or not: while Glint checks, the Connect
    /// card's two are drawn disabled; the off card is never checked.
    public var drawnButtons: [ActConnectButton] {
        guard isActingOff else { return [.askWithout, .connect] }
        return claudeIsSetUp ? [.useClaude, .askWithout] : [.askWithout]
    }

    /// The button focus starts on, and the one drawn as primary: `connect`,
    /// or the off card's `askWithout` (it has no Connect).
    public var primary: ActConnectButton {
        isActingOff ? .askWithout : .connect
    }

    /// Whether a press may act on the card: shown, a key-down drawn after it
    /// or a click — never the keyboard's repeat, never with marked text.
    public func mayPress(_ press: ActCommitPress) -> Bool {
        guard phase == .shown, let shownAt, !press.isRepeat, !press.hasMarkedText else { return false }
        return press.downAt > shownAt
    }
}

/// What `Connect` leaves while the user signs in at claude.ai: memory only.
///
/// **Deliberately not `Codable`, `Encodable` or `Decodable`**: nothing can
/// write it anywhere (`ActConnectCardTests.thePendingConnectCannotBeWritten`).
public struct ActConnectPending: Sendable, Equatable {
    /// How long it waits for the user to come back: ten minutes.
    public static let lifetime: Duration = .seconds(10 * 60)

    public let subject: ActConnectSubject
    /// The words typed, which carrying on sends.
    public let words: String
    /// The selection's text when Connect was pressed: only an invocation over
    /// this same text carries on.
    public let selectionText: String
    /// The app the text is in: its return runs discovery once, and only an
    /// invocation in it carries on.
    public let bundleID: String?
    /// Its window's title, as the selection reported it — kept, never matched
    /// on: a title changes with an unread count or a tab's name.
    public let windowTitle: String?
    /// When Connect was pressed.
    public let since: ContinuousClock.Instant
    /// Discovery has run once on the source app's return.
    public private(set) var discoveredOnReturn = false

    public init(subject: ActConnectSubject, words: String, selectionText: String, bundleID: String?,
                windowTitle: String?, since: ContinuousClock.Instant)
    {
        self.subject = subject
        self.words = words
        self.selectionText = selectionText
        self.bundleID = bundleID
        self.windowTitle = windowTitle
        self.since = since
    }

    /// Ten minutes have passed since Connect.
    public func isExpired(at now: ContinuousClock.Instant) -> Bool {
        now - since >= Self.lifetime
    }

    /// What an explicit invocation — the shortcut, the double tap, a spark's
    /// click — does with it.
    public enum OnInvocation: Sendable, Equatable {
        /// It goes: expired, or the invocation is over other text (or none),
        /// or in another app.
        case drop
        /// The same text, and the service is listed: send the words now, as
        /// if ⏎ had been pressed.
        case carryOn
        /// The same text, the service not listed yet: discovery first, saying
        /// `Checking for Linear…`, then send the words.
        case check
    }

    /// Carrying on needs **the same text** — exactly — **in the same app** (by
    /// its bundle id; never the window's title), and the ten minutes not
    /// passed; then the listing says whether to check first.
    public func onInvocation(selectionText: String?, bundleID: String?, listed: [ActConnection],
                             at now: ContinuousClock.Instant) -> OnInvocation
    {
        guard !isExpired(at: now), let selectionText, !selectionText.isEmpty,
              selectionText == self.selectionText, let bundleID, bundleID == self.bundleID
        else { return .drop }
        return subject.isConnected(in: listed) ? .carryOn : .check
    }

    /// The source app became active again: discovery runs once, never again
    /// for this connect, and never once it has expired.
    public mutating func discoversOnActivation(bundleID: String?, at now: ContinuousClock.Instant) -> Bool {
        guard !isExpired(at: now), !discoveredOnReturn, let bundleID, bundleID == self.bundleID else { return false }
        discoveredOnReturn = true
        return true
    }

    /// Why it went, for the log: a case name, never a word.
    public enum Dropped: String, Sendable, Equatable {
        case escape, expired, otherText, otherApp, carriedOn, askedWithout, sleep, quit, engineChanged, replaced
    }
}
