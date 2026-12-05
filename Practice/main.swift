//  main.swift — Glint Practice: the sample email Try it rewrites (M6a lane O,
//  D29; DESIGN §3).
//
//  Glint never acts on text inside its own windows — its own pid is refused
//  before any read, its events are invisible to its own monitors, and the
//  inserter refuses its own pid — so the guided first rewrite needs a text
//  field that belongs to **another app**. This is that app: one window, one
//  plain-text `NSTextView` holding a short email, and nothing else. Glint
//  treats it as it treats TextEdit, so a passing Try it runs the real path —
//  the Accessibility read, the spark, the popover, the engine, the paste with
//  the clipboard restored, the read-back and ⌘Z.
//
//  - **Identity.** `com.iskareth.glint.practice`, `LSUIElement` (no Dock
//    icon, no ⌘⇥ entry), embedded at `Glint.app/Contents/Helpers`, launched
//    only by Try it's `Open the practice email` (`PracticeLauncher`).
//  - **Its menu.** An installed main menu — Glint Practice ▸ Quit; Edit ▸
//    Undo, Redo, Cut, Copy, Paste, Select All — so ⌘Z, ⌘V and Edit ▸ Copy
//    work here as in any app while it is active (INFERRED for an agent app;
//    an owner check).
//  - **Arguments.** `--frame x,y,w,h` (screen points, from `TryItLayout`) and
//    `--parent <pid>` (Glint's).
//  - **Ending.** It quits when its window closes, on `SIGTERM`, and when its
//    parent exits, so it never outlives onboarding or Glint. Closed or quit by
//    the user, it hands activation to Glint first (`handOverToGlint`).
//  - **It writes nothing.** The sample is a constant here and nowhere else;
//    the rewrite lives in the text view's memory and goes with the process.
//    No document, no autosave, no restorable state, no defaults written —
//    AppKit's persistent state is turned off in the volatile registration
//    domain, which is never saved (`PracticeGrepTests` holds the rest).

import AppKit
import Darwin

/// The practice email: four short paragraphs, the second the one to make
/// friendlier.
let sample = """
Hi Sam,

I need the final numbers by Thursday, otherwise the report can't go out. \
Check them properly this time, because last month's were wrong.

The rest of the draft looks good, and the new charts are much clearer.

Thanks,
Alex
"""

/// `--frame x,y,w,h` and `--parent <pid>`; anything else is ignored.
struct PracticeArguments {
    var frame: CGRect?
    var parent: pid_t?

    init(_ arguments: [String]) {
        var index = arguments.startIndex
        while index < arguments.endIndex {
            let value = arguments.index(after: index) < arguments.endIndex ? arguments[index + 1] : nil
            switch arguments[index] {
            case "--frame":
                let numbers = (value ?? "").split(separator: ",").compactMap { Double($0) }
                if numbers.count == 4, numbers[2] > 0, numbers[3] > 0 {
                    frame = CGRect(x: numbers[0], y: numbers[1], width: numbers[2], height: numbers[3])
                }
                index += 1
            case "--parent":
                parent = value.flatMap { pid_t($0) }
                index += 1
            default:
                break
            }
            index += 1
        }
    }
}

