//  Fakes.swift — the whole system, faked.
//
//  Every OS boundary in GlintAccess is a protocol precisely so that the logic
//  above it runs headless (CLAUDE.md). **No test in this target touches the
//  real accessibility API, the real pasteboard, the real event system or the
//  real clock.** The fakes here are the only implementations the tests see.

import CoreGraphics
import Foundation
@testable import GlintAccess

// MARK: - Accessibility

/// One node of a fake accessibility tree. A plain Swift class, so it can be
/// carried in an `AXHandle` and recovered with an ordinary conditional cast.
final class FakeElement: @unchecked Sendable {
    var values: [String: AXValueBox] = [:]
    var parameterized: [String: AXValueBox] = [:]
    var settable: Set<String> = []
    var children: [FakeElement] = []
    var faults: [String: AXFault] = [:]
    var pressCount = 0
    /// Answers `AXBoundsForRange` **per range**, which the flat `parameterized`
    /// store cannot: the trailing-glyph probe asks one attribute about three
    /// different ranges and has to get three different answers, which is the
    /// whole point of it. Returning `nil` is the app refusing that sub-range.
    var boundsForRange: ((NSRange) -> CGRect?)?
    /// Answers `AXStringForRange` per range, as `boundsForRange` does for
    /// bounds. `nil` is the app refusing that range. `document(_:)` installs
    /// the common case.
    var stringForRange: ((NSRange) -> String?)?
    /// Every range `AXStringForRange` was asked about, in order.
    private(set) var stringRangesAsked: [NSRange] = []
    /// Set by a test's paste hook to simulate the app acting on the keystroke.
    var onSet: ((String, AXValueBox) -> Void)?
    /// Lets a test simulate what an Edit ▸ Copy / Edit ▸ Paste press does.
    var onPress: (() -> Void)?

    init(role: String = "AXTextArea") {
        values[AXAttribute.role] = .string(role)
    }

    var handle: AXHandle { AXHandle(token: self) }

    func string(_ name: String) -> String? { values[name]?.stringValue }

    /// Makes this element a text view holding `text`: `AXNumberOfCharacters`
    /// in UTF-16 units, as AX counts, and `AXStringForRange` answering any
    /// range inside it the way `NSString` does — a range that splits a
    /// surrogate pair gets the half it covers — and refusing one outside it.
    /// `AXValue` is set too, so a test can prove it is never asked for.
    func document(_ text: String) {
        let whole = text as NSString
        values[AXAttribute.numberOfCharacters] = .int(whole.length)
        values[AXAttribute.value] = .string(text)
        stringForRange = { range in
            guard range.location >= 0, range.length >= 0, range.location + range.length <= whole.length else {
                return nil
            }
            return whole.substring(with: range)
        }
    }

    func recordStringRange(_ range: NSRange) { stringRangesAsked.append(range) }
}

/// `kAXStringForRangeParameterizedAttribute`, which Glint no longer names
/// (M10a, D1): the fake still answers it, so a test can prove it is never
/// asked for.
let axStringForRange = "AXStringForRange"

final class FakeAXClient: AXClient, @unchecked Sendable {
    private let lock = NSLock()

    var trusted = true
    var apps: [pid_t: FakeElement] = [:]
    /// The system-wide element `FrontmostResolver` asks first. Left empty, both
    /// accessibility routes fail and the resolver falls through to the
    /// workspace — which is what happened on macOS 15.7.7 (APP-COMPAT §8).
    var systemWideElement: FakeElement?
    /// **Real** blocking cost of every attribute read. The only thing that can
    /// drive the 80 ms race, whose whole purpose is to outrun a synchronous
    /// call that cannot be interrupted — a virtual clock cannot express that.
    var readDelay: TimeInterval = 0
    /// **Virtual** cost of every attribute read, charged to `clock`. This is
    /// what drives the reader's *cooperative* deadline deterministically, with
    /// no wall-clock sleeping anywhere.
    var perCallCost: Duration = .zero
    var clock: FakeClock?
    /// Makes a call whose `perCallCost` is longer than its element's messaging
    /// timeout end at that timeout with `kAXErrorCannotComplete`, as AX does
    /// for an app that has not answered in time. Off by default, so every
    /// test written before it charges the full cost as it always did.
    var honoursMessagingTimeouts = false
    /// Called with the attribute name before each read, so a test can change
    /// the world underneath a pipeline at a chosen step.
    var onAttributeRead: (@Sendable (String) -> Void)?

