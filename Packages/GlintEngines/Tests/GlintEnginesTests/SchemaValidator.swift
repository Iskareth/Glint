//  SchemaValidator.swift — a small JSON Schema (draft-07) validator, for the
//  protocol-drift tests.
//
//  It lives in the test target, never the product: Glint validates nothing
//  at run time against a schema — the engine's decoders are what hold the
//  line there. Its job is to check, in tests, that what Glint writes and
//  what its fakes say is what the pinned codex schema allows
//  (`Tools/fixtures/codex-schema/0.155.1/`, ENGINES §4.6, G11). No
//  dependency was added for it (CLAUDE.md: a dependency is a decision).
//
//  It supports exactly what those files use, plus `const`:
//
//      $ref (to a pointer in the same document)   type (incl. arrays, "null")
//      enum   const   required   properties   additionalProperties
//      items  anyOf   oneOf      allOf        minimum  maximum
//      minLength   maxLength   boolean schemas (`true`, `false`)
//
//  and ignores the annotations that do not constrain: `format`, `default`,
//  `title`, `description`, `$schema`, `definitions`, `examples`. **Any other
//  keyword is a failure, not a pass**: a schema from a newer Codex that
//  starts using `patternProperties` must make these tests fail loudly, not
//  wave everything through (CLAUDE.md pattern 3, a test that passes for the
//  wrong reason).
//
//  Two deliberate departures from draft-07, both stricter:
//  - `"integer"` matches only a number written without a fraction or an
//    exponent (`JSONValue.int`). Draft-07 also accepts `1.0`; the server's
//    decoder (serde, INFERRED from the `format: int64` / `uint32` fields) does
//    not, so a `1.0` where an integer belongs is a bug these tests must see.
//  - `format` is not checked, so `"format": "uint32"` with no `minimum`
//    would accept `-1`. Every unsigned field in the pinned subset carries
//    `"minimum": 0` beside its format, which is checked.
//
//  And one opt-in departure, `closedObjects`, for the lines **Glint writes**.
//  Draft-07 lets an object carry members its `properties` never name unless
//  the schema says `additionalProperties: false`, and the codex schema says
//  so almost nowhere: not one of the 129 definitions in ClientRequest.json
//  that declare `properties` (`ThreadStartParams`, `TurnStartParams`, …)
//  does. The server reads such a member as absent (INFERRED: serde without
//  `deny_unknown_fields`), so a misspelled `ephemeral` passed every check —
//  and would leave threads persisted, where they must always be ephemeral
//  (PLAN §5, §4.4; the 2026-10-05 review). Closed, an object schema with `properties` and no
//  `additionalProperties` refuses any other member; `additionalProperties:
//  true` (a free-form map such as `ThreadStartParams.config`) or a schema
//  there is honoured as written. One level stays open even then: a schema
//  with `properties` **and** a combinator beside them splits its members
//  between the two, and neither half can say what the other allows. None of
//  the files Glint's own lines are checked against has one;
//  ServerNotification.json, which is read open, does.

import Foundation
import GlintCore
@testable import GlintEngines

struct SchemaValidator {
    struct Failure: Equatable, CustomStringConvertible {
        /// A JSON pointer into the instance: where it failed.
        let path: String
        let reason: String

        var description: String { "\(path.isEmpty ? "/" : path): \(reason)" }
    }

    enum LoadError: Error {
        case notJSON(URL)
    }

    /// The whole schema document, for resolving `$ref`.
    let document: JSONValue

    init(document: JSONValue) {
        self.document = document
    }

    /// Reads and parses a schema file — off the concurrency pool, like the
    /// validation itself (`offPool`). Pinned files are better loaded through
    /// `PinnedSchemas`, which parses each one once.
    static func load(_ url: URL) async -> SchemaValidator? {
        await offPool {
            guard let data = try? Data(contentsOf: url), let document = JSONValue(parsing: data) else { return nil }
            return SchemaValidator(document: document)
        }
    }

