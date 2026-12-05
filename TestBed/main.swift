//  main.swift — GlintTestBed: four real text surfaces, driven from a test,
//  and since M5 a capture bed for the screenshot pixel test.
//
//  PLAN §7 (M2) and §8 ask for this by name: "`GlintTestBed` app (NSTextView,
//  NSTextField, secure field, WKWebView contenteditable) for opt-in local AX
//  tests (`GLINT_AX_TESTS=1`)". THREAT-MODEL names the secure-field case as
//  what tests the "reading passwords" mitigation against a real control rather
//  than a fake that answers whatever the fixture says.
//
//  ## Why the surfaces are these four
//
//  They are the four shapes the strategy chain has to tell apart, and the unit
//  tests can only model them:
//
//    · `NSTextView` — an `AXTextArea` that answers `AXSelectedText`,
//      `AXSelectedTextRange` and `AXBoundsForRange`. The happy path.
//    · `NSTextField` — an `AXTextField`. Editable, single line, and the role
//      the secure field also reports, which is the point of having both.
//    · `NSSecureTextField` — role `AXTextField`, subrole `AXSecureTextField`.
//      **The shape a real password field has**, and the half of `GuardRail`
//      that a fake had never exercised until this app existed.
//    · `WKWebView` with `contenteditable` — a web area, where the selection is
//      an `AXSelectedTextMarkerRange` and not a range at all, which is the path
//      Gmail and every Chromium target take (PLAN §4.6 step 3).
//
//  It is a normal app, not `LSUIElement`: it has to be able to become frontmost
//  and hold keyboard focus, because "which app is in front" is the first
//  question every read asks.

import AppKit
import WebKit

