//  Pasteboard.swift — the clipboard seam, and the snapshot that puts it back.
//
//  PLAN §5 and §11, in force for every line here:
//
//  * the system pasteboard is **never** read except to snapshot it before an
//    insertion, to verify Glint's own write-back, and to collect the text of an
//    explicit menu-Copy / ⌘C read the user themselves invoked;
//  * every write carries `org.nspasteboard.TransientType` and
//    `org.nspasteboard.source` so clipboard managers skip it — except the two
//    the user asked to keep: the Copy action (`writePlain`) and a command
//    copied from onboarding (`writeSourced`);
//  * the snapshot is restored 200 ms after the last read receipt, capped at
//    8 s, and **only while Glint still owns the pasteboard**;
//  * clipboard contents are never sent to an engine.

import Foundation

/// Every flavour of every item, in order.
///
/// A list of lists, not a dictionary: `NSPasteboardItem.types` is the
/// **preference order** a reader sees, so a multi-flavour clipboard (RTF +
/// string, a file promise + a URL) restored in a different order comes back
/// preferring a different flavour than the user copied. A Swift dictionary has
/// no order and is reseeded every process, so it would reorder silently — and
/// an equality check between two dictionaries could not even see it.
public struct PasteboardSnapshot: Sendable, Equatable {
    public struct Flavour: Sendable, Equatable {
        public let type: String
        public let data: Data
        public init(type: String, data: Data) {
            self.type = type
            self.data = data
        }
    }

    public let changeCount: Int
    public let items: [[Flavour]]
    /// Types whose owner promised them lazily and which could not be read. They
    /// cannot be restored, so an insertion refuses rather than destroying them.
    public let unreadableTypes: Int

    public init(changeCount: Int, items: [[Flavour]], unreadableTypes: Int) {
        self.changeCount = changeCount
        self.items = items
        self.unreadableTypes = unreadableTypes
    }

    public var isRestorable: Bool { unreadableTypes == 0 }
    public var isEmpty: Bool { items.allSatisfy(\.isEmpty) }

    /// True when what is on the clipboard is Glint's **own** transient write —
    /// an answer still waiting for its read receipt, which `TextInserter` will
    /// put back itself (PLAN §4.7, up to the 8 s cap).
    ///
    /// Capturing that as "the user's clipboard" and restoring it later is how
    /// the user's real clipboard gets destroyed: the inserter's own restore
    /// then finds a change count it does not own and correctly refuses, so
    /// nothing puts the original back. `ClipboardLock` makes the overlap
    /// impossible; this is the cheap, independent check that the overlap did
    /// not happen anyway.
    ///
    /// **Both markers, on the same item.** Glint's source label alone is not
    /// enough: `writeSourced` puts it on a command the user copied from
    /// onboarding to paste into Terminal, which is the user's clipboard by
    /// any measure. Keyed on the label alone, every explicit copy would refuse
    /// for as long as that command sat on the clipboard — "Glint's own answer
    /// is still on the clipboard" when no answer had ever been written.
    public var isGlintTransient: Bool {
        items.contains { flavours in
            let fromGlint = flavours.contains { flavour in
                flavour.type == PasteboardMarker.sourceType
                    && String(data: flavour.data, encoding: .utf8) == PasteboardMarker.source
            }
            return fromGlint && flavours.contains { $0.type == PasteboardMarker.transientType }
        }
    }

    /// Same items, same flavours, in the same order, with the same bytes.
    public func matches(_ other: PasteboardSnapshot) -> Bool {
        guard items.count == other.items.count else { return false }
        return zip(items, other.items).allSatisfy { mine, theirs in
            mine.map(\.type) == theirs.map(\.type) && mine.map(\.data) == theirs.map(\.data)
        }
    }
}

public enum PasteboardRestore: Sendable, Equatable {
    case restored(items: Int)
    /// Nothing had been written, so there was nothing to put back. Rewriting
    /// the snapshot over an untouched pasteboard would bump the change count —
    /// and a clipboard manager's history — for nothing.
    case notNeeded
    /// Someone else owns the pasteboard now. Overwriting would destroy their
    /// copy, so the snapshot is dropped and the caller is told.
    case skippedForeignOwner(expected: Int, found: Int)
    case failed(String)

    public var succeeded: Bool {
        switch self {
        case .restored, .notNeeded: true
        case .skippedForeignOwner, .failed: false
        }
    }
}

/// How many times, and when, a reader pulled the data Glint promised.
///
/// This is what drives the restore in PLAN §4.7 and what quirk Q10 is about:
/// some Electron apps read the pasteboard lazily, so a fixed-delay restore can
/// race the paste and the app ends up pasting the *previous* clipboard.
public protocol ReadReceipts: AnyObject, Sendable {
    var readCount: Int { get }
    /// When the last read happened, on the same clock the inserter waits on.
    var lastReadAt: ContinuousClock.Instant? { get }
}

public struct PasteboardWrite: Sendable {
    /// The change count Glint now owns. The restore refuses if the pasteboard
    /// has moved past it.
    public let changeCount: Int
    /// `nil` when the implementation cannot count reads, in which case the
    /// caller falls back to the profile's fixed delay.
    public let receipts: (any ReadReceipts)?

    public init(changeCount: Int, receipts: (any ReadReceipts)?) {
        self.changeCount = changeCount
        self.receipts = receipts
    }
}

