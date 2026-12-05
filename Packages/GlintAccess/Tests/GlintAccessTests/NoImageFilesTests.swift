//  NoImageFilesTests.swift — no screenshot reaches the disk, held by reading
//  the repository (PLAN §3.11 c3, THREAT-MODEL T18).
//
//  "Held in memory only and sent as base64 — never written to disk, not even
//  as a temporary file." The code that could break that is spread over every
//  package and App, which has no test target, so the rule is held here, by
//  reading the source. Five rules, each with its own roots:
//
//  (a) No source file — Swift, shell or Python — names the APIs that turn an
//      image into a file: ImageIO's URL and data-consumer destinations, a
//      URL's data consumer, or the path-taking image input of Codex's schema. `Tools/fixtures/` is left out: it holds the
//      pinned Codex schema, which names the latter.
//  (b) A Swift file that names an image type or the capture API names no
//      file-writing API, and nothing that keeps an image another way: the
//      pasteboard at all — Glint's own seam included, whose `restore` puts
//      back whatever flavours it is handed — a drag or copy that hands one
//      over, or the defaults (M5 review, finding 4 and its second round).
//      The one exempt directory is `GlintUIDemo`, a dev-only executable that
//      renders the app's own icons to PNG and ships nothing.
//  (c) No test names the system capture adapters or the calls they make, so
//      no ungated test can reach the screen. `CaptureLiveTests` (gated) and
//      this file are the exemptions.
//  (d) The pasteboard keeps no image. A Swift file that names the pasteboard
//      names no image flavour; only `SystemPasteboard` writes data to it, and
//      only Glint's markers and the flavours it captured, through the methods
//      pinned here; and a snapshot is built only by its `capture()`. Text
//      writes stay allowed. The one exempt file is `Tools/spike-ax.swift`, a
//      standalone script with its own pasteboard code, which takes no image.
//  (e) The image's text form — its base64 and its data URL — is read only by
//      `ImageAttachment`, which makes it, and the two engines' wire encoders,
//      which send it. Anywhere else, a text write of it keeps the image as
//      text, on the pasteboard or in a file, and no rule above sees it.
//
//  Comment lines are skipped — `//` and `///` in Swift, `#` in shell and
//  Python — so prose may name what code must not. Every forbidden token
//  below is built by concatenation, so this file never names one — but for
//  the pasteboard's own name, which the paths here cannot avoid.

import Foundation
import Testing