    private var reads: [String] = []
    private var writes: [(String, String)] = []

    var attributeReads: [String] { lock.lock(); defer { lock.unlock() }; return reads }
    var attributeWrites: [(String, String)] { lock.lock(); defer { lock.unlock() }; return writes }

    func isTrusted() -> Bool { trusted }

    func application(pid: pid_t) -> AXHandle {
        lock.lock()
        let element = apps[pid] ?? FakeElement(role: "AXApplication")
        apps[pid] = element
        lock.unlock()
        return element.handle
    }

    func systemWide() -> AXHandle {
        (systemWideElement ?? FakeElement(role: "AXSystemWide")).handle
    }

    func pid(of handle: AXHandle) -> pid_t? {
        guard let element = Self.element(handle) else { return nil }
        lock.lock(); defer { lock.unlock() }
        return apps.first(where: { $0.value === element })?.key
    }

    func attribute(_ name: String, of handle: AXHandle) throws -> AXValueBox? {
        let timedOut = charge(name, on: handle)
        guard let element = Self.element(handle) else { throw AXFault.invalidElement }
        lock.lock()
        reads.append(name)
        lock.unlock()
        if timedOut { throw AXFault.cannotComplete }
        if let fault = element.faults[name] { throw fault }
        if name == AXAttribute.children {
            return .elements(element.children.map(\.handle))
        }
        guard let value = element.values[name] else { throw AXFault.unsupported }
        return value
    }

    func setAttribute(_ name: String, of handle: AXHandle, to value: AXValueBox) throws {
        guard let element = Self.element(handle) else { throw AXFault.invalidElement }
        if let fault = element.faults["set:" + name] { throw fault }
        lock.lock()
        writes.append((name, value.stringValue ?? String(describing: value)))
        lock.unlock()
        element.values[name] = value
        element.onSet?(name, value)
    }

    func isSettable(_ name: String, of handle: AXHandle) -> Bool {
        Self.element(handle)?.settable.contains(name) ?? false
    }

    func parameterized(_ name: String, of handle: AXHandle,
                       with parameter: AXValueBox) throws -> AXValueBox?
    {
        let timedOut = charge(name, on: handle)
        guard let element = Self.element(handle) else { throw AXFault.invalidElement }
        lock.lock()
        reads.append(name)
        lock.unlock()
        if timedOut {
            if name == axStringForRange, case let .range(range) = parameter {
                element.recordStringRange(range)
            }
            throw AXFault.cannotComplete
        }
        if name == AXAttribute.boundsForRange, let answer = element.boundsForRange {
            guard case let .range(range) = parameter, let rect = answer(range) else {
                throw AXFault.unsupported
            }
            return .rect(rect)
        }
        if name == axStringForRange, let answer = element.stringForRange {
            guard case let .range(range) = parameter else { throw AXFault.unsupported }
            element.recordStringRange(range)
            guard let text = answer(range) else { throw AXFault.unsupported }
            return .string(text)
        }
        guard let value = element.parameterized[name] else { throw AXFault.unsupported }
        return value
    }

    func press(_ handle: AXHandle) throws {
        guard let element = Self.element(handle) else { throw AXFault.invalidElement }
        element.pressCount += 1
        element.onPress?()
    }

    /// Recorded rather than discarded.
    ///
    /// PLAN §4.6 step 3 asks for ~0.3 s **per element** and CLAUDE.md forbids
    /// the system-wide variant, because setting a timeout on the system-wide
    /// element changes the default for every element in the process for the
    /// rest of the session. Discarding the call made both unfalsifiable: a
    /// refactor that dropped the per-element timeout, or added a system-wide
    /// one to bound the frontmost lookup, left the whole suite green while
    /// every read fell back to the AX default of six seconds.
    private(set) var messagingTimeouts: [(seconds: Double, handle: AXHandle)] = []

    func setMessagingTimeout(_ seconds: Double, on handle: AXHandle) {
        messagingTimeouts.append((seconds, handle))
    }

