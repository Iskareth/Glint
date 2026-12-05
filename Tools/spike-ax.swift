// ===========================================================================
//  Tools/spike-ax.swift — Glint M0 accessibility spike
// ===========================================================================
//
//  WHAT THIS IS
//  A standalone command-line tool that answers the Accessibility questions of
//  milestone M0 (docs/PLAN.md §7, M0) for one application at a time: what can
//  be read out of a selection, where the selection is on screen, whether the
//  element is editable, and whether text can be written back. It is NOT part
//  of the app target; it exists so that docs/APP-COMPAT.md can be filled with
//  measurements instead of assumptions.
//
//  The design it probes: docs/PLAN.md §4.6 (selection pipeline), §4.7
//  (insertion pipeline), §2.3 (platform behaviour). The quirks it is meant to
//  confirm or falsify are Q1–Q10 in docs/APP-COMPAT.md §6.
//
//  COMPILE (exact command, run from the repository root):
//
//      mkdir -p Tools/build && swiftc -O -o Tools/build/spike-ax Tools/spike-ax.swift
//
//  It builds with the Command Line Tools toolchain (Swift 6.1, no Xcode, no
//  Package.swift, no third-party dependencies) and uses system frameworks only.
//  `swiftc -swift-version 6 …` also compiles clean. The file is equally valid
//  as a script, so the invocation documented in CLAUDE.md works too:
//
//      swift Tools/spike-ax.swift <command> [flags]      # ~1 s slower to start
//      Tools/build/spike-ax <command> [flags]            # compiled
//
//  PERMISSION
//  macOS grants Accessibility to the *host application* of this process (the
//  terminal app), not to this binary. Run `doctor` first. This tool never calls
//  AXIsProcessTrustedWithOptions with the prompt option: it never raises a
//  system dialog, it only tells you what to click.
//
//  SAFETY RULES BUILT INTO THIS FILE (they are requirements, not politeness)
//   1. Per-element messaging timeout only (default 0.3 s), set on the
//      application element and on the focused element. AXUIElementSetMessaging-
//      Timeout is NEVER called on AXUIElementCreateSystemWide(), because that
//      changes the default for every accessibility client in the session.
//   2. Secure input (IsSecureEventInputEnabled) or a secure text field
//      (role/subrole AXSecureTextField) ⇒ the selection is never read at all,
//      and `replace` / `paste` refuse to run.
//   3. Apps on the exclusion list (1Password, Keychain Access, Terminal, iTerm,
//      the security agent, plus anything passed with --exclude) ⇒ text is never
//      read and never printed. Structure (role, lengths, bounds) still is.
//   4. `paste` snapshots the whole pasteboard, marks its own write as transient,
//      and restores the snapshot on every exit path, including Ctrl-C, and only
//      while it still owns the pasteboard. If any type on the pasteboard cannot
//      be snapshotted (its owner promises it lazily), `paste` refuses rather
//      than destroying it. Ctrl-C during the countdown cancels; a second Ctrl-C
//      always kills the process.
//   5. Never a passive ⌘C or menu-Copy. Those strategies exist in the app
//      (PLAN §4.6 step 3) but only on explicit invocation, so they are
//      deliberately not implemented here; their cells in APP-COMPAT are filled
//      by hand. The only synthetic event this tool ever posts is the ⌘V of the
//      `paste` subcommand, posted to the frontmost process.
//   6. Never auto-retry a paste (PLAN §11). If a paste fails, this tool stops
//      and says so; a second attempt after the clipboard restore would paste
//      the previous clipboard contents.
//   7. Nothing is written to disk except an explicit `snapshot --out`, which
//      redacts text unless --with-text is passed, and refuses entirely when the
//      guards of rules 2 and 3 apply — a stored LENGTH is still a measurement
//      of the text.
//   8. The guards refuse when the resolved target is the terminal running this
//      spike, for reads and for writes alike: a terminal window holds command
//      lines and this tool's own output, and the exclusion list only names
//      Terminal.app and iTerm2. When the host terminal cannot be identified at
//      all — the process was reparented, so the walk up the process tree reaches
//      pid 1 (tmux, screen, setsid, nohup, a backgrounded subshell) — that guard
//      cannot be evaluated. It then fails loudly instead of silently: the
//      write paths refuse unless --app/--pid named the target (`paste` takes no
//      target, so it always refuses), and every read path prints a warning
//      saying the rule could not be enforced.
//
//  SUBCOMMANDS (primary names, then the aliases docs/APP-COMPAT.md §7 uses)
//      doctor                      permission, secure input, host app, versions
//      probe        (front, read, bounds, editable)
//                                  one-shot report on the current selection
//      watch                       poll and print a line on every change
//      enhance / unenhance         AXEnhancedUserInterface on/off (Chromium)
//      manual [--off]              AXManualAccessibility (Electron)
//      prepare --mode none|manual|enhanced
//      replace      (axset)        set kAXSelectedTextAttribute + read back
//      paste [--insert [--below]]  pasteboard + synthetic ⌘V + restore
//      insert                      = paste --insert
//      snapshot --out <file>       focused element + ancestors as JSON
//      row [--surface R|E] [--prepared none|manual|enhanced]
//                                  a markdown row for docs/APP-COMPAT.md §3,
//                                  first cell = the app's own name, edited to
//                                  the matrix label by hand (§7 step 12)
//
//  WHERE A COMMAND ACTS
//      Every command acts on the frontmost application unless --app/--pid names
//      another one, EXCEPT the two that write into an app: `paste`/`insert`
//      always act on whatever is frontmost when the countdown ends (the ⌘V is
//      posted to that process), and `replace` refuses when its target is not
//      frontmost — an AX set into a background app overwrites a selection the
//      operator cannot see.
//
//  EXIT CODES
//      0 ok · 1 usage error · 2 Accessibility not granted · 3 refused (secure
//      input, secure field, excluded app, the host terminal is the target or
//      could not be identified, a pasteboard that cannot be restored, a
//      pasteboard that changed after the snapshot, a write whose target is not
//      frontmost, or the front app changed under a paste) · 4 the accessibility
//      read or write failed, a preparation attribute did not take, or the
//      pasteboard could not be put back exactly as it was · 130 interrupted
//      before anything was written
//
//  Do not run this against real, confidential or personal content: it prints
//  selection prefixes to the terminal (APP-COMPAT §4).
// ===========================================================================

import AppKit
import ApplicationServices
import Carbon.HIToolbox
import Foundation

// MARK: - Interrupt flag
// Set from a POSIX signal handler; polled by every wait loop so that `paste`
// restores the pasteboard before exiting. Declared first so that it is
// initialised before any other top-level statement runs.
nonisolated(unsafe) var spikeInterrupted: sig_atomic_t = 0

/// NSPasteboard does NOT retain the owner passed to declareTypes(_:owner:).
/// Under -O (the documented build) ARC may release the promise object right
/// after its last use, while the pasteboard still lists it as the owner of the
/// promised string — a lazy reader (exactly the APP-COMPAT Q10 case) would then
/// message a deallocated object. Holding it here keeps it alive for the whole
/// process. It is never cleared.
nonisolated(unsafe) var pastePromiseKeepAlive: PasteboardPromise?

func installInterruptHandlers() {
    // The handlers only touch an already-initialised sig_atomic_t global, and
    // signal()/raise() are async-signal-safe, which is what makes this safe to
    // run from a signal context. The closures capture nothing, so they remain
    // valid C function pointers.
    //
    // The first Ctrl-C only raises the flag: every wait loop polls it, and the
    // command that owns the pasteboard restores it before exiting. A SECOND
    // Ctrl-C restores the default action and re-raises, so the tool can always
    // be killed from the keyboard even if a loop stops polling — that path
    // skips the restore by definition, so `paste` may leave its own transient
    // string on the pasteboard. The first Ctrl-C is the one that cleans up.
    signal(SIGINT) { _ in
        spikeInterrupted += 1
        if spikeInterrupted > 1 {
            signal(SIGINT, SIG_DFL)
            raise(SIGINT)
        }
    }
    signal(SIGTERM) { _ in spikeInterrupted += 1 }
}

// MARK: - Attribute names
// The text-marker attributes (PLAN §2.3, §4.6 step 3) are NOT private API.
// AXSelectedTextMarkerRange, AXStringForTextMarkerRange,
// AXBoundsForTextMarkerRange, AXAttributedStringForTextMarkerRange and
// AXEditableAncestor are public in
// ApplicationServices/HIServices/AXWebConstants.h as
// kAXSelectedTextMarkerRangeAttribute,
// kAXStringForTextMarkerRangeParameterizedAttribute,
// kAXBoundsForTextMarkerRangeParameterizedAttribute,
// kAXAttributedStringForTextMarkerRangeParameterizedAttribute and
// kAXEditableAncestorAttribute, and every one of them expands to exactly the
// string spelled out below. That header ships in the macOS 26.2 SDK (Xcode
// 26.3) but is ABSENT from the Command Line Tools SDK
// (/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk), which is the toolchain
// the COMPILE command at the top of this file documents — so the literals stay
// here to keep the CLT-only build working. GlintAccess in M2 is built with
// Xcode and must use the SDK constants instead of re-spelling these strings.
// AXEnhancedUserInterface, AXManualAccessibility and the AXWebArea role have no
// SDK constants in either toolchain and stay literals everywhere.
// (Both SDKs checked on this machine, 2026-09-19.)
enum AXName {
    static let selectedTextMarkerRange = "AXSelectedTextMarkerRange"
    static let stringForTextMarkerRange = "AXStringForTextMarkerRange"
    static let boundsForTextMarkerRange = "AXBoundsForTextMarkerRange"
    static let attributedStringForTextMarkerRange = "AXAttributedStringForTextMarkerRange"
    static let enhancedUserInterface = "AXEnhancedUserInterface"
    static let manualAccessibility = "AXManualAccessibility"
    static let editableAncestor = "AXEditableAncestor"
    static let focusedUIElement = kAXFocusedUIElementAttribute
    static let role = kAXRoleAttribute
    static let subrole = kAXSubroleAttribute
    static let roleDescription = kAXRoleDescriptionAttribute
    static let selectedText = kAXSelectedTextAttribute
    static let selectedTextRange = kAXSelectedTextRangeAttribute
    static let value = kAXValueAttribute
    static let numberOfCharacters = kAXNumberOfCharactersAttribute
    static let parent = kAXParentAttribute
    static let children = kAXChildrenAttribute
    static let identifier = kAXIdentifierAttribute
    static let position = kAXPositionAttribute
    static let size = kAXSizeAttribute
    static let boundsForRange = kAXBoundsForRangeParameterizedAttribute
    static let stringForRange = kAXStringForRangeParameterizedAttribute
    static let webArea = "AXWebArea"
    static let secureTextFieldSubrole = kAXSecureTextFieldSubrole
}

// MARK: - Defaults

enum Defaults {
    /// Per-element messaging timeout. Short on purpose: an unresponsive app must
    /// not block the spark (PLAN §4.6 step 3).
    static let messagingTimeout: Float = 0.3
    /// Characters of selected text printed unless --full is passed.
    static let textPreview = 80
    /// Poll interval of `watch`, in seconds.
    static let watchInterval = 0.5
    /// Hard stop for every AXParent walk (web-area search, snapshot chain).
    /// Generous on purpose: a contenteditable in a Chromium page (Gmail's
    /// compose box) can sit far deeper than a dozen ancestors, and a walk that
    /// gives up early produces a false "no web area" (PLAN §2.3, §4.6 step 3).
    /// The walks stop at the window or application element anyway, so this cap
    /// only guards against a cyclic or pathological parent chain.
    static let ancestorWalkCap = 64
    /// Elements the downward web-area search may visit before giving up. The
    /// upward walk only sees the page when the focused element is already in it,
    /// which is NOT the normal state of a browser (browser chrome or the window
    /// itself holds focus until a page node takes it), so the search also
    /// descends from the focused window. Breadth-first, because the web area
    /// sits two to four levels under the window while a tab strip can be wide.
    /// 200 keeps the worst case at a few hundred AX calls of 0.3 s each; `watch`
    /// does not run this search at all (it polls twice a second).
    static let webAreaDescentCap = 200
    /// Seconds `paste` waits before acting, so you can switch to the target app.
    static let pasteDelay = 3.0
    /// Receipt-based restore: settle time after the last read receipt, and cap.
    static let receiptSettle = 0.2
    static let receiptCap = 8.0

    /// PLAN §4.6 step 5. Text is never read from these apps.
    static let excludedBundleIDs: Set<String> = [
        "com.1password.1password",
        "com.1password.1password-launcher",
        "com.agilebits.onepassword7",
        "com.agilebits.onepassword4",
        "com.apple.keychainaccess",
        "com.apple.Terminal",
        "com.googlecode.iterm2",
        "com.apple.SecurityAgent",
        "com.apple.loginwindow",
        "com.bitwarden.desktop",
    ]

    /// Used only to label the `Kind` column of APP-COMPAT §3; always confirmed
    /// by the evidence line the probe prints.
    static let chromiumBundleIDs: Set<String> = [
        "com.google.Chrome",
        "com.google.Chrome.beta",
        "com.google.Chrome.canary",
        "com.google.Chrome.dev",
        "org.chromium.Chromium",
        "com.brave.Browser",
        "com.brave.Browser.beta",
        "com.brave.Browser.nightly",
        "com.microsoft.edgemac",
        "com.microsoft.edgemac.Beta",
        "company.thebrowser.Browser",
        "company.thebrowser.dia",
        "com.vivaldi.Vivaldi",
        "com.operasoftware.Opera",
    ]

    static let webKitBundleIDs: Set<String> = [
        "com.apple.Safari",
        "com.apple.SafariTechnologyPreview",
    ]

    /// Written to the pasteboard next to the test string so that clipboard
    /// managers skip it (nspasteboard.org convention, PLAN §4.7).
    static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")
    static let sourceType = NSPasteboard.PasteboardType("org.nspasteboard.source")
    /// This spike is not the app; it identifies itself as such.
    static let pasteboardSource = "com.iskareth.glint.spike-ax"
}

// MARK: - Output helpers

func out(_ line: String = "") { print(line) }

func section(_ title: String) { print("\n== \(title) ==") }

func field(_ label: String, _ value: String) {
    let padded = label.count >= 28 ? label : label.padding(toLength: 28, withPad: " ", startingAt: 0)
    print("  \(padded)\(value)")
}

func note(_ text: String) { print("  · \(text)") }

func warn(_ text: String) { print("  ! \(text)") }

func fmt(_ rect: CGRect) -> String {
    String(format: "x=%.1f y=%.1f w=%.1f h=%.1f", rect.origin.x, rect.origin.y, rect.width, rect.height)
}

func fmt(_ range: CFRange) -> String { "location=\(range.location) length=\(range.length)" }

/// Both counts, always, because they disagree for emoji, combining sequences
/// and non-BMP text: AX ranges are UTF-16 (PLAN §4.6 step 3) while `count` is
/// Characters. A length printed without its unit cannot be compared with
/// AXSelectedTextRange.
func lengths(_ text: String) -> String { "\(text.count) chars / \(text.utf16.count) UTF-16 units" }

func ms(_ seconds: Double) -> String { String(format: "%.1f ms", seconds * 1000) }

/// How many times `needle` occurs in `haystack`.
///
/// The write commands verify with a COUNT, never with containment. The
/// sentinels are fixed strings (GLINT-AXSET, GLINT-PASTE, GLINT-INSERT), so a
/// field that already holds one — a second run, or a first run whose ⌘Z only
/// partly undid, which is precisely the `partial`/`no` Undo outcome the matrix
/// exists to record — makes a containment check report a silently failed write
/// as verified. That is the APP-COMPAT Q8 failure these commands exist to
/// detect, and a wrong Replace/Insert cell here becomes a wrong AppProfile in
/// M2 (PLAN §4.7).
func occurrences(of needle: String, in haystack: String) -> Int {
    guard !needle.isEmpty else { return 0 }
    return haystack.components(separatedBy: needle).count - 1
}

/// AXError value → name. Switching on the raw value rather than the enum keeps
/// this exhaustive without depending on the SDK's case list.
func axName(_ error: AXError) -> String {
    switch error.rawValue {
    case 0: return "success"
    case -25200: return "failure"
    case -25201: return "illegalArgument"
    case -25202: return "invalidUIElement"
    case -25203: return "invalidUIElementObserver"
    case -25204: return "cannotComplete (timed out, or the app did not answer)"
    case -25205: return "attributeUnsupported (the element does not have it)"
    case -25206: return "actionUnsupported"
    case -25207: return "notificationUnsupported"
    case -25208: return "notImplemented"
    case -25209: return "notificationAlreadyRegistered"
    case -25210: return "notificationNotRegistered"
    case -25211: return "apiDisabled (Accessibility not granted)"
    case -25212: return "noValue (present but empty)"
    case -25213: return "parameterizedAttributeUnsupported"
    case -25214: return "notEnoughPrecision"
    default: return "unknown(\(error.rawValue))"
    }
}