/// The repository root, from this file's own path:
/// `Packages/GlintAccess/Tests/GlintAccessTests/NoImageFilesTests.swift`.
private let repositoryRoot = URL(fileURLWithPath: #filePath)
    .deletingLastPathComponent() // GlintAccessTests
    .deletingLastPathComponent() // Tests
    .deletingLastPathComponent() // GlintAccess
    .deletingLastPathComponent() // Packages
    .deletingLastPathComponent() // the repository

// MARK: - The rules' tokens, never spelled whole

/// Rule (a): an image written to a URL — ImageIO's URL destination, and its
/// data-consumer destination, whose one file-backed consumer is a URL's —
/// and Codex's path-taking image input.
private let fileImageTokens = [
    "CGImageDestinationCreate" + "WithURL",
    "CGImageDestinationCreateWith" + "DataConsumer",
    "CGDataConsumer" + "(url",
    "local" + "Image",
    "Local" + "Image",
    "local" + "_image",
]

/// Rule (b): what makes a file an image file.
private let imageTriggers = [
    "Image" + "Attachment", "CG" + "Image", "NS" + "Image", "NSBitmap" + "ImageRep",
    "representation" + "(using:", "tiff" + "Representation", "SCScreenshot" + "Manager", "Image" + "Encoder",
]

/// Rule (b): what writes a file. `FileHandle(forUpdating` covers the URL and
/// the path forms; the stream and C forms take a path too.
private let fileWrites = [
    "write" + "(to:", "write" + "(toFile:", "write" + "Atomically", "create" + "File(",
    "FileHandle" + "(forWritingTo", "FileHandle" + "(forWritingAtPath", "FileHandle" + "(forUpdating",
    "OutputStream" + "(url", "OutputStream" + "(toFileAtPath", "fopen" + "(",
    "NSTemporary" + "Directory", "temporary" + "Directory",
]

/// Rule (b): what keeps an image past the turn without a file of Glint's
/// own (M5 review, finding 4). **The pasteboard** — a clipboard manager or
/// Universal Clipboard keeps what it is given: the writes that take an
/// object or raw data (an `NSImage`, a PNG's bytes), a promise of data, and
/// a drag or a copy that hands one over. **The defaults and scene
/// storage** — plists on disk. An image file reads no setting either: one
/// it needs is handed to it.
private let keepingWrites = [
    "writeObjects" + "(", "setData" + "(", "setDataProvider" + "(", "setPropertyList" + "(",
    "writeFileWrapper" + "(", "NSItem" + "Provider(", "NSDragging" + "Item(", "NSFilePromise" + "Provider",
    "draggable" + "(", "copyable" + "(",
    "User" + "Defaults", "@App" + "Storage", "@Scene" + "Storage",
]

/// Rules (b) and (d): the pasteboard, named at all — `NSPasteboard`, Glint's
/// `Pasteboard` seam and its `PasteboardSnapshot`, an `access.pasteboard`.
/// An image file names none (M5 review, finding 4, second round): the
/// seam's `restore` puts back whatever flavours it is handed, so an image
/// file that reached it could keep a PNG on the clipboard without one raw
/// write; and a text write of the image's base64 is the image. No image
/// file names the pasteboard today. A file that does is read by rule (d).
private let pasteboardNames = ["Paste" + "board", "paste" + "board"]

/// Rule (c): the system capture adapters and the calls they make.
private let systemCaptureTokens = [
    "System" + "ScreenCapturer", "System" + "WindowLister", "SCScreenshot" + "Manager",
    "SCShareable" + "Content", "CGPreflightScreen" + "CaptureAccess", "CGRequestScreen" + "CaptureAccess",
    "CGWindowList" + "CopyWindowInfo",
]

/// Rule (b)'s one exempt directory, relative to the root.
private let imageWriteExemptions: Set<String> = ["Packages/GlintUI/Sources/GlintUIDemo/"]

/// Rule (d): the pasteboard flavours an image goes on the clipboard as —
/// `NSPasteboard.PasteboardType`'s members, the system type identifiers,
/// `UTType`'s and the old `kUTType` constants, the old pasteboard names.
private let imageFlavours = [
    "." + "png", "." + "jpeg", "." + "jpg", "." + "tiff", "." + "heic", "." + "heif", "." + "gif", "." + "bmp",
    "." + "webp", "." + "webP", "." + "pdf", "public." + "image", "UTType." + "image",
    "kUTType" + "Image", "kUTType" + "PNG", "kUTType" + "JPEG", "kUTType" + "TIFF", "kUTType" + "GIF",
    "kUTType" + "BMP", "kUTType" + "PDF", "TIFF" + "PboardType", "PDF" + "PboardType",
]

/// Rule (d): the pasteboard writes that take data, not a string.
private let pasteboardDataWrites = [
    "setData" + "(", "writeObjects" + "(", "setDataProvider" + "(", "setPropertyList" + "(", "writeFileWrapper" + "(",
]

/// Rule (d): the one file that writes data to the pasteboard.
private let pasteboardWriter = "Packages/GlintAccess/Sources/GlintAccess/SystemPasteboard.swift"

/// Rule (d): what the writer's data writes may write — a marker's value, or
/// the items `restore` rebuilt from the flavours `capture()` took. Every
/// line that writes data names one.
private let writerDataArguments = ["Data(\"1\".utf8)", "Data(source.utf8)", "flavour.data", "writeObjects" + "(objects)"]

/// Rule (d): the writer's methods. One more is a new way to write the
/// pasteboard: add it here only once it is shown to write text, a marker or
/// what was captured, and say so in THREAT-MODEL T18.
private let writerMethods: Set<String> = [
    "pasteboard", "changeCount", "capture", "writeTransient", "writePlain", "writeSourced", "writeConcealed",
    "restore", "readString",
]

/// Rule (d): what builds a snapshot — its initialiser's last label, which
/// the inferred `.init(…)` needs too — and the two files that may: the one
/// that declares it and the capture.
private let snapshotBuilds = ["Pasteboard" + "Snapshot(", "unreadable" + "Types:"]
private let snapshotBuilders: Set<String> = [
    "Packages/GlintAccess/Sources/GlintAccess/Pasteboard.swift", pasteboardWriter,
]

/// Rule (d)'s one exempt file.
private let pasteboardExemptions: Set<String> = ["Tools/spike-ax.swift"]

/// Rule (e): reading the image's text form.
private let imageTextReads = ["." + "base64", "data" + "URL"]

/// Rule (e): the files that may — the attachment that makes it, and the
/// two engines' wire encoders that send it.
private let imageTextReaders: Set<String> = [
    "Packages/GlintCore/Sources/GlintCore/ImageAttachment.swift",
    "Packages/GlintEngines/Sources/GlintEngines/StreamJSON/StreamJSONOutbound.swift",
    "Packages/GlintEngines/Sources/GlintEngines/Codex/CodexProtocol.swift",
]

/// Rule (c)'s exempt test files, by name.
private let systemCaptureExemptions: Set<String> = ["CaptureLiveTests.swift", "NoImageFilesTests.swift"]

// MARK: - Reading the tree

private enum Language {
    case swift, shell, python

    init?(_ url: URL) {
        switch url.pathExtension {
        case "swift": self = .swift
        case "sh": self = .shell
        case "py": self = .python
        default: return nil
        }
    }

    var commentPrefix: String { self == .swift ? "//" : "#" }
}

/// A source file, its path from the root, and its code lines.
private struct SourceFile {
    let path: String
    let language: Language
    let lines: [String]

    func names(_ token: String) -> String? {
        lines.first { $0.contains(token) }
    }
}

/// The code lines of `source`: every line whose first non-blank characters
/// start a comment is dropped.
private func codeLines(_ source: String, language: Language) -> [String] {
    source.components(separatedBy: .newlines).filter { line in
        !line.trimmingCharacters(in: .whitespaces).hasPrefix(language.commentPrefix)
    }
}

/// `Packages/*/<folder>`, as roots.
private func packageRoots(_ folder: String) -> [String] {
    let packages = repositoryRoot.appendingPathComponent("Packages")
    let names = (try? FileManager.default.contentsOfDirectory(atPath: packages.path)) ?? []
    return names.sorted().map { "Packages/\($0)/\(folder)" }
        .filter { FileManager.default.fileExists(atPath: repositoryRoot.appendingPathComponent($0).path) }
}

/// Every source file under `roots`, in `languages`, except under `excluded`.
private func sources(under roots: [String], languages: Set<Language>, excluding excluded: [String] = [])
    -> [SourceFile]
{
    var files: [SourceFile] = []
    let rootPath = repositoryRoot.standardizedFileURL.path
    for root in roots {
        let base = repositoryRoot.appendingPathComponent(root)
        guard let walker = FileManager.default.enumerator(at: base, includingPropertiesForKeys: nil) else {
            continue
        }
        for case let url as URL in walker {
            guard let language = Language(url), languages.contains(language) else { continue }
            let path = String(url.standardizedFileURL.path.dropFirst(rootPath.count + 1))
            guard !excluded.contains(where: { path.hasPrefix($0) }),
                  let text = try? String(contentsOf: url, encoding: .utf8)
            else { continue }
            files.append(SourceFile(path: path, language: language, lines: codeLines(text, language: language)))
        }
    }
    return files
}

private let productRoots = packageRoots("Sources") + ["App", "Practice", "TestBed", "Tools"]

// MARK: - (a) No file names an image-to-file API

@Test func noSourceNamesAnImageFileAPI() {
    let files = sources(under: productRoots, languages: [.swift, .shell, .python], excluding: ["Tools/fixtures/"])
    // The walk reached every kind of root, or the rule holds over nothing.
    let paths = Set(files.map(\.path))
    #expect(files.count > 100, "only \(files.count) files read")
    for known in ["App/Coordinator.swift", "Tools/fake-codex.sh", "Tools/spike-codex.py", "TestBed/main.swift",
                  "Practice/main.swift", "Packages/GlintEngines/Sources/GlintEngines/Codex/CodexProtocol.swift"]
    {
        let read = paths.contains(known)
        #expect(read, "\(known) was not read")
    }
    #expect(!paths.contains { $0.hasPrefix("Tools/fixtures/") })

    for file in files {
        for token in fileImageTokens {
            if let line = file.names(token) {
                Issue.record("\(file.path) names `\(token)`: \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
    }
}

// MARK: - (b) An image file writes no file

@Test func noImageFileWritesAFile() {
    #expect(imageWriteExemptions == ["Packages/GlintUI/Sources/GlintUIDemo/"])
    let files = sources(under: productRoots, languages: [.swift])
    let exempt = files.filter { file in imageWriteExemptions.contains { file.path.hasPrefix($0) } }
    // The exemption covers files that exist, and exactly those of its folder.
    #expect(exempt.contains { $0.path.hasSuffix("GlintUIDemo/IconRenders.swift") })

    let triggered = files.filter { file in
        !exempt.contains { $0.path == file.path } && imageTriggers.contains { file.names($0) != nil }
    }
    // The files this rule exists for are among those it reads.
    let triggeredPaths = Set(triggered.map(\.path))
    for known in ["Packages/GlintAccess/Sources/GlintAccess/Capture/ImageEncoder.swift",
                  "Packages/GlintAccess/Sources/GlintAccess/Capture/SystemScreenCapturer.swift",
                  "Packages/GlintCore/Sources/GlintCore/ImageAttachment.swift",
                  "App/Wiring/CaptureWiring.swift"]
    {
        let triggers = triggeredPaths.contains(known)
        #expect(triggers, "\(known) was not read as an image file")
    }
    // Glint's pasteboard files are read, and none is an image file: their
    // writes are rule (d)'s to read.
    let pasteboardFiles = [pasteboardWriter, "Packages/GlintAccess/Sources/GlintAccess/TextInserter.swift",
                           "Packages/GlintAccess/Sources/GlintAccess/SelectionReader.swift",
                           "App/Onboarding/CompanionWindowController.swift"]
    for path in pasteboardFiles {
        #expect(files.contains { $0.path == path }, "\(path) was not read")
        #expect(!triggeredPaths.contains(path), "\(path) names an image type")
    }

    for file in triggered {
        for (write, line) in persistentWritesNamed(in: file) {
            Issue.record("""
            \(file.path) names an image type and `\(write)`: \(line.trimmingCharacters(in: .whitespaces))
            """)
        }
    }
}

/// The rule (b) tokens `file` names, each with the first code line naming it.
private func persistentWritesNamed(in file: SourceFile) -> [(token: String, line: String)] {
    (fileWrites + keepingWrites + pasteboardNames).compactMap { token in file.names(token).map { (token, $0) } }
}

/// The rule (b) tokens a probe's code names, as an image file would.
private func persistentWritesNamed(inProbe code: String) -> [String] {
    let file = SourceFile(path: "probe.swift", language: .swift, lines: codeLines(code, language: .swift))
    return persistentWritesNamed(in: file).map(\.token)
}

/// Rule (b) reads an image kept by the pasteboard or the defaults as kept
/// on disk: a clipboard manager or Universal Clipboard keeps what the
/// pasteboard is given, and the defaults are a plist (M5 review, finding 4).
/// Comments are prose. Mutations: drop the pasteboard tokens; drop the
/// defaults tokens.
@Test func anImagePutOnThePasteboardOrInTheDefaultsIsAWrite() {
    let named = persistentWritesNamed(inProbe:)
    let writeObjects = "writeObjects" + "(", setData = "setData" + "(", provider = "setDataProvider" + "("
    let itemProvider = "NSItem" + "Provider(", defaults = "User" + "Defaults", storage = "@App" + "Storage"
    let png = "." + "png", tiff = "." + "tiff"
    let imageObject = "    let image = NSImage(cgImage: cg, size: .zero)\n"
        + "    NSPasteboard.general.\(writeObjects)[image])"
    #expect(named(imageObject).contains(writeObjects))
    #expect(named("    pasteboard.\(setData)png, forType: \(png))").contains(setData))
    #expect(named("    item.\(provider)source, forTypes: [\(tiff)])") == [provider])
    #expect(named("    return \(itemProvider)object: image)") == [itemProvider])
    #expect(named("    \(defaults).standard.set(encoded.data, forKey: \"last\")") == [defaults])
    #expect(named("    \(storage)(\"last\") var last = Data()") == [storage])
    // Prose is not code.
    #expect(named("    // NSPasteboard.general.\(writeObjects)[image]) would keep it").isEmpty)
}

/// Rule (b) reads an image file's use of the pasteboard as a write, Glint's
/// own seam included (M5 review, finding 4, second round). The seam's
/// `restore` puts back whatever flavours it is handed, so a snapshot built
/// from the screenshot's bytes keeps a PNG on the clipboard without a raw
/// write; and a text write of the image's base64 keeps the image as text,
/// so in an image file a text write is a write too. Mutation: drop the
/// pasteboard names.
@Test func anImageHandedToThePasteboardSeamIsAWrite() {
    let named = persistentWritesNamed(inProbe:)
    let board = "paste" + "board", seam = "Paste" + "board"
    let png = "." + "png", unreadable = "unreadable" + "Types:", base64 = "." + "base64"
    // The route the review planted in `CaptureWiring`: no raw write at all.
    let restoreRoute = """
            if let board = host?.access.\(board) {
                let flavour = \(seam)Snapshot.Flavour(type: "public\(png)", data: encoded.attachment.data)
                let kept = \(seam)Snapshot(changeCount: -1, items: [[flavour]], \(unreadable) 0)
                _ = board.restore(kept, ownedChangeCount: board.changeCount())
            }
    """
    #expect(!named(restoreRoute).isEmpty)
    #expect(named("    func keep(on board: any \(seam)) {").contains(seam))
    #expect(named("    _ = host?.access.\(board).writePlain(encoded.attachment\(base64))").contains(board))
    #expect(named("    \(board).setString(text, forType: .string)").contains(board))
    // Prose is not code.
    #expect(named("    // the \(board) is never handed this image").isEmpty)
}

// MARK: - (d) The pasteboard keeps no image

@Test func thePasteboardKeepsNoImage() {
    #expect(pasteboardExemptions == ["Tools/spike-ax.swift"])
    let files = sources(under: productRoots, languages: [.swift])
    // The files this rule exists for are among those it reads, as files that
    // name the pasteboard.
    let pasteboardFiles = Set(files.filter(namesThePasteboard).map(\.path))
    for known in [pasteboardWriter, "Packages/GlintAccess/Sources/GlintAccess/Pasteboard.swift",
                  "Packages/GlintAccess/Sources/GlintAccess/TextInserter.swift",
                  "Packages/GlintAccess/Sources/GlintAccess/SelectionReader.swift",
                  "App/Onboarding/CompanionWindowController.swift"]
    {
        let read = pasteboardFiles.contains(known)
        #expect(read, "\(known) was not read as a file that names the pasteboard")
    }
    // The exemption is a file that exists and takes no image.
    let spike = files.first { $0.path == "Tools/spike-ax.swift" }
    #expect(spike != nil, "Tools/spike-ax.swift was not read")
    if let spike {
        let image = imageTriggers.first { spike.names($0) != nil }
        #expect(image == nil, "Tools/spike-ax.swift names \(image ?? "")")
    }
    // The pin is what the writer declares, so a method that goes cannot
    // leave a name another could take unread.
    let declared = Set(files.first { $0.path == pasteboardWriter }?.lines.compactMap(declaredFunction) ?? [])
    #expect(declared == writerMethods, "the writer declares \(declared.sorted())")

    for file in files where !pasteboardExemptions.contains(file.path) {
        for (token, line) in pasteboardBreaches(in: file) {
            Issue.record("""
            \(file.path) lets the pasteboard keep an image, `\(token)`: \(line.trimmingCharacters(in: .whitespaces))
            """)
        }
    }
}

private func namesThePasteboard(_ file: SourceFile) -> Bool {
    pasteboardNames.contains { file.names($0) != nil }
}

/// The name a code line declares with `func`, if it declares one.
private func declaredFunction(_ line: String) -> String? {
    guard let keyword = line.range(of: "func ") else { return nil }
    let name = line[keyword.upperBound...].prefix { $0.isLetter || $0.isNumber || $0 == "_" }
    return name.isEmpty ? nil : String(name)
}

/// Rule (d) on one file: each breach, as the token and the code line naming it.
private func pasteboardBreaches(in file: SourceFile) -> [(token: String, line: String)] {
    var breaches: [(token: String, line: String)] = []
    if namesThePasteboard(file) {
        breaches += imageFlavours.compactMap { flavour in file.names(flavour).map { (flavour, $0) } }
    }
    let isWriter = file.path == pasteboardWriter
    let buildsSnapshots = snapshotBuilders.contains(file.path)
    for line in file.lines {
        for write in pasteboardDataWrites where line.contains(write) {
            let writesWhatItMay = isWriter && writerDataArguments.contains { line.contains($0) }
            if !writesWhatItMay { breaches.append((write, line)) }
        }
        if !buildsSnapshots {
            breaches += snapshotBuilds.filter { line.contains($0) }.map { ($0, line) }
        }
        if isWriter, let method = declaredFunction(line), !writerMethods.contains(method) {
            breaches.append(("func " + method, line))
        }
    }
    return breaches
}

/// Rule (d) reads what would let the pasteboard keep an image: an image
/// flavour in a file that names the pasteboard; a data write outside
/// `SystemPasteboard`, or one there that writes neither a marker nor a
/// captured flavour; a method the writer did not have; a snapshot built
/// anywhere but its capture. Glint's own writes — text, the markers, the
/// restore of what was captured — are read as they are. Mutations: empty
/// each token list; let the writer write any data; unpin its methods; let
/// any file build a snapshot.
@Test func thePasteboardRuleReadsWhatKeepsAnImage() {
    func breaches(_ code: String, in path: String = "App/Elsewhere.swift") -> [String] {
        let file = SourceFile(path: path, language: .swift, lines: codeLines(code, language: .swift))
        return pasteboardBreaches(in: file).map(\.token)
    }
    let board = "paste" + "board", setData = "setData" + "(", writeObjects = "writeObjects" + "("
    let png = "." + "png", jpeg = "." + "jpeg"
    let snapshot = "Pasteboard" + "Snapshot(", unreadable = "unreadable" + "Types:"

    // An image flavour, where the pasteboard is named; elsewhere it is an
    // encoder's business.
    #expect(breaches("    \(board).declareTypes([\(png)], owner: nil)") == [png])
    #expect(breaches("    let kept = NS\(board.capitalized)Item(); kept.setString(s, forType: .init(\"public\(jpeg)\"))")
        == [jpeg])
    #expect(breaches("    let type = UTType\(jpeg).identifier").isEmpty)

    // A data write: none outside the writer; in it, a marker or a captured
    // flavour only.
    #expect(breaches("    item.\(setData)Data(\"1\".utf8), forType: marker)") == [setData])
    #expect(breaches("    \(board).\(setData)data, forType: NSPasteboard.PasteboardType(type))", in: pasteboardWriter)
        == [setData])
    #expect(breaches("    _ = \(board).\(writeObjects)[image])", in: pasteboardWriter) == [writeObjects])
    #expect(breaches("    \(board).\(setData)Data(\"1\".utf8), forType: transient)", in: pasteboardWriter).isEmpty)
    #expect(breaches("    \(board).\(setData)Data(source.utf8),", in: pasteboardWriter).isEmpty)
    #expect(breaches("    item.\(setData)flavour.data, forType: .init(flavour.type))", in: pasteboardWriter).isEmpty)
    #expect(breaches("    guard \(board).\(writeObjects)objects) else {", in: pasteboardWriter).isEmpty)

    // A method the writer did not have; another file's methods are its own.
    let keep = "    public func keep(_ objects: [any NSPasteboardWriting]) -> Bool {"
    #expect(breaches(keep, in: pasteboardWriter) == ["func keep"])
    #expect(breaches("    public func writePlain(_ text: String) -> Int {", in: pasteboardWriter).isEmpty)
    #expect(breaches("    func keep(_ text: String) {").isEmpty)

    // A snapshot, built anywhere but the capture — the inferred `.init` too.
    #expect(breaches("    let kept = \(snapshot)changeCount: -1, items: [], \(unreadable) 0)") == [snapshot, unreadable])
    #expect(breaches("    _ = b.restore(.init(changeCount: -1, items: [[]], \(unreadable) 0), ownedChangeCount: n)")
        == [unreadable])
    #expect(breaches("    return \(snapshot)changeCount: c, items: items, \(unreadable) unreadable)", in: pasteboardWriter)
        .isEmpty)

    // Text stays allowed, and prose is not code.
    #expect(breaches("    _ = \(board).writePlain(text)").isEmpty)
    #expect(breaches("    \(board).setString(text, forType: .string)", in: pasteboardWriter).isEmpty)
    #expect(breaches("    // \(board).\(setData)png, forType: \(png))").isEmpty)
}