    /// Whether this element was given a timeout.
    ///
    /// Compared by the identity of the underlying `FakeElement`, not by the
    /// handle: `FakeElement.handle` boxes a fresh `AXHandle` on every access,
    /// so two handles for the same element are never equal to each other.
    func hasTimeout(_ handle: AXHandle) -> Bool {
        guard let element = FakeAXClient.element(handle) else { return false }
        return messagingTimeouts.contains { FakeAXClient.element($0.handle) === element }
    }

    /// What one accessibility call costs: real time, virtual time, or both.
    /// True when the call ran out its element's messaging timeout first
    /// (`honoursMessagingTimeouts`): the virtual clock is charged the timeout,
    /// not the cost, and the caller answers `cannotComplete`.
    private func charge(_ name: String, on handle: AXHandle) -> Bool {
        onAttributeRead?(name)
        if readDelay > 0 { Thread.sleep(forTimeInterval: readDelay) }
        guard perCallCost != .zero else { return false }
        if honoursMessagingTimeouts, let seconds = currentTimeout(of: handle), perCallCost > .seconds(seconds) {
            clock?.advance(by: .seconds(seconds), asSleep: false)
            return true
        }
        clock?.advance(by: perCallCost, asSleep: false)
        return false
    }

    /// The timeout last set on this element, by identity (`hasTimeout`).
    private func currentTimeout(of handle: AXHandle) -> Double? {
        guard let element = FakeAXClient.element(handle) else { return nil }
        return messagingTimeouts.last { FakeAXClient.element($0.handle) === element }?.seconds
    }

    static func element(_ handle: AXHandle) -> FakeElement? { handle.token as? FakeElement }
}

// MARK: - Time

/// Virtual time. `sleep` returns immediately and advances `now`, so a test can
/// exercise an 8 s restore cap without waiting 8 s.
final class FakeClock: Clock, @unchecked Sendable {
    private let lock = NSLock()
    private let base = ContinuousClock.now
    private var elapsed: Duration = .zero
    private var recorded: [Duration] = []

    var sleeps: [Duration] { lock.lock(); defer { lock.unlock() }; return recorded }

    func now() -> ContinuousClock.Instant {
        lock.lock(); defer { lock.unlock() }
        return base.advanced(by: elapsed)
    }

    /// Runs after each sleep is accounted for, with the number of sleeps so
    /// far. It is how a test puts an event *inside* a wait: the receipt-based
    /// restore polls, and the cases worth pinning — a receipt arriving late, a
    /// second one arriving during the settle — happen between two polls.
    var onSleep: ((Int) -> Void)?

    func sleep(for duration: Duration) async throws {
        // `NSLock.lock()` is unavailable from an async context, so the
        // bookkeeping happens in a synchronous helper.
        advance(by: duration)
        let count = lock.withLock { recorded.count }
        onSleep?(count)
        await Task.yield()
    }

    private func advance(by duration: Duration) {
        lock.withLock {
            recorded.append(duration)
            elapsed += duration
        }
    }

    /// Virtual time spent on something other than a sleep — an accessibility
    /// call, say. Not recorded as a sleep, so the restore-timing assertions
    /// keep meaning what they say.
    func advance(by duration: Duration, asSleep: Bool) {
        lock.withLock {
            if asSleep { recorded.append(duration) }
            elapsed += duration
        }
    }
}

// MARK: - Pasteboard

final class FakeReceipts: ReadReceipts, @unchecked Sendable {
    private let lock = NSLock()
    private var reads = 0
    private var last: ContinuousClock.Instant?

    var readCount: Int { lock.lock(); defer { lock.unlock() }; return reads }
    var lastReadAt: ContinuousClock.Instant? { lock.lock(); defer { lock.unlock() }; return last }

    func recordRead(at instant: ContinuousClock.Instant) {
        lock.lock()
        reads += 1
        last = instant
        lock.unlock()
    }
}

final class FakePasteboard: Pasteboard, @unchecked Sendable {
    private let lock = NSLock()

    var items: [[PasteboardSnapshot.Flavour]] = []
    var unreadableTypes = 0
    var count = 1
    /// When true, `writeTransient` immediately records a read receipt — the
    /// app pasted at once.
    var readsImmediately = true
    var clock: (any Clock)?