/// Same, for calls that may never have been issued. `nil` means "not
/// attempted": a guard blocked the read, or its prerequisite (a selected range,
/// a web area, a marker range) was missing. Printing `success` for a call that
/// never ran would be filed as a working strategy in APP-COMPAT Q6/Q7, so the
/// two cases are kept apart everywhere they are printed.
func axState(_ error: AXError?) -> String {
    guard let error else { return "not attempted" }
    return axName(error)
}

/// Renders text so that a terminal shows exactly what the API returned:
/// newlines as escapes, U+FFFC (Electron's placeholder for chips, Q4) visibly.
func renderText(_ text: String, limit: Int, full: Bool) -> String {
    var rendered = ""
    var used = 0
    for character in text {
        if !full, used >= limit {
            rendered += "…"
            break
        }
        switch character {
        case "\n": rendered += "\\n"
        case "\r": rendered += "\\r"
        case "\t": rendered += "\\t"
        case "\u{FFFC}": rendered += "«U+FFFC»"
        default:
            let scalars = character.unicodeScalars
            if scalars.count == 1, let scalar = scalars.first, scalar.value < 0x20 {
                rendered += String(format: "\\u{%04X}", scalar.value)
            } else {
                rendered.append(character)
            }
        }
        used += 1
    }
    return rendered
}

struct TextStats {
    let characters: Int
    let utf16: Int
    let newlines: Int
    let objectReplacements: Int
    let nonASCII: Int

    init(_ text: String) {
        characters = text.count
        utf16 = text.utf16.count
        newlines = text.filter { $0 == "\n" || $0 == "\r" }.count
        objectReplacements = text.filter { $0 == "\u{FFFC}" }.count
        nonASCII = text.filter { !$0.isASCII }.count
    }

    var line: String {
        "chars=\(characters) utf16=\(utf16) newlines=\(newlines) U+FFFC=\(objectReplacements) non-ascii=\(nonASCII)"
    }
}

// MARK: - Timings

final class Timings {
    private(set) var entries: [(label: String, seconds: Double)] = []

    func measure<T>(_ label: String, _ body: () -> T) -> T {
        let start = DispatchTime.now().uptimeNanoseconds
        let result = body()
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000_000
        entries.append((label, elapsed))
        return result
    }

    func report() {
        guard !entries.isEmpty else { return }
        section("timings (one line per accessibility call)")
        var total = 0.0
        for entry in entries {
            field(entry.label, ms(entry.seconds))
            total += entry.seconds
        }
        field("TOTAL", ms(total))
        if let slowest = entries.max(by: { $0.seconds < $1.seconds }) {
            field("slowest", "\(slowest.label) — \(ms(slowest.seconds))")
        }
    }
}

// MARK: - Accessibility wrappers

enum AXKit {
    /// Sets the messaging timeout for one element. Passing an application
    /// element applies it to that application's elements. NEVER pass the
    /// system-wide element: that sets the global default for the whole session.
    static func setTimeout(_ element: AXUIElement, _ seconds: Float) {
        _ = AXUIElementSetMessagingTimeout(element, seconds)
    }

    static func copy(_ element: AXUIElement, _ attribute: String) -> (value: CFTypeRef?, error: AXError) {
        var value: CFTypeRef?
        let error = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return (value, error)
    }

    static func parameterized(_ element: AXUIElement, _ attribute: String, _ parameter: CFTypeRef)
        -> (value: CFTypeRef?, error: AXError)
    {
        var value: CFTypeRef?
        let error = AXUIElementCopyParameterizedAttributeValue(element, attribute as CFString, parameter, &value)
        return (value, error)
    }

    static func string(_ element: AXUIElement, _ attribute: String) -> (String?, AXError) {
        let result = copy(element, attribute)
        return (result.value as? String, result.error)
    }

    static func bool(_ element: AXUIElement, _ attribute: String) -> (Bool?, AXError) {
        let result = copy(element, attribute)
        if let number = result.value as? NSNumber { return (number.boolValue, result.error) }
        if let flag = result.value as? Bool { return (flag, result.error) }
        return (nil, result.error)
    }

    static func int(_ element: AXUIElement, _ attribute: String) -> (Int?, AXError) {
        let result = copy(element, attribute)
        return ((result.value as? NSNumber)?.intValue, result.error)
    }

    /// A conditional cast to a CoreFoundation type always succeeds in Swift, so
    /// the type is checked with CFGetTypeID first and only then reinterpreted.
    static func asElement(_ value: CFTypeRef?) -> AXUIElement? {
        guard let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXUIElement.self)
    }

    static func asAXValue(_ value: CFTypeRef?) -> AXValue? {
        guard let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
        return unsafeDowncast(value, to: AXValue.self)
    }

    static func element(_ element: AXUIElement, _ attribute: String) -> (AXUIElement?, AXError) {
        let result = copy(element, attribute)
        return (asElement(result.value), result.error)
    }

    /// Every entry is type-checked with `asElement` rather than bulk-cast: a
    /// conditional cast of a CFArray to [AXUIElement] succeeds whatever the
    /// array holds, and a non-element would then be messaged as one.
    static func elements(_ element: AXUIElement, _ attribute: String) -> ([AXUIElement], AXError) {
        let result = copy(element, attribute)
        guard let array = result.value as? [AnyObject] else { return ([], result.error) }
        return (array.compactMap { asElement($0) }, result.error)
    }

    static func range(_ element: AXUIElement, _ attribute: String) -> (CFRange?, AXError) {
        let result = copy(element, attribute)
        guard let axValue = asAXValue(result.value) else { return (nil, result.error) }
        var range = CFRange(location: 0, length: 0)
        guard AXValueGetValue(axValue, .cfRange, &range) else { return (nil, result.error) }
        return (range, result.error)
    }

    static func rect(from value: CFTypeRef?) -> CGRect? {
        guard let axValue = asAXValue(value) else { return nil }
        var rect = CGRect.zero
        guard AXValueGetValue(axValue, .cgRect, &rect) else { return nil }
        return rect
    }

    static func point(from value: CFTypeRef?) -> CGPoint? {
        guard let axValue = asAXValue(value) else { return nil }
        var point = CGPoint.zero
        guard AXValueGetValue(axValue, .cgPoint, &point) else { return nil }
        return point
    }

    static func size(from value: CFTypeRef?) -> CGSize? {
        guard let axValue = asAXValue(value) else { return nil }
        var size = CGSize.zero
        guard AXValueGetValue(axValue, .cgSize, &size) else { return nil }
        return size
    }

    static func attributeNames(_ element: AXUIElement) -> ([String], AXError) {
        var names: CFArray?
        let error = AXUIElementCopyAttributeNames(element, &names)
        return ((names as? [String]) ?? [], error)
    }

    static func parameterizedNames(_ element: AXUIElement) -> ([String], AXError) {
        var names: CFArray?
        let error = AXUIElementCopyParameterizedAttributeNames(element, &names)
        return ((names as? [String]) ?? [], error)
    }

    static func settable(_ element: AXUIElement, _ attribute: String) -> (Bool, AXError) {
        var settable: DarwinBoolean = false
        let error = AXUIElementIsAttributeSettable(element, attribute as CFString, &settable)
        return (settable.boolValue, error)
    }

    static func set(_ element: AXUIElement, _ attribute: String, _ value: CFTypeRef) -> AXError {
        AXUIElementSetAttributeValue(element, attribute as CFString, value)
    }

    static func rangeValue(_ range: CFRange) -> CFTypeRef? {
        var copy = range
        return AXValueCreate(.cfRange, &copy)
    }
}

/// AX rectangles use a top-left origin on the primary display; AppKit windows
/// use a bottom-left origin. This is the conversion PLAN §4.6 step 7 requires.
func flippedToAppKit(_ rect: CGRect) -> CGRect? {
    guard let primary = NSScreen.screens.first else { return nil }
    return CGRect(x: rect.origin.x,
                  y: primary.frame.maxY - rect.origin.y - rect.height,
                  width: rect.width,
                  height: rect.height)
}

/// A zero-WIDTH rect with a real height and origin is the collapsed caret of
/// PLAN §3.3 Compose mode (AXSelectedTextRange length 0). It is a perfectly
/// good anchor under §4.6 step 7, so it must not be rejected here — only rects
/// with no height, no finite origin or absurd dimensions are unusable.
func looksUsable(_ rect: CGRect) -> Bool {
    rect.origin.x.isFinite && rect.origin.y.isFinite && rect.width.isFinite && rect.height.isFinite
        && rect.width >= 0 && rect.height > 0 && rect.width < 20000 && rect.height < 20000
}

/// True for the caret rect described above: usable, but zero characters wide.
func looksLikeCaret(_ rect: CGRect) -> Bool { looksUsable(rect) && rect.width == 0 }

// MARK: - Process and host application

func parentPID(of pid: pid_t) -> pid_t? {
    var info = kinfo_proc()
    var size = MemoryLayout<kinfo_proc>.stride
    var mib: [Int32] = [CTL_KERN, KERN_PROC, KERN_PROC_PID, pid]
    let result = sysctl(&mib, 4, &info, &size, nil, 0)
    guard result == 0, size > 0 else { return nil }
    let parent = info.kp_eproc.e_ppid
    return parent > 0 ? parent : nil
}

/// The application that owns this terminal session. macOS binds the
/// Accessibility grant to it, and `paste` refuses to type into it.
func hostApplication() -> NSRunningApplication? {
    var pid = getpid()
    for _ in 0 ..< 12 {
        if let app = NSRunningApplication(processIdentifier: pid), app.bundleIdentifier != nil {
            return app
        }
        guard let parent = parentPID(of: pid), parent > 1 else { return nil }
        pid = parent
    }
    return nil
}

// MARK: - Trust

func accessibilityInstructions() -> String {
    let host = hostApplication()
    let name = host?.localizedName ?? "the application running this terminal"
    let bundleID = host?.bundleIdentifier ?? "(unknown bundle id)"
    let path = host?.bundleURL?.path ?? "(path unknown — it could not be identified from the process tree)"
    return """
    Accessibility permission is missing: AXIsProcessTrusted() is false.

    macOS grants Accessibility to the HOST APPLICATION of this process, not to
    this binary. Here that host is:

        \(name)  (\(bundleID))
        \(path)

    To grant it:
      1. Open System Settings › Privacy & Security › Accessibility
         or run:  open "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
      2. Press +, add the application above, and turn its switch on.
         If it is already listed and on, turn it off and on again.
      3. Quit that application completely (⌘Q) and reopen it — the grant is read
         at launch, so a running terminal keeps the old answer.
      4. Run  Tools/build/spike-ax doctor  again; it must print trusted = yes.

    This tool deliberately does not raise the system permission dialog. Nothing
    it does can grant the permission for you.
    """
}

func requireTrust() {
    guard AXIsProcessTrusted() else {
        out(accessibilityInstructions())
        exit(2)
    }
}

// MARK: - Target application

struct Target {
    let name: String
    let bundleID: String
    let pid: pid_t
    let bundleURL: URL?
    let element: AXUIElement
}

func makeTarget(_ app: NSRunningApplication, timeout: Float) -> Target {
    let pid = app.processIdentifier
    let element = AXUIElementCreateApplication(pid)
    AXKit.setTimeout(element, timeout)
    return Target(name: app.localizedName ?? "(unnamed)",
                  bundleID: app.bundleIdentifier ?? "(no bundle id)",
                  pid: pid,
                  bundleURL: app.bundleURL,
                  element: element)
}

func frontmostTarget(timeout: Float) -> Target? {
    guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
    return makeTarget(app, timeout: timeout)
}

/// The pid of the application that is frontmost *right now*, asked of the
/// window server through the system-wide accessibility element.
///
/// Do not use `NSWorkspace.shared.frontmostApplication` for this in a
/// command-line tool. It is kept current by workspace notifications, which are
/// delivered on a run loop, and a tool whose loop is a bare `usleep` never runs
/// one — so the value stays frozen at whatever was frontmost when NSWorkspace
/// was first touched. Measured 2026-09-19: `watch` reported the terminal that
/// launched it for all 82 samples while the operator was selecting text in
/// Chrome and Mail. Glint itself has an NSApplication run loop and does not hit
/// this, but a guard that reads a stale value is worse than no guard, so both
/// this spike and the app resolve the front app this way (PLAN §4.6 step 7).
///
/// No timeout is set on the system-wide element — see the note at the top of
/// this file.
/// Tried in order, because which of these answers is version- and
/// app-dependent. Measured 2026-09-19 on macOS 15.7.7: `AXFocusedApplication`
/// on the system-wide element returned nothing at all, so a single-route
/// implementation silently degraded to no answer — and a guard with no answer
/// refuses everything. Always report which route replied (`doctor`).
enum FrontmostRoute: String {
    case focusedApplication = "AXFocusedApplication (system-wide)"
    case focusedUIElement = "AXFocusedUIElement (system-wide) → pid"
    case workspace = "NSWorkspace.frontmostApplication"
    case none = "no route answered"
}

func liveFrontmost() -> (pid: pid_t, route: FrontmostRoute)? {
    let systemWide = AXUIElementCreateSystemWide()

    // Route 1: ask for the focused application directly.
    let (appValue, appErr) = AXKit.copy(systemWide, kAXFocusedApplicationAttribute as String)
    if appErr == .success, let appElement = AXKit.asElement(appValue) {
        var pid: pid_t = 0
        if AXUIElementGetPid(appElement, &pid) == .success, pid > 0 {
            return (pid, .focusedApplication)
        }
    }

    // Route 2: ask for the focused UI element and take the process that owns
    // it. Works where route 1 does not, because every element knows its pid.
    let (focusValue, focusErr) = AXKit.copy(systemWide, kAXFocusedUIElementAttribute as String)
    if focusErr == .success, let focusElement = AXKit.asElement(focusValue) {
        var pid: pid_t = 0
        if AXUIElementGetPid(focusElement, &pid) == .success, pid > 0 {
            return (pid, .focusedUIElement)
        }
    }

    // Route 3: NSWorkspace. Correct only while a run loop is being pumped —
    // see the watch loop. Last resort precisely because it can be stale.
    if let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier > 0 {
        return (app.processIdentifier, .workspace)
    }
    return nil
}

func liveFrontmostPID() -> pid_t? { liveFrontmost()?.pid }

/// `frontmostTarget` with the staleness bug fixed.
func frontmostTargetLive(timeout: Float) -> Target? {
    if let pid = liveFrontmostPID(), let target = targetByPID(pid, timeout: timeout) {
        return target
    }
    return frontmostTarget(timeout: timeout)
}

func namedTarget(_ needle: String, timeout: Float) -> Target? {
    let apps = NSWorkspace.shared.runningApplications
    let lowered = needle.lowercased()
    if let hit = apps.first(where: { ($0.bundleIdentifier ?? "").lowercased() == lowered }) {
        return makeTarget(hit, timeout: timeout)
    }
    if let hit = apps.first(where: { ($0.localizedName ?? "").lowercased() == lowered }) {
        return makeTarget(hit, timeout: timeout)
    }
    if let hit = apps.first(where: { ($0.localizedName ?? "").lowercased().contains(lowered) }) {
        return makeTarget(hit, timeout: timeout)
    }
    return nil
}

func targetByPID(_ pid: pid_t, timeout: Float) -> Target? {
    guard let app = NSRunningApplication(processIdentifier: pid) else { return nil }
    return makeTarget(app, timeout: timeout)
}

func inferKind(_ target: Target) -> (kind: String, evidence: String) {
    if let bundleURL = target.bundleURL {
        let frameworks = bundleURL.appendingPathComponent("Contents/Frameworks")
        let electron = frameworks.appendingPathComponent("Electron Framework.framework")
        if FileManager.default.fileExists(atPath: electron.path) {
            return ("Electron", "Contents/Frameworks/Electron Framework.framework exists")
        }
        if Defaults.chromiumBundleIDs.contains(target.bundleID) {
            return ("Chromium", "bundle id is a known Chromium browser")
        }
        if Defaults.webKitBundleIDs.contains(target.bundleID) {
            return ("WebKit", "bundle id is a known WebKit browser")
        }
        let contents = (try? FileManager.default.contentsOfDirectory(atPath: frameworks.path)) ?? []
        if let chromiumLike = contents.first(where: { $0.hasSuffix(" Framework.framework") }) {
            return ("Chromium", "Contents/Frameworks/\(chromiumLike) — confirm by hand")
        }
        return ("native AppKit", "no Electron or Chromium framework in the bundle")
    }
    if Defaults.webKitBundleIDs.contains(target.bundleID) {
        return ("WebKit", "bundle id is a known WebKit browser")
    }
    return ("native AppKit", "no bundle URL; assumption only")
}