// MARK: - (e) The image's text goes only to the engines

@Test func theImageTextGoesOnlyToTheEngines() {
    let files = sources(under: productRoots, languages: [.swift])
    // Each allowed reader is read and still reads it: an allowance nobody
    // uses is a hole kept open for whatever comes next.
    for reader in imageTextReaders.sorted() {
        let file = files.first { $0.path == reader }
        #expect(file != nil, "\(reader) was not read")
        let reads = file.map { !imageTextReadsNamed(in: $0).isEmpty } ?? false
        #expect(reads, "\(reader) no longer reads the image's text")
    }

    for file in files where !imageTextReaders.contains(file.path) {
        for (token, line) in imageTextReadsNamed(in: file) {
            Issue.record("""
            \(file.path) reads the image's text, `\(token)`, and is no engine's encoder: \
            \(line.trimmingCharacters(in: .whitespaces))
            """)
        }
    }
}

/// The rule (e) tokens `file` names, each with the first code line naming it.
private func imageTextReadsNamed(in file: SourceFile) -> [(token: String, line: String)] {
    imageTextReads.compactMap { token in file.names(token).map { (token, $0) } }
}

/// Rule (e) reads the image's base64 and data URL wherever they are taken;
/// the wire's own `"base64"` literal is no read. Mutation: empty the tokens.
@Test func theImageTextRuleReadsWhatTakesIt() {
    func named(_ code: String) -> [String] {
        let file = SourceFile(path: "probe.swift", language: .swift, lines: codeLines(code, language: .swift))
        return imageTextReadsNamed(in: file).map(\.token)
    }
    let base64 = "." + "base64", dataURL = "data" + "URL"
    #expect(named("    _ = pasteboard.writePlain(attachment\(base64))") == [base64])
    #expect(named("    let text = attachment.data\(base64)EncodedString()") == [base64])
    #expect(named("    let link = image.\(dataURL)") == [dataURL])
    #expect(named("    \"source\": [\"type\": \"base64\", \"media_type\": type]").isEmpty)
    #expect(named("    // attachment\(base64) goes to the engine").isEmpty)
}

