//  SchemaValidatorTests.swift — the validator the protocol-drift tests stand
//  on, tested on its own.
//
//  A validator that accepted everything would make every conformance test
//  pass for the wrong reason (CLAUDE.md pattern 3). So each keyword is shown
//  failing as well as passing, and the pinned schema itself is used to show
//  that a message missing a required field is caught.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

private func validator(_ schema: JSONValue) -> SchemaValidator {
    SchemaValidator(document: schema)
}

private func passes(_ instance: JSONValue, _ schema: JSONValue) async -> Bool {
    await validator(schema).failures(of: instance).isEmpty
}

@Suite("schema validator: keywords")
struct SchemaValidatorKeywordTests {
    @Test("boolean schemas: true allows anything, false nothing")
    func booleanSchemas() async {
        #expect(await passes(["any": [1, nil]], true))
        #expect(await !passes(.null, false))
        #expect(await !passes(["x": 1], ["properties": ["x": false]]))
    }

    @Test("type, including a list with null")
    func types() async {
        #expect(await passes("s", ["type": "string"]))
        #expect(await !passes(1, ["type": "string"]))
        #expect(await passes(.null, ["type": ["string", "null"]]))
        #expect(await passes("s", ["type": ["string", "null"]]))
        #expect(await !passes(true, ["type": ["string", "null"]]))
        #expect(await passes([], ["type": "array"]))
        #expect(await passes(["k": 1], ["type": "object"]))
        #expect(await !passes([], ["type": "object"]))
    }

    @Test("integer is strict: 1.0 is a number, not an integer; and a boolean is neither")
    func integers() async {
        #expect(await passes(1, ["type": "integer"]))
        #expect(await !passes(.double(1.0), ["type": "integer"]))
        #expect(await passes(.double(1.0), ["type": "number"]))
        #expect(await passes(1, ["type": "number"]))
        #expect(await !passes(true, ["type": "integer"]))
        #expect(await !passes(true, ["type": "number"]))
    }

    @Test("enum and const, numbers compared by value")
    func enumAndConst() async {
        #expect(await passes("cancel", ["enum": ["accept", "cancel"]]))
        #expect(await !passes("maybe", ["enum": ["accept", "cancel"]]))
        #expect(await passes(.null, ["enum": ["a", nil]]))
        #expect(await passes("x", ["const": "x"]))
        #expect(await !passes("y", ["const": "x"]))
        #expect(await passes(.double(2.0), ["const": 2]))
        #expect(await passes(["a": [1]], ["const": ["a": [1]]]))
        #expect(await !passes(["a": [1, 2]], ["const": ["a": [1]]]))
    }

    @Test("required, properties and additionalProperties")
    func objects() async {
        let schema: JSONValue = [
            "type": "object",
            "required": ["id"],
            "properties": ["id": ["type": "string"], "n": ["type": "integer"]],
            "additionalProperties": false,
        ]
        #expect(await passes(["id": "a", "n": 1], schema))
        #expect(await !passes(["n": 1], schema))
        #expect(await !passes(["id": 1], schema))
        #expect(await !passes(["id": "a", "extra": true], schema))
        // additionalProperties as a schema, and absent (anything goes).
        #expect(await passes(["x": "s"], ["additionalProperties": ["type": "string"]]))
        #expect(await !passes(["x": 1], ["additionalProperties": ["type": "string"]]))
        #expect(await passes(["x": 1], ["properties": ["y": ["type": "string"]]]))
    }

    @Test("items, as one schema and as a tuple")
    func items() async {
        #expect(await passes([1, 2], ["items": ["type": "integer"]]))
        #expect(await !passes([1, "2"], ["items": ["type": "integer"]]))
        #expect(await passes([1, "x", true], ["items": [["type": "integer"], ["type": "string"]]]))
        #expect(await !passes(["x", 1], ["items": [["type": "integer"], ["type": "string"]]]))
    }

    @Test("anyOf needs one branch, oneOf exactly one, allOf every one")
    func combinators() async {
        let strings: JSONValue = ["type": "string"]
        let shortStrings: JSONValue = ["type": "string", "maxLength": 3]
        #expect(await passes("abcd", ["anyOf": [strings, shortStrings]]))
        #expect(await !passes(1, ["anyOf": [strings, shortStrings]]))
        #expect(await passes("abcd", ["oneOf": [strings, shortStrings]]))
        #expect(await !passes("abc", ["oneOf": [strings, shortStrings]])) // both match
        #expect(await !passes(1, ["oneOf": [strings, shortStrings]])) // neither
        #expect(await passes("abc", ["allOf": [strings, shortStrings]]))
        #expect(await !passes("abcd", ["allOf": [strings, shortStrings]]))
    }

