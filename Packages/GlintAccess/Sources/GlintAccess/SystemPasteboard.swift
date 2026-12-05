//  SystemPasteboard.swift — NSPasteboard behind the seam.
//
//  The only subtle part is the promise. `declareTypes(_:owner:)` does **not**
//  retain the owner, and the owner is what records the read receipt that drives
//  the restore, so the writer keeps it alive itself until the next write
//  replaces it. The markers are written eagerly so that a clipboard manager can
//  see them without pulling the string and consuming the receipt we are
//  measuring.

import AppKit
import Foundation

/// Records when a reader pulled the promised string. `NSPasteboard` calls back
/// on the main thread while the inserter waits on its own actor, so the state
/// is behind a lock.
final class PasteboardPromise: NSObject, NSPasteboardTypeOwner, ReadReceipts, @unchecked Sendable {
    private let text: String
    private let lock = NSLock()
    private var reads = 0
    private var lastRead: ContinuousClock.Instant?

    init(text: String) {
        self.text = text
        super.init()
    }

    var readCount: Int {
        lock.lock(); defer { lock.unlock() }
        return reads
    }

    var lastReadAt: ContinuousClock.Instant? {
        lock.lock(); defer { lock.unlock() }
        return lastRead
    }

    func pasteboard(_ sender: NSPasteboard, provideDataForType type: NSPasteboard.PasteboardType) {
        lock.lock()
        reads += 1
        lastRead = ContinuousClock.now
        lock.unlock()
        if type == .string {
            sender.setString(text, forType: .string)
        }
    }
}

public final class SystemPasteboard: Pasteboard, @unchecked Sendable {
    private let pasteboard: NSPasteboard
    private let lock = NSLock()
    /// `declareTypes(_:owner:)` does not retain the owner.
    private var liveOwner: PasteboardPromise?

    public init(pasteboard: NSPasteboard = .general) {
        self.pasteboard = pasteboard
    }

    public func changeCount() -> Int { pasteboard.changeCount }

    public func capture() -> PasteboardSnapshot {
        var items: [[PasteboardSnapshot.Flavour]] = []
        var unreadable = 0
        for item in pasteboard.pasteboardItems ?? [] {
            var flavours: [PasteboardSnapshot.Flavour] = []
            for type in item.types {
                if let data = item.data(forType: type) {
                    flavours.append(.init(type: type.rawValue, data: data))
                } else {
                    unreadable += 1
                }
            }
            items.append(flavours)
        }
        return PasteboardSnapshot(changeCount: pasteboard.changeCount,
                                  items: items,
                                  unreadableTypes: unreadable)
    }

    public func writeTransient(_ text: String, source: String, eager: Bool) -> PasteboardWrite {
        let promise = eager ? nil : PasteboardPromise(text: text)
        lock.lock()
        liveOwner = promise
        lock.unlock()

        pasteboard.clearContents()
        let types = [
            NSPasteboard.PasteboardType.string,
            NSPasteboard.PasteboardType(PasteboardMarker.transientType),
            NSPasteboard.PasteboardType(PasteboardMarker.sourceType),
        ]
        let changeCount = pasteboard.declareTypes(types, owner: promise)
        // No owner to ask for the string, so it goes on now. This is the branch
        // `Tools/spike-ax.swift` takes whenever `--restore fixed=Nms` is given,
        // for the same reason: the apps that need a fixed delay are the apps
        // that do not pull promises.
        if eager { pasteboard.setString(text, forType: .string) }
        // The markers are always written eagerly, so a clipboard manager can
        // see them without pulling the string and consuming the receipt.
        pasteboard.setData(Data("1".utf8),
                           forType: NSPasteboard.PasteboardType(PasteboardMarker.transientType))
        pasteboard.setData(Data(source.utf8),
                           forType: NSPasteboard.PasteboardType(PasteboardMarker.sourceType))
        return PasteboardWrite(changeCount: changeCount, receipts: promise)
    }

    public func writePlain(_ text: String) -> Int {
        lock.lock()
        liveOwner = nil
        lock.unlock()
        pasteboard.clearContents()
        let changeCount = pasteboard.declareTypes([.string], owner: nil)
        pasteboard.setString(text, forType: .string)
        return changeCount
    }

    public func writeSourced(_ text: String, source: String) -> Int {
        lock.lock()
        liveOwner = nil
        lock.unlock()
        pasteboard.clearContents()
        let sourceType = NSPasteboard.PasteboardType(PasteboardMarker.sourceType)
        let changeCount = pasteboard.declareTypes([.string, sourceType], owner: nil)
        pasteboard.setString(text, forType: .string)
        pasteboard.setData(Data(source.utf8), forType: sourceType)
        return changeCount
    }

    public func writeConcealed(_ text: String, source: String) -> Int {
        lock.lock()
        liveOwner = nil
        lock.unlock()
        pasteboard.clearContents()
        let transient = NSPasteboard.PasteboardType(PasteboardMarker.transientType)
        let concealed = NSPasteboard.PasteboardType(PasteboardMarker.concealedType)
        let sourceType = NSPasteboard.PasteboardType(PasteboardMarker.sourceType)
        let changeCount = pasteboard.declareTypes([.string, transient, concealed, sourceType], owner: nil)
        pasteboard.setString(text, forType: .string)
        pasteboard.setData(Data("1".utf8), forType: transient)
        pasteboard.setData(Data("1".utf8), forType: concealed)
        pasteboard.setData(Data(source.utf8), forType: sourceType)
        return changeCount
    }

    public func restore(_ snapshot: PasteboardSnapshot, ownedChangeCount: Int) -> PasteboardRestore {
        // Nothing was ever written over the snapshot — an induced copy that the
        // app never serviced, a keystroke that did not post. Rewriting the
        // user's own items over themselves would bump the change count and add
        // a clipboard-manager entry for nothing.
        guard ownedChangeCount != snapshot.changeCount else { return .notNeeded }
        let current = pasteboard.changeCount
        guard current == ownedChangeCount else {
            return .skippedForeignOwner(expected: ownedChangeCount, found: current)
        }
        lock.lock()
        liveOwner = nil
        lock.unlock()

        pasteboard.clearContents()
        guard !snapshot.isEmpty else { return .restored(items: 0) }
        var objects: [NSPasteboardItem] = []
        for flavours in snapshot.items where !flavours.isEmpty {
            let item = NSPasteboardItem()
            // In the captured order: `types` is the preference order a reader
            // sees.
            for flavour in flavours {
                item.setData(flavour.data, forType: NSPasteboard.PasteboardType(flavour.type))
            }
            objects.append(item)
        }
        guard pasteboard.writeObjects(objects) else {
            return .failed("writeObjects returned false")
        }
        return .restored(items: objects.count)
    }

    public func readString() -> String? {
        pasteboard.string(forType: .string)
    }
}