// MARK: - Guards

struct Guards {
    let secureInput: Bool
    let secureField: Bool
    let excluded: Bool
    let excludedBecause: String
    let hostIsFrontmost: Bool
    /// True when `hostApplication()` could not identify the terminal running
    /// this spike, so `hostIsFrontmost` below is `false` for want of an answer
    /// rather than because the target is a different app. It happens whenever
    /// this process has been reparented and the walk up the process tree
    /// reaches pid 1: tmux and screen (the server daemonises), `setsid`,
    /// `nohup`, a backgrounded subshell. Header rule 8 then cannot be enforced,
    /// so it is reported instead of being silently skipped — a guard that
    /// evaluates to "clear" because it has no data is worse than no guard. The
    /// write paths refuse (exit 3) unless --app/--pid named the target; the
    /// read paths warn.
    let hostUnknown: Bool

    /// `hostIsFrontmost` is part of the guard, not a warning: a terminal window
    /// routinely holds tokens, command lines and this spike's own output, and
    /// docs/APP-COMPAT.md §7 already promises that the tool "refuses to read
    /// when the frontmost app is the terminal running it". Leaving it to the
    /// exclusion list would only cover Terminal.app and iTerm2 — not Ghostty,
    /// Warp, kitty, WezTerm or VS Code's integrated terminal. `--app`/`--pid`
    /// targeting is unaffected: the flag compares the host pid against the
    /// RESOLVED target pid.
    var canReadText: Bool { !secureInput && !secureField && !excluded && !hostIsFrontmost }

    /// The two conditions under which header rule 2 forbids every read of the
    /// selection — including its LENGTH and the on-screen rectangle of the
    /// selected characters, which are measurements of the text. An app on the
    /// exclusion list (rule 3) keeps its structure readable: role, bounds and
    /// lengths are what the matrix records for it.
    var canReadStructure: Bool { !secureInput && !secureField }

    var reason: String {
        var parts: [String] = []
        if secureInput { parts.append("secure input is enabled somewhere on this Mac") }
        if secureField { parts.append("the focused element is a secure text field") }
        if excluded { parts.append(excludedBecause) }
        if hostIsFrontmost { parts.append("the frontmost app is the terminal running this spike") }
        if hostUnknown { parts.append("the terminal running this spike could not be identified") }
        return parts.isEmpty ? "no reason" : parts.joined(separator: "; ")
    }

    /// Printed by every path that cannot evaluate rule 8. Wrapped by hand, like
    /// every other warning in this file.
    static let hostUnknownWarning = [
        "the host-terminal guard (header rule 8) could NOT be enforced: this process has been reparented",
        "(tmux, screen, setsid, nohup, a backgrounded subshell), so the terminal that owns it cannot be",
        "identified from the process tree. Name the target with --app/--pid, or re-run the spike from a",
        "plain terminal session.",
    ]
}

func warnHostUnknown() {
    for line in Guards.hostUnknownWarning { warn(line) }
}

func evaluateGuards(target: Target, role: String, subrole: String, extraExclusions: [String]) -> Guards {
    let secureInput = IsSecureEventInputEnabled()
    let secureField = role == "AXSecureTextField" || subrole == AXName.secureTextFieldSubrole
    var excluded = Defaults.excludedBundleIDs.contains(target.bundleID)
    var because = excluded ? "\(target.name) is on the built-in exclusion list" : ""
    if !excluded {
        let loweredName = target.name.lowercased()
        let loweredBundle = target.bundleID.lowercased()
        for entry in extraExclusions {
            let needle = entry.lowercased()
            if loweredBundle == needle || loweredName == needle || loweredName.contains(needle) {
                excluded = true
                because = "\(target.name) matches --exclude \(entry)"
                break
            }
        }
    }
    let host = hostApplication()
    let hostIsFrontmost = host != nil && host?.processIdentifier == target.pid
    return Guards(secureInput: secureInput,
                  secureField: secureField,
                  excluded: excluded,
                  excludedBecause: because,
                  hostIsFrontmost: hostIsFrontmost,
                  hostUnknown: host == nil)
}

// MARK: - Selection reading

enum ReadStrategy: String {
    case selectedText = "AXSelectedText"
    case textMarkers = "text markers"
    case none
}

/// The order here is the anchor chain of PLAN §4.6 step 7, minus the mouse-up
/// point, which this spike does not record (docs/APP-COMPAT.md §7). The raw
/// values are the vocabulary of the `Bounds source` column in APP-COMPAT §2:
/// the front window's frame is printed as such but is recorded as
/// `window centre`, because the centre is what the app anchors to.
enum BoundsSource: String {
    case boundsForRange = "AXBoundsForRange"
    case boundsForTextMarkerRange = "AXBoundsForTextMarkerRange"
    case elementFrame = "element frame"
    case windowFrame = "window centre"
    case none
}

/// Which of the three searches of `readFocus` produced the web area. Printed,
/// because "no web area" from the upward walk alone is a false negative in
/// exactly the app class M0 exists to characterise: Chrome and Safari return a
/// browser-chrome element or the AXWindow as AXFocusedUIElement whenever no
/// page node holds keyboard focus — a mouse-selected paragraph in the Gmail
/// reading pane, the omnibox, or a Chromium tree that is still being built.
enum WebAreaSearch: String {
    case focusedElement = "the focused element is the web area"
    case ancestors = "the ancestor chain of the focused element"
    case windowDescent = "a descent from the focused window"
    case notFound = "not found"
}

struct FocusInfo {
    let element: AXUIElement?
    let focusError: AXError
    let role: String
    let subrole: String
    let roleDescription: String
    let webArea: AXUIElement?
    let webAreaDepth: Int
    /// How many ancestors the web-area search actually walked.
    let webAreaLevelsWalked: Int
    /// True when the walk stopped because it hit its own level cap rather than
    /// because it reached the top of the tree. A capped walk that found no web
    /// area is NOT evidence that there is none — a contenteditable in a
    /// Chromium page can sit far deeper than a dozen ancestors — so the two
    /// outcomes are printed differently and only one of them is a result.
    let webAreaCapHit: Bool
    /// Which search answered, and what the downward search cost.
    let webAreaSearch: WebAreaSearch
    let descentVisited: Int
    let descentCapHit: Bool
    /// True when the descent was not run at all (`watch`).
    let descentSkipped: Bool

    /// The focused element is not in a page: the window itself, a container, or
    /// nothing at all. With no web area found, this — not "this app has none" —
    /// is the likely explanation, so the probe says so instead of recording a
    /// result (PLAN §7, M0: the Chromium decision hangs on this answer).
    var focusLooksOutsidePage: Bool {
        element == nil || role == kAXWindowRole || role == "AXGroup" || role == "(none)"
    }
}

func readFocus(target: Target, timeout: Float, timings: Timings, descend: Bool = true) -> FocusInfo {
    let focusResult = timings.measure("AXFocusedUIElement (app)") {
        AXKit.element(target.element, AXName.focusedUIElement)
    }
    guard let focused = focusResult.0 else {
        // No focused element at all: the ancestor walk has no starting point,
        // but the window descent does — and "Chrome has not built its tree yet"
        // and "the page is there, focus is not in it" are different findings.
        let descentResult = descend
            ? descendForWebArea(target: target, timeout: timeout, timings: timings)
            : (webArea: nil, visited: 0, capHit: false)
        return FocusInfo(element: nil, focusError: focusResult.1, role: "(none)", subrole: "(none)",
                         roleDescription: "(none)", webArea: descentResult.webArea,
                         webAreaDepth: -1, webAreaLevelsWalked: 0, webAreaCapHit: false,
                         webAreaSearch: descentResult.webArea == nil ? .notFound : .windowDescent,
                         descentVisited: descentResult.visited, descentCapHit: descentResult.capHit,
                         descentSkipped: !descend)
    }
    AXKit.setTimeout(focused, timeout)
    let role = timings.measure("AXRole") { AXKit.string(focused, AXName.role).0 } ?? "(none)"
    let subrole = timings.measure("AXSubrole") { AXKit.string(focused, AXName.subrole).0 } ?? "(none)"
    let description = timings.measure("AXRoleDescription") { AXKit.string(focused, AXName.roleDescription).0 } ?? "(none)"

    // The web area is always BELOW the window element, so the walk stops at the
    // window or the application rather than at a fixed depth. The cap only
    // exists so that a cyclic or pathological AXParent chain cannot hang the
    // tool; reaching it is reported, because a capped walk that found nothing
    // is not the same answer as a tree that genuinely has no web area.
    var webArea: AXUIElement?
    var depth = -1
    var levelsWalked = 0
    var capHit = false
    if role == AXName.webArea {
        webArea = focused
        depth = 0
    } else {
        var current = focused
        for level in 1 ... Defaults.ancestorWalkCap {
            let parentResult = timings.measure("AXParent (level \(level))") {
                AXKit.element(current, AXName.parent)
            }
            guard let parent = parentResult.0 else { break }
            levelsWalked = level
            AXKit.setTimeout(parent, timeout)
            let parentRole = timings.measure("AXRole (level \(level))") { AXKit.string(parent, AXName.role).0 } ?? ""
            if parentRole == AXName.webArea {
                webArea = parent
                depth = level
                break
            }
            if parentRole == kAXWindowRole || parentRole == kAXApplicationRole { break }
            current = parent
            capHit = level == Defaults.ancestorWalkCap
        }
    }

    // The upward walk only finds the page when focus is already inside it. When
    // it is not — the normal state of a browser until a page node takes
    // keyboard focus — search downward from the focused window before calling
    // the answer "no web area". Skipped by `watch`, which polls twice a second.
    var search: WebAreaSearch = webArea == nil ? .notFound : (depth == 0 ? .focusedElement : .ancestors)
    var descentVisited = 0
    var descentCapHit = false
    if webArea == nil, descend {
        let descentResult = descendForWebArea(target: target, timeout: timeout, timings: timings)
        descentVisited = descentResult.visited
        descentCapHit = descentResult.capHit
        if let found = descentResult.webArea {
            webArea = found
            search = .windowDescent
        }
    }

    return FocusInfo(element: focused, focusError: focusResult.1, role: role, subrole: subrole,
                     roleDescription: description, webArea: webArea, webAreaDepth: depth,
                     webAreaLevelsWalked: levelsWalked, webAreaCapHit: capHit,
                     webAreaSearch: search, descentVisited: descentVisited,
                     descentCapHit: descentCapHit, descentSkipped: !descend)
}

/// Breadth-first search for an AXWebArea under the app's focused window, capped
/// at `Defaults.webAreaDescentCap` visited elements. The whole search is ONE
/// timing entry: a per-element entry would bury the report under hundreds of
/// lines.
func descendForWebArea(target: Target, timeout: Float, timings: Timings)
    -> (webArea: AXUIElement?, visited: Int, capHit: Bool)
{
    timings.measure("web-area descent from AXFocusedWindow") {
        guard let window = AXKit.element(target.element, kAXFocusedWindowAttribute).0 else {
            return (nil, 0, false)
        }
        AXKit.setTimeout(window, timeout)
        var queue: [AXUIElement] = [window]
        var visited = 0
        while !queue.isEmpty, visited < Defaults.webAreaDescentCap {
            let node = queue.removeFirst()
            visited += 1
            AXKit.setTimeout(node, timeout)
            if (AXKit.string(node, AXName.role).0 ?? "") == AXName.webArea {
                return (node, visited, false)
            }
            queue.append(contentsOf: AXKit.elements(node, AXName.children).0)
        }
        return (nil, visited, visited >= Defaults.webAreaDescentCap && !queue.isEmpty)
    }
}

/// Every error is optional and starts as `nil` = the call was never issued.
/// A guard, a missing web area or a missing marker range each block one of
/// these reads, and a never-attempted call printed as `success` would be
/// recorded as a working strategy (APP-COMPAT Q6/Q7).
struct SelectionRead {
    var selectedText: String?
    var selectedTextError: AXError?
    var markerText: String?
    var markerRangeValue: CFTypeRef?
    var markerRangeError: AXError?
    var markerStringError: AXError?
    var range: CFRange?
    var rangeError: AXError?
    /// The element the marker chain was asked of, and whether that was the
    /// focused element rather than a web area. WebKit and Chromium answer
    /// AXSelectedTextMarkerRange on elements inside the page, so asking the
    /// focused element directly is the second chance that keeps a focus which
    /// is not in the page from being recorded as "this app has no marker
    /// chain" (PLAN §2.3).
    var markerTarget: AXUIElement?
    var markerTargetIsFocusedElement = false

    var strategy: ReadStrategy {
        if let text = selectedText, !text.isEmpty { return .selectedText }
        if let text = markerText, !text.isEmpty { return .textMarkers }
        return .none
    }

    var text: String? {
        switch strategy {
        case .selectedText: return selectedText
        case .textMarkers: return markerText
        case .none: return nil
        }
    }
}

/// Runs only the passive strategies of PLAN §4.6 step 3. Menu-Copy and ⌘C are
/// explicit-invocation strategies and are never attempted here.
///
/// `allowText` is `guards.canReadText`; `allowStructure` is
/// `guards.canReadStructure`. The selected RANGE is behind the second one, not
/// outside both: its length is the number of selected UTF-16 units, which is a
/// measurement of the text (header rules 2 and 7) and must not be taken in a
/// secure field or with secure input on — but header rule 3 keeps structure
/// readable for a merely excluded app, and the range is what the bounds chain
/// and the Q5 cross-check are built on.
func readSelection(focus: FocusInfo, allowText: Bool, allowStructure: Bool, timings: Timings) -> SelectionRead {
    var read = SelectionRead()

    if let focused = focus.element {
        if allowStructure {
            let rangeResult = timings.measure("AXSelectedTextRange") {
                AXKit.range(focused, AXName.selectedTextRange)
            }
            read.range = rangeResult.0
            read.rangeError = rangeResult.1
        }
        guard allowText else { return read }
        let textResult = timings.measure("AXSelectedText") { AXKit.string(focused, AXName.selectedText) }
        read.selectedText = textResult.0
        read.selectedTextError = textResult.1
    } else {
        guard allowText else { return read }
    }

    // The web area when one was found, otherwise the focused element itself:
    // one extra call in a native app (attributeUnsupported, recorded as such)
    // and the difference between evidence and a false negative in a browser. A
    // web area found by the window descent is asked even when the app reports
    // no focused element at all — the state a Chromium browser is in before its
    // tree is built.
    guard let markerTarget = focus.webArea ?? focus.element else { return read }
    read.markerTarget = markerTarget
    read.markerTargetIsFocusedElement = focus.webArea == nil
    let markerResult = timings.measure("AXSelectedTextMarkerRange") {
        AXKit.copy(markerTarget, AXName.selectedTextMarkerRange)
    }
    read.markerRangeValue = markerResult.value
    read.markerRangeError = markerResult.error
    if let markerRange = markerResult.value {
        let stringResult = timings.measure("AXStringForTextMarkerRange") {
            AXKit.parameterized(markerTarget, AXName.stringForTextMarkerRange, markerRange)
        }
        read.markerText = stringResult.value as? String
        read.markerStringError = stringResult.error
    }
    return read
}

struct BoundsRead {
    var forRange: CGRect?
    var forRangeError: AXError?
    var forMarkerRange: CGRect?
    var forMarkerRangeError: AXError?
    var elementFrame: CGRect?
    /// Frame of the app's focused window. Last step of the anchor chain in
    /// PLAN §4.6 step 7 ("centre of the front window"); measured so that an app
    /// which refuses selection bounds (APP-COMPAT Q6 predicts Slack) still says
    /// whether the fallback the app will actually use is available.
    var windowFrame: CGRect?
    /// True when the TEXT was read through the marker chain. The bounds source
    /// then follows the read strategy instead of preferring AXBoundsForRange:
    /// in a Chromium or WebKit web area the focused element can still answer
    /// AXSelectedTextRange with a stale or collapsed {0,0}, and the caret rect
    /// AXBoundsForRange returns for it is `looksUsable` by design (a caret is a
    /// legitimate anchor) — so without this the matrix would record
    /// AXBoundsForRange for the one app class whose selection rectangle comes
    /// from AXBoundsForTextMarkerRange (PLAN §2.3, APP-COMPAT Q7).
    var textCameFromMarkers = false

