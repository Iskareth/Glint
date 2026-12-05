//  CodexActGates.swift — the values an act with ChatGPT is held to: the
//  catalogue the pre-flight froze, the plan the account is on, and the pure
//  halves of the gates every asked call passes before any rule, read or
//  Always allow (the build plan's B1, gates 0a–0d; lane X0).
//
//  Codex-shaped on purpose: the session (lane X1) maps these to the seam's
//  types in one place. Nothing here holds an id, an address or an account:
//  a connector's id is checked present and dropped at decode (T45), and the
//  one id that must be compared — a call's link id (DC3) — is held by
//  `CodexActLinks`, in memory, and never logged.

import CryptoKit
import Foundation
import GlintCore

// MARK: - The plan (D10, XA-7)

/// Which kind of ChatGPT plan the account is on, read only from the act
/// pre-flight's `account/read` (D10). A personal plan may let a read run by
/// the user's rule; on a workspace every step asks (DC5, T43 (6), I3).
enum CodexActPlan: String, Sendable, Equatable {
    case personal
    case workspace

    /// Exactly these are personal. Anything else — `team`, `business`, an
    /// enterprise or education plan, `unknown`, a value a later Codex adds,
    /// or none at all — is a workspace (XA-7): the stricter reading.
    static let personalPlans: Set<String> = ["free", "go", "plus", "pro", "prolite"]

    static func of(planType: String?) -> CodexActPlan {
        guard let planType, personalPlans.contains(planType) else { return .workspace }
        return .personal
    }
}

// MARK: - The frozen catalogue (T41 (3), T42 (1), T46)

/// What `codex_apps` listed when the act's pre-flight ran, for the user's
/// own apps only (decision A, 2026-12-04: Codex's built-in apps are never
/// here): per tool, its connection's name, its annotations, its input's
/// keys and the ones that would read a file from the Mac. Never an id or an
/// address. A tool asked about later that is not here — a left-out app's
/// included — is never adopted.
struct CodexActCatalogue: Sendable, Equatable {
    struct Tool: Sendable, Equatable {
        /// The tool's key in `codex_apps`' list: what an `mcpToolCall` item
        /// names as its `tool`.
        let name: String
        /// `_meta.connector_name`: the connection, as ChatGPT names it.
        let connection: String
        /// The MCP annotations Codex listed. `nil` is absent.
        let readOnlyHint: Bool?
        let destructiveHint: Bool?
        /// The input schema's top-level keys.
        let inputKeys: Set<String>
        /// The parameters Codex would fill by reading a local file and
        /// uploading it (gate 0a): named in `_meta["openai/fileParams"]`, or
        /// described with the marker sentence. A marker Glint cannot read
        /// marks every input key.
        let fileParams: Set<String>

        /// Whether the annotations make the tool a write (D15): they only
        /// tighten. `readOnlyHint == false` or `destructiveHint == true`;
        /// a missing hint, or one saying read-only, changes nothing.
        var annotationsSayWrite: Bool {
            CodexActCatalogue.annotationsSayWrite(readOnlyHint: readOnlyHint, destructiveHint: destructiveHint)
        }

        /// The kind its name gives, tightened by its annotations (D15).
        func kind(byName: ActToolKind) -> ActToolKind {
            annotationsSayWrite ? .write : byName
        }

        var declaresFileParameter: Bool { !fileParams.isEmpty }
    }

    /// By tool name.
    let tools: [String: Tool]
    /// `codex_apps`' app resources and templates, counted, never read
    /// (DC10: the act ends at the first resource-tool item instead).
    let resources: Int
    let resourceTemplates: Int
    /// A digest of `toolListMeta`, Codex's opaque catalogue `_meta`: a later
    /// listing whose digest differs is a changed catalogue. The value itself
    /// is never kept.
    let toolListMetaDigest: String?

    /// The connections, by name, sorted.
    var connections: [String] { Array(Set(tools.values.map(\.connection))).sorted() }

    /// Gate 0c's value half: the tool is in the start list, on that
    /// connection.
    func contains(connector: String, tool: String) -> Bool {
        tools[tool]?.connection == connector
    }

    func tool(named name: String) -> Tool? { tools[name] }