    /// Every way `instance` fails the document's root schema; empty when it
    /// conforms. `closedObjects`: refuse members no schema declares (the file
    /// header).
    func failures(of instance: JSONValue, closedObjects: Bool = false) async -> [Failure] {
        await failures(of: instance, against: document, closedObjects: closedObjects)
    }

    /// Every way `instance` fails `schema`, resolving `$ref` in this
    /// validator's document.
    func failures(of instance: JSONValue, against schema: JSONValue, closedObjects: Bool = false) async -> [Failure] {
        let validator = self
        let members: Members = closedObjects ? .closed : .open
        return await Self.offPool {
            var collected: [Failure] = []
            validator.check(instance, against: schema, at: "", depth: 0, refs: [], members: members,
                            stopAtFirst: false, into: &collected)
            return collected
        }
    }

    // MARK: - Keywords

    static let annotations: Set<String> = [
        "format", "default", "title", "description", "$schema", "definitions", "examples",
    ]
    static let assertions: Set<String> = [
        "$ref", "type", "enum", "const", "required", "properties", "additionalProperties", "items",
        "anyOf", "oneOf", "allOf", "minimum", "maximum", "minLength", "maxLength",
    ]

    /// What `check` does with a member an object schema does not declare.
    private enum Members {
        /// What draft-07 does: allow it, unless `additionalProperties` says
        /// otherwise.
        case open
        /// Refuse it, here and below (`closedObjects`, the file header).
        case closed
        /// Allow it at this level and refuse it below: a combinator's branch
        /// whose parent declares `properties` of its own, which the branch
        /// cannot see.
        case closedBelow

        /// For the schemas inside this one's members and items.
        var below: Members { self == .open ? .open : .closed }
    }

    /// A backstop on nesting. A `$ref` cycle is caught where it starts — a
    /// pointer followed twice without descending into the instance (`refs`)
    /// — so this is only for an instance nested absurdly deep, and stays far
    /// inside `onLargeStack`'s 64 MiB.
    private static let maximumDepth = 2000