    var source: BoundsSource {
        if textCameFromMarkers {
            if let rect = forMarkerRange, looksUsable(rect) { return .boundsForTextMarkerRange }
            if let rect = forRange, looksUsable(rect) { return .boundsForRange }
        } else {
            if let rect = forRange, looksUsable(rect) { return .boundsForRange }
            if let rect = forMarkerRange, looksUsable(rect) { return .boundsForTextMarkerRange }
        }
        if let rect = elementFrame, looksUsable(rect) { return .elementFrame }
        if let rect = windowFrame, looksUsable(rect) { return .windowFrame }
        return .none
    }

    /// The largest edge difference between the two selection rects when both
    /// answered, in points. A disagreement of more than a few points is the
    /// Q6/Q7 evidence: the two APIs are describing different selections.
    var rangeVersusMarkerDelta: CGFloat? {
        guard let a = forRange, let b = forMarkerRange, looksUsable(a), looksUsable(b) else { return nil }
        return max(abs(a.origin.x - b.origin.x), abs(a.origin.y - b.origin.y),
                   abs(a.width - b.width), abs(a.height - b.height))
    }

    var rect: CGRect? {
        switch source {
        case .boundsForRange: return forRange
        case .boundsForTextMarkerRange: return forMarkerRange
        case .elementFrame: return elementFrame
        case .windowFrame: return windowFrame
        case .none: return nil
        }
    }
}

func readBounds(target: Target, focus: FocusInfo, timeout: Float, selection: SelectionRead,
                timings: Timings) -> BoundsRead
{
    var bounds = BoundsRead()

    let windowResult = timings.measure("AXFocusedWindow (app)") {
        AXKit.element(target.element, kAXFocusedWindowAttribute)
    }
    if let window = windowResult.0 {
        AXKit.setTimeout(window, timeout)
        let originResult = timings.measure("AXPosition (window)") { AXKit.copy(window, AXName.position) }
        let sizeResult = timings.measure("AXSize (window)") { AXKit.copy(window, AXName.size) }
        if let origin = AXKit.point(from: originResult.value), let size = AXKit.size(from: sizeResult.value) {
            bounds.windowFrame = CGRect(origin: origin, size: size)
        }
    }

    bounds.textCameFromMarkers = selection.strategy == .textMarkers

    // Asked of whatever the marker chain was read from, which can be a web area
    // found by the window descent while the app reports no focused element.
    if let markerTarget = selection.markerTarget, let markerRange = selection.markerRangeValue {
        let result = timings.measure("AXBoundsForTextMarkerRange") {
            AXKit.parameterized(markerTarget, AXName.boundsForTextMarkerRange, markerRange)
        }
        bounds.forMarkerRange = AXKit.rect(from: result.value)
        bounds.forMarkerRangeError = result.error
    }

    guard let focused = focus.element else { return bounds }

    // No range means the guards refused to read one (secure input or a secure
    // field): the rectangle of the selected characters is a measurement of
    // those characters, so it is not taken either. The element and window
    // frames below are structure and stay.
    //
    // The second condition is the web-area case: AXSelectedText returned
    // nothing while the marker chain has a range, so the selection is not the
    // one AXSelectedTextRange describes and AXBoundsForRange would return a
    // caret or stale rect that the matrix must not record as the bounds source.
    let selectedTextIsEmpty = (selection.selectedText ?? "").isEmpty
    if let range = selection.range, let rangeValue = AXKit.rangeValue(range),
       !(selectedTextIsEmpty && selection.markerRangeValue != nil)
    {
        let result = timings.measure("AXBoundsForRange") {
            AXKit.parameterized(focused, AXName.boundsForRange, rangeValue)
        }
        bounds.forRange = AXKit.rect(from: result.value)
        bounds.forRangeError = result.error
    }

    let positionResult = timings.measure("AXPosition") { AXKit.copy(focused, AXName.position) }
    let sizeResult = timings.measure("AXSize") { AXKit.copy(focused, AXName.size) }
    if let origin = AXKit.point(from: positionResult.value), let size = AXKit.size(from: sizeResult.value) {
        bounds.elementFrame = CGRect(origin: origin, size: size)
    }
    return bounds
}

struct Editability {
    let settable: Bool
    let settableError: AXError
    let roleSaysEditable: Bool
    let editableAncestor: Bool

    var detection: String {
        if settable { return "settable" }
        if roleSaysEditable { return "role" }
        if editableAncestor { return "web hints" }
        return "unreliable"
    }

    var isEditable: Bool { settable || roleSaysEditable || editableAncestor }
}

func readEditability(focus: FocusInfo, timings: Timings) -> Editability {
    guard let focused = focus.element else {
        return Editability(settable: false, settableError: AXError.invalidUIElement,
                           roleSaysEditable: false, editableAncestor: false)
    }
    let settableResult = timings.measure("IsAttributeSettable(AXSelectedText)") {
        AXKit.settable(focused, AXName.selectedText)
    }
    let editableRoles: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox", "AXSearchField"]
    let ancestorResult = timings.measure("AXEditableAncestor") { AXKit.copy(focused, AXName.editableAncestor) }
    return Editability(settable: settableResult.0,
                       settableError: settableResult.1,
                       roleSaysEditable: editableRoles.contains(focus.role) || editableRoles.contains(focus.subrole),
                       editableAncestor: ancestorResult.error == AXError.success && ancestorResult.value != nil)
}

func classifyMode(editable: Bool, hasSelection: Bool) -> String {
    switch (editable, hasSelection) {
    case (true, true): return "Edit (⏎ Replace)"
    case (false, true): return "Read (⏎ Copy)"
    case (true, false): return "Compose (⏎ Insert at caret)"
    case (false, false): return "Ask (⏎ Copy)"
    }
}

// MARK: - Preparation attributes

struct PreparationState {
    let enhanced: Bool?
    let enhancedError: AXError
    let manual: Bool?
    let manualError: AXError

    /// The APP-COMPAT §3 `AX prep` cell, derived from a READ — which is only
    /// trustworthy when the attribute answers. Electron's AXManualAccessibility
    /// is write-only (`attributeUnsupported` on read) and Chromium is not
    /// guaranteed to implement the AXEnhancedUserInterface getter, so for
    /// exactly the two app classes that need preparation a read can report
    /// nothing while the attribute is set. Those cases say so instead of
    /// claiming `none`; `row --prepared …` is how the operator states what they
    /// actually set.
    var summary: String {
        if enhanced == true { return "AXEnhancedUserInterface (+?s)" }
        if manual == true { return "AXManualAccessibility" }
        if !readable { return "unreadable — state it with --prepared none|manual|enhanced" }
        return "none"
    }

    /// False when neither attribute answered, so a `false`/absent read says
    /// nothing about what is set on the app.
    var readable: Bool { enhanced != nil || manual != nil }
}

func readPreparation(target: Target, timings: Timings) -> PreparationState {
    let enhanced = timings.measure("read AXEnhancedUserInterface") {
        AXKit.bool(target.element, AXName.enhancedUserInterface)
    }
    let manual = timings.measure("read AXManualAccessibility") {
        AXKit.bool(target.element, AXName.manualAccessibility)
    }
    return PreparationState(enhanced: enhanced.0, enhancedError: enhanced.1,
                            manual: manual.0, manualError: manual.1)
}

// MARK: - Argument parsing

/// The tool reports its own failures as text; this is the smallest thing that
/// lets those messages travel in a Result.
struct SpikeError: Error, CustomStringConvertible {
    let description: String
    init(_ description: String) { self.description = description }
}

struct Args {
    var command: String = ""
    var flags: [String: String] = [:]
    var booleans: Set<String> = []
    var excludes: [String] = []

    func string(_ name: String) -> String? { flags[name] }

    func double(_ name: String, default value: Double) -> Double {
        guard let raw = flags[name] else { return value }
        return Double(raw) ?? value
    }

    func int(_ name: String) -> Int? {
        guard let raw = flags[name] else { return nil }
        return Int(raw)
    }

    func has(_ name: String) -> Bool { booleans.contains(name) }

    var full: Bool { has("full") }
    /// Clamped so that a typo cannot leave an app with a 0 s ("use the system
    /// default") or a minute-long per-element timeout.
    var timeout: Float {
        Float(min(5.0, max(0.05, double("timeout", default: Double(Defaults.messagingTimeout)))))
    }
}

let booleanFlags: Set<String> = [
    "full", "help", "verbose", "codepoints", "range", "below", "off", "observer", "with-text", "insert",
]

/// Flags that take a value. Unknown names are rejected rather than ignored: a
/// silently dropped `--dely 3` would run a paste with no countdown.
let valueFlags: Set<String> = [
    "delay", "text", "app", "pid", "restore", "interval", "wait", "mode", "timeout", "exclude", "out", "surface",
    "prepared",
]

func parseArguments(_ argv: [String]) -> Result<Args, SpikeError> {
    var args = Args()
    var index = 0
    while index < argv.count {
        let token = argv[index]
        if token == "-h" || token == "--help" {
            args.booleans.insert("help")
            index += 1
            continue
        }
        if token.hasPrefix("--") {
            let body = String(token.dropFirst(2))
            if let equals = body.firstIndex(of: "=") {
                let name = String(body[body.startIndex ..< equals])
                let value = String(body[body.index(after: equals)...])
                guard valueFlags.contains(name) else { return .failure(SpikeError("unknown flag --\(name)")) }
                if name == "exclude" { args.excludes.append(value) } else { args.flags[name] = value }
                index += 1
                continue
            }
            if booleanFlags.contains(body) {
                args.booleans.insert(body)
                index += 1
                continue
            }
            guard valueFlags.contains(body) else { return .failure(SpikeError("unknown flag --\(body)")) }
            guard index + 1 < argv.count else { return .failure(SpikeError("flag --\(body) needs a value")) }
            let value = argv[index + 1]
            if body == "exclude" { args.excludes.append(value) } else { args.flags[body] = value }
            index += 2
            continue
        }
        if token.hasPrefix("-"), token.count > 1 {
            return .failure(SpikeError("unknown option \(token) (this tool only takes --long flags)"))
        }
        if args.command.isEmpty {
            args.command = token
            index += 1
            continue
        }
        return .failure(SpikeError("unexpected argument \(token)"))
    }
    return .success(args)
}

func resolveTarget(_ args: Args) -> Result<Target, SpikeError> {
    if let pidString = args.string("pid") {
        guard let pidValue = Int32(pidString) else { return .failure(SpikeError("--pid must be a number")) }
        guard let target = targetByPID(pidValue, timeout: args.timeout) else {
            return .failure(SpikeError("no running application with pid \(pidValue)"))
        }
        return .success(target)
    }
    if let name = args.string("app") {
        guard let target = namedTarget(name, timeout: args.timeout) else {
            // Said in full because the likeliest cause is passing a matrix
            // label from APP-COMPAT §3 ("Gmail in Chrome") as if --app were a
            // free-text label. It is not: it selects the app that is read.
            return .failure(SpikeError(
                "no running application matches --app \"\(name)\". It must be a bundle id, an exact "
                    + "application name, or a substring of one (\"Google Chrome\", \"Slack\", \"Code\") — the "
                    + "matrix labels of APP-COMPAT §3 are not application names. For `row`, run with the app "
                    + "frontmost and no --app, then edit the first cell to the matrix label by hand."))
        }
        return .success(target)
    }
    guard let target = frontmostTargetLive(timeout: args.timeout) else {
        return .failure(SpikeError("could not determine the frontmost application"))
    }
    return .success(target)
}

func countdown(_ seconds: Double, label: String) {
    guard seconds > 0 else { return }
    out("Waiting \(String(format: "%.0f", seconds)) s — \(label)")
    var remaining = seconds
    while remaining > 0, spikeInterrupted == 0 {
        out("  … \(Int(ceil(remaining)))")
        let step = min(1.0, remaining)
        usleep(useconds_t(step * 1_000_000))
        remaining -= step
    }
    out("")
}

// MARK: - doctor

func commandDoctor(_ args: Args) -> Int32 {
    section("environment")
    let info = ProcessInfo.processInfo
    field("macOS", info.operatingSystemVersionString)
    field("spike pid", "\(getpid())")
    if let host = hostApplication() {
        field("host application", "\(host.localizedName ?? "(unnamed)") (\(host.bundleIdentifier ?? "-"))")
        field("host bundle path", host.bundleURL?.path ?? "(unknown)")
    } else {
        field("host application", "could not be identified from the process tree")
        warnHostUnknown()
        warn("Until then `paste`, `insert` and `replace` refuse to run, and reads print the same warning:")
        warn("with no host to compare against, nothing stops this spike from reading or typing into its own")
        warn("terminal window (header rule 8).")
    }
    if let front = NSWorkspace.shared.frontmostApplication {
        field("frontmost (NSWorkspace)", "\(front.localizedName ?? "(unnamed)") (\(front.bundleIdentifier ?? "-"))")
    }
    // Printed side by side on purpose: when these disagree, NSWorkspace is
    // reporting a launch-time value and anything trusting it is reading the
    // wrong application (see liveFrontmostPID).
    if let resolved = liveFrontmost(), let live = NSRunningApplication(processIdentifier: resolved.pid) {
        field("frontmost (resolved)", "\(live.localizedName ?? "(unnamed)") (\(live.bundleIdentifier ?? "-"))")
        field("  answered by", resolved.route.rawValue)
    } else {
        field("frontmost (resolved)", "could not be determined by any route")
    }

    section("permission")
    let trusted = AXIsProcessTrusted()
    field("AXIsProcessTrusted", trusted ? "yes" : "NO")
    field("IsSecureEventInputEnabled", IsSecureEventInputEnabled() ? "YES — reads are refused" : "no")
    field("messaging timeout in use", "\(args.timeout) s per element (never system-wide)")

    section("exclusion list")
    field("built in", Defaults.excludedBundleIDs.sorted().joined(separator: ", "))
    field("added with --exclude", args.excludes.isEmpty ? "(none)" : args.excludes.joined(separator: ", "))

    if !trusted {
        out("")
        out(accessibilityInstructions())
        return 2
    }
    out("")
    note("Accessibility is granted. Select text in the target app, then run `probe --delay 3`.")
    return 0
}

// MARK: - probe

struct ProbeResult {
    let target: Target
    let kind: String
    let kindEvidence: String
    let preparation: PreparationState
    let guards: Guards
    let focus: FocusInfo
    let selection: SelectionRead
    let bounds: BoundsRead
    let editability: Editability
}

func runProbe(_ args: Args, timings: Timings) -> Result<ProbeResult, SpikeError> {
    let targetResult = resolveTarget(args)
    guard case let .success(target) = targetResult else {
        if case let .failure(message) = targetResult { return .failure(message) }
        return .failure(SpikeError("unreachable"))
    }
    let kind = inferKind(target)
    let preparation = readPreparation(target: target, timings: timings)
    let focus = readFocus(target: target, timeout: args.timeout, timings: timings)
    let guards = evaluateGuards(target: target, role: focus.role, subrole: focus.subrole,
                                extraExclusions: args.excludes)
    let selection = readSelection(focus: focus, allowText: guards.canReadText,
                                  allowStructure: guards.canReadStructure, timings: timings)
    let bounds = readBounds(target: target, focus: focus, timeout: args.timeout,
                            selection: selection, timings: timings)
    let editability = readEditability(focus: focus, timings: timings)
    return .success(ProbeResult(target: target, kind: kind.kind, kindEvidence: kind.evidence,
                                preparation: preparation, guards: guards, focus: focus,
                                selection: selection, bounds: bounds, editability: editability))
}

