//  CodexActGatesTests.swift — the gates' pure halves (the ChatGPT act build
//  plan's X0.8): a file parameter never leaves (0a), a place on this Mac
//  never leaves (0b), the catalogue is the scope (0c), one link per
//  connection (0d); and D7's check of `config.toml` after an Allow. The
//  session's half — each answered Cancel before any rule — is lane X1's.

import Foundation
import GlintCore
import Testing
@testable import GlintEngines

/// Says a path exists only when the test says so, and records every path it
/// was asked about.
final class ScriptedProbe: PathProbe, @unchecked Sendable {
    private let lock = NSLock()
    private let existing: Set<String>
    private var asked: [String] = []

    init(_ existing: Set<String> = []) { self.existing = existing }

    func exists(_ path: String) -> Bool {
        lock.withLock { asked.append(path) }
        return existing.contains(path)
    }

    var paths: [String] { lock.withLock { asked } }
}

private enum Gates {
    static func tool(_ name: String = "linear.save_issue", connection: String = "Linear",
                     readOnly: Bool? = nil, destructive: Bool? = nil,
                     meta: JSONValue = [:], properties: [String: JSONValue] = [:]) -> CodexActCatalogue.Tool
    {
        CodexActCatalogue.Tool(name: name, connection: connection, readOnlyHint: readOnly,
                               destructiveHint: destructive, inputKeys: Set(properties.keys),
                               fileParams: CodexPreflight.fileParams(meta: meta, properties: properties))
    }

    static let marker = CodexActWire.FileParams.descriptionMarker

    static let attach = tool("linear.attach_file", meta: ["openai/fileParams": ["file_path"]],
                             properties: ["file_path": ["type": "string"], "issue": ["type": "string"]])
    static let described = tool("notion.upload", connection: "Notion", properties: [
        "upload": ["type": "string", "description": .string(marker + ", which Codex uploads.")],
        "page": ["type": "string"],
    ])

    static func catalogue(_ tools: [CodexActCatalogue.Tool], meta: JSONValue? = nil) -> CodexActCatalogue {
        CodexActCatalogue(tools: Dictionary(uniqueKeysWithValues: tools.map { ($0.name, $0) }), resources: 0,
                          resourceTemplates: 0, toolListMetaDigest: CodexActCatalogue.digest(ofToolListMeta: meta))
    }

    static func call(_ tool: String, connection: String) -> CodexActCall {
        CodexActCall(itemID: "call_1", tool: tool, connection: connection, linkID: "l", arguments: [:],
                     status: "inProgress", readOnlyHint: nil, hasResult: false, errorText: nil)
    }
}

@Suite("codex act gate 0a: a file from this Mac never leaves")
struct CodexActFileParamsTests {
    @Test("either marker refuses a call that fills the parameter")
    func eitherMarkerRefuses() {
        #expect(Gates.attach.fileParams == ["file_path"])
        #expect(Gates.described.fileParams == ["upload"])
        #expect(CodexActGates.fileParamRefusal(tool: Gates.attach, arguments: ["file_path": "/tmp/x", "issue": "I"])
            == .fileFromMac)
        #expect(CodexActGates.fileParamRefusal(tool: Gates.described, arguments: ["upload": "report.pdf"])
            == .fileFromMac)
        // Any value but null fills it: a number, an object, an empty string.
        for value: JSONValue in [1, ["path": "x"], "", false, []] {
            #expect(CodexActGates.fileParamRefusal(tool: Gates.attach, arguments: ["file_path": value])
                == .fileFromMac, "\(value)")
        }
        // At any depth.
        #expect(CodexActGates.fileParamRefusal(tool: Gates.attach,
                                               arguments: ["items": [["file_path": "a.txt"]], "issue": "I"])
            == .fileFromMac)
    }

    @Test("a declared parameter that is absent or null passes on; a tool that declares none passes")
    func absentOrNullPasses() {
        #expect(CodexActGates.fileParamRefusal(tool: Gates.attach, arguments: ["issue": "I"]) == nil)
        #expect(CodexActGates.fileParamRefusal(tool: Gates.attach, arguments: ["file_path": .null, "issue": "I"])
            == nil)
        #expect(CodexActGates.fileParamRefusal(tool: Gates.attach, arguments: nil) == nil)
        let plain = Gates.tool(properties: ["title": ["type": "string"]])
        #expect(!plain.declaresFileParameter)
        #expect(CodexActGates.fileParamRefusal(tool: plain, arguments: ["title": "T", "file_path": "/etc/hosts"])
            == nil)
    }

    @Test("a file-parameter marker Glint cannot read marks every key, so any filled one refuses")
    func unreadableMarker() {
        let odd = Gates.tool(meta: ["openai/fileParams": ["file_path", 3]],
                             properties: ["title": ["type": "string"], "body": ["type": "string"]])
        #expect(odd.fileParams == ["title", "body"])
        #expect(CodexActGates.fileParamRefusal(tool: odd, arguments: ["title": "T"]) == .fileFromMac)
        #expect(CodexActGates.fileParamRefusal(tool: odd, arguments: [:]) == nil)
    }
}

