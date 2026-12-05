//  ActConnections.swift — the user's connections, as discovery last listed them
//  (typed acts, 2026-11; the build spec §1).
//
//  Kept so the first sentence of a session can route without a spawn: names,
//  statuses and tool names only, read strictly back, in `act.connections`.

import Foundation

public struct ActConnection: Sendable, Equatable {
    /// The connector's display name: `claude.ai Linear`.
    public let name: String
    public let status: String?
    /// Its tools' full names.
    public let tools: [String]

    public init(name: String, status: String?, tools: [String]) {
        self.name = name
        self.status = status
        self.tools = tools
    }
}

/// `act.connections` as stored: a property list of `name`, `status`, `tools`.
public enum ActConnectionsCache {
    /// The statuses a cached connection may hold (the `McpServerStatus` enum).
    static let statuses: Set<String> = ["connected", "pending", "needs-auth", "failed", "disabled"]

    public static func encode(_ connections: [ActConnection]) -> [[String: Any]] {
        connections.map { connection in
            var entry: [String: Any] = ["name": connection.name, "tools": connection.tools]
            if let status = connection.status { entry["status"] = status }
            return entry
        }
    }

    /// What was stored, every entry checked; anything else drops the entry.
    /// Claude's: every tool one of its connection's own (`ActFields.toolPart`).
    public static func decode(_ value: Any?) -> [ActConnection] {
        decode(value) { tool, name in ActFields.toolPart(of: tool, server: name) != nil }
    }

    /// What was stored for `engine` (lane N of acting with ChatGPT, T29):
    /// Claude's exactly as `decode(_:)` reads it; ChatGPT's with every tool
    /// one of Codex's names for its connection (`ActToolRef`).
    public static func decode(_ value: Any?, engine: EngineID) -> [ActConnection] {
        switch engine {
        case .claude: decode(value)
        case .chatgpt: decode(value) { tool, name in ActToolRef(engine: .chatgpt, connection: name, tool: tool) != nil }
        }
    }

    private static func decode(_ value: Any?, toolIsOf: (_ tool: String, _ name: String) -> Bool) -> [ActConnection] {
        guard let entries = value as? [Any] else { return [] }
        return entries.compactMap { entry in
            guard let fields = entry as? [String: Any], let name = fields["name"] as? String, isName(name),
                  let tools = fields["tools"] as? [String],
                  tools.allSatisfy({ toolIsOf($0, name) })
            else { return nil }
            let status = fields["status"]
            guard status == nil || (status as? String).map(statuses.contains) == true else { return nil }
            return ActConnection(name: name, status: status as? String, tools: tools)
        }
    }

    /// What a listing leaves in the cache. **It keeps what was known.** A listing
    /// of nothing never replaces a list: the CLI's `init` lists no connector when
    /// its fetch fails or is slow, and carries no word to tell that from having
    /// none, so routing would silently stop until the next listing. One still
    /// `pending` with no tools keeps its cached tools, which the act's own `init`
    /// checks again. The cost: a user who removes his last connector keeps its
    /// row, and an act on it is refused at that `init`, with a sentence.
    public static func merged(_ listed: [ActConnection], over known: [ActConnection]) -> [ActConnection] {
        guard !listed.isEmpty else { return known }
        return listed.map { connection in
            guard connection.status == "pending", connection.tools.isEmpty,
                  let cached = known.first(where: { $0.name == connection.name })
            else { return connection }
            return ActConnection(name: connection.name, status: connection.status, tools: cached.tools)
        }
    }

    /// The connections whose Always allow rules and places a listing leaves
    /// standing, or `nil` to leave them all: a listing of nothing says nothing
    /// (`merged`), and one still `pending` has not left `connected`. Every other
    /// one has, absent included: the display name is all Glint has, so what comes
    /// back under it may be another account's (T29). The name is what a rule is
    /// keyed by.
    public static func stillConnected(in listed: [ActConnection]) -> Set<String>? {
        guard !listed.isEmpty else { return nil }
        return Set(listed.filter { $0.status == "connected" || $0.status == "pending" }.map(\.name))
    }

    /// 1–128 scalars, no control or hidden character: a connection's name as
    /// any engine lists it (`ActToolRef` holds ChatGPT's to it).
    static func isName(_ name: String) -> Bool {
        !name.isEmpty && name.unicodeScalars.count <= ActBinding.maxServerNameScalars
            && !name.unicodeScalars.contains { $0.properties.generalCategory == .control }
            && !InvisibleCharacters.containsHidden(name)
    }
}

/// The cache, in `UserDefaults` — or, in simulated mode, in memory only.
/// `connections` and `replace(_:)` are Claude's, under `act.connections` as
/// ever; each engine's are `connections(_:)` and `replace(_:engine:)`, under
/// its own key (lane N of acting with ChatGPT, T29), so one engine's listing
/// never stands for the other's.
@MainActor
public final class ActConnectionsStore {
    public static let key = GlintPreferenceKey.actConnections.rawValue

    private let defaults: UserDefaults
    private let writes: Bool
    private var memory: [ActConnection] = []
    /// ChatGPT's, in simulated mode: never Claude's above.
    private var chatGPTMemory: [ActConnection] = []

    public init(defaults: UserDefaults = .standard, writes: Bool) {
        self.defaults = defaults
        self.writes = writes
        if !writes {
            memory = ActConnectionsCache.decode(defaults.object(forKey: Self.key))
            chatGPTMemory = ActConnectionsCache.decode(
                defaults.object(forKey: GlintPreferenceKey.actConnectionsKey(.chatgpt)), engine: .chatgpt
            )
        }
    }

    /// `engine`'s connections: Claude's exactly `connections`.
    public func connections(_ engine: EngineID) -> [ActConnection] {
        switch engine {
        case .claude:
            connections
        case .chatgpt:
            writes
                ? ActConnectionsCache.decode(defaults.object(forKey: GlintPreferenceKey.actConnectionsKey(.chatgpt)),
                                             engine: .chatgpt)
                : chatGPTMemory
        }
    }

    /// `engine`'s listing kept: Claude's exactly `replace(_:)`.
    public func replace(_ connections: [ActConnection], engine: EngineID) {
        switch engine {
        case .claude:
            replace(connections)
        case .chatgpt:
            if writes {
                defaults.set(ActConnectionsCache.encode(connections),
                             forKey: GlintPreferenceKey.actConnectionsKey(.chatgpt))
            } else {
                chatGPTMemory = connections
            }
        }
    }

    public var connections: [ActConnection] {
        writes ? ActConnectionsCache.decode(defaults.object(forKey: Self.key)) : memory
    }

    public func replace(_ connections: [ActConnection]) {
        if writes {
            defaults.set(ActConnectionsCache.encode(connections), forKey: Self.key)
        } else {
            memory = connections
        }
    }
}
