//  Harness.swift — building a reader and an inserter out of fakes.

import CoreGraphics
import Foundation
import GlintCore
@testable import GlintAccess

struct Harness {
    let ax = FakeAXClient()
    var pasteboard = FakePasteboard(string: "the user's own clipboard")
    /// One lock for both actors, as `AccessKit` wires it: it is the shared
    /// instance that serialises the reader's copy against the inserter's paste,
    /// and it is also the seam a test drives to order one against the other.
    let clipboard = ClipboardLock()
    let poster = FakeEventPoster()
    let secure = FakeSecureInput()
    let workspace = FakeWorkspace()
    var screens = FakeScreens()
    var profiles = AppProfiles()
    /// The 80 ms budget of PLAN §4.6 step 4 is raced against the **injected**
    /// clock, and most harnesses use the system one — so with the shipping
    /// value every test that performs a full read is really racing the machine,
    /// and loses under parallel load. Two of the Inspector tests did exactly
    /// that on 2026-09-22: green alone, red in the suite.
    ///
    /// Five seconds by default, which is the value the reader tests had been
    /// setting by hand one line at a time. A test that is *about* the budget
    /// sets its own.
    var readerConfiguration: SelectionReader.Configuration = {
        var configuration = SelectionReader.Configuration()
        configuration.passiveBudget = .seconds(5)
        return configuration
    }()
    var inserterConfiguration = TextInserter.Configuration()
    var clock: any Clock = SystemClock()
    var inspection: any InspectionSink = NoInspection()
    var ownPID: pid_t = 999

    var guardRail: GuardRail { GuardRail(probe: secure, ownPID: ownPID) }
    var frontmost: FrontmostResolver { FrontmostResolver(ax: ax, workspace: workspace) }

    func makeReader() -> SelectionReader {
        SelectionReader(ax: ax, profiles: profiles, guardRail: guardRail,
                        pasteboard: pasteboard, clipboard: clipboard, poster: poster,
                        clock: clock, screens: screens, configuration: readerConfiguration,
                        inspection: inspection)
    }

    func makeInserter(reader: SelectionReader? = nil) -> TextInserter {
        TextInserter(ax: ax, reader: reader ?? makeReader(), profiles: profiles,
                     guardRail: guardRail, pasteboard: pasteboard, clipboard: clipboard,
                     poster: poster, clock: clock, frontmost: frontmost,
                     configuration: inserterConfiguration)
    }

    /// The shape every test starts from: an application element with a focused
    /// window and a focused text area.
    @discardableResult
    func stubApp(
        pid: pid_t,
        role: String = AXRole.textArea,
        subrole: String? = nil,
        selectedText: String? = nil,
        selectedRange: NSRange? = nil,
        value: String? = nil,
        settable: Bool = true,
        windowTitle: String? = "Untitled",
        selectionRect: CGRect? = nil
    ) -> (app: FakeElement, focused: FakeElement, window: FakeElement) {
        let app = FakeElement(role: AXRole.application)
        let focused = FakeElement(role: role)
        let window = FakeElement(role: AXRole.window)

        if let subrole { focused.values[AXAttribute.subrole] = .string(subrole) }
        if let selectedText { focused.values[AXAttribute.selectedText] = .string(selectedText) }
        if let selectedRange { focused.values[AXAttribute.selectedTextRange] = .range(selectedRange) }
        if let value { focused.values[AXAttribute.value] = .string(value) }
        if settable { focused.settable.insert(AXAttribute.selectedText) }
        if let selectionRect { focused.parameterized[AXAttribute.boundsForRange] = .rect(selectionRect) }
        if let windowTitle { window.values[AXAttribute.title] = .string(windowTitle) }

        app.values[AXAttribute.focusedUIElement] = .element(focused.handle)
        app.values[AXAttribute.focusedWindow] = .element(window.handle)
        ax.apps[pid] = app
        workspace.frontmost = RunningApp(pid: pid, bundleID: "com.apple.textedit", name: "TextEdit")
        return (app, focused, window)
    }

    /// `pointerEvidence` defaults to `.selectionEndpoint` — a drag — because
    /// that is the gesture most fixtures are describing, and because it is the
    /// permissive one: a test that wants the spark anchored somewhere has to
    /// get there with the evidence the app would really have.
    func target(
        pid: pid_t = 42,
        bundleID: String = "com.apple.textedit",
        appName: String = "TextEdit",
        mouseUpPoint: CGPoint? = CGPoint(x: 300, y: 400),
        pointerEvidence: Geometry.PointerEvidence = .selectionEndpoint,
        trigger: InvocationTrigger = .gesture
    ) -> SelectionTarget {
        SelectionTarget(pid: pid, bundleID: bundleID, appName: appName,
                        mouseUpPoint: mouseUpPoint, pointerEvidence: pointerEvidence,
                        trigger: trigger)
    }
}