func printProbe(_ result: ProbeResult, args: Args, timings: Timings) {
    let target = result.target

    section("target")
    field("app", target.name)
    field("bundle id", target.bundleID)
    field("pid", "\(target.pid)")
    field("kind (inferred)", result.kind)
    field("kind evidence", result.kindEvidence)
    field("messaging timeout", "\(args.timeout) s (app element + focused element)")

    section("preparation already set on this app")
    let preparation = result.preparation
    field(AXName.enhancedUserInterface,
          preparation.enhanced.map { $0 ? "true" : "false" } ?? axName(preparation.enhancedError))
    field(AXName.manualAccessibility,
          preparation.manual.map { $0 ? "true" : "false" } ?? axName(preparation.manualError))
    note("Electron usually reports AXManualAccessibility as attributeUnsupported on read: it is write-only.")
    if !preparation.readable {
        note("Neither attribute answered, so this section cannot tell you what is set. If you prepared this app,")
        note("state it on the `row` command with --prepared manual|enhanced; the matrix cell comes from that.")
    }

    section("guards")
    field("IsSecureEventInputEnabled", result.guards.secureInput ? "YES" : "no")
    field("secure text field", result.guards.secureField ? "YES" : "no")
    field("excluded app", result.guards.excluded ? "YES — \(result.guards.excludedBecause)" : "no")
    field("host terminal is frontmost",
          result.guards.hostUnknown ? "UNKNOWN — the host terminal could not be identified"
              : (result.guards.hostIsFrontmost ? "YES" : "no"))
    if !result.guards.canReadText {
        warn("text was NOT read: \(result.guards.reason)")
    }
    if result.guards.hostUnknown {
        warnHostUnknown()
        warn("This report may therefore be a reading of the terminal's own window. Check the app name above.")
    }
    if result.guards.hostIsFrontmost {
        warn("the frontmost app is the terminal running this spike — use --delay to switch to the target app first,")
        warn("or name the app with --app \"<name>\". A terminal window holds command lines and this tool's own output.")
    }

    section("focused element")
    if result.focus.element == nil {
        field("AXFocusedUIElement", axName(result.focus.focusError))
        warn("no focused element: the app exposes nothing to read. For Chromium run `enhance` first, for Electron `manual`.")
    } else {
        field("role", result.focus.role)
        field("subrole", result.focus.subrole)
        field("role description", result.focus.roleDescription)
        field("editable (settable)", result.editability.settable ? "yes" : "no")
        field("settable call result", axName(result.editability.settableError))
        field("role says editable", result.editability.roleSaysEditable ? "yes" : "no")
        field("AXEditableAncestor", result.editability.editableAncestor ? "present" : "absent")
        field("editable detection", result.editability.detection)
        let hasSelection = !(result.selection.text ?? "").isEmpty
        field("mode it would be", classifyMode(editable: result.editability.isEditable, hasSelection: hasSelection))
    }

    section("selection")
    let selection = result.selection
    field("AXSelectedText", selection.selectedText.map { lengths($0) } ?? axState(selection.selectedTextError))
    if selection.markerTarget != nil {
        let askedOf: String
        if selection.markerTargetIsFocusedElement {
            askedOf = "the focused element (no web area was found)"
        } else if result.focus.webAreaSearch == .windowDescent {
            askedOf = "the web area found by descending from the focused window"
        } else if result.focus.webAreaDepth == 0 {
            askedOf = "the focused element, which is itself the web area"
        } else {
            askedOf = "the web area, \(result.focus.webAreaDepth) level(s) above the focused element"
        }
        field("marker chain asked of", askedOf)
        field("AXSelectedTextMarkerRange",
              selection.markerRangeValue != nil ? "present" : axState(selection.markerRangeError))
        field("AXStringForTextMarkerRange",
              selection.markerText.map { lengths($0) } ?? axState(selection.markerStringError))
        if selection.markerTargetIsFocusedElement, selection.markerRangeValue == nil,
           result.focus.focusLooksOutsidePage
        {
            warn("INCONCLUSIVE for the marker chain: no web area was found AND focus is not in a page "
                + "(role \(result.focus.role)).")
            warn("This is not evidence that the app lacks the chain — click inside the page and re-probe, and")
            warn("for a Chromium browser run `enhance` first (PLAN §2.3, APP-COMPAT Q7).")
        }
    } else if result.focus.webAreaCapHit {
        field("text markers", "NOT attempted — the ancestor walk hit its \(Defaults.ancestorWalkCap)-level limit")
        warn("The web area was not reached, so this is NOT evidence that the app has none. Record it as inconclusive")
        warn("and say so in the §5 note: the text-marker chain is the only one that works in Chromium/WebKit (Q7).")
    } else {
        let why = result.guards.canReadText ? "there is no focused element" : "the guards refused the read"
        field("text markers", "NOT attempted — \(why)")
    }
    field("chosen strategy", selection.strategy.rawValue)
    if !result.guards.canReadStructure {
        // The length of a selection is a measurement of the selected text, and
        // so is the rectangle it occupies (header rules 2 and 7). Neither is
        // read when secure input is on or the field is a secure one — this line
        // reports a call that was never made, not one that failed.
        field("AXSelectedTextRange", "[withheld — \(result.guards.reason)]")
    } else if let range = selection.range {
        field("AXSelectedTextRange", "\(fmt(range))  [UTF-16 offsets]")
    } else {
        field("AXSelectedTextRange", axState(selection.rangeError))
    }

    if let text = selection.text, !text.isEmpty {
        let stats = TextStats(text)
        let shown = renderText(text, limit: Defaults.textPreview, full: args.full)
        field("text", "\"\(shown)\"")
        if !args.full, stats.characters > Defaults.textPreview {
            note("showing \(Defaults.textPreview) of \(stats.characters) characters; pass --full for all of it")
        }
        field("stats", stats.line)
        if stats.objectReplacements > 0 {
            note("U+FFFC present: the app flattened inline chips (APP-COMPAT Q4)")
        }
        if args.has("codepoints") {
            printCodepoints(text, full: args.full)
        }
        if args.has("range") {
            crossCheckRange(focus: result.focus, selection: selection, text: text, timings: timings)
        }
    } else if result.guards.canReadText {
        field("text", "(nothing selected, or no strategy returned text)")
        note("An empty read here is a result. Record it: it is the evidence for APP-COMPAT Q1/Q3/Q7.")
    } else {
        field("text", "[withheld — \(result.guards.reason)]")
    }

    section("bounds")
    let bounds = result.bounds
    if !result.guards.canReadStructure {
        field("AXBoundsForRange", "[withheld — \(result.guards.reason)]")
    } else if bounds.forRange == nil, bounds.forRangeError == nil, selection.range != nil,
              selection.markerRangeValue != nil, (selection.selectedText ?? "").isEmpty
    {
        field("AXBoundsForRange", "not attempted — AXSelectedText returned nothing while the marker chain "
            + "has a range, so this rect would describe a different (stale or collapsed) selection")
    } else {
        printRect("AXBoundsForRange", bounds.forRange, error: bounds.forRangeError)
    }
    printRect("AXBoundsForTextMarkerRange", bounds.forMarkerRange, error: bounds.forMarkerRangeError)
    if let delta = bounds.rangeVersusMarkerDelta, delta > 4 {
        warn("The two selection rects disagree by \(String(format: "%.1f", delta)) pt on at least one edge.")
        warn("They are describing different selections — that disagreement is the evidence for Q6/Q7; record")
        warn("both rects in the §5 note, not just the chosen source.")
    }
    printRect("element frame", bounds.elementFrame, error: AXError.success,
              missing: "AXPosition/AXSize did not answer (or there is no focused element)")
    printRect("front window frame", bounds.windowFrame, error: AXError.success,
              missing: "no focused window, or AXPosition/AXSize did not answer on it")
    field("chosen bounds source", bounds.source.rawValue)
    if bounds.source == .windowFrame {
        note("No selection or element bounds: this is the last step of the anchor chain (PLAN §4.6 step 7) and the")
        note("app would use the CENTRE of this rect. On the gesture path it would use the mouse-up point instead,")
        note("which this spike does not record — write `mouse point` in the cell if that is the path you tested.")
    }
    if bounds.source == .none {
        note("No AX bounds at all, not even a window frame: the app would anchor the spark at the mouse-up point")
        note("(PLAN §4.6 step 7).")
    }

    section("web area")
    field("search", result.focus.webAreaSearch.rawValue)
    if result.focus.descentSkipped {
        note("The downward search from the focused window was not run in this command (`watch` polls).")
    } else if result.focus.descentVisited > 0 {
        field("window descent visited", "\(result.focus.descentVisited) element(s)"
            + (result.focus.descentCapHit ? " — CAP HIT (Defaults.webAreaDescentCap)" : ""))
    }
    if let webArea = result.focus.webArea {
        let foundLine: String
        switch result.focus.webAreaSearch {
        case .windowDescent:
            foundLine = "yes, by descending from the focused window (focus itself is not in the page)"
        case .focusedElement:
            foundLine = "yes — the focused element is the web area"
        default:
            foundLine = "yes, \(result.focus.webAreaDepth) level(s) above the focused element"
        }
        field("found", foundLine)
        let names = timings.measure("AXAttributeNames (web area)") { AXKit.attributeNames(webArea).0 }
        let parameterized = timings.measure("AXParameterizedAttributeNames (web area)") {
            AXKit.parameterizedNames(webArea).0
        }
        field(AXName.selectedTextMarkerRange, names.contains(AXName.selectedTextMarkerRange) ? "present" : "absent")
        field(AXName.stringForTextMarkerRange,
              parameterized.contains(AXName.stringForTextMarkerRange) ? "present" : "absent")
        field(AXName.boundsForTextMarkerRange,
              parameterized.contains(AXName.boundsForTextMarkerRange) ? "present" : "absent")
        field(AXName.attributedStringForTextMarkerRange,
              parameterized.contains(AXName.attributedStringForTextMarkerRange) ? "present" : "absent")
        if args.has("verbose") {
            field("all attributes", names.sorted().joined(separator: ", "))
            field("all parameterized", parameterized.sorted().joined(separator: ", "))
        }
    } else if result.focus.webAreaCapHit {
        field("found", "INCONCLUSIVE — the ancestor walk hit its \(Defaults.ancestorWalkCap)-level limit "
            + "after \(result.focus.webAreaLevelsWalked) level(s)")
        warn("The web area was not reached. Do not record this as \"no web area\": re-run with a deeper cap")
        warn("(raise Defaults.ancestorWalkCap) before concluding anything about this app.")
    } else if result.focus.descentCapHit {
        field("found", "INCONCLUSIVE — the descent from the focused window stopped at its "
            + "\(Defaults.webAreaDescentCap)-element limit")
        warn("The page may be deeper or wider than the cap. Do not record this as \"no web area\": raise")
        warn("Defaults.webAreaDescentCap, or click inside the page so the upward walk can find it.")
    } else if result.focus.focusLooksOutsidePage {
        // Same failure mode as the capped walk, so it gets the same wording.
        // Chrome and Safari hand out a browser-chrome element or the AXWindow
        // as AXFocusedUIElement whenever no page node holds keyboard focus, and
        // a Chromium tree that has not finished building answers nothing at all
        // — none of which says the app has no web area (PLAN §2.3).
        let detail = result.focus.element == nil ? "there is no focused element" : "role \(result.focus.role)"
        field("found", "INCONCLUSIVE — focus is not in a page (\(detail)); "
            + "\(result.focus.webAreaLevelsWalked) ancestor(s) walked, "
            + "\(result.focus.descentVisited) element(s) descended")
        warn("Do not record this as \"no web area\" and do not let `row` write `none` into the matrix from it:")
        warn("click INSIDE the page, re-probe, and for a Chromium browser run `enhance` first and give it ~2 s")
        warn("(PLAN §2.3, §4.6 step 2; APP-COMPAT Q1/Q7).")
        note("In an app with no web content at all (a native AppKit app), `not applicable` is the right cell —")
        note("but say which it is from the app's kind above, not from this line.")
    } else {
        field("found", "no, after walking \(result.focus.webAreaLevelsWalked) ancestor(s) to the top of the tree "
            + "and descending \(result.focus.descentVisited) element(s) from the focused window")
    }

    if args.has("verbose"), let focused = result.focus.element {
        section("focused element attributes")
        let names = AXKit.attributeNames(focused).0
        field("attributes", names.sorted().joined(separator: ", "))
        field("parameterized", AXKit.parameterizedNames(focused).0.sorted().joined(separator: ", "))
    }
}

func printRect(_ label: String, _ rect: CGRect?, error: AXError?, missing: String? = nil) {
    guard let rect else {
        field(label, missing ?? axState(error))
        return
    }
    var line = "\(fmt(rect)) [AX, top-left origin]"
    if let flipped = flippedToAppKit(rect) {
        line += "  →  AppKit \(fmt(flipped))"
    }
    if looksLikeCaret(rect) { line += "  [caret — zero width, usable]" }
    if !looksUsable(rect) { line += "  (unusable)" }
    field(label, line)
}

func printCodepoints(_ text: String, full: Bool) {
    section("codepoints (APP-COMPAT Q4)")
    var shown = 0
    var line = ""
    for scalar in text.unicodeScalars {
        if !full, shown >= 80 {
            line += "…"
            break
        }
        line += String(format: "U+%04X ", scalar.value)
        shown += 1
        if shown % 8 == 0 {
            out("  \(line)")
            line = ""
        }
    }
    if !line.isEmpty { out("  \(line)") }
}

/// APP-COMPAT Q5: Electron's AXSelectedTextRange is reported to be off by one.
/// Fetching the string for the reported range and for the range shifted by ±1
/// says whether that is true in this app.
func crossCheckRange(focus: FocusInfo, selection: SelectionRead, text: String, timings: Timings) {
    section("range cross-check (APP-COMPAT Q5)")
    guard let focused = focus.element else {
        field("result", "no focused element")
        return
    }
    guard let range = selection.range else {
        field("result", "no AXSelectedTextRange to check")
        return
    }
    for offset in [0, -1, 1] {
        let shifted = CFRange(location: range.location + offset, length: range.length)
        guard shifted.location >= 0, let value = AXKit.rangeValue(shifted) else { continue }
        let result = timings.measure("AXStringForRange (offset \(offset))") {
            AXKit.parameterized(focused, AXName.stringForRange, value)
        }
        guard let fetched = result.value as? String else {
            field("offset \(offset)", axName(result.error))
            continue
        }
        field("offset \(offset)", fetched == text ? "MATCHES the selection" : "differs (\(fetched.count) chars)")
    }
    note("A match only at offset -1 or +1 confirms Q5 for this app.")
}

func commandProbe(_ args: Args) -> Int32 {
    requireTrust()
    countdown(args.double("delay", default: 0), label: "switch to the app whose selection you want to probe")
    let timings = Timings()
    switch runProbe(args, timings: timings) {
    case let .failure(message):
        out("error: \(message)")
        return 4
    case let .success(result):
        printProbe(result, args: args, timings: timings)
        timings.report()
        out("")
        if !result.guards.canReadText { return 3 }
        return result.focus.element == nil ? 4 : 0
    }
}

// MARK: - watch

func commandWatch(_ args: Args) -> Int32 {
    requireTrust()
    installInterruptHandlers()
    if args.has("observer") {
        warn("--observer is not implemented: this spike polls. AXObserver reliability (APP-COMPAT Q9) is measured")
        warn("by the event-based SelectionObserver in M2, which needs a run loop and an app bundle.")
    }
    if hostApplication() == nil {
        warnHostUnknown()
        warn("`watch` will therefore also report selections made in this terminal window.")
    }
    let interval = args.double("interval", default: Defaults.watchInterval)
    countdown(args.double("delay", default: 0), label: "switch to the app you want to watch")
    // The handlers above turn Ctrl-C into a flag, and `countdown` returns
    // normally when it is set. Without this check an interrupt during the
    // countdown would fall through into the poll loop.
    if spikeInterrupted != 0 {
        out("interrupted during the countdown — nothing was watched")
        return 130
    }
    out("Watching every \(String(format: "%.2f", interval)) s. Select text in any app; Ctrl-C stops and prints a summary.")
    out("Columns: time · app · role · editable · strategy · chars · bounds source · text")
    if !args.has("with-text") {
        note("Selections are summarised, not printed. `watch` runs while you work normally, so anything you select")
        note("meanwhile would otherwise be echoed here. Pass --with-text on a scratch surface if you need the text.")
    }
    out("")

    var cachedTargets: [pid_t: Target] = [:]
    var lastSignature = ""
    var changes = 0
    var strategyCounts: [String: Int] = [:]
    var boundsCounts: [String: Int] = [:]
    var appCounts: [String: Int] = [:]
    let formatter = DateFormatter()
    formatter.dateFormat = "HH:mm:ss.SSS"

    while spikeInterrupted == 0 {
        autoreleasepool {
            guard let live = frontmostTargetLive(timeout: args.timeout) else { return }
            let pid = live.pid
            let target: Target
            if let cached = cachedTargets[pid] {
                target = cached
            } else {
                target = live
                cachedTargets[pid] = live
            }
            let timings = Timings()
            // descend: false — the downward web-area search may visit up to
            // Defaults.webAreaDescentCap elements, which is fine once in
            // `probe` and far too much twice a second here. A `watch` line that
            // says `none` for a browser is therefore not evidence about the
            // marker chain; `probe` is what answers Q7.
            let focus = readFocus(target: target, timeout: args.timeout, timings: timings, descend: false)
            let guards = evaluateGuards(target: target, role: focus.role, subrole: focus.subrole,
                                        extraExclusions: args.excludes)
            let selection = readSelection(focus: focus, allowText: guards.canReadText,
                                          allowStructure: guards.canReadStructure, timings: timings)
            let bounds = readBounds(target: target, focus: focus, timeout: args.timeout,
                                    selection: selection, timings: timings)
            let editability = readEditability(focus: focus, timings: timings)

            let text = selection.text ?? ""
            let rangeKey = selection.range.map { "\($0.location),\($0.length)" } ?? "-"
            let signature = "\(pid)|\(focus.role)|\(rangeKey)|\(text.hashValue)|\(guards.canReadText)"
            guard signature != lastSignature else { return }
            lastSignature = signature

            // The Spark column (APP-COMPAT §3) needs to know whether a
            // selection was readable and by which strategy — not what it said.
            // `watch` is the one command that runs while the user works
            // normally, so the literal text is opt-in (§4: never real content).
            let body: String
            if !guards.canReadText {
                body = "[withheld — \(guards.reason)]"
            } else if text.isEmpty {
                body = "(no selection)"
            } else if args.has("with-text") {
                body = "\"\(renderText(text, limit: Defaults.textPreview, full: args.full))\""
            } else {
                body = TextStats(text).line
            }
            if !text.isEmpty || !guards.canReadText {
                changes += 1
                strategyCounts[selection.strategy.rawValue, default: 0] += 1
                boundsCounts[bounds.source.rawValue, default: 0] += 1
                appCounts[target.name, default: 0] += 1
            }
            let slowest = timings.entries.max(by: { $0.seconds < $1.seconds })
            out("\(formatter.string(from: Date()))  \(target.name) · \(focus.role) · "
                + "\(editability.isEditable ? "editable" : "read-only") · \(selection.strategy.rawValue) · "
                + "\(text.count) chars · \(bounds.source.rawValue) · slowest \(ms(slowest?.seconds ?? 0))")
            out("    \(body)")
        }
        // Pump the run loop while waiting instead of sleeping straight through
        // it. The front-app lookup above no longer depends on NSWorkspace, but
        // keeping a run loop alive is what makes NSWorkspace, and any observer
        // added later, report current values rather than launch-time ones. The
        // floor sleep stops this spinning when there is no input source to
        // process. Clamped because usleep takes a 32-bit microsecond count.
        let waitUntil = Date().addingTimeInterval(min(60.0, max(0.05, interval)))
        while spikeInterrupted == 0 && Date() < waitUntil {
            RunLoop.current.run(mode: .default, before: waitUntil)
            usleep(10_000)
        }
    }

    section("watch summary")
    field("selection changes seen", "\(changes)")
    for (key, value) in strategyCounts.sorted(by: { $0.key < $1.key }) { field("strategy \(key)", "\(value)") }
    for (key, value) in boundsCounts.sorted(by: { $0.key < $1.key }) { field("bounds \(key)", "\(value)") }
    for (key, value) in appCounts.sorted(by: { $0.key < $1.key }) { field("app \(key)", "\(value)") }
    return 0
}