    @Test("$ref resolves in the document, and its siblings are ignored as draft-07 says")
    func references() async {
        let document: JSONValue = [
            "definitions": ["Status": ["enum": ["on", "off"]], "a/b": ["type": "integer"]],
            "properties": [
                "status": ["$ref": "#/definitions/Status", "description": "ignored", "type": "integer"],
                "escaped": ["$ref": "#/definitions/a~1b"],
            ],
        ]
        #expect(await passes(["status": "on", "escaped": 1], document))
        #expect(await !passes(["status": "dim"], document))
        #expect(await !passes(["escaped": "x"], document))
        #expect(await !passes(["status": "on"], ["properties": ["status": ["$ref": "#/definitions/Missing"]]]))
        #expect(await !passes(1, ["$ref": "other.json#/definitions/X"]))
    }

    @Test("minimum, maximum, minLength and maxLength")
    func bounds() async {
        #expect(await passes(0, ["minimum": 0]))
        #expect(await !passes(-1, ["minimum": 0]))
        #expect(await !passes(11, ["maximum": 10]))
        #expect(await passes("ab", ["minLength": 2]))
        #expect(await !passes("a", ["minLength": 2]))
        #expect(await !passes("abc", ["maxLength": 2]))
        // Characters, not bytes or UTF-16 units.
        #expect(await passes("é😀", ["maxLength": 2]))
    }

    @Test("annotations are ignored, including format")
    func annotations() async {
        #expect(await passes("not a date", ["type": "string", "format": "date-time", "title": "T", "default": "x"]))
        #expect(await passes(5, ["type": "integer", "format": "uint32", "description": "d"]))
    }

    @Test("a keyword the validator does not know is a failure, never a pass")
    func unsupportedKeywordsFail() async {
        let failures = await validator(["patternProperties": ["^x": ["type": "string"]]]).failures(of: ["x": 1])
        #expect(failures.map(\.reason) == ["unsupported schema keyword `patternProperties`"])
        #expect(SchemaValidator.unsupportedKeywords(in: ["properties": ["a": ["if": true]]]) == ["if"])
    }

    @Test("a $ref cycle is reported where it closes, not followed until the stack gives out")
    func cycles() async {
        let document: JSONValue = ["definitions": ["A": ["$ref": "#/definitions/B"], "B": ["$ref": "#/definitions/A"]],
                                   "$ref": "#/definitions/A"]
        #expect(await validator(document).failures(of: 1).map(\.reason) == ["$ref cycle through #/definitions/A"])
        // A recursive schema that consumes the instance as it goes is not a
        // cycle: a tree validates to its leaves.
        let tree: JSONValue = ["definitions": ["Node": ["type": "object", "properties": [
            "children": ["type": "array", "items": ["$ref": "#/definitions/Node"]],
        ]]], "$ref": "#/definitions/Node"]
        #expect(await passes(["children": [["children": [["children": []]]], ["children": []]]], tree))
        #expect(await !passes(["children": [["children": [["children": 1]]]]], tree))
    }

    @Test("a tagged union that matches nothing explains the branch the instance is tagged for")
    func taggedExplanation() async {
        let schema: JSONValue = ["oneOf": [
            ["properties": ["method": ["enum": ["a"]], "params": ["required": ["x"]]], "required": ["method"]],
            ["properties": ["method": ["enum": ["b"]], "params": ["required": ["y"]]], "required": ["method"]],
        ]]
        let reasons = await validator(schema).failures(of: ["method": "b", "params": [:]]).map(\.reason)
        #expect(reasons == [
            "matches none of oneOf's 2 branches; the branch it is tagged for fails: /params: missing required member `y`",
        ])
    }

    @Test("failures say where: a JSON pointer into the instance")
    func failurePaths() async {
        let schema: JSONValue = ["properties": ["outer": ["items": ["properties": ["a/b": ["type": "string"]]]]]]
        let failures = await validator(schema).failures(of: ["outer": [["a/b": "ok"], ["a/b": 2]]])
        #expect(failures.map(\.path) == ["/outer/1/a~1b"])
    }
}

@Suite("schema validator: closed objects")
struct SchemaValidatorClosedObjectTests {
    private func closedFailures(_ instance: JSONValue, _ schema: JSONValue) async -> [SchemaValidator.Failure] {
        await validator(schema).failures(of: instance, closedObjects: true)
    }