    /// D15, for a catalogue tool or an item's own `readOnlyHint`.
    static func annotationsSayWrite(readOnlyHint: Bool?, destructiveHint: Bool?) -> Bool {
        readOnlyHint == false || destructiveHint == true
    }

    /// The digest `toolListMetaDigest` holds: SHA-256 of the canonical
    /// encoding, or `nil` for an absent or null `_meta`.
    static func digest(ofToolListMeta meta: JSONValue?) -> String? {
        guard let meta, !meta.isNull, let encoded = meta.encoded() else { return nil }
        return SHA256.hash(data: Data(encoded.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    /// Whether a later `mcpServerStatus/list` entry for `codex_apps` reports
    /// another catalogue than the frozen one (a catalogue signal, B1 2).
    func metaChanged(in server: JSONValue) -> Bool {
        Self.digest(ofToolListMeta: server[CodexActWire.CatalogueSignal.toolListMeta]) != toolListMetaDigest
    }
}

// MARK: - Why an act stops for good on this Codex

/// A must-stop: something only a changed Codex produces. The act ends, never
/// trips the breaker, and acting with ChatGPT pauses for that Codex version
/// and Glint build (D11; lane X1 records the pause).
public enum CodexActMustStop: String, Sendable, Equatable, CaseIterable {
    /// A `codex_apps` tool without `_meta.connector_name` and
    /// `connector_id`: Codex would not ask about it (A3, XA-5, T42 (1)).
    case connectorlessTool
    /// An app call on `codex_apps` with no `appContext` (T42 (1), XA-5).
    case noAppContext
    /// An approval whose options do not include `Allow` and `Cancel`.
    case approvalLabelsMissing
    /// An item type Glint has never seen (XA-6).
    case unknownItem
    /// `config.toml` holds an `[apps` table or an `approval_mode` key Glint
    /// did not write, after an Allow (D7).
    case configChanged
}

// MARK: - An item, classified before anything else reads it (X0.5)

/// One `mcpToolCall` on `codex_apps` with its app context: what the ledger
/// and the gates read. Its description names the tool, the connection and
/// the status only — never the arguments or the link id.
struct CodexActCall: Sendable, Equatable, CustomStringConvertible {
    let itemID: String
    /// The tool's key in `codex_apps`' list.
    let tool: String
    /// `appContext.appName`: the connection, as the catalogue names it.
    let connection: String
    /// `appContext.linkId`, compared by `CodexActLinks` (DC3) and never
    /// logged.
    let linkID: String?
    /// What the item says it runs with. `nil` when it carries none, or
    /// `null`: absent arguments are no evidence (D8).
    let arguments: JSONValue?
    let status: String?
    let readOnlyHint: Bool?
    /// Whether the item carries a result other than `null`.
    let hasResult: Bool
    /// `error.message`, compared with Codex's own texts only
    /// (`CodexActWire.Ended`); never shown or logged.
    let errorText: String?

    var description: String {
        "an app call (\(CodexProtocol.word(tool)) on \(CodexProtocol.word(connection)), \(status ?? "no status"))"
    }
}

/// What an act makes of one item on `item/started` or `item/completed`,
/// before the ledger or any gate sees it (the build plan's X0.5; option A,
/// PLAN §3.9).
enum CodexActItemClass: Sendable, Equatable {
    /// Read mode's four: the user's message, the answer, reasoning, a
    /// compaction.
    case text
    /// A call on `codex_apps` with its app context: the ledger and the gates
    /// take it from here.
    case appCall(CodexActCall)
    /// One of Codex's own resource tools on `codex_apps`, or a list on
    /// `codex` naming no server or `codex_apps`: it never asks, so the act
    /// ends — and it is not breaker evidence (option A).
    case resourceEnd(itemID: String)
    /// A resource tool reading any other server: breaker evidence (XA-6).
    case trip(tool: String)
    /// Something only a tool outside the act's reach produces — an MCP call
    /// on another server, a command, a file change, a web search, a plan:
    /// the act ends as an invariant failure. A completed one is also
    /// evidence (`CodexActLedger`). The type is a schema word.
    case tripwire(type: String)
    /// A call on `codex_apps` with no app context to check: a must-stop
    /// (T42 (1), XA-5).
    case noAppContext
    /// A type Glint has never seen, none, or an `mcpToolCall` without its
    /// id, tool or server: a must-stop (XA-6).
    case unknownItem

    static func classify(_ item: JSONValue) -> CodexActItemClass {
        guard let type = item.text("type") else { return .unknownItem }
        if CodexProtocol.allowedItemTypes.contains(type) { return .text }
        if type == CodexActWire.Item.type { return toolCall(item) }
        if CodexStop.toolItemTypes.contains(type) || CodexStop.perTurnItemTypes.contains(type) {
            return .tripwire(type: type)
        }
        return .unknownItem
    }

    private static func toolCall(_ item: JSONValue) -> CodexActItemClass {
        guard let id = item.text("id"), let tool = item.text("tool"), let server = item.text("server") else {
            return .unknownItem
        }
        let apps = CodexActWire.appsServer
        if CodexActWire.Resources.tools.contains(tool) {
            // The server it reads: the one its argument names, else none.
            let named = item["arguments"]?[CodexActWire.Resources.serverArgument]
            let namesNone = named == nil || named?.isNull == true
            if server == apps, namesNone || named?.stringValue == apps { return .resourceEnd(itemID: id) }
            // A list on `codex` reads every server's resources, or the one
            // it names: naming `codex_apps` is the same read of the apps'
            // resources (the lead's answer of 2026-12-03 to X0's first open
            // question). FIT ITEM (the build plan's §9): 713's capture
            // settles which servers Codex names here.
            if server == CodexActWire.Resources.unnamedListServer, namesNone || named?.stringValue == apps,
               CodexActWire.Resources.listTools.contains(tool)
            {
                return .resourceEnd(itemID: id)
            }
            return .trip(tool: tool)
        }
        guard server == apps else { return .tripwire(type: CodexActWire.Item.type) }
        guard let context = item["appContext"], let connection = context.text("appName"),
              context.text("connectorId") != nil
        else { return .noAppContext }
        // `JSONValue` takes `nil` as `.null`: spelt out, so `null` is none.
        var arguments: JSONValue?
        if let given = item["arguments"], !given.isNull { arguments = given }
        return .appCall(CodexActCall(
            itemID: id, tool: tool, connection: connection, linkID: context.text("linkId"),
            arguments: arguments, status: item.text("status"), readOnlyHint: item["readOnlyHint"]?.boolValue,
            hasResult: item["result"].map { !$0.isNull } ?? false, errorText: item["error"]?.text("message")
        ))
    }
}

// MARK: - A notification, classified before read mode's handling (X0.5)

/// What an act makes of one notification before read mode's handling
/// applies (the build plan's X0.5; B1 2).
enum CodexActNotice: Sendable, Equatable {
    /// Not the act's own: read mode's handling applies (deltas, turn events,
    /// usage), its tripwires included.
    case readModes
    /// A call's progress, for the ledger.
    case progress(itemID: String)
    /// `codex_apps` starting, before the catalogue is frozen: the pre-flight
    /// waits for `ready`.
    case startup(status: String)
    /// The catalogue moved after the pre-flight froze it: the act ends, and
    /// a tool is never adopted mid-act (T41 (3)).
    case catalogueChanged
    /// A notification only something outside the act's reach sends.
    case tripwire

    static func classify(_ method: String, params: JSONValue, catalogueFrozen: Bool) -> CodexActNotice {
        switch method {
        case CodexActWire.CatalogueSignal.appListUpdated:
            // Before the freeze the list is still being read; after, it moved.
            return catalogueFrozen ? .catalogueChanged : .readModes
        case CodexActWire.CatalogueSignal.startupStatusUpdated:
            guard params.text("name") == CodexActWire.appsServer, let status = params.text("status") else {
                return .tripwire
            }
            return catalogueFrozen ? .catalogueChanged : .startup(status: status)
        case CodexActWire.Item.progressMethod:
            guard let itemID = params.text("itemId") else { return .tripwire }
            return .progress(itemID: itemID)
        default:
            return CodexProtocol.isTripwire(method, profile: .act) ? .tripwire : .readModes
        }
    }
}

// MARK: - The gates' pure halves (X0.8, B1 0a–0d)

/// Why a gate refused a call before any rule, read or Always allow saw it.
/// The session answers Cancel (lane X1).
enum CodexActGateRefusal: Sendable, Equatable {
    /// Gate 0a: a parameter Codex would fill by reading a file on this Mac
    /// and uploading it (T41 (1)).
    case fileFromMac
    /// Gate 0b: a value naming a place on this Mac (T41 (2), XA-4).
    case pathValue(CodexActPathForm)
    /// Gate 0c: a tool the frozen catalogue does not hold on that
    /// connection (T41 (3), T46).
    case notInCatalogue
    /// Gate 0d: a second link for one connection (DC3).
    case secondLink
}

/// The forms of a place on this Mac that gate 0b refuses (XA-4), each
/// checked on the value as written and percent-decoded.
enum CodexActPathForm: String, Sendable, Equatable, CaseIterable {
    /// `/…`, confirmed by `lstat` on it or a folder above it.
    case absolutePath
    /// `~/…` or `~user/…`.
    case homeTilde
    /// `$HOME` or `${HOME}`.
    case homeVariable
    /// A `..` path segment.
    case parentSegment
    /// A `file:` address, in any case.
    case fileURL
}

/// Whether something is at a path on this Mac: `lstat` only — never opened,
/// never followed, never read. A seam, so a test can say what exists.
protocol PathProbe: Sendable {
    func exists(_ path: String) -> Bool
}

/// The real probe: one `lstat`, nothing else (`CodexActGatesSourceTests`).
struct LstatPathProbe: PathProbe {
    func exists(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0
    }
}

enum CodexActGates {
    /// Gate 0a: the tool declares a file parameter, and the arguments carry
    /// it — at any depth — with a value that is not `null`.
    static func fileParamRefusal(tool: CodexActCatalogue.Tool, arguments: JSONValue?) -> CodexActGateRefusal? {
        guard tool.declaresFileParameter, let arguments else { return nil }
        return carries(tool.fileParams, in: arguments) ? .fileFromMac : nil
    }

    private static func carries(_ keys: Set<String>, in value: JSONValue) -> Bool {
        switch value {
        case let .object(members):
            members.contains { key, member in (keys.contains(key) && !member.isNull) || carries(keys, in: member) }
        case let .array(elements):
            elements.contains { carries(keys, in: $0) }
        default:
            false
        }
    }

    /// Gate 0b: the first place on this Mac any string in the arguments
    /// names, as written or percent-decoded (XA-4).
    static func pathValueRefusal(arguments: JSONValue?, probe: any PathProbe) -> CodexActGateRefusal? {
        guard let arguments else { return nil }
        for text in strings(in: arguments) {
            for variant in decodings(of: text) {
                if let form = pathForm(in: variant, probe: probe) { return .pathValue(form) }
            }
        }
        return nil
    }

    private static func strings(in value: JSONValue) -> [String] {
        switch value {
        case let .string(text): [text]
        case let .object(members): members.keys.sorted().flatMap { strings(in: members[$0] ?? .null) }
        case let .array(elements): elements.flatMap { strings(in: $0) }
        default: []
        }
    }

    /// The text, then each percent-decoding of it while one changes it (a
    /// value encoded twice is decoded twice), at most four.
    static func decodings(of text: String) -> [String] {
        var variants = [text]
        var current = text
        for _ in 0 ..< 4 {
            guard let decoded = current.removingPercentEncoding, decoded != current else { break }
            variants.append(decoded)
            current = decoded
        }
        return variants
    }

    // The patterns, built once. A literal that does not compile is a
    // programming error caught by every test; the gate then refuses
    // everything rather than nothing (`pathForm`).
    private static let fileURL = try? NSRegularExpression(
        pattern: #"(?<![A-Za-z0-9+.\-])file:(?=[/\\~]|[A-Za-z]:)"#, options: [.caseInsensitive]
    )
    private static let homeTilde = try? NSRegularExpression(pattern: #"(?<![A-Za-z0-9_])~[A-Za-z0-9._\-]*/"#)
    private static let homeVariable = try? NSRegularExpression(pattern: #"\$HOME(?![A-Za-z0-9_])|\$\{HOME\}"#)
    private static let parentSegment = try? NSRegularExpression(pattern: #"(?:^|[/\\\s"'=:(\[{,])\.\.(?:[/\\]|$)"#)
    /// An absolute path's start: `/` at the start or after a separator, not
    /// `//` (an address's authority).
    private static let absoluteStart = try? NSRegularExpression(
        pattern: #"(?:^|(?<=[\s"'=:;(\[{<,`]))/(?!/)[^\s"'<>|`]+"#
    )

    static func pathForm(in text: String, probe: any PathProbe) -> CodexActPathForm? {
        let checks: [(CodexActPathForm, NSRegularExpression?)] = [
            (.fileURL, fileURL), (.homeTilde, homeTilde), (.homeVariable, homeVariable),
            (.parentSegment, parentSegment),
        ]
        let range = NSRange(text.startIndex..., in: text)
        for (form, pattern) in checks {
            guard let pattern else { return form }
            if pattern.firstMatch(in: text, range: range) != nil { return form }
        }
        guard let absoluteStart else { return .absolutePath }
        for match in absoluteStart.matches(in: text, range: range) {
            guard let tokenRange = Range(match.range, in: text) else { continue }
            if candidates(String(text[tokenRange])).contains(where: probe.exists) { return .absolutePath }
        }
        return nil
    }

    /// A path token and each folder above it, `/` itself left out, with and
    /// without trailing punctuation.
    static func candidates(_ token: String) -> [String] {
        var tokens = [token]
        let trimmed = token.trimmingCharacters(in: CharacterSet(charactersIn: ".,;:!?)]}'\""))
        if trimmed != token, trimmed.count > 1 { tokens.append(trimmed) }
        var paths: [String] = []
        for token in tokens {
            var path = token
            while path.count > 1 {
                if !paths.contains(path) { paths.append(path) }
                guard let slash = path.lastIndex(of: "/"), slash > path.startIndex else { break }
                path = String(path[..<slash])
            }
        }
        return paths
    }

    /// Gate 0c's value half.
    static func catalogueRefusal(_ catalogue: CodexActCatalogue, call: CodexActCall) -> CodexActGateRefusal? {
        catalogue.contains(connector: call.connection, tool: call.tool) ? nil : .notInCatalogue
    }
}

// MARK: - Gate 0d: one link per connection (DC3, T45)

/// The link id each connection's calls carry, held in memory only and never
/// logged: the first a connection shows is its link, and a call on another
/// is refused. A call that carries none counts as one more value, so a
/// connection seen with and without a link is refused too.
struct CodexActLinks: Sendable, Equatable, CustomStringConvertible {
    private var byConnection: [String: String?] = [:]

    init() {}

    mutating func check(connection: String, linkID: String?) -> CodexActGateRefusal? {
        guard let known = byConnection[connection] else {
            byConnection[connection] = .some(linkID)
            return nil
        }
        return known == linkID ? nil : .secondLink
    }

    var description: String { "links for \(byConnection.count) connection(s)" }
}

// MARK: - D7: Codex wrote a remembered approval

/// `config.toml` after an Allow (D7): an `apps` table or key, or any
/// `approval_mode` key, is one Glint never writes (`CodexRecipe.configTOML`
/// holds neither), so Codex remembered an approval — a must-stop.
enum CodexActConfigCheck {
    static func check(_ text: String) -> CodexActMustStop? {
        var table: [String] = []
        for raw in text.components(separatedBy: .newlines) {
            let line = withoutComment(raw).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("[") {
                let name = line.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
                table = segments(name)
                if remembers(table) { return .configChanged }
                continue
            }
            guard let equals = line.firstIndex(of: "=") else { continue }
            let key = table + segments(String(line[..<equals]))
            if remembers(key) { return .configChanged }
            // An inline table in a value: `x = { approval_mode = "…" }`.
            if line[equals...].contains("approval_mode") { return .configChanged }
        }
        return nil
    }

    private static func remembers(_ path: [String]) -> Bool {
        path.first == "apps" || path.contains("approval_mode")
    }

    private static func segments(_ key: String) -> [String] {
        key.split(separator: ".").map {
            $0.trimmingCharacters(in: CharacterSet(charactersIn: "\"' ").union(.whitespaces))
        }.filter { !$0.isEmpty }
    }

    /// The line up to a `#` outside quotes.
    private static func withoutComment(_ line: String) -> String {
        var quote: Character?
        for index in line.indices {
            let character = line[index]
            if let open = quote {
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
            } else if character == "#" {
                return String(line[..<index])
            }
        }
        return line
    }
}