    /// Runs immediately after `readString` has taken its reading, so a test can
    /// simulate a third party writing the pasteboard between the read and the
    /// restore.
    var onReadString: (() -> Void)?
    /// Runs immediately after `changeCount` has taken its reading, with the
    /// number of readings so far. A copy that lands *between* two polls — the
    /// whole hazard the poll exists for — is driven from here.
    var onChangeCount: ((Int) -> Void)?
    /// Runs immediately after `writeTransient` has cleared the user's clipboard
    /// and put Glint's answer there.
    ///
    /// The window it opens is the one with the most to lose: from here until
    /// the restore, the user's clipboard exists only in a snapshot held on the
    /// inserter's actor. A test that models the user switching app at exactly
    /// that moment drives it from here.
    var onWriteTransient: (() -> Void)?
    private(set) var changeCountReads = 0

    private(set) var writtenTransient: [String] = []
    /// The subset of `writtenTransient` written with `eager: true` — the string
    /// put on the board at once rather than promised.
    private(set) var writtenEagerly: [String] = []
    private(set) var writtenPlain: [String] = []
    private(set) var writtenSourced: [String] = []
    private(set) var restoreResults: [PasteboardRestore] = []
    private(set) var receipts: FakeReceipts?
    /// Proves a passive read never reads the clipboard — and that an induced
    /// copy that never landed is not read either.
    private(set) var readStringCalls = 0

    init(string: String? = nil) {
        if let string {
            items = [[.init(type: "public.utf8-plain-text", data: Data(string.utf8))]]
        }
    }

    /// A clipboard with more than one item and more than one flavour each, in a
    /// known order.
    ///
    /// The default fake holds a single plain-text flavour, which makes
    /// `PasteboardSnapshot`'s reason for existing unfalsifiable: it is
    /// documented to exist because a clipboard "restored in a different order
    /// comes back preferring a different flavour than the user copied"
    /// (Pasteboard.swift), and there is no order to get wrong in a list of one.
    /// A real clipboard after a copy from a word processor is this shape.
    static func richClipboard() -> FakePasteboard {
        let board = FakePasteboard()
        board.items = [
            [
                .init(type: "public.rtf", data: Data("{\\rtf1 styled}".utf8)),
                .init(type: "public.utf8-plain-text", data: Data("styled".utf8)),
                .init(type: "public.html", data: Data("<b>styled</b>".utf8)),
            ],
            [
                .init(type: "public.file-url", data: Data("file:///tmp/a.txt".utf8)),
                .init(type: "public.utf8-plain-text", data: Data("/tmp/a.txt".utf8)),
            ],
        ]
        return board
    }

    func changeCount() -> Int {
        lock.lock()
        let current = count
        changeCountReads += 1
        let reads = changeCountReads
        lock.unlock()
        // Outside the lock, and **after** the value this call reports has been
        // taken: the hook models something happening between two polls.
        onChangeCount?(reads)
        return current
    }

    /// Someone else wrote the pasteboard.
    func bumpChangeCount() { lock.lock(); count += 1; lock.unlock() }

    func capture() -> PasteboardSnapshot {
        lock.lock(); defer { lock.unlock() }
        return PasteboardSnapshot(changeCount: count, items: items, unreadableTypes: unreadableTypes)
    }

    func writeTransient(_ text: String, source: String, eager: Bool) -> PasteboardWrite {
        lock.lock()
        writtenTransient.append(text)
        if eager { writtenEagerly.append(text) }
        items = [[
            .init(type: "public.utf8-plain-text", data: Data(text.utf8)),
            .init(type: PasteboardMarker.transientType, data: Data("1".utf8)),
            .init(type: PasteboardMarker.sourceType, data: Data(source.utf8)),
        ]]
        count += 1
        // An eager write has no owner to ask for the string, so it can never
        // produce a receipt — modelled exactly as `SystemPasteboard` does it.
        let receipt = eager ? nil : FakeReceipts()
        receipts = receipt
        lock.unlock()
        if let receipt, readsImmediately, let clock { receipt.recordRead(at: clock.now()) }
        // Outside the lock, and after the write, so the hook sees the board the
        // source app would.
        onWriteTransient?()
        return PasteboardWrite(changeCount: count, receipts: receipt)
    }

    func writePlain(_ text: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        writtenPlain.append(text)
        items = [[.init(type: "public.utf8-plain-text", data: Data(text.utf8))]]
        count += 1
        return count
    }

    func writeSourced(_ text: String, source: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        writtenSourced.append(text)
        items = [[
            .init(type: "public.utf8-plain-text", data: Data(text.utf8)),
            .init(type: PasteboardMarker.sourceType, data: Data(source.utf8)),
        ]]
        count += 1
        return count
    }