// MARK: - prepare / enhance / unenhance / manual

func setPreparation(_ args: Args, attribute: String, value: Bool) -> Int32 {
    requireTrust()
    countdown(args.double("delay", default: 0), label: "bring the app you want to prepare to the front")
    let targetResult = resolveTarget(args)
    guard case let .success(target) = targetResult else {
        if case let .failure(message) = targetResult { out("error: \(message)") }
        return 1
    }
    let timings = Timings()
    section("target")
    field("app", "\(target.name) (\(target.bundleID), pid \(target.pid))")
    field("attribute", attribute)
    field("value", value ? "true" : "false")
    // `enhance` / `manual` / `prepare` default to --delay 0 and to the
    // frontmost app, so the ordinary way to type them — from the terminal, with
    // no --app — resolves to the terminal itself. Writing the attribute there
    // leaves AXEnhancedUserInterface on a window the runbook's cleanup
    // (`unenhance --app "<the real app>"`) will never clear, with the
    // window-manager side effects of APP-COMPAT Q2. `replace` and `paste`
    // already refuse in this situation; this is the last write path that did
    // not. Naming the terminal explicitly still works, so preparing it on
    // purpose remains possible.
    let named = args.string("app") != nil || args.string("pid") != nil
    let host = hostApplication()
    if host == nil, !named {
        // The guard above cannot be evaluated at all, and the target here is
        // whatever is frontmost — which, with no --app/--pid and the default
        // --delay 0, is this terminal (header rule 8).
        warnHostUnknown()
        warn("refusing to write \(attribute) to \(target.name): with no host to compare against, this may be the")
        warn("terminal itself, and the attribute would stay set on it after the spike exits.")
        return 3
    }
    if host?.processIdentifier == target.pid {
        warn("This is the terminal running the spike, not the app you meant.")
        if !named {
            warn("refusing to write \(attribute) to it. Pass --app \"<name>\" or --pid N, or use --delay and")
            warn("switch to the target app during the countdown.")
            return 3
        }
        warn("Writing it anyway because you named this app explicitly.")
    }

    // Q2 asks whether the flag "can be cleared cleanly", which needs the
    // before-value on record. It also says who else may be affected: this is an
    // application-level attribute that VoiceOver and other assistive clients
    // set for their own purposes.
    let before = timings.measure("read \(attribute) (before)") { AXKit.bool(target.element, attribute) }
    field("previous value", before.0.map { $0 ? "true" : "false" } ?? axName(before.1))
    if !value, before.0 == true {
        warn("\(attribute) was ALREADY true on \(target.name) before this run. If another accessibility client")
        warn("(VoiceOver, a window manager, an earlier spike run) set it, clearing it affects that client until")
        warn("the app is restarted. Record the previous value in the §5 note (APP-COMPAT Q2).")
    }

    let error = timings.measure("set \(attribute)") {
        AXKit.set(target.element, attribute, (value ? kCFBooleanTrue : kCFBooleanFalse) as CFTypeRef)
    }
    section("result")
    field("AXUIElementSetAttributeValue", axName(error))

    // The cleanup instruction is printed HERE — the moment the attribute is
    // written — and not after the --wait countdown and the read-back. This
    // function installs no interrupt handler, so a Ctrl-C during `--wait 2`
    // (the wait the typical session uses) kills the process outright; printing
    // afterwards would leave AXEnhancedUserInterface set on another
    // application with no instruction on screen for clearing it (Q2).
    if attribute == AXName.enhancedUserInterface, value {
        warn("AXEnhancedUserInterface is now on for \(target.name). It has known side effects on window managers")
        warn("(APP-COMPAT Q2). Run `unenhance --app \"\(target.name)\"` when you are done measuring.")
        note("Chromium builds the full tree roughly 2 s later — probe with --delay 0/1/2/3 and record the")
        note("shortest delay that returns text (APP-COMPAT Q1).")
    }
    if attribute == AXName.manualAccessibility, value {
        warn("AXManualAccessibility was written to \(target.name) and stays set for that app's process, which")
        warn("keeps building its full accessibility tree until it quits. It is write-only in Electron, so `probe`")
        warn("cannot show it to you. Clear it with `manual --off --app \"\(target.name)\"` when you are done.")
        note("Because it is unreadable, `row` cannot infer the AX prep cell from it: pass --prepared manual.")
    }

    let wait = args.double("wait", default: 0)
    if wait > 0 {
        out("")
        countdown(wait, label: "letting the app build its accessibility tree")
    }
    let readBack = timings.measure("read back \(attribute)") { AXKit.bool(target.element, attribute) }
    field("read back", readBack.0.map { $0 ? "true" : "false" } ?? axName(readBack.1))
    if readBack.0 == nil, attribute == AXName.manualAccessibility {
        note("Electron's AXManualAccessibility is write-only; attributeUnsupported on read is expected.")
    }
    // The read-back is only evidence if something compares it with what was
    // requested. Without this, `unenhance` could print `success` and `read back
    // true` and still exit 0 — the "API reports success and nothing changed"
    // quirk (Q8), on the one attribute that stays set on another application
    // after this tool exits. Guarded on a non-nil read so Electron's write-only
    // AXManualAccessibility (attributeUnsupported on read) cannot trip it.
    var mismatch = false
    if let got = readBack.0, got != value {
        mismatch = true
        warn("\(attribute) is still \(got ? "true" : "false") on \(target.name): the write reported success but")
        warn("did not take. Clear it by hand or restart the app (APP-COMPAT Q2/Q8), and do not record this run")
        warn("as a successful preparation change.")
    }
    timings.report()

    out("")
    if error != AXError.success { return 4 }
    return mismatch ? 4 : 0
}

func commandPrepare(_ args: Args) -> Int32 {
    guard let mode = args.string("mode") else {
        out("error: prepare needs --mode none|manual|enhanced")
        return 1
    }
    switch mode {
    case "enhanced": return setPreparation(args, attribute: AXName.enhancedUserInterface, value: true)
    case "manual": return setPreparation(args, attribute: AXName.manualAccessibility, value: true)
    case "none":
        let first = setPreparation(args, attribute: AXName.enhancedUserInterface, value: false)
        out("")
        let second = setPreparation(args, attribute: AXName.manualAccessibility, value: false)
        return first == 0 ? second : first
    default:
        out("error: --mode must be none, manual or enhanced")
        return 1
    }
}

// MARK: - replace (axset)

func commandReplace(_ args: Args) -> Int32 {
    requireTrust()
    countdown(args.double("delay", default: 0), label: "select the text you want to overwrite in the target app")
    let text = args.string("text") ?? "GLINT-AXSET"
    let timings = Timings()

    let probeResult = runProbe(args, timings: timings)
    guard case let .success(probe) = probeResult else {
        if case let .failure(message) = probeResult { out("error: \(message)") }
        return 4
    }
    section("target")
    field("app", "\(probe.target.name) (\(probe.target.bundleID), pid \(probe.target.pid))")
    field("role / subrole", "\(probe.focus.role) / \(probe.focus.subrole)")
    field("settable", probe.editability.settable ? "yes" : "no")
    field("settable call result", axName(probe.editability.settableError))

    // The host check comes first because its message is the actionable one;
    // `canReadText` now covers it too (Guards), so the order is what decides
    // which explanation the operator sees.
    if probe.guards.hostIsFrontmost {
        warn("refusing to write: the frontmost app is the terminal running this spike. Use --delay.")
        return 3
    }
    let namedTargetGiven = args.string("app") != nil || args.string("pid") != nil
    if probe.guards.hostUnknown, !namedTargetGiven {
        warnHostUnknown()
        warn("refusing to write: with no --app/--pid and no host to compare against, nothing here can tell")
        warn("this terminal apart from the app you meant.")
        return 3
    }
    if !probe.guards.canReadText {
        warn("refusing to write: \(probe.guards.reason)")
        return 3
    }

    // An AX set into a BACKGROUND application overwrites a selection the
    // operator cannot see, in a window they are not looking at, and leaves them
    // to find it and undo it. `paste` cannot do this (it always acts on the
    // frontmost process, and re-checks). `replace` keeps --app/--pid targeting,
    // because docs/APP-COMPAT.md §7 documents those flags for every command,
    // but the resolved target must be the application actually in front when
    // the write happens. The check doubles as the guard against the front app
    // changing between the probe above and the set below.
    guard let frontPID = liveFrontmostPID() else {
        warn("refusing to write: the frontmost application could not be determined by any route, so there is")
        warn("no way to tell whether this write would land in a window you are looking at.")
        return 3
    }
    guard frontPID == probe.target.pid else {
        warn("refusing to write: \(probe.target.name) is not the frontmost application. An AX set into a")
        warn("background app overwrites a selection you cannot see. Re-run with --delay and switch to it")
        warn("during the countdown; `replace` and `paste` always act on the app in front.")
        return 3
    }

    guard let focused = probe.focus.element else {
        warn("no focused element to write to")
        return 4
    }

    // Verification reads lengths and a containment flag only — never the value
    // itself — because the whole field can be a private document (PLAN §3.3).
    let valueBefore = timings.measure("AXValue (before)") { AXKit.string(focused, AXName.value) }
    let selectedBefore = probe.selection.selectedText ?? ""

    section("write")
    field("text to write", "\"\(renderText(text, limit: Defaults.textPreview, full: args.full))\"")
    field("selection before", lengths(selectedBefore))
    field("field value before", valueBefore.0.map { lengths($0) } ?? axName(valueBefore.1))

    let setError = timings.measure("set AXSelectedText") {
        AXKit.set(focused, AXName.selectedText, text as CFTypeRef)
    }
    field("AXUIElementSetAttributeValue", axName(setError))

    // Give the app a beat to apply the change before reading back.
    usleep(150_000)

    let selectedAfter = timings.measure("AXSelectedText (after)") { AXKit.string(focused, AXName.selectedText) }
    let valueAfter = timings.measure("AXValue (after)") { AXKit.string(focused, AXName.value) }

    section("read-back")
    field("AXSelectedText after", selectedAfter.0.map { lengths($0) } ?? axName(selectedAfter.1))
    field("field value after", valueAfter.0.map { lengths($0) } ?? axName(valueAfter.1))

    var verdict = "INCONCLUSIVE"
    if let after = valueAfter.0 {
        // Counted against the BEFORE value, which was read at the top of this
        // command: containment alone would call a silently failed set
        // "CHANGED" whenever the field already held the sentinel (a second run,
        // or a first run whose undo was incomplete) — the exact Q8 failure this
        // command exists to detect.
        let gained = occurrences(of: text, in: after) > occurrences(of: text, in: valueBefore.0 ?? "")
        field("value contains the written text", after.contains(text) ? "yes" : "no")
        if let before = valueBefore.0 {
            field("value length change", "\(before.count) → \(after.count) chars")
            field("occurrences of the written text", "\(occurrences(of: text, in: before)) → "
                + "\(occurrences(of: text, in: after))")
            if occurrences(of: text, in: before) > 0 {
                warn("The field ALREADY contained \"\(text)\" before this run, so containment proves nothing.")
                warn("Undo the earlier write first, or pass a unique --text; the verdict below counts")
                warn("occurrences instead.")
            }
        } else {
            note("No before-value was readable, so the verdict counts against an empty string.")
        }
        verdict = gained ? "CHANGED (verified against the field value)" : "NOT CHANGED"
    } else if let after = selectedAfter.0 {
        // Some apps leave the written text selected, most collapse the caret
        // behind it, so an empty AXSelectedText is not evidence of failure.
        verdict = after == text ? "CHANGED (verified against AXSelectedText)" : "INCONCLUSIVE"
    }
    if setError != AXError.success { verdict = "FAILED (\(axName(setError)))" }

    section("verdict")
    field("result", verdict)
    if setError == AXError.success, verdict == "NOT CHANGED" {
        warn("The API reported success and nothing changed — APP-COMPAT Q8 confirmed for this app.")
        warn("ax-set must not be enabled for it; the app falls back to paste (PLAN §4.7).")
    }
    if verdict == "INCONCLUSIVE" {
        note("Neither AXValue nor AXSelectedText could confirm the write. Look at the screen and record what")
        note("you see; a web area usually has no AXValue at all.")
    }
    timings.report()
    out("")
    note("Press ⌘Z by hand in \(probe.target.name) to undo, and record whether one press was enough.")
    note("This spike never presses ⌘Z for you.")
    return setError == AXError.success ? 0 : 4
}

// MARK: - paste

/// Provides the pasted string lazily, so the spike can see WHEN the target app
/// reads the pasteboard. That receipt is what drives the restore in PLAN §4.7
/// and what tests APP-COMPAT Q10.
final class PasteboardPromise: NSObject, NSPasteboardTypeOwner {
    let text: String
    let start: DispatchTime
    private(set) var receipts: [(type: String, at: Double)] = []

    init(text: String, start: DispatchTime) {
        self.text = text
        self.start = start
    }

    var lastReceipt: Double? { receipts.last?.at }

    func pasteboard(_ sender: NSPasteboard, provideDataForType type: NSPasteboard.PasteboardType) {
        let elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000_000
        receipts.append((type.rawValue, elapsed))
        if type == .string {
            sender.setString(text, forType: .string)
        }
    }
}

struct PasteboardSnapshot {
    typealias Flavour = (type: String, data: Data)

    let changeCount: Int
    /// One ordered list of flavours per item, NOT a dictionary. The order of
    /// `NSPasteboardItem.types` is the preference order a reader sees, so a
    /// multi-flavour clipboard (RTF + string, a file promise + a URL) restored
    /// in a different order comes back preferring a different flavour than the
    /// user copied. A Swift dictionary has no order — and is reseeded every
    /// process — so storing the flavours in one would silently reorder them,
    /// while an equality check between two dictionaries could not see it
    /// (header rule 4: the snapshot is restored, not approximated).
    let items: [[Flavour]]
    let unreadableTypes: Int

    static func capture(_ pasteboard: NSPasteboard) -> PasteboardSnapshot {
        var items: [[Flavour]] = []
        var unreadable = 0
        for item in pasteboard.pasteboardItems ?? [] {
            var flavours: [Flavour] = []
            for type in item.types {
                if let data = item.data(forType: type) {
                    flavours.append((type.rawValue, data))
                } else {
                    unreadable += 1
                }
            }
            items.append(flavours)
        }
        return PasteboardSnapshot(changeCount: pasteboard.changeCount, items: items, unreadableTypes: unreadable)
    }

