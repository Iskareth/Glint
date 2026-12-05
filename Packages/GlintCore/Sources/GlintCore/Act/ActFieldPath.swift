//  ActFieldPath.swift — where a field sits in a tool's input (M8).
//
//  Lane A wrote it beside `ActTarget` in GlintEngines; M8's seam for lanes B
//  and C moved it here, unchanged but for access, because a binding in
//  `actions.json` (`ActField`, GlintCore) and the Review card (GlintUI) name
//  the same places the act session's gate checks (`ActTarget.modelFilled`,
//  `ActRules.fit`). Notion's page title is the case that needs a path rather
//  than a name: `pages[0].properties.title` (research §3.3).

import Foundation

/// A position in a tool's input: object keys and array indices, from the top.
public struct ActFieldPath: Sendable, Hashable, CustomStringConvertible {
    public enum Component: Sendable, Hashable {
        case key(String)
        case index(Int)
    }

    public let components: [Component]

    public init(_ components: [Component]) {
        self.components = components
    }

    /// A top-level field.
    public init(key: String) {
        components = [.key(key)]
    }

    /// The placeholder the act message carries here: the field's own name —
    /// its last key (P3). `nil` for a path that ends in an index or is empty,
    /// which no model-filled field may be.
    public var placeholder: String? {
        guard case let .key(name)? = components.last else { return nil }
        return name
    }

    public var description: String {
        components.map { component in
            switch component {
            case let .key(key): key
            case let .index(index): "[\(index)]"
            }
        }.joined(separator: ".")
    }

    /// The value at this path, if every step exists.
    public func value(in root: JSONValue) -> JSONValue? {
        var current = root
        for component in components {
            switch component {
            case let .key(key):
                guard let next = current[key] else { return nil }
                current = next
            case let .index(index):
                guard let array = current.arrayValue, array.indices.contains(index) else { return nil }
                current = array[index]
            }
        }
        return current
    }

    /// `root` with the value at this path replaced, if every step exists.
    public func replacing(in root: JSONValue, with value: JSONValue) -> JSONValue? {
        guard let first = components.first else { return value }
        let rest = ActFieldPath(Array(components.dropFirst()))
        switch first {
        case let .key(key):
            guard var members = root.objectValue, let child = members[key],
                  let replaced = rest.replacing(in: child, with: value)
            else { return nil }
            members[key] = replaced
            return .object(members)
        case let .index(index):
            guard var array = root.arrayValue, array.indices.contains(index),
                  let replaced = rest.replacing(in: array[index], with: value)
            else { return nil }
            array[index] = replaced
            return .array(array)
        }
    }
}