    private(set) var writtenConcealed: [String] = []

    func writeConcealed(_ text: String, source: String) -> Int {
        lock.lock(); defer { lock.unlock() }
        writtenConcealed.append(text)
        items = [[
            .init(type: "public.utf8-plain-text", data: Data(text.utf8)),
            .init(type: PasteboardMarker.transientType, data: Data("1".utf8)),
            .init(type: PasteboardMarker.concealedType, data: Data("1".utf8)),
            .init(type: PasteboardMarker.sourceType, data: Data(source.utf8)),
        ]]
        count += 1
        return count
    }

    func restore(_ snapshot: PasteboardSnapshot, ownedChangeCount: Int) -> PasteboardRestore {
        lock.lock()
        // The same two rules `SystemPasteboard` implements, so a test can tell
        // "nothing was written" from "someone else owns it now" — neither was
        // reachable while callers handed `restore` a change count they had just
        // read from the pasteboard itself.
        guard ownedChangeCount != snapshot.changeCount else {
            restoreResults.append(.notNeeded)
            lock.unlock()
            return .notNeeded
        }
        let current = count
        guard current == ownedChangeCount else {
            let result = PasteboardRestore.skippedForeignOwner(expected: ownedChangeCount, found: current)
            restoreResults.append(result)
            lock.unlock()
            return result
        }
        items = snapshot.items
        count += 1
        let result = PasteboardRestore.restored(items: snapshot.items.count)
        restoreResults.append(result)
        lock.unlock()
        return result
    }

    func readString() -> String? {
        lock.lock()
        readStringCalls += 1
        let flavour = items.first?.first(where: { $0.type == "public.utf8-plain-text" })
        lock.unlock()
        // Outside the lock: the hook is allowed to touch the pasteboard.
        onReadString?()
        return flavour.flatMap { String(data: $0.data, encoding: .utf8) }
    }

    /// What a later `capture()` would see, for the round-trip assertion.
    var currentSnapshot: PasteboardSnapshot { capture() }
}

// MARK: - Events, workspace, screens, pointer, secure input

final class FakeEventPoster: EventPoster, @unchecked Sendable {
    private let lock = NSLock()
    private var posted: [(Keystroke, pid_t)] = []

    var succeeds = true
    /// Lets a test simulate the app acting on the keystroke.
    var onPost: (@Sendable (Keystroke, pid_t) -> Void)?

    var posts: [(Keystroke, pid_t)] { lock.lock(); defer { lock.unlock() }; return posted }

    func post(_ keystroke: Keystroke, toPID pid: pid_t) -> Bool {
        lock.lock()
        posted.append((keystroke, pid))
        lock.unlock()
        guard succeeds else { return false }
        onPost?(keystroke, pid)
        return true
    }
}

final class FakeWorkspace: Workspace, @unchecked Sendable {
    private let lock = NSLock()
    private var front: RunningApp?
    var apps: [pid_t: RunningApp] = [:]
    var own: pid_t = 999

    init(frontmost: RunningApp? = nil) { front = frontmost }

    var frontmost: RunningApp? {
        get { lock.lock(); defer { lock.unlock() }; return front }
        set { lock.lock(); front = newValue; lock.unlock() }
    }

    func frontmostApplication() -> RunningApp? { frontmost }
    func application(pid: pid_t) -> RunningApp? {
        apps[pid] ?? (frontmost?.pid == pid ? frontmost : nil)
    }

    func runningApplications() -> [RunningApp] { Array(apps.values) }
    func ownPID() -> pid_t { own }
}

struct FakeScreens: ScreenGeometry {
    var maxY: CGFloat = 1080
    /// `@MainActor` because the protocol says so — `NSScreen.screens` is AppKit
    /// state and the reader runs on a background serial executor. A fake that
    /// could drop the annotation would let that constraint go untested.
    @MainActor func primaryFrameMaxY() -> CGFloat { maxY }
}

final class FakeSecureInput: SecureInputProbe, @unchecked Sendable {
    var enabled = false
    func isSecureEventInputEnabled() -> Bool { enabled }
}

struct FakePointer: PointerLocation {
    var point: CGPoint = .zero
    func current() -> CGPoint { point }
}