    private func check(
        _ instance: JSONValue,
        against schema: JSONValue,
        at path: String,
        depth: Int,
        refs: Set<String>,
        members closure: Members,
        stopAtFirst: Bool,
        into failures: inout [Failure]
    ) {
        func fail(_ reason: String) {
            failures.append(Failure(path: path, reason: reason))
        }
        func fail(_ reason: String, at location: String) {
            failures.append(Failure(path: location, reason: reason))
        }
        func done() -> Bool { stopAtFirst && !failures.isEmpty }

        guard depth < Self.maximumDepth else { return fail("schema nesting too deep (a $ref cycle?)") }

        let keywords: [String: JSONValue]
        switch schema {
        case let .bool(allowed):
            if !allowed { fail("the schema `false` allows nothing") }
            return
        case let .object(object):
            keywords = object
        default:
            return fail("not a schema: \(schema.encoded() ?? "?")")
        }

        // Draft-07: beside `$ref`, every other keyword is ignored.
        if let reference = keywords["$ref"] {
            guard let pointer = reference.stringValue, let target = resolve(pointer) else {
                return fail("unresolvable $ref \(reference.encoded() ?? "?")")
            }
            guard !refs.contains(pointer) else { return fail("$ref cycle through \(pointer)") }
            check(instance, against: target, at: path, depth: depth + 1, refs: refs.union([pointer]),
                  members: closure, stopAtFirst: stopAtFirst, into: &failures)
            return
        }

        for keyword in keywords.keys.sorted()
            where !Self.annotations.contains(keyword) && !Self.assertions.contains(keyword)
        {
            fail("unsupported schema keyword `\(keyword)`")
            if done() { return }
        }

        if let type = keywords["type"] {
            let allowed: [String] = type.stringValue.map { [$0] } ?? type.arrayValue?.compactMap(\.stringValue) ?? []
            if allowed.isEmpty {
                fail("malformed `type` in the schema")
            } else if !allowed.contains(where: { Self.instance(instance, hasType: $0) }) {
                fail("expected \(allowed.joined(separator: " or ")), got \(Self.typeName(of: instance))")
            }
            if done() { return }
        }

        if let constant = keywords["const"], !Self.jsonEqual(instance, constant) {
            fail("expected the constant \(constant.encoded() ?? "?")")
            if done() { return }
        }

        if let options = keywords["enum"] {
            if !(options.arrayValue ?? []).contains(where: { Self.jsonEqual(instance, $0) }) {
                fail("\(instance.encoded().map { String($0.prefix(80)) } ?? "?") is not one of the enum's values")
            }
            if done() { return }
        }

        if let number = instance.doubleValue {
            if let minimum = keywords["minimum"]?.doubleValue, number < minimum {
                fail("\(number) is below the minimum \(minimum)")
            }
            if let maximum = keywords["maximum"]?.doubleValue, number > maximum {
                fail("\(number) is above the maximum \(maximum)")
            }
            if done() { return }
        }

        if let string = instance.stringValue {
            // Draft-07 counts characters as code points.
            let length = string.unicodeScalars.count
            if let minimum = keywords["minLength"]?.intValue, length < minimum {
                fail("shorter than minLength \(minimum)")
            }
            if let maximum = keywords["maxLength"]?.intValue, length > maximum {
                fail("longer than maxLength \(maximum)")
            }
            if done() { return }
        }

        if case let .object(members) = instance {
            for name in keywords["required"]?.arrayValue?.compactMap(\.stringValue) ?? [] where members[name] == nil {
                fail("missing required member `\(name)`")
                if done() { return }
            }
            let properties = keywords["properties"]?.objectValue ?? [:]
            let closesHere = closure == .closed && keywords["properties"] != nil
                && keywords["additionalProperties"] == nil && !Self.hasCombinator(keywords)
            for name in members.keys.sorted() {
                guard let value = members[name] else { continue }
                let memberPath = path + "/" + Self.escape(name)
                if let propertySchema = properties[name] {
                    check(value, against: propertySchema, at: memberPath, depth: depth + 1, refs: [],
                          members: closure.below, stopAtFirst: stopAtFirst, into: &failures)
                } else if let additional = keywords["additionalProperties"] {
                    if case .bool(false) = additional {
                        fail("unexpected member `\(name)`", at: memberPath)
                    } else {
                        check(value, against: additional, at: memberPath, depth: depth + 1, refs: [],
                              members: closure.below, stopAtFirst: stopAtFirst, into: &failures)
                    }
                } else if closesHere {
                    fail("unexpected member `\(name)`: the schema does not declare it", at: memberPath)
                }
                if done() { return }
            }
        }

        if case let .array(elements) = instance, let items = keywords["items"] {
            if case let .array(positional) = items {
                // The tuple form: each position its own schema; extras free.
                for (index, element) in elements.enumerated() where index < positional.count {
                    check(element, against: positional[index], at: path + "/\(index)", depth: depth + 1, refs: [],
                          members: closure.below, stopAtFirst: stopAtFirst, into: &failures)
                    if done() { return }
                }
            } else {
                for (index, element) in elements.enumerated() {
                    check(element, against: items, at: path + "/\(index)", depth: depth + 1, refs: [],
                          members: closure.below, stopAtFirst: stopAtFirst, into: &failures)
                    if done() { return }
                }
            }
        }

        // A branch beside `properties` cannot see the members they declare,
        // so it is not closed at its own level (`Members.closedBelow`).
        let branches: Members = closure != .open && keywords["properties"] != nil ? .closedBelow : closure

        if let all = keywords["allOf"]?.arrayValue {
            for branch in all {
                check(instance, against: branch, at: path, depth: depth + 1, refs: refs, members: branches,
                      stopAtFirst: stopAtFirst, into: &failures)
                if done() { return }
            }
        }

        if let any = keywords["anyOf"]?.arrayValue {
            let outcomes = any.map { branchFailures(instance, $0, path, depth, refs, branches) }
            if !outcomes.contains(where: \.isEmpty) {
                let why = nearest(instance, any, outcomes, path, depth, refs, branches)
                fail("matches none of anyOf's \(any.count) branches; \(why)")
                if done() { return }
            }
        }

        if let one = keywords["oneOf"]?.arrayValue {
            let outcomes = one.map { branchFailures(instance, $0, path, depth, refs, branches) }
            let matches = outcomes.filter(\.isEmpty).count
            if matches == 0 {
                let why = nearest(instance, one, outcomes, path, depth, refs, branches)
                fail("matches none of oneOf's \(one.count) branches; \(why)")
            } else if matches > 1 {
                fail("matches \(matches) of oneOf's branches; exactly one must")
            }
        }
    }