@MainActor
final class TestBedController: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    private let textView = NSTextView()
    private let textField = NSTextField()
    private let secureField = NSSecureTextField()
    private let webView = WKWebView()
    private var webIsLoaded = false
    private var pendingCommand: [AnyHashable: Any]?

    func applicationDidFinishLaunching(_: Notification) {
        let window = NSWindow(
            contentRect: CGRect(x: 0, y: 0, width: 640, height: 420),
            styleMask: [.titled, .closable, .resizable],
            backing: .buffered,
            defer: false
        )
        window.title = "GlintTestBed"
        window.contentView = buildContent()
        window.center()
        window.makeKeyAndOrderFront(nil)
        self.window = window
        NSApp.activate(ignoringOtherApps: true)

        DistributedNotificationCenter.default().addObserver(
            self, selector: #selector(handle(_:)),
            name: TestBedChannel.command, object: nil
        )

        loadWebArea()
        // A test that launched this process is waiting to know it exists.
        announce(surface: nil, selected: "")
    }

    func applicationShouldTerminateAfterLastWindowClosed(_: NSApplication) -> Bool { true }

    // MARK: Layout

    private func buildContent() -> NSView {
        let scroll = NSScrollView()
        scroll.hasVerticalScroller = true
        scroll.documentView = textView
        textView.isEditable = true
        textView.isRichText = false
        textView.font = .systemFont(ofSize: 13)
        // Identifiers so a test — or a person reading an Inspector export — can
        // tell the surfaces apart in the accessibility tree.
        textView.setAccessibilityIdentifier("glint.testbed.textView")

        textField.placeholderString = "NSTextField"
        textField.setAccessibilityIdentifier("glint.testbed.textField")
        secureField.placeholderString = "NSSecureTextField"
        secureField.setAccessibilityIdentifier("glint.testbed.secureField")
        webView.setAccessibilityIdentifier("glint.testbed.webArea")

        let stack = NSStackView(views: [
            labelled("NSTextView", scroll, height: 110),
            labelled("NSTextField", textField, height: 24),
            labelled("NSSecureTextField", secureField, height: 24),
            labelled("WKWebView (contenteditable)", webView, height: 110),
        ])
        stack.orientation = .vertical
        stack.spacing = 12
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 16, right: 16)
        stack.distribution = .fill
        return stack
    }

    private func labelled(_ title: String, _ view: NSView, height: CGFloat) -> NSView {
        let label = NSTextField(labelWithString: title)
        label.font = .systemFont(ofSize: 11)
        label.textColor = .secondaryLabelColor
        let stack = NSStackView(views: [label, view])
        stack.orientation = .vertical
        stack.spacing = 4
        stack.alignment = .leading
        view.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            view.heightAnchor.constraint(equalToConstant: height),
            view.widthAnchor.constraint(equalTo: stack.widthAnchor),
        ])
        return stack
    }

    private func loadWebArea() {
        // `contenteditable` on a `body` is what Gmail's compose box and every
        // rich web editor is, and it is the surface that reports its selection
        // as a text-marker range rather than as an `AXSelectedTextRange`.
        webView.navigationDelegate = self
        webView.loadHTMLString(
            """
            <!doctype html><html><head><meta charset="utf-8">
            <style>body{font:13px -apple-system;margin:8px}</style></head>
            <body contenteditable="true" id="editor"></body></html>
            """,
            baseURL: nil
        )
    }

    // MARK: Commands

    @objc private func handle(_ note: Notification) {
        MainActor.assumeIsolated {
            guard let info = note.userInfo else { return }
            apply(info)
        }
    }

    private func apply(_ info: [AnyHashable: Any]) {
        // **Addressed, because the channel is a broadcast.** Every running bed
        // hears every command, so an unaddressed one is obeyed by all of them —
        // and a test waiting for an answer can be handed another bed's. A stray
        // left over from an earlier run is enough to do it.
        if let addressee = info[TestBedChannel.Key.pid] as? String,
           addressee != String(ProcessInfo.processInfo.processIdentifier)
        {
            return
        }
        guard let raw = info[TestBedChannel.Key.surface] as? String,
              let surface = TestBedChannel.Surface(rawValue: raw)
        else { return }
        let text = info[TestBedChannel.Key.text] as? String ?? ""
        let location = info[TestBedChannel.Key.location] as? Int ?? 0
        let length = info[TestBedChannel.Key.length] as? Int ?? (text as NSString).length
        let marked = info[TestBedChannel.Key.marked] as? String ?? ""

        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)

        switch surface {
        case .textView:
            textView.string = text
            window?.makeFirstResponder(textView)
            textView.setSelectedRange(NSRange(location: location, length: length))
            compose(marked, in: textView)
            announce(surface: surface, selected: selectedText(of: textView), marked: textView)
        case .textField, .secureField:
            let field = surface == .textField ? textField : secureField
            field.stringValue = text
            window?.makeFirstResponder(field)
            // An `NSTextField`'s selection lives on the window's field editor,
            // which only exists once the field is first responder — so this
            // cannot be done before `makeFirstResponder`.
            if let editor = field.currentEditor() {
                editor.selectedRange = NSRange(location: location, length: length)
            }
            let editor = field.currentEditor() as? NSTextView
            if let editor { compose(marked, in: editor) }
            announce(surface: surface,
                     selected: editor.map(selectedText(of:)) ?? substring(of: text, location, length),
                     marked: editor)
        case .webArea:
            guard webIsLoaded else {
                // The page has not finished loading; replay once it has.
                pendingCommand = info
                return
            }
            selectInWebArea(text: text, location: location, length: length, surface: surface)
        case .captureBed:
            showCaptureBed()
        }
    }

    // MARK: The capture bed (M5)

    private var captureWindow: NSWindow?

    /// A window of solid magenta, 300 × 200 points of content, with a secure
    /// field holding a password-shaped string — what the gated screenshot
    /// test captures over (`CaptureLiveTests`), and what the owner's "dots in
    /// a password field" check looks at. Floating, so nothing of the
    /// machine's own covers it while the test draws its rectangle; its
    /// magenta area is announced in AppKit global points.
    private func showCaptureBed() {
        let window = captureWindow ?? makeCaptureWindow()
        captureWindow = window
        window.orderFrontRegardless()
        let content = window.contentView.map { window.convertToScreen($0.convert($0.bounds, to: nil)) }
            ?? window.frame
        announce(surface: .captureBed, selected: "", frame: content)
    }

    private func makeCaptureWindow() -> NSWindow {
        let size = CGSize(width: 300, height: 200)
        let window = NSWindow(
            contentRect: CGRect(origin: .zero, size: size),
            styleMask: [.titled],
            backing: .buffered,
            defer: false
        )
        window.title = "GlintTestBed capture"
        window.level = .floating
        window.isReleasedWhenClosed = false
        let content = NSView(frame: CGRect(origin: .zero, size: size))
        content.wantsLayer = true
        content.layer?.backgroundColor = CGColor(srgbRed: 1, green: 0, blue: 1, alpha: 1)
        let field = NSSecureTextField(frame: CGRect(x: 12, y: 12, width: 120, height: 22))
        field.stringValue = "correct-horse"
        field.setAccessibilityIdentifier("glint.testbed.captureBed.secureField")
        content.addSubview(field)
        window.contentView = content
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            window.setFrameOrigin(CGPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2))
        }
        return window
    }

    /// An input method's first keystroke: the marked text replaces the
    /// selection (`replacementRange` `NSNotFound` means "the selection") and
    /// the caret sits at its end, uncommitted, underlined.
    private func compose(_ marked: String, in view: NSTextView) {
        guard !marked.isEmpty else { return }
        view.setMarkedText(marked, selectedRange: NSRange(location: (marked as NSString).length, length: 0),
                           replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    /// What the view actually has selected now — after a composition, that is
    /// no longer what the command asked for, and the echo must say so.
    private func selectedText(of view: NSTextView) -> String {
        substring(of: view.string, view.selectedRange().location, view.selectedRange().length)
    }

    private func substring(of text: String, _ location: Int, _ length: Int) -> String {
        let ns = text as NSString
        let range = NSRange(location: location, length: length)
        guard range.location >= 0, NSMaxRange(range) <= ns.length else { return "" }
        return ns.substring(with: range)
    }

    private func selectInWebArea(text: String, location: Int, length: Int,
                                 surface: TestBedChannel.Surface)
    {
        // Selection is made in the page, by the page. Doing it through the
        // accessibility API would be using the thing under test to set up the
        // test.
        let escaped = text.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
            .replacingOccurrences(of: "\n", with: "\\n")
        let script = """
        (function() {
          var e = document.getElementById('editor');
          e.focus();
          e.textContent = "\(escaped)";
          var node = e.firstChild;
          if (!node) { return ""; }
          var r = document.createRange();
          r.setStart(node, \(location));
          r.setEnd(node, \(location + length));
          var s = window.getSelection();
          s.removeAllRanges();
          s.addRange(r);
          return s.toString();
        })();
        """
        webView.evaluateJavaScript(script) { [weak self] result, _ in
            MainActor.assumeIsolated {
                self?.window?.makeFirstResponder(self?.webView)
                self?.announce(surface: surface, selected: result as? String ?? "")
            }
        }
    }

    /// Tells the waiting test what state the bed is actually in.
    ///
    /// The echoed selection is the load-bearing part: without it a failing read
    /// is ambiguous between "Glint could not read it" and "the bed never
    /// selected anything", which are very different bugs and look identical
    /// from the far side.
    private func announce(surface: TestBedChannel.Surface?, selected: String, marked view: NSTextView? = nil,
                          frame: CGRect? = nil)
    {
        let marked = view.flatMap { $0.hasMarkedText() ? $0.markedRange() : nil }
        DistributedNotificationCenter.default().postNotificationName(
            TestBedChannel.ready,
            object: nil,
            userInfo: [
                TestBedChannel.Key.surface: surface?.rawValue ?? "",
                TestBedChannel.Key.selected: selected,
                TestBedChannel.Key.pid: String(ProcessInfo.processInfo.processIdentifier),
                TestBedChannel.Key.markedRange: marked.map { "\($0.location),\($0.length)" } ?? "",
                TestBedChannel.Key.frame: frame.map { "\($0.minX),\($0.minY),\($0.width),\($0.height)" } ?? "",
            ],
            deliverImmediately: true
        )
    }
}

extension TestBedController: WKNavigationDelegate {
    func webView(_: WKWebView, didFinish _: WKNavigation!) {
        MainActor.assumeIsolated {
            webIsLoaded = true
            if let pending = pendingCommand {
                pendingCommand = nil
                apply(pending)
            }
        }
    }
}

let app = NSApplication.shared
let controller = TestBedController()
app.delegate = controller
app.setActivationPolicy(.regular)
app.run()
