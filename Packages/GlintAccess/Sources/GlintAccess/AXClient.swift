//  AXClient.swift — the Accessibility seam.
//
//  CLAUDE.md: "Every OS boundary goes through a protocol so tests can fake it."
//  ARCHITECTURE §2.2 sketches this shape and leaves the signatures to be
//  finalised here. Two deliberate departures from that sketch:
//
//  1. **No `associatedtype Handle`.** A protocol with an associated type cannot
//     be stored as `any AXClient`, which would make `SelectionReader` and
//     `TextInserter` generic over their client and push that generic parameter
//     into `Coordinator`. `AXHandle` is an opaque non-`Sendable` box instead —
//     it buys the same "never escapes the actor" guarantee from the compiler,
//     because a non-`Sendable` class cannot cross an isolation boundary.
//
//  2. **Synchronous methods.** The sketch marks them `async`. They are not,
//     because an `async` method on a non-isolated protocol hops to the global
//     executor and then has to *send* a non-`Sendable` handle back to the
//     caller, which Swift 6 rightly rejects. The AX C API is synchronous and
//     bounded by the per-element messaging timeout; "off the main thread"
//     (PLAN §4.6 step 3) is satisfied by the *caller* being an actor whose
//     executor is not the main one — see `SelectionReader`.

import ApplicationServices
import CoreGraphics
import Foundation

/// The accessibility attribute and action names this module uses.
///
/// The text-marker names are **not** private API: they are public in
/// `ApplicationServices/HIServices/AXWebConstants.h`. They are spelled out as
/// literals anyway, because that header is absent from the Command Line Tools
/// SDK and the strings are stable and exact (`Tools/spike-ax.swift` records the
/// check, 2026-09-19). `AXEnhancedUserInterface`, `AXManualAccessibility` and
/// the `AXWebArea` role have no SDK constant in any toolchain.
public enum AXAttribute {
    public static let focusedUIElement = kAXFocusedUIElementAttribute
    public static let focusedWindow = kAXFocusedWindowAttribute
    public static let focusedApplication = kAXFocusedApplicationAttribute
    public static let role = kAXRoleAttribute
    public static let subrole = kAXSubroleAttribute
    public static let title = kAXTitleAttribute
    public static let value = kAXValueAttribute
    public static let selectedText = kAXSelectedTextAttribute
    public static let selectedTextRange = kAXSelectedTextRangeAttribute
    public static let numberOfCharacters = kAXNumberOfCharactersAttribute
    public static let parent = kAXParentAttribute
    public static let children = kAXChildrenAttribute
    public static let position = kAXPositionAttribute
    public static let size = kAXSizeAttribute
    public static let menuBar = kAXMenuBarAttribute
    /// The menu item's keyboard equivalent, e.g. `"c"` for Edit ▸ Copy. The
    /// **locale-independent** way to find a command: `AXTitle` is localised
    /// ("Kopieren", "Copier", "コピー") and matching it in English silently
    /// disables read strategy 3c and the `.menuPaste` insertion on every
    /// non-English system.
    public static let menuItemCmdChar = kAXMenuItemCmdCharAttribute
    /// A bit mask of the modifiers *besides* ⌘. `0` is a plain ⌘-key command,
    /// which is what Copy and Paste are; anything else (⌥⌘C, ⇧⌘V "Paste and
    /// Match Style") must not be pressed in their place.
    public static let menuItemCmdModifiers = kAXMenuItemCmdModifiersAttribute
    public static let boundsForRange = kAXBoundsForRangeParameterizedAttribute
    // No `kAXStringForRangeParameterizedAttribute`: it read the text around
    // a selection until M10a, and from D1 no text beyond the selection is
    // read (`NoSurroundingsTests`).

    public static let selectedTextMarkerRange = "AXSelectedTextMarkerRange"
    public static let stringForTextMarkerRange = "AXStringForTextMarkerRange"
    public static let boundsForTextMarkerRange = "AXBoundsForTextMarkerRange"
    public static let editableAncestor = "AXEditableAncestor"
    /// An input method's uncommitted text (`NSAccessibilityTextInputMarkedRangeAttribute`,
    /// macOS 10.6). **Composing means a length above zero**, and nothing else:
    /// with nothing marked, `NSTextView` answers `{document length, 0}` — not
    /// `{NSNotFound, 0}` as `NSTextInputClient` documents, and not the caret
    /// (measured 2026-09-24, APP-COMPAT §8). WebKit answers it on the focused
    /// text control during a composition and nothing otherwise (source, WebKit
    /// 266133@main, 2023). Chromium and Electron do not implement it at all,
    /// and an editing `NSTextField` answers on a cell that does not carry it.
    public static let textInputMarkedRange = "AXTextInputMarkedRange"
    public static let enhancedUserInterface = "AXEnhancedUserInterface"
    public static let manualAccessibility = "AXManualAccessibility"
}

/// Accessibility roles this module names.
public enum AXRole {
    public static let application = kAXApplicationRole
    public static let window = kAXWindowRole
    public static let textArea = kAXTextAreaRole
    public static let textField = kAXTextFieldRole
    public static let comboBox = kAXComboBoxRole
    public static let group = "AXGroup"
    public static let webArea = "AXWebArea"
    public static let secureTextFieldSubrole = kAXSecureTextFieldSubrole
    public static let searchFieldSubrole = kAXSearchFieldSubrole