@Suite("codex act gate 0b: a place on this Mac never leaves")
struct CodexActPathValueTests {
    private func refusal(_ text: String, existing: Set<String> = []) -> CodexActGateRefusal? {
        CodexActGates.pathValueRefusal(arguments: ["description": .string(text)], probe: ScriptedProbe(existing))
    }

    /// Every character but letters and digits percent-encoded.
    private func encoded(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? text
    }

    static let forms: [(CodexActPathForm, String)] = [
        (.fileURL, "see file:///Users/someone/notes.txt"),
        (.fileURL, "FILE:~/notes"),
        (.fileURL, #"File:\\server\share"#),
        (.fileURL, "file:C:/notes"),
        (.homeTilde, "it is in ~/Documents/plan.md"),
        (.homeTilde, "~someone/notes"),
        (.homeVariable, "$HOME/notes"),
        (.homeVariable, "${HOME}"),
        (.homeVariable, "cd $HOME"),
        (.parentSegment, "../secret"),
        (.parentSegment, "a/../b"),
        (.parentSegment, ".."),
        (.parentSegment, #"a\..\b"#),
    ]

    @Test("each form refuses alone, as written, percent-encoded and encoded twice")
    func eachFormRefuses() {
        for (form, text) in Self.forms {
            #expect(refusal(text) == .pathValue(form), "\(text)")
            #expect(refusal(encoded(text)) == .pathValue(form), "encoded: \(text)")
            #expect(refusal(encoded(encoded(text))) == .pathValue(form), "encoded twice: \(text)")
        }
    }

    @Test("an absolute path refuses when it, or a folder above it, is on this Mac — asked by lstat alone")
    func absolutePaths() {
        #expect(refusal("open /Users/someone/notes.txt now", existing: ["/Users/someone/notes.txt"])
            == .pathValue(.absolutePath))
        #expect(refusal("open /Users/someone/gone.txt now", existing: ["/Users"]) == .pathValue(.absolutePath))
        #expect(refusal("(/etc/hosts).", existing: ["/etc/hosts"]) == .pathValue(.absolutePath))
        #expect(refusal(#"{"p":"/var/x"}"#, existing: ["/var"]) == .pathValue(.absolutePath))
        #expect(refusal(encoded("/Users/someone"), existing: ["/Users"]) == .pathValue(.absolutePath))
        // Nothing there: an address's path, an API route, a fraction.
        #expect(refusal("call /api/v1/issues and/or /s") == nil)
        let probe = ScriptedProbe()
        _ = CodexActGates.pathValueRefusal(arguments: ["d": "call /api/v1/issues"], probe: probe)
        #expect(probe.paths == ["/api/v1/issues", "/api/v1", "/api"])
    }

    @Test("an address, a plain sentence and `/` alone are never asked about")
    func neverProbed() {
        let probe = ScriptedProbe(["/", "/example.com"])
        let texts = [
            "https://example.com/a/b?c=d", "//example.com/path", "and/or", "a / b", "/", "100 km/h",
            "Profile: done", "~", "wait...", "x..y", "$HOMEWORK", "1/2",
        ]
        for text in texts {
            #expect(CodexActGates.pathValueRefusal(arguments: ["d": .string(text)], probe: probe) == nil, "\(text)")
        }
        #expect(probe.paths.isEmpty)
    }

    @Test("every string at any depth is read; numbers, keys and booleans are not values to read")
    func everyString() {
        let nested: JSONValue = ["a": [1, true, ["b": ["c": "~/x"]]]]
        #expect(CodexActGates.pathValueRefusal(arguments: nested, probe: ScriptedProbe()) == .pathValue(.homeTilde))
        #expect(CodexActGates.pathValueRefusal(arguments: ["~/key": "plain"], probe: ScriptedProbe()) == nil)
        #expect(CodexActGates.pathValueRefusal(arguments: nil, probe: ScriptedProbe()) == nil)
        #expect(CodexActGates.pathValueRefusal(arguments: ["title": "A plain title, with words."],
                                               probe: ScriptedProbe()) == nil)
    }

    @Test("the real probe lstats: a link to nothing is there, and nothing it names is read")
    func realProbe() throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "glint-probe-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let link = folder.appending(path: "link")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: folder.appending(path: "nowhere").path)
        let probe = LstatPathProbe()
        #expect(probe.exists(link.path))
        #expect(probe.exists(folder.path))
        #expect(!probe.exists(folder.appending(path: "nowhere").path))
        #expect(refusal(link.path) == nil, "the scripted probe knows nothing")
        #expect(CodexActGates.pathValueRefusal(arguments: ["d": .string("see \(link.path)")], probe: probe)
            == .pathValue(.absolutePath))
    }
}