public protocol Pasteboard: Sendable {
    func changeCount() -> Int
    /// Reads every item and flavour. The one read of the user's clipboard this
    /// module makes, and it happens only immediately before an insertion.
    func capture() -> PasteboardSnapshot
    /// Clears, then writes `text` as plain text with the transient markers.
    ///
    /// The string is normally provided through a **promise**, so every read of
    /// it is counted as a receipt and the restore can wait for the paste to
    /// happen (PLAN §4.7). `eager` writes it with `setString` instead and
    /// reports `receipts: nil`: an app that does not service promises can never
    /// produce a receipt, so promising to one means waiting blind and then
    /// restoring — exactly the race a profile's fixed `restoreDelay` is set to
    /// avoid. `Tools/spike-ax.swift` switches the same way on `--restore
    /// fixed=Nms`.
    ///
    /// The trade is real and is the reason `eager` is opt-in: an eagerly
    /// written string sits on the pasteboard in the clear for the whole delay,
    /// where a promised one is materialised only when something asks
    /// (THREAT-MODEL T3).
    func writeTransient(_ text: String, source: String, eager: Bool) -> PasteboardWrite
    /// The Copy action (ARCHITECTURE §7): the result goes to the clipboard
    /// **normally**, without the transient markers and without a snapshot to
    /// restore, because the user asked for it to stay there.
    func writePlain(_ text: String) -> Int
    /// A command the user copied from onboarding's Install or Connect panel
    /// (PLAN §4.3): plain text that stays, labelled with
    /// `org.nspasteboard.source` so a clipboard manager can say where it came
    /// from, and **without** `org.nspasteboard.TransientType`, because a
    /// manager that honours that marker would drop the one thing the user is
    /// about to paste into Terminal. No snapshot, nothing to restore: it is the
    /// user's explicit action, like Copy.
    func writeSourced(_ text: String, source: String) -> Int
    /// A credential the user copies to paste once: the one-time code of an
    /// in-app sign-in (THREAT-MODEL A3 — whoever enters it first decides
    /// which account Glint's engine is signed in to). Plain text with
    /// `org.nspasteboard.TransientType`, so a clipboard manager keeps no
    /// history of it, `org.nspasteboard.ConcealedType`, so one that shows the
    /// clipboard does not show it, and Glint's `org.nspasteboard.source`. No
    /// snapshot and nothing restored: the user's explicit Copy, pasted into
    /// the browser at once.
    func writeConcealed(_ text: String, source: String) -> Int
    /// Restores a snapshot, under two rules that every implementation owes its
    /// caller:
    ///
    /// * `ownedChangeCount == snapshot.changeCount` means nothing was ever
    ///   written over the snapshot, so there is nothing to put back →
    ///   `.notNeeded`, and the pasteboard is not touched;
    /// * otherwise the snapshot goes back **only** while `ownedChangeCount` is
    ///   still the live change count → `.skippedForeignOwner` if it is not.
    ///
    /// `ownedChangeCount` is therefore the count observed *after* our own
    /// write, never one read at the moment of the call: passing
    /// `pasteboard.changeCount()` here compares a value with itself and makes
    /// both rules unreachable.
    func restore(_ snapshot: PasteboardSnapshot, ownedChangeCount: Int) -> PasteboardRestore
    /// The plain-text flavour. Called **only** to verify Glint's own write-back
    /// and to collect the result of an explicit, user-invoked copy.
    func readString() -> String?
}

public extension Pasteboard {
    /// The promised write, which is the default everywhere but the fixed-delay
    /// profiles.
    func writeTransient(_ text: String, source: String) -> PasteboardWrite {
        writeTransient(text, source: source, eager: false)
    }
}

public enum PasteboardMarker {
    public static let transientType = "org.nspasteboard.TransientType"
    /// nspasteboard.org's marker for a secret: a clipboard manager that
    /// honours it neither records nor shows the item.
    public static let concealedType = "org.nspasteboard.ConcealedType"
    public static let sourceType = "org.nspasteboard.source"
    public static let source = "com.iskareth.glint"
}

/// Exclusive ownership of the one system pasteboard, shared by the two actors
/// that run a snapshot → write → restore cycle over it: `SelectionReader`'s
/// explicit menu-Copy / ⌘C strategies and `TextInserter`'s paste.
///
/// They run on **different** serial executors, so without this nothing orders
/// one's capture against the other's write, and the two cycles can interleave
/// over a single OS resource — the reader snapshotting the answer the inserter
/// is still waiting on a receipt for, and then "restoring" that over the user's
/// real clipboard.
///
/// **Try-lock, never a wait.** The inserter may hold the clipboard for the full
/// 8 s receipt cap (PLAN §4.7); a read that queued behind it would answer long
/// after the user stopped waiting, so the loser refuses instead. A refusal is
/// visible and costs a strategy; a stall is neither.
///
/// A plain lock rather than an actor so that `defer { release() }` can be
/// written at the top of a cycle with `await`s in it, which is the only shape
/// that releases on every path.
public final class ClipboardLock: @unchecked Sendable {
    private let lock = NSLock()
    private var held = false

    public init() {}

    /// True when this caller now owns the pasteboard and must `release()`.
    /// False means another cycle is in flight: do not touch the clipboard.
    public func acquire() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        guard !held else { return false }
        held = true
        return true
    }

    public func release() {
        lock.lock()
        held = false
        lock.unlock()
    }
}