    /// PLAN §4.6 step 6's role test. Subroles are checked against the same set
    /// because a search field reports `AXTextField` with an `AXSearchField`
    /// subrole in some apps and the reverse in others.
    public static let editable: Set<String> = [textArea, textField, comboBox, searchFieldSubrole]
}

/// Every accessibility call this module makes.
///
/// Implementations are thin: they translate, they do not decide. All of the
/// logic — the strategy chain, the guards, the verification — lives above this
/// seam so that `swift test` can run it headless against `FakeAXClient`.
public protocol AXClient: Sendable {
    /// `AXIsProcessTrusted()`. Never the prompting variant: PLAN §5 reserves
    /// the prompt for the onboarding Permissions step, which is App's call.
    func isTrusted() -> Bool

    /// The application element for a pid. Cheap, and never fails.
    func application(pid: pid_t) -> AXHandle

    /// The system-wide element. Used **only** to resolve the frontmost app
    /// (`FrontmostResolver`); never for reads, and its messaging timeout is
    /// never set — that would change the global default for the session.
    func systemWide() -> AXHandle

    /// The process that owns an element, which is how route 2 of
    /// `FrontmostResolver` works.
    func pid(of handle: AXHandle) -> pid_t?

    func attribute(_ name: String, of handle: AXHandle) throws -> AXValueBox?
    func setAttribute(_ name: String, of handle: AXHandle, to value: AXValueBox) throws
    func isSettable(_ name: String, of handle: AXHandle) -> Bool
    func parameterized(_ name: String, of handle: AXHandle, with parameter: AXValueBox) throws -> AXValueBox?

    /// `AXUIElementPerformAction(kAXPressAction)` — the menu-action Copy and
    /// Paste strategies (PLAN §4.6 step 3c, §4.7). Never a synthetic keystroke.
    func press(_ handle: AXHandle) throws

    /// Per element, **never** system-wide (PLAN §4.6 step 3). Passing an
    /// application element applies it to that application's elements.
    func setMessagingTimeout(_ seconds: Double, on handle: AXHandle)
}

public extension AXClient {
    /// `attribute`, with every failure flattened to `nil`.
    ///
    /// Most of the chain genuinely does not care *why* an attribute did not
    /// answer — a native app asked for `AXSelectedTextMarkerRange` answers
    /// `unsupported`, and that is a normal step, not an error. The places that
    /// do care (the read-back after a write, the timeout diagnosis) call
    /// `attribute` and keep the fault.
    func value(_ name: String, of handle: AXHandle) -> AXValueBox? {
        (try? attribute(name, of: handle)) ?? nil
    }

    func string(_ name: String, of handle: AXHandle) -> String? {
        value(name, of: handle)?.stringValue
    }

    func element(_ name: String, of handle: AXHandle) -> AXHandle? {
        value(name, of: handle)?.elementValue
    }

    /// `parameterized`, with every failure flattened to `nil`. Both levels of
    /// optionality collapse here so call sites read as one lookup.
    func parameterizedValue(_ name: String, of handle: AXHandle, with parameter: AXValueBox) -> AXValueBox? {
        ((try? parameterized(name, of: handle, with: parameter)) ?? nil)
    }

    func children(of handle: AXHandle) -> [AXHandle] {
        value(AXAttribute.children, of: handle)?.elementsValue ?? []
    }
}

extension AXClient {
    /// The menu item for a plain ⌘-key command, found in an application's own
    /// menu bar — Edit ▸ Copy (`"c"`) for read strategy 3c, Edit ▸ Paste
    /// (`"v"`) for the `.menuPaste` insertion.
    ///
    /// Matched on `AXMenuItemCmdChar`, never on `AXTitle`: the title is
    /// localised and an English literal turns both strategies into silent
    /// no-ops outside English systems. `AXMenuItemCmdModifiers == 0` keeps
    /// "Paste and Match Style" (⇧⌘V) and friends out of it.
    ///
    /// The scan is bounded by `cap` visited items and stops at the first match.
    /// It has to look at every top-level menu — the Edit menu has no
    /// locale-independent identity and its index varies by app — so the cap is
    /// what keeps a pathological menu bar from becoming an unbounded number of
    /// AX round trips. Only ever called on the explicit path.
    func menuItem(commandKey: String, in app: AXHandle, cap: Int) -> AXHandle? {
        guard let menuBar = element(AXAttribute.menuBar, of: app) else { return nil }
        var visited = 0
        for menu in children(of: menuBar) {
            for submenu in children(of: menu) {
                for item in children(of: submenu) {
                    visited += 1
                    guard visited <= cap else { return nil }
                    guard string(AXAttribute.menuItemCmdChar, of: item)?.lowercased() == commandKey,
                          (value(AXAttribute.menuItemCmdModifiers, of: item)?.intValue ?? 0) == 0
                    else { continue }
                    return item
                }
            }
        }
        return nil
    }
}