    @Test("an undeclared member passes open, as draft-07 says, and fails closed, named where it is")
    func undeclaredMember() async {
        let schema: JSONValue = ["type": "object", "properties": ["ephemeral": ["type": "boolean"]]]
        #expect(await passes(["ephmeral": true], schema))
        #expect(await closedFailures(["ephmeral": true], schema)
            == [SchemaValidator.Failure(path: "/ephmeral", reason: "unexpected member `ephmeral`: the schema does not declare it")])
        #expect(await closedFailures(["ephemeral": true], schema) == [])
    }

    @Test("closed reaches every level: members, items, $ref and combinator branches")
    func everyLevel() async {
        let document: JSONValue = [
            "definitions": ["Input": ["type": "object", "properties": ["text": ["type": "string"]]]],
            "properties": [
                "outer": ["properties": ["inner": ["type": "integer"]]],
                "input": ["type": "array", "items": ["$ref": "#/definitions/Input"]],
                "either": ["anyOf": [["$ref": "#/definitions/Input"], ["type": "null"]]],
            ],
        ]
        let fine: JSONValue = ["outer": ["inner": 1], "input": [["text": "a"]], "either": ["text": "b"]]
        #expect(await closedFailures(fine, document) == [])
        #expect(await closedFailures(["outer": ["inner": 1, "inenr": 2]], document).map(\.path) == ["/outer/inenr"])
        #expect(await closedFailures(["input": [["text": "a"], ["txt": "b"]]], document).map(\.path) == ["/input/1/txt"])
        #expect(await !closedFailures(["either": ["txet": "b"]], document).isEmpty)
        #expect(await passes(["either": ["txet": "b"]], document))
    }

    @Test("what the schema says about other members still rules: true is a free-form map, a schema is checked")
    func additionalPropertiesStillRules() async {
        let schema: JSONValue = ["properties": [
            "config": ["type": ["object", "null"], "additionalProperties": true],
            "env": ["type": "object", "additionalProperties": ["type": "string"]],
        ]]
        #expect(await closedFailures(["config": ["anything": ["nested": 1]], "env": ["HOME": "/"]], schema) == [])
        #expect(await closedFailures(["env": ["HOME": 1]], schema).map(\.path) == ["/env/HOME"])
        // An object schema with no `properties` declares nothing to close.
        #expect(await closedFailures(["free": 1], ["type": "object"]) == [])
    }

    @Test("a level that splits its members between properties and a combinator stays open; below it, closed")
    func splitLevel() async {
        // The shape of ServerNotification.json's root and of a flattened
        // serde enum: shared members beside the branches, each branch its own.
        let schema: JSONValue = [
            "properties": ["at": ["type": "integer"]],
            "oneOf": [
                ["properties": ["kind": ["enum": ["a"]], "a": ["properties": ["x": ["type": "integer"]]]],
                 "required": ["kind"]],
                ["properties": ["kind": ["enum": ["b"]]], "required": ["kind"]],
            ],
        ]
        #expect(await closedFailures(["at": 1, "kind": "a", "a": ["x": 1]], schema) == [])
        #expect(await closedFailures(["at": 1, "kind": "a", "a": ["x": 1, "y": 2]], schema)
            .contains { $0.reason.contains("/a/y: unexpected member `y`") })
    }
}

@Suite("schema validator: against the pinned codex schema")
struct SchemaValidatorPinnedTests {
    @Test("every keyword in every pinned file is one the validator checks or ignores")
    func noUnsupportedKeywordAnywhere() async throws {
        for path in try CodexSchema.pins().keys.sorted() {
            let document = try #require(await PinnedSchemas.validator(path)).document
            #expect(SchemaValidator.unsupportedKeywords(in: document).isEmpty, "\(path)")
        }
    }

    @Test("the mutation check: a delta missing a required field fails, and names the field")
    func missingRequiredFieldFails() async throws {
        let schema = try #require(await PinnedSchemas.validator("v2/AgentMessageDeltaNotification.json"))
        let complete: JSONValue = ["delta": "Hel", "itemId": "item-1", "threadId": "thread-1", "turnId": "turn-1"]
        #expect(await schema.failures(of: complete) == [])

        for field in ["delta", "itemId", "threadId", "turnId"] {
            guard case var .object(members) = complete else { return }
            members[field] = nil
            #expect(await schema.failures(of: .object(members)).map(\.reason) == ["missing required member `\(field)`"])
        }
        // The field named in the docs before the schema corrected them
        // (`text`, ENGINES §4.8) is not a substitute.
        #expect(await !schema.failures(of: ["text": "Hel", "itemId": "i", "threadId": "t", "turnId": "u"]).isEmpty)
    }

    @Test("a deep, $ref-heavy schema validates a real shape and catches a wrong enum inside it")
    func deepValidation() async throws {
        let schema = try #require(await PinnedSchemas.validator("v2/TurnCompletedNotification.json"))
        let completed: JSONValue = [
            "threadId": "thread-1",
            "turn": ["id": "turn-1", "items": [], "status": "completed", "error": nil, "startedAt": 1, "completedAt": 2],
        ]
        #expect(await schema.failures(of: completed) == [])
        guard case var .object(members) = completed, case var .object(turn)? = members["turn"] else { return }
        turn["status"] = "finished"
        members["turn"] = .object(turn)
        #expect(await schema.failures(of: .object(members)).map(\.path) == ["/turn/status"])
        turn["status"] = "completed"
        turn["startedAt"] = .double(1.0)
        members["turn"] = .object(turn)
        #expect(await schema.failures(of: .object(members)).map(\.path) == ["/turn/startedAt"])
    }
}
