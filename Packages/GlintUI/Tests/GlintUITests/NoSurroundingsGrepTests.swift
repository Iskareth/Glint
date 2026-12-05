//  NoSurroundingsGrepTests.swift — D1 (M10a, owner 2026-11-18; THREAT-MODEL
//  T12, T39), held in App's source. `App/` has no test target (CLAUDE.md),
//  so the rule that App reads and sends no document text beyond the
//  selection is held here, by the source: no read of the text around a
//  selection, no `+ context` choice anywhere — the popover's, the Connect
//  card's carried one — and every `PromptBuilder.Context` App builds,
//  for a first turn and for an act conversation's first message, carries the
//  app's name and the window title and nothing else.
//
//  The values these build are held in their packages: `Context` has no
//  field for the text (`PromptBuilderTests.noDocumentTextBeyondTheSelectionIsSent`),
//  the reader asks for none (`NoSurroundingsTests` [Access]). Comment lines
//  are skipped (`codeLines`).

import Foundation
import Testing

private let root = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .deletingLastPathComponent().deletingLastPathComponent()

private func appSources() throws -> [(name: String, lines: [String])] {
    let app = root.appendingPathComponent("App")
    guard let walker = FileManager.default.enumerator(at: app, includingPropertiesForKeys: nil) else { return [] }
    var out: [(String, [String])] = []
    for case let url as URL in walker where url.pathExtension == "swift" {
        out.append((url.path.replacingOccurrences(of: root.path + "/", with: ""),
                    codeLines(of: try String(contentsOf: url, encoding: .utf8))))
    }
    return out
}

@Suite("No document text beyond the selection, in App")
struct NoSurroundingsGrepTests {
    /// Mutations: `access.reader.surroundings(of:…)` back in `open()`; the
    /// act message's `before: host.context.surroundings?.before`; the
    /// Connect card's `includeContext: host.includeContext`.
    @Test func appReadsAndCarriesNoTextAroundTheSelection() throws {
        let sources = try appSources()
        #expect(sources.count > 40, "App's sources were not read: \(sources.count)")
        let banned = ["surroundings(of:", "SurroundingText", "includeContext", "sendsSurroundings",
                      "contextOnCarryOn", "context.surroundings", "beforeCharacters", "afterCharacters"]
        for (name, lines) in sources {
            for line in lines {
                for word in banned {
                    #expect(!line.contains(word), "\(name): \(line.trimmingCharacters(in: .whitespaces))")
                }
            }
        }
    }

    /// Every context App builds is the app and the title — the request's
    /// and the act conversation's — and none names `before:` or `after:`.
    @Test func everyContextAppBuildsIsTheAppAndTheTitle() throws {
        var built = 0
        for (name, lines) in try appSources() {
            for (index, line) in lines.enumerated() where line.contains("PromptBuilder.Context(") {
                built += 1
                let call = lines[index ..< min(index + 3, lines.count)].joined(separator: " ")
                #expect(call.contains("PromptBuilder.Context(appName: ") && call.contains("windowTitle: "),
                        "\(name): \(call)")
                #expect(!call.contains("before:") && !call.contains("after:"), "\(name): \(call)")
            }
        }
        #expect(built >= 2, "the request's and the act conversation's contexts were not found: \(built)")
    }
}