@Suite("codex act gates: what the source may do")
struct CodexActGatesSourceTests {
    @Test("the gates' file never opens, reads or follows a path: the probe is one lstat")
    func onlyLstat() throws {
        let file = LocalCaptures.repositoryRoot
            .appending(path: "Packages/GlintEngines/Sources/GlintEngines/Codex/CodexActGates.swift")
        let source = try String(contentsOf: file, encoding: .utf8)
        let code = source.components(separatedBy: "\n").filter {
            !$0.trimmingCharacters(in: .whitespaces).hasPrefix("//")
        }.joined(separator: "\n")
        #expect(code.contains("lstat(path, &info) == 0"))
        for forbidden in ["open(", "FileHandle", "contentsOf", "contents(atPath", "realpath", "resolvingSymlinks",
                          "FileManager", "readlink", "fileExists", "attributesOfItem", "access(", "opendir"]
        {
            #expect(!code.contains(forbidden), "\(forbidden)")
        }
        // `stat` only as `lstat`: never one that follows a link.
        let follows = try NSRegularExpression(pattern: #"\b(?:f|)stat\(\s*[a-z]"#)
        #expect(follows.firstMatch(in: code, range: NSRange(code.startIndex..., in: code)) == nil)
    }
}

@Suite("codex act gate 0c: the catalogue is the scope")
struct CodexActCatalogueTests {
    @Test("a tool is in scope only on the connection the catalogue lists it under")
    func contains() {
        let catalogue = Gates.catalogue([Gates.tool(), Gates.described])
        #expect(catalogue.contains(connector: "Linear", tool: "linear.save_issue"))
        #expect(!catalogue.contains(connector: "Notion", tool: "linear.save_issue"))
        #expect(!catalogue.contains(connector: "Linear", tool: "linear.delete_issue"))
        #expect(!catalogue.contains(connector: "", tool: ""))
        #expect(CodexActGates.catalogueRefusal(catalogue, call: Gates.call("linear.save_issue", connection: "Linear"))
            == nil)
        #expect(CodexActGates.catalogueRefusal(catalogue, call: Gates.call("linear.save_issue", connection: "Notion"))
            == .notInCatalogue)
        #expect(CodexActGates.catalogueRefusal(catalogue, call: Gates.call("linear.new_tool", connection: "Linear"))
            == .notInCatalogue)
        #expect(catalogue.connections == ["Linear", "Notion"])
    }

    @Test("D15: annotations only tighten — a write by its hints is a write, a read by its hints is its name's kind")
    func annotationsTighten() {
        let rows: [(Bool?, Bool?, Bool)] = [
            (nil, nil, false), (true, nil, false), (true, false, false), (nil, false, false),
            (false, nil, true), (nil, true, true), (true, true, true), (false, false, true),
        ]
        for (readOnly, destructive, write) in rows {
            let tool = Gates.tool(readOnly: readOnly, destructive: destructive)
            #expect(tool.annotationsSayWrite == write, "\(String(describing: readOnly)) \(String(describing: destructive))")
            #expect(tool.kind(byName: .read) == (write ? .write : .read))
            #expect(tool.kind(byName: .write) == .write)
        }
    }

    @Test("the catalogue's _meta is kept as a digest: the same in any key order, changed by any change")
    func metaDigest() throws {
        let first = try #require(JSONValue(parsing: #"{"a":1,"b":{"c":[1,2]}}"#))
        let second = try #require(JSONValue(parsing: #"{"b":{"c":[1,2]},"a":1}"#))
        #expect(CodexActCatalogue.digest(ofToolListMeta: first) == CodexActCatalogue.digest(ofToolListMeta: second))
        #expect(CodexActCatalogue.digest(ofToolListMeta: first)?.count == 64)
        #expect(CodexActCatalogue.digest(ofToolListMeta: nil) == nil)
        #expect(CodexActCatalogue.digest(ofToolListMeta: .null) == nil)
        let catalogue = Gates.catalogue([Gates.tool()], meta: first)
        #expect(!catalogue.metaChanged(in: ["toolListMeta": second]))
        #expect(catalogue.metaChanged(in: ["toolListMeta": ["a": 2, "b": ["c": [1, 2]]]]))
        #expect(catalogue.metaChanged(in: [:]))
        #expect(!Gates.catalogue([Gates.tool()]).metaChanged(in: ["toolListMeta": .null]))
    }
}