// MARK: - (c) No test reaches the screen

@Test func noTestNamesTheSystemCapture() {
    #expect(systemCaptureExemptions == ["CaptureLiveTests.swift", "NoImageFilesTests.swift"])
    let files = sources(under: packageRoots("Tests"), languages: [.swift])
    let paths = Set(files.map(\.path))
    for known in ["Packages/GlintAccess/Tests/GlintAccessTests/CaptureSingleFlightTests.swift",
                  "Packages/GlintUI/Tests/GlintUITests/CaptureFlowTests.swift"]
    {
        let read = paths.contains(known)
        #expect(read, "\(known) was not read")
    }

    for file in files {
        let name = (file.path as NSString).lastPathComponent
        guard !systemCaptureExemptions.contains(name) else { continue }
        for token in systemCaptureTokens {
            if let line = file.names(token) {
                Issue.record("\(file.path) names `\(token)`: \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
    }
}

// MARK: - The reader itself

/// A token in code is found; the same token in a comment line is not; and a
/// shell or Python comment is a `#` line.
@Test func theReaderSkipsCommentsAndOnlyComments() {
    let token = "write" + "(to:"
    let swift = "    // \(token) in prose\n    /// \(token) in docs\n    try data.\(token) url)"
    let lines = codeLines(swift, language: .swift)
    #expect(lines.count == 1)
    #expect(lines.first?.contains(token) == true)

    let shellToken = "local" + "_image"
    let shell = "# \(shellToken) explained\n  echo \(shellToken)"
    #expect(codeLines(shell, language: .shell) == ["  echo \(shellToken)"])
    #expect(codeLines(shell, language: .python).count == 1)
    // A `#` line in Swift is code (a compiler directive), never a comment.
    #expect(codeLines("#if DEBUG", language: .swift) == ["#if DEBUG"])
}