    var summary: String {
        let typeCount = items.reduce(0) { $0 + $1.count }
        let byteCount = items.reduce(0) { $0 + $1.reduce(0) { $0 + $1.data.count } }
        return "\(items.count) item(s), \(typeCount) type(s), \(byteCount) bytes"
    }

    var firstString: String? {
        guard let flavours = items.first else { return nil }
        for key in [NSPasteboard.PasteboardType.string.rawValue, "public.utf8-plain-text"] {
            if let data = flavours.first(where: { $0.type == key })?.data,
               let text = String(data: data, encoding: .utf8)
            {
                return text
            }
        }
        return nil
    }

    /// Same items, same flavours, in the same order, with the same bytes.
    func matches(_ other: PasteboardSnapshot) -> Bool {
        guard items.count == other.items.count else { return false }
        return zip(items, other.items).allSatisfy { mine, theirs in
            mine.map(\.type) == theirs.map(\.type) && mine.map(\.data) == theirs.map(\.data)
        }
    }
}

func postCommandV(to pid: pid_t) -> Bool {
    let source = CGEventSource(stateID: .combinedSessionState)
    guard let keyDown = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
          let keyUp = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
    else { return false }
    keyDown.flags = .maskCommand
    keyUp.flags = .maskCommand
    keyDown.postToPid(pid)
    keyUp.postToPid(pid)
    return true
}

func commandPaste(_ args: Args) -> Int32 {
    requireTrust()
    installInterruptHandlers()

    let text = args.string("text") ?? "GLINT-PASTE"
    let insert = args.has("insert") || args.command == "insert"
    let below = args.has("below")
    let restoreSpec = args.string("restore") ?? "receipt"
    var fixedDelay: Double?
    if restoreSpec.hasPrefix("fixed") {
        let digits = restoreSpec.drop { !$0.isNumber }.prefix { $0.isNumber || $0 == "." }
        guard let value = Double(digits) else {
            out("error: --restore fixed=Nms needs a number, e.g. --restore fixed=200ms")
            return 1
        }
        fixedDelay = restoreSpec.hasSuffix("ms") ? value / 1000 : value
    } else if restoreSpec != "receipt" {
        out("error: --restore must be `receipt` or `fixed=Nms`")
        return 1
    }

    countdown(args.double("delay", default: Defaults.pasteDelay),
              label: "bring the target app to the front and select the text to replace")

    // installInterruptHandlers() replaced SIGINT's default action above, so
    // Ctrl-C no longer terminates the process: it sets the flag, `countdown`
    // leaves its loop, and without this check execution would fall straight
    // through to the pasteboard write and the ⌘V — an interrupt would
    // ACCELERATE the paste instead of cancelling it. The countdown is exactly
    // the window in which someone changes their mind, and this is the one
    // command that writes into another application.
    if spikeInterrupted != 0 {
        out("interrupted during the countdown — nothing was written to the pasteboard and no ⌘V was posted")
        return 130
    }

    // The ⌘V is posted to whichever process is frontmost when the wait ends;
    // --app / --pid do not apply here (they would send keystrokes to a
    // background app, which routes them nowhere useful).
    guard let target = frontmostTargetLive(timeout: args.timeout) else {
        out("error: could not determine the frontmost application")
        return 4
    }
    let timings = Timings()
    // descend: false — this command never looks at the web area, and the
    // downward search would put up to Defaults.webAreaDescentCap AX calls
    // between the front-app check above and the one before the ⌘V.
    let focus = readFocus(target: target, timeout: args.timeout, timings: timings, descend: false)
    let guards = evaluateGuards(target: target, role: focus.role, subrole: focus.subrole,
                                extraExclusions: args.excludes)

    section("target")
    field("app", "\(target.name) (\(target.bundleID), pid \(target.pid))")
    field("role / subrole", "\(focus.role) / \(focus.subrole)")
    field("restore strategy", fixedDelay.map { "fixed \(Int($0 * 1000)) ms" } ?? "receipt-based")
    field("mode", insert ? (below ? "insert below the selection" : "insert at the caret") : "replace the selection")

    // Host check first: its message is the actionable one, and `canReadText`
    // now covers the same condition (Guards).
    if guards.hostIsFrontmost {
        warn("refusing to paste: the frontmost app is the terminal running this spike.")
        warn("Increase --delay and switch to the target app during the countdown.")
        return 3
    }
    // `paste` always acts on the frontmost process, so --app/--pid cannot be
    // used to name a target that is demonstrably not this terminal. With the
    // host unidentifiable there is nothing left to compare against, and header
    // rule 8 would be unenforced for the one command that posts a keystroke
    // into another process.
    if guards.hostUnknown {
        warnHostUnknown()
        warn("refusing to paste: `paste` and `insert` always act on the frontmost app, so there is no --app")
        warn("that can rule out this terminal. Re-run the spike directly from a terminal session (no tmux,")
        warn("screen, setsid or nohup) and try again.")
        return 3
    }
    if !guards.canReadText {
        warn("refusing to paste: \(guards.reason)")
        return 3
    }
    guard let focused = focus.element else {
        warn("no focused element: a ⌘V would land somewhere unpredictable. Refusing.")
        return 4
    }

    // Read BEFORE the write, so the read-back below can tell "this text was
    // just pasted" from "this text was already in the field". Lengths and
    // occurrence counts only — never the value itself (PLAN §3.3).
    let valueBefore = timings.measure("AXValue (before)") { AXKit.string(focused, AXName.value).0 }

    let pasteboard = NSPasteboard.general
    let snapshot = PasteboardSnapshot.capture(pasteboard)

    section("pasteboard before")
    field("change count", "\(snapshot.changeCount)")
    field("contents", snapshot.summary)
    if let existing = snapshot.firstString {
        field("sentinel check", existing == "GLINT-SENTINEL-1" ? "GLINT-SENTINEL-1 is on the clipboard" : "a string of \(existing.count) chars (not printed)")
    }

    // Refuse rather than warn: this command clears the pasteboard a few lines
    // down, and a type that could not be snapshotted cannot be put back. Rule 4
    // at the top of this file says the snapshot is restored on every exit path,
    // and a truncated clipboard is exactly what this tool must never cause.
    // Nothing has been written yet at this point, so returning here leaves the
    // pasteboard untouched.
    if snapshot.unreadableTypes > 0 {
        warn("\(snapshot.unreadableTypes) pasteboard type(s) are promised by their owner and could not be read,")
        warn("so they cannot be restored. Running the paste would destroy them. Copy a plain string instead")
        warn("(GLINT-SENTINEL-1, APP-COMPAT §7 step 2) and re-run.")
        return 3
    }

    // Everything below must restore the pasteboard, on every path.
    var restored = false
    var restoreFailed = false
    // Set the moment this command takes the pasteboard over. While it is false
    // there is nothing to put back, and restore() must not write: the refusal
    // paths below return before any clearContents(), and rewriting the snapshot
    // over an untouched pasteboard would bump the change count (and the
    // clipboard manager's history) for nothing.
    var wrotePasteboard = false
    var ourChangeCount = snapshot.changeCount
    func restore() -> String {
        guard !restored else { return "already restored" }
        restored = true
        guard wrotePasteboard else { return "not needed: nothing was ever written to the pasteboard" }
        if pasteboard.changeCount != ourChangeCount {
            restoreFailed = true
            return "NOT restored: the pasteboard changed under us (\(ourChangeCount) → \(pasteboard.changeCount)); "
                + "someone else owns it now and overwriting would destroy their copy"
        }
        pasteboard.clearContents()
        guard !snapshot.items.isEmpty else { return "restored: the pasteboard was empty before the test" }
        var objects: [NSPasteboardItem] = []
        for flavours in snapshot.items {
            let item = NSPasteboardItem()
            // In the captured order: NSPasteboardItem.types is the preference
            // order a reader sees.
            for flavour in flavours {
                item.setData(flavour.data, forType: NSPasteboard.PasteboardType(flavour.type))
            }
            objects.append(item)
        }
        if pasteboard.writeObjects(objects) { return "restored \(objects.count) item(s)" }
        restoreFailed = true
        return "restore FAILED: writeObjects returned false"
    }
    defer {
        let message = restore()
        section("pasteboard restore")
        if restoreFailed { warn(message) } else { field("result", message) }
        let after = PasteboardSnapshot.capture(pasteboard)
        field("contents now", after.summary)
        let identical = after.matches(snapshot)
        field("identical to the snapshot (order and bytes)",
              wrotePasteboard ? (identical ? "yes" : "NO") : "n/a — the pasteboard was never touched")
        if wrotePasteboard {
            note("The restore itself bumps the change count, so a clipboard manager may log one extra entry.")
        }
        // The one outcome this command exists to prevent is the operator's
        // clipboard not coming back. Printed as one line among forty and
        // returned to the shell as 0, it is invisible to a transcript that
        // reads the exit code — so these two paths exit 4 from here. The exit
        // code is documented at the top of this file and in --help.
        if restoreFailed {
            warn("THE CLIPBOARD WAS NOT PUT BACK. Check it by hand before you copy anything else, and do not")
            warn("re-run this command automatically (PLAN §11). Exiting 4.")
            exit(4)
        }
        if wrotePasteboard, !identical {
            warn("The clipboard came back with different types, a different flavour order or different bytes")
            warn("than the snapshot. Compare it by hand before you fill the Clipboard cell. Exiting 4 so this")
            warn("run is not recorded as clean.")
            exit(4)
        }
    }

    // Nothing above this point has written anything. Both refusals therefore
    // happen before the FIRST write of any kind — the caret move is an AX write
    // into another application, and clearContents() destroys the clipboard.
    // Refusing after either of them would leave the operator with a collapsed
    // selection or a cleared clipboard and a message saying nothing was done.
    guard liveFrontmostPID() == target.pid else {
        warn("the frontmost application changed during setup — refusing to touch the caret or the pasteboard.")
        warn("Nothing was written anywhere. Re-run and leave the target app in front.")
        return 3
    }
    // The snapshot was taken before the AX walk and the guard printing above,
    // which can take seconds against a slow app. Anything copied since then is
    // what is on the pasteboard now, and clearContents() would destroy it and
    // put the older snapshot back in its place.
    guard pasteboard.changeCount == snapshot.changeCount else {
        warn("the clipboard changed after the snapshot was taken (\(snapshot.changeCount) → "
            + "\(pasteboard.changeCount)), so the snapshot no longer describes what is there.")
        warn("Refusing: restoring it later would overwrite whatever you just copied. Nothing was written.")
        return 3
    }

    if insert, let range = timings.measure("AXSelectedTextRange (caret)", { AXKit.range(focused, AXName.selectedTextRange) }).0 {
        let caret = CFRange(location: range.location + range.length, length: 0)
        if let value = AXKit.rangeValue(caret) {
            let error = timings.measure("set AXSelectedTextRange (caret)") {
                AXKit.set(focused, AXName.selectedTextRange, value)
            }
            section("caret move")
            field("target range", fmt(caret))
            field("result", axName(error))
        }
    }
    let payload = (insert && below) ? "\n" + text : text

    let start = DispatchTime.now()
    let promise = PasteboardPromise(text: payload, start: start)

    section("write")
    pasteboard.clearContents()
    wrotePasteboard = true
    if fixedDelay == nil {
        // declareTypes(_:owner:) does NOT retain the owner; the file-scope
        // reference is what keeps it alive for as long as the pasteboard may
        // ask it for the promised string.
        pastePromiseKeepAlive = promise
        ourChangeCount = pasteboard.declareTypes([.string, Defaults.transientType, Defaults.sourceType], owner: promise)
        // The markers are written eagerly so a clipboard manager can see them
        // without pulling the string and consuming the receipt we are measuring.
        pasteboard.setData(Data("1".utf8), forType: Defaults.transientType)
        pasteboard.setData(Data(Defaults.pasteboardSource.utf8), forType: Defaults.sourceType)
        field("string type", "promised (provided on demand)")
    } else {
        ourChangeCount = pasteboard.declareTypes([.string, Defaults.transientType, Defaults.sourceType], owner: nil)
        pasteboard.setString(payload, forType: .string)
        pasteboard.setData(Data("1".utf8), forType: Defaults.transientType)
        pasteboard.setData(Data(Defaults.pasteboardSource.utf8), forType: Defaults.sourceType)
        field("string type", "written eagerly")
    }
    field("change count now", "\(ourChangeCount)")
    field("markers", "\(Defaults.transientType.rawValue), \(Defaults.sourceType.rawValue)=\(Defaults.pasteboardSource)")

    // Checked again, immediately before the keystroke: the caret move and the
    // pasteboard write above can themselves take a moment against a slow app,
    // and postToPid delivers to the pid captured earlier regardless of what is
    // in front now, so a paste could land in an application the operator is no
    // longer looking at. The defer above still restores the pasteboard on this
    // path.
    guard liveFrontmostPID() == target.pid else {
        warn("the frontmost application changed during setup — refusing to post ⌘V.")
        warn("Nothing was typed; the pasteboard is restored below. Re-run and leave the target app in front.")
        return 3
    }
    guard postCommandV(to: target.pid) else {
        warn("could not create the ⌘V event")
        return 4
    }
    field("⌘V posted to pid", "\(target.pid)")

    section("wait")
    if let fixed = fixedDelay {
        var waited = 0.0
        while waited < fixed, spikeInterrupted == 0 {
            usleep(20_000)
            waited += 0.02
        }
        field("waited", ms(waited))
    } else {
        var elapsed = 0.0
        while elapsed < Defaults.receiptCap, spikeInterrupted == 0 {
            RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.02))
            elapsed = Double(DispatchTime.now().uptimeNanoseconds - start.uptimeNanoseconds) / 1_000_000_000
            if let last = promise.lastReceipt, elapsed - last >= Defaults.receiptSettle { break }
        }
        field("elapsed", ms(elapsed))
        if promise.receipts.isEmpty {
            field("receipts", "NONE")
            warn("No read receipt arrived within \(Int(Defaults.receiptCap)) s. Either the app did not paste, or")
            warn("this command-line process cannot service lazy pasteboard requests (it has no app run loop).")
            warn("The snapshot is being restored now, so an app that reads the pasteboard LATER receives the")
            warn("restored contents — that is exactly the race APP-COMPAT Q10 is about; watch the screen.")
            warn("Do NOT re-run automatically (PLAN §11): re-run deliberately with --restore fixed=200ms.")
        } else {
            for receipt in promise.receipts {
                field("receipt", "\(receipt.type) at +\(ms(receipt.at))")
            }
        }
    }
    if spikeInterrupted != 0 {
        warn("interrupted — restoring the pasteboard before exiting")
    }

    section("read-back")
    let valueAfter = timings.measure("AXValue (after)") { AXKit.string(focused, AXName.value) }
    let selectedAfter = timings.measure("AXSelectedText (after)") { AXKit.string(focused, AXName.selectedText) }
    if let value = valueAfter.0 {
        field("field value", lengths(value))
        // Counted against the value read before the ⌘V. Containment alone
        // cannot tell a paste that landed from a sentinel that was already
        // there — and the reachable path is the one this file prescribes: when
        // no receipt arrives it says to re-run with --restore fixed=200ms, and
        // a second run whose paste silently failed would then print "verified".
        let before = valueBefore ?? ""
        let gained = occurrences(of: text, in: value) > occurrences(of: text, in: before)
        let alreadyThere = !gained && value.contains(text)
        field("occurrences of the pasted text", "\(occurrences(of: text, in: before)) → "
            + "\(occurrences(of: text, in: value))")
        field("contains the pasted text", gained ? "yes — paste verified"
            : (alreadyThere ? "no — it was already in the field before this run" : "no"))
        if valueBefore == nil {
            note("No before-value was readable, so this comparison counts against an empty string.")
        }
        if !gained {
            if alreadyThere {
                warn("The field already contained \"\(text)\" before this run, and the count did not go up: this")
                warn("paste did NOT land. Undo the earlier write, or pass a unique --text, before recording a cell.")
            }
            warn("The paste could not be verified. Look at the screen. Never re-run this command automatically:")
            warn("after the restore, a retry would paste the previous clipboard contents (PLAN §11).")
        }
    } else {
        field("field value", axName(valueAfter.1))
        field("AXSelectedText after", selectedAfter.0.map { lengths($0) } ?? axName(selectedAfter.1))
        note("No AXValue to verify against (usual in a web area) — confirm on screen and record what you saw.")
    }
    timings.report()
    out("")
    note("Press ⌘Z by hand in \(target.name) and record whether one press restores the original text.")
    return spikeInterrupted != 0 ? 130 : 0
}