    /// One combinator branch, checked on its own. Stops at the first failure
    /// unless it passes: a branch only has to be told apart, and ClientRequest
    /// has 102 of them.
    private func branchFailures(
        _ instance: JSONValue, _ schema: JSONValue, _ path: String, _ depth: Int, _ refs: Set<String>,
        _ closure: Members
    ) -> [Failure] {
        var collected: [Failure] = []
        check(instance, against: schema, at: path, depth: depth + 1, refs: refs, members: closure, stopAtFirst: true,
              into: &collected)
        return collected
    }

    /// For a combinator that matched nothing: why the branch that was meant
    /// failed. The codex unions are tagged — each request branch pins
    /// `method` to one value, each item branch pins `type` — so the branch
    /// whose tags the instance carries is the one meant, and all of its
    /// failures are reported. Without one, the deepest first failure is the
    /// best guess. (Measured: by depth alone, a `turn/interrupt` missing its
    /// `turnId` was explained by another method's `/method` mismatch, which
    /// is exactly as deep as `/params`.)
    private func nearest(
        _ instance: JSONValue, _ branches: [JSONValue], _ outcomes: [[Failure]],
        _ path: String, _ depth: Int, _ refs: Set<String>, _ closure: Members
    ) -> String {
        let tagged = branches.indices.filter { carriesTags(instance, of: branches[$0]) }
        if tagged.count == 1, let index = tagged.first {
            var all: [Failure] = []
            check(instance, against: branches[index], at: path, depth: depth + 1, refs: refs, members: closure,
                  stopAtFirst: false, into: &all)
            return "the branch it is tagged for fails: " + all.map(\.description).joined(separator: "; ")
        }
        let deepest = outcomes.compactMap(\.first).max {
            $0.path.split(separator: "/").count < $1.path.split(separator: "/").count
        }
        return "nearest: " + (deepest?.description ?? "-")
    }

    /// Whether `instance` has every tag `schema` declares: a property whose
    /// schema is a single-value `enum` or a `const`. A schema with no tags is
    /// never "the one meant".
    private func carriesTags(_ instance: JSONValue, of schema: JSONValue) -> Bool {
        var branch = schema
        var hops = 0
        while let pointer = branch["$ref"]?.stringValue, let target = resolve(pointer), hops < 8 {
            branch = target
            hops += 1
        }
        guard let properties = branch["properties"]?.objectValue else { return false }
        var tags = 0
        for (name, property) in properties {
            let values = property["const"].map { [$0] } ?? property["enum"]?.arrayValue ?? []
            guard values.count == 1, let tag = values.first else { continue }
            tags += 1
            guard let actual = instance[name], Self.jsonEqual(actual, tag) else { return false }
        }
        return tags > 0
    }

    /// Whether a schema splits its members between `properties` and a
    /// combinator beside them (the file header).
    private static func hasCombinator(_ keywords: [String: JSONValue]) -> Bool {
        keywords["allOf"] != nil || keywords["anyOf"] != nil || keywords["oneOf"] != nil
    }

    /// A JSON pointer within this document: `#`, `#/definitions/Name`, …
    private func resolve(_ pointer: String) -> JSONValue? {
        guard pointer.hasPrefix("#") else { return nil }
        var node = document
        for token in pointer.dropFirst().split(separator: "/", omittingEmptySubsequences: true) {
            let key = token.replacingOccurrences(of: "~1", with: "/").replacingOccurrences(of: "~0", with: "~")
            switch node {
            case let .object(members):
                guard let next = members[key] else { return nil }
                node = next
            case let .array(elements):
                guard let index = Int(key), elements.indices.contains(index) else { return nil }
                node = elements[index]
            default:
                return nil
            }
        }
        return node
    }