@MainActor
final class PracticeController: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let arguments = PracticeArguments(ProcessInfo.processInfo.arguments)
    private var window: NSWindow?
    private var parentWatch: (any DispatchSourceProcess)?
    private var terminationSignal: (any DispatchSourceSignal)?
    private var handedOver = false

    func applicationDidFinishLaunching(_: Notification) {
        watchParent()
        endOnSIGTERM()
        NSApp.mainMenu = Self.mainMenu()

        let frame = arguments.frame ?? CGRect(x: 0, y: 0, width: 500, height: 360)
        let window = NSWindow(contentRect: .zero, styleMask: [.titled, .closable, .miniaturizable, .resizable],
                              backing: .buffered, defer: false)
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.title = "Practice email"
        window.delegate = self
        window.contentView = Self.textArea()
        window.setFrame(frame, display: false)
        if arguments.frame == nil { window.center() }
        window.makeKeyAndOrderFront(nil)
        self.window = window
        NSApp.activate()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }

    func applicationSupportsSecureRestorableState(_: NSApplication) -> Bool { true }

    // MARK: - The text

    /// A plain-text field with undo, and nothing that turns words into
    /// links or data: what Glint reads and writes is exactly what is shown.
    private static func textArea() -> NSView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.borderType = .noBorder
        let text = NSTextView()
        text.isRichText = false
        text.importsGraphics = false
        text.allowsUndo = true
        text.isAutomaticLinkDetectionEnabled = false
        text.isAutomaticDataDetectionEnabled = false
        text.font = .systemFont(ofSize: 13)
        text.textContainerInset = NSSize(width: 12, height: 12)
        text.isVerticallyResizable = true
        text.autoresizingMask = [.width]
        text.textContainer?.widthTracksTextView = true
        text.string = sample
        text.setAccessibilityIdentifier("glint.practice.email")
        scroll.documentView = text
        return scroll
    }

    // MARK: - The menu

    /// Glint Practice ▸ Quit; Edit ▸ Undo, Redo, Cut, Copy, Paste, Select
    /// All, with their standard keys.
    private static func mainMenu() -> NSMenu {
        let menu = NSMenu()
        let appItem = NSMenuItem()
        let appMenu = NSMenu(title: "Glint Practice")
        appMenu.addItem(NSMenuItem(title: "Quit Glint Practice",
                                   action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        appItem.submenu = appMenu
        menu.addItem(appItem)

        let editItem = NSMenuItem()
        let edit = NSMenu(title: "Edit")
        edit.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        let redo = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "z")
        redo.keyEquivalentModifierMask = [.command, .shift]
        edit.addItem(redo)
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        editItem.submenu = edit
        menu.addItem(editItem)
        return menu
    }

    // MARK: - Ending

    /// Quits when the window closes.
    func windowWillClose(_: Notification) {
        handOverToGlint()
        NSApp.terminate(nil)
    }

    /// Glint Practice ▸ Quit.
    func applicationWillTerminate(_: Notification) {
        handOverToGlint()
    }

    /// The user ended the email: their next step is Glint's Try it, and macOS
    /// would otherwise activate whichever app is next in its order when this
    /// one goes — System Settings, on the owner's first run, over a window with
    /// no Dock icon and no ⌘⇥ entry to find it by (DESIGN decision 245). So,
    /// while this is still the active app, it hands activation over; nothing is
    /// then left for macOS to choose. Glint brings its window forward as well
    /// when it hears of the end (`PracticeSession`), and that half works if this
    /// one is too late.
    ///
    /// Never from Glint's `SIGTERM` or Glint's exit: both `exit(0)` without
    /// passing here, because Glint ended it and is already going somewhere.
    private func handOverToGlint() {
        guard !handedOver, let parent = arguments.parent,
              let glint = NSRunningApplication(processIdentifier: parent) else { return }
        handedOver = true
        NSApp.yieldActivation(to: glint)
        _ = glint.activate(from: .current, options: [])
    }

    /// Glint's `SIGTERM` ends the process at once: there is nothing to save.
    private func endOnSIGTERM() {
        signal(SIGTERM, SIG_IGN)
        let source = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        source.setEventHandler { exit(0) }
        source.resume()
        terminationSignal = source
    }

    /// When Glint exits — quit, crash or relaunch — so does this.
    private func watchParent() {
        guard let parent = arguments.parent else { return }
        let source = DispatchSource.makeProcessSource(identifier: parent, eventMask: .exit, queue: .main)
        source.setEventHandler { exit(0) }
        source.resume()
        parentWatch = source
        // The parent may have gone before the watch began.
        if kill(parent, 0) != 0, errno == ESRCH { exit(0) }
    }
}

// AppKit keeps no window state for this app: the volatile registration
// domain, which is never written to disk.
UserDefaults.standard.register(defaults: ["ApplePersistenceIgnoreState": true, "NSQuitAlwaysKeepsWindows": false])

let app = NSApplication.shared
let controller = PracticeController()
app.delegate = controller
app.setActivationPolicy(.accessory)
app.run()