// MARK: - snapshot

/// `allowText` is the guard decision, `withText` the operator's --with-text.
/// When text is not allowed, neither AXSelectedText nor AXValue is read at all
/// — not even for a length — because a length written to disk is still a
/// measurement of, say, a password (header rules 2 and 3).
func describeElement(_ element: AXUIElement, allowText: Bool, withText: Bool) -> [String: Any] {
    var dictionary: [String: Any] = [:]
    dictionary["role"] = AXKit.string(element, AXName.role).0 ?? "(none)"
    dictionary["subrole"] = AXKit.string(element, AXName.subrole).0 ?? "(none)"
    dictionary["roleDescription"] = AXKit.string(element, AXName.roleDescription).0 ?? "(none)"
    dictionary["identifier"] = AXKit.string(element, AXName.identifier).0 ?? "(none)"
    dictionary["attributes"] = AXKit.attributeNames(element).0.sorted()
    dictionary["parameterizedAttributes"] = AXKit.parameterizedNames(element).0.sorted()
    dictionary["selectedTextSettable"] = AXKit.settable(element, AXName.selectedText).0
    if let range = AXKit.range(element, AXName.selectedTextRange).0 {
        // AX ranges are UTF-16 (PLAN §4.6 step 3). The unit is in the key so a
        // fixture-driven range test in M2 cannot compare it with a Character
        // count by accident.
        dictionary["selectedTextRangeUTF16"] = ["location": range.location, "length": range.length]
    }
    if let count = AXKit.int(element, AXName.numberOfCharacters).0 {
        dictionary["numberOfCharacters"] = count
    }
    if let origin = AXKit.point(from: AXKit.copy(element, AXName.position).value),
       let size = AXKit.size(from: AXKit.copy(element, AXName.size).value)
    {
        dictionary["frame"] = ["x": origin.x, "y": origin.y, "w": size.width, "h": size.height]
    }
    guard allowText else {
        dictionary["textOmitted"] = "refused by the guards — no text attribute was read on this element"
        return dictionary
    }
    // Both units, under keys that name them: the UTF-16 count is the one that
    // lines up with selectedTextRangeUTF16, and they differ for emoji,
    // combining sequences and non-BMP text.
    let selected = AXKit.string(element, AXName.selectedText).0
    dictionary["selectedTextUTF16Length"] = selected?.utf16.count ?? 0
    dictionary["selectedTextCharacterLength"] = selected?.count ?? 0
    if withText, let selected { dictionary["selectedText"] = selected }
    let value = AXKit.string(element, AXName.value).0
    dictionary["valueUTF16Length"] = value?.utf16.count ?? 0
    dictionary["valueCharacterLength"] = value?.count ?? 0
    return dictionary
}

func commandSnapshot(_ args: Args) -> Int32 {
    requireTrust()
    countdown(args.double("delay", default: 0), label: "select the text you want to capture")
    let targetResult = resolveTarget(args)
    guard case let .success(target) = targetResult else {
        if case let .failure(message) = targetResult { out("error: \(message)") }
        return 1
    }
    let timings = Timings()
    // descend: false — the fixture is the focused element and its ancestors,
    // which the walk below builds itself; the downward web-area search would
    // only add AX calls.
    let focus = readFocus(target: target, timeout: args.timeout, timings: timings, descend: false)
    let guards = evaluateGuards(target: target, role: focus.role, subrole: focus.subrole,
                                extraExclusions: args.excludes)
    guard let focused = focus.element else {
        out("error: no focused element to snapshot")
        return 4
    }
    // `snapshot` writes a file. Reading AXSelectedText/AXValue here — even only
    // to store their lengths — would pull an excluded app's or a secure field's
    // text into this process and persist a measurement of it, which is exactly
    // what rules 2 and 3 at the top of this file forbid. Structure alone is not
    // worth that, so the whole command refuses.
    guard guards.canReadText else {
        out("error: refusing to snapshot — \(guards.reason)")
        return 3
    }
    if guards.hostUnknown {
        warnHostUnknown()
        warn("Check the `app` field of the file it writes: it may be this terminal's own window.")
    }
    let withText = args.has("with-text")

    var chain: [[String: Any]] = [describeElement(focused, allowText: true, withText: withText)]
    var current = focused
    // Same cap as the web-area walk: a fixture truncated above the web area is
    // useless for the strategy-chain tests of M2 (PLAN §7, M2).
    for _ in 0 ..< Defaults.ancestorWalkCap {
        guard let parent = AXKit.element(current, AXName.parent).0 else { break }
        AXKit.setTimeout(parent, args.timeout)
        chain.append(describeElement(parent, allowText: true, withText: false))
        let parentRole = AXKit.string(parent, AXName.role).0 ?? ""
        current = parent
        if parentRole == kAXWindowRole || parentRole == kAXApplicationRole { break }
    }

    let document: [String: Any] = [
        "capturedAt": ISO8601DateFormatter().string(from: Date()),
        "macOS": ProcessInfo.processInfo.operatingSystemVersionString,
        "app": ["name": target.name, "bundleID": target.bundleID, "kind": inferKind(target).kind],
        "containsText": withText,
        "focusedElementFirst": chain,
    ]

    let defaultName = target.name.replacingOccurrences(of: " ", with: "-").lowercased()
    let path = args.string("out") ?? "Tools/fixtures/\(defaultName).local.json"
    do {
        let data = try JSONSerialization.data(withJSONObject: document, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: URL(fileURLWithPath: path))
    } catch {
        out("error: could not write \(path): \(error.localizedDescription)")
        return 4
    }
    section("snapshot")
    field("written to", path)
    field("elements", "\(chain.count) (focused element first, then ancestors)")
    field("contains text", withText ? "YES" : "no — lengths only")
    if withText || !path.contains(".local.") {
        warn("Read this file before committing it. Only scrubbed fixtures belong in git (.gitignore ignores")
        warn("Tools/fixtures/*.local.*).")
    }
    return 0
}

// MARK: - row

func commandRow(_ args: Args) -> Int32 {
    requireTrust()
    countdown(args.double("delay", default: 0), label: "select the text in the app you are characterising")
    let timings = Timings()
    let probeResult = runProbe(args, timings: timings)
    guard case let .success(probe) = probeResult else {
        if case let .failure(message) = probeResult { out("error: \(message)") }
        return 4
    }
    // The first cell is the application's own name, never --app.
    //
    // `--app` selects the app the probe reads, here as everywhere else
    // (resolveTarget), so it has to name a RUNNING application: a bundle id, an
    // exact name, or a substring of one. The matrix labels of APP-COMPAT §3
    // that are not application names — "Gmail in Chrome", "Apple Mail", "VS
    // Code" — match no running application, and passing one as a free-text
    // label would fail to resolve a target before this function is ever
    // reached. So the label is what the probe actually read, and APP-COMPAT §7
    // step 12 has the operator edit that first cell to the matrix label by hand
    // (the row also needs its Spark cell inserted by hand, in the same edit).
    let label = probe.target.name
    let surface = args.string("surface") ?? "?"

    // The AX prep cell is what the OPERATOR set, not what a read reports.
    // AXManualAccessibility is write-only and AXEnhancedUserInterface may not
    // implement its getter, so inferring the cell from a read would print
    // `none` for the two app classes that need preparation — Electron and
    // Chromium, including the primary target (PLAN §4.6 step 2).
    var preparationCell = probe.preparation.summary
    if let stated = args.string("prepared") {
        switch stated {
        case "none": preparationCell = "none"
        case "manual": preparationCell = "AXManualAccessibility"
        case "enhanced": preparationCell = "AXEnhancedUserInterface (+?s)"
        default:
            out("error: --prepared must be none, manual or enhanced")
            return 1
        }
    }

    printProbe(probe, args: args, timings: timings)

    section("markdown row for docs/APP-COMPAT.md §3")
    let cells = [
        label,
        probe.kind,
        preparationCell,
        probe.selection.strategy.rawValue,
        probe.bounds.source.rawValue,
        probe.editability.detection,
        "not tested", // Replace  — fill from `replace` / `paste`
        "not tested", // Insert   — fill from `paste --insert`
        "not tested", // Undo     — a human presses ⌘Z
        "not tested", // Clipboard— fill from `paste`
        "not tested", // Status   — your verdict
    ]
    out("")
    out("| " + cells.joined(separator: " | ") + " |")
    out("")
    field("surface", surface == "?" ? "not stated — pass --surface R or --surface E" : surface)
    field("AX prep from", args.string("prepared") != nil ? "--prepared (what you set)" : "a read of the app element")
    field("first cell", "\(label) — the application's own name, as the probe read it")
    note("Edit the first cell to the matrix label of APP-COMPAT §3 (\"Google Chrome\" → \"Gmail in Chrome\") and")
    note("insert the Spark cell by hand after AX prep: the printed row has eleven cells (§7 step 12).")
    note("The last five cells are filled by hand from the write-side runs (APP-COMPAT §7, step 13).")
    if probe.selection.strategy == .none, probe.focus.focusLooksOutsidePage, probe.focus.webArea == nil {
        warn("Read strategy `none` here is NOT a result: focus is not in a page (role \(probe.focus.role)) and no")
        warn("web area was found, so the marker chain — the only one that works in Chromium/WebKit — was never")
        warn("exercised. Click inside the page, re-probe, and for Chromium run `enhance` first (Q1/Q7). Do not")
        warn("paste this row into §3 as it stands.")
    }
    if preparationCell.contains("+?s") {
        note("Replace `+?s` with the shortest preparation delay that made the read succeed (Q1).")
    }
    if args.string("prepared") == nil, !probe.preparation.readable {
        warn("The AX prep cell above comes from a read that answered nothing, so it is NOT evidence. If you ran")
        warn("`manual` or `enhance` on this app, re-run with --prepared manual|enhanced; if you ran nothing,")
        warn("re-run with --prepared none.")
    }
    if probe.selection.strategy == .none {
        note("Read strategy is `none`: the passive chain returned nothing. Menu-Copy and ⌘C are explicit-only")
        note("strategies that this spike deliberately does not run, so fill those by hand if you test them.")
    }
    return 0
}

// MARK: - help

func printHelp() {
    out("""
    spike-ax — Glint M0 accessibility spike (docs/PLAN.md §4.6–4.7, docs/APP-COMPAT.md)

    USAGE
      Tools/build/spike-ax <command> [flags]
      swift Tools/spike-ax.swift <command> [flags]

    COMMANDS
      doctor                      Accessibility grant, secure input, host app, versions. Run this first.
      probe                       One-shot report on the current selection in the frontmost app.
                                  Aliases: front, read, bounds, editable (all print the same report).
      watch                       Poll and print a line whenever the selection changes. Ctrl-C summarises.
                                  Prints length/newline/U+FFFC counts, not the text, unless --with-text.
      enhance                     Set AXEnhancedUserInterface=true on an app (Chromium browsers).
      unenhance                   Set AXEnhancedUserInterface=false.
      manual [--off]              Set AXManualAccessibility=true (Electron apps).
      prepare --mode none|manual|enhanced
      replace [--text S]          Set kAXSelectedTextAttribute, then read back and say whether it changed.
                                  Alias: axset.
      paste [--text S]            Pasteboard snapshot → transient write → ⌘V to the frontmost process →
                                  restore → read-back. Alias with --insert: insert.
      insert [--below]            = paste --insert; moves the caret to the end of the selection first.
      snapshot [--out PATH]       Focused element + ancestor chain as JSON, for M2 fixtures.
      row [--surface R|E]         Print a markdown row for the matrix in docs/APP-COMPAT.md §3, from the
                                  current selection in the target app. Pass --prepared to state the
                                  preparation you set; see the flag below. The first cell is the
                                  application's OWN name — edit it to the matrix label by hand.

    FLAGS
      --delay S          Wait S seconds before acting, so you can switch to the target app. `paste`
                         defaults to \(Int(Defaults.pasteDelay)) s; everything else to 0.
      --full             Print the whole selection instead of the first \(Defaults.textPreview) characters.
      --text S           The text `replace` / `paste` writes (defaults: GLINT-AXSET / GLINT-PASTE).
      --app NAME         The app to act on (enhance/unenhance/manual/prepare/probe/row/snapshot/replace).
                         Matches a bundle id, an exact name, or a substring of a name, and it must name a
                         RUNNING application — the matrix labels of APP-COMPAT §3 ("Gmail in Chrome") are
                         not application names and match nothing. It is never a free-text label: for `row`
                         the first cell is the application's own name, edited by hand afterwards.
                         `replace` and `paste` always write to the app that is FRONTMOST at that moment —
                         `paste` ignores these flags outright, and `replace` refuses if the app they name
                         is not in front, because an AX set into a background app overwrites a selection
                         you cannot see. Use --delay to switch apps during the countdown.
      --pid N            Same, by process id.
      --restore receipt|fixed=Nms
                         `paste` restore strategy. Default receipt (the strategy PLAN §4.7 specifies).
      --insert, --below  `paste` inserts at the caret instead of replacing; --below prefixes a newline.
      --interval S       `watch` poll interval (default \(Defaults.watchInterval) s).
      --wait S           `enhance`/`manual`: seconds to wait before reading the attribute back.
      --mode M           `prepare`: none | manual | enhanced.
      --codepoints       `probe`: dump the selection's codepoints (APP-COMPAT Q4).
      --range            `probe`: cross-check AXSelectedTextRange against the text (Q5).
      --verbose          `probe`: list every attribute name on the focused element and the web area.
      --timeout S        Per-element messaging timeout (default \(Defaults.messagingTimeout) s). Never system-wide.
      --exclude NAME     Add an app to the exclusion list. Repeatable. Text is never read from it.
      --out PATH         `snapshot` destination (default Tools/fixtures/<app>.local.json).
      --with-text        `snapshot`: include the selected text in the JSON (the file must be scrubbed
                         before it is committed). `watch`: print the selected text instead of a
                         characters/newlines/U+FFFC summary. Off by default in both: `watch` runs while
                         you work normally, so use it only on a scratch surface (APP-COMPAT §4).
      --surface R|E      `row`: which test surface this run used (APP-COMPAT §4).
      --prepared M       `row`: the preparation YOU set on the app — none | manual | enhanced — which is
                         what the AX prep cell records. Without it the cell comes from a read of the app
                         element, and that read is unreliable: AXManualAccessibility is write-only in
                         Electron, and Chromium need not implement the AXEnhancedUserInterface getter.

    EXIT CODES
      0 ok · 1 usage · 2 Accessibility not granted · 3 refused (secure input, secure field, excluded app,
      the host terminal is the target or could not be identified, an unrestorable clipboard, a clipboard
      that changed after the snapshot, the target of a write is not frontmost, or the front app changed
      under a paste) · 4 the accessibility read or write failed, a preparation attribute did not take, or
      the pasteboard could not be put back exactly as it was · 130 interrupted before anything was written

    TYPICAL SESSION (Gmail in Chrome, APP-COMPAT §7)
      Tools/build/spike-ax doctor
      Tools/build/spike-ax probe --delay 3                       # expect an empty read
      Tools/build/spike-ax enhance --app "Google Chrome" --wait 2
      Tools/build/spike-ax probe --app "Google Chrome" --delay 0 --range
      Tools/build/spike-ax row --surface R --prepared enhanced --delay 3   # Chrome frontmost, no --app;
                                                                          # edit cell 1 to "Gmail in Chrome"
      Tools/build/spike-ax unenhance --app "Google Chrome"       # do not leave it on (Q2)
    """)
}

// MARK: - main

func run() -> Int32 {
    let argv = Array(CommandLine.arguments.dropFirst())
    switch parseArguments(argv) {
    case let .failure(message):
        out("error: \(message)")
        out("")
        printHelp()
        return 1
    case let .success(args):
        if args.has("help") || args.command.isEmpty {
            printHelp()
            return args.command.isEmpty && !args.has("help") ? 1 : 0
        }
        switch args.command {
        case "doctor": return commandDoctor(args)
        case "probe", "front", "read", "bounds", "editable": return commandProbe(args)
        case "watch": return commandWatch(args)
        case "enhance": return setPreparation(args, attribute: AXName.enhancedUserInterface, value: true)
        case "unenhance": return setPreparation(args, attribute: AXName.enhancedUserInterface, value: false)
        case "manual": return setPreparation(args, attribute: AXName.manualAccessibility, value: !args.has("off"))
        case "prepare": return commandPrepare(args)
        case "replace", "axset": return commandReplace(args)
        case "paste", "insert": return commandPaste(args)
        case "snapshot": return commandSnapshot(args)
        case "row": return commandRow(args)
        default:
            out("error: unknown command \"\(args.command)\"")
            out("")
            printHelp()
            return 1
        }
    }
}

exit(run())