    // MARK: - Primitives

    static func instance(_ value: JSONValue, hasType type: String) -> Bool {
        switch (type, value) {
        case ("null", .null), ("boolean", .bool), ("string", .string), ("array", .array), ("object", .object):
            true
        case ("integer", .int):
            true
        case ("number", .int), ("number", .double):
            true
        default:
            false
        }
    }

    static func typeName(of value: JSONValue) -> String {
        switch value {
        case .null: "null"
        case .bool: "boolean"
        case .int: "integer"
        case .double: "number (not an integer)"
        case .string: "string"
        case .array: "array"
        case .object: "object"
        }
    }

    /// JSON equality: numbers by value, `1 == 1.0`; arrays in order; objects
    /// by members.
    static func jsonEqual(_ lhs: JSONValue, _ rhs: JSONValue) -> Bool {
        switch (lhs, rhs) {
        case let (.array(left), .array(right)):
            left.count == right.count && zip(left, right).allSatisfy { jsonEqual($0.0, $0.1) }
        case let (.object(left), .object(right)):
            left.count == right.count && left.allSatisfy { key, value in
                right[key].map { jsonEqual(value, $0) } ?? false
            }
        default:
            if let left = lhs.doubleValue, let right = rhs.doubleValue { left == right } else { lhs == rhs }
        }
    }

    /// Runs `work` on a thread of its own, with a 64 MiB stack, and returns
    /// its value without blocking the caller's thread.
    ///
    /// Off the pool, because the schema suites run beside timing-sensitive
    /// tests elsewhere in the package. Parsing the 200 KB union files and
    /// validating against them on the concurrency pool — several tests at
    /// once, each parsing its own copy — delayed a 300 ms self-test deadline
    /// past its 100 ms margin: `aSlowButSteadySelfTestIsNotCutOff` failed in
    /// each of four full runs with these suites — the first two with the
    /// validation behind a semaphore wait, which blocks a pool thread just
    /// the same — and passed without them. Loaded once and off the pool, the
    /// next three full runs passed (measured, 2026-10-05).
    ///
    /// The stack: a test's concurrency thread has 512 KiB, and one level of
    /// `check` in a debug build takes several KiB of it — a `$ref` cycle with
    /// the cycle check removed overflowed it (SIGBUS) before 120 levels. The
    /// codex schema nests a message a few dozen levels deep: inside that
    /// budget, but not by a margin worth trusting.
    static func offPool<T: Sendable>(_ work: @escaping @Sendable () -> T) async -> T {
        await withCheckedContinuation { continuation in
            let thread = Thread { continuation.resume(returning: work()) }
            thread.stackSize = 64 << 20
            thread.start()
        }
    }

    /// A member name as a JSON-pointer token.
    static func escape(_ name: String) -> String {
        name.replacingOccurrences(of: "~", with: "~0").replacingOccurrences(of: "/", with: "~1")
    }

    /// Every keyword at a schema position in `document` that this validator
    /// neither checks nor ignores — the audit that keeps "unsupported" from
    /// hiding in a branch no test happens to reach.
    static func unsupportedKeywords(in document: JSONValue) -> Set<String> {
        var found: Set<String> = []
        func walk(_ schema: JSONValue) {
            guard case let .object(keywords) = schema else { return }
            for (keyword, value) in keywords {
                if !annotations.contains(keyword), !assertions.contains(keyword) { found.insert(keyword) }
                switch keyword {
                case "properties", "definitions":
                    value.objectValue?.values.forEach(walk)
                case "additionalProperties":
                    walk(value)
                case "items":
                    if case let .array(positional) = value { positional.forEach(walk) } else { walk(value) }
                case "anyOf", "oneOf", "allOf":
                    value.arrayValue?.forEach(walk)
                default:
                    break
                }
            }
        }
        walk(document)
        return found
    }
}