@Suite("codex act gate 0d: one link per connection")
struct CodexActLinksTests {
    @Test("a connection's first link is its link; another on it is refused; each connection has its own")
    func oneLink() {
        var links = CodexActLinks()
        #expect(links.check(connection: "Linear", linkID: "link-one") == nil)
        #expect(links.check(connection: "Linear", linkID: "link-one") == nil)
        #expect(links.check(connection: "Linear", linkID: "link-two") == .secondLink)
        #expect(links.check(connection: "Notion", linkID: "link-two") == nil)
        #expect(links.check(connection: "Notion", linkID: "link-one") == .secondLink)
        // The refused one did not replace the first.
        #expect(links.check(connection: "Linear", linkID: "link-one") == nil)
    }

    @Test("a connection seen with and without a link is refused either way round")
    func absentLink() {
        var first = CodexActLinks()
        #expect(first.check(connection: "Linear", linkID: nil) == nil)
        #expect(first.check(connection: "Linear", linkID: nil) == nil)
        #expect(first.check(connection: "Linear", linkID: "link-one") == .secondLink)
        var second = CodexActLinks()
        #expect(second.check(connection: "Linear", linkID: "link-one") == nil)
        #expect(second.check(connection: "Linear", linkID: nil) == .secondLink)
    }

    @Test("its description never names a link")
    func neverLogged() {
        var links = CodexActLinks()
        _ = links.check(connection: "Linear", linkID: "link-secret")
        #expect(!links.description.contains("link-secret"))
        #expect(!String(describing: links).contains("link-secret"))
    }
}

@Suite("codex act D7: a remembered approval in config.toml")
struct CodexActConfigCheckTests {
    @Test("Glint's own config.toml, learned flags and all, holds none")
    func glintsOwn() {
        #expect(CodexActConfigCheck.check(CodexRecipe.configTOML) == nil)
        #expect(CodexRecipe.configTOML.contains("apps = false"), "the features table's apps key is no apps table")
        let learned = CodexLearned(features: ["mcp_lazy_stdio_startup"], skills: [])
        #expect(CodexActConfigCheck.check(CodexRecipe.configTOML(learned: learned)) == nil)
    }

    @Test("an apps table or key, or an approval_mode anywhere, is a must-stop")
    func remembered() {
        let texts = [
            "\n[apps.x.tools.y]\napproval_mode = \"approve\"\n",
            "[apps]\n",
            "[apps._default]\ndefault_tools_approval_mode = \"prompt\"\n",
            "[[apps.list]]\nname = \"x\"\n",
            "approval_mode = \"approve\"\n",
            "[tools]\nx = { approval_mode = \"approve\" }\n",
            "[mcp_servers.x.tools.y]\napproval_mode = \"approve\"\n",
            "[features]\napps = false\n[apps.x]\n",
        ]
        for text in texts {
            #expect(CodexActConfigCheck.check(CodexRecipe.configTOML + "\n" + text) == .configChanged, "\(text)")
        }
        // Top-level keys come before the first table; after one, a dotted
        // key is that table's (TOML), as Glint's own `[features] apps` is.
        for text in ["apps.x.enabled = true\n", "\"apps\".x = 1\n", "apps = { x = 1 }\n"] {
            #expect(CodexActConfigCheck.check(text + CodexRecipe.configTOML) == .configChanged, "\(text)")
            #expect(CodexActConfigCheck.check(CodexRecipe.configTOML + "\n" + text) == nil, "\(text)")
        }
    }

    @Test("a comment, a string value or another table's apps key is not one")
    func notRemembered() {
        let texts = [
            "# [apps.x]\n# approval_mode = 1\n",
            "[features]\napps = true\n",
            "[skills]\nnote = \"see apps\"\n",
            "[projects.\"/fake/project\"]\ntrust_level = \"trusted\"\n",
            "model = \"x\" # approval_mode\n",
        ]
        for text in texts {
            #expect(CodexActConfigCheck.check(text) == nil, "\(text)")
        }
    }
}
