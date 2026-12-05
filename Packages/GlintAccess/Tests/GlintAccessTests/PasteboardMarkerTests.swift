//  PasteboardMarkerTests.swift — which writes are Glint's transient ones.
//
//  `isGlintTransient` decides whether an explicit copy may snapshot the
//  clipboard (SelectionReader). Two of Glint's writes carry its source label
//  and only one of them is transient, so the label alone cannot be the test.

import AppKit
import Foundation
import Testing
@testable import GlintAccess

private func flavour(_ type: String, _ value: String) -> PasteboardSnapshot.Flavour {
    .init(type: type, data: Data(value.utf8))
}

private let plainText = "public.utf8-plain-text"

@Test func anAnswerAwaitingItsReceiptIsGlintsTransientWrite() {
    let snapshot = PasteboardSnapshot(changeCount: 2, items: [[
        flavour(plainText, "an answer"),
        flavour(PasteboardMarker.transientType, "1"),
        flavour(PasteboardMarker.sourceType, PasteboardMarker.source),
    ]], unreadableTypes: 0)
    #expect(snapshot.isGlintTransient)
}

/// The onboarding command: Glint's label, no transient marker. It stays on the
/// clipboard for the user to paste, so it is theirs.
@Test func aCommandCopiedFromOnboardingIsNotATransientWrite() {
    let snapshot = PasteboardSnapshot(changeCount: 2, items: [[
        flavour(plainText, "claude auth login"),
        flavour(PasteboardMarker.sourceType, PasteboardMarker.source),
    ]], unreadableTypes: 0)
    #expect(!snapshot.isGlintTransient)
}

/// Another app's transient write — a password manager's, say — is not Glint's.
@Test func anotherAppsTransientWriteIsNotGlints() {
    let snapshot = PasteboardSnapshot(changeCount: 2, items: [[
        flavour(plainText, "hunter2"),
        flavour(PasteboardMarker.transientType, "1"),
        flavour(PasteboardMarker.sourceType, "com.example.passwords"),
    ]], unreadableTypes: 0)
    #expect(!snapshot.isGlintTransient)
}

/// The two markers have to be on the **same** item: one item labelled by Glint
/// and a different one marked transient by someone else is not an answer of
/// Glint's waiting for its receipt.
@Test func theMarkersCountOnlyTogetherOnOneItem() {
    let snapshot = PasteboardSnapshot(changeCount: 2, items: [
        [flavour(plainText, "claude auth login"),
         flavour(PasteboardMarker.sourceType, PasteboardMarker.source)],
        [flavour(plainText, "something else"),
         flavour(PasteboardMarker.transientType, "1")],
    ], unreadableTypes: 0)
    #expect(!snapshot.isGlintTransient)
}

/// The real `NSPasteboard` path, on a private named pasteboard so the user's
/// clipboard is never touched: the command lands as plain text with Glint's
/// label and without the transient marker, and reads back as the user's.
@Test func theSystemPasteboardWritesTheCommandLabelledAndNotTransient() throws {
    let board = NSPasteboard(name: NSPasteboard.Name("com.iskareth.glint.tests.\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    let pasteboard = SystemPasteboard(pasteboard: board)

    let count = pasteboard.writeSourced("brew install --cask claude-code", source: PasteboardMarker.source)

    #expect(count == board.changeCount)
    #expect(board.string(forType: .string) == "brew install --cask claude-code")
    let types = try #require(board.types).map(\.rawValue)
    #expect(types.contains(PasteboardMarker.sourceType))
    #expect(!types.contains(PasteboardMarker.transientType))
    #expect(board.data(forType: NSPasteboard.PasteboardType(PasteboardMarker.sourceType))
        == Data(PasteboardMarker.source.utf8))
    #expect(!pasteboard.capture().isGlintTransient)
}

/// The sign-in code (THREAT-MODEL A3), on a private named pasteboard so the
/// user's clipboard is never touched: the code as plain text, **transient**
/// and **concealed** — the two markers `EngineSetup.codeClipboardMarkerTypes`
/// [UI] names as the write's contract, spelled out here because this package
/// cannot import that one — and labelled as Glint's.
@Test func theSystemPasteboardWritesTheSignInCodeTransientAndConcealed() throws {
    let board = NSPasteboard(name: NSPasteboard.Name("com.iskareth.glint.tests.\(UUID().uuidString)"))
    defer { board.releaseGlobally() }
    let pasteboard = SystemPasteboard(pasteboard: board)

    let count = pasteboard.writeConcealed("FAKE-1234", source: PasteboardMarker.source)

    #expect(count == board.changeCount)
    #expect(board.string(forType: .string) == "FAKE-1234")
    // The markers' data, not only their names: a type declared and never
    // given data is listed by `types` yet reads back as nothing, and a
    // clipboard manager that checks for the marker's data would miss it.
    for marker in ["org.nspasteboard.TransientType", "org.nspasteboard.ConcealedType"] {
        #expect(board.data(forType: NSPasteboard.PasteboardType(marker)) != nil, "\(marker) carries no data")
    }
    #expect(board.data(forType: NSPasteboard.PasteboardType(PasteboardMarker.sourceType))
        == Data(PasteboardMarker.source.utf8))
}
