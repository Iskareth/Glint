//  SecureInput.swift — the blocking guards, evaluated before any read.
//
//  ARCHITECTURE §6 is explicit that PLAN §4.6's printed step 5 is two different
//  things and that only one of them is a guard:
//
//  * **5a — blocking guards**, evaluated FIRST, before any read, before the
//    explicit ⌘C chain and before the spark. A failure **aborts the whole
//    pipeline**; it never falls through. Implemented literally in the printed
//    order, Glint would read — and on the explicit chain, ⌘C-copy — text out of
//    a secure field or an excluded app before deciding it was not allowed to.
//  * **5b — the content check** ("at least one non-whitespace character") is
//    not a guard at all: it cannot be evaluated before the read and it does not
//    abort. It lives in `Coordinator`, on the outcome this module returns.
//
//  None of 5a is profile-overridable towards permissive (THREAT-MODEL T14).

import Carbon.HIToolbox
import Foundation

/// `IsSecureEventInputEnabled()`, behind a seam so the guard can be tested
/// with it on.
public protocol SecureInputProbe: Sendable {
    func isSecureEventInputEnabled() -> Bool
}

public struct SystemSecureInput: SecureInputProbe {
    public init() {}

    public func isSecureEventInputEnabled() -> Bool {
        IsSecureEventInputEnabled()
    }
}

/// Why no read was attempted. Every case is silent on the gesture path and
/// produces DESIGN §9.4's one-line notice on the hotkey path — which of the two
/// is `Coordinator`'s decision, not this module's.
public enum ReadRefusal: Sendable, Equatable {
    /// Secure input is on somewhere on this Mac.
    case secureInput
    /// The focused element is a secure text field. Detected from the role and
    /// subrole, which are **structure**: reading them is not reading the text.
    case secureField
    /// 1Password, Keychain Access, a terminal, a password prompt, or a user
    /// exclusion.
    case excludedApp(bundleID: String, appName: String)
    /// One of Glint's own windows. Never a target.
    case ownWindow
    /// Accessibility is not granted. Every read would fail anyway and the
    /// honest answer is "ask for the grant", not "nothing was selected"
    /// (ARCHITECTURE §5, the most likely first-day symptom).
    case notTrusted
}

/// The 5a guards. A value type with no state of its own: it is cheap to build
/// per read, and nothing here caches a permission decision.
public struct GuardRail: Sendable {
    private let probe: any SecureInputProbe
    /// Glint's own process. Read by `TextInserter` as well as by the guard
    /// below: "is the source app back in front?" must never be answered
    /// *"yes, Glint is"*, and Glint's pid is the one fact that says so.
    public let ownPID: pid_t

    public init(probe: any SecureInputProbe, ownPID: pid_t) {
        self.probe = probe
        self.ownPID = ownPID
    }

    /// The apps Glint never reads from, held **here** rather than in the
    /// profile table.
    ///
    /// `AppProfiles.defaultRows` builds its rows from this same set, so there
    /// is one list — but the table is a dictionary assembled by assignment, and
    /// a later row for the same bundle id simply wins. A contributor recording
    /// an APP-COMPAT measurement appends
    /// `rows["com.bitwarden.desktop"] = AppProfile(…)`, `excluded` silently
    /// becomes false, and Glint sparks on and reads selections out of a
    /// password vault with every test still passing. The table's own comment
    /// said "not overridable towards permissive" and nothing enforced it.
    ///
    /// Checked before `profile.excluded`, so a profile can only ever **add**
    /// exclusions. PLAN §4.6 step 5, and THREAT-MODEL's "reading passwords or
    /// secure fields" row.
    ///
    /// It is the union of four named groups, so a consumer that needs one
    /// kind — the screenshot exclusions (PLAN §3.11) take all four, an
    /// offer to capture terminals would drop one — names it instead of
    /// copying ids.
    ///
    /// **Every id here is lowercase, and every consumer must compare
    /// `bundleID.lowercased()`.** Real bundle ids are mixed case —
    /// `com.apple.Passwords`, `com.apple.Terminal`, `com.apple.SecurityAgent`
    /// — so a case-sensitive lookup would miss exactly the apps this list
    /// exists for.
    public static let alwaysExcluded: Set<String> = passwordManagers.union(terminals).union(system).union(glint)

    /// Password managers and the system's own password apps: 1Password
    /// (four ids across versions), Bitwarden, Keychain Access, and Passwords
    /// (`com.apple.Passwords`, macOS 15) with its menu-bar extra, which runs
    /// as a process of its own under its own id
    /// (`com.apple.Passwords.MenuBarExtra`, read from
    /// `Passwords.app/Contents/Library/LoginItems/PasswordsMenuBarExtra.app`
    /// on macOS 15.7.7).
    public static let passwordManagers: Set<String> = [
        "com.1password.1password", "com.1password.1password-launcher",
        "com.agilebits.onepassword7", "com.agilebits.onepassword4",
        "com.bitwarden.desktop", "com.apple.keychainaccess", "com.apple.passwords",
        "com.apple.passwords.menubarextra",
    ]

    /// Terminals, where a selection is as likely a secret as prose.
    public static let terminals: Set<String> = [
        "com.apple.terminal", "com.googlecode.iterm2", "com.mitchellh.ghostty",
        "dev.warp.warp-stable", "net.kovidgoyal.kitty", "com.github.wez.wezterm",
    ]

    /// The system's password prompts and the login window.
    public static let system: Set<String> = ["com.apple.securityagent", "com.apple.loginwindow"]

    /// Glint itself. Never a target, whatever else is true — `ownPID` catches
    /// this process, and this catches a second copy of the app.
    public static let glint: Set<String> = ["com.iskareth.glint"]

    /// Runs **before any accessibility call touches the target**. The only
    /// inputs are the process identity and the profile, both of which are known
    /// at detect time.
    public func beforeAnyRead(target: SelectionTarget, profile: AppProfile, isTrusted: Bool) -> ReadRefusal? {
        if !isTrusted { return .notTrusted }
        if target.pid == ownPID { return .ownWindow }
        // The built-in list first, so the table can only narrow.
        if Self.alwaysExcluded.contains(target.bundleID.lowercased()) || profile.excluded {
            return .excludedApp(bundleID: target.bundleID, appName: target.appName)
        }
        if probe.isSecureEventInputEnabled() { return .secureInput }
        return nil
    }

    /// Runs once the focused element's **role and subrole** are known and
    /// before a single character of text is read. Structure first, content
    /// never before this returns nil.
    public func afterFocus(role: String, subrole: String) -> ReadRefusal? {
        if role == AXRole.secureTextFieldSubrole || subrole == AXRole.secureTextFieldSubrole {
            return .secureField
        }
        return nil
    }
}
